import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// Thrown when Navidrome wants a fresh password sign-in (no session, or it expired).
class NeedsSignIn implements Exception {
  @override
  String toString() => 'Sign in to Navidrome again';
}

/// Navidrome's own API (/api), for what Subsonic can't do: smart playlists and playlist images.
/// It needs a Navidrome session (a JWT from a password sign-in). Navidrome sends a renewed one
/// with every answer, so the session lasts as long as the app keeps using it.
class NavidromeApi {
  NavidromeApi(this.server, this.jwt, this.onToken, {this.renew});

  final String server;
  String? jwt;
  final void Function(String? jwt) onToken;

  /// Gets a new session quietly (from the password in the system keychain); null when it can't.
  final Future<String?> Function()? renew;
  final http.Client _http = http.Client();

  bool get signedIn => jwt != null;

  /// From the session's claims ("adm"); null when there is no session to tell.
  bool? get isAdmin {
    final parts = jwt?.split('.');
    if (parts == null || parts.length != 3) return null;
    try {
      return (jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(parts[1])))) as Map)['adm'] == true;
    } catch (_) {
      return null;
    }
  }

  /// A new session from a password. Returns null when the server is not Navidrome.
  static Future<String?> signIn(String server, String user, String password) async {
    try {
      final res = await http
          .post(Uri.parse('$server/auth/login'),
              headers: {'Content-Type': 'application/json'}, body: jsonEncode({'username': user, 'password': password}))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      return (jsonDecode(utf8.decode(res.bodyBytes)) as Map)['token'] as String?;
    } catch (_) {
      return null;
    }
  }

  void _takeHeader(http.BaseResponse res) {
    final next = res.headers['x-nd-authorization'];
    if (next != null && next.isNotEmpty && next != jwt) {
      jwt = next.replaceFirst('Bearer ', '');
      onToken(jwt);
    }
  }

  /// The current session for other services (Satsuma server), renewing it when needed.
  Future<String> session() async {
    await touch();
    if (jwt == null && !await _renew()) throw NeedsSignIn();
    return jwt!;
  }

  /// A new session from the keychain password, when there is one.
  Future<bool> _renew() async {
    final next = await renew?.call();
    if (next == null) return false;
    jwt = next;
    onToken(next);
    return true;
  }

  Future<dynamic> _send(http.BaseRequest Function() make) async {
    if (jwt == null && !await _renew()) throw NeedsSignIn();
    var res = await _once(make());
    if (res.statusCode == 401 && await _renew()) res = await _once(make());
    if (res.statusCode == 401) {
      jwt = null;
      onToken(null);
      throw NeedsSignIn();
    }
    _takeHeader(res);
    if (res.statusCode == 404 || res.statusCode == 405) throw Exception('This needs a newer Navidrome (0.61 or later)');
    if (res.statusCode >= 300) throw Exception('Navidrome: HTTP ${res.statusCode}');
    return res.body.isEmpty ? null : jsonDecode(utf8.decode(res.bodyBytes));
  }

  Future<http.Response> _once(http.BaseRequest req) async {
    req.headers['x-nd-authorization'] = 'Bearer $jwt';
    return http.Response.fromStream(await _http.send(req).timeout(const Duration(seconds: 30)));
  }

  Future<dynamic> _json(String method, String path, [Object? body]) => _send(() {
        final req = http.Request(method, Uri.parse('$server/api/$path'));
        if (body != null) {
          req.headers['Content-Type'] = 'application/json';
          req.body = jsonEncode(body);
        }
        return req;
      });

  /// Keeps the session fresh (call on start).
  Future<void> touch() async {
    try {
      await _json('GET', 'playlist?_end=1');
    } catch (_) {}
  }

  /// Ids of the user's smart playlists, with their rules.
  Future<Map<String, Map<String, dynamic>>> smartPlaylists() async {
    final list = await _json('GET', 'playlist?_end=1000') as List;
    return {
      for (final p in list)
        if ((p as Map)['rules'] is Map) '${p['id']}': (p['rules'] as Map).cast<String, dynamic>(),
    };
  }

  Future<Map<String, dynamic>> playlist(String id) async => (await _json('GET', 'playlist/$id') as Map).cast<String, dynamic>();

  Future<String> createSmartPlaylist(String name, Map<String, dynamic> rules, {String comment = '', bool public = false}) async =>
      '${(await _json('POST', 'playlist', {'name': name, 'comment': comment, 'public': public, 'rules': rules}) as Map)['id']}';

  /// Saves new rules (and name) on a smart playlist, keeping its other fields.
  Future<void> updateSmartPlaylist(String id, String name, Map<String, dynamic> rules) async {
    final p = await playlist(id);
    await _json('PUT', 'playlist/$id', {
      'name': name,
      'comment': p['comment'] ?? '',
      'public': p['public'] ?? false,
      'ownerId': p['ownerId'],
      'sync': p['sync'] ?? false,
      'rules': rules,
    });
  }

  /// Navidrome 0.61+: a custom image for a playlist.
  Future<void> uploadPlaylistImage(String id, Uint8List bytes) async {
    await _send(() => http.MultipartRequest('POST', Uri.parse('$server/api/playlist/$id/image'))
      ..files.add(http.MultipartFile.fromBytes('image', bytes, filename: 'image')));
  }

  Future<void> deletePlaylistImage(String id) => _json('DELETE', 'playlist/$id/image');
}

