import 'dart:async';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'dominant_color.dart';
import 'nav.dart';
import 'screens.dart';
import 'item_config.dart';
import 'theme.dart';
import 'widgets.dart';

/// The 1.2 home page: the featured album, the Satsuma server's rows (Made for you, your month so
/// far, On repeat, Rediscover), then Playlists, Genres and the album rows.
/// The home rows, in their default order, for Settings > Home page configuration.
const homeItemLabels = {
  'mixes': 'Made for you',
  'recap': 'Your month so far',
  'onRepeat': 'On repeat and Rediscover',
  'playlists': 'Playlists',
  'genres': 'Genres',
  'random': 'Explore from your library',
  'newest': 'Newly added releases',
  'byYear': 'Recently released',
  'recent': 'Recently played',
  'frequent': 'Most played',
};

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.app});
  final AppState app;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  final _titleShown = ValueNotifier(false);
  final Map<String, Future<List<Album>>> _rows = {};
  late Future<List<Album>> _featured;
  late Future<List<Mix>> _mixes;
  late Future<({List<Song> onRepeat, List<Song> rediscover})?> _home;
  late Future<Map<String, dynamic>?> _recap;
  late Future<List<Playlist>> _playlists;
  late Future<List<({String name, int songs})>> _genres;

  // 1.2's default home order after Playlists and Genres.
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
    final s = widget.app.subsonic!, hub = widget.app.hub!;
    _featured = s.albums('random', size: 20);
    _mixes = hub.mixes().catchError((_) => <Mix>[]);
    _home = hub.home().catchError((_) => null);
    _recap = hub.recap().catchError((_) => null);
    _playlists = loadPlaylists(widget.app);
    _genres = s.genres();
    for (final (type, _, extra) in _albumRows) {
      _rows[type] = s.albums(type, size: 20, extra: extra);
    }
    _scroll.addListener(() => _titleShown.value = _scroll.offset > 200);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _titleShown.dispose();
    super.dispose();
  }

  void _refresh(String type) => setState(() {
    final extra = _albumRows.firstWhere((r) => r.$1 == type).$3;
    _rows[type] = widget.app.subsonic!.albums(type, size: 20, extra: extra);
  });

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final nav = NavScope.of(context);
    // RepaintBoundary: scrolling moves each row without repainting it (the banner's blur is costly).
    Widget section(Widget child) => RepaintBoundary(child: Padding(padding: const EdgeInsets.only(bottom: 44), child: child));
    Widget songRow(String title, List<Song> songs) => section(
      CarouselRow(
        title: title,
        count: songs.length,
        item: (context, i, w) => MediaCard(
          width: w,
          image: Cover(app, songs[i].coverArt, size: w, radius: 5),
          title: songs[i].title,
          subtitle: songs[i].artist,
          onTap: () => app.engine!.setQueue(songs, i),
          onPlay: (how) => playSongs(app, [songs[i]], how),
          onMenu: (at) => showSongMenu(context, app, songs[i], at),
        ),
      ),
    );
    Widget albums(String type, String title) => FutureBuilder(
      future: _rows[type],
      builder: (context, snap) {
        final list = snap.data ?? const <Album>[];
        return section(
          CarouselRow(
            title: title,
            count: list.length,
            onRefresh: () => _refresh(type),
            item: (context, i, w) => AlbumCard(app: app, album: list[i], width: w, onTap: () => nav.open(albumEntry(app, list[i]))),
          ),
        );
      },
    );

    return Stack(
      children: [
        // Every row stays built: a lazy ListView dropped rows scrolled out of view and rebuilt them
        // (empty for a frame, images reloading), so the page jumped while scrolling back.
        SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(32, 80, 32, 80),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FutureBuilder(
                future: _featured,
                builder: (context, snap) {
                  if (snap.hasError) return section(OfflineNotice(app: app));
                  if (!app.get<bool>('homeCarousel')) return const SizedBox.shrink();
                  final list = [
                    for (final a in snap.data ?? const <Album>[])
                      if (a.coverArt != null) a,
                  ];
                  if (list.isEmpty) return const SizedBox(height: 248 + 44);
                  return section(FeaturedCarousel(app: app, albums: list));
                },
              ),
              // Settings > Home page configuration (1.2): which rows, in what order.
              ...() {
                final rows = <String, Widget>{
                'mixes': FutureBuilder(
                future: _mixes,
                builder: (context, snap) {
                  final mixes = snap.data ?? const <Mix>[];
                  return mixes.isEmpty
                      ? const SizedBox.shrink()
                      : section(
                          CarouselRow(
                            title: 'Made for you',
                            count: mixes.length,
                            item: (context, i, w) => MediaCard(
                              width: w,
                              image: Cover(app, mixes[i].songs.firstOrNull?.coverArt, size: w, radius: 5),
                              label: mixes[i].title,
                              title: '',
                              subtitle: mixes[i].description,
                              onTap: () => app.engine!.setQueue(mixes[i].songs, 0),
                            ),
                          ),
                        );
                },
              ),
                'recap': FutureBuilder(
                future: _recap,
                builder: (context, snap) {
                  final r = snap.data;
                  if (r == null || (r['plays'] as num? ?? 0) < 5) return const SizedBox.shrink();
                  return section(RecapCard(recap: r));
                },
              ),
                'onRepeat': FutureBuilder(
                future: _home,
                builder: (context, snap) {
                  final h = snap.data;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [if (h != null && h.onRepeat.isNotEmpty) songRow('On repeat', h.onRepeat), if (h != null && h.rediscover.isNotEmpty) songRow('Rediscover', h.rediscover)],
                  );
                },
              ),
                'playlists': FutureBuilder(
                future: _playlists,
                builder: (context, snap) {
                  final list = snap.data ?? const <Playlist>[];
                  return section(
                    CarouselRow(
                      title: 'Playlists',
                      count: list.length,
                      onRefresh: () => setState(() => _playlists = loadPlaylists(app, refresh: true)),
                      item: (context, i, w) => MediaCard(
                        width: w,
                        image: PlaylistCover(app, list[i], size: w, radius: 5),
                        title: list[i].name,
                        onTap: () => nav.open(playlistEntry(app, list[i])),
                        onPlay: (how) async => playSongs(app, await app.subsonic!.playlistSongs(list[i].id), how),
                      ),
                    ),
                  );
                },
              ),
                'genres': FutureBuilder(
                future: _genres,
                builder: (context, snap) => GenreGrid(app: app, genres: [for (final g in snap.data ?? const <({String name, int songs})>[]) g.name]),
              ),
                  for (final (type, title, _) in _albumRows) type: albums(type, title),
                };
                return [for (final id in shownItems(app, 'homeItems', homeItemLabels.keys)) rows[id]!];
              }(),
            ],
          ),
        ),
        // 1.2 shows the page title in a bar once the banner scrolls away.
        ValueListenableBuilder(
          valueListenable: _titleShown,
          builder: (context, shown, _) => IgnorePointer(
            ignoring: !shown,
            child: AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: Container(
                height: 65,
                color: SatsumaColors.backgroundAlt,
                padding: const EdgeInsets.only(left: 12),
                alignment: Alignment.centerLeft,
                child: const Text('Home', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The 1.2 single featured album: a 248 px banner tinted with the cover's dominant color over a
/// blurred copy of the cover, the cover with its shadow and play buttons, big title, arrows.
class FeaturedCarousel extends StatefulWidget {
  const FeaturedCarousel({super.key, required this.app, required this.albums});
  final AppState app;
  final List<Album> albums;

  @override
  State<FeaturedCarousel> createState() => _FeaturedCarouselState();
}

class _FeaturedCarouselState extends State<FeaturedCarousel> {
  int _i = 0;
  bool _hover = false;

  void _go(int dir) => setState(() => _i = (_i + dir) % widget.albums.length);

  @override
  Widget build(BuildContext context) {
    final album = widget.albums[_i];
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: SizedBox(
        height: 248,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Narrow content (queue open on a small window): a smaller cover so the title fits.
              LayoutBuilder(
                builder: (context, box) => AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: _FeaturedItem(key: ValueKey(album.id), app: widget.app, album: album, cover: min(200, (box.maxWidth - 48) * 0.45)),
                ),
              ),
              if (widget.albums.length > 1) ...[
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  child: _Arrow(icon: LucideIcons.chevronLeft, visible: _hover, onTap: () => _go(-1)),
                ),
                Positioned(
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: _Arrow(icon: LucideIcons.chevronRight, visible: _hover, onTap: () => _go(1)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.icon, required this.visible, required this.onTap});
  final IconData icon;
  final bool visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
    child: AnimatedOpacity(
      opacity: visible ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Icon(icon, size: 18, color: Colors.white),
        ),
      ),
    ),
  );
}

class _FeaturedItem extends StatefulWidget {
  const _FeaturedItem({super.key, required this.app, required this.album, this.cover = 200});
  final AppState app;
  final Album album;
  final double cover;

  @override
  State<_FeaturedItem> createState() => _FeaturedItemState();
}

class _FeaturedItemState extends State<_FeaturedItem> {
  Color _tint = SatsumaColors.surface;
  bool _hoverCover = false;

  @override
  void initState() {
    super.initState();
    final url = widget.app.subsonic?.coverUrl(widget.album.coverArt, size: 64);
    if (url != null) {
      dominantColor(NetworkImage(url)).then((c) {
        if (c != null && mounted) setState(() => _tint = c);
      });
    }
  }

  static const _shadow = [Shadow(color: Color(0x80000000), blurRadius: 8)];

  @override
  Widget build(BuildContext context) {
    final app = widget.app, album = widget.album;
    final width = MediaQuery.sizeOf(context).width;
    // 1.2: clamp(1.75rem, 3vw, 2.75rem), smaller for long titles.
    final vw = album.name.length > 90
        ? 1.3
        : album.name.length > 80
        ? 1.4
        : album.name.length > 70
        ? 1.5
        : album.name.length > 60
        ? 1.75
        : album.name.length > 50
        ? 1.875
        : album.name.length > 40
        ? 2
        : album.name.length > 30
        ? 2.25
        : album.name.length > 20
        ? 2.5
        : 3;
    final titleSize = (width * vw / 100).clamp(28.0, 44.0);
    final url = app.subsonic?.coverUrl(album.coverArt, size: 300);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (url != null)
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Image.network(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()),
          ),
        ColoredBox(color: _tint.withValues(alpha: 0.7)),
        GestureDetector(
          onTap: () => NavScope.of(context).open(albumEntry(app, album)),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  MouseRegion(
                    onEnter: (_) => setState(() => _hoverCover = true),
                    onExit: (_) => setState(() => _hoverCover = false),
                    child: Container(
                      width: widget.cover,
                      height: widget.cover,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(5),
                        boxShadow: const [
                          BoxShadow(color: Color(0x80000000), blurRadius: 20, offset: Offset(0, 6)),
                          BoxShadow(color: Color(0x66000000), blurRadius: 8, offset: Offset(0, 2)),
                        ],
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Cover(app, album.coverArt, size: widget.cover, radius: 5),
                          AnimatedOpacity(
                            opacity: _hoverCover ? 1 : 0,
                            duration: const Duration(milliseconds: 300),
                            child: IgnorePointer(
                              ignoring: !_hoverCover,
                              child: Container(
                                decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(5)),
                                child: Center(child: PlayButtons(onPlay: (how) async => playSongs(app, await app.subsonic!.albumSongs(album.id), how))),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.zero,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            album.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontFamily: displayFont, fontSize: titleSize, fontWeight: FontWeight.w900, height: 1.1, color: Colors.white, shadows: _shadow),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            album.artist,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, height: 1.1, color: Colors.white, shadows: _shadow),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            [album.genre, album.year].whereType<Object>().where((x) => '$x'.isNotEmpty).join(' • '),
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white, shadows: _shadow),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// "Your December so far": minutes, different songs, top artist, top song.
class RecapCard extends StatelessWidget {
  const RecapCard({super.key, required this.recap});
  final Map<String, dynamic> recap;

  static const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

  @override
  Widget build(BuildContext context) {
    final month = int.tryParse('${recap['month']}'.split('-').last) ?? DateTime.now().month;
    final artist = (recap['topArtists'] as List?)?.firstOrNull?['name'];
    final song = (recap['topSongs'] as List?)?.firstOrNull?['title'];
    Widget stat(Object value, String label) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 224),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$value',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, height: 1.33),
          ),
          Text(label, style: TextStyle(fontSize: 11, color: SatsumaColors.muted, height: 1.27)),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: SatsumaColors.surface,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: SatsumaColors.raised),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your ${_months[month - 1]} so far', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              stat(recap['minutes'] ?? 0, 'minutes listened'),
              stat(recap['songs'] ?? 0, 'different songs'),
              if (artist != null) stat(artist, 'top artist'),
              if (song != null) stat(song, 'top song'),
            ],
          ),
        ],
      ),
    );
  }
}

