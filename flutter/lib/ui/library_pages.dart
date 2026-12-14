import 'dart:math';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/library_cache.dart';
import '../core/models.dart';
import '../core/search.dart';
import 'nav.dart';
import 'screens.dart';
import 'shell.dart' show section;
import 'collections.dart';
import 'theme.dart';
import 'track_table.dart';
import 'widgets.dart';

/// The 1.2 list pages (Tracks, Albums, Favorites, Playlists): a 65 px header with the orange
/// play button, title, count and search; a toolbar (sort, order, filters, refresh ... display,
/// table settings); a filter panel on the left; then a table or grid.

Color get _surface => SatsumaColors.surface;
Color get _line => SatsumaColors.raised;

/// The header bar of a 1.2 list page.
class PageHeaderBar extends StatelessWidget {
  const PageHeaderBar({super.key, required this.title, this.count, this.onPlay, this.subtitle, this.titleMenu, this.trailing = const [], this.search});
  final String title;
  final int? count;
  final VoidCallback? onPlay;
  final String? subtitle;

  /// Shown right of the title (Favorites: the type dropdown).
  final Widget? titleMenu;
  final List<Widget> trailing;
  final Widget? search;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 65,
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Material(
            color: SatsumaColors.primary,
            shape: CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPlay,
              child: SizedBox.square(dimension: 48, child: Icon(Icons.play_arrow_rounded, size: 26, color: Colors.black)),
            ),
          ),
          SizedBox(width: 16),
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontFamily: displayFont, fontSize: subtitle == null ? 36 : 26, fontWeight: FontWeight.w700, height: 1.2),
                            ),
                          ),
                          ?titleMenu,
                        ],
                      ),
                      if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 13, color: SatsumaColors.muted)),
                    ],
                  ),
                ),
                if (count != null)
                  Container(
                    margin: EdgeInsets.only(left: 16),
                    padding: EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                    decoration: BoxDecoration(
                      color: _surface,
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: SatsumaColors.track),
                    ),
                    child: Text('$count', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, height: 1.6)),
                  ),
              ],
            ),
          ),
          ...trailing,
          ?search,
        ],
      ),
    ),
  );
}

/// The toolbar row under the header, with the line under it.
class ListToolbar extends StatelessWidget {
  const ListToolbar({super.key, required this.left, this.right = const []});
  final List<Widget> left;
  final List<Widget> right;

  static Widget get divider => SizedBox(height: 34, child: VerticalDivider(width: 21, color: SatsumaColors.border));

  @override
  Widget build(BuildContext context) => Container(
    height: 44,
    padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: _line)),
    ),
    child: Row(children: [...left, const Spacer(), ...right]),
  );
}

/// A sort menu shown as the 1.2 text button ("Name").
class SortMenu extends StatelessWidget {
  const SortMenu({super.key, required this.sorts, required this.value, required this.onChanged});
  final List<(String, String)> sorts;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: [
      for (final (id, label) in sorts)
        MenuItemButton(
          onPressed: () => onChanged(id),
          trailingIcon: value == id ? const Icon(LucideIcons.check, size: 14) : null,
          child: Text(label, style: const TextStyle(fontSize: 13)),
        ),
    ],
    builder: (context, c, _) => ToolTextButton(label: sorts.firstWhere((s) => s.$1 == value).$2, onTap: () => c.isOpen ? c.close() : c.open()),
  );
}

/// Filter choices of a list page. Null flags mean "None" (no filter).
class ListFilters {
  bool? favorited, rated, compilation;
  bool recent = false;
  Set<String> artists = {}, genres = {};
  bool artistsMulti = true, genresMulti = true;

  /// Changes whenever any filter does.
  String get signature => '$favorited|$rated|$compilation|$recent|${artists.join(',')}|${genres.join(',')}';

  bool get active => favorited != null || rated != null || compilation != null || recent || artists.isNotEmpty || genres.isNotEmpty;

  void reset() {
    favorited = rated = compilation = null;
    recent = false;
    artists = {};
    genres = {};
  }
}

typedef Facet = ({String id, String name, int count, String? cover});

