import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'hub.dart';
import 'models.dart';
import 'subsonic.dart';

/// Playback on libmpv (media_kit): one queue, gapless by default, scrobbles to Navidrome and
/// the hub, Auto DJ, and smooth fades between Auto DJ songs.
class PlayerEngine extends ChangeNotifier {
  PlayerEngine({required this.subsonic, required this.hub, required this.deviceId}) {
    final native = mpv.platform;
    if (native is NativePlayer) {
      // Next track starts with no gap; mpv fetches it before the current one ends.
      native.setProperty('gapless-audio', 'yes');
      native.setProperty('prefetch-playlist', 'yes');
    }
    _subs = [
      mpv.stream.playlist.listen(_onPlaylist),
      mpv.stream.playing.listen((p) {
        playing = p;
        if (!p) _restoreVolume();
        notifyListeners();
        onStateChange?.call();
      }),
      mpv.stream.position.listen(_onPosition),
      mpv.stream.duration.listen((d) => duration = d),
      mpv.stream.error.listen((e) => debugPrint('mpv: $e')),
    ];
  }

  final Subsonic subsonic;
  final Hub hub;
  final String deviceId;
  final Player mpv = Player(configuration: const PlayerConfiguration(title: 'Satsuma Player'));
  late final List<StreamSubscription> _subs;

  List<Song> queue = [];
  int index = 0;
  bool playing = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  bool autoDj = false;
  bool smoothTransitions = true;
  double volume = 100;

  /// Called on song, play/pause and queue changes, for device sync and the OS media controls.
  VoidCallback? onStateChange;

  Song? get current => index < queue.length ? queue[index] : null;

  // Scrobble state for the current song.
  String? _scrobbled;
  String? _nowPlaying;

  // Fades: whether the next song change was the user's (skip) or the track ending.
  bool _userJump = false;
  bool _fading = false;
  Timer? _fadeIn;
  bool _fetchingDj = false;

  Media _media(Song s) => Media(subsonic.streamUrl(s.id), extras: {'id': s.id});

  /// Replaces the queue and starts at [start]. With [play] false it loads paused, for picking
  /// up another device's session.
  Future<void> setQueue(List<Song> songs, int start, {Duration at = Duration.zero, bool play = true}) async {
    if (songs.isEmpty) return;
    queue = List.of(songs);
    index = start.clamp(0, songs.length - 1);
    _userJump = true;
    await mpv.open(Playlist([for (final s in queue) _media(s)], index: index), play: play);
    if (at > Duration.zero) {
      // Seeking before mpv knows the length is ignored, so wait for it.
      await mpv.stream.duration.firstWhere((d) => d > Duration.zero).timeout(const Duration(seconds: 10), onTimeout: () => Duration.zero);
      await mpv.seek(at);
    }
    notifyListeners();
    onStateChange?.call();
  }

  Future<void> playNext(Song song) async {
    if (queue.isEmpty) return setQueue([song], 0);
    await mpv.add(_media(song));
    queue.add(song);
    await mpv.move(queue.length - 1, index + 1);
    queue.insert(index + 1, queue.removeLast());
    notifyListeners();
  }

  Future<void> append(List<Song> songs) async {
    if (queue.isEmpty) return setQueue(songs, 0);
    for (final s in songs) {
      await mpv.add(_media(s));
      queue.add(s);
    }
    notifyListeners();
    onStateChange?.call();
  }

  Future<void> toggle() => mpv.playOrPause();
  Future<void> pause() => mpv.pause();
  Future<void> play() => mpv.play();
  Future<void> seek(Duration d) => mpv.seek(d);

  Future<void> next() {
    _userJump = true;
    return mpv.next();
  }

  Future<void> previous() {
    _userJump = true;
    if (position > const Duration(seconds: 3)) return mpv.seek(Duration.zero);
    return mpv.previous();
  }

  Future<void> jump(int i) {
    _userJump = true;
    return mpv.jump(i);
  }

  void _onPlaylist(Playlist p) {
    if (p.index == index && _nowPlaying == current?.id) return;
    final natural = !_userJump;
    _userJump = false;
    index = p.index;
    final song = current;
    if (song != null && _nowPlaying != song.id) {
      _nowPlaying = song.id;
      _scrobbled = null;
      subsonic.scrobble(song.id, submission: false).catchError((_) {});
    }
    _fadeIn?.cancel();
    if (natural && _fading) {
      _fadeInVolume();
    } else {
      _restoreVolume();
    }
    _maybeAutoDj();
    notifyListeners();
    onStateChange?.call();
  }

  void _onPosition(Duration pos) {
    position = pos;
    final song = current;
    final total = duration.inSeconds > 0 ? duration.inSeconds : (song?.duration ?? 0);
    // Counts as a listen at half the song or 4 minutes, like Last.fm.
    if (song != null && _scrobbled != song.id && total > 0 && (pos.inSeconds >= total / 2 || pos.inSeconds >= 240)) {
      _scrobbled = song.id;
      subsonic.scrobble(song.id, submission: true).catchError((_) {});
      hub.addPlay(song, deviceId);
    }
    // Smooth Auto DJ transitions: fade the last 4 seconds out, then the next song in.
    if (autoDj && smoothTransitions && playing && index < queue.length - 1 && total > 10) {
      final left = total - pos.inMilliseconds / 1000;
      if (left < 4) {
        _fading = true;
        mpv.setVolume(volume * max(0.05, left / 4));
      }
    }
    notifyListeners();
  }

  void _fadeInVolume() {
    var step = 0;
    _fadeIn = Timer.periodic(const Duration(milliseconds: 100), (t) {
      step++;
      mpv.setVolume(volume * min(1, 0.1 + step / 15));
      if (step >= 15) {
        t.cancel();
        _fading = false;
      }
    });
  }

  void _restoreVolume() {
    if (!_fading) return;
    _fadeIn?.cancel();
    _fading = false;
    mpv.setVolume(volume);
  }

  void setVolume(double v) {
    volume = v;
    mpv.setVolume(v);
    notifyListeners();
  }

  /// Auto DJ: keeps two songs ahead. Similar songs first, then the same genre, then random,
  /// skipping anything already queued (port of the desktop's similar strategy).
  Future<void> _maybeAutoDj() async {
    final seed = current;
    if (!autoDj || _fetchingDj || seed == null || queue.length - index - 1 >= 2) return;
    _fetchingDj = true;
    try {
      const want = 10;
      final have = {for (final s in queue) s.id};
      final picked = <Song>[];
      void take(List<Song> pool) {
        pool.shuffle();
        for (final s in pool) {
          if (picked.length >= want) return;
          if (have.add(s.id)) picked.add(s);
        }
      }

      take(await subsonic.similar(seed.id, count: want * 2).catchError((_) => <Song>[]));
      if (picked.length < want && seed.genre != null) {
        take(await subsonic.random(size: 50, genre: seed.genre).catchError((_) => <Song>[]));
      }
      if (picked.length < want) take(await subsonic.random(size: 50).catchError((_) => <Song>[]));
      if (picked.isNotEmpty) await append(picked);
    } finally {
      _fetchingDj = false;
    }
  }

  void setAutoDj(bool on) {
    autoDj = on;
    if (on) _maybeAutoDj();
    notifyListeners();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    mpv.dispose();
    super.dispose();
  }
}
