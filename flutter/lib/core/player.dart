import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'hub.dart';
import 'models.dart' show Song;
import 'offline.dart';
import 'subsonic.dart';

/// Playback on libmpv (media_kit): one queue, gapless by default, scrobbles to Navidrome and
/// the hub, Auto DJ, and smooth fades between Auto DJ songs.
class PlayerEngine extends ChangeNotifier {
  PlayerEngine({required this.subsonic, required this.hub, required this.deviceId, this.offline}) {
    final native = mpv.platform;
    if (native is NativePlayer) {
      // Next track starts with no gap; mpv fetches it before the current one ends.
      native.setProperty('gapless-audio', 'yes');
      native.setProperty('prefetch-playlist', 'yes');
      // Testing on machines without sound: SATSUMA_AO=null plays to nowhere.
      final ao = Platform.environment['SATSUMA_AO'];
      if (ao != null) native.setProperty('ao', ao);
    }
    setReplayGain(replayGain);
    _subs = [
      mpv.stream.playlist.listen(_onPlaylist),
      mpv.stream.playing.listen((p) {
        playing = p;
        if (!p) _stopCrossfade();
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

  /// Saved songs play from their file instead of streaming.
  final OfflineStore? offline;
  final String deviceId;
  final Player mpv = Player(configuration: const PlayerConfiguration(title: 'Satsuma Player'));
  late final List<StreamSubscription> _subs;

  List<Song> queue = [];
  int index = 0;
  bool playing = false;
  /// Playback position. It changes many times a second, so it has its own notifier: listen to
  /// [progress] (or [withProgress]) only where the position is shown.
  final progress = ValueNotifier(Duration.zero);
  Duration get position => progress.value;
  Listenable get withProgress => Listenable.merge([this, progress]);
  Duration duration = Duration.zero;

  bool autoDj = false;
  bool smoothTransitions = true;
  double volume = 100;
  double rate = 1;
  double _unmuted = 100;

  void toggleMute() {
    if (volume > 0) _unmuted = volume;
    setVolume(volume > 0 ? 0 : _unmuted);
  }

  /// Playback speed (the 1.2 player settings popover).
  Future<void> setRate(double r) async {
    rate = r;
    await mpv.setRate(r);
    notifyListeners();
  }

  /// Seconds of overlap between songs; 0 means gapless.
  int crossfade = 0;

  /// off, track or album.
  String replayGain = 'track';

  /// Streaming bitrate cap in kbps (0 = original file), set from the network type.
  int maxBitRate = 0;

  /// Scrobble to Navidrome (and so Last.fm/ListenBrainz if set up there).
  bool scrobbling = true;

  /// Private mode (1.2): plays stay out of your history and other devices don't see this one.
  bool privateMode = false;

  /// Songs rated (1-5) under this are skipped when they come up on their own; 0 turns it off.
  int skipBelowRating = 0;

  /// Called on song, play/pause and queue changes, for device sync and the OS media controls.
  VoidCallback? onStateChange;

  Song? get current => index < queue.length ? queue[index] : null;

  // Scrobble state for the current song.
  String? _scrobbled;

  /// A play counts after this share of the song or this many seconds, whichever comes first.
  int scrobblePercent = 50;
  int scrobbleSeconds = 240;
  String? _nowPlaying;

  // Whether the next song change was the user's (skip) or the track ending.
  bool _userJump = false;
  bool _fetchingDj = false;

  // Crossfade: a second player plays the end of the old song while the main one starts the next.
  final Player _tail = Player();
  String? _tailReadyFor;
  bool _crossfading = false;
  Timer? _fadeTimer;

  /// Songs by id, so the queue can be rebuilt from mpv's playlist (the single source of truth).
  final Map<String, Song> _known = {};
  Timer? _songCheck;

  Media _media(Song s) {
    _known[s.id] = s;
    return Media(s.url ?? offline?.fileFor(s.id) ?? subsonic.streamUrl(s.id, maxBitRate: maxBitRate), extras: {'id': s.id});
  }

  List<Media> get _medias => mpv.state.playlist.medias;

  /// Replaces the queue and starts at [start]. With [play] false it loads paused, for picking
  /// up another device's session.
  Future<void> setQueue(List<Song> songs, int start, {Duration at = Duration.zero, bool play = true}) async {
    if (songs.isEmpty) return;
    _userJump = true;
    await mpv.open(Playlist([for (final s in songs) _media(s)], index: start.clamp(0, songs.length - 1)), play: play);
    if (at > Duration.zero) {
      // Seeking before mpv knows the length is ignored, so wait for it.
      await mpv.stream.duration.firstWhere((d) => d > Duration.zero).timeout(const Duration(seconds: 10), onTimeout: () => Duration.zero);
      await seek(at);
    }
  }

  Future<void> playNext(Song song) async {
    if (queue.isEmpty) return setQueue([song], 0);
    await mpv.add(_media(song));
    await mpv.move(_medias.length - 1, index + 1);
  }

  Future<void> append(List<Song> songs) async {
    if (queue.isEmpty) return setQueue(songs, 0);
    for (final s in songs) {
      await mpv.add(_media(s));
    }
  }

  Future<void> removeAt(int i) async {
    if (i != index && i < _medias.length) await mpv.remove(i);
  }

  /// Moves the song at [from] so it ends up at [to].
  Future<void> move(int from, int to) async {
    if (from == to) return;
    // mpv puts the item before the slot it is given.
    await mpv.move(from, to > from ? to + 1 : to);
  }

  Future<void> clearUpcoming() async {
    while (_medias.length > index + 1) {
      await mpv.remove(_medias.length - 1);
    }
  }

  /// Shuffles what's left after the current song (the current one keeps playing).
  Future<void> shuffleUpcoming() async {
    final count = _medias.length - index - 1;
    final order = List.generate(count, (i) => i)..shuffle();
    // Build the new order front to back: take each picked song from where it sits now.
    final picked = [for (final o in order) _medias[index + 1 + o]];
    for (var i = 0; i < picked.length; i++) {
      final from = _medias.indexOf(picked[i], index + 1 + i);
      if (from >= 0) await move(from, index + 1 + i);
    }
  }

  PlaylistMode repeat = PlaylistMode.none;

  /// Off, then the whole queue, then the current song.
  Future<void> cycleRepeat() async {
    repeat = switch (repeat) {
      PlaylistMode.none => PlaylistMode.loop,
      PlaylistMode.loop => PlaylistMode.single,
      PlaylistMode.single => PlaylistMode.none,
    };
    await mpv.setPlaylistMode(repeat);
    notifyListeners();
  }

  Future<void> toggle() => mpv.playOrPause();
  Future<void> pause() => mpv.pause();

  /// The 1.2 stop button: pause and go back to the start of the song.
  Future<void> stop() async {
    await mpv.pause();
    await seek(Duration.zero);
  }
  Future<void> play() => mpv.play();
  Future<void> seek(Duration d) async {
    _stopCrossfade();
    await mpv.seek(d);
    progress.value = d;
    onStateChange?.call();
  }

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
    queue = [for (final m in p.medias) _known[m.extras?['id']] ?? Song(id: '${m.extras?['id']}', title: '')];
    index = queue.isEmpty ? 0 : p.index.clamp(0, queue.length - 1);
    notifyListeners();
    onStateChange?.call();
    // During queue edits the index can lag the list for a moment, so let it settle before
    // treating this as a new song.
    _songCheck?.cancel();
    _songCheck = Timer(const Duration(milliseconds: 200), _onSongMaybeChanged);
  }

  void _onSongMaybeChanged() {
    final song = current;
    if (song == null || song.id == _nowPlaying) return;
    final natural = !_userJump;
    _userJump = false;
    _nowPlaying = song.id;
    _scrobbled = null;
    if (scrobbling && song.url == null) subsonic.scrobble(song.id, submission: false).then((_) {}, onError: (_) {});
    if (!natural) _stopCrossfade();
    if (natural && skipBelowRating > 0 && song.rating > 0 && song.rating < skipBelowRating && index < queue.length - 1) {
      next();
      return;
    }
    _maybeAutoDj();
    notifyListeners();
    onStateChange?.call();
  }

  void _onPosition(Duration pos) {
    progress.value = pos;
    final song = current;
    final total = duration.inSeconds > 0 ? duration.inSeconds : (song?.duration ?? 0);
    // Counts as a listen at half the song or 4 minutes by default, like Last.fm.
    if (song != null && song.url == null && _scrobbled != song.id && total > 0 && (pos.inSeconds >= total * scrobblePercent / 100 || pos.inSeconds >= scrobbleSeconds)) {
      _scrobbled = song.id;
      if (scrobbling) subsonic.scrobble(song.id, submission: true).then((_) {}, onError: (_) {});
      if (!privateMode) hub.addPlay(song, deviceId);
    }
    _crossfadeTick(pos, total);
  }

  /// The overlap to use now: the crossfade setting, or 4 s between Auto DJ songs with smooth
  /// transitions on.
  int get _overlap => crossfade > 0 ? crossfade : (autoDj && smoothTransitions ? 4 : 0);

  void _crossfadeTick(Duration pos, int total) {
    final song = current;
    final overlap = _overlap;
    if (song == null || overlap == 0 || !playing || _crossfading || repeat == PlaylistMode.single) return;
    if (index >= queue.length - 1 && repeat != PlaylistMode.loop) return;
    if (total < overlap * 3) return;
    final left = total - pos.inMilliseconds / 1000;
    // A few seconds early, load the old song's ending into the second player, paused, so it
    // starts instantly.
    if (left <= overlap + 4 && _tailReadyFor != song.id) {
      _tailReadyFor = song.id;
      final from = Duration(milliseconds: ((total - overlap) * 1000).round());
      _tail.setVolume(volume);
      _tail.open(Media(subsonic.streamUrl(song.id, maxBitRate: maxBitRate), start: from), play: false);
    }
    if (left <= overlap && _tailReadyFor == song.id) _startCrossfade(overlap);
  }

  void _startCrossfade(int seconds) {
    _crossfading = true;
    _tail.play();
    mpv.setVolume(0);
    mpv.next(); // a natural transition: no _userJump
    const step = Duration(milliseconds: 50);
    final steps = seconds * 1000 ~/ step.inMilliseconds;
    var i = 0;
    _fadeTimer = Timer.periodic(step, (t) {
      i++;
      final x = i / steps;
      // Equal-power curves keep the loudness even through the middle.
      mpv.setVolume(volume * sin(x * pi / 2));
      _tail.setVolume(volume * cos(x * pi / 2));
      if (i >= steps) _stopCrossfade();
    });
  }

  void _stopCrossfade() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
    if (_crossfading || _tailReadyFor != null) _tail.stop();
    _crossfading = false;
    _tailReadyFor = null;
    mpv.setVolume(volume);
  }

  Future<void> setReplayGain(String mode) async {
    replayGain = mode;
    final native = mpv.platform;
    if (native is NativePlayer) {
      await native.setProperty('replaygain', mode == 'off' ? 'no' : mode);
    }
  }

  /// ReplayGain preamp and fallback (dB), clipping protection, and pitch correction when the
  /// speed changes (1.2's Playback > Audio settings).
  Future<void> setAudioOptions({double preamp = 0, bool clip = true, double fallback = 0, bool preservePitch = true}) async {
    for (final m in [mpv, _tail]) {
      final native = m.platform;
      if (native is! NativePlayer) continue;
      await native.setProperty('replaygain-preamp', preamp.toStringAsFixed(1));
      await native.setProperty('replaygain-clip', clip ? 'yes' : 'no');
      await native.setProperty('replaygain-fallback', fallback.toStringAsFixed(1));
      await native.setProperty('audio-pitch-correction', preservePitch ? 'yes' : 'no');
    }
  }

  /// 10-band graphic equalizer (and preamp) as mpv audio filters; null turns it off.
  static const eqBands = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
  String _af = '';

  Future<void> setEqualizer(List<double>? gains, {double preamp = 0}) async {
    final parts = [
      if (gains != null && preamp != 0) 'volume=${preamp.toStringAsFixed(1)}dB',
      if (gains != null)
        for (final (i, g) in gains.indexed)
          if (i < eqBands.length && g != 0) 'equalizer=f=${eqBands[i]}:t=o:w=1:g=${g.toStringAsFixed(1)}',
    ];
    final af = parts.isEmpty ? '' : 'lavfi=[${parts.join(',')}]';
    if (af == _af) return;
    _af = af;
    for (final p in [mpv, _tail]) {
      final native = p.platform;
      if (native is NativePlayer) await native.setProperty('af', af);
    }
  }

  /// Something about the current song changed outside the engine (rating, favorite).
  void touch() => notifyListeners();

  void setVolume(double v) {
    volume = v;
    if (!_crossfading) mpv.setVolume(v);
    notifyListeners();
  }

  /// Auto DJ: keeps two songs ahead. Similar songs first, then the same genre, then random,
  /// skipping anything already queued (port of the desktop's similar strategy).
  /// Auto DJ options, same names and meaning as the 1.2 apps' (shared through the hub).
  String autoDjMode = 'songs'; // songs | albums
  String autoDjSource = 'similar'; // similar | library_random
  bool onlySimilar = false;
  bool allowRepeats = false;
  int autoDjCount = 5; // items added each time
  int autoDjTiming = 1; // songs left in the queue when Auto DJ adds more

  /// Auto DJ: adds [autoDjCount] songs or albums when [autoDjTiming] songs or fewer are left.
  Future<void> _maybeAutoDj() async {
    final seed = current;
    if (!autoDj || _fetchingDj || seed == null || seed.url != null || queue.length - index - 1 >= autoDjTiming) return;
    _fetchingDj = true;
    try {
      final picked = autoDjMode == 'albums' ? await _djAlbum(seed) : await _djSongs(seed);
      if (picked.isNotEmpty) await append(picked);
    } catch (e) {
      debugPrint('Auto DJ: $e');
    } finally {
      _fetchingDj = false;
    }
  }

  /// Songs: similar songs first, then the same genre, then random; or just random from the
  /// library. Only similar stops after the similar step when it found anything.
  Future<List<Song>> _djSongs(Song seed) async {
    final want = autoDjCount;
    final have = allowRepeats ? <String>{} : {for (final s in queue) s.id};
    final picked = <Song>[];
    void take(List<Song> pool) {
      pool.shuffle();
      for (final s in pool) {
        if (picked.length >= want) return;
        if (have.add(s.id)) picked.add(s);
      }
    }

    Future<List<Song>> safe(Future<List<Song>> f) => f.catchError((_) => <Song>[]);
    if (autoDjSource == 'similar') {
      take(await safe(subsonic.similar(seed.id, count: want * 2)));
      if (onlySimilar && picked.isNotEmpty) return picked;
      if (picked.length < want && seed.genre != null) take(await safe(subsonic.random(size: 50, genre: seed.genre)));
      if (onlySimilar && picked.isNotEmpty) return picked;
    }
    if (picked.length < want) take(await safe(subsonic.random(size: 50)));
    return picked;
  }

  /// Albums: albums of similar songs that aren't queued yet, or random albums.
  Future<List<Song>> _djAlbum(Song seed) async {
    final songs = <Song>[];
    final queued = allowRepeats ? <String?>{} : {for (final s in queue) s.albumId};
    for (var i = 0; i < autoDjCount; i++) {
      final id = await _djAlbumId(seed, queued);
      if (id == null) break;
      queued.add(id);
      songs.addAll(await subsonic.albumSongs(id));
    }
    return songs;
  }

  Future<String?> _djAlbumId(Song seed, Set<String?> queued) async {
    String? albumId;
    if (autoDjSource == 'similar') {
      final similar = await subsonic.similar(seed.id, count: 40).catchError((_) => <Song>[]);
      albumId = (similar..shuffle()).map((s) => s.albumId).firstWhere((id) => id != null && !queued.contains(id), orElse: () => null);
    }
    if (albumId == null && !(onlySimilar && autoDjSource == 'similar')) {
      final random = await subsonic.albums('random', size: 10);
      albumId = random.map((a) => a.id).firstWhere((id) => !queued.contains(id), orElse: () => random.first.id);
    }
    return albumId;
  }

  void setAutoDj(bool on) {
    autoDj = on;
    if (on) _maybeAutoDj();
    notifyListeners();
  }

  @override
  void dispose() {
    _songCheck?.cancel();
    _fadeTimer?.cancel();
    _tail.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    mpv.dispose();
    super.dispose();
  }
}
