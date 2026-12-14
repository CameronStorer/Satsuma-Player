import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'models.dart';
import 'subsonic.dart';

enum HubStatus { checking, connected, unreachable, signInRefused }

/// The Satsuma server hub (server/yt-download/hub.py): devices, play history, settings, mixes.
/// Like the 1.2 Android app, it tries the saved address, then the music server address +
/// /finsuma, then port 3200 on the music server's machine, and keeps the first that answers.
class Hub {
  Hub(this.subsonic, {String? base, this.token}) : saved = _trim(base ?? '') {
    this.base = candidates.first;
  }

  final Subsonic subsonic;

  /// The address set in Settings (empty: find it).
  final String saved;
  late String base;
  final String? token;
  final http.Client _http = http.Client();

  /// Whether the server answered the last [check], for the Settings row.
  final status = ValueNotifier(HubStatus.checking);

  static String _trim(String url) => url.trim().replaceAll(RegExp(r'/+$'), '');

  List<String> get candidates {
    final server = _trim(subsonic.server);
    final host = Uri.tryParse(server)?.host ?? '';
    return {
      if (saved.isNotEmpty) saved,
      '$server/finsuma',
      if (host.isNotEmpty) 'http://$host:3200',
    }.toList();
  }

  /// Finds the first address that answers /health, then checks that it accepts our sign-in.
  Future<HubStatus> check() => _checking ??= _check().whenComplete(() => _checking = null);

  /// The address search under way; requests wait for it instead of going to a guess.
  Future<HubStatus>? _checking;

  Future<HubStatus> _check() async {
    status.value = HubStatus.checking;
    for (final c in candidates) {
      try {
        final res = await _http.get(Uri.parse('$c/health')).timeout(const Duration(seconds: 5));
        if (res.statusCode != 200 || (jsonDecode(res.body) as Map)['ok'] != true) continue;
      } catch (_) {
        continue;
      }
      base = c;
      _quietUntil = DateTime.fromMillisecondsSinceEpoch(0);
      try {
        final res = await _http.get(Uri.parse('$c/settings'), headers: _headers).timeout(const Duration(seconds: 10));
        return status.value = res.statusCode == 401 ? HubStatus.signInRefused : HubStatus.connected;
      } catch (_) {
        return status.value = HubStatus.connected;
      }
    }
    return status.value = HubStatus.unreachable;
  }

  /// A refused request's reason, in words.
  static String _why(http.Response res) {
    if (res.statusCode == 401) return "the Satsuma server didn't accept your sign-in (check its token in Settings)";
    try {
      return (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['error']?.toString() ?? 'HTTP ${res.statusCode}';
    } catch (_) {
      return 'HTTP ${res.statusCode}';
    }
  }

  /// After a failure, stay quiet for a while instead of hammering a missing server.
  DateTime _quietUntil = DateTime.fromMillisecondsSinceEpoch(0);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'X-Subsonic-Auth': subsonic.credential,
        if (token != null && token!.isNotEmpty) 'X-Token': token!,
      };

