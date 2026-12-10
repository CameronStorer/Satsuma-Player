import 'dart:convert';

import 'models.dart';

/// 1.2's Player Filters (Settings > Playback): songs matching any enabled filter are left out of
/// anything added to the queue.
class PlayerFilter {
  PlayerFilter({this.field = 'name', this.operator = 'contains', this.value = '', this.enabled = true});

  String field;
  String operator;
  String value;
  bool enabled;

  /// Field id -> label, as 1.2 names them.
  static const fields = {
    'name': 'Title',
    'artist': 'Artist',
    'album': 'Album',
    'genre': 'Genre',
    'duration': 'Duration (seconds)',
    'year': 'Year',
    'playCount': 'Play count',
    'rating': 'Rating',
    'favorite': 'Favorite',
  };

  static const textOps = {
    'is': 'is',
    'isNot': 'is not',
    'contains': 'contains',
    'notContains': 'does not contain',
    'startsWith': 'starts with',
    'endsWith': 'ends with',
    'regex': 'matches regex',
  };
  static const numberOps = {'is': 'is', 'isNot': 'is not', 'gt': 'is greater than', 'lt': 'is less than', 'inTheRange': 'is in the range'};
  static const boolOps = {'is': 'is'};

  static Map<String, String> opsFor(String field) => switch (field) {
        'duration' || 'year' || 'playCount' || 'rating' => numberOps,
        'favorite' => boolOps,
        _ => textOps,
      };

  bool matches(Song s) {
    if (!enabled) return false;
    final v = value.trim();
    if (v.isEmpty && field != 'favorite') return false;
    switch (field) {
      case 'favorite':
        return s.starred == (v != 'false');
      case 'duration' || 'year' || 'playCount' || 'rating':
        final n = switch (field) { 'duration' => s.duration, 'year' => s.year ?? 0, 'playCount' => s.playCount, _ => s.rating };
        final parts = v.split(RegExp(r'[\s,-]+')).map(num.tryParse).whereType<num>().toList();
        if (parts.isEmpty) return false;
        return switch (operator) {
          'isNot' => n != parts[0],
          'gt' => n > parts[0],
          'lt' => n < parts[0],
          'inTheRange' => parts.length > 1 && n >= parts[0] && n <= parts[1],
          _ => n == parts[0],
        };
      default:
        final text = switch (field) { 'artist' => s.artist, 'album' => s.album, 'genre' => s.genre ?? '', _ => s.title }.toLowerCase();
        final q = v.toLowerCase();
        return switch (operator) {
          'is' => text == q,
          'isNot' => text != q,
          'notContains' => !text.contains(q),
          'startsWith' => text.startsWith(q),
          'endsWith' => text.endsWith(q),
          'regex' => (RegExp(v, caseSensitive: false).hasMatch(text)),
          _ => text.contains(q),
        };
    }
  }

  Map<String, dynamic> toJson() => {'field': field, 'operator': operator, 'value': value, 'isEnabled': enabled};

  factory PlayerFilter.fromJson(Map<String, dynamic> j) =>
      PlayerFilter(field: '${j['field'] ?? 'name'}', operator: '${j['operator'] ?? 'contains'}', value: '${j['value'] ?? ''}', enabled: j['isEnabled'] != false);

  static List<PlayerFilter> decode(String json) {
    try {
      return [for (final f in jsonDecode(json) as List) PlayerFilter.fromJson(f as Map<String, dynamic>)];
    } catch (_) {
      return [];
    }
  }

  static String encode(List<PlayerFilter> filters) => jsonEncode([for (final f in filters) f.toJson()]);

  /// The engine's exclude test, or null with no filter on. A bad regex matches nothing.
  static bool Function(Song)? matcher(String json) {
    final on = decode(json).where((f) => f.enabled).toList();
    if (on.isEmpty) return null;
    return (s) => on.any((f) {
          try {
            return f.matches(s);
          } on FormatException {
            return false;
          }
        });
  }
}
