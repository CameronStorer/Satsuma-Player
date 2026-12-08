import 'package:audio_service/audio_service.dart';

import 'models.dart';
import 'player.dart';

/// OS media controls (Android notification, lock screen, headset buttons, desktop media keys).
/// On Android this also keeps playback running in the background as a foreground service, and
/// lets Android Auto browse playlists, new albums and offline songs.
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
