import 'dart:math';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/search.dart';
import 'nav.dart';
import 'screens.dart';
import 'theme.dart';
import 'widgets.dart';

/// Which columns a song table shows, remembered per kind of table for this session.
final _columnsByKind = <String, Set<String>>{};
const _defaultColumns = {'duration', 'album', 'genre', 'year', 'favorite'};
const _allColumns = [
  ('duration', 'Duration'),
  ('artist', 'Artist'),
  ('album', 'Album'),
  ('genre', 'Genre'),
  ('year', 'Year'),
  ('plays', 'Play count'),
  ('rating', 'Rating'),
  ('favorite', 'Favorite'),
];

const songSorts = [
  ('id', 'ID'),
  ('title', 'Title'),
  ('artist', 'Artist'),
  ('album', 'Album'),
  ('duration', 'Duration'),
  ('genre', 'Genre'),
  ('year', 'Year'),
  ('rating', 'Rating'),
  ('favorited', 'Favorited'),
  ('random', 'Random'),
];

/// Songs in the order of a [songSorts] id ('id' keeps the given order).
List<Song> sortSongs(List<Song> songs, String sort, [int seed = 0]) {
  final list = [...songs];
  int Function(Song, Song)? cmp = switch (sort) {
    'title' => (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    'artist' => (a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()),
    'album' => (a, b) => a.album.toLowerCase().compareTo(b.album.toLowerCase()),
    'duration' => (a, b) => a.duration.compareTo(b.duration),
    'genre' => (a, b) => (a.genre ?? '').compareTo(b.genre ?? ''),
    'year' => (a, b) => (a.year ?? 0).compareTo(b.year ?? 0),
    'rating' => (a, b) => a.rating.compareTo(b.rating),
    'favorited' => (a, b) => (a.starred ? 1 : 0).compareTo(b.starred ? 1 : 0),
    'plays' => (a, b) => a.playCount.compareTo(b.playCount),
    'added' => (a, b) => a.created.compareTo(b.created),
    _ => null,
  };
  if (sort == 'random') {
    list.shuffle(Random(seed));
  } else if (cmp != null) {
    list.sort(cmp);
  }
  return list;
}

/// The columns chosen for song tables of [kind].
Set<String> songColumns(String kind) => _columnsByKind[kind] ?? _defaultColumns;

/// The table settings menu: which song columns to show for tables of [kind].
Widget songColumnsMenu(String kind, Set<String> current, VoidCallback onChanged) => MenuAnchor(
      menuChildren: [
        for (final (id, label) in _allColumns)
          CheckboxMenuButton(
            value: current.contains(id),
            closeOnActivate: false,
            onChanged: (on) {
              final cols = {...current};
              on == true ? cols.add(id) : cols.remove(id);
              _columnsByKind[kind] = current = cols;
              onChanged();
            },
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
      ],
      builder: (context, c, _) => ToolIcon(icon: LucideIcons.settings2, tooltip: 'Table settings', onTap: () => c.isOpen ? c.close() : c.open()),
    );

/// The 1.2 song table: #, title (cover, title, artist), duration, album, genre, year, favorite,
/// with a pinned header. With [toolbar] it gets the 1.2 list toolbar (sort, order, filter,
/// refresh, more, edit, collapse header, table/grid, columns). Narrow screens keep #, title,
/// duration and favorite.
class TrackTable extends StatefulWidget {
  const TrackTable({
    super.key,
    required this.app,
    required this.songs,
    this.header,
    this.footer,
    this.showAlbum = true,
    this.trackNumbers = false,
    this.toolbar = false,
    this.kind = 'songs',
    this.onRefresh,
    this.onMore,
    this.onSave,
    this.sort,
    this.onSort,
    this.albumToolbar = false,
    this.hPad = 0,
    this.grid = false,
  });

  /// Cards instead of rows, set by a page that has its own toolbar.
  final bool grid;

  /// The album page's toolbar instead: a search field, sort, order and columns.
  final bool albumToolbar;

  /// Space on both sides of the table (album pages: 32).
  final double hPad;
  final AppState app;
  final List<Song> songs;
  final Widget? header;
  final Widget? footer;
  final bool showAlbum;

  /// Album pages number by track and leave out covers, like the 1.2 album view.
  final bool trackNumbers;
  final bool toolbar;

  /// Key for the remembered column choice ('playlist', 'tracks', ...).
  final String kind;
  final VoidCallback? onRefresh;
  final void Function(BuildContext context, Offset at)? onMore;

  /// Set when the songs can be reordered and removed (playlists): saves the new list.
  final Future<void> Function(List<Song> songs)? onSave;

  /// With [onSort], the table opens in [sort] (null: as given) instead of the one remembered for
  /// [kind], and reports each change: a playlist keeps its own sort.
  final (String, bool)? sort;
  final void Function(String sort, bool asc)? onSort;

  @override
  State<TrackTable> createState() => _TrackTableState();
}

class _TrackTableState extends State<TrackTable> {
  late final _view = widget.app.listView('table-${widget.kind}');
  late final (String, bool) _start = widget.onSort != null ? widget.sort ?? ('id', true) : (_view['sort'] as String? ?? 'id', _view['asc'] as bool? ?? true);
  late var _reported = _start;
  late String _sort = _start.$1;
  late bool _asc = _start.$2;
  String _query = '';
  late bool? _favorited = _view['favorited'] as bool?;
  late bool? _rated = _view['rated'] as bool?;
  bool _collapsed = false;
  bool _gridOn = false;
  bool get _grid => _gridOn || widget.grid;
  List<Song>? _editing;
  int _seed = 0;

  Set<String> get _columns => _columnsByKind[widget.kind] ?? (widget.showAlbum && !widget.trackNumbers ? _defaultColumns : const {'duration', 'favorite'});

  bool get _filtered => _query.isNotEmpty || _favorited != null || _rated != null;

  List<Song> get _shown {
    if (_editing != null) return _editing!;
    widget.app.setListView('table-${widget.kind}', {'sort': _sort, 'asc': _asc, 'favorited': ?_favorited, 'rated': ?_rated});
    if ((_sort, _asc) != _reported) widget.onSort?.call(_sort, _asc);
    _reported = (_sort, _asc);
    final q = _query.toLowerCase();
    var list = <Song>[
      for (final s in widget.songs)
        if ((q.isEmpty || matchesQuery(songSearchText(s), q)) &&
            (_favorited == null || s.starred == _favorited) &&
            (_rated == null || (s.rating > 0) == _rated))
          s,
    ];
    list = sortSongs(list, _sort, _seed);
    if (!_asc) list = list.reversed.toList();
    return list;
  }

  Future<void> _save() async {
    final list = _editing!;
    await widget.onSave!(list);
    if (mounted) setState(() => _editing = null);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 560;
        final songs = _shown;
        final columns = wide ? _columns : _columns.intersection({'duration', 'favorite'});
        final covers = !widget.trackNumbers;
        final table = ListenableBuilder(
          listenable: widget.app.engine!,
          builder: (context, _) => CustomScrollView(slivers: [
            if (widget.header != null && !_collapsed) SliverToBoxAdapter(child: widget.header),
            if (widget.toolbar) SliverToBoxAdapter(child: _toolbar(context)),
            if (widget.albumToolbar) SliverToBoxAdapter(child: _albumBar(context)),
            if (!_grid) SliverPersistentHeader(pinned: true, delegate: _HeaderDelegate(columns: columns, covers: covers, editing: _editing != null, hPad: widget.hPad)),
            if (_editing != null)
              SliverReorderableList(
                itemCount: songs.length,
                onReorderItem: (from, to) => setState(() => _editing!.insert(to, _editing!.removeAt(from))),
                itemBuilder: (context, i) => TrackRow(
                  key: ObjectKey(songs[i]),
                  app: widget.app,
                  songs: songs,
                  index: i,
                  columns: columns,
                  cover: covers,
                  hPad: widget.hPad,
                  editIndex: i,
                  onRemove: () => setState(() => _editing!.removeAt(i)),
                ),
              )
            else if (_grid)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                sliver: SliverLayoutBuilder(builder: (context, c) {
                  const gap = 12.0;
                  final per = ((c.crossAxisExtent + gap) / (180 + gap)).floor().clamp(1, 12);
                  final w = (c.crossAxisExtent - (per - 1) * gap) / per;
                  return SliverGrid.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: per, crossAxisSpacing: gap, mainAxisSpacing: 24, childAspectRatio: w / (w + 52)),
                    itemCount: songs.length,
                    itemBuilder: (context, i) => MediaCard(
                      width: w,
                      image: Cover(widget.app, songs[i].coverArt, size: w, radius: 5),
                      title: songs[i].title,
                      subtitle: songs[i].artist,
                      onTap: () => widget.app.engine!.setQueue(songs, i),
                      onPlay: (how) => playSongs(widget.app, [songs[i]], how),
                      onMenu: (at) => showSongMenu(context, widget.app, songs[i], at),
                    ),
                  );
                }),
              )
            else
              SliverList.builder(
                itemCount: songs.length,
                itemBuilder: (context, i) => TrackRow(app: widget.app, songs: songs, index: i, wide: wide, columns: columns, cover: covers, hPad: widget.hPad),
              ),
            if (songs.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Center(child: Text(_filtered ? 'No songs match the filters' : 'No songs here yet', style: mutedText(context, size: 14))),
                ),
              ),
            if (widget.footer != null) SliverToBoxAdapter(child: widget.footer),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]),
        );
        if (!widget.toolbar || _collapsed) return table;
        // 1.2's search at the top right of list pages: a button that opens into a field.
        return Stack(children: [
          table,
          Positioned(top: 16, right: 0, child: PageSearch(query: _query, onChanged: (q) => setState(() => _query = q))),
        ]);
      });

  Widget _sortMenu(bool disabled) => MenuAnchor(
        menuChildren: [
          for (final (id, label) in songSorts)
            MenuItemButton(
              onPressed: () => setState(() {
                _sort = id;
                _seed++;
              }),
              trailingIcon: _sort == id ? const Icon(LucideIcons.check, size: 14) : null,
              child: Text(label, style: const TextStyle(fontSize: 13)),
            ),
        ],
        builder: (context, c, _) => ToolTextButton(label: songSorts.firstWhere((s) => s.$1 == _sort, orElse: () => songSorts.first).$2, onTap: disabled ? null : () => c.isOpen ? c.close() : c.open()),
      );

  Widget _columnsMenu() => songColumnsMenu(widget.kind, _columns, () => setState(() {}));

  /// 1.2 album pages: a round search field, then sort, order and columns.
  Widget _albumBar(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(widget.hPad, 0, widget.hPad, 16),
        child: SizedBox(
          height: 36,
          child: Row(children: [
            Expanded(
              child: TextField(
                onChanged: (q) => setState(() => _query = q),
                style: TextStyle(fontSize: 13, color: SatsumaColors.foreground),
                decoration: InputDecoration(
                  hintText: 'Search',
                  filled: false,
                  prefixIcon: Icon(LucideIcons.search, size: 14, color: SatsumaColors.muted),
                  prefixIconConstraints: BoxConstraints(minWidth: 34, minHeight: 36),
                  contentPadding: EdgeInsets.symmetric(vertical: 11),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: SatsumaColors.raised), borderRadius: BorderRadius.all(Radius.circular(16))),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: SatsumaColors.track), borderRadius: BorderRadius.all(Radius.circular(16))),
                ),
              ),
            ),
            const SizedBox(width: 18),
            _sortMenu(false),
            const SizedBox(width: 10),
            ToolIcon(icon: _asc ? LucideIcons.arrowUpNarrowWide : LucideIcons.arrowDownWideNarrow, tooltip: _asc ? 'Ascending' : 'Descending', onTap: () => setState(() => _asc = !_asc)),
            SizedBox(width: 10),
            _columnsMenu(),
          ]),
        ),
      );

  /// The 1.2 list toolbar under the page header.
  Widget _toolbar(BuildContext context) {
    final editing = _editing != null;
    final divider = SizedBox(height: 20, child: VerticalDivider(width: 17, color: SatsumaColors.border));
    return Padding(
      padding: EdgeInsets.fromLTRB(8, _collapsed ? 12 : 17, 8, 4),
      child: SizedBox(
        height: 34,
        // Narrow page (queue open on a small window): the toolbar scrolls instead of overflowing.
        child: LayoutBuilder(builder: (context, box) => _fit(box.maxWidth, [
          ToolTextButton(label: 'Tracks', icon: LucideIcons.arrowLeftRight, onTap: null),
          divider,
          _sortMenu(editing),
          divider,
          ToolIcon(icon: _asc ? LucideIcons.arrowUpNarrowWide : LucideIcons.arrowDownWideNarrow, tooltip: _asc ? 'Ascending' : 'Descending', onTap: editing ? null : () => setState(() => _asc = !_asc)),
          const SizedBox(width: 10),
          _FilterButton(
            active: _filtered,
            query: _query,
            favorited: _favorited,
            rated: _rated,
            onChanged: (q, f, r) => setState(() {
              _query = q;
              _favorited = f;
              _rated = r;
            }),
          ),
          const SizedBox(width: 10),
          ToolIcon(icon: LucideIcons.rotateCw, tooltip: 'Refresh', onTap: editing || widget.onRefresh == null ? null : widget.onRefresh),
          const SizedBox(width: 10),
          if (widget.onMore != null)
            Builder(
              builder: (context) => ToolIcon(
                icon: LucideIcons.ellipsis,
                tooltip: 'More',
                onTap: () {
                  final box = context.findRenderObject() as RenderBox;
                  widget.onMore!(context, box.localToGlobal(Offset(0, box.size.height)));
                },
              ),
            ),
        ], [
          if (editing) ...[
            ToolTextButton(label: 'SAVE', color: SatsumaColors.primary, onTap: _save),
            const SizedBox(width: 6),
          ],
          if (widget.onSave != null)
            ToolTextButton(
              label: editing ? 'CANCEL' : 'EDIT',
              onTap: () => setState(() => _editing = editing ? null : [...widget.songs]),
            ),
          const SizedBox(width: 10),
          ToolIcon(icon: _collapsed ? LucideIcons.chevronDown : LucideIcons.chevronUp, size: 18, tooltip: _collapsed ? 'Show header' : 'Hide header', onTap: () => setState(() => _collapsed = !_collapsed)),
          const SizedBox(width: 10),
          ToolIcon(icon: _grid ? LucideIcons.layoutGrid : LucideIcons.table, tooltip: _grid ? 'Grid' : 'Table', onTap: editing ? null : () => setState(() => _gridOn = !_gridOn)),
          const SizedBox(width: 10),
          _columnsMenu(),
        ])),
      ),
    );
  }

  static Widget _fit(double width, List<Widget> left, List<Widget> right) => width >= 620
      ? Row(children: [...left, const Spacer(), ...right])
      : SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [...left, const SizedBox(width: 16), ...right]));
}