/// Artists or genres with how many items each has, most first.
List<Facet> facets<T>(Iterable<T> items, String? Function(T) id, String Function(T) name, {String? Function(T)? cover}) {
  final counts = <String, int>{};
  final names = <String, String>{};
  final covers = <String, String?>{};
  for (final i in items) {
    final k = id(i);
    if (k == null || k.isEmpty) continue;
    counts[k] = (counts[k] ?? 0) + 1;
    names[k] = name(i);
    covers[k] = cover?.call(i);
  }
  return [for (final k in counts.keys) (id: k, name: names[k]!, count: counts[k]!, cover: covers[k])]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// The 1.2 filter side panel.
class FilterPanel extends StatelessWidget {
  const FilterPanel({
    super.key,
    required this.app,
    required this.filters,
    required this.onChanged,
    required this.onClose,
    required this.noun,
    this.artists = const [],
    this.genres = const [],
    this.rated = false,
    this.albumFlags = false,
    this.onSave,
  });

  /// "Save as collection" (Tracks and Albums only).
  final VoidCallback? onSave;
  final AppState app;
  final ListFilters filters;
  final VoidCallback onChanged;
  final VoidCallback onClose;

  /// What the counts count ('Song', 'Album').
  final String noun;
  final List<Facet> artists, genres;
  final bool rated;

  /// Albums also filter by compilation and recently played.
  final bool albumFlags;

  @override
  Widget build(BuildContext context) {
    final f = filters;
    void set(void Function() change) {
      change();
      onChanged();
    }

    return Container(
      width: 300,
      decoration: BoxDecoration(
        border: Border(right: BorderSide(color: _line)),
      ),
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              children: [
                Row(
                  children: [
                    const Text('Filters', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500)),
                    const Spacer(),
                    ToolTextButton(label: 'Reset', onTap: f.active ? () => set(f.reset) : null),
                    const SizedBox(width: 4),
                    ToolIcon(icon: LucideIcons.pinOff, size: 13, tooltip: 'Close filters', onTap: onClose),
                  ],
                ),
                const SizedBox(height: 16),
                _Flag('Is favorited', f.favorited, (v) => set(() => f.favorited = v)),
                if (rated || albumFlags) _Flag('Is rated', f.rated, (v) => set(() => f.rated = v)),
                if (albumFlags) ...[
                  _Flag('Is compilation', f.compilation, (v) => set(() => f.compilation = v)),
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Row(
                      children: [
                        const Expanded(child: Text('Is recently played', style: TextStyle(fontSize: 14))),
                        Transform.scale(
                          scale: 0.7,
                          child: Switch(
                            value: f.recent,
                            inactiveThumbColor: SatsumaColors.foreground,
                            inactiveTrackColor: SatsumaColors.track,
                            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
                            onChanged: (v) => set(() => f.recent = v),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Divider(height: 1, color: _line),
                ),
                if (artists.isNotEmpty)
                  _FacetList(
                    app: app,
                    title: 'Artists',
                    items: artists,
                    noun: noun,
                    selected: f.artists,
                    multi: f.artistsMulti,
                    onMulti: (m) => set(() {
                      f.artistsMulti = m;
                      if (!m && f.artists.length > 1) f.artists = {f.artists.first};
                    }),
                    onChanged: (s) => set(() => f.artists = s),
                  ),
                if (genres.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  _FacetList(
                    app: app,
                    title: 'Genres',
                    items: genres,
                    noun: noun,
                    selected: f.genres,
                    multi: f.genresMulti,
                    onMulti: (m) => set(() {
                      f.genresMulti = m;
                      if (!m && f.genres.length > 1) f.genres = {f.genres.first};
                    }),
                    onChanged: (s) => set(() => f.genres = s),
                  ),
                ],
              ],
            ),
          ),
          if (onSave != null) SaveCollectionButton(onTap: onSave!),
        ],
      ),
    );
  }
}

/// 1.2's None / Yes / No segmented control.
class _Flag extends StatelessWidget {
  const _Flag(this.label, this.value, this.onChanged);
  final String label;
  final bool? value;
  final ValueChanged<bool?> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
        const SizedBox(height: 4),
        Segmented<bool?>(height: 32, fontSize: 13, expand: true, value: value, options: const [(null, 'None'), (true, 'Yes'), (false, 'No')], onChanged: onChanged),
      ],
    ),
  );
}

/// A Mantine-style segmented control: a dark track with the chosen option raised.
class Segmented<T> extends StatelessWidget {
  const Segmented({super.key, required this.value, required this.options, required this.onChanged, this.height = 30, this.fontSize = 11, this.expand = false});
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final double height;
  final double fontSize;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    Widget option((T, String) o) {
      final on = o.$1 == value;
      final child = GestureDetector(
        onTap: () => onChanged(o.$1),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: Container(
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(horizontal: expand ? 0 : 6),
            decoration: BoxDecoration(color: on ? SatsumaColors.border : null, borderRadius: BorderRadius.circular(3)),
            child: Text(
              o.$2,
              style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, color: on ? SatsumaColors.foreground : SatsumaColors.muted),
            ),
          ),
        ),
      );
      return expand ? Expanded(child: child) : child;
    }

    return Container(
      height: height,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(3)),
      child: Row(mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: [for (final o in options) option(o)]),
    );
  }
}

/// Artists or genres to pick from: Single/Multi, a search field and a scrolling list.
class _FacetList extends StatefulWidget {
  const _FacetList({required this.app, required this.title, required this.items, required this.noun, required this.selected, required this.multi, required this.onMulti, required this.onChanged});
  final AppState app;
  final String title;
  final List<Facet> items;
  final String noun;
  final Set<String> selected;
  final bool multi;
  final ValueChanged<bool> onMulti;
  final ValueChanged<Set<String>> onChanged;

  @override
  State<_FacetList> createState() => _FacetListState();
}

class _FacetListState extends State<_FacetList> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.toLowerCase();
    final items = [
      for (final i in widget.items)
        if (q.isEmpty || i.name.toLowerCase().contains(q)) i,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(widget.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            ),
            Segmented<bool>(value: widget.multi, options: const [(false, 'Single'), (true, 'Multi')], onChanged: widget.onMulti),
          ],
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 36,
          child: TextField(
            onChanged: (v) => setState(() => _query = v),
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              suffixIcon: Icon(LucideIcons.search, size: 14, color: SatsumaColors.muted),
              contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(3))),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          height: 300,
          color: _surface,
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 5),
            itemCount: items.length,
            itemExtent: 50,
            itemBuilder: (context, i) {
              final it = items[i];
              final on = widget.selected.contains(it.id);
              return InkWell(
                onTap: () {
                  final s = widget.multi ? {...widget.selected} : <String>{};
                  on ? s.remove(it.id) : s.add(it.id);
                  widget.onChanged(s);
                },
                child: Container(
                  color: on ? SatsumaColors.border : null,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  child: Row(
                    children: [
                      if (it.cover != null) ...[Cover(widget.app, it.cover, size: 40, radius: 5), const SizedBox(width: 8)],
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                            Text('${it.count}  ${widget.noun}${it.count == 1 ? '' : 's'}', style: TextStyle(fontSize: 11, color: SatsumaColors.muted)),
                          ],
                        ),
                      ),
                      if (on) const Icon(LucideIcons.check, size: 14),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// The page frame: header, toolbar, then the filter panel (when open and there is room) and
/// the body. On narrow windows the panel opens in a dialog instead.
class ListPageFrame extends StatelessWidget {
  const ListPageFrame({super.key, required this.header, required this.toolbar, required this.body, this.panel});
  final Widget header;
  final Widget toolbar;
  final Widget body;
  final Widget? panel;

  /// Room for the 300 px panel beside a usable table: measured on the page, so an open queue
  /// counts too. Call it from a tap, not during build.
  static bool roomForPanel(BuildContext context) => (context.size?.width ?? MediaQuery.sizeOf(context).width) >= _panelMin;
  static const _panelMin = 720.0;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      header,
      toolbar,
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (panel != null && box.maxWidth >= _panelMin) panel!,
              Expanded(child: body),
            ],
          ),
        ),
      ),
    ],
  );
}

