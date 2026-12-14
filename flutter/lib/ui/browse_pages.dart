import 'dart:math';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/search.dart';
import 'library_pages.dart';
import 'nav.dart';
import 'screens.dart';
import 'theme.dart';
import 'track_table.dart';
import 'widgets.dart';

/// The 1.2 pages that are off in the sidebar by default (Settings > Sidebar configuration):
/// Artists, Genres and Folders.

Color get _line => SatsumaColors.raised;

/// A simple list page: header, toolbar with sort, order, refresh and the grid/table toggle.
class _BrowsePage<T> extends StatefulWidget {
  const _BrowsePage({
    super.key,
    required this.app,
    required this.title,
    required this.load,
    required this.sorts,
    required this.sort,
    required this.match,
    required this.grid,
    required this.table,
    this.onPlay,
    this.gridFirst = true,
  });
  final AppState app;
  final String title;
  final Future<List<T>> Function() load;
  final List<(String, String)> sorts;
  final List<T> Function(List<T> items, String sort) sort;

  /// Whether [item] matches the search; [index] (once the tracks load) also matches its songs.
  final bool Function(T item, String query, LibrarySearchIndex? index) match;
  final Widget Function(List<T> items) grid;
  final Widget Function(List<T> items) table;
  final void Function(List<T> items)? onPlay;
  final bool gridFirst;

  @override
  State<_BrowsePage<T>> createState() => _BrowsePageState<T>();
}

class _BrowsePageState<T> extends State<_BrowsePage<T>> {
  late Future<List<T>> _items = widget.load();
  late final _view = widget.app.listView(widget.title.toLowerCase());
  late String _sort = _view['sort'] as String? ?? widget.sorts.first.$1;
  late bool _asc = _view['asc'] as bool? ?? true;
  String _query = '';
  late bool _grid = widget.gridFirst;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<T>>(
    future: _items,
    builder: (context, snap) {
      widget.app.setListView(widget.title.toLowerCase(), {'sort': _sort, 'asc': _asc});
      final q = _query;
      final index = q.isEmpty
          ? null
          : librarySearchIndex(widget.app, () {
              if (mounted) setState(() {});
            });
      var shown = widget.sort([
        for (final i in snap.data ?? <T>[])
          if (q.isEmpty || widget.match(i, q, index)) i,
      ], _sort);
      if (!_asc) shown = shown.reversed.toList();
      return ListPageFrame(
        header: PageHeaderBar(
          title: widget.title,
          count: snap.hasData ? shown.length : null,
          onPlay: widget.onPlay == null || shown.isEmpty ? null : () => widget.onPlay!(shown),
          search: PageSearch(query: _query, onChanged: (v) => setState(() => _query = v)),
        ),
        toolbar: ListToolbar(
          left: [
            SortMenu(sorts: widget.sorts, value: _sort, onChanged: (s) => setState(() => _sort = s)),
            ListToolbar.divider,
            ToolIcon(icon: _asc ? LucideIcons.arrowUpNarrowWide : LucideIcons.arrowDownWideNarrow, tooltip: _asc ? 'Ascending' : 'Descending', onTap: () => setState(() => _asc = !_asc)),
            const SizedBox(width: 10),
            ToolIcon(icon: LucideIcons.rotateCw, tooltip: 'Refresh', onTap: () => setState(() => _items = widget.load())),
          ],
          right: [ToolIcon(icon: _grid ? LucideIcons.layoutGrid : LucideIcons.table, tooltip: _grid ? 'Grid' : 'Table', onTap: () => setState(() => _grid = !_grid))],
        ),
        body: snap.hasError
            ? Center(child: Text('Could not load ${widget.title.toLowerCase()}', style: mutedText(context, size: 14)))
            : !snap.hasData
            ? LoadingSkeleton(grid: _grid)
            : shown.isEmpty
            ? Center(child: Text('Nothing here', style: mutedText(context, size: 14)))
            : _grid
            ? widget.grid(shown)
            : widget.table(shown),
      );
    },
  );
}

/// Cards in rows, about [maxWidth] wide each.
Widget _cardGrid(int count, double maxWidth, double textHeight, Widget Function(BuildContext, int, double) card) => LayoutBuilder(
  builder: (context, box) {
    const gap = 16.0;
    final width = box.maxWidth - 28;
    final per = max(1, ((width + gap) / (maxWidth + gap)).ceil());
    final w = (width - (per - 1) * gap) / per;
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(8, 12, 20, 24),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: per, crossAxisSpacing: gap, mainAxisSpacing: 16, childAspectRatio: w / (w + textHeight)),
      itemCount: count,
      itemBuilder: (context, i) => card(context, i, w),
    );
  },
);