class PageSearch extends StatefulWidget {
  const PageSearch({super.key, required this.query, required this.onChanged});
  final String query;
  final ValueChanged<String> onChanged;

  @override
  State<PageSearch> createState() => PageSearchState();
}

class PageSearchState extends State<PageSearch> {
  late bool _open = widget.query.isNotEmpty;
  late final _text = TextEditingController(text: widget.query);
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: _open ? 220 : 48,
        height: 36,
        child: _open
            ? TextField(
                controller: _text,
                focusNode: _focus,
                autofocus: true,
                onChanged: widget.onChanged,
                onTapOutside: (_) {
                  if (_text.text.isEmpty) setState(() => _open = false);
                },
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  hintText: 'Search',
                  prefixIcon: Icon(LucideIcons.search, size: 14, color: SatsumaColors.muted),
                  prefixIconConstraints: BoxConstraints(minWidth: 34, minHeight: 36),
                  contentPadding: EdgeInsets.symmetric(vertical: 11),
                  border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(3))),
                ),
              )
            : InkWell(
                borderRadius: BorderRadius.circular(3),
                onTap: () => setState(() => _open = true),
                child: const Center(child: Icon(LucideIcons.search, size: 16)),
              ),
      );
}

class ToolTextButton extends StatelessWidget {
  const ToolTextButton({super.key, required this.label, required this.onTap, this.icon, this.color});
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) ...[Icon(icon, size: 14), const SizedBox(width: 8)],
            Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: color ?? SatsumaColors.foreground)),
          ]),
        ),
      );
}

