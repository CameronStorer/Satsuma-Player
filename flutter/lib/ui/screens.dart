import 'dart:math';
import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:remixicon/remixicon.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'dominant_color.dart';
import 'artist_page.dart';
import 'library_pages.dart' show cachedLoad;
import 'nav.dart';
import 'shell.dart' show section;
import 'smart_playlist.dart';
import 'theme.dart';
import 'track_table.dart';
import 'widgets.dart';
import 'phone/phone_detail.dart';

// Screens of the content area. Layout, sizes and order follow the current desktop app
// (screenshots in the project's flutter-parity folder).

NavEntry albumEntry(AppState app, Album a) =>
    phoneUi ? NavEntry('albums', (_) => PhoneAlbumPage(app: app, album: a), ownBar: true) : NavEntry('albums', (_) => AlbumScreen(app: app, album: a));
NavEntry playlistEntry(AppState app, Playlist p) => NavEntry(
  'playlists',
  (_) => phoneUi ? PhonePlaylistPage(app: app, playlist: p) : PlaylistScreen(app: app, playlist: p),
  id: 'playlist:${p.id}',
  ownBar: phoneUi,
);
NavEntry artistEntry(AppState app, String id, String name) => phoneUi
    ? NavEntry('albums', (_) => PhoneArtistPage(app: app, id: id, name: name), ownBar: true)
    : NavEntry('albums', (_) => ArtistScreen(app: app, id: id, name: name));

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
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${snap.error}', style: mutedText(context)),
              TextButton(onPressed: _reload, child: const Text('Try again')),
            ],
          ),
        );
      }
      if (!snap.hasData) return const LoadingSkeleton();
      return widget.builder(context, snap.data as T, _reload);
    },
  );
}