/// A table with a header row and 56 px rows; [cells] gives each row's (flex, text) cells.
Widget _table(BuildContext context, List<(int, String)> head, int count, List<(int, String)> Function(int i) cells, void Function(int i) onTap, {Widget Function(int i)? lead}) {
  const style = TextStyle(fontSize: 13);
  final muted = mutedText(context, size: 14);
  return Column(
    children: [
      Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: _line)),
        ),
        child: Row(
          children: [
            const SizedBox(
              width: 40,
              child: Center(child: Text('#', style: style)),
            ),
            const SizedBox(width: 16),
            for (final (flex, label) in head)
              Expanded(
                flex: flex,
                child: Text(label, style: style),
              ),
          ],
        ),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: count,
          itemExtent: 56,
          itemBuilder: (context, i) => InkWell(
            onTap: () => onTap(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    child: Center(child: Text('${i + 1}', style: muted)),
                  ),
                  const SizedBox(width: 16),
                  for (final (j, (flex, text)) in cells(i).indexed)
                    Expanded(
                      flex: flex,
                      child: Row(
                        children: [
                          if (j == 0 && lead != null) ...[lead(i), const SizedBox(width: 10)],
                          Expanded(
                            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: j == 0 ? const TextStyle(fontSize: 14) : muted),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class ArtistsScreen extends StatelessWidget {
  const ArtistsScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    void open(BuildContext context, Artist a) => NavScope.of(context).open(artistEntry(app, a.id, a.name));
    return _BrowsePage<Artist>(
      app: app,
      title: 'Artists',
      load: app.subsonic!.artists,
      sorts: const [('name', 'Name'), ('albums', 'Album count'), ('random', 'Random')],
      sort: (items, sort) => switch (sort) {
        'albums' => [...items]..sort((a, b) => a.albumCount.compareTo(b.albumCount)),
        'random' => [...items]..shuffle(),
        _ => [...items]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      },
      match: (a, q, index) => matchesQuery(a.name, q) || (index?.artist(a.id, q) ?? false),
      grid: (items) => _cardGrid(items.length, 220, 60, (context, i, w) {
        final a = items[i];
        return MediaCard(
          width: w,
          image: Cover(app, a.coverArt ?? 'ar-${a.id}', size: w, radius: 5),
          title: a.name,
          subtitle: count(a.albumCount, 'album'),
          onTap: () => open(context, a),
          onPlay: (how) async => playSongs(app, await app.subsonic!.artistSongs(a.id), how),
        );
      }),
      table: (items) => Builder(
        builder: (context) => _table(
          context,
          const [(3, 'NAME'), (1, 'ALBUMS')],
          items.length,
          (i) => [(3, items[i].name), (1, '${items[i].albumCount}')],
          (i) => open(context, items[i]),
          lead: (i) => Cover(app, items[i].coverArt ?? 'ar-${items[i].id}', size: 40, radius: 20),
        ),
      ),
    );
  }
}

typedef _Genre = ({String name, int songs, int albums});

class GenresScreen extends StatelessWidget {
  const GenresScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    void open(BuildContext context, _Genre g) => NavScope.of(context).open(NavEntry('genres', (_) => GenreScreen(app: app, genre: g.name)));
    return _BrowsePage<_Genre>(
      app: app,
      title: 'Genres',
      load: app.subsonic!.genreList,
      gridFirst: false,
      sorts: const [('name', 'Name'), ('songs', 'Song count'), ('albums', 'Album count')],
      sort: (items, sort) => switch (sort) {
        'songs' => [...items]..sort((a, b) => a.songs.compareTo(b.songs)),
        'albums' => [...items]..sort((a, b) => a.albums.compareTo(b.albums)),
        _ => [...items]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      },
      match: (g, q, index) => matchesQuery(g.name, q) || (index?.genre(g.name, q) ?? false),
      onPlay: (items) async => app.engine!.setQueue(await app.subsonic!.random(size: 100, genre: items.first.name), 0),
      grid: (items) => _cardGrid(items.length, 220, 0, (context, i, w) {
        final g = items[i];
        final hue = (g.name.hashCode % 360).abs().toDouble();
        return InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () => open(context, g),
          child: Container(
            decoration: BoxDecoration(color: HSLColor.fromAHSL(1, hue, 0.45, 0.32).toColor(), borderRadius: BorderRadius.circular(5)),
            padding: const EdgeInsets.all(14),
            alignment: Alignment.bottomLeft,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  g.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                Text('${count(g.albums, 'album')} • ${count(g.songs, 'song')}', style: const TextStyle(fontSize: 12, color: Color(0xCCFFFFFF))),
              ],
            ),
          ),
        );
      }),
      table: (items) => Builder(
        builder: (context) => _table(
          context,
          const [(3, 'NAME'), (1, 'ALBUMS'), (1, 'TRACKS')],
          items.length,
          (i) => [(3, items[i].name), (1, '${items[i].albums}'), (1, '${items[i].songs}')],
          (i) => open(context, items[i]),
        ),
      ),
    );
  }
}

