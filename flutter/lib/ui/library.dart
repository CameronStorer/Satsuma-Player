import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'pages.dart';
import 'widgets.dart';

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Column(children: [
          const TabBar(tabs: [Tab(text: 'Playlists'), Tab(text: 'Artists'), Tab(text: 'Favorites')]),
          Expanded(
            child: TabBarView(children: [
              PlaylistsView(app: app),
              ArtistsView(app: app),
              FavoritesView(app: app),
            ]),
          ),
        ]),
      );
}

class PlaylistsView extends StatefulWidget {
  const PlaylistsView({super.key, required this.app});
  final AppState app;
  @override
  State<PlaylistsView> createState() => _PlaylistsViewState();
}

class _PlaylistsViewState extends State<PlaylistsView> {
  List<Playlist>? _items;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([widget.app.subsonic!.playlists(), widget.app.hub!.playlistPrefs()]);
      final list = results[0] as List<Playlist>;
      final prefs = results[1] as Map<String, dynamic>;
      for (final p in list) {
        final pref = prefs[p.id];
        if (pref is Map) {
          p.rating = (pref['rating'] as num?)?.toInt() ?? 0;
          p.pinned = pref['pinned'] == true;
        }
      }
      if (mounted) setState(() => _items = list);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Pinned first, then by your rating, then by name (same order as the desktop app).
  List<Playlist> get _sorted => [...?_items]
    ..sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      if (a.rating != b.rating) return b.rating - a.rating;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

  Future<void> _edit(Playlist p, {int? rating, bool? pinned}) async {
    setState(() {
      if (rating != null) p.rating = rating;
      if (pinned != null) p.pinned = pinned;
    });
    await widget.app.hub!.setPlaylistPref(p);
  }

  Future<void> _create() async {
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('New playlist'),
        content: TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Create')),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await widget.app.subsonic!.createPlaylist(name.text.trim(), const []);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) return Center(child: Text(_error!));
    if (_items == null) return const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(children: [
        ListTile(leading: const Icon(Icons.add), title: const Text('New playlist'), onTap: _create),
        for (final p in _sorted)
          ListTile(
            leading: Cover(widget.app, p.coverArt),
            title: Row(children: [
              if (p.pinned) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.push_pin, size: 16)),
              Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
            subtitle: Row(children: [
              Text('${p.songCount} songs'),
              const SizedBox(width: 8),
              Stars(rating: p.rating, size: 14, onRate: (r) => _edit(p, rating: r)),
            ]),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PlaylistPage(app: widget.app, playlist: p))),
            trailing: IconButton(
              tooltip: p.pinned ? 'Unpin' : 'Pin',
              icon: Icon(p.pinned ? Icons.push_pin : Icons.push_pin_outlined),
              onPressed: () => _edit(p, pinned: !p.pinned),
            ),
          ),
      ]),
    );
  }
}

class PlaylistPage extends StatelessWidget {
  const PlaylistPage({super.key, required this.app, required this.playlist});
  final AppState app;
  final Playlist playlist;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(playlist.name)),
        body: SongList(
          app: app,
          load: () => app.subsonic!.playlistSongs(playlist.id),
          header: (songs) => ListTile(
            leading: Cover(app, playlist.coverArt, size: 96),
            title: Text(playlist.name),
            subtitle: Text('${songs.length} songs, ${(playlist.duration / 60).round()} min'),
            trailing: PlayButtons(app: app, songs: songs),
          ),
        ),
      );
}

class ArtistsView extends StatelessWidget {
  const ArtistsView({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: app.subsonic!.artists(),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          final items = snap.data;
          if (items == null) return const Center(child: CircularProgressIndicator());
          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) => ListTile(
              leading: Cover(app, items[i].coverArt),
              title: Text(items[i].name),
              subtitle: Text('${items[i].albumCount} albums'),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ArtistPage(app: app, artist: items[i]))),
            ),
          );
        },
      );
}

class ArtistPage extends StatelessWidget {
  const ArtistPage({super.key, required this.app, required this.artist});
  final AppState app;
  final Artist artist;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(artist.name)),
        body: FutureBuilder(
          future: app.subsonic!.artistAlbums(artist.id),
          builder: (context, snap) {
            final albums = snap.data;
            if (albums == null) return const Center(child: CircularProgressIndicator());
            return GridView.extent(
              maxCrossAxisExtent: 160,
              childAspectRatio: 0.75,
              children: [
                for (final a in albums)
                  AlbumCard(app: app, album: a, onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AlbumPage(app: app, album: a)))),
              ],
            );
          },
        ),
      );
}

class FavoritesView extends StatelessWidget {
  const FavoritesView({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => SongList(
        app: app,
        load: app.subsonic!.starredSongs,
        header: (songs) => ListTile(title: Text('${songs.length} favorite songs'), trailing: PlayButtons(app: app, songs: songs)),
      );
}
