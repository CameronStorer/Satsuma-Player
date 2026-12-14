import 'models.dart';

/// The search boxes on the list pages: every word of the query has to appear somewhere in the
/// item's text, case ignored, so "beatles help" finds Help! by The Beatles.
bool matchesQuery(String text, String query) => _matches(text.toLowerCase(), query.toLowerCase());

bool _matches(String lower, String lowerQuery) => lowerQuery.split(' ').every((w) => w.isEmpty || lower.contains(w));

/// Everything a song can be found by.
String songSearchText(Song s) => '${s.title} ${s.artist} ${s.album} ${s.genre ?? ''} ${s.year ?? ''}';

/// Everything an album can be found by, without its songs (see [LibrarySearchIndex]).
String albumSearchText(Album a) => '${a.name} ${a.artist} ${a.genre ?? ''} ${a.year ?? ''}';

/// The text of every song, gathered by album, artist and genre, so a search finds an album by a
/// song on it and an artist or genre by any of their albums or songs.
class LibrarySearchIndex {
  LibrarySearchIndex._(List<Song> songs) {
    final albums = <String, StringBuffer>{}, artists = <String, StringBuffer>{}, genres = <String, StringBuffer>{};
    for (final s in songs) {
      final t = ' ${songSearchText(s).toLowerCase()}';
      if (s.albumId != null) (albums[s.albumId!] ??= StringBuffer()).write(t);
      if (s.artistId != null) (artists[s.artistId!] ??= StringBuffer()).write(t);
      if (s.genre != null) (genres[s.genre!] ??= StringBuffer()).write(t);
    }
    _albums = albums.map((k, b) => MapEntry(k, b.toString()));
    _artists = artists.map((k, b) => MapEntry(k, b.toString()));
    _genres = genres.map((k, b) => MapEntry(k, b.toString()));
  }

  static final _built = Expando<LibrarySearchIndex>();

  /// The index of [songs], built once per list.
  static LibrarySearchIndex of(List<Song> songs) => _built[songs] ??= LibrarySearchIndex._(songs);

  late final Map<String, String> _albums, _artists, _genres;

  /// Whether a song on album [id] matches [query].
  bool album(String? id, String query) => _matches(_albums[id] ?? '', query.toLowerCase());
  bool artist(String? id, String query) => _matches(_artists[id] ?? '', query.toLowerCase());
  bool genre(String? name, String query) => _matches(_genres[name] ?? '', query.toLowerCase());
}
