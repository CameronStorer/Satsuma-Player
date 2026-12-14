import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../../core/search.dart';
import '../browse_pages.dart' show GenreScreen;
import '../library_pages.dart' show cachedLoad, libraryRefreshed, librarySearchIndex, loadAllAlbums, loadAllSongs;
import '../nav.dart';
import '../screens.dart' show albumEntry, artistEntry, createPlaylistDialog, loadPlaylists, playlistEntry;
import '../track_table.dart' show sortSongs;
import '../widgets.dart';
import 'fast_scroller.dart';
import 'phone_shell.dart';
import 'phone_theme.dart';

/// The 1.2 Android Playlists tab: a 3-column grid (or a list) with new playlist, download, sort,
/// search and the grid/list switch.
class PhonePlaylists extends StatefulWidget {
  const PhonePlaylists({super.key, required this.app});
  final AppState app;
  @override
  State<PhonePlaylists> createState() => _PhonePlaylistsState();
}

class _PhonePlaylistsState extends State<PhonePlaylists> {
  String get _sort => widget.app.get<String>('phonePlaylistsSort');
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The fast scrollbar's bubble for a playlist, by the sort in use.
  String _label(Playlist p) => switch (_sort) {
        'name' => FastScroller.letter(p.name),
        'rating' => p.rating == 0 ? '' : '${p.rating}★',
        _ => '',
      };

  List<Playlist> _shown(List<Playlist> all, String q) {
    final list = [
      for (final p in all)
        if (q.isEmpty || p.name.toLowerCase().contains(q.toLowerCase())) p,
    ];
    switch (_sort) {
      case 'name':
        list.sort((a, b) => a.pinned != b.pinned ? (a.pinned ? -1 : 1) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      case 'songs':
        list.sort((a, b) => b.songCount.compareTo(a.songCount));
      case 'duration':
        list.sort((a, b) => b.duration.compareTo(a.duration));
      case 'rating':
        list.sort((a, b) => b.rating.compareTo(a.rating));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final grid = app.get<bool>('phonePlaylistGrid');
    return ValueListenableBuilder(
      valueListenable: app.library,
      builder: (context, _, _) => FutureBuilder<List<Playlist>>(
        future: loadPlaylists(app),
        builder: (context, snap) => PhoneTabPage(
          title: 'Playlists',
          onRefresh: () async {
            await loadPlaylists(app, refresh: true);
            if (mounted) setState(() {});
          },
          actions: [
            IconButton(icon: const Icon(Icons.add), tooltip: 'New playlist', onPressed: () => createPlaylistDialog(context, app)),
            IconButton(icon: const Icon(Icons.download), tooltip: 'Download', onPressed: () => showSiteChooser(context, app)),
            sortButton(_sort, const [('name', 'Name'), ('songs', 'Most songs'), ('duration', 'Longest'), ('rating', 'Rating')], (v) => widget.app.set('phonePlaylistsSort', v, share: false)),
          ],
          trailing: [
            PopupMenuButton<String>(
              icon: const Icon(Icons.menu),
              onSelected: (v) => v == 'grid' ? app.set('phonePlaylistGrid', !grid, share: false) : generateCoversDialog(context, app, snap.data ?? const []),
              itemBuilder: (_) => [
                PopupMenuItem(value: 'grid', child: Text(grid ? 'List view' : 'Grid view')),
                const PopupMenuItem(value: 'covers', child: Text('Generate covers')),
              ],
            ),
          ],
          body: (q) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = _shown(snap.data!, q);
            void open(Playlist p) => NavScope.of(context).open(playlistEntry(app, p));
            void menu(Playlist p, Offset at) => showPlaylistMenu(context, app, p, at);
            Widget fast(Widget child) => FastScroller(controller: _scroll, itemCount: list.length, label: (i) => _label(list[i]), child: child);
            if (grid) {
              return fast(PinchGrid(
                app: app,
                id: 'playlists',
                controller: _scroll,
                count: list.length,
                tile: (context, i, size) => _Tile(
                  image: PlaylistCover(app, list[i], size: size, radius: 6),
                  title: list[i].name,
                  subtitle: count(list[i].songCount, 'song'),
                  onTap: () => open(list[i]),
                  onMenu: (at) => menu(list[i], at),
                ),
              ));
            }
            return fast(ListView.builder(
              controller: _scroll,
              itemCount: list.length,
              itemBuilder: (context, i) => PhoneRow(
                image: PlaylistCover(app, list[i], size: 52, radius: 4),
                title: list[i].name,
                subtitle: '${count(list[i].songCount, 'song')} • ${fmtLength(list[i].duration)}',
                onTap: () => open(list[i]),
                onMenu: (at) => menu(list[i], at),
              ),
            ));
          },
        ),
      ),
    );
  }
}

/// The 1.2 Android Tracks tab: "Tracks" with the song count under it; download, sort, shuffle,
/// search and grid; rows of cover, title, "artist • length" and the overflow menu.
class PhoneTracks extends StatefulWidget {
  const PhoneTracks({super.key, required this.app});
  final AppState app;
  @override
  State<PhoneTracks> createState() => _PhoneTracksState();
}

class _PhoneTracksState extends State<PhoneTracks> {
  String get _sort => widget.app.get<String>('phoneTracksSort');
  bool get _desc => const {'year', 'added', 'plays', 'rating'}.contains(_sort);
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// The fast scrollbar's bubble for a song, by the sort in use.
  String _label(Song s) => switch (_sort) {
        'title' => FastScroller.letter(s.title),
        'artist' => FastScroller.letter(s.artist),
        'album' => FastScroller.letter(s.album),
        'year' => s.year == null ? '' : '${s.year}',
        'rating' => s.rating == 0 ? '' : '${s.rating}★',
        _ => '',
      };

