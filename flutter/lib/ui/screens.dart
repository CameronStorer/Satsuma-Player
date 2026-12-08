import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'nav.dart';
import 'shell.dart' show section;
import 'theme.dart';
import 'track_table.dart';
import 'widgets.dart';

// Screens of the content area. Layout, sizes and order follow the current desktop app
// (screenshots in the project's flutter-parity folder).

NavEntry albumEntry(AppState app, Album a) => NavEntry('albums', (_) => AlbumScreen(app: app, album: a));
NavEntry playlistEntry(AppState app, Playlist p) => NavEntry('playlists', (_) => PlaylistScreen(app: app, playlist: p), id: 'playlist:${p.id}');
NavEntry artistEntry(AppState app, String id, String name) => NavEntry('albums', (_) => ArtistScreen(app: app, id: id, name: name));

/// Loads once, shows a spinner, then builds.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, VoidCallback reload) builder;

  @override
  State<Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<Loader<T>> {
  late Future<T> _future = widget.load();

  void _reload() => setState(() => _future = widget.load());

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${snap.error}', style: mutedText(context)),
              TextButton(onPressed: _reload, child: const Text('Try again')),
            ]));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return widget.builder(context, snap.data as T, _reload);
        },
      );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.app});
  final AppState app;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final Map<String, Future<List<Album>>> _rows = {};
  late Future<List<Mix>> _mixes;
  late Future<List<Playlist>> _playlists;
  late Future<List<({String name, int songs})>> _genres;
  late Future<List<Album>> _featured;

  static const _albumRows = [
    ('random', 'Explore from your library', <String, String>{}),
    ('newest', 'Newly added releases', <String, String>{}),
    ('byYear', 'Recently released', {'fromYear': '3000', 'toYear': '0'}),
    ('recent', 'Recently played', <String, String>{}),
    ('frequent', 'Most played', <String, String>{}),
  ];

  @override
  void initState() {
    super.initState();
    final s = widget.app.subsonic!;
    _featured = s.albums('random', size: 1);
    _mixes = widget.app.hub!.mixes();
    _playlists = loadPlaylists(widget.app);
    _genres = s.genres();
    for (final (type, _, extra) in _albumRows) {
      _rows[type] = s.albums(type, size: 20, extra: extra);
    }
  }

  void _refresh(String type) => setState(() {
        final extra = _albumRows.firstWhere((r) => r.$1 == type).$3;
        _rows[type] = widget.app.subsonic!.albums(type, size: 20, extra: extra);
      });

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final nav = NavScope.of(context);
    Widget albums(String type, String title) => FutureBuilder(
          future: _rows[type],
          builder: (context, snap) => CarouselRow(
            title: title,
            onRefresh: () => _refresh(type),
            children: [for (final a in snap.data ?? const <Album>[]) AlbumCard(app: app, album: a, onTap: () => nav.open(albumEntry(app, a)))],
          ),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(32, 16, 32, 24), children: [
      FutureBuilder(
        future: _featured,
        builder: (context, snap) {
          if (snap.hasError) return _OfflineNotice(app: app);
          final a = snap.data?.firstOrNull;
          if (a == null) return const SizedBox(height: 248);
          return _Featured(app: app, album: a, onTap: () => nav.open(albumEntry(app, a)));
        },
      ),
      const SizedBox(height: 32),
      FutureBuilder(
        future: _mixes,
        builder: (context, snap) => CarouselRow(
          title: 'Made for you',
          children: [
            for (final m in snap.data ?? const <Mix>[])
              SizedBox(
                width: 186,
                child: InkWell(
                  onTap: () => app.engine!.setQueue(m.songs, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Cover(app, m.songs.first.coverArt, size: 186),
                    const SizedBox(height: 8),
                    Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
                    Text(m.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: mutedText(context)),
                  ]),
                ),
              ),
          ],
        ),
      ),
      FutureBuilder(
        future: _playlists,
        builder: (context, snap) => CarouselRow(
          title: 'Playlists',
          height: 222,
          children: [
            for (final p in snap.data ?? const <Playlist>[])
              SizedBox(
                width: 186,
                child: InkWell(
                  onTap: () => nav.open(playlistEntry(app, p)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    PlaylistCover(app, p, size: 186),
                    const SizedBox(height: 8),
                    Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w500)),
                  ]),
                ),
              ),
          ],
        ),
      ),
      FutureBuilder(
        future: _genres,
        builder: (context, snap) {
          final genres = snap.data ?? const [];
          if (genres.isEmpty) return const SizedBox.shrink();
          const colors = [Color(0xFFA78BFA), Color(0xFF5B21B6), Color(0xFFF5F5F5), Color(0xFF86C38A), Color(0xFFFF8C00), Color(0xFF3B82F6)];
          return Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Genres', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              LayoutBuilder(builder: (context, box) {
                final per = (box.maxWidth / 240).floor().clamp(2, 6);
                final w = (box.maxWidth - (per - 1) * 12) / per;
                return Wrap(spacing: 12, runSpacing: 12, children: [
                  for (var i = 0; i < genres.length && i < per * 2; i++)
                    InkWell(
                      onTap: () async => app.engine!.setQueue(await app.subsonic!.random(size: 100, genre: genres[i].name), 0),
                      child: Container(
                        width: w,
                        height: 48,
                        decoration: BoxDecoration(
                          color: SatsumaColors.surface,
                          borderRadius: BorderRadius.circular(4),
                          border: Border(left: BorderSide(color: colors[i % colors.length], width: 8)),
                        ),
                        padding: const EdgeInsets.only(left: 16),
                        alignment: Alignment.centerLeft,
                        child: Text(genres[i].name, style: const TextStyle(fontSize: 15)),
                      ),
                    ),
                ]);
              }),
            ]),
          );
        },
      ),
      for (final (type, title, _) in _albumRows) albums(type, title),
    ]);
  }
}

