import 'dart:math';
import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:remixicon/remixicon.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'dominant_color.dart';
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

  /// 1.2's calculateTitleSize: clamp(1.75rem, 3vw, 2.75rem), smaller for long titles.
  static double titleSize(BuildContext context, String title) {
    final n = title.length;
    final vw = n > 90 ? 1.3 : n > 80 ? 1.4 : n > 70 ? 1.5 : n > 60 ? 1.75 : n > 50 ? 1.875 : n > 40 ? 2 : n > 30 ? 2.25 : n > 20 ? 2.5 : 3;
    return (MediaQuery.sizeOf(context).width * vw / 100).clamp(28.0, 44.0);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
        child: LayoutBuilder(builder: (context, box) {
          final small = box.maxWidth < 560;
          final size = small ? 140.0 : 200.0;
          final radius = round ? size / 2 : 5.0;
          final art = playlist != null
              ? PlaylistCover(app, playlist!, size: size, radius: radius)
              : image != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: Image.network(image!, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => Cover(app, cover, size: size, radius: radius)),
                    )
                  : Cover(app, cover, size: size, radius: radius);
          final info = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(label.toUpperCase(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: small ? 28 : titleSize(context, title), fontWeight: FontWeight.w800, height: 1.2)),
            if (meta.isNotEmpty) ...[const SizedBox(height: 4), ...meta],
            const SizedBox(height: 8),
            Row(children: [PlayPills(app: app, songs: songs), const Spacer(), ...trailing]),
          ]);
          return small
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [art, const SizedBox(height: 16), info])
              : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [art, const SizedBox(width: 12), Expanded(child: info)]);
        }),
      );
}

/// The 1.2 album page: a header tinted with the cover's color (cover, label, title, year /
/// tracks / length / size / plays, artist, play pills, album radio, rating, favorite, menu),
/// genres and external links, then a search bar and the numbered track list.
class AlbumScreen extends StatefulWidget {
  const AlbumScreen({super.key, required this.app, required this.album});
  final AppState app;
  final Album album;

  @override
  State<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends State<AlbumScreen> {
  late final Future<List<Song>> _songs = widget.app.subsonic!.albumSongs(widget.album.id);
  Color? _tint;

  @override
  void initState() {
    super.initState();
    final url = widget.app.subsonic?.coverUrl(widget.album.coverArt, size: 64);
    if (url != null) {
      dominantColor(NetworkImage(url)).then((c) {
        if (mounted) setState(() => _tint = c);
      });
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _songs,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text("Couldn't load this album", style: mutedText(context, size: 14)));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final songs = snap.data!;
          return TrackTable(app: widget.app, songs: songs, trackNumbers: true, albumToolbar: true, hPad: 32, kind: 'album', header: _header(context, songs));
        },
      );