  static const _sorts = [
    ('title', 'Name'),
    ('artist', 'Artist'),
    ('album', 'Album'),
    ('year', 'Year (newest)'),
    ('added', 'Recently added'),
    ('plays', 'Most played'),
    ('rating', 'Rating'),
  ];

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final grid = app.get<bool>('phoneTracksGrid');
    return ListenableBuilder(
      listenable: Listenable.merge([app.library, libraryRefreshed]),
      builder: (context, _) => FutureBuilder<List<Song>>(
        future: cachedLoad(app, 'tracks', () => loadAllSongs(app)),
        builder: (context, snap) {
          var all = sortSongs(snap.data ?? const [], _sort);
          if (_desc) all = all.reversed.toList();
          return PhoneTabPage(
            title: 'Tracks',
            subtitle: snap.hasData ? count(all.length, 'song') : null,
            onRefresh: () async {
              await cachedLoad(app, 'tracks', () => loadAllSongs(app), refresh: true);
              if (mounted) setState(() {});
            },
            actions: [
              IconButton(icon: const Icon(Icons.download), tooltip: 'Download', onPressed: () => showSiteChooser(context, app)),
              sortButton(_sort, _sorts, (v) => app.set('phoneTracksSort', v, share: false)),
              IconButton(
                icon: const Icon(Icons.shuffle),
                tooltip: 'Shuffle',
                onPressed: all.isEmpty ? null : () => app.engine!.setQueue([...all]..shuffle(Random()), 0),
              ),
            ],
            trailing: [
              IconButton(
                icon: Icon(grid ? Icons.view_list : Icons.grid_view),
                tooltip: grid ? 'List view' : 'Grid view',
                onPressed: () => app.set('phoneTracksGrid', !grid, share: false),
              ),
            ],
            body: (q) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final list = q.isEmpty ? all : [for (final s in all) if (matchesQuery(songSearchText(s), q)) s];
              void play(int i) => app.engine!.setQueue(list, i);
              void menu(Song s, Offset at) => showSongMenu(context, app, s, at, onChanged: () => setState(() {}));
              Widget fast(Widget child) => FastScroller(controller: _scroll, itemCount: list.length, label: (i) => _label(list[i]), child: child);
              if (grid) {
                return fast(PinchGrid(
                  app: app,
                  id: 'tracks',
                  controller: _scroll,
                  count: list.length,
                  tile: (context, i, size) => _Tile(
                    image: Cover(app, list[i].coverArt, size: size, radius: 6),
                    title: list[i].title,
                    subtitle: list[i].artist,
                    onTap: () => play(i),
                    onMenu: (at) => menu(list[i], at),
                  ),
                ));
              }
              return fast(ListView.builder(
                controller: _scroll,
                itemCount: list.length,
                itemExtent: 60,
                itemBuilder: (context, i) => PhoneRow(
                  image: Cover(app, list[i].coverArt, size: 52, radius: 4),
                  title: list[i].title,
                  subtitle: songLine(app, list[i]),
                  onTap: () => play(i),
                  onMenu: (at) => menu(list[i], at),
                ),
              ));
            },
          );
        },
      ),
    );
  }
}