class _Featured extends StatelessWidget {
  const _Featured({required this.app, required this.album, required this.onTap});
  final AppState app;
  final Album album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 600;
    return InkWell(
        onTap: onTap,
        child: Container(
          height: narrow ? 168 : 248,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: SatsumaColors.surface),
          child: Stack(fit: StackFit.expand, children: [
            Opacity(opacity: 0.55, child: Cover(app, album.coverArt, size: 1200, radius: 0)),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0x00000000), Color(0x88000000)], begin: Alignment.topCenter, end: Alignment.bottomCenter))),
            Padding(
              padding: EdgeInsets.all(narrow ? 16 : 24),
              child: Row(children: [
                Cover(app, album.coverArt, size: narrow ? 136 : 200),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(album.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: narrow ? 26 : 44, fontWeight: FontWeight.w800, height: 1.1)),
                    const SizedBox(height: 8),
                    Text(album.artist, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text([album.genre, album.year].whereType<Object>().join(' • '), style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    SizedBox(height: narrow ? 8 : 24),
                  ]),
                ),
              ]),
            ),
          ]),
        ),
      );
  }
}

/// Cover, label, big title, a detail line and the play pills: the top of album and playlist pages.
class DetailHeader extends StatelessWidget {
  const DetailHeader({super.key, required this.app, required this.cover, this.playlist, this.image, this.round = false, required this.label, required this.title, required this.songs, this.meta = const [], this.trailing = const []});
  final AppState app;
  final String? cover;

  /// Set on playlist pages, so a generated cover shows instead of [cover].
  final Playlist? playlist;

  /// Artist pages: a picture URL (from Last.fm etc.) shown round.
  final String? image;
  final bool round;
  final String label;
  final String title;
  final List<Song> songs;
  final List<Widget> meta;
  final List<Widget> trailing;

  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFF2A2214), SatsumaColors.background], begin: Alignment.topCenter, end: Alignment.bottomCenter)),
        padding: const EdgeInsets.fromLTRB(32, 32, 32, 24),
        child: LayoutBuilder(builder: (context, box) {
          final small = box.maxWidth < 560;
          final size = small ? 140.0 : 224.0;
          final radius = round ? size / 2 : 6.0;
          final art = playlist != null
              ? PlaylistCover(app, playlist!, size: size, radius: radius)
              : image != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: Image.network(image!, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => Cover(app, cover, size: size, radius: radius)),
                    )
                  : Cover(app, cover, size: size, radius: radius);
          final info = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: small ? 30 : 44, fontWeight: FontWeight.w800, height: 1.15)),
            const SizedBox(height: 8),
            ...meta,
            const SizedBox(height: 16),
            Row(children: [PlayPills(app: app, songs: songs), const Spacer(), ...trailing]),
          ]);
          return small
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [art, const SizedBox(height: 16), info])
              : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [art, const SizedBox(width: 12), Expanded(child: info)]);
        }),
      );
}

class AlbumScreen extends StatelessWidget {
  const AlbumScreen({super.key, required this.app, required this.album});
  final AppState app;
  final Album album;

