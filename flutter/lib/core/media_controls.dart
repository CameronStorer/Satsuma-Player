// AudioDeviceType is marked experimental in audio_session.
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';

import 'models.dart';
import 'player.dart';

/// OS media controls (Android notification, lock screen, headset buttons, desktop media keys).
/// On Android this also keeps playback running in the background as a foreground service, and
/// lets Android Auto browse playlists, new albums and offline songs.
class MediaControls extends BaseAudioHandler with SeekHandler {
  MediaControls() {
    if (Platform.isAndroid) _audioSession();
  }

  PlayerEngine? _engine;
  String? _lastSong;
  String? _lastState;
  AudioSession? _session;

  // What the notification was last told, so position jumps (seeks, buffering) can be sent.
  Duration _sentPos = Duration.zero;
  DateTime _sentAt = DateTime.now();

  /// A Play press (Bluetooth headphones connecting, the notification) that came before the app
  /// had a queue: it plays once the last session is loaded, if that's within a minute.
  DateTime? _playWhenReady;

  /// Follows the current session's engine (it changes on login or a new server address).
  void bind(PlayerEngine? engine) {
    if (engine == _engine) return;
    _engine?.removeListener(_publish);
    _engine?.progress.removeListener(_checkPosition);
    _engine = engine;
    _lastSong = _lastState = null;
    engine?.addListener(_publish);
    engine?.progress.addListener(_checkPosition);
    if (engine != null) _publish();
  }

  PlayerEngine get engine => _engine!;

  /// Android audio focus and the headphone events: pause when headphones are unplugged or a
  /// Bluetooth device disconnects ("becoming noisy"), pause for calls and other players, and
  /// resume after a short interruption that paused us.
  Future<void> _audioSession() async {
    try {
      final session = _session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      var resume = false;
      void unplugged() {
        resume = false; // an interruption that ends after this must not start playing again
        _engine?.pause();
      }
      // Android only sends "becoming noisy" while we hold audio focus, so also watch the outputs:
      // headphones, a speaker or a car going away always pauses.
      session.becomingNoisyEventStream.listen((_) => unplugged());
      session.devicesChangedEventStream.listen((e) {
        if (e.devicesRemoved.any((d) => d.isOutput && _personal.contains(d.type))) unplugged();
      });
      session.interruptionEventStream.listen((e) {
        final engine = _engine;
        if (engine == null) return;
        if (e.begin) {
          if (e.type == AudioInterruptionType.duck) return; // a short sound over the music: keep going
          resume = engine.playing && e.type == AudioInterruptionType.pause;
          engine.pause();
        } else {
          if (resume && e.type == AudioInterruptionType.pause) engine.play();
          resume = false;
        }
      });
    } catch (_) {
      // Playback still works, only without these events.
    }
  }

  /// Outputs whose removal means the music would move to the phone speaker.
  static const _personal = {
    AudioDeviceType.bluetoothA2dp,
    AudioDeviceType.bluetoothLe,
    AudioDeviceType.wiredHeadset,
    AudioDeviceType.wiredHeadphones,
    AudioDeviceType.usbAudio,
    AudioDeviceType.hearingAid,
  };

  /// Plays the last queue once it is loaded, if [asked] is within a minute: Bluetooth audio
  /// connected while the app was closed (BluetoothAutoPlay.java started it).
  void playWhenReady(DateTime asked) => _playWhenReady = asked;

  /// Sends the position again when it jumped (a seek in the app, a stall) so the notification's
  /// own clock doesn't drift from the app's.
  void _checkPosition() {
    final e = _engine;
    if (e == null) return;
    final expected = e.playing ? _sentPos + DateTime.now().difference(_sentAt) : _sentPos;
    if ((e.position - expected).abs() > const Duration(seconds: 2)) {
      _lastState = null;
      _publish();
    }
  }

  void _publish() {
    if (_engine == null) return;
    final song = engine.current;
    final pending = _playWhenReady;
    if (pending != null && song != null) {
      _playWhenReady = null;
      if (DateTime.now().difference(pending) < const Duration(minutes: 1) && !engine.playing) {
        engine.play();
        return; // play() notifies again
      }
    }
    // Position updates arrive many times a second; the OS extrapolates, so skip those.
    final state = '${song?.id}|${engine.playing}|${engine.index}';
    if (state == _lastState) return;
    _lastState = state;
    if (song?.id != _lastSong) {
      _lastSong = song?.id;
      mediaItem.add(song == null
          ? null
          : MediaItem(
              id: song.id,
              title: song.title,
              artist: song.artist,
              album: song.album,
              duration: Duration(seconds: song.duration),
              artUri: song.coverArt == null ? null : Uri.parse(engine.subsonic.coverUrl(song.coverArt, size: 600)!),
            ));
    }
    if (engine.playing) _session?.setActive(true);
    _sentPos = engine.position;
    _sentAt = DateTime.now();
    playbackState.add(PlaybackState(
      controls: [MediaControl.skipToPrevious, engine.playing ? MediaControl.pause : MediaControl.play, MediaControl.skipToNext],
      systemActions: const {MediaAction.seek},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: song == null ? AudioProcessingState.idle : AudioProcessingState.ready,
      playing: engine.playing,
      updatePosition: engine.position,
      queueIndex: engine.index,
    ));
  }

