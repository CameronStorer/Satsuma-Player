import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import 'models.dart';

class SubsonicException implements Exception {
  SubsonicException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Navidrome (or any Subsonic server) with token auth. Only the saved token and salt are
/// kept, never the password.
class Subsonic {
  Subsonic({required this.server, required this.user, required this.token, required this.salt});

  /// Logs in with a password and returns a client holding only the derived token.
  static Future<Subsonic> login(String server, String user, String password) async {
    final salt = _salt();
    final client = Subsonic(
      server: server.trim().replaceAll(RegExp(r'/+$'), ''),
      user: user.trim(),
      token: md5.convert(utf8.encode(password + salt)).toString(),
      salt: salt,
    );
    await client.call('ping');
    return client;
  }

  final String server;
  final String user;
  final String token;
  final String salt;
  final http.Client _http = http.Client();

  static String _salt() {
    final r = Random.secure();
    return List.generate(12, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  Map<String, String> get _auth => {'u': user, 't': token, 's': salt, 'v': '1.16.1', 'c': 'SatsumaPlayer', 'f': 'json'};

  /// The credential the Satsuma server checks against Navidrome (X-Subsonic-Auth).
  String get credential => 'u=${Uri.encodeQueryComponent(user)}&t=$token&s=$salt';

  Uri url(String method, [Map<String, String> params = const {}]) =>
      Uri.parse('$server/rest/$method').replace(queryParameters: {..._auth, ...params});

  Future<Map<String, dynamic>> call(String method, [Map<String, String> params = const {}]) async {
    final res = await _http.get(url(method, params)).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw SubsonicException('$method: HTTP ${res.statusCode}');
    final body = (jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>)['subsonic-response']
        as Map<String, dynamic>;
    if (body['status'] != 'ok') {
      throw SubsonicException((body['error'] as Map?)?['message']?.toString() ?? '$method failed');
    }
    return body;
  }

  /// [maxBitRate] in kbps; 0 streams the original file.
  String streamUrl(String id, {int maxBitRate = 0}) =>
      url('stream', {'id': id, if (maxBitRate > 0) ...{'maxBitRate': '$maxBitRate', 'format': 'opus'}}).toString();

  String? coverUrl(String? id, {int size = 300}) =>
      id == null ? null : url('getCoverArt', {'id': id, if (size > 0) 'size': '$size'}).toString();

  List<Song> _songs(Object? list) => [for (final s in (list as List? ?? const [])) Song.fromJson(s as Map<String, dynamic>)];

  Future<List<Album>> albums(String type, {int size = 30, int offset = 0, Map<String, String> extra = const {}}) async {
    final r = await call('getAlbumList2', {'type': type, 'size': '$size', 'offset': '$offset', ...extra});
    return [for (final a in (r['albumList2']?['album'] as List? ?? const [])) Album.fromJson(a as Map<String, dynamic>)];
  }

  Future<List<Song>> albumSongs(String id) async =>
      _songs((await call('getAlbum', {'id': id}))['album']?['song']);

  /// Every song, a page at a time (an empty search3 query lists the whole library on Navidrome).
  Future<List<Song>> allSongs({int offset = 0, int size = 500}) async =>
      _songs((await call('search3', {'query': '', 'songCount': '$size', 'songOffset': '$offset', 'albumCount': '0', 'artistCount': '0'}))['searchResult3']?['song']);

  /// Genres with album counts too, for the Genres page.
  Future<List<({String name, int songs, int albums})>> genreList() async {
    final r = await call('getGenres');
    return [
      for (final g in (r['genres']?['genre'] as List? ?? const []))
        (name: '${(g as Map)['value']}', songs: (g['songCount'] as num?)?.toInt() ?? 0, albums: (g['albumCount'] as num?)?.toInt() ?? 0),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  /// Songs of a genre (up to 5000).
  Future<List<Song>> genreSongs(String genre) async {
    final all = <Song>[];
    while (true) {
      final page = _songs((await call('getSongsByGenre', {'genre': genre, 'count': '500', 'offset': '${all.length}'}))['songsByGenre']?['song']);
      all.addAll(page);
      if (page.length < 500 || all.length >= 5000) return all;
    }
  }

  /// The top folders of the music library.
  Future<List<({String id, String name})>> folders() async {
    final r = await call('getIndexes');
    return [
      for (final index in (r['indexes']?['index'] as List? ?? const []))
        for (final a in ((index as Map)['artist'] as List? ?? const [])) (id: '${(a as Map)['id']}', name: '${a['name']}'),
    ];
  }

  /// A folder's subfolders and songs.
  Future<({String name, List<({String id, String name})> folders, List<Song> songs})> folder(String id) async {
    final d = (await call('getMusicDirectory', {'id': id}))['directory'] as Map<String, dynamic>? ?? const {};
    final children = (d['child'] as List? ?? const []).cast<Map<String, dynamic>>();
    return (
      name: '${d['name'] ?? ''}',
      folders: [for (final c in children) if (c['isDir'] == true) (id: '${c['id']}', name: '${c['title'] ?? c['name'] ?? ''}')],
      songs: [for (final c in children) if (c['isDir'] != true) Song.fromJson(c)],
    );
  }

  Future<List<({String name, int songs})>> genres() async {
    final r = await call('getGenres');
    return [
      for (final g in (r['genres']?['genre'] as List? ?? const []))
        (name: '${(g as Map)['value']}', songs: (g['songCount'] as num?)?.toInt() ?? 0),
    ]..sort((a, b) => b.songs - a.songs);
  }

  Future<Song?> song(String id) async {
    final s = (await call('getSong', {'id': id}))['song'];
    return s == null ? null : Song.fromJson(s as Map<String, dynamic>);
  }

  Future<({List<Album> albums, List<Song> songs})> search(String query) async {
    final r = (await call('search3', {'query': query, 'albumCount': '20', 'songCount': '40', 'artistCount': '0'}))['searchResult3'];
    return (
      albums: [for (final a in (r?['album'] as List? ?? const [])) Album.fromJson(a as Map<String, dynamic>)],
      songs: _songs(r?['song']),
    );
  }

  /// Internet radio stations (Navidrome: admins add them; everyone can play them).
  Future<List<RadioStation>> radioStations() async => [
        for (final r in ((await call('getInternetRadioStations'))['internetRadioStations']?['internetRadioStation'] as List? ?? const []))
          RadioStation.fromJson(r as Map<String, dynamic>),
      ];

  Future<void> saveRadioStation({String? id, required String name, required String streamUrl, String? homePageUrl}) =>
      call(id == null ? 'createInternetRadioStation' : 'updateInternetRadioStation', {
        'id': ?id,
        'name': name,
        'streamUrl': streamUrl,
        if (homePageUrl != null && homePageUrl.isNotEmpty) 'homepageUrl': homePageUrl,
      });

  Future<void> deleteRadioStation(String id) => call('deleteInternetRadioStation', {'id': id});

  /// Search with artists too (the phone search page).
  Future<({List<Artist> artists, List<Album> albums, List<Song> songs})> searchAll(String query) async {
    final r = (await call('search3', {'query': query, 'artistCount': '20', 'albumCount': '20', 'songCount': '50'}))['searchResult3'];
    return (
      artists: [for (final a in (r?['artist'] as List? ?? const [])) Artist.fromJson(a as Map<String, dynamic>)],
      albums: [for (final a in (r?['album'] as List? ?? const [])) Album.fromJson(a as Map<String, dynamic>)],
      songs: _songs(r?['song']),
    );
  }

  Future<List<Song>> similar(String id, {int count = 20}) async =>
      _songs((await call('getSimilarSongs', {'id': id, 'count': '$count'}))['similarSongs']?['song']);

  Future<List<Song>> random({int size = 50, String? genre, int? fromYear, int? toYear}) async => _songs((await call('getRandomSongs', {
        'size': '$size',
        'genre': ?genre,
        if (fromYear != null) 'fromYear': '$fromYear',
        if (toYear != null) 'toYear': '$toYear',
      }))['randomSongs']?['song']);

  Future<List<Playlist>> playlists() async {
    final r = await call('getPlaylists');
    return [for (final p in (r['playlists']?['playlist'] as List? ?? const [])) Playlist.fromJson(p as Map<String, dynamic>)];
  }

  Future<List<Song>> playlistSongs(String id) async => _songs((await call('getPlaylist', {'id': id}))['playlist']?['entry']);

  Future<void> createPlaylist(String name, List<String> songIds) =>
      _multi('createPlaylist', {'name': name}, 'songId', songIds);

  Future<void> addToPlaylist(String id, List<String> songIds) =>
      _multi('updatePlaylist', {'playlistId': id}, 'songIdToAdd', songIds);

  Future<void> deletePlaylist(String id) => call('deletePlaylist', {'id': id});

  Future<void> renamePlaylist(String id, String name) => call('updatePlaylist', {'playlistId': id, 'name': name});

  /// Replaces a playlist's songs (createPlaylist with playlistId overwrites the list).
  Future<void> setPlaylistSongs(String id, List<String> songIds) => _multi('createPlaylist', {'playlistId': id}, 'songId', songIds);

  /// 1.2's "Save queue to server" / "Restore queue from server" (Subsonic play queue).
  Future<void> savePlayQueue(List<String> ids, String? current, Duration position) =>
      _multi('savePlayQueue', {'current': ?current, 'position': '${position.inMilliseconds}'}, 'id', ids);

  Future<({List<Song> songs, String? current, Duration position})> playQueue() async {
    final q = (await call('getPlayQueue'))['playQueue'] as Map<String, dynamic>? ?? const {};
    return (songs: _songs(q['entry']), current: q['current']?.toString(), position: Duration(milliseconds: (q['position'] as num?)?.toInt() ?? 0));
  }

  /// Calls with a repeated parameter (several song ids).
  Future<void> _multi(String method, Map<String, String> params, String key, List<String> values) async {
    final base = url(method, params);
    final query = [base.query, for (final v in values) '$key=${Uri.encodeQueryComponent(v)}'].join('&');
    final res = await _http.get(base.replace(query: query)).timeout(const Duration(seconds: 20));
    final body = (jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>)['subsonic-response'] as Map<String, dynamic>;
    if (body['status'] != 'ok') throw SubsonicException('$method failed');
  }

  Future<List<Artist>> artists() async {
    final r = await call('getArtists');
    return [
      for (final index in (r['artists']?['index'] as List? ?? const []))
        for (final a in ((index as Map)['artist'] as List? ?? const [])) Artist.fromJson(a as Map<String, dynamic>),
    ];
  }

  Future<List<Album>> artistAlbums(String id) async => (await artist(id)).albums;

  /// An artist's albums, whether they are a favorite, and your rating.
  Future<({List<Album> albums, bool starred, int rating})> artist(String id) async {
    final a = (await call('getArtist', {'id': id}))['artist'] as Map<String, dynamic>? ?? const {};
    return (
      albums: [for (final al in (a['album'] as List? ?? const [])) Album.fromJson(al as Map<String, dynamic>)],
      starred: a['starred'] != null,
      rating: (a['userRating'] as num?)?.toInt() ?? 0,
    );
  }

  /// Every song by an artist, from their albums.
  Future<List<Song>> artistSongs(String id) async {
    final albums = await artistAlbums(id);
    return [for (final l in await Future.wait(albums.map((a) => albumSongs(a.id)))) ...l];
  }

  /// Biography, picture and similar artists (Navidrome gets these from Last.fm/Spotify when set up).
  Future<({String bio, String? image, List<Artist> similar})> artistInfo(String id) async {
    final r = (await call('getArtistInfo2', {'id': id, 'count': '12'}))['artistInfo2'] as Map<String, dynamic>? ?? const {};
    final bio = '${r['biography'] ?? ''}'.replaceAll(RegExp(r'<[^>]*>'), '').trim();
    return (
      bio: bio,
      image: (r['largeImageUrl'] ?? r['mediumImageUrl']) as String?,
      similar: [for (final a in (r['similarArtist'] as List? ?? const [])) Artist.fromJson(a as Map<String, dynamic>)],
    );
  }

  /// The artist's most played songs (Last.fm); falls back to their songs in the library.
  Future<List<Song>> topSongs(String id, String name) async {
    final top = _songs((await call('getTopSongs', {'artist': name, 'count': '10'}))['topSongs']?['song']);
    if (top.isNotEmpty) return top;
    final r = (await call('search3', {'query': name, 'songCount': '50', 'albumCount': '0', 'artistCount': '0'}))['searchResult3'];
    return _songs(r?['song']).where((s) => s.artistId == id).take(10).toList();
  }

  /// Ask the server to pick up new files (after a download finishes).
  Future<void> startScan() => call('startScan');

  Future<({List<Song> songs, List<Album> albums})> starred() async {
    final r = (await call('getStarred2'))['starred2'];
    return (songs: _songs(r?['song']), albums: [for (final a in (r?['album'] as List? ?? const [])) Album.fromJson(a as Map<String, dynamic>)]);
  }

  Future<List<Song>> starredSongs() async => _songs((await call('getStarred2'))['starred2']?['song']);

  /// Everything the server knows about a song, as it sends it (for Get info).
  Future<Map<String, dynamic>> songInfo(String id) async => ((await call('getSong', {'id': id}))['song'] as Map<String, dynamic>?) ?? const {};

  /// A public link to songs, albums or playlists (Navidrome needs EnableSharing on).
  Future<String?> share(List<String> ids) async {
    final r = await call('createShare', {'id': ids.first});
    final list = r['shares']?['share'] as List?;
    return list == null || list.isEmpty ? null : (list.first as Map)['url'] as String?;
  }

  Future<void> star(String id, bool on) => call(on ? 'star' : 'unstar', {'id': id});

  Future<void> rate(String id, int rating) => call('setRating', {'id': id, 'rating': '$rating'});

  /// Now playing (submission false) or a finished listen (true).
  Future<void> scrobble(String id, {required bool submission}) =>
      call('scrobble', {'id': id, 'submission': '$submission'});
}