/// The 1.2 genre tiles: a colored bar on the left of each name; plays the genre.
class GenreGrid extends StatelessWidget {
  const GenreGrid({super.key, required this.app, required this.genres});
  final AppState app;
  final List<String> genres;

  static List<Color> get _colors => [Color(0xFFA78BFA), Color(0xFF5B21B6), Color(0xFFF5F5F5), Color(0xFF86C38A), SatsumaColors.primary, Color(0xFF3B82F6)];

  @override
  Widget build(BuildContext context) {
    if (genres.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 44),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(
            height: 32,
            child: Text('Genres', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final per = (box.maxWidth / 240).floor().clamp(2, 6);
              final w = (box.maxWidth - (per - 1) * 12) / per;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (var i = 0; i < genres.length && i < per * 2; i++)
                    InkWell(
                      onTap: () async => app.engine!.setQueue(await app.subsonic!.random(size: 100, genre: genres[i]), 0),
                      child: Container(
                        width: w,
                        height: 48,
                        decoration: BoxDecoration(
                          color: SatsumaColors.surface,
                          borderRadius: BorderRadius.circular(5),
                          border: Border(left: BorderSide(color: _colors[i % _colors.length], width: 8)),
                        ),
                        padding: const EdgeInsets.only(left: 16),
                        alignment: Alignment.centerLeft,
                        child: Text(genres[i], style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