/// The 1.2 Android Library tab: the album catalogue (3 columns), artists or genres, picked from
/// the view menu; it remembers the view, the sort and grid or list.
class PhoneLibrary extends StatefulWidget {
  const PhoneLibrary({super.key, required this.app});
  final AppState app;
  @override
  State<PhoneLibrary> createState() => _PhoneLibraryState();
}

class _PhoneLibraryState extends State<PhoneLibrary> {
  AppState get app => widget.app;

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// Shared by the albums, artists and genres views: only one is shown at a time.
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _fast(int count, String Function(int i) label, Widget child) => FastScroller(controller: _scroll, itemCount: count, label: label, child: child);

  List<Album> _sorted(List<Album> all, String q, String sort) {
    final index = q.isEmpty ? null : librarySearchIndex(app, _rebuild);
    final list = [for (final a in all) if (q.isEmpty || matchesQuery(albumSearchText(a), q) || (index?.album(a.id, q) ?? false)) a];
    switch (sort) {
      case 'artist':
        list.sort((a, b) => a.artist.toLowerCase().compareTo(b.artist.toLowerCase()));
      case 'year':
        list.sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
      case 'plays':
        list.sort((a, b) => b.playCount.compareTo(a.playCount));
      case 'rating':
        list.sort((a, b) => b.rating.compareTo(a.rating));
      case 'random':
        list.shuffle();
    }
    return list;
  }

  Widget _viewMenu(String view) => PopupMenuButton<String>(
        icon: Icon(switch (view) { 'artists' => Icons.person_outline, 'genres' => Icons.label_outline, _ => Icons.album_outlined }),
        tooltip: 'Albums, artists or genres',
        onSelected: (v) => app.set('phoneLibraryView', v, share: false),
        itemBuilder: (_) => [
          for (final (v, l) in const [('albums', 'Albums'), ('artists', 'Artists'), ('genres', 'Genres')]) CheckedPopupMenuItem(value: v, checked: v == view, child: Text(l)),
        ],
      );

  Widget _gridToggle(String key) {
    final grid = app.get<bool>(key);
    return IconButton(
      icon: Icon(grid ? Icons.view_list : Icons.grid_view),
      tooltip: grid ? 'List view' : 'Grid view',
      onPressed: () => app.set(key, !grid, share: false),
    );
  }

  Widget _sortMenu(String key, List<(String, String)> options) =>
      sortButton(app.get<String>(key), options, (v) => app.set(key, v, share: false));

  @override
  Widget build(BuildContext context) {
    final view = app.get<String>('phoneLibraryView');
    if (view == 'genres') return _genres(context);
    if (view == 'artists') return _artists(context);
    return _albums(context);
  }