  Future<dynamic> _req(String method, String path, [Object? body]) async {
    if (_checking != null) await _checking;
    if (DateTime.now().isBefore(_quietUntil)) return null;
    try {
      final req = http.Request(method, Uri.parse('$base$path'))
        ..headers.addAll(_headers);
      if (body != null) req.body = jsonEncode(body);
      final res = await http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 10)));
      if (res.statusCode == 401) status.value = HubStatus.signInRefused;
      if (res.statusCode != 200) throw Exception('hub $path: HTTP ${res.statusCode}');
      if (status.value != HubStatus.connected) status.value = HubStatus.connected;
      return jsonDecode(utf8.decode(res.bodyBytes));
    } on http.ClientException catch (_) {
      _away();
      return null;
    } on Exception catch (_) {
      if (status.value != HubStatus.signInRefused) _away();
      return null;
    }
  }

  /// Server away: back off briefly, then look for it again (the address may have changed).
  void _away() {
    _quietUntil = DateTime.now().add(const Duration(seconds: 30));
    if (status.value == HubStatus.connected) status.value = HubStatus.unreachable;
    Future.delayed(const Duration(seconds: 31), () {
      if (status.value == HubStatus.unreachable) check();
    });
  }

  /// Asks the server to look up missing artists and covers for downloaded songs.
  /// True: started; false: it was already running. Throws with the reason.
  Future<bool> fillMetadata() async {
    final res = await _http.post(Uri.parse('$base/metadata/fill'), headers: _headers).timeout(const Duration(seconds: 15));
    if (res.statusCode != 202) throw Exception(_why(res));
    return (jsonDecode(res.body) as Map)['started'] == true;
  }

  /// {running, total, scanned, fixed, finished?}
  Future<Map<String, dynamic>?> metadataStatus() async => await _req('GET', '/metadata/status') as Map<String, dynamic>?;

  /// Queue a YouTube/SoundCloud download. Throws with the server's reason when it refuses.
  /// [artist]/[title] override the tags the server would pick (only for a single song).
  Future<void> download(String url, String mode, {String? artist, String? title}) async {
    final res = await _http
        .post(Uri.parse('$base/download'),
            headers: _headers, body: jsonEncode({'url': url, 'mode': mode, 'artist': ?artist, 'title': ?title}))
        .timeout(const Duration(seconds: 15));
    if (res.statusCode >= 300) throw Exception(_why(res));
  }

  /// What a single YouTube/SoundCloud link would be saved as: {artist, title, album, thumbnail}.
  Future<Map<String, dynamic>> preview(String url) async {
    final res = await _http.get(Uri.parse('$base/preview').replace(queryParameters: {'url': url}), headers: _headers).timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) throw Exception(_why(res));
    return jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
  }

  /// Download jobs, newest first: {id, url, mode, status (queued|running|done|failed), title, progress, error}.
  /// Peak levels (0-1) of a song for the waveform seek bar; null when the server can't make them.
  Future<List<double>?> waveform(String songId) async {
    if (_checking != null) await _checking;
    try {
      final res = await _http.get(Uri.parse('$base/waveform').replace(queryParameters: {'id': songId}), headers: _headers).timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) return null;
      return [for (final p in (jsonDecode(res.body)['peaks'] as List)) (p as num).toDouble()];
    } catch (_) {
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> jobs() async {
    final res = await _http.get(Uri.parse('$base/jobs'), headers: _headers).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) throw Exception(_why(res));
    return [for (final j in (jsonDecode(utf8.decode(res.bodyBytes))['jobs'] as List)) j as Map<String, dynamic>];
  }

  Future<void> putDevice(String id, Map<String, dynamic> state) => _req('PUT', '/devices/${Uri.encodeComponent(id)}', state);

  /// Control another device (it picks the command up within a second or two).
  Future<bool> sendCommand(String deviceId, String cmd, [Object? value]) async =>
      await _req('POST', '/devices/${Uri.encodeComponent(deviceId)}/command', {'cmd': cmd, 'value': ?value}) != null;

  /// This device's remote commands, waiting up to 25 s for one. Null when the hub is away.
  Future<List<Map<String, dynamic>>?> takeCommands(String deviceId) async {
    if (_checking != null) await _checking;
    if (DateTime.now().isBefore(_quietUntil)) return null;
    try {
      final res = await _http
          .get(Uri.parse('$base/devices/${Uri.encodeComponent(deviceId)}/commands?wait=25'), headers: _headers)
          .timeout(const Duration(seconds: 35));
      if (res.statusCode != 200) return null;
      return [for (final c in jsonDecode(utf8.decode(res.bodyBytes))['commands'] as List) c as Map<String, dynamic>];
    } catch (_) {
      return null;
    }
  }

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

  /// Playlist ratings, pins, covers and song sorts: {id: {rating?, pinned?, favorite?, cover?, sort?}}.
  Future<Map<String, dynamic>> playlistPrefs() async =>
      ((await _req('GET', '/prefs'))?['playlists'] as Map<String, dynamic>?) ?? const {};

  /// Throws when the Satsuma server did not take it.
  Future<void> setPlaylistPref(Playlist p) async {
    _quietUntil = DateTime.fromMillisecondsSinceEpoch(0); // a user action: try now, even after a failure
    final r = await _req('PUT', '/prefs/playlists/${Uri.encodeComponent(p.id)}', {
      'rating': p.rating,
      'pinned': p.pinned,
      'cover': p.cover,
      'sort': p.sort == null ? null : {'by': p.sort!.$1, 'asc': p.sort!.$2},
    });
    if (r == null) throw Exception('Satsuma server did not answer');
  }

  /// Deletes song files from the music folder (Navidrome admins only; needs their Navidrome
  /// session). Returns the ids that were deleted. Throws with the server's reason.
  Future<List<String>> deleteSongs(List<String> ids, String jwt) async {
    final res = await _http
        .post(Uri.parse('$base/library/delete'), headers: {..._headers, 'X-ND-Authorization': jwt}, body: jsonEncode({'ids': ids}))
        .timeout(const Duration(seconds: 60));
    // An older Satsuma server has no delete route and answers "not found".
    if (res.statusCode == 404) throw Exception('Your Satsuma server is too old to delete songs. Update it (see its README), then try again.');
    if (res.statusCode != 200) throw Exception(_why(res));
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map;
    return [for (final id in j['deleted'] as List) '$id'];
  }

  Future<Map<String, dynamic>?> settings() async => (await _req('GET', '/settings'))?['settings'] as Map<String, dynamic>?;

  Future<void> putSettings(Map<String, dynamic> changes) => _req('PUT', '/settings', changes);
}
