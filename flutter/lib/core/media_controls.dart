import 'package:audio_service/audio_service.dart';

import 'player.dart';

/// OS media controls (Android notification, lock screen, headset buttons). On Android this
/// also keeps playback running in the background as a foreground service.
class MediaControls extends BaseAudioHandler with SeekHandler {
  PlayerEngine? _engine;
  String? _lastSong;
  String? _lastState;

  /// Follows the current session's engine (it changes on login or a new server address).
  void bind(PlayerEngine? engine) {
    _engine?.removeListener(_publish);
    _engine = engine;
    _lastSong = _lastState = null;
    engine?.addListener(_publish);
    if (engine != null) _publish();
  }

  PlayerEngine get engine => _engine!;

  void _publish() {
    if (_engine == null) return;
    final song = engine.current;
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
  Future<void> play() async => _engine?.play();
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
}