  Widget _genres(BuildContext context) => FutureBuilder<List<({String name, int songs, int albums})>>(
        future: cachedLoad(app, 'genreList', () => app.subsonic!.genreList()),
        builder: (context, snap) => PhoneTabPage(
          title: 'Genres',
          actions: [_viewMenu('genres')],
          body: (q) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final index = q.isEmpty ? null : librarySearchIndex(app, _rebuild);
            final list = [for (final g in snap.data!) if (q.isEmpty || matchesQuery(g.name, q) || (index?.genre(g.name, q) ?? false)) g]
              ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
            return _fast(list.length, (i) => FastScroller.letter(list[i].name), GridView.builder(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: 56, crossAxisSpacing: 8, mainAxisSpacing: 8),
              itemCount: list.length,
              itemBuilder: (context, i) => GenreTile(
                name: list[i].name,
                onTap: () => NavScope.of(context).open(NavEntry('genres', (_) => GenreScreen(app: app, genre: list[i].name))),
              ),
            ));
          },
        ),
      );

  Widget _artists(BuildContext context) => FutureBuilder<List<Artist>>(
        future: cachedLoad(app, 'artists', () => app.subsonic!.artists()),
        builder: (context, snap) => PhoneTabPage(
          title: 'Artists',
          subtitle: snap.hasData ? count(snap.data!.length, 'artist') : null,
          actions: [
            _viewMenu('artists'),
            _sortMenu('phoneArtistSort', const [('name', 'Name'), ('albums', 'Most albums'), ('random', 'Random')]),
          ],
          trailing: [_gridToggle('phoneArtistsGrid')],
          onRefresh: () async {
            await cachedLoad(app, 'artists', () => app.subsonic!.artists(), refresh: true);
            if (mounted) setState(() {});
          },
          body: (q) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final index = q.isEmpty ? null : librarySearchIndex(app, _rebuild);
            final list = [for (final a in snap.data!) if (q.isEmpty || matchesQuery(a.name, q) || (index?.artist(a.id, q) ?? false)) a];
            final sort = app.get<String>('phoneArtistSort');
            switch (sort) {
              case 'albums':
                list.sort((a, b) => b.albumCount.compareTo(a.albumCount));
              case 'random':
                list.shuffle();
              default:
                list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
            }
            void open(Artist a) => NavScope.of(context).open(artistEntry(app, a.id, a.name));
            String label(int i) => sort == 'name' ? FastScroller.letter(list[i].name) : '';
            if (app.get<bool>('phoneArtistsGrid')) {
              return _fast(list.length, label, PinchGrid(
                app: app,
                id: 'artists',
                controller: _scroll,
                count: list.length,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                spacing: 8,
                extraHeight: 66,
                tile: (context, i, size) => _Tile(
                  image: Cover(app, list[i].coverArt, size: size, radius: size / 2),
                  title: list[i].name,
                  subtitle: count(list[i].albumCount, 'album'),
                  onTap: () => open(list[i]),
                ),
              ));
            }
            return _fast(list.length, label, ListView.builder(
              controller: _scroll,
              itemCount: list.length,
              itemExtent: 60,
              itemBuilder: (context, i) => PhoneRow(
                image: Cover(app, list[i].coverArt, size: 52, radius: 26),
                title: list[i].name,
                subtitle: count(list[i].albumCount, 'album'),
                onTap: () => open(list[i]),
              ),
            ));
          },
        ),
      );

  Widget _albums(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([app.library, libraryRefreshed]),
        builder: (context, _) => FutureBuilder<List<Album>>(
          future: cachedLoad(app, 'albums', () => loadAllAlbums(app)),
          builder: (context, snap) => PhoneTabPage(
            title: 'Albums',
            subtitle: snap.hasData ? count(snap.data!.length, 'album') : null,
            actions: [
              _viewMenu('albums'),
              _sortMenu('phoneAlbumSort', const [('name', 'Name'), ('artist', 'Artist'), ('year', 'Year (newest)'), ('plays', 'Most played'), ('rating', 'Rating'), ('random', 'Random')]),
            ],
            trailing: [_gridToggle('phoneAlbumsGrid')],
            onRefresh: () async {
              await cachedLoad(app, 'albums', () => loadAllAlbums(app), refresh: true);
              if (mounted) setState(() {});
            },
            body: (q) {
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final sort = app.get<String>('phoneAlbumSort');
              final list = _sorted(snap.data!, q, sort);
              void open(Album a) => NavScope.of(context).open(albumEntry(app, a));
              void menu(Album a, Offset at) => showAlbumMenu(context, app, a, at);
              String label(int i) => switch (sort) {
                    'name' => FastScroller.letter(list[i].name),
                    'artist' => FastScroller.letter(list[i].artist),
                    'year' => list[i].year == null ? '' : '${list[i].year}',
                    'rating' => list[i].rating == 0 ? '' : '${list[i].rating}★',
                    _ => '',
                  };
              if (app.get<bool>('phoneAlbumsGrid')) {
                return _fast(list.length, label, PinchGrid(
                  app: app,
                  id: 'albums',
                  controller: _scroll,
                  count: list.length,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  spacing: 8,
                  extraHeight: 66,
                  tile: (context, i, size) => _Tile(
                    image: Cover(app, list[i].coverArt, size: size, radius: 4),
                    title: list[i].name,
                    subtitle: list[i].artist,
                    onTap: () => open(list[i]),
                    onMenu: (at) => menu(list[i], at),
                  ),
                ));
              }
              return _fast(list.length, label, ListView.builder(
                controller: _scroll,
                itemCount: list.length,
                itemExtent: 60,
                itemBuilder: (context, i) => PhoneRow(
                  image: Cover(app, list[i].coverArt, size: 52, radius: 4),
                  title: list[i].name,
                  subtitle: [list[i].artist, if (list[i].year != null) '${list[i].year}'].join(' • '),
                  onTap: () => open(list[i]),
                  onMenu: (at) => menu(list[i], at),
                ),
              ));
            },
          ),
        ),
      );
}