  Widget _header(BuildContext context, List<Song> songs) {
    final app = widget.app, album = widget.album;
    final nav = NavScope.of(context);
    final length = songs.fold<int>(0, (t, s) => t + s.duration);
    final bytes = songs.fold<int>(0, (t, s) => t + s.size);
    final plays = album.playCount > 0 ? album.playCount : songs.fold<int>(0, (t, s) => t + s.playCount);
    const dot = Text('  •  ', style: TextStyle(fontSize: 14, color: SatsumaColors.muted));
    final meta = <String>[
      if (album.year != null) '♫ ${album.year}',
      count(songs.length, 'track'),
      fmtLength(length),
      if (bytes > 0) '${(bytes / (1 << 20)).toStringAsFixed(2)} MiB',
      if (plays > 0) count(plays, 'play'),
    ];
    final genres = {for (final s in songs) if (s.genre != null && s.genre!.isNotEmpty) s.genre!, if (album.genre != null && album.genre!.isNotEmpty) album.genre!};
    final q = Uri.encodeComponent('${album.artist} ${album.name}'.trim());
    final links = [
      ('lastfm', 'Last.fm', 'https://www.last.fm/music/${Uri.encodeComponent(album.artist)}/${Uri.encodeComponent(album.name)}'),
      ('listenbrainz', 'ListenBrainz', 'https://listenbrainz.org/search/?search_term=$q'),
      ('qobuz', 'Qobuz', 'https://www.qobuz.com/us-en/search/albums/$q'),
      ('spotify', 'Spotify', 'https://open.spotify.com/search/$q'),
    ];
    final tint = _tint ?? SatsumaColors.surface;
    return Stack(children: [
      Positioned.fill(
        child: CustomPaint(painter: _FadePainter(Color.lerp(tint, Colors.black, 0.34)!)),
      ),
      Padding(
      padding: const EdgeInsets.fromLTRB(32, 83, 32, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 20, offset: Offset(0, 6))]),
            child: Cover(app, album.coverArt, size: 225, radius: 5),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('ALBUM', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(album.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: DetailHeader.titleSize(context, album.name), fontWeight: FontWeight.w800, height: 1.2)),
              const SizedBox(height: 6),
              Wrap(children: [
                for (var i = 0; i < meta.length; i++) ...[if (i > 0) dot, Text(meta[i], style: const TextStyle(fontSize: 14))],
              ]),
              const SizedBox(height: 12),
              InkWell(
                onTap: album.artistId == null ? null : () => nav.open(artistEntry(app, album.artistId!, album.artist)),
                child: Text(album.artist, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              ),
              const SizedBox(height: 20),
              Row(children: [
                PlayPills(app: app, songs: songs),
                const SizedBox(width: 16),
                IconButton(
                  tooltip: 'Album radio',
                  iconSize: 16,
                  icon: const Icon(LucideIcons.radio),
                  onPressed: () async {
                    final radio = await app.subsonic!.similar(album.id, count: 50);
                    if (radio.isNotEmpty) await app.engine!.setQueue(radio, 0);
                  },
                ),
                const Spacer(),
                StatefulBuilder(
                  builder: (context, set) => Stars(
                    rating: album.rating,
                    size: 16,
                    onRate: (r) {
                      set(() => album.rating = r);
                      app.subsonic!.rate(album.id, r);
                    },
                  ),
                ),
                const SizedBox(width: 28),
                StatefulBuilder(
                  builder: (context, set) => IconButton(
                    tooltip: album.starred ? 'Remove from favorites' : 'Add to favorites',
                    iconSize: 16,
                    icon: Icon(album.starred ? RemixIcons.heart_fill : LucideIcons.heart, color: album.starred ? SatsumaColors.primary : null),
                    onPressed: () {
                      set(() => album.starred = !album.starred);
                      app.subsonic!.star(album.id, album.starred);
                    },
                  ),
                ),
                const SizedBox(width: 16),
                Builder(
                  builder: (context) => IconButton(
                    tooltip: 'More',
                    iconSize: 16,
                    icon: const Icon(LucideIcons.ellipsis),
                    onPressed: () {
                      final box = context.findRenderObject() as RenderBox;
                      _albumMenu(context, songs, box.localToGlobal(Offset(0, box.size.height)));
                    },
                  ),
                ),
              ]),
            ]),
          ),
        ]),
        const SizedBox(height: 44),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (genres.isNotEmpty) ...[
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('GENRE', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Wrap(spacing: 6, children: [
                for (final g in genres)
                  InkWell(
                    borderRadius: BorderRadius.circular(5),
                    onTap: () async => app.engine!.setQueue(await app.subsonic!.random(size: 100, genre: g), 0),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0x800C0C0C), borderRadius: BorderRadius.circular(5), border: Border.all(color: const Color(0xFF2E2E2E))),
                      child: Text(g, style: const TextStyle(fontSize: 14, color: Color(0xFFC9C9C9))),
                    ),
                  ),
              ]),
            ]),
            const SizedBox(width: 24),
          ],
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('EXTERNAL LINKS', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Row(children: [
              for (final (icon, name, url) in links)
                Tooltip(
                  message: 'Open in $name',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(4),
                    onTap: () => launchUrl(Uri.parse(url)),
                    child: Padding(padding: const EdgeInsets.all(10), child: Image.asset('assets/brands/$icon.png', width: 20, height: 20)),
                  ),
                ),
            ]),
          ]),
        ]),
      ]),
      ),
    ]);
  }

  Future<void> _albumMenu(BuildContext context, List<Song> songs, Offset at) async {
    final app = widget.app;
    final o = app.offline;
    final saved = o != null && songs.isNotEmpty && songs.every((s) => o.has(s.id));
    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
      items: [
        const PopupMenuItem(value: 'playlist', height: 36, child: Text('Add to playlist')),
        if (o != null) PopupMenuItem(value: 'offline', height: 36, child: Text(saved ? 'Remove download' : 'Download for offline')),
        if (widget.album.artistId != null) const PopupMenuItem(value: 'artist', height: 36, child: Text('Go to artist')),
      ],
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'playlist':
        await addToPlaylistDialog(context, app, songs);
      case 'offline':
        if (saved) {
          o.remove(songs.map((s) => s.id));
        } else {
          o?.download(songs);
        }
      case 'artist':
        NavScope.of(context).open(artistEntry(app, widget.album.artistId!, widget.album.artist));
    }
  }
}