class ToolIcon extends StatelessWidget {
  const ToolIcon({super.key, required this.icon, required this.tooltip, required this.onTap, this.size = 16, this.active = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 34,
            child: Icon(icon, size: size, color: active ? SatsumaColors.primary : onTap == null ? SatsumaColors.muted : SatsumaColors.foreground),
          ),
        ),
      );
}

/// The 1.2 filter button: search text, favorited and rated.
class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.active, required this.query, required this.favorited, required this.rated, required this.onChanged});
  final bool active;
  final String query;
  final bool? favorited, rated;
  final void Function(String query, bool? favorited, bool? rated) onChanged;

  @override
  Widget build(BuildContext context) {
    Widget choice(String label, bool? value, void Function(bool?) set) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: 0, label: Text('None')), ButtonSegment(value: 1, label: Text('Yes')), ButtonSegment(value: 2, label: Text('No'))],
              selected: {value == null ? 0 : (value ? 1 : 2)},
              onSelectionChanged: (v) => set(v.first == 0 ? null : v.first == 1),
            ),
          ]),
        );
    return MenuAnchor(
      style: const MenuStyle(padding: WidgetStatePropertyAll(EdgeInsets.all(16))),
      menuChildren: [
        SizedBox(
          width: 275,
          child: StatefulBuilder(
            builder: (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Expanded(child: Text('Filters', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w500))),
                TextButton(onPressed: () => onChanged('', null, null), child: const Text('Reset')),
              ]),
              const SizedBox(height: 8),
              TextFormField(
                initialValue: query,
                decoration: InputDecoration(hintText: 'Search', prefixIcon: Icon(LucideIcons.search, size: 14)),
                onChanged: (q) => onChanged(q, favorited, rated),
              ),
              choice('Is favorited', favorited, (v) => onChanged(query, v, rated)),
              choice('Is rated', rated, (v) => onChanged(query, favorited, v)),
            ]),
          ),
        ),
      ],
      builder: (context, c, _) => ToolIcon(icon: LucideIcons.listFilter, tooltip: 'Filters', active: active, onTap: () => c.isOpen ? c.close() : c.open()),
    );
  }
}