/// Cover, label, big title, a detail line and the play pills: the top of album and playlist pages.
class DetailHeader extends StatelessWidget {
  const DetailHeader({
    super.key,
    required this.app,
    required this.cover,
    this.playlist,
    this.image,
    this.round = false,
    required this.label,
    required this.title,
    required this.songs,
    this.meta = const [],
    this.trailing = const [],
  });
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
    final vw = n > 90
        ? 1.3
        : n > 80
        ? 1.4
        : n > 70
        ? 1.5
        : n > 60
        ? 1.75
        : n > 50
        ? 1.875
        : n > 40
        ? 2
        : n > 30
        ? 2.25
        : n > 20
        ? 2.5
        : 3;
    return (MediaQuery.sizeOf(context).width * vw / 100).clamp(28.0, 44.0);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
    child: LayoutBuilder(
      builder: (context, box) {
        final small = box.maxWidth < 560;
        final size = small ? 140.0 : 200.0;
        final radius = round ? size / 2 : 5.0;
        final art = playlist != null
            ? PlaylistCover(app, playlist!, size: size, radius: radius)
            : image != null
            ? ClipRRect(
                borderRadius: BorderRadius.circular(radius),
                child: Image.network(
                  image!,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => Cover(app, cover, size: size, radius: radius),
                ),
              )
            : Cover(app, cover, size: size, radius: radius);
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label.toUpperCase(), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: small ? 28 : titleSize(context, title), fontWeight: FontWeight.w800, height: 1.2),
            ),
            if (meta.isNotEmpty) ...[const SizedBox(height: 4), ...meta],
            const SizedBox(height: 8),
            Row(
              children: [
                PlayPills(app: app, songs: songs),
                const Spacer(),
                ...trailing,
              ],
            ),
          ],
        );
        return small
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [art, const SizedBox(height: 16), info])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  art,
                  const SizedBox(width: 12),
                  Expanded(child: info),
                ],
              );
      },
    ),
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
      if (!snap.hasData) return LoadingSkeleton(padding: EdgeInsets.fromLTRB(32, 32, 32, 0));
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
    final dot = Text('  •  ', style: TextStyle(fontSize: 14, color: SatsumaColors.muted));
    final meta = <String>[
      if (album.year != null) '♫ ${album.year}',
      count(songs.length, 'track'),
      fmtLength(length),
      if (bytes > 0) '${(bytes / (1 << 20)).toStringAsFixed(2)} MiB',
      if (plays > 0) count(plays, 'play'),
    ];
    final genres = {
      for (final s in songs)
        if (s.genre != null && s.genre!.isNotEmpty) s.genre!,
      if (album.genre != null && album.genre!.isNotEmpty) album.genre!,
    };
    final q = Uri.encodeComponent('${album.artist} ${album.name}'.trim());
    final links = [
      ('lastfm', 'Last.fm', 'https://www.last.fm/music/${Uri.encodeComponent(album.artist)}/${Uri.encodeComponent(album.name)}'),
      ('listenbrainz', 'ListenBrainz', 'https://listenbrainz.org/search/?search_term=$q'),
      ('qobuz', 'Qobuz', 'https://www.qobuz.com/us-en/search/albums/$q'),
      ('spotify', 'Spotify', 'https://open.spotify.com/search/$q'),
    ];
    final tint = _tint ?? SatsumaColors.surface;
    return Stack(
      children: [
        Positioned.fill(
          child: app.get<bool>('albumBackground')
              ? HeaderBackground(image: app.subsonic?.coverUrl(album.coverArt, size: 600), blur: app.get<int>('albumBackgroundBlur'))
              : CustomPaint(painter: FadePainter(Color.lerp(tint, Colors.black, 0.34)!)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 83, 32, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 20, offset: Offset(0, 6))],
                    ),
                    child: Cover(app, album.coverArt, size: 225, radius: 5),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('ALBUM', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 8),
                        Text(
                          album.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: DetailHeader.titleSize(context, album.name), fontWeight: FontWeight.w800, height: 1.2),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          children: [
                            for (var i = 0; i < meta.length; i++) ...[if (i > 0) dot, Text(meta[i], style: const TextStyle(fontSize: 14))],
                          ],
                        ),
                        const SizedBox(height: 12),
                        InkWell(
                          onTap: album.artistId == null ? null : () => nav.open(artistEntry(app, album.artistId!, album.artist)),
                          child: Text(album.artist, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                        ),
                        const SizedBox(height: 20),
                        // Narrow page (queue open on a small window): the buttons wrap instead of running off.
                        LayoutBuilder(
                          builder: (context, box) {
                            final left = <Widget>[
                              PlayPills(app: app, songs: songs),
                              const SizedBox(width: 16),
                              IconButton(
                                tooltip: 'Album radio',
                                iconSize: 16,
                                icon: const Icon(LucideIcons.radio),
                                onPressed: () async {
                                  final radio = await app.subsonic!.similar(album.id, count: app.get<int>('radioCount'));
                                  if (radio.isNotEmpty) await app.engine!.setQueue(radio, 0);
                                },
                              ),
                            ];
                            final right = <Widget>[
                              StatefulBuilder(
                                builder: (context, set) => Stars(
                                  rating: album.rating,
                                  size: 16,
                                  onRate: (r) {
                                    final old = album.rating;
                                    set(() => album.rating = r);
                                    app.setRating(album.id, r, old).then((ok) => ok || !context.mounted ? null : set(() => album.rating = old));
                                  },
                                ),
                              ),
                              const SizedBox(width: 28),
                              if (showFavorites) StatefulBuilder(
                                builder: (context, set) => IconButton(
                                  tooltip: album.starred ? 'Remove from favorites' : 'Add to favorites',
                                  iconSize: 16,
                                  icon: Icon(album.starred ? RemixIcons.heart_fill : LucideIcons.heart, color: album.starred ? SatsumaColors.primary : null),
                                  onPressed: () {
                                    set(() => album.starred = !album.starred);
                                    app.setStarred(album.id, album.starred).then((ok) => ok || !context.mounted ? null : set(() => album.starred = !album.starred));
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
                            ];
                            return box.maxWidth < 420
                                ? Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 8, children: [...left, const SizedBox(width: 16), ...right])
                                : Row(children: [...left, const Spacer(), ...right]);
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 44),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (genres.isNotEmpty) ...[
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('GENRE', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          children: [
                            for (final g in genres)
                              InkWell(
                                borderRadius: BorderRadius.circular(5),
                                onTap: () async => app.engine!.setQueue(await app.subsonic!.random(size: 100, genre: g), 0),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: SatsumaColors.background.withValues(alpha: 0.5),
                                    borderRadius: BorderRadius.circular(5),
                                    border: Border.all(color: SatsumaColors.border),
                                  ),
                                  child: Text(g, style: TextStyle(fontSize: 14, color: SatsumaColors.foreground)),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(width: 24),
                  ],
                  if (app.get<bool>('externalLinks'))
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('EXTERNAL LINKS', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        ExternalLinks(app, links),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _albumMenu(BuildContext context, List<Song> songs, Offset at) async {
    final app = widget.app;
    final o = app.offline;
    final saved = o != null && songs.isNotEmpty && songs.every((s) => o.has(s.id));
    final choice = await showMenu<String>(
      popUpAnimationStyle: AnimationStyle.noAnimation, // 1.2 menus open and close at once
      context: context,
      position: menuAt(context, at),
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
class FadePainter extends CustomPainter {
  FadePainter(this.color, {this.fade = 400});
  final Color color;
  final double fade;

  @override
  void paint(Canvas canvas, Size size) {
    const bands = 64;
    final h = min(size.height, fade) / bands; // 1.2's headers fade out over 400 px
    for (var i = 0; i < bands; i++) {
      canvas.drawRect(Rect.fromLTRB(0, (i * h).floorToDouble(), size.width, ((i + 1) * h).floorToDouble()), Paint()..color = Color.lerp(color, SatsumaColors.background, (i + 0.5) / bands)!);
    }
  }

  @override
  bool shouldRepaint(FadePainter old) => old.color != color;
}

/// 1.2's album/artist background image: the art blurred at 70% under a fade into the page.
class HeaderBackground extends StatelessWidget {
  const HeaderBackground({super.key, required this.image, required this.blur, this.fallback});
  final String? image;

  /// Shown when [image] fails to load (an artist with no image of its own).
  final String? fallback;

  /// In rem (16 px), like 1.2's setting.
  final int blur;

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        if (image != null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            bottom: 64,
            child: Opacity(
              opacity: 0.7,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: blur * 16.0, sigmaY: blur * 16.0, tileMode: TileMode.decal),
                child: Image.network(image!, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback == null ? const SizedBox() : Image.network(fallback!, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())),
              ),
            ),
          ),
        Opacity(opacity: 0.9, child: CustomPaint(painter: FadePainter(const Color(0x0D000000), fade: double.infinity))),
      ]);
}

/// Brand icons that open the item on other services: (asset name, service name, url).
class ExternalLinks extends StatelessWidget {
  const ExternalLinks(this.app, this.links, {super.key});
  final AppState app;
  final List<(String, String, String)> links;

  /// Spotify links open in the Spotify app instead (1.2's "Use Spotify app").
  String _url(String icon, String url) {
    if (icon != 'spotify' || !app.get<bool>('spotifyApp')) return url;
    final path = Uri.parse(url).pathSegments; // search/<query>[/artists]
    return path.length > 1 ? 'spotify:search:${path[1]}' : url;
  }

  @override
  Widget build(BuildContext context) => Row(
    children: [
      // Settings > External links: a switch per site.
      for (final (icon, name, url) in links)
        if (app.get<bool>('link_$icon')) Tooltip(
          message: 'Open in $name',
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => launchUrl(Uri.parse(_url(icon, url))),
            child: Padding(padding: const EdgeInsets.all(10), child: Image.asset('assets/brands/$icon.png', width: 20, height: 20)),
          ),
        ),
    ],
  );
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
          if (!snap.hasData) return const LoadingSkeleton(padding: EdgeInsets.fromLTRB(32, 32, 32, 0));
          final songs = snap.data!;
          return TrackTable(
            app: app,
            songs: songs,
            toolbar: true,
            kind: 'playlist',
            sort: playlist.sort,
            onSort: (by, asc) => savePlaylistSort(app, playlist, by, asc),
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

/// Playlists with Satsuma ratings and pins, pinned first, then by rating, then by name.
/// The playlists with their Satsuma prefs, loaded once per library change (the sidebar, home and
/// Playlists page all ask on every rebuild).
Future<List<Playlist>> loadPlaylists(AppState app, {bool refresh = false}) => cachedLoad(app, 'playlists', () => _fetchPlaylists(app), refresh: refresh);

Future<List<Playlist>> _fetchPlaylists(AppState app) async {
  final nd = app.navidrome;
  final results = await Future.wait([
    app.subsonic!.playlists(),
    app.hub!.playlistPrefs(),
    if (nd != null) nd.smartPlaylists().catchError((_) => <String, Map<String, dynamic>>{}),
  ]);
  final list = results[0] as List<Playlist>;
  final prefs = results[1] as Map<String, dynamic>;
  final smart = results.length > 2 ? results[2] as Map<String, Map<String, dynamic>> : const {};
  for (final p in list) {
    p.smart = smart.containsKey(p.id);
    final pref = prefs[p.id];
    if (pref is Map) {
      p.rating = (pref['rating'] as num?)?.toInt() ?? 0;
      p.pinned = pref['pinned'] == true;
      p.cover = pref['cover'] is Map ? Map<String, dynamic>.from(pref['cover'] as Map) : null;
      final sort = pref['sort'];
      p.sort = sort is Map && sort['by'] is String ? (sort['by'] as String, sort['asc'] != false) : null;
    }
  }
  return list..sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    if (a.rating != b.rating) return b.rating - a.rating;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
}

/// Keeps [p]'s song order on the Satsuma server, so every device opens it sorted the same way.
void savePlaylistSort(AppState app, Playlist p, String by, bool asc) {
  p.sort = by == 'id' && asc ? null : (by, asc);
  app.hub!.setPlaylistPref(p).catchError((_) {});
}

/// 1.2's Create playlist: a name, and a switch that goes on to the smart playlist rules.
Future<void> createPlaylistDialog(BuildContext context, AppState app) async {
  final name = TextEditingController();
  var smart = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Create playlist'),
        content: SizedBox(
          width: 380,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: name,
              autofocus: true,
              decoration: const InputDecoration(labelText: 'Name'),
              onSubmitted: (_) => Navigator.pop(c, true),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Is smart playlist?'),
              subtitle: const Text('Songs come from rules, like rating or artist, and update by themselves'),
              value: smart,
              onChanged: (v) => set(() => smart = v),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(smart ? 'Next' : 'Create')),
        ],
      ),
    ),
  );
  if (ok == true && smart && context.mounted) return smartPlaylistDialog(context, app, name: name.text.trim());
  if (ok == true && name.text.trim().isNotEmpty) {
    await app.subsonic!.createPlaylist(name.text.trim(), const []);
    app.libraryChanged();
  }
}

/// Opens search results as the user types, waiting for a short pause.
Timer? _searchDebounce;
void searchAsYouType(AppNav nav, AppState app, String section, String q) {
  _searchDebounce?.cancel();
  if (q.trim().isEmpty) return;
  _searchDebounce = Timer(const Duration(milliseconds: 350), () {
    nav.open(
      NavEntry(
        section,
        (_) => SearchScreen(key: ValueKey(q.trim()), app: app, query: q.trim()),
        kind: 'search',
      ),
    );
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
        header: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PageTitle('Results for "$query"'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: CarouselRow(
                title: 'Albums',
                count: r.albums.length,
                item: (context, i, w) => AlbumCard(app: app, album: r.albums[i], width: w, onTap: () => nav.open(albumEntry(app, r.albums[i]))),
              ),
            ),
          ],
        ),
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
          header: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PageTitle(
                'Offline',
                count: songs.length,
                trailing: [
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
                ],
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 0, 32, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      songs.isEmpty
                          ? 'Use the download button on an album or playlist, or Download in a song\'s menu, to play it without a connection.'
                          : '${fmtBytes(o.bytes)} on this device${o.pending.isEmpty ? '' : ' • saving ${o.pending.length} more'}',
                      style: mutedText(context, size: 14),
                    ),
                    if (songs.isNotEmpty) ...[const SizedBox(height: 16), PlayPills(app: app, songs: songs)],
                  ],
                ),
              ),
            ],
          ),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text("Can't reach your music server", style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(
            saved == 0 ? 'Check your connection. Songs you download play even without one.' : 'You can still play the ${count(saved, 'song')} saved on this device.',
            style: mutedText(context, size: 14),
          ),
          if (saved > 0) ...[
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: () => NavScope.of(context).root(section(app, 'offline')), icon: const Icon(Icons.offline_pin_outlined), label: const Text('Open offline songs')),
          ],
        ],
      ),
    );
  }
}
