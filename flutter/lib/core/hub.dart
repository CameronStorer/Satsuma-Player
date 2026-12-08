import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'subsonic.dart';

/// The Satsuma server hub (server/yt-download/hub.py): devices, play history, settings, mixes.
/// Lives at the music server address + /finsuma unless another address is set.
class Hub {
  Hub(this.subsonic, {String? base, this.token})
      : base = (base == null || base.isEmpty ? '${subsonic.server}/finsuma' : base).replaceAll(RegExp(r'/+$'), '');

  final Subsonic subsonic;
  final String base;
  final String? token;
  final http.Client _http = http.Client();

  /// After a failure, stay quiet for a while instead of hammering a missing server.
  DateTime _quietUntil = DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'X-Subsonic-Auth': subsonic.credential,
        if (token != null && token!.isNotEmpty) 'X-Token': token!,
      };

  Future<dynamic> _req(String method, String path, [Object? body]) async {
    if (DateTime.now().isBefore(_quietUntil)) return null;
    try {
      final req = http.Request(method, Uri.parse('$base$path'))
        ..headers.addAll(_headers);
      if (body != null) req.body = jsonEncode(body);
      final res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 10)));
      if (res.statusCode != 200) throw Exception('hub $path: HTTP ${res.statusCode}');
      return jsonDecode(utf8.decode(res.bodyBytes));
    } catch (_) {
      _quietUntil = DateTime.now().add(const Duration(seconds: 30)); // server away: back off briefly
      return null;
    }
  }

  /// Queue a YouTube/SoundCloud download. Throws with the server's reason when it refuses.
  /// [artist]/[title] override the tags the server would pick (only for a single song).
  Future<void> download(String url, String mode, {String? artist, String? title}) async {
    final res = await _http
        .post(Uri.parse('$base/download'),
            headers: _headers, body: jsonEncode({'url': url, 'mode': mode, 'artist': ?artist, 'title': ?title}))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode >= 300) {
      String? why;
      try {
        why = (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['error']?.toString();
      } catch (_) {}
      throw Exception(why ?? 'HTTP ${res.statusCode}');
    }
  }

  /// What a single YouTube/SoundCloud link would be saved as: {artist, title, album, thumbnail}.
  Future<Map<String, dynamic>> preview(String url) async {
    final res = await _http.get(Uri.parse('$base/preview').replace(queryParameters: {'url': url}), headers: _headers).timeout(const Duration(seconds: 30));
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    if (res.statusCode != 200) throw Exception(j['error'] ?? 'HTTP ${res.statusCode}');
    return j;
  }

  /// Download jobs, newest first: {id, url, mode, status (queued|running|done|failed), title, progress, error}.
  Future<List<Map<String, dynamic>>> jobs() async {
    final res = await _http.get(Uri.parse('$base/jobs'), headers: _headers).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
    return [for (final j in (jsonDecode(utf8.decode(res.bodyBytes))['jobs'] as List)) j as Map<String, dynamic>];
  }

  Future<void> putDevice(String id, Map<String, dynamic> state) => _req('PUT', '/devices/${Uri.encodeComponent(id)}', state);

  Future<({List<HubDevice> devices, double now})?> devices() async {
    final r = await _req('GET', '/devices');
    if (r == null) return null;
    return (
      devices: [for (final d in r['devices'] as List) HubDevice.fromJson(d as Map<String, dynamic>)],
      now: (r['now'] as num).toDouble(),
    );
  }

  Future<({HubDevice? device, double now})?> resume(String deviceId) async {
    final r = await _req('GET', '/resume?device=${Uri.encodeQueryComponent(deviceId)}');
    if (r == null) return null;
    return (
      device: r['resume'] is Map ? HubDevice.fromJson(r['resume'] as Map<String, dynamic>) : null,
      now: (r['now'] as num).toDouble(),
    );
  }

  Future<void> addPlay(Song song, String deviceId) =>
      _req('POST', '/plays', {'song': song.toHub(), 'deviceId': deviceId, 'playedAt': DateTime.now().millisecondsSinceEpoch});

  Future<List<Mix>> mixes() async {
    final r = await _req('GET', '/mixes?tz=${DateTime.now().timeZoneOffset.inMinutes}');
    return [for (final m in (r?['mixes'] as List? ?? const [])) Mix.fromJson(m as Map<String, dynamic>)];
  }

  /// Home rows from the play history: songs on repeat this month and ones to rediscover.
  Future<({List<Song> onRepeat, List<Song> rediscover})?> home() async {
    final r = await _req('GET', '/home');
    if (r == null) return null;
    List<Song> songs(Object? l) => [for (final s in (l as List? ?? const [])) Song.fromJson(s as Map<String, dynamic>)];
    return (onRepeat: songs(r['onRepeat']), rediscover: songs(r['rediscover']));
  }

  /// This month's totals ("Your December so far").
  Future<Map<String, dynamic>?> recap([DateTime? month]) {
    final m = (month ?? DateTime.now().toUtc()).toIso8601String().substring(0, 7);
    return _req('GET', '/recap?month=$m').then((r) => r as Map<String, dynamic>?);
  }

  /// Playlist ratings and pins: {id: {rating?, pinned?, favorite?}}.
  Future<Map<String, dynamic>> playlistPrefs() async =>
      ((await _req('GET', '/prefs'))?['playlists'] as Map<String, dynamic>?) ?? const {};

  /// Throws when the Satsuma server did not take it.
  Future<void> setPlaylistPref(Playlist p) async {
    _quietUntil = DateTime.fromMillisecondsSinceEpoch(0); // a user action: try now, even after a failure
    final r = await _req('PUT', '/prefs/playlists/${Uri.encodeComponent(p.id)}', {'rating': p.rating, 'pinned': p.pinned, 'cover': p.cover});
    if (r == null) throw Exception('Satsuma server did not answer');
  }

  /// Deletes song files from the music folder (Navidrome admins only; needs their Navidrome
  /// session). Returns the ids that were deleted. Throws with the server's reason.
  Future<List<String>> deleteSongs(List<String> ids, String jwt) async {
    final res = await _http
        .post(Uri.parse('$base/library/delete'), headers: {..._headers, 'X-ND-Authorization': jwt}, body: jsonEncode({'ids': ids}))
        .timeout(const Duration(seconds: 60));
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    if (res.statusCode != 200) throw Exception(j['error'] ?? 'HTTP ${res.statusCode}');
    return [for (final id in j['deleted'] as List) '$id'];
  }

  Future<Map<String, dynamic>?> settings() async => (await _req('GET', '/settings'))?['settings'] as Map<String, dynamic>?;

  Future<void> putSettings(Map<String, dynamic> changes) => _req('PUT', '/settings', changes);
}