/// A 1.2 Android list row (item_horizontal_track.xml): 52 dp cover at 16 dp, title and a grey
/// line under it, the overflow menu on the right.
/// A song row's second line: artist and length, plus bitrate and format with "Show audio quality".
String songLine(AppState app, Song s) => [
      s.artist,
      fmtLength(s.duration),
      if (app.get<bool>('showQuality') && (s.bitRate > 0 || s.suffix.isNotEmpty))
        [if (s.bitRate > 0) '${s.bitRate} kbps', if (s.suffix.isNotEmpty) s.suffix.toUpperCase()].join(' '),
      if (app.get<bool>('showSongRating') && s.rating > 0) '★' * s.rating,
    ].join(' • ');

class PhoneRow extends StatelessWidget {
  const PhoneRow({super.key, required this.image, required this.title, required this.subtitle, required this.onTap, this.onMenu, this.highlight = false});
  final Widget image;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final void Function(Offset at)? onMenu;
  final bool highlight;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        onLongPress: onMenu == null ? null : () => onMenu!(_center(context)),
        child: SizedBox(
          height: 60,
          child: Row(children: [
            const SizedBox(width: 16),
            image,
            const SizedBox(width: 12),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium.copyWith(color: highlight ? Theme.of(context).colorScheme.primary : null)),
                const SizedBox(height: 2),
                Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelSmall),
              ]),
            ),
            if (onMenu != null)
              Builder(
                builder: (context) => IconButton(
                  icon: Icon(Icons.more_vert, size: 20, color: PhoneText.title),
                  onPressed: () => onMenu!(_center(context)),
                ),
              ),
            const SizedBox(width: 4),
          ]),
        ),
      );
}

Offset _center(BuildContext context) {
  final box = context.findRenderObject()! as RenderBox;
  return box.localToGlobal(box.size.center(Offset.zero));
}

/// A grid tile of the 1.2 Android catalogues (item_library_catalogue_album.xml): square cover,
/// title (LabelMedium, 8 dp above) and a grey line.
class _Tile extends StatelessWidget {
  const _Tile({required this.image, required this.title, required this.subtitle, required this.onTap, this.onMenu});
  final Widget image;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final void Function(Offset at)? onMenu;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        onLongPress: onMenu == null ? null : () => onMenu!(_center(context)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          image,
          const SizedBox(height: 8),
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium),
          Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelSmall),
        ]),
      );
}

/// A genre of the 1.2 Android home and catalogue: the name next to a bar in the accent color.
class GenreTile extends StatelessWidget {
  const GenreTile({super.key, required this.name, required this.onTap});
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Row(children: [
          Container(width: 4, height: 40, decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary, borderRadius: BorderRadius.circular(2))),
          const SizedBox(width: 12),
          Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: PhoneText.title))),
        ]),
      );
}
