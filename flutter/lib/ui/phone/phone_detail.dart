import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../../core/models.dart';
import '../nav.dart';
import '../screens.dart' show albumEntry, artistEntry;
import '../track_table.dart' show sortSongs;
import '../widgets.dart';
import 'fast_scroller.dart';
import 'phone_pages.dart' show PhoneRow, songLine;
import 'phone_shell.dart' show sortButton;
import 'phone_theme.dart';

/// The toolbar of a 1.2 Android detail page: back on the left, the page's menu on the right.
class PhoneTopBar extends StatelessWidget {
  const PhoneTopBar({super.key, this.onMenu, this.title, this.actions = const []});
  final void Function(Offset at)? onMenu;
  final String? title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 56,
        child: Row(children: [
          const SizedBox(width: 4),
          IconButton(icon: const Icon(Icons.arrow_back), onPressed: NavScope.of(context).back),
          Expanded(child: Text(title ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 20, color: PhoneText.title))),
          ...actions,
          if (onMenu != null)
            Builder(builder: (context) => IconButton(icon: const Icon(Icons.more_vert), onPressed: () => onMenu!(Offset.zero))),
          const SizedBox(width: 4),
        ]),
      );
}

/// Play and Shuffle side by side (album_page_button_layout), with an optional heart.
class _PlayShuffle extends StatelessWidget {
  const _PlayShuffle({required this.app, required this.songs, this.heart});
  final AppState app;
  final List<Song> songs;
  final Widget? heart;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(children: [
          Expanded(
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.play_arrow),
              label: const Text('Play'),
              onPressed: songs.isEmpty ? null : () => app.engine!.setQueue(songs, 0),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonalIcon(
              icon: const Icon(Icons.shuffle),
              label: const Text('Shuffle'),
              onPressed: songs.isEmpty ? null : () => app.engine!.playShuffled(songs),
            ),
          ),
          ?heart,
        ]),
      );
}

class _Heart extends StatefulWidget {
  const _Heart({required this.app, required this.id, required this.starred, required this.onChanged});
  final AppState app;
  final String id;
  final bool starred;
  final void Function(bool) onChanged;
  @override
  State<_Heart> createState() => _HeartState();
}

class _HeartState extends State<_Heart> {
  late bool _on = widget.starred;

  @override
  Widget build(BuildContext context) => IconButton(
        icon: Icon(_on ? Icons.favorite : Icons.favorite_border, color: _on ? Theme.of(context).colorScheme.primary : null),
        onPressed: () async {
          setState(() => _on = !_on);
          widget.onChanged(_on);
          if (!await widget.app.setStarred(widget.id, _on) && mounted) {
            setState(() => _on = !_on);
            widget.onChanged(_on);
          }
        },
      );
}

/// A centered title block under the cover (LabelExtraLarge, LabelMedium, LabelSmall).
Widget _titles(String title, String line2, String line3, {VoidCallback? onLine2}) => Padding(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
      child: Column(children: [
        Text(title, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: PhoneText.title)),
        const SizedBox(height: 4),
        GestureDetector(onTap: onLine2, child: Text(line2, textAlign: TextAlign.center, style: PhoneText.labelMedium)),
        if (line3.isNotEmpty) Text(line3, textAlign: TextAlign.center, style: PhoneText.labelSmall),
      ]),
    );