/// One genre: its tracks or albums, picked from the dropdown next to the title.
class GenreScreen extends StatefulWidget {
  const GenreScreen({super.key, required this.app, required this.genre});
  final AppState app;
  final String genre;

  @override
  State<GenreScreen> createState() => _GenreScreenState();
}

class _GenreScreenState extends State<GenreScreen> {
  bool _albums = false;

  @override
  Widget build(BuildContext context) {
    final app = widget.app, g = widget.genre;
    final menu = MenuAnchor(
      menuChildren: [
        for (final (albums, label) in const [(false, 'Tracks'), (true, 'Albums')])
          MenuItemButton(
            onPressed: () => setState(() => _albums = albums),
            trailingIcon: _albums == albums ? const Icon(LucideIcons.check, size: 14) : null,
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
      ],
      builder: (context, c, _) => IconButton(visualDensity: VisualDensity.compact, icon: const Icon(LucideIcons.chevronDown, size: 18), onPressed: () => c.isOpen ? c.close() : c.open()),
    );
    return _albums
        ? AlbumListPage(
            key: const ValueKey('albums'),
            app: app,
            kind: 'genre-albums',
            title: g,
            subtitle: 'Albums',
            titleMenu: menu,
            panelOpen: false,
            load: () => app.subsonic!.albums('byGenre', size: 500, extra: {'genre': g}),
          )
        : SongListPage(key: const ValueKey('songs'), app: app, title: g, subtitle: 'Tracks', titleMenu: menu, kind: 'genre', panelOpen: false, load: () => app.subsonic!.genreSongs(g));
  }
}

/// The library as folders on disk: top folders, then each folder's subfolders and songs.
class FoldersScreen extends StatelessWidget {
  const FoldersScreen({super.key, required this.app, this.id, this.name = 'Folders'});
  final AppState app;
  final String? id;
  final String name;

  @override
  Widget build(BuildContext context) {
    final nav = NavScope.of(context);
    return FutureBuilder(
      future: id == null ? app.subsonic!.folders().then((f) => (name: 'Folders', folders: f, songs: <Song>[])) : app.subsonic!.folder(id!),
      builder: (context, snap) {
        final d = snap.data;
        final header = PageHeaderBar(title: name, count: d == null ? null : d.folders.length + d.songs.length, onPlay: d == null || d.songs.isEmpty ? null : () => playDefault(app, d.songs));
        if (snap.hasError) {
          return Column(
            children: [
              header,
              Expanded(
                child: Center(child: Text('Could not load folders', style: mutedText(context, size: 14))),
              ),
            ],
          );
        }
        if (d == null) {
          return Column(
            children: [
              header,
              const Expanded(child: LoadingSkeleton()),
            ],
          );
        }
        final folders = Column(
          children: [
            for (final f in d.folders)
              InkWell(
                onTap: () => nav.open(NavEntry('folders', (_) => FoldersScreen(app: app, id: f.id, name: f.name))),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  child: Row(
                    children: [
                      Icon(LucideIcons.folder, size: 18, color: SatsumaColors.muted),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
        return Column(
          children: [
            header,
            Divider(height: 1, color: _line),
            Expanded(
              child: d.songs.isEmpty ? SingleChildScrollView(child: folders) : TrackTable(app: app, songs: d.songs, kind: 'folder', hPad: 8, header: folders),
            ),
          ],
        );
      },
    );
  }
}
