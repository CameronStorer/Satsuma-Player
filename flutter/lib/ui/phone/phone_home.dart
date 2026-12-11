import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../browse_pages.dart' show GenreScreen;
import '../library_pages.dart' show cachedLoad;
import '../nav.dart';
import '../screens.dart' show albumEntry, loadPlaylists, playlistEntry;
import '../shell.dart' show section;
import '../widgets.dart';
import 'phone_pages.dart' show GenreTile;
import 'phone_player.dart' show showPhoneDevices;
import 'phone_search.dart';
import 'phone_shell.dart';
import 'phone_theme.dart';

/// The 1.2 Android home (HomeTabMusicFragment): the app header (logo, name, server, search and
/// settings), Today's mixes, then rows: Discovery, Playlists, Genres, albums and On repeat.
class PhoneHome extends StatefulWidget {
  const PhoneHome({super.key, required this.app});
  final AppState app;
  @override
  State<PhoneHome> createState() => _PhoneHomeState();
}

class _PhoneHomeState extends State<PhoneHome> {
  // The rows last loaded, kept while the app runs (per account): coming back to Home shows them
  // at once, without pop-in or jumps, while fresh ones load and replace them in place.
  static final _cache = <String, Object>{};
  static double _offset = 0; // where Home was scrolled to, for coming back to the same place
  late final ScrollController _scroll = ScrollController(initialScrollOffset: _offset)..addListener(() => _offset = _scroll.offset);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }
  String get _account => '${widget.app.subsonic?.server}|${widget.app.subsonic?.user}|';

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// Coming back to Home refreshes the rows quietly but keeps the Discovery picks; only pulling
  /// down ([pulled]) deals new ones.
  Future<void> _load({bool pulled = false}) {
    final app = widget.app;
    final s = app.subsonic!;
    final hub = app.hub!;
    return Future.wait([
      if (pulled || _get<List<Song>>('discovery') == null) _fetch('discovery', () => s.random(size: 20)),
      _fetch('mixes', () => hub.mixes()),
      _fetch('playlists', () => loadPlaylists(app)),
      _fetch('genres', () => cachedLoad(app, 'genreList', () => s.genreList())),
      _fetch('added', () => s.albums('newest', size: 20)),
      _fetch('releases', () {
        final year = '${DateTime.now().year}';
        return s.albums('byYear', size: 20, extra: {'fromYear': year, 'toYear': year});
      }),
      _fetch('frequent', () => s.albums('frequent', size: 20)),
      _fetch('recent', () => s.albums('recent', size: 20)),
      _fetch('onRepeat', () => hub.home().then((h) => h?.onRepeat ?? <Song>[])),
    ]);
  }

  Future<void> _fetch(String key, Future<Object> Function() load) async {
    try {
      final v = await load();
      _cache[_account + key] = v;
      if (mounted) setState(() {});
    } catch (_) {
      // Keep what was shown before.
    }
  }

  T? _get<T>(String key) => _cache[_account + key] as T?;

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final nav = NavScope.of(context);
    return RefreshIndicator(
      onRefresh: () => _load(pulled: true),
      child: ListView(controller: _scroll, padding: const EdgeInsets.only(bottom: 16), children: [
        _Header(app: app),
        Builder(
          builder: (context) => (_get<List<Mix>>('mixes') ?? const []).isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.casino),
                      label: const Text("Today's mixes", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                      onPressed: () => _showMixes(context, app, _get<List<Mix>>('mixes')!),
                    ),
                  ),
                ),
        ),
        _Row<Song>(
          title: 'Discovery',
          action: 'Shuffle all',
          onAction: () async {
            final songs = await app.subsonic!.random(size: 50);
            await app.engine!.setQueue(songs..shuffle(Random()), 0);
          },
          data: _get('discovery'),
          height: 140,
          item: (context, songs, i) => _DiscoverCard(app: app, song: songs[i], onTap: () => app.engine!.setQueue(songs, i)),
        ),
        _Row<Playlist>(
          title: 'Playlists',
          action: 'See all',
          onAction: () => nav.root(PhoneShell.tab(app, 'playlists')),
          data: _get('playlists'),
          height: 130 + 50,
          item: (context, list, i) => _Square(
            image: PlaylistCover(app, list[i], size: 130, radius: 6),
            title: list[i].name,
            subtitle: count(list[i].songCount, 'song'),
            onTap: () => nav.open(playlistEntry(app, list[i])),
          ),
        ),
        Builder(
          builder: (context) {
            final genres = [...?_get<List<({String name, int songs, int albums})>>('genres')]..sort((a, b) => b.songs.compareTo(a.songs));
            if (genres.isEmpty) return const SizedBox.shrink();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _Title(title: 'Genres', action: 'See all', onAction: () {
                app.set('phoneLibraryGenres', true, share: false);
                nav.root(PhoneShell.tab(app, 'library'));
              }),
              SizedBox(
                height: 112,
                child: GridView.builder(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisExtent: 180, crossAxisSpacing: 8, mainAxisSpacing: 12),
                  itemCount: min(genres.length, 20),
                  itemBuilder: (context, i) => GenreTile(name: genres[i].name, onTap: () => nav.open(NavEntry('genres', (_) => GenreScreen(app: app, genre: genres[i].name)))),
                ),
              ),
            ]);
          },
        ),
        _ListCarousel<Album>(
          title: 'New releases',
          data: _get('releases'),
          row: (context, list, i) => _ListRow(
            image: Cover(app, list[i].coverArt, size: 52, radius: 4),
            title: list[i].name,
            subtitle: list[i].artist,
            onTap: () => nav.open(albumEntry(app, list[i])),
            onMore: (at) => showAlbumMenu(context, app, list[i], at),
          ),
        ),
        for (final (title, key) in [('Recently added', 'added'), ('Most played', 'frequent'), ('Recently played', 'recent')])
          _Row<Album>(
            title: title,
            data: _get(key),
            height: 130 + 50,
            item: (context, list, i) => _Square(
              image: Cover(app, list[i].coverArt, size: 130, radius: 6),
              title: list[i].name,
              subtitle: list[i].artist,
              onTap: () => nav.open(albumEntry(app, list[i])),
            ),
          ),
        _ListCarousel<Song>(
          title: 'On repeat',
          data: _get('onRepeat'),
          row: (context, list, i) => _ListRow(
            image: Cover(app, list[i].coverArt, size: 52, radius: 4),
            title: list[i].title,
            subtitle: list[i].artist,
            onTap: () => app.engine!.setQueue(list, i),
            onMore: (at) => showSongMenu(context, app, list[i], at),
          ),
        ),
      ]),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final nav = NavScope.of(context);
    final host = Uri.tryParse(app.subsonic?.server ?? '')?.host ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 8),
      child: Row(children: [
        ClipOval(child: Image.asset('assets/icon.png', width: 40, height: 40)),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Satsuma Player', maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.titleLarge),
            Text(host, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.titleMedium),
          ]),
        ),
        IconButton(icon: const Icon(Icons.search), tooltip: 'Search', onPressed: () => nav.open(NavEntry('home', (_) => PhoneSearch(app: app), ownBar: true))),
        IconButton(icon: const Icon(Icons.cast), tooltip: 'Your devices', onPressed: () => showPhoneDevices(context, app)),
        IconButton(icon: const Icon(Icons.settings), tooltip: 'Settings', onPressed: () => nav.open(section(app, 'settings'))),
        IconButton(icon: const Icon(Icons.radio), tooltip: 'Radio', onPressed: () => nav.open(section(app, 'radio'))),
      ]),
    );
  }
}