  @override
  Widget build(BuildContext context) => Loader<List<Song>>(
        load: () => app.subsonic!.albumSongs(album.id),
        builder: (context, songs, _) {
          final length = songs.fold<int>(0, (t, s) => t + s.duration);
          return TrackTable(
            app: app,
            songs: songs,
            trackNumbers: true,
            header: DetailHeader(
              app: app,
              cover: album.coverArt,
              label: 'ALBUM',
              title: album.name,
              songs: songs,
              meta: [
                Text([if (album.year != null) '${album.year}', count(songs.length, 'track'), fmtLength(length)].join(' • '), style: const TextStyle(fontSize: 14)),
                const SizedBox(height: 6),
                InkWell(
                  onTap: album.artistId == null ? null : () => NavScope.of(context).open(artistEntry(app, album.artistId!, album.artist)),
                  child: Text(album.artist, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
              trailing: [
                OfflineButton(app: app, songs: songs),
                StatefulBuilder(
                  builder: (context, set) => IconButton(
                    icon: Icon(album.starred ? Icons.favorite : Icons.favorite_border, color: album.starred ? SatsumaColors.primary : null),
                    onPressed: () {
                      set(() => album.starred = !album.starred);
                      app.subsonic!.star(album.id, album.starred);
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );
}

class PlaylistScreen extends StatelessWidget {
  const PlaylistScreen({super.key, required this.app, required this.playlist});
  final AppState app;
  final Playlist playlist;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: app.library, // cover and rating edits
        builder: (context, _, _) => _build(context),
      );

  Widget _build(BuildContext context) => Loader<List<Song>>(
        load: () => app.subsonic!.playlistSongs(playlist.id),
        builder: (context, songs, _) => TrackTable(
          app: app,
          songs: songs,
          header: DetailHeader(
            app: app,
            cover: playlist.coverArt,
            playlist: playlist,
            label: 'PLAYLIST',
            title: playlist.name,
            songs: songs,
            meta: [Text('${count(songs.length, 'track')} • ${fmtLength(songs.fold(0, (t, s) => t + s.duration))}', style: const TextStyle(fontSize: 14))],
            trailing: [
              OfflineButton(app: app, songs: songs),
              IconButton(
                tooltip: 'Edit cover',
                icon: const Icon(Icons.palette_outlined),
                onPressed: () => editPlaylistCover(context, app, playlist),
              ),
              const SizedBox(width: 8),
              StatefulBuilder(
                builder: (context, set) => Stars(
                  rating: playlist.rating,
                  size: 18,
                  onRate: (r) {
                    set(() => playlist.rating = r);
                    app.hub!.setPlaylistPref(playlist);
                    app.libraryChanged();
                  },
                ),
              ),
            ],
          ),
        ),
      );
}

/// All playlists as a table: #, title, length, tracks; with your ratings and pins.
class PlaylistsScreen extends StatelessWidget {
  const PlaylistsScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: app.library,
        builder: (context, _, _) => Loader<List<Playlist>>(
          key: ValueKey(app.library.value),
          load: () => loadPlaylists(app),
          builder: (context, items, reload) {
            final nav = NavScope.of(context);
            return Column(children: [
              PageTitle('Playlists', count: items.length, trailing: [
                TextButton(onPressed: () => createPlaylistDialog(context, app), child: const Text('Create Playlist')),
              ]),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final p = items[i];
                    final wide = MediaQuery.sizeOf(context).width >= 600;
                    return InkWell(
                      onTap: () => nav.open(playlistEntry(app, p)),
                      child: SizedBox(
                        height: 66,
                        child: Row(children: [
                          if (wide) SizedBox(width: 56, child: Center(child: Text('${i + 1}', style: mutedText(context, size: 14)))) else const SizedBox(width: 16),
                          PlaylistCover(app, p, size: 50),
                          const SizedBox(width: 12),
                          if (p.pinned) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.push_pin, size: 14)),
                          Expanded(
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5)),
                              if (!wide) Text('${count(p.songCount, 'song')} • ${fmtTime(Duration(seconds: p.duration))}', style: mutedText(context, size: 12.5)),
                            ]),
                          ),
                          StatefulBuilder(
                            builder: (context, set) => Stars(rating: p.rating, onRate: (r) {
                              set(() => p.rating = r);
                              app.hub!.setPlaylistPref(p).then((_) => app.libraryChanged());
                            }),
                          ),
                          if (wide) ...[
                            SizedBox(width: 96, child: Center(child: Text(fmtTime(Duration(seconds: p.duration)), style: mutedText(context, size: 14)))),
                            SizedBox(width: 72, child: Center(child: Text('${p.songCount}', style: mutedText(context, size: 14)))),
                          ],
                          IconButton(
                            tooltip: p.pinned ? 'Unpin' : 'Pin',
                            icon: Icon(p.pinned ? Icons.push_pin : Icons.push_pin_outlined, size: 18),
                            onPressed: () async {
                              p.pinned = !p.pinned;
                              await app.hub!.setPlaylistPref(p);
                              app.libraryChanged();
                            },
                          ),
                          const SizedBox(width: 8),
                        ]),
                      ),
                    );
                  },
                ),
              ),
            ]);
          },
        ),
      );
}