/// Column widths from the 1.2 table: # 24, then title / album / genre share the rest, duration
/// 67, year 117, favorite 40, 16 px between columns.
/// The song table's column header as a sliver, for pages that lay out their own scroll view.
Widget songTableHeader({required Set<String> columns, bool covers = true, double hPad = 0}) =>
    SliverPersistentHeader(delegate: _HeaderDelegate(columns: columns, covers: covers, editing: false, hPad: hPad));

class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  _HeaderDelegate({required this.columns, required this.covers, required this.editing, required this.hPad});
  final double hPad;
  final Set<String> columns;
  final bool covers;
  final bool editing;

  @override
  double get minExtent => 40;
  @override
  double get maxExtent => 40;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    final style = TextStyle(fontSize: 13, color: SatsumaColors.foreground);
    return ColoredBox(
      color: SatsumaColors.background,
      child: Container(
      margin: EdgeInsets.symmetric(horizontal: hPad),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: SatsumaColors.raised))),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        SizedBox(width: covers ? 24 : 51, child: Center(child: covers ? const Icon(RemixIcons.hashtag, size: 13) : const Icon(LucideIcons.music, size: 13))),
        const SizedBox(width: 16),
        if (editing) const SizedBox(width: 24),
        Expanded(flex: 3, child: Text('TITLE', style: style)),
        ..._cells(
          columns,
          duration: const Center(child: Icon(LucideIcons.clock3, size: 13)),
          artist: Text('ARTIST', style: style),
          album: Text('ALBUM', style: style),
          genre: Text('GENRE', style: style),
          year: Text('YEAR', style: style),
          rating: Text('RATING', style: style),
          favorite: const Center(child: Icon(LucideIcons.heart, size: 13)),
        ),
        if (editing) const SizedBox(width: 40),
      ]),
    ),
    );
  }

  @override
  bool shouldRebuild(_HeaderDelegate old) => old.columns != columns || old.covers != covers || old.editing != editing || old.hPad != hPad;
}

