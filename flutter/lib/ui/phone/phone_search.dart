import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../nav.dart';
import '../screens.dart' show albumEntry, artistEntry;
import '../widgets.dart';
import 'phone_pages.dart' show PhoneRow, songLine;
import 'phone_theme.dart';

/// The 1.2 Android search (fragment_search.xml): a search bar, recent searches while empty, then
/// All / Songs / Albums / Artists chips over Artists, Albums and Songs sections.
class PhoneSearch extends StatefulWidget {
  const PhoneSearch({super.key, required this.app});
  final AppState app;
  @override
  State<PhoneSearch> createState() => _PhoneSearchState();
}

class _PhoneSearchState extends State<PhoneSearch> {
  final _text = TextEditingController();
  Timer? _debounce;
  String _query = '';
  String _filter = 'all';
  Future<({List<Artist> artists, List<Album> albums, List<Song> songs})>? _results;

  List<String> get _recent => widget.app.prefs.getStringList('recentSearches') ?? const [];

  /// As shown: newest first, or A-Z with "Sort recent searches chronologically" off.
  List<String> get _shownRecent => widget.app.get<bool>('recentChronological') ? _recent : ([..._recent]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())));

  void _remember(String q) {
    final list = [q, ..._recent.where((r) => r != q)].take(10).toList();
    widget.app.prefs.setStringList('recentSearches', list);
  }

  void _search(String q, {bool now = false}) {
    _debounce?.cancel();
    void run() => setState(() {
          _query = q.trim();
          _results = _query.length < 2 ? null : widget.app.subsonic!.searchAll(_query);
        });
    now ? run() : _debounce = Timer(const Duration(milliseconds: 350), run);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _text.dispose();
    super.dispose();
  }

  Widget _title(String t) => Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: Text(t, style: PhoneText.titleLarge));

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final nav = NavScope.of(context);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 4),
        child: Row(children: [
          IconButton(icon: const Icon(Icons.arrow_back), onPressed: nav.back),
          Expanded(
            child: SearchBar(
              controller: _text,
              autoFocus: true,
              hintText: 'Search title, artists or albums',
              leading: const Icon(Icons.search),
              trailing: [if (_text.text.isNotEmpty) IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() {
                    _text.clear();
                    _search('', now: true);
                  }))],
              onChanged: _search,
              onSubmitted: (q) {
                _remember(q.trim());
                _search(q, now: true);
              },
            ),
          ),
        ]),
      ),
      Expanded(
        child: _results == null
            ? ListView(children: [
                for (final r in _shownRecent)
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(r),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => setState(() => app.prefs.setStringList('recentSearches', _recent.where((x) => x != r).toList())),
                    ),
                    onTap: () {
                      _text.text = r;
                      _search(r, now: true);
                    },
                  ),
              ])
            : FutureBuilder(
                future: _results,
                builder: (context, snap) {
                  if (!snap.hasData) return const Center(child: CircularProgressIndicator());
                  final r = snap.data!;
                  bool show(String k) => _filter == 'all' || _filter == k;
                  if (r.artists.isEmpty && r.albums.isEmpty && r.songs.isEmpty) {
                    return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.search_off, size: 48, color: PhoneText.subtitle),
                      SizedBox(height: 8),
                      Text('No results.', style: PhoneText.titleLarge),
                    ]));
                  }
                  return ListView(children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(children: [
                        for (final (k, l) in const [('all', 'All'), ('songs', 'Songs'), ('albums', 'Albums'), ('artists', 'Artists')])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(label: Text(l), selected: _filter == k, onSelected: (_) => setState(() => _filter = k)),
                          ),
                      ]),
                    ),
                    if (show('artists') && r.artists.isNotEmpty) ...[
                      _title('Artists'),
                      SizedBox(
                        height: 130,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: r.artists.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (context, i) => InkWell(
                            onTap: () {
                              _remember(_query);
                              nav.open(artistEntry(app, r.artists[i].id, r.artists[i].name));
                            },
                            child: SizedBox(
                              width: 96,
                              child: Column(children: [
                                Cover(app, r.artists[i].coverArt, size: 96, radius: 48),
                                const SizedBox(height: 6),
                                Text(r.artists[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (show('albums') && r.albums.isNotEmpty) ...[
                      _title('Albums'),
                      SizedBox(
                        height: 180,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          itemCount: r.albums.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (context, i) => InkWell(
                            onTap: () {
                              _remember(_query);
                              nav.open(albumEntry(app, r.albums[i]));
                            },
                            onLongPress: () => showAlbumMenu(context, app, r.albums[i], Offset.zero),
                            child: SizedBox(
                              width: 130,
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Cover(app, r.albums[i].coverArt, size: 130, radius: 6),
                                const SizedBox(height: 8),
                                Text(r.albums[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium),
                                Text(r.albums[i].artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelSmall),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (show('songs') && r.songs.isNotEmpty) ...[
                      _title('Songs'),
                      for (final (i, s) in r.songs.indexed)
                        PhoneRow(
                          image: Cover(app, s.coverArt, size: 52),
                          title: s.title,
                          subtitle: songLine(app, s),
                          onTap: () {
                            _remember(_query);
                            app.engine!.setQueue(r.songs, i);
                          },
                          onMenu: (at) => showSongMenu(context, app, s, at),
                        ),
                    ],
                    const SizedBox(height: 16),
                  ]);
                },
              ),
      ),
    ]);
  }
}