/// Opens the filter panel in a dialog on narrow windows.
void showFilterDialog(BuildContext context, Widget Function(VoidCallback refresh) panel) => showDialog<void>(
  context: context,
  builder: (c) => Dialog(
    child: SizedBox(height: 600, child: StatefulBuilder(builder: (c, set) => panel(() => set(() {})))),
  ),
);

final _loads = <String, Future<Object?>>{};
final _loaded = <String, Object?>{};

/// A rating or favorite saved elsewhere (player bar, menu): show it in the cached lists too.
void _patchCached(String id, int? rating, bool? starred) {
  for (final list in _loaded.values) {
    if (list is! List) continue;
    for (final item in list) {
      if (item is Song && item.id == id) {
        if (rating != null) item.rating = rating;
        if (starred != null) item.starred = starred;
      } else if (item is Album && item.id == id) {
        if (rating != null) item.rating = rating;
        if (starred != null) item.starred = starred;
      }
    }
  }
}

/// Bumped when a library list shown from disk is replaced by the server's fresh copy, so pages
/// showing it pick the new one up.
final libraryRefreshed = ValueNotifier(0);

const _onDisk = {'tracks', 'albums'};

/// The big library lists (all tracks, all albums) load once per session, so leaving a page and
/// coming back is instant; the page's refresh button loads them again. Tracks and albums are
/// also saved on disk: after a restart the saved copy shows at once while the server's loads.
Future<T> cachedLoad<T>(AppState app, String key, Future<T> Function() load, {bool refresh = false}) {
  final k = _cacheKey(app, key);
  app.onItemSaved ??= _patchCached;
  final disk = _onDisk.contains(key) ? LibraryCache(app.supportDir) : null;
  Future<Object?> fetch() => load().then((v) {
        _loaded[k] = v;
        if (disk != null) disk.save(k, (v as List).cast<Object>());
        return v as Object?;
      });
  if (refresh) _loads.remove(k);
  final f = _loads.putIfAbsent(k, () async {
    try {
      final saved = refresh ? null : await disk?.read(k, albums: key == 'albums');
      if (saved == null) return await fetch();
      final typed = key == 'albums' ? saved.cast<Album>().toList() : saved.cast<Song>().toList();
      _loaded[k] = typed;
      fetch().then((v) {
        _loads[k] = Future.value(v);
        libraryRefreshed.value++;
      }, onError: (_) {});
      return typed;
    } catch (e) {
      _loads.remove(k);
      rethrow;
    }
  });
  return f.then((v) => v as T);
}

String _cacheKey(AppState app, String key) => '${app.subsonic?.server}|${app.subsonic?.user}|${app.library.value}|$key';

/// The search index over every track, so the Albums, Artists and Genres search boxes also match
/// song titles. Null while the tracks load; [onLoaded] runs once they have.
LibrarySearchIndex? librarySearchIndex(AppState app, void Function() onLoaded) {
  final f = cachedLoad(app, 'tracks', () => loadAllSongs(app));
  final songs = _loaded[_cacheKey(app, 'tracks')];
  if (songs is List<Song>) return LibrarySearchIndex.of(songs);
  f.then((_) => onLoaded(), onError: (_) {});
  return null;
}

/// Every song in the library, a page at a time.
Future<List<Song>> loadAllSongs(AppState app) async {
  final all = <Song>[];
  while (true) {
    final page = await app.subsonic!.allSongs(offset: all.length);
    all.addAll(page);
    if (page.length < 500) return all;
  }
}

/// Every album in the library, a page at a time.
Future<List<Album>> loadAllAlbums(AppState app) async {
  final all = <Album>[];
  while (true) {
    final page = await app.subsonic!.albums('alphabeticalByName', size: 500, offset: all.length);
    all.addAll(page);
    if (page.length < 500) return all;
  }
}

const trackSorts = [
  ('title', 'Name'),
  ('album', 'Album'),
  ('artist', 'Artist'),
  ('duration', 'Duration'),
  ('favorited', 'Favorited'),
  ('genre', 'Genre'),
  ('plays', 'Play count'),
  ('rating', 'Rating'),
  ('year', 'Release year'),
  ('random', 'Random'),
];

/// What a list page remembers between visits: sort, order and filters. Artist and genre picks
/// only on whole-library pages ([library]), as on one artist's or genre's page they hide all.
Map<String, Object?> rememberedView(ListFilters f, String sort, bool asc, bool library) => {
  ...f.toJson()..removeWhere((k, _) => !library && (k == 'artists' || k == 'genres')),
  'sort': sort,
  'asc': asc,
};

/// Songs with a list page's search and filters applied.
List<Song> filterSongs(List<Song> songs, ListFilters f, String query) {
  final q = query.toLowerCase();
  return [
    for (final s in songs)
      if ((q.isEmpty || matchesQuery(songSearchText(s), q)) &&
          (f.favorited == null || s.starred == f.favorited) &&
          (f.rated == null || (s.rating > 0) == f.rated) &&
          (f.artists.isEmpty || f.artists.contains(s.artistId)) &&
          (f.genres.isEmpty || f.genres.contains(s.genre)))
        s,
  ];
}

/// A song list page: Tracks, and Favorites in Tracks mode.
class SongListPage extends StatefulWidget {
  const SongListPage({super.key, required this.app, required this.title, required this.load, this.kind = 'tracks', this.subtitle, this.titleMenu, this.panelOpen = true, this.cacheKey, this.collections = false, this.collection});
  final AppState app;

  /// Offer "Save as collection" (Tracks); [collection]: open with a saved one's filters and sort.
  final bool collections;
  final Collection? collection;