/// A song row with the track number where the cover would be (album pages).
Widget _numbered(BuildContext context, AppState app, List<Song> songs, int i, VoidCallback refresh) {
  final s = songs[i];
  return ListenableBuilder(
    listenable: app.engine!,
    builder: (context, _) => PhoneRow(
      image: SizedBox(width: 52, child: Center(child: Text('${s.track ?? i + 1}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: PhoneText.subtitle)))),
      title: s.title,
      subtitle: songLine(app, s),
      highlight: app.engine!.current?.id == s.id,
      onTap: () => app.engine!.setQueue(songs, i),
      onMenu: (at) => showSongMenu(context, app, s, at, onChanged: refresh),
    ),
  );
}

Widget _withCover(BuildContext context, AppState app, List<Song> songs, int i, VoidCallback refresh) {
  final s = songs[i];
  return ListenableBuilder(
    listenable: app.engine!,
    builder: (context, _) => PhoneRow(
      image: Cover(app, s.coverArt, size: 52),
      title: s.title,
      subtitle: songLine(app, s),
      highlight: app.engine!.current?.id == s.id,
      onTap: () => app.engine!.setQueue(songs, i),
      onMenu: (at) => showSongMenu(context, app, s, at, onChanged: refresh),
    ),
  );
}

/// The 1.2 Android album page (fragment_album_page.xml).
class PhoneAlbumPage extends StatefulWidget {
  const PhoneAlbumPage({super.key, required this.app, required this.album});
  final AppState app;
  final Album album;
  @override
  State<PhoneAlbumPage> createState() => _PhoneAlbumPageState();
}

class _PhoneAlbumPageState extends State<PhoneAlbumPage> {
  late final Future<List<Song>> _songs = widget.app.subsonic!.albumSongs(widget.album.id);

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final a = widget.album;
    return Column(children: [
      PhoneTopBar(onMenu: (at) => showAlbumMenu(context, app, a, at)),
      Expanded(
        child: FutureBuilder<List<Song>>(
          future: _songs,
          builder: (context, snap) {
            final songs = snap.data ?? const <Song>[];
            final total = songs.fold(0, (t, s) => t + s.duration);
            return ListView.builder(
              itemCount: songs.length + 1,
              itemBuilder: (context, i) {
                if (i > 0) return (app.get<bool>('showTrackNumber') ? _numbered : _withCover)(context, app, songs, i - 1, () => setState(() {}));
                return Column(children: [
                  LayoutBuilder(builder: (context, box) => Padding(padding: const EdgeInsets.fromLTRB(64, 8, 64, 8), child: Cover(app, a.coverArt, size: box.maxWidth - 128, radius: 8))),
                  _titles(
                    a.name,
                    a.artist,
                    [if (a.year != null) '${a.year}', if (a.genre != null) a.genre!, if (snap.hasData) '${count(songs.length, 'song')} • ${fmtLength(total)}'].join(' • '),
                    onLine2: a.artistId == null ? null : () => NavScope.of(context).open(artistEntry(app, a.artistId!, a.artist)),
                  ),
                  _PlayShuffle(app: app, songs: songs, heart: _Heart(app: app, id: a.id, starred: a.starred, onChanged: (v) => a.starred = v)),
                  if (!snap.hasData) const Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
                ]);
              },
            );
          },
        ),
      ),
    ]);
  }
}

/// The 1.2 Android playlist page (fragment_playlist_page.xml).
class PhonePlaylistPage extends StatefulWidget {
  const PhonePlaylistPage({super.key, required this.app, required this.playlist});
  final AppState app;
  final Playlist playlist;
  @override
  State<PhonePlaylistPage> createState() => _PhonePlaylistPageState();
}

class _PhonePlaylistPageState extends State<PhonePlaylistPage> {
  late Future<List<Song>> _songs = widget.app.subsonic!.playlistSongs(widget.playlist.id);
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // Playlists keep songs in the order they were added, so that order is "date added".
  static const _sorts = [
    ('order', 'Date added (oldest first)'),
    ('newest', 'Date added (newest first)'),
    ('title', 'Name'),
    ('artist', 'Artist'),
    ('rating', 'Rating (highest first)'),
    ('plays', 'Most played'),
  ];

  static List<Song> _sorted(List<Song> songs, String sort) => switch (sort) {
        'order' => songs,
        'newest' => songs.reversed.toList(),
        'rating' || 'plays' => sortSongs(songs, sort).reversed.toList(),
        _ => sortSongs(songs, sort),
      };

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final p = widget.playlist;
    return FutureBuilder<List<Song>>(
      future: _songs,
      builder: (context, snap) {
        final sort = app.get<String>('phonePlaylistSort');
        final songs = _sorted(snap.data ?? const <Song>[], sort);
        return Column(children: [
          PhoneTopBar(
            actions: [sortButton(sort, _sorts, (v) => setState(() => app.set('phonePlaylistSort', v, share: false)))],
            onMenu: (at) => showPlaylistMenu(context, app, p, at, songs: snap.data, onDeleted: NavScope.of(context).back),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                final f = app.subsonic!.playlistSongs(p.id);
                setState(() => _songs = f);
                await f;
              },
              child: FastScroller(
                controller: _scroll,
                itemCount: songs.length + 1,
                // Row 0 is the cover and titles.
                label: (i) => i == 0
                    ? ''
                    : switch (sort) {
                        'title' => FastScroller.letter(songs[i - 1].title),
                        'artist' => FastScroller.letter(songs[i - 1].artist),
                        'rating' => songs[i - 1].rating == 0 ? '' : '${songs[i - 1].rating}★',
                        _ => '',
                      },
                child: ListView.builder(
                  controller: _scroll,
                  itemCount: songs.length + 1,
                  itemBuilder: (context, i) {
                    if (i > 0) return _withCover(context, app, songs, i - 1, () => setState(() {}));
                    return Column(children: [
                      LayoutBuilder(builder: (context, box) => Padding(padding: const EdgeInsets.fromLTRB(64, 8, 64, 8), child: PlaylistCover(app, p, size: box.maxWidth - 128, radius: 8))),
                      _titles(p.name, count(snap.hasData ? songs.length : p.songCount, 'song'), fmtLength(p.duration)),
                      _PlayShuffle(app: app, songs: songs),
                      if (!snap.hasData) const Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()),
                      if (snap.hasData && songs.isEmpty) Padding(padding: EdgeInsets.all(32), child: Text('This playlist is empty', style: PhoneText.labelSmall)),
                    ]);
                  },
                ),
              ),
            ),
          ),
        ]);
      },
    );
  }
}