/// A smart playlist rule field: its Navidrome name, label and kind of value.
typedef RuleField = ({String id, String label, String kind});

/// The fields the rule editor offers (the useful part of 1.2's list). kind: text, number,
/// bool, date or playlist.
const ruleFields = <RuleField>[
  (id: 'title', label: 'Title', kind: 'text'),
  (id: 'artist', label: 'Artist', kind: 'text'),
  (id: 'albumartist', label: 'Album Artist', kind: 'text'),
  (id: 'album', label: 'Album', kind: 'text'),
  (id: 'genre', label: 'Genre', kind: 'text'),
  (id: 'year', label: 'Year', kind: 'number'),
  (id: 'rating', label: 'Rating', kind: 'number'),
  (id: 'loved', label: 'Is Favorite', kind: 'bool'),
  (id: 'playcount', label: 'Play Count', kind: 'number'),
  (id: 'lastplayed', label: 'Date Last Played', kind: 'date'),
  (id: 'dateadded', label: 'Date Added', kind: 'date'),
  (id: 'duration', label: 'Duration (seconds)', kind: 'number'),
  (id: 'bpm', label: 'BPM', kind: 'number'),
  (id: 'bitrate', label: 'Bitrate', kind: 'number'),
  (id: 'filetype', label: 'File Type', kind: 'text'),
  (id: 'filepath', label: 'File Path', kind: 'text'),
  (id: 'comment', label: 'Comment', kind: 'text'),
  (id: 'compilation', label: 'Is Compilation', kind: 'bool'),
  (id: 'id', label: 'Playlist', kind: 'playlist'),
];

/// Operators per kind of field: (Navidrome name, label).
const ruleOperators = <String, List<(String, String)>>{
  'text': [('is', 'is'), ('isNot', 'is not'), ('contains', 'contains'), ('notContains', 'does not contain'), ('startsWith', 'starts with'), ('endsWith', 'ends with')],
  'number': [('is', 'is'), ('isNot', 'is not'), ('gt', 'is greater than'), ('lt', 'is less than'), ('inTheRange', 'is in the range')],
  'bool': [('is', 'is'), ('isNot', 'is not')],
  'date': [('inTheLast', 'in the last (days)'), ('notInTheLast', 'not in the last (days)'), ('before', 'is before'), ('after', 'is after')],
  'playlist': [('inPlaylist', 'is in'), ('notInPlaylist', 'is not in')],
};

RuleField ruleField(String id) => ruleFields.firstWhere((f) => f.id == id, orElse: () => (id: id, label: id, kind: 'text'));

/// One rule: field, operator and value (text as typed; [value2] for ranges).
class SmartRule {
  SmartRule({this.field = 'artist', this.op = 'is', this.value = '', this.value2 = ''});
  String field, op, value, value2;
}

/// A group of rules matched all or any, with nested groups (1.2's query builder).
class SmartGroup {
  SmartGroup({this.any = false, List<SmartRule>? rules, List<SmartGroup>? groups})
      : rules = rules ?? [],
        groups = groups ?? [];
  bool any;
  final List<SmartRule> rules;
  final List<SmartGroup> groups;

  Map<String, dynamic> toJson() {
    Object? value(SmartRule r) {
      final kind = ruleField(r.field).kind;
      num? n(String s) => num.tryParse(s.trim());
      if (kind == 'bool') return r.value != 'false';
      if (r.op == 'inTheRange') return [n(r.value) ?? 0, n(r.value2) ?? 0];
      if (kind == 'number' || r.op == 'inTheLast' || r.op == 'notInTheLast') return n(r.value) ?? 0;
      return r.value.trim();
    }

    return {
      any ? 'any' : 'all': [
        for (final r in rules)
          {r.op: {r.field: value(r)}},
        for (final g in groups) g.toJson(),
      ],
    };
  }

  /// Reads Navidrome rules back; unknown parts are kept as text rules.
  static SmartGroup fromJson(Map<String, dynamic> j) {
    final any = j.containsKey('any');
    final g = SmartGroup(any: any);
    for (final item in (j[any ? 'any' : 'all'] as List? ?? const [])) {
      final m = (item as Map).cast<String, dynamic>();
      if (m.containsKey('all') || m.containsKey('any')) {
        g.groups.add(fromJson(m));
        continue;
      }
      final op = m.keys.first;
      final inner = (m[op] as Map).cast<String, dynamic>();
      final field = inner.keys.first;
      final v = inner[field];
      g.rules.add(SmartRule(
        field: field,
        op: op,
        value: v is List ? '${v.first}' : '$v',
        value2: v is List && v.length > 1 ? '${v[1]}' : '',
      ));
    }
    return g;
  }
}

/// Sort choices for a smart playlist: (Navidrome field, label).
const smartSorts = <(String, String)>[
  ('dateadded', 'Date Added'),
  ('title', 'Title'),
  ('artist', 'Artist'),
  ('album', 'Album'),
  ('year', 'Year'),
  ('rating', 'Rating'),
  ('playcount', 'Play Count'),
  ('lastplayed', 'Date Last Played'),
  ('random', 'Random'),
];