  /// Set to keep the loaded list for the session (see [cachedLoad]).
  final String? cacheKey;
  final String title;
  final Future<List<Song>> Function() load;
  final String kind;
  final String? subtitle;
  final Widget? titleMenu;
  final bool panelOpen;

  @override
  State<SongListPage> createState() => _SongListPageState();
}

class _SongListPageState extends State<SongListPage> {
  late Future<List<Song>> _songs = _load();
  late final _view = widget.collection == null ? widget.app.listView(widget.kind) : const <String, dynamic>{};
  late final _filters = ListFilters()..load(widget.collection?.filters ?? _view);

  Future<List<Song>> _load({bool refresh = false}) => widget.cacheKey == null ? widget.load() : cachedLoad(widget.app, widget.cacheKey!, widget.load, refresh: refresh);

  // Filtering, sorting and facets over thousands of songs are redone only when their inputs
  // change, not on every rebuild (window resizes rebuild every frame).
  Object? _shownKey, _facetsKey;
  List<Song> _shown = const [];
  List<Facet> _artists = const [], _genres = const [];
  late String _sort = widget.collection?.sort ?? _view['sort'] as String? ?? 'title';
  late bool _asc = widget.collection?.asc ?? _view['asc'] as bool? ?? true;
  String _query = '';
  bool _grid = false;
  late bool _panel = widget.panelOpen;
  int _seed = 0;

  void _refresh() => setState(() => _songs = _load(refresh: true));

  // The list shown from disk at startup was replaced by the server's.
  void _fresh() {
    if (widget.cacheKey != null) setState(() => _songs = _load());
  }

  @override
  void initState() {
    super.initState();
    libraryRefreshed.addListener(_fresh);
  }

  @override
  void dispose() {
    libraryRefreshed.removeListener(_fresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Song>>(
    future: _songs,
    builder: (context, snap) {
      final all = snap.data ?? const <Song>[];
      final key = (identityHashCode(all), _filters.signature, _query, _sort, _asc, _seed);
      if (key != _shownKey) {
        _shownKey = key;
        if (widget.collection == null) widget.app.setListView(widget.kind, rememberedView(_filters, _sort, _asc, widget.cacheKey != null));
        final list = sortSongs(filterSongs(all, _filters, _query), _sort, _seed);
        _shown = _asc ? list : list.reversed.toList();
      }
      if (_facetsKey != identityHashCode(all)) {
        _facetsKey = identityHashCode(all);
        _artists = facets(all, (s) => s.artistId, (s) => s.artist, cover: (s) => 'ar-${s.artistId}');
        _genres = facets(all, (s) => s.genre, (s) => s.genre!);
      }
      final shown = _shown;
      final columns = songColumns(widget.kind);
      Widget panel() =>
          FilterPanel(
            app: widget.app,
            filters: _filters,
            noun: 'Song',
            artists: _artists,
            genres: _genres,
            onChanged: () => setState(() {}),
            onClose: () => setState(() => _panel = false),
            onSave: widget.collections ? () => saveAsCollection(context, widget.app, 'song', _filters, _sort, _asc) : null,
          );
      return ListPageFrame(
        header: PageHeaderBar(
          title: widget.title,
          subtitle: widget.subtitle,
          titleMenu: widget.titleMenu,
          count: snap.hasData ? shown.length : null,
          onPlay: shown.isEmpty ? null : () => playDefault(widget.app, shown),
          search: PageSearch(query: _query, onChanged: (q) => setState(() => _query = q)),
        ),
        toolbar: ListToolbar(
          left: [
            SortMenu(
              sorts: trackSorts,
              value: _sort,
              onChanged: (s) => setState(() {
                _sort = s;
                _seed++;
              }),
            ),
            ListToolbar.divider,
            ToolIcon(icon: _asc ? LucideIcons.arrowUpNarrowWide : LucideIcons.arrowDownWideNarrow, tooltip: _asc ? 'Ascending' : 'Descending', onTap: () => setState(() => _asc = !_asc)),
            const SizedBox(width: 10),
            ToolIcon(
              icon: LucideIcons.listFilter,
              tooltip: 'Filters',
              active: _filters.active,
              onTap: () => ListPageFrame.roomForPanel(context) ? setState(() => _panel = !_panel) : showFilterDialog(context, (_) => panel()),
            ),
            const SizedBox(width: 10),
            ToolIcon(icon: LucideIcons.rotateCw, tooltip: 'Refresh', onTap: _refresh),
          ],
          right: [
            ToolIcon(icon: _grid ? LucideIcons.layoutGrid : LucideIcons.table, tooltip: _grid ? 'Grid' : 'Table', onTap: () => setState(() => _grid = !_grid)),
            const SizedBox(width: 10),
            songColumnsMenu(widget.kind, columns, () => setState(() {})),
          ],
        ),
        panel: _panel ? panel() : null,
        body: snap.hasError
            ? Center(child: Text('Could not load songs', style: mutedText(context, size: 14)))
            : !snap.hasData
            ? LoadingSkeleton(grid: _grid)
            : TrackTable(app: widget.app, songs: shown, kind: widget.kind, grid: _grid, hPad: 8),
      );
    },
  );
}

class TracksScreen extends StatelessWidget {
  const TracksScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => SongListPage(app: app, title: 'Tracks', cacheKey: 'tracks', load: () => loadAllSongs(app), collections: true);
}

/// Favorites: tracks or albums, picked from the dropdown next to the title.
class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key, required this.app});
  final AppState app;

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  bool _albums = false;

  @override
  Widget build(BuildContext context) {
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
    final app = widget.app;
    return _albums
        ? AlbumListPage(
            key: const ValueKey('fav-albums'),
            app: app,
            kind: 'favorite-albums',
            title: 'Favorites',
            subtitle: 'Albums',
            titleMenu: menu,
            panelOpen: false,
            load: () async => (await app.subsonic!.starred()).albums,
          )
        : SongListPage(
            key: const ValueKey('fav-songs'),
            app: app,
            title: 'Favorites',
            subtitle: 'Tracks',
            titleMenu: menu,
            kind: 'favorites',
            panelOpen: false,
            load: () async => (await app.subsonic!.starred()).songs,
          );
  }
}