  @override
  Future<void> play() async {
    final e = _engine;
    if (e == null || e.current == null) {
      _playWhenReady = DateTime.now();
      return;
    }
    await e.play();
  }
  @override
  Future<void> pause() async => _engine?.pause();
  @override
  Future<void> skipToNext() async => _engine?.next();
  @override
  Future<void> skipToPrevious() async => _engine?.previous();
  @override
  Future<void> seek(Duration position) async {
    await _engine?.seek(position);
    _lastState = null;
    _publish();
  }

  @override
  Future<void> stop() async => _engine?.pause();

  // ---- Android Auto: browse tree and voice search. Ids: "playlists", "pl:<id>",
  // "pl:<id>/<song id>" (playable), same with "al:" for albums and "offline".

  @override
  Future<List<MediaItem>> getChildren(String parentMediaId, [Map<String, dynamic>? options]) async {
    final e = _engine;
    if (e == null) return const [];
    try {
      switch (parentMediaId) {
        case AudioService.browsableRootId:
          return [
            const MediaItem(id: 'playlists', title: 'Playlists', playable: false),
            const MediaItem(id: 'albums', title: 'New albums', playable: false),
            if (e.offline?.songs.isNotEmpty ?? false) const MediaItem(id: 'offline', title: 'Offline', playable: false),
          ];
        case 'playlists':
          return [
            for (final p in await e.subsonic.playlists()) MediaItem(id: 'pl:${p.id}', title: p.name, playable: false, artUri: _art(p.coverArt)),
          ];
        case 'albums':
          return [
            for (final a in await e.subsonic.albums('newest', size: 40))
              MediaItem(id: 'al:${a.id}', title: a.name, artist: a.artist, playable: false, artUri: _art(a.coverArt)),
          ];
        default:
          return [for (final s in await _songsOf(parentMediaId)) _item(s, '$parentMediaId/${s.id}')];
      }
    } catch (_) {
      return const [];
    }
  }

  Future<List<Song>> _songsOf(String listId) async {
    final e = _engine!;
    if (listId == 'offline') return e.offline?.songs.values.toList() ?? const [];
    if (listId.startsWith('pl:')) return e.subsonic.playlistSongs(listId.substring(3));
    if (listId.startsWith('al:')) return e.subsonic.albumSongs(listId.substring(3));
    return const [];
  }

  @override
  Future<void> playFromMediaId(String mediaId, [Map<String, dynamic>? extras]) async {
    final slash = mediaId.lastIndexOf('/');
    if (slash < 0 || _engine == null) return;
    final songs = await _songsOf(mediaId.substring(0, slash));
    final at = songs.indexWhere((s) => s.id == mediaId.substring(slash + 1));
    await _engine!.setQueue(songs, at < 0 ? 0 : at);
  }

  @override
  Future<List<MediaItem>> search(String query, [Map<String, dynamic>? extras]) async {
    if (_engine == null) return const [];
    final r = await _engine!.subsonic.search(query);
    return [for (final s in r.songs) _item(s, 'search/${s.id}')];
  }

  @override
  Future<void> playFromSearch(String query, [Map<String, dynamic>? extras]) async {
    final e = _engine;
    if (e == null) return;
    // "Play something" with no words: whatever Auto DJ would pick.
    final songs = query.trim().isEmpty ? await e.subsonic.random(size: 50) : (await e.subsonic.search(query)).songs;
    if (songs.isNotEmpty) await e.setQueue(songs, 0);
  }

  MediaItem _item(Song s, String id) =>
      MediaItem(id: id, title: s.title, artist: s.artist, album: s.album, duration: Duration(seconds: s.duration), artUri: _art(s.coverArt));

  Uri? _art(String? coverArt) {
    final url = coverArt == null ? null : _engine?.subsonic.coverUrl(coverArt, size: 300);
    return url == null ? null : Uri.parse(url);
  }
}