/// The 1.2 Android artist page (fragment_artist_page.xml): backdrop with the name, Shuffle,
/// Radio, heart and biography; most streamed songs, albums and similar artists.
class PhoneArtistPage extends StatefulWidget {
  const PhoneArtistPage({super.key, required this.app, required this.id, required this.name});
  final AppState app;
  final String id;
  final String name;
  @override
  State<PhoneArtistPage> createState() => _PhoneArtistPageState();
}

class _PhoneArtistPageState extends State<PhoneArtistPage> {
  late final _artist = widget.app.subsonic!.artist(widget.id);
  late final _info = widget.app.subsonic!.artistInfo(widget.id).catchError((_) => (bio: '', image: null, similar: <Artist>[]));
  late final _top = widget.app.subsonic!.topSongs(widget.id, widget.name).catchError((_) => <Song>[]);
  bool _bio = false;
  bool _allTop = false;

  Widget _title(String t, {String? action, VoidCallback? onAction}) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 8, 8),
        child: Row(children: [
          Expanded(child: Text(t, style: PhoneText.titleLarge)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action, style: TextStyle(color: PhoneText.subtitle))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final nav = NavScope.of(context);
    return FutureBuilder(
      future: Future.wait([_artist, _info, _top]),
      builder: (context, snap) {
        if (!snap.hasData) return Column(children: [PhoneTopBar(title: widget.name), const Expanded(child: Center(child: CircularProgressIndicator()))]);
        final artist = snap.data![0] as ({List<Album> albums, bool starred, int rating});
        final info = snap.data![1] as ({String bio, String? image, List<Artist> similar});
        final top = snap.data![2] as List<Song>;
        final shown = _allTop ? top : top.take(5).toList();
        return CustomScrollView(slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 296,
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: nav.back),
            flexibleSpace: FlexibleSpaceBar(
              title: Text(widget.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              background: Stack(fit: StackFit.expand, children: [
                info.image != null
                    ? Image.network(info.image!, fit: BoxFit.cover, errorBuilder: (_, _, _) => FittedBox(fit: BoxFit.cover, child: Cover(app, artist.albums.firstOrNull?.coverArt, size: 300, radius: 0)))
                    : FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: Cover(app, artist.albums.firstOrNull?.coverArt, size: 300, radius: 0)),
                const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87]))),
              ]),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
              child: Row(children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.shuffle),
                    label: const Text('Shuffle'),
                    onPressed: () async => app.engine!.setQueue((await app.subsonic!.artistSongs(widget.id))..shuffle(Random()), 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.radio),
                    label: const Text('Radio'),
                    onPressed: () async => app.engine!.setQueue(await app.subsonic!.similar(widget.id, count: app.get<int>('radioCount')), 0),
                  ),
                ),
                _Heart(app: app, id: widget.id, starred: artist.starred, onChanged: (_) {}),
                if (info.bio.isNotEmpty) IconButton(icon: const Icon(Icons.info_outline), onPressed: () => setState(() => _bio = !_bio)),
              ]),
            ),
          ),
          if (_bio && info.bio.isNotEmpty)
            SliverToBoxAdapter(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _title('Biography'),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(info.bio, style: PhoneText.titleMedium)),
              ]),
            ),
          if (top.isNotEmpty) ...[
            SliverToBoxAdapter(child: _title('Most streamed songs', action: top.length > 5 ? (_allTop ? 'Less' : 'See all') : null, onAction: () => setState(() => _allTop = !_allTop))),
            SliverList.builder(itemCount: shown.length, itemBuilder: (context, i) => _withCover(context, app, shown, i, () => setState(() {}))),
          ],
          if (artist.albums.isNotEmpty) ...[
            SliverToBoxAdapter(child: _title('Albums')),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverLayoutBuilder(builder: (context, c) {
                final size = (c.crossAxisExtent - 16) / 3;
                final albums = [...artist.albums]..sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
                return SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, crossAxisSpacing: 8, mainAxisExtent: size + 60),
                  itemCount: albums.length,
                  itemBuilder: (context, i) => InkWell(
                    onTap: () => nav.open(albumEntry(app, albums[i])),
                    onLongPress: () => showAlbumMenu(context, app, albums[i], Offset.zero),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Cover(app, albums[i].coverArt, size: size, radius: 4),
                      const SizedBox(height: 8),
                      Text(albums[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium),
                      if (app.get<bool>('showAlbumYear')) Text(albums[i].year?.toString() ?? '', style: PhoneText.labelSmall),
                    ]),
                  ),
                );
              }),
            ),
          ],
          if (info.similar.isNotEmpty) ...[
            SliverToBoxAdapter(child: _title('Similar artists')),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 130,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: info.similar.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (context, i) {
                    final s = info.similar[i];
                    return InkWell(
                      onTap: () => nav.open(artistEntry(app, s.id, s.name)),
                      child: SizedBox(
                        width: 96,
                        child: Column(children: [
                          Cover(app, s.coverArt, size: 96, radius: 48),
                          const SizedBox(height: 6),
                          Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium),
                        ]),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ]);
      },
    );
  }
}