const albumSorts = [
  ('name', 'Name'),
  ('artist', 'Album artist'),
  ('duration', 'Duration'),
  ('favorited', 'Favorited'),
  ('plays', 'Play count'),
  ('rating', 'Rating'),
  ('year', 'Release year'),
  ('songs', 'Song count'),
  ('random', 'Random'),
];

List<Album> sortAlbums(List<Album> albums, String sort, int seed) {
  final list = [...albums];
  int Function(Album, Album)? cmp = switch (sort) {
    'name' => (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    'artist' => (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
    'duration' => (a, b) => a.duration.compareTo(b.duration),
    'favorited' => (a, b) => (a.starred ? 1 : 0).compareTo(b.starred ? 1 : 0),
    'plays' => (a, b) => a.playCount.compareTo(b.playCount),
    'rating' => (a, b) => a.rating.compareTo(b.rating),
    'year' => (a, b) => (a.year ?? 0).compareTo(b.year ?? 0),
    'songs' => (a, b) => a.songCount.compareTo(b.songCount),
    _ => null,
  };
  sort == 'random' ? list.shuffle(Random(seed)) : list.sort(cmp);
  return list;
}

/// Albums in a grid (or table) with the 1.2 album filters.
class AlbumListPage extends StatefulWidget {
  const AlbumListPage({super.key, required this.app, required this.title, required this.load, this.kind = 'albums', this.subtitle, this.titleMenu, this.panelOpen = true, this.cacheKey, this.collections = false, this.collection});
  final AppState app;

  /// Offer "Save as collection" (Albums); [collection]: open with a saved one's filters and sort.
  final bool collections;
  final Collection? collection;

  /// Set to keep the loaded list for the session (see [cachedLoad]).
  final String? cacheKey;
  final String title;
  final Future<List<Album>> Function() load;

  /// Key for the remembered sort and filters ('albums', 'favorite-albums', ...).
  final String kind;
  final String? subtitle;
  final Widget? titleMenu;
  final bool panelOpen;

  @override
  State<AlbumListPage> createState() => _AlbumListPageState();
}

class _AlbumListPageState extends State<AlbumListPage> {
  late Future<List<Album>> _albums = _load();

  Future<List<Album>> _load({bool refresh = false}) => widget.cacheKey == null ? widget.load() : cachedLoad(widget.app, widget.cacheKey!, widget.load, refresh: refresh);

  Object? _shownKey, _facetsKey;
  List<Album> _shown = const [];
  LibrarySearchIndex? _index;
  List<Facet> _artists = const [], _genres = const [];
  late final _view = widget.collection == null ? widget.app.listView(widget.kind) : const <String, dynamic>{};
  late final _filters = ListFilters()..load(widget.collection?.filters ?? _view);
  Set<String>? _recent;
  late String _sort = widget.collection?.sort ?? _view['sort'] as String? ?? 'name';
  late bool _asc = widget.collection?.asc ?? _view['asc'] as bool? ?? true;

  @override
  void initState() {
    super.initState();
    libraryRefreshed.addListener(_fresh);
    if (_filters.recent) WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
  }

  void _fresh() {
    if (widget.cacheKey != null) setState(() => _albums = _load());
  }

  @override
  void dispose() {
    libraryRefreshed.removeListener(_fresh);
    super.dispose();
  }
  String _query = '';
  bool _table = false;
  late bool _panel = widget.panelOpen;
  int _seed = 0;

  void _changed() {
    if (_filters.recent && _recent == null) {
      widget.app.subsonic!.albums('recent', size: 500).then((r) {
        if (mounted) setState(() => _recent = {for (final a in r) a.id});
      });
    }
    setState(() {});
  }

  List<Album> _filter(List<Album> all) {
    final f = _filters;
    final q = _query;
    final index = _index;
    var list = [
      for (final a in all)
        if ((q.isEmpty || matchesQuery(albumSearchText(a), q) || (index?.album(a.id, q) ?? false)) &&
            (f.favorited == null || a.starred == f.favorited) &&
            (f.rated == null || (a.rating > 0) == f.rated) &&
            (f.compilation == null || a.compilation == f.compilation) &&
            (!f.recent || (_recent?.contains(a.id) ?? false)) &&
            (f.artists.isEmpty || f.artists.contains(a.artistId)) &&
            (f.genres.isEmpty || f.genres.contains(a.genre)))
          a,
    ];
    list = sortAlbums(list, _sort, _seed);
    return _asc ? list : list.reversed.toList();
  }

  Future<void> _play(List<Album> albums) async {
    final songs = <Song>[];
    for (final a in albums.take(50)) {
      songs.addAll(await widget.app.subsonic!.albumSongs(a.id));
    }
    await playDefault(widget.app, songs);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Album>>(
    future: _albums,
    builder: (context, snap) {
      final all = snap.data ?? const <Album>[];
      _index = _query.isEmpty ? null : librarySearchIndex(widget.app, () {
        if (mounted) setState(() {});
      });
      final key = (identityHashCode(all), _filters.signature, _recent?.length, _query, identityHashCode(_index), _sort, _asc, _seed);
      if (key != _shownKey) {
        _shownKey = key;
        if (widget.collection == null) widget.app.setListView(widget.kind, rememberedView(_filters, _sort, _asc, widget.cacheKey != null));
        _shown = _filter(all);
      }
      if (_facetsKey != identityHashCode(all)) {
        _facetsKey = identityHashCode(all);
        _artists = facets(all, (a) => a.artistId, (a) => a.artist, cover: (a) => 'ar-${a.artistId}');
        _genres = facets(all, (a) => a.genre, (a) => a.genre!);
      }
      final shown = _shown;
      Widget panel() =>
          FilterPanel(
            app: widget.app,
            filters: _filters,
            noun: 'Album',
            albumFlags: true,
            artists: _artists,
            genres: _genres,
            onChanged: _changed,
            onClose: () => setState(() => _panel = false),
            onSave: widget.collections ? () => saveAsCollection(context, widget.app, 'album', _filters, _sort, _asc) : null,
          );
      return ListPageFrame(
        header: PageHeaderBar(
          title: widget.title,
          subtitle: widget.subtitle,
          titleMenu: widget.titleMenu,
          count: snap.hasData ? shown.length : null,
          onPlay: shown.isEmpty ? null : () => _play(shown),
          search: PageSearch(query: _query, onChanged: (q) => setState(() => _query = q)),
        ),
        toolbar: ListToolbar(
          left: [
            SortMenu(
              sorts: albumSorts,
              value: _sort,
              onChanged: (s) => setState(() {
                _sort = s;
                _seed++;
              }),
            ),
            ListToolbar.divider,
            ToolIcon(icon: _asc ? LucideIcons.arrowUpNarrowWide : LucideIcons.arrowDownWideNarrow, tooltip: _asc ? 'Ascending' : 'Descending', onTap: () => setState(() => _asc = !_asc)),
            const SizedBox(width: 10),
            ToolIcon(
              icon: LucideIcons.listFilter,
              tooltip: 'Filters',
              active: _filters.active,
              onTap: () => ListPageFrame.roomForPanel(context) ? setState(() => _panel = !_panel) : showFilterDialog(context, (_) => panel()),
            ),
            const SizedBox(width: 10),
            ToolIcon(icon: LucideIcons.rotateCw, tooltip: 'Refresh', onTap: () => setState(() => _albums = _load(refresh: true))),
          ],
          right: [
            ToolIcon(icon: _table ? LucideIcons.table : LucideIcons.layoutGrid, tooltip: _table ? 'Table' : 'Grid', onTap: () => setState(() => _table = !_table)),
            const SizedBox(width: 10),
            ToolIcon(icon: LucideIcons.settings2, tooltip: 'Display settings', onTap: null),
          ],
        ),
        panel: _panel ? panel() : null,
        body: snap.hasError
            ? Center(child: Text('Could not load albums', style: mutedText(context, size: 14)))
            : !snap.hasData
            ? LoadingSkeleton(grid: !_table)
            : shown.isEmpty
            ? Center(child: Text(_filters.active || _query.isNotEmpty ? 'No albums match the filters' : 'No albums here yet', style: mutedText(context, size: 14)))
            : _table
            ? _AlbumTable(app: widget.app, albums: shown)
            : _AlbumGrid(app: widget.app, albums: shown),
      );
    },
  );
}

class _AlbumGrid extends StatelessWidget {
  const _AlbumGrid({required this.app, required this.albums});
  final AppState app;
  final List<Album> albums;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 16.0;
      final width = box.maxWidth - 28;
      final per = max(1, ((width + gap) / (300 + gap)).ceil());
      final w = (width - (per - 1) * gap) / per;
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(8, 12, 20, 24),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: per, crossAxisSpacing: gap, mainAxisSpacing: 16, childAspectRatio: w / (w + 82)),
        itemCount: albums.length,
        itemBuilder: (context, i) {
          final a = albums[i];
          return MediaCard(
            width: w,
            image: Cover(app, a.coverArt, size: w, radius: 5),
            title: a.name,
            subtitle: a.artist,
            detail: a.year == null ? '' : '${a.year}',
            onTap: () => NavScope.of(context).open(albumEntry(app, a)),
            onPlay: (how) async => playSongs(app, await app.subsonic!.albumSongs(a.id), how),
            onMenu: (at) => showAlbumMenu(context, app, a, at),
          );
        },
      );
    },
  );
}