/// Playlists with Satsuma ratings and pins, pinned first, then by rating, then by name.
Future<List<Playlist>> loadPlaylists(AppState app) async {
  final results = await Future.wait([app.subsonic!.playlists(), app.hub!.playlistPrefs()]);
  final list = results[0] as List<Playlist>;
  final prefs = results[1] as Map<String, dynamic>;
  for (final p in list) {
    final pref = prefs[p.id];
    if (pref is Map) {
      p.rating = (pref['rating'] as num?)?.toInt() ?? 0;
      p.pinned = pref['pinned'] == true;
      p.cover = pref['cover'] is Map ? Map<String, dynamic>.from(pref['cover'] as Map) : null;
    }
  }
  return list
    ..sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (a.rating != b.rating) return b.rating - a.rating;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
}

Future<void> createPlaylistDialog(BuildContext context, AppState app) async {
  final name = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Create playlist'),
      content: TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Name'), onSubmitted: (_) => Navigator.pop(c, true)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Create')),
      ],
    ),
  );
  if (ok == true && name.text.trim().isNotEmpty) {
    await app.subsonic!.createPlaylist(name.text.trim(), const []);
    app.libraryChanged();
  }
}

class TracksScreen extends StatelessWidget {
  const TracksScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => Loader<List<Song>>(
        load: () async {
          final all = <Song>[];
          while (true) {
            final page = await app.subsonic!.allSongs(offset: all.length);
            all.addAll(page);
            if (page.length < 500 || all.length >= 5000) return all;
          }
        },
        builder: (context, songs, _) => TrackTable(app: app, songs: songs, header: PageTitle('Tracks', count: songs.length)),
      );
}

class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => Loader<List<Song>>(
        load: app.subsonic!.starredSongs,
        builder: (context, songs, _) => TrackTable(
          app: app,
          songs: songs,
          header: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PageTitle('Favorites', count: songs.length),
            Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 16), child: PlayPills(app: app, songs: songs)),
          ]),
        ),
      );
}

class AlbumsScreen extends StatelessWidget {
  const AlbumsScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => Loader<List<Album>>(
        load: () => app.subsonic!.albums('alphabeticalByName', size: 500),
        builder: (context, albums, _) => AlbumGrid(app: app, title: 'Albums', albums: albums),
      );
}

class AlbumGrid extends StatelessWidget {
  const AlbumGrid({super.key, required this.app, required this.title, required this.albums});
  final AppState app;
  final String title;
  final List<Album> albums;

  @override
  Widget build(BuildContext context) => CustomScrollView(slivers: [
        SliverToBoxAdapter(child: PageTitle(title, count: albums.length)),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 200, mainAxisSpacing: 16, crossAxisSpacing: 12, childAspectRatio: 0.7),
            itemCount: albums.length,
            itemBuilder: (context, i) => LayoutBuilder(
              builder: (context, box) => AlbumCard(app: app, album: albums[i], width: box.maxWidth, onTap: () => NavScope.of(context).open(albumEntry(app, albums[i]))),
            ),
          ),
        ),
      ]);
}

/// Artist page as in 1.2: picture and name, top songs, albums, similar artists, biography.
class ArtistScreen extends StatelessWidget {
  const ArtistScreen({super.key, required this.app, required this.id, required this.name});
  final AppState app;
  final String id;
  final String name;

  Future<(List<Album>, List<Song>, ({String bio, String? image, List<Artist> similar}))> _load() async {
    final s = app.subsonic!;
    final none = (bio: '', image: null, similar: const <Artist>[]);
    return (
      s.artistAlbums(id),
      s.topSongs(id, name).catchError((_) => <Song>[]),
      s.artistInfo(id).catchError((_) => none),
    ).wait;
  }

