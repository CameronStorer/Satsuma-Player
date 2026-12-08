import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../browse_pages.dart' show GenreScreen;
import '../library_pages.dart' show cachedLoad;
import '../nav.dart';
import '../screens.dart' show albumEntry, loadPlaylists, playlistEntry, searchAsYouType;
import '../shell.dart' show section;
import '../widgets.dart';
import 'phone_pages.dart' show GenreTile;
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
  late Future<List<Song>> _discovery;
  late Future<List<Mix>> _mixes;
  late Future<List<Album>> _added, _frequent, _recent;
  late Future<List<Song>> _onRepeat;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final s = widget.app.subsonic!;
    final hub = widget.app.hub!;
    _discovery = s.random(size: 20);
    _mixes = hub.mixes().catchError((_) => <Mix>[]);
    _added = s.albums('newest', size: 20);
    _frequent = s.albums('frequent', size: 20);
    _recent = s.albums('recent', size: 20);
    _onRepeat = hub.home().then((h) => h?.onRepeat ?? <Song>[]).catchError((_) => <Song>[]);
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final nav = NavScope.of(context);
    return RefreshIndicator(
      onRefresh: () async => setState(_load),
      child: ListView(padding: const EdgeInsets.only(bottom: 16), children: [
        _Header(app: app),
        FutureBuilder<List<Mix>>(
          future: _mixes,
          builder: (context, snap) => (snap.data ?? const []).isEmpty
              ? const SizedBox.shrink()
              : Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.casino),
                      label: const Text("Today's mixes", style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                      onPressed: () => _showMixes(context, app, snap.data!),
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
          future: _discovery,
          height: 140,
          item: (context, songs, i) => _DiscoverCard(app: app, song: songs[i], onTap: () => app.engine!.setQueue(songs, i)),
        ),
        _Row<Playlist>(
          title: 'Playlists',
          action: 'See all',
          onAction: () => nav.root(PhoneShell.tab(app, 'playlists')),
          future: loadPlaylists(app),
          height: 130 + 50,
          item: (context, list, i) => _Square(
            image: PlaylistCover(app, list[i], size: 130, radius: 6),
            title: list[i].name,
            subtitle: count(list[i].songCount, 'song'),
            onTap: () => nav.open(playlistEntry(app, list[i])),
          ),
        ),
        FutureBuilder<List<({String name, int songs, int albums})>>(
          future: cachedLoad(app, 'genreList', () => app.subsonic!.genreList()),
          builder: (context, snap) {
            final genres = [...?snap.data]..sort((a, b) => b.songs.compareTo(a.songs));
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
        for (final (title, future) in [('Recently added', _added), ('Most played', _frequent), ('Recently played', _recent)])
          _Row<Album>(
            title: title,
            future: future,
            height: 130 + 50,
            item: (context, list, i) => _Square(
              image: Cover(app, list[i].coverArt, size: 130, radius: 6),
              title: list[i].name,
              subtitle: list[i].artist,
              onTap: () => nav.open(albumEntry(app, list[i])),
            ),
          ),
        _Row<Song>(
          title: 'On repeat',
          future: _onRepeat,
          height: 130 + 50,
          item: (context, list, i) => _Square(
            image: Cover(app, list[i].coverArt, size: 130, radius: 6),
            title: list[i].title,
            subtitle: list[i].artist,
            onTap: () => app.engine!.setQueue(list, i),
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
            const Text('Satsuma Player', maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.titleLarge),
            Text(host, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.titleMedium),
          ]),
        ),
        IconButton(icon: const Icon(Icons.search), tooltip: 'Search', onPressed: () => _search(context, app, nav)),
        IconButton(icon: const Icon(Icons.settings), tooltip: 'Settings', onPressed: () => nav.open(section(app, 'settings'))),
      ]),
    );
  }
}

Future<void> _search(BuildContext context, AppState app, AppNav nav) async {
  final q = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      content: TextField(
        autofocus: true,
        decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search)),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
    ),
  );
  if (q != null && q.trim().isNotEmpty) searchAsYouType(nav, app, 'home', q.trim());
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
              child: Text(action!, style: const TextStyle(fontSize: 14, color: PhoneText.subtitle, fontWeight: FontWeight.w400)),
            ),
        ]),
      );
}

/// A titled horizontal row; hidden while empty.
class _Row<T> extends StatelessWidget {
  const _Row({super.key, required this.title, this.action, this.onAction, required this.future, required this.height, required this.item});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final Future<List<T>> future;
  final double height;
  final Widget Function(BuildContext context, List<T> list, int i) item;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<T>>(
        future: future,
        builder: (context, snap) {
          final list = snap.data ?? const [];
          if (list.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _Title(title: title, action: action, onAction: onAction),
            SizedBox(
              height: height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: list.length,
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (context, i) => item(context, list, i),
              ),
            ),
          ]);
        },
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