/// Finsuma's Today's mixes: the server's mixes for today, tap one to play it.
Future<void> _showMixes(BuildContext context, AppState app, List<Mix> mixes) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => ListView(shrinkWrap: true, children: [
        for (final m in mixes)
          ListTile(
            leading: Cover(app, m.songs.firstOrNull?.coverArt, size: 48),
            title: Text(m.title),
            subtitle: Text(m.description, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () {
              Navigator.pop(c);
              app.engine!.setQueue(m.songs, 0);
            },
          ),
      ]),
    );

/// A home row title (HeadlineMedium) with its grey action on the right.
class _Title extends StatelessWidget {
  const _Title({required this.title, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 8, 12),
        child: Row(children: [
          Expanded(child: Text(title, style: PhoneText.headlineMedium)),
          if (action != null)
            TextButton(
              onPressed: onAction,
              child: Text(action!, style: TextStyle(fontSize: 14, color: PhoneText.subtitle, fontWeight: FontWeight.w400)),
            ),
        ]),
      );
}

/// A titled horizontal row; hidden while empty.
class _Row<T> extends StatelessWidget {
  const _Row({super.key, required this.title, this.action, this.onAction, required this.data, required this.height, required this.item});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  /// Null while loading the first time: the row keeps its room so nothing below jumps.
  final List<T>? data;
  final double height;
  final Widget Function(BuildContext context, List<T> list, int i) item;