  @override
  Widget build(BuildContext context) => Loader(
        load: _load,
        builder: (context, r, _) {
          final (albums, top, info) = r;
          final nav = NavScope.of(context);
          final pad = const EdgeInsets.symmetric(horizontal: 32);
          return TrackTable(
            app: app,
            songs: top,
            header: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              DetailHeader(
                app: app,
                cover: albums.firstOrNull?.coverArt,
                image: info.image,
                round: true,
                label: 'ARTIST',
                title: name,
                songs: top,
                meta: [Text('${count(albums.length, 'album')} • ${count(albums.fold(0, (t, a) => t + a.songCount), 'song')}', style: const TextStyle(fontSize: 14))],
              ),
              if (top.isNotEmpty) Padding(padding: pad.copyWith(top: 8), child: const Text('Top songs', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700))),
            ]),
            footer: Padding(
              padding: pad.copyWith(top: 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                CarouselRow(title: 'Albums', children: [for (final a in albums) AlbumCard(app: app, album: a, onTap: () => nav.open(albumEntry(app, a)))]),
                if (info.similar.isNotEmpty)
                  CarouselRow(
                    title: 'Similar artists',
                    height: 200,
                    children: [
                      for (final a in info.similar)
                        InkWell(
                          onTap: () => nav.open(artistEntry(app, a.id, a.name)),
                          child: SizedBox(
                            width: 140,
                            child: Column(children: [
                              Cover(app, a.coverArt, size: 140, radius: 70),
                              const SizedBox(height: 8),
                              Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                            ]),
                          ),
                        ),
                    ],
                  ),
                if (info.bio.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text('About $name', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(info.bio, style: mutedText(context, size: 14).copyWith(height: 1.5)),
                ],
              ]),
            ),
          );
        },
      );
}

/// Opens search results as the user types, waiting for a short pause.
Timer? _searchDebounce;
void searchAsYouType(AppNav nav, AppState app, String section, String q) {
  _searchDebounce?.cancel();
  if (q.trim().isEmpty) return;
  _searchDebounce = Timer(const Duration(milliseconds: 350), () {
    nav.open(NavEntry(section, (_) => SearchScreen(key: ValueKey(q.trim()), app: app, query: q.trim()), kind: 'search'));
  });
}

class SearchScreen extends StatelessWidget {
  const SearchScreen({super.key, required this.app, required this.query});
  final AppState app;
  final String query;

  @override
  Widget build(BuildContext context) => Loader(
        load: () => app.subsonic!.search(query),
        builder: (context, r, _) {
          final nav = NavScope.of(context);
          return TrackTable(
            app: app,
            songs: r.songs,
            header: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PageTitle('Results for "$query"'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: CarouselRow(
                  title: 'Albums',
                  children: [for (final a in r.albums) AlbumCard(app: app, album: a, onTap: () => nav.open(albumEntry(app, a)))],
                ),
              ),
            ]),
          );
        },
      );
}

/// Songs saved on this device; plays without a connection.
class OfflineScreen extends StatelessWidget {
  const OfflineScreen({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final o = app.offline!;
    return ListenableBuilder(
      listenable: o,
      builder: (context, _) {
        final songs = o.songs.values.toList().reversed.toList(); // newest first
        return TrackTable(
          app: app,
          songs: songs,
          header: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PageTitle('Offline', count: songs.length, trailing: [
              if (songs.isNotEmpty)
                TextButton(
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Remove all downloads?'),
                        content: Text('Frees ${fmtBytes(o.bytes)} on this device. The songs stay on your server.'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove all')),
                        ],
                      ),
                    );
                    if (ok == true) await o.remove(o.songs.keys);
                  },
                  child: const Text('Remove all'),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 0, 32, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  songs.isEmpty
                      ? 'Use the download button on an album or playlist, or Download in a song\'s menu, to play it without a connection.'
                      : '${fmtBytes(o.bytes)} on this device${o.pending.isEmpty ? '' : ' • saving ${o.pending.length} more'}',
                  style: mutedText(context, size: 14),
                ),
                if (songs.isNotEmpty) ...[const SizedBox(height: 16), PlayPills(app: app, songs: songs)],
              ]),
            ),
          ]),
        );
      },
    );
  }
}

/// Home when the music server can't be reached: point at the songs saved on this device.
class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final saved = app.offline?.songs.length ?? 0;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(color: SatsumaColors.surface, borderRadius: BorderRadius.circular(6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text("Can't reach your music server", style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(
          saved == 0 ? 'Check your connection. Songs you download play even without one.' : 'You can still play the ${count(saved, 'song')} saved on this device.',
          style: mutedText(context, size: 14),
        ),
        if (saved > 0) ...[
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => NavScope.of(context).root(section(app, 'offline')),
            icon: const Icon(Icons.offline_pin_outlined),
            label: const Text('Open offline songs'),
          ),
        ],
      ]),
    );
  }
}
