import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'subsonic.dart';

class LyricLine {
  LyricLine(this.text, [this.at]);
  final String text;

  /// When the line starts; null for unsynced lyrics.
  final Duration? at;
}

class Lyrics {
  Lyrics(this.lines, this.source);
  final List<LyricLine> lines;
  final String source;
  bool get synced => lines.isNotEmpty && lines.first.at != null;

  /// The line playing at [pos], or -1 before the first one.
  int lineAt(Duration pos) {
    if (!synced) return -1;
    var i = -1;
    while (i + 1 < lines.length && lines[i + 1].at! <= pos) {
      i++;
    }
    return i;
  }
}

/// Lyrics from the music server (embedded or .lrc files, via OpenSubsonic), else LRCLIB,
/// like the 1.2 desktop app. Remembered per song for the session.
class LyricsService {
  LyricsService(this.subsonic);
  final Subsonic subsonic;
  final _cache = <String, Future<Lyrics?>>{};

  /// False: only the music server's lyrics (Find lyrics online off, or on mobile data with
  /// Extras on Wi-Fi only).
  bool Function() online = () => true;

  /// Look the song up again next time (1.2's Refresh).
  void forget(Song s) => _cache.remove(s.id);

  Future<Lyrics?> forSong(Song s) => _cache.putIfAbsent(s.id, () async {
        try {
          return await _server(s) ?? (online() ? await _lrclib(s) : null);
        } catch (_) {
          _cache.remove(s.id); // try again next time
          return null;
        }
      });

  Future<Lyrics?> _server(Song s) async {
    final Map<String, dynamic> r;
    try {
      r = await subsonic.call('getLyricsBySongId', {'id': s.id});
    } on SubsonicException {
      return null;
    }
    final list = [for (final l in (r['lyricsList']?['structuredLyrics'] as List? ?? const [])) l as Map<String, dynamic>];
    if (list.isEmpty) return null;
    final best = list.firstWhere((l) => l['synced'] == true, orElse: () => list.first);
    final synced = best['synced'] == true;
    final lines = [
      for (final l in (best['line'] as List? ?? const []))
        LyricLine('${l['value'] ?? ''}', synced ? Duration(milliseconds: (l['start'] as num? ?? 0).toInt()) : null),
    ];
    return lines.isEmpty ? null : Lyrics(lines, 'Music server');
  }

  Future<Lyrics?> _lrclib(Song s) async {
    final uri = Uri.https('lrclib.net', '/api/get', {
      'track_name': s.title,
      'artist_name': s.artist,
      if (s.album.isNotEmpty) 'album_name': s.album,
      if (s.duration > 0) 'duration': '${s.duration}',
    });
    final res = await http.get(uri, headers: {'User-Agent': 'Satsuma Player'}).timeout(const Duration(seconds: 10));
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw Exception('lrclib ${res.statusCode}');
    final j = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final synced = j['syncedLyrics'] as String?;
    if (synced != null && synced.trim().isNotEmpty) return Lyrics(parseLrc(synced), 'LRCLIB');
    final plain = j['plainLyrics'] as String?;
    if (plain == null || plain.trim().isEmpty) return null;
    return Lyrics([for (final l in plain.split('\n')) LyricLine(l)], 'LRCLIB');
  }
}

final _stamp = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\]');

/// "[01:02.50]words" lines; a line with several stamps repeats.
List<LyricLine> parseLrc(String lrc) {
  final out = <LyricLine>[];
  for (final raw in lrc.split('\n')) {
    final stamps = _stamp.allMatches(raw).toList();
    if (stamps.isEmpty) continue;
    final text = raw.substring(stamps.last.end).trim();
    for (final m in stamps) {
      final ms = (int.parse(m[1]!) * 60000 + double.parse(m[2]!) * 1000).round();
      out.add(LyricLine(text, Duration(milliseconds: ms)));
    }
  }
  return out..sort((a, b) => a.at!.compareTo(b.at!));
}