/// A top-to-bottom fade into the page background, drawn in bands (a plain LinearGradient over a
/// tall box renders cut off on some Linux GPUs).
class _FadePainter extends CustomPainter {
  _FadePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const bands = 64;
    final h = min(size.height, 400) / bands; // 1.2 fades out over 400 px
    for (var i = 0; i < bands; i++) {
      canvas.drawRect(Rect.fromLTWH(0, i * h, size.width, h + 1), Paint()..color = Color.lerp(color, SatsumaColors.background, (i + 0.5) / bands)!);
    }
  }

  @override
  bool shouldRepaint(_FadePainter old) => old.color != color;
}

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({super.key, required this.app, required this.playlist});
  final AppState app;
  final Playlist playlist;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  late Future<List<Song>> _songs = _load();

  Future<List<Song>> _load() => widget.app.subsonic!.playlistSongs(widget.playlist.id);

  @override
  Widget build(BuildContext context) {
    final app = widget.app, playlist = widget.playlist;
    return ValueListenableBuilder(
      valueListenable: app.library, // cover and rating edits
      builder: (context, _, _) => FutureBuilder(
        future: _songs,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text("Couldn't load this playlist", style: mutedText(context, size: 14)));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final songs = snap.data!;
          return TrackTable(
            app: app,
            songs: songs,
            toolbar: true,
            kind: 'playlist',
            onRefresh: () => setState(() => _songs = _load()),
            onMore: (context, at) => showPlaylistMenu(context, app, playlist, at, songs: songs, onDeleted: () => NavScope.of(context).back()),
            onSave: (list) async {
              await app.subsonic!.setPlaylistSongs(playlist.id, [for (final s in list) s.id]);
              app.libraryChanged();
              setState(() => _songs = _load());
            },
            header: DetailHeader(app: app, cover: playlist.coverArt, playlist: playlist, label: 'Playlist', title: playlist.name, songs: songs),
          );
        },
      ),
    );
  }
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
                CarouselRow(title: 'Albums', count: albums.length, item: (context, i, w) => AlbumCard(app: app, album: albums[i], width: w, onTap: () => nav.open(albumEntry(app, albums[i])))),
                const SizedBox(height: 44),
                if (info.similar.isNotEmpty)
                  CarouselRow(
                    title: 'Similar artists',
                    count: info.similar.length,
                    item: (context, i, w) => MediaCard(
                      width: w,
                      image: Cover(app, info.similar[i].coverArt, size: w, radius: w / 2),
                      title: info.similar[i].name,
                      onTap: () => nav.open(artistEntry(app, info.similar[i].id, info.similar[i].name)),
                    ),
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
                  count: r.albums.length,
                  item: (context, i, w) => AlbumCard(app: app, album: r.albums[i], width: w, onTap: () => nav.open(albumEntry(app, r.albums[i]))),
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
class OfflineNotice extends StatelessWidget {
  const OfflineNotice({super.key, required this.app});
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