  @override
  Widget build(BuildContext context) {
    final list = data;
    if (list != null && list.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Title(title: title, action: action, onAction: onAction),
      SizedBox(
        height: height,
        child: list == null
            ? null
            : ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) => item(context, list, i),
              ),
      ),
    ]);
  }
}

/// The old app's list carousels (New releases, On repeat): pages of up to five rows that snap
/// sideways, with dots under them (a horizontal GridLayoutManager + PagerSnapHelper there).
class _ListCarousel<T> extends StatefulWidget {
  const _ListCarousel({super.key, required this.title, required this.data, required this.row});
  final String title;
  final List<T>? data;
  final Widget Function(BuildContext context, List<T> list, int i) row;

  @override
  State<_ListCarousel<T>> createState() => _ListCarouselState<T>();
}

class _ListCarouselState<T> extends State<_ListCarousel<T>> {
  static const _perPage = 5, _rowHeight = 56.0;
  final _page = ValueNotifier(0);

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.data;
    if (list != null && list.isEmpty) return const SizedBox.shrink();
    final pages = list == null ? 1 : (list.length / _perPage).ceil();
    final rows = list == null ? _perPage : min(_perPage, list.length);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _Title(title: widget.title),
      SizedBox(
        height: rows * _rowHeight,
        child: list == null
            ? null
            : PageView.builder(
                itemCount: pages,
                onPageChanged: (p) => _page.value = p,
                itemBuilder: (context, p) => Column(children: [
                  for (var i = p * _perPage; i < min(list.length, (p + 1) * _perPage); i++)
                    SizedBox(height: _rowHeight, child: widget.row(context, list, i)),
                ]),
              ),
      ),
      if (pages > 1)
        ValueListenableBuilder(
          valueListenable: _page,
          builder: (context, page, _) => Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var p = 0; p < pages; p++)
                Container(
                  width: 6,
                  height: 6,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: PhoneText.title.withValues(alpha: p == page ? 1 : 0.3)),
                ),
            ]),
          ),
        ),
    ]);
  }
}

/// item_horizontal_album.xml / item_horizontal_track.xml: 52dp cover, title and artist, more.
class _ListRow extends StatelessWidget {
  const _ListRow({required this.image, required this.title, required this.subtitle, required this.onTap, required this.onMore});
  final Widget image;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final void Function(Offset at) onMore;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        onLongPress: () {
          final box = context.findRenderObject() as RenderBox;
          onMore(box.localToGlobal(box.size.center(Offset.zero)));
        },
        child: Padding(
          padding: const EdgeInsets.only(left: 16),
          child: Row(children: [
            image,
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelSmall),
                ]),
              ),
            ),
            Builder(
              builder: (context) => IconButton(
                icon: Icon(Icons.more_vert, color: PhoneText.subtitle, size: 20),
                onPressed: () {
                  final box = context.findRenderObject() as RenderBox;
                  onMore(box.localToGlobal(box.size.center(Offset.zero)));
                },
              ),
            ),
          ]),
        ),
      );
}

class _Square extends StatelessWidget {
  const _Square({required this.image, required this.title, required this.subtitle, required this.onTap});
  final Widget image;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 130,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            image,
            const SizedBox(height: 8),
            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium),
            Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelSmall),
          ]),
        ),
      );
}

/// item_home_discover_song.xml: a 344x140 cover with the title (20 sp) and album over it.
class _DiscoverCard extends StatelessWidget {
  const _DiscoverCard({required this.app, required this.song, required this.onTap});
  final AppState app;
  final Song song;
  final VoidCallback onTap;

  static const _shadow = [Shadow(blurRadius: 6, color: Colors.black54)];

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            width: 344,
            height: 140,
            child: Stack(fit: StackFit.expand, children: [
              FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: Cover(app, song.coverArt, size: 344, radius: 0)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, color: Colors.white, shadows: _shadow)),
                  Text(song.album, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: Colors.white70, shadows: _shadow)),
                ]),
              ),
            ]),
          ),
        ),
      );
}