class _AlbumTable extends StatelessWidget {
  const _AlbumTable({required this.app, required this.albums});
  final AppState app;
  final List<Album> albums;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(fontSize: 13);
    final muted = mutedText(context, size: 14);
    return Column(
      children: [
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: _line)),
          ),
          child: const Row(
            children: [
              SizedBox(
                width: 40,
                child: Center(child: Text('#', style: head)),
              ),
              SizedBox(width: 16),
              Expanded(flex: 3, child: Text('TITLE', style: head)),
              Expanded(flex: 2, child: Text('ARTIST', style: head)),
              SizedBox(width: 80, child: Text('YEAR', style: head)),
              SizedBox(width: 80, child: Text('TRACKS', style: head)),
              SizedBox(width: 60, child: Icon(LucideIcons.clock, size: 13)),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: albums.length,
            itemExtent: 66,
            itemBuilder: (context, i) {
              final a = albums[i];
              return InkWell(
                onTap: () => NavScope.of(context).open(albumEntry(app, a)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 40,
                        child: Center(child: Text('${i + 1}', style: muted)),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 3,
                        child: Row(
                          children: [
                            Cover(app, a.coverArt, size: 50, radius: 5),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(a.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                      ),
                      SizedBox(width: 80, child: Text(a.year == null ? '' : '${a.year}', style: muted)),
                      SizedBox(width: 80, child: Text('${a.songCount}', style: muted)),
                      SizedBox(
                        width: 60,
                        child: Text(fmtTime(Duration(seconds: a.duration)), style: muted),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class AlbumsScreen extends StatelessWidget {
  const AlbumsScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => AlbumListPage(app: app, title: 'Albums', cacheKey: 'albums', load: () => loadAllAlbums(app), collections: true);
}

const playlistSorts = [('name', 'Name'), ('duration', 'Duration'), ('songs', 'Song count'), ('rating', 'Rating')];

/// All playlists as the 1.2 table (#, title, duration, tracks) or a grid. Pins and ratings
/// are Satsuma extras: pinned playlists come first, and both are set from the row's menu.
class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key, required this.app});
  final AppState app;

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  late final _view = widget.app.listView('playlists');
  late String _sort = _view['sort'] as String? ?? 'name';
  late bool _asc = _view['asc'] as bool? ?? true;
  String _query = '';
  int _page = 0;

  List<Playlist> _shown(List<Playlist> all) {
    widget.app.setListView('playlists', {'sort': _sort, 'asc': _asc});
    final q = _query.toLowerCase();
    final list = [
      for (final p in all)
        if (q.isEmpty || p.name.toLowerCase().contains(q)) p,
    ];
    switch (_sort) {
      case 'name':
        // Pinned playlists (a Satsuma extra) stay on top.
        list.sort((a, b) => a.pinned != b.pinned ? (a.pinned ? -1 : 1) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case 'duration':
        list.sort((a, b) => a.duration.compareTo(b.duration));
      case 'songs':
        list.sort((a, b) => a.songCount.compareTo(b.songCount));
      case 'rating':
        list.sort((a, b) => b.rating.compareTo(a.rating));
    }
    return _asc ? list : list.reversed.toList();
  }

  Future<void> _play(List<Playlist> list) async {
    final songs = <Song>[];
    for (final p in list.take(20)) {
      songs.addAll(await widget.app.subsonic!.playlistSongs(p.id));
    }
    await playDefault(widget.app, songs);
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    return ValueListenableBuilder(
      valueListenable: app.library,
      builder: (context, _, _) => FutureBuilder<List<Playlist>>(
        future: loadPlaylists(app),
        builder: (context, snap) {
          final all = _shown(snap.data ?? const []);
          final grid = app.get<bool>('playlistGrid');
          final paged = app.get<bool>('playlistPaged');
          final perPage = app.get<int>('playlistPerPage');
          final pages = paged ? max(1, (all.length / perPage).ceil()) : 1;
          final page = _page.clamp(0, pages - 1);
          final shown = paged ? all.skip(page * perPage).take(perPage).toList() : all;
          final nav = NavScope.of(context);
          void setLocal(String key, Object v) => app.set(key, v, share: false);
          return ListPageFrame(
            header: PageHeaderBar(
              title: 'Playlists',
              count: snap.hasData ? all.length : null,
              onPlay: all.isEmpty ? null : () => _play(all),
              trailing: [
                ToolTextButton(label: 'Generate covers', onTap: snap.hasData ? () => generateCoversDialog(context, app, snap.data!) : null),
                const SizedBox(width: 8),
                ToolTextButton(label: '+ From YouTube', onTap: () => nav.root(section(app, 'youtube'))),
                const SizedBox(width: 8),
              ],
              search: PageSearch(query: _query, onChanged: (q) => setState(() => _query = q)),
            ),
            toolbar: ListToolbar(
              left: [
                SortMenu(sorts: playlistSorts, value: _sort, onChanged: (s) => setState(() => _sort = s)),
                ListToolbar.divider,
                ToolIcon(icon: _asc ? LucideIcons.arrowUpNarrowWide : LucideIcons.arrowDownWideNarrow, tooltip: _asc ? 'Ascending' : 'Descending', onTap: () => setState(() => _asc = !_asc)),
                const SizedBox(width: 10),
                ToolIcon(icon: LucideIcons.rotateCw, tooltip: 'Refresh', onTap: app.libraryChanged),
              ],
              right: [
                ToolTextButton(label: 'Create Playlist', onTap: () => createPlaylistDialog(context, app)),
                const SizedBox(width: 10),
                ToolIcon(icon: grid ? LucideIcons.layoutGrid : LucideIcons.table, tooltip: grid ? 'Grid' : 'Table', onTap: () => setLocal('playlistGrid', !grid)),
                const SizedBox(width: 10),
                MenuAnchor(
                  menuChildren: [
                    if (!grid) ...[
                      CheckboxMenuButton(
                        value: app.get<bool>('playlistImage'),
                        onChanged: (v) => setLocal('playlistImage', v == true),
                        child: const Text('Image', style: TextStyle(fontSize: 13)),
                      ),
                      CheckboxMenuButton(
                        value: app.get<bool>('playlistRatings'),
                        onChanged: (v) => setLocal('playlistRatings', v == true),
                        child: const Text('Rating', style: TextStyle(fontSize: 13)),
                      ),
                      SubmenuButton(
                        menuChildren: [
                          for (final (v, label) in const [('compact', 'Compact'), ('default', 'Default'), ('large', 'Large')])
                            RadioMenuButton(
                              value: v,
                              groupValue: app.get<String>('playlistSize'),
                              onChanged: (_) => setLocal('playlistSize', v),
                              child: Text(label, style: const TextStyle(fontSize: 13)),
                            ),
                        ],
                        child: const Text('Size', style: TextStyle(fontSize: 13)),
                      ),
                    ] else
                      SubmenuButton(
                        menuChildren: [
                          for (final n in const [0, 2, 3, 4, 5, 6, 7, 8, 10, 12])
                            RadioMenuButton(
                              value: n,
                              groupValue: app.get<int>('playlistPerRow'),
                              onChanged: (_) => setLocal('playlistPerRow', n),
                              child: Text(n == 0 ? 'As many as fit' : '$n', style: const TextStyle(fontSize: 13)),
                            ),
                        ],
                        child: const Text('Items per row', style: TextStyle(fontSize: 13)),
                      ),
                    const Divider(),
                    CheckboxMenuButton(
                      value: paged,
                      onChanged: (v) => setLocal('playlistPaged', v == true),
                      child: const Text('Paginated', style: TextStyle(fontSize: 13)),
                    ),
                    SubmenuButton(
                      menuChildren: [
                        for (final n in const [10, 25, 50, 100, 250, 500])
                          RadioMenuButton(
                            value: n,
                            groupValue: perPage,
                            onChanged: (_) => setLocal('playlistPerPage', n),
                            child: Text('$n', style: const TextStyle(fontSize: 13)),
                          ),
                      ],
                      child: const Text('Items per page', style: TextStyle(fontSize: 13)),
                    ),
                  ],
                  builder: (context, c, _) => ToolIcon(icon: LucideIcons.settings2, tooltip: 'List settings', onTap: () => c.isOpen ? c.close() : c.open()),
                ),
              ],
            ),
            body: !snap.hasData
                ? Center(child: snap.hasError ? Text('Could not load playlists', style: mutedText(context, size: 14)) : LoadingSkeleton(grid: grid))
                : Column(
                    children: [
                      Expanded(
                        child: grid
                            ? _PlaylistGrid(app: app, playlists: shown, perRow: app.get<int>('playlistPerRow'))
                            : _PlaylistTable(
                                app: app,
                                playlists: shown,
                                first: paged ? page * perPage : 0,
                                ratings: app.get<bool>('playlistRatings'),
                                image: app.get<bool>('playlistImage'),
                                rowHeight: switch (app.get<String>('playlistSize')) {
                                  'compact' => 44.0,
                                  'large' => 88.0,
                                  _ => 66.0,
                                },
                              ),
                      ),
                      if (paged && pages > 1) Pager(page: page, pages: pages, onPage: (p) => setState(() => _page = p)),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

class _PlaylistTable extends StatelessWidget {
  const _PlaylistTable({required this.app, required this.playlists, required this.ratings, this.image = true, this.rowHeight = 66, this.first = 0});
  final AppState app;
  final List<Playlist> playlists;
  final bool ratings;
  final bool image;
  final double rowHeight;

  /// Row number of the first playlist (paged lists).
  final int first;

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(fontSize: 13);
    final muted = mutedText(context, size: 14);
    final nav = NavScope.of(context);
    return Column(
      children: [
        Container(
          height: 40,
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: _line)),
          ),
          child: Row(
            children: [
              const SizedBox(
                width: 95,
                child: Center(child: Text('#', style: head)),
              ),
              if (image) SizedBox(width: rowHeight),
              const Expanded(child: Text('TITLE', style: head)),
              if (ratings) const SizedBox(width: 110),
              const SizedBox(width: 157, child: Center(child: Icon(LucideIcons.clock, size: 13))),
              const SizedBox(
                width: 157,
                child: Center(child: Text('TRACKS', style: head)),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            itemCount: playlists.length,
            itemExtent: rowHeight,
            itemBuilder: (context, i) {
              final p = playlists[i];
              return SongDropTarget(
                onDrop: (songs) => addToPlaylist(context, app, p, songs),
                builder: (context, over) => InkWell(
                  onTap: () => nav.open(playlistEntry(app, p)),
                  onSecondaryTapUp: (d) => showPlaylistMenu(context, app, p, d.globalPosition),
                  child: Container(
                    color: over ? SatsumaColors.hover : null,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 95,
                          child: Center(child: Text('${first + i + 1}', style: muted)),
                        ),
                        if (image)
                          Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: PlaylistCover(app, p, size: rowHeight - 12, radius: 4),
                          ),
                        if (p.pinned)
                          Padding(
                            padding: EdgeInsets.only(right: 6),
                            child: Icon(LucideIcons.pin, size: 13, color: SatsumaColors.primary),
                          ),
                        Expanded(
                          child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                        ),
                        if (ratings)
                          SizedBox(
                            width: 110,
                            child: Stars(
                              rating: p.rating,
                              onRate: (r) {
                                p.rating = r;
                                app.savePlaylistPref(p).then((_) => app.libraryChanged());
                              },
                            ),
                          ),
                        SizedBox(
                          width: 157,
                          child: Center(
                            child: Text(fmtTime(Duration(seconds: p.duration)), style: muted),
                          ),
                        ),
                        SizedBox(
                          width: 157,
                          child: Center(child: Text('${p.songCount}', style: muted)),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _PlaylistGrid extends StatelessWidget {
  const _PlaylistGrid({required this.app, required this.playlists, this.perRow = 0});
  final AppState app;
  final List<Playlist> playlists;

  /// Cards per row; 0 fits as many 220 px cards as there is room for.
  final int perRow;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 16.0;
      final width = box.maxWidth - 28;
      final per = perRow > 0 ? perRow : max(1, ((width + gap) / (220 + gap)).ceil());
      final w = (width - (per - 1) * gap) / per;
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(8, 12, 20, 24),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: per, crossAxisSpacing: gap, mainAxisSpacing: 16, childAspectRatio: w / (w + 60)),
        itemCount: playlists.length,
        itemBuilder: (context, i) {
          final p = playlists[i];
          return MediaCard(
            width: w,
            image: PlaylistCover(app, p, size: w, radius: 5),
            title: p.name,
            subtitle: count(p.songCount, 'song'),
            onTap: () => NavScope.of(context).open(playlistEntry(app, p)),
            onPlay: (how) async => playSongs(app, await app.subsonic!.playlistSongs(p.id), how),
          );
        },
      );
    },
  );
}

/// 1.2's page buttons under a paginated list: previous, the page numbers, next.
class Pager extends StatelessWidget {
  const Pager({super.key, required this.page, required this.pages, required this.onPage});
  final int page, pages;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    Widget button(Widget child, int? to, {bool on = false}) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: on ? SatsumaColors.primary : SatsumaColors.surface,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: to == null ? null : () => onPage(to),
          child: SizedBox(
            height: 32,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Center(child: child),
            ),
          ),
        ),
      ),
    );
    // Up to 7 numbers around the current page.
    final from = (page - 3).clamp(0, max(0, pages - 7)).toInt();
    return Container(
      height: 46,
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: _line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            button(Icon(LucideIcons.chevronLeft, size: 14, color: page > 0 ? SatsumaColors.foreground : SatsumaColors.muted), page > 0 ? page - 1 : null),
            for (var i = from; i < min(pages, from + 7); i++)
              button(
                Text(
                  '${i + 1}',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: i == page ? Colors.black : SatsumaColors.foreground),
                ),
                i,
                on: i == page,
              ),
            button(Icon(LucideIcons.chevronRight, size: 14, color: page < pages - 1 ? SatsumaColors.foreground : SatsumaColors.muted), page < pages - 1 ? page + 1 : null),
          ],
        ),
      ),
    );
  }
}