/// The cells after the title, in 1.2 order, for the visible [columns].
List<Widget> _cells(Set<String> columns,
    {required Widget duration, required Widget artist, required Widget album, required Widget genre, required Widget year, required Widget rating, required Widget favorite}) {
  const gap = SizedBox(width: 16);
  return [
    if (columns.contains('duration')) ...[gap, SizedBox(width: 51, child: duration)],
    if (columns.contains('artist')) ...[gap, Expanded(flex: 2, child: artist)],
    if (columns.contains('album')) ...[gap, Expanded(flex: 2, child: album)],
    if (columns.contains('genre')) ...[gap, Expanded(flex: 2, child: genre)],
    if (columns.contains('year')) ...[gap, Expanded(child: year)],
    if (columns.contains('rating') && showRatings) ...[gap, SizedBox(width: 80, child: rating)],
    if (columns.contains('favorite') && showFavorites) SizedBox(width: 40, child: favorite),
  ];
}

/// 1.2's row selection: a click selects, Ctrl toggles, Shift extends; one table at a time.
class SongSelection extends ChangeNotifier {
  List<Song>? _songs;
  Set<int> _rows = {};
  int? _anchor;

  bool has(List<Song> list, int i) => identical(_songs, list) && _rows.contains(i);

  void click(List<Song> list, int i) {
    final keys = HardwareKeyboard.instance;
    if (!identical(_songs, list)) {
      _songs = list;
      _rows = {};
      _anchor = null;
    }
    if (keys.isShiftPressed && _anchor != null) {
      _rows = {for (var j = min(_anchor!, i); j <= max(_anchor!, i); j++) j};
    } else if (keys.isControlPressed || keys.isMetaPressed) {
      _rows.contains(i) ? _rows.remove(i) : _rows.add(i);
      _anchor = i;
    } else {
      _rows = {i};
      _anchor = i;
    }
    notifyListeners();
  }

