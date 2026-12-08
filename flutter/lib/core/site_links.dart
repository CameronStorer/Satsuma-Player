/// What a YouTube or SoundCloud page lets you download (ported from the 1.2 desktop app's
/// youtube-api.ts): a single song, a playlist, or nothing.
class DownloadTarget {
  const DownloadTarget({this.hasList = false, this.hasVideo = false, this.isPlaylistPage = false, this.ok = false});
  final bool hasList;
  final bool hasVideo;
  final bool isPlaylistPage;
  final bool ok;

  static const none = DownloadTarget();

  static const _youtubeHosts = {'m.youtube.com', 'music.youtube.com', 'www.youtube.com', 'youtube.com', 'youtu.be'};
  static const _soundcloudHosts = {'soundcloud.com', 'www.soundcloud.com', 'm.soundcloud.com', 'on.soundcloud.com'};

  // SoundCloud pages that look like /<user>/<track> but aren't tracks.
  static const _notUsers = {
    'charts', 'discover', 'feed', 'jobs', 'messages', 'mobile', 'notifications', 'pages', 'people', 'popular', //
    'search', 'settings', 'signin', 'stations', 'stream', 'tags', 'upload', 'you',
  };
  static const _notTracks = {'albums', 'comments', 'followers', 'following', 'likes', 'popular-tracks', 'reposts', 'sets', 'spotlight', 'tracks'};

  static bool isSoundcloud(String url) => _soundcloudHosts.contains(Uri.tryParse(url)?.host);

  factory DownloadTarget.of(String value) {
    final url = Uri.tryParse(value.trim());
    if (url == null || url.scheme != 'https') return none;
    if (_soundcloudHosts.contains(url.host)) {
      final parts = url.pathSegments.where((p) => p.isNotEmpty).toList();
      if (url.host == 'on.soundcloud.com') return DownloadTarget(hasVideo: parts.isNotEmpty, ok: parts.isNotEmpty);
      if (parts.isEmpty || _notUsers.contains(parts[0])) return none;
      final isSet = parts.length >= 3 && parts[1] == 'sets';
      final isTrack = parts.length == 2 && !_notTracks.contains(parts[1]);
      return DownloadTarget(hasList: isSet, hasVideo: isTrack, isPlaylistPage: isSet, ok: isSet || isTrack);
    }
    if (_youtubeHosts.contains(url.host)) {
      final isPlaylistPage = url.path.startsWith('/playlist');
      final hasVideo = (url.path == '/watch' && url.queryParameters.containsKey('v')) ||
          url.path.startsWith('/shorts/') ||
          (url.host == 'youtu.be' && url.path.length > 1);
      final hasList = url.queryParameters.containsKey('list');
      return DownloadTarget(hasList: hasList, hasVideo: hasVideo, isPlaylistPage: isPlaylistPage, ok: hasVideo || (isPlaylistPage && hasList));
    }
    return none;
  }
}