  /// What a drag from row [i] carries: the selection if the row is in it, else that row.
  List<Song> songsFor(List<Song> list, int i) => has(list, i) ? [for (final j in _rows.toList()..sort()) list[j]] : [list[i]];
}

final songSelection = SongSelection();

class TrackRow extends StatefulWidget {
  const TrackRow({
    super.key,
    required this.app,
    required this.songs,
    required this.index,
    this.wide = true,
    this.columns = _defaultColumns,
    this.cover = true,
    this.editIndex,
    this.onRemove,
    this.hPad = 0,
    this.transparent = false,
    this.onPlay,
    this.songDrag = true,
  });

  /// Rows drag out as songs (onto playlists, the queue); off inside the queue, which reorders.
  final bool songDrag;

  /// No row background (the full screen player draws rows over its tint).
  final bool transparent;

  /// Replaces playing the table from this row (the queue jumps instead).
  final VoidCallback? onPlay;
  final double hPad;
  final AppState app;
  final List<Song> songs;
  final int index;
  final bool wide;
  final Set<String> columns;
  final bool cover;

  /// In edit mode: the row's index for the drag handle, and removing it.
  final int? editIndex;
  final VoidCallback? onRemove;

  @override
  State<TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends State<TrackRow> {
  bool _hover = false;
  DateTime _lastClick = DateTime(0);

  void _play() => widget.onPlay != null ? widget.onPlay!() : widget.app.engine!.setQueue(widget.songs, widget.index);

  // Desktop: a click selects, a second click within 400 ms plays (1.2's double click). Counted by
  // hand: a double-tap recognizer would hold every click in the row (heart, stars) for 300 ms.
  void _click() {
    final now = DateTime.now();
    if (now.difference(_lastClick) < const Duration(milliseconds: 400)) {
      _lastClick = DateTime(0);
      _play();
    } else {
      _lastClick = now;
      songSelection.click(widget.songs, widget.index);
    }
  }

  Widget _link(String text, TextStyle style, VoidCallback? onTap) => Align(
        alignment: Alignment.centerLeft,
        child: Clickable(onTap: onTap, child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: songSelection, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final s = widget.songs[widget.index];
    final playingThis = widget.app.engine!.current?.id == s.id;
    final titleColor = playingThis ? SatsumaColors.primary : SatsumaColors.foreground;
    final desktop = isDesktop || widget.wide;
    final editing = widget.editIndex != null;
    final selected = songSelection.has(widget.songs, widget.index);
    final muted = mutedText(context, size: 14);
    final nav = NavScope.of(context);
    final number = widget.cover ? widget.index + 1 : (s.track ?? widget.index + 1);
    final row = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Desktop selects on click and plays on double click like 1.2; phones play on a tap.
        onTap: editing ? null : (desktop ? _click : _play),
        onSecondaryTapDown: (d) => showSongMenu(context, widget.app, s, d.globalPosition,
            onChanged: () => setState(() {}), selection: songSelection.songsFor(widget.songs, widget.index)),
        onLongPressStart: editing || desktop ? null : (d) => showSongMenu(context, widget.app, s, d.globalPosition, onChanged: () => setState(() {})),
        child: Container(
          height: widget.cover ? 66 : 40,
          margin: EdgeInsets.symmetric(horizontal: widget.hPad),
          color: widget.transparent
              ? (selected || _hover ? SatsumaColors.foreground.withValues(alpha: 0.08) : Colors.transparent)
              : selected
                  ? Color.alphaBlend(SatsumaColors.foreground.withValues(alpha: 0.08), SatsumaColors.background)
                  : _hover || playingThis
                      ? SatsumaColors.hover
                      : SatsumaColors.background,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            SizedBox(
              width: widget.cover ? 24 : 51,
              child: Center(
                child: playingThis
                    ? Icon(RemixIcons.play_fill, color: SatsumaColors.primary, size: 16)
                    : _hover && widget.editIndex == null
                        ? InkWell(onTap: _play, child: const Icon(RemixIcons.play_fill, size: 16))
                        : Text('$number', style: muted),
              ),
            ),
            const SizedBox(width: 16),
            if (widget.editIndex != null)
              ReorderableDragStartListener(
                index: widget.editIndex!,
                child: MouseRegion(cursor: SystemMouseCursors.grab, child: SizedBox(width: 24, child: Icon(LucideIcons.gripVertical, size: 16, color: SatsumaColors.muted))),
              ),
            Expanded(
              flex: 3,
              child: Row(children: [
                if (widget.cover) ...[Cover(widget.app, s.coverArt, size: 58, radius: 5), const SizedBox(width: 8)],
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.title, maxLines: widget.cover ? 2 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: titleColor, height: 1.3)),
                    if (widget.cover) Padding(padding: const EdgeInsets.only(top: 3), child: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted)),
                  ]),
                ),
              ]),
            ),
            ..._cells(
              widget.columns,
              duration: Center(child: Text(fmtTime(Duration(seconds: s.duration)), style: muted)),
              artist: _link(s.artist, muted, s.artistId == null ? null : () => nav.open(artistEntry(widget.app, s.artistId!, s.artist))),
              album: _link(s.album, muted, s.albumId == null ? null : () => nav.open(albumEntry(widget.app, Album(id: s.albumId!, name: s.album, artist: s.artist, artistId: s.artistId, coverArt: s.coverArt, year: s.year)))),
              genre: Text(s.genre ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
              year: Text(s.year == null ? '' : '${s.year}', style: muted),
              rating: Stars(
                rating: s.rating,
                size: 13,
                onRate: (r) {
                  final old = s.rating;
                  setState(() => s.rating = r);
                  widget.app.setRating(s.id, r, old).then((ok) {
                    if (ok || !mounted) return;
                    setState(() => s.rating = old);
                  });
                },
              ),
              favorite: (s.starred || _hover || !desktop)
                  ? InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () async {
                        setState(() => s.starred = !s.starred);
                        if (!await widget.app.setStarred(s.id, s.starred) && mounted) setState(() => s.starred = !s.starred);
                      },
                      child: SizedBox(
                        height: 32,
                        child: Icon(s.starred ? RemixIcons.heart_fill : LucideIcons.heart, size: 14, color: s.starred ? SatsumaColors.primary : SatsumaColors.foreground),
                      ),
                    )
                  : const SizedBox(),
            ),
            if (widget.onRemove != null)
              SizedBox(width: 40, child: IconButton(iconSize: 16, tooltip: 'Remove', icon: const Icon(LucideIcons.x), onPressed: widget.onRemove)),
          ]),
        ),
      ),
    );
    if (editing || !desktop || !widget.songDrag) return row;
    // Drag the row (or the selection) onto a sidebar playlist or the queue.
    final songs = songSelection.songsFor(widget.songs, widget.index);
    return Draggable<SongDrag>(
      data: SongDrag(songs),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: songDragFeedback(songs),
      child: row,
    );
  }
}
