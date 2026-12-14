import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/search.dart';
import 'dominant_color.dart';
import 'item_config.dart';
import 'library_pages.dart';
import 'nav.dart';
import 'screens.dart';
import 'theme.dart';
import 'track_table.dart';
import 'widgets.dart';

typedef _ArtistData = ({
  List<Album> albums,
  bool starred,
  int rating,
  List<Song> songs,
  List<Song> top,
  ({String bio, String? image, List<Artist> similar}) info,
});

/// The 1.2 album artist page: header with picture, counts, play pills, rating, favorite and
/// menu; Discography / All tracks / Artist radio links; external links; albums grouped by
/// release type with search and sort; top songs (community or personal). Similar artists and
/// the biography follow, as in the newer apps.
class ArtistScreen extends StatefulWidget {
  const ArtistScreen({super.key, required this.app, required this.id, required this.name});
  final AppState app;
  final String id;
  final String name;

  @override
  State<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends State<ArtistScreen> {
  late final Future<_ArtistData> _data = _load();
  final _scroll = ScrollController();
  bool _sticky = false;
  Color? _tint;
  String _albumQuery = '';
  String _albumSort = 'year';
  bool _albumAsc = false;
  String _topQuery = '';
  bool _personal = false;
  late bool _starred;
  late int _rating;

  Future<_ArtistData> _load() async {
    final s = widget.app.subsonic!;
    final none = (bio: '', image: null, similar: const <Artist>[]);
    final (artist, songs, top, info) = await (
      s.artist(widget.id),
      s.artistSongs(widget.id).catchError((_) => <Song>[]),
      s.topSongs(widget.id, widget.name).catchError((_) => <Song>[]),
      s.artistInfo(widget.id).catchError((_) => none),
    ).wait;
    _starred = artist.starred;
    _rating = artist.rating;
    final cover = info.image != null ? NetworkImage(info.image!) : (artist.albums.isEmpty ? null : NetworkImage(s.coverUrl(artist.albums.first.coverArt, size: 64)!));
    if (cover != null) {
      dominantColor(cover).then((c) {
        if (mounted) setState(() => _tint = c);
      });
    }
    return (albums: artist.albums, starred: artist.starred, rating: artist.rating, songs: songs, top: top, info: info);
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final sticky = _scroll.offset > 260;
      if (sticky != _sticky) setState(() => _sticky = sticky);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _radio() async {
    final radio = await widget.app.subsonic!.similar(widget.id, count: widget.app.get<int>('radioCount'));
    if (radio.isNotEmpty) await widget.app.engine!.setQueue(radio, 0);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text("Couldn't load this artist", style: mutedText(context, size: 14)));
          if (!snap.hasData) return const LoadingSkeleton(padding: EdgeInsets.fromLTRB(32, 32, 32, 0));
          final d = snap.data!;
          final app = widget.app;
          return ListenableBuilder(
            listenable: app.engine!,
            builder: (context, _) => Stack(children: [
              CustomScrollView(controller: _scroll, slivers: [
                SliverToBoxAdapter(child: _header(context, d)),
                // Settings > Album artist page configuration (1.2): sections and their order.
                for (final id in shownItems(app, 'artistItems', artistItemLabels.keys))
                  ...switch (id) {
                    'recentAlbums' => [
                        SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 32), sliver: SliverToBoxAdapter(child: _albumBar())),
                        ..._albumGroups(context, d.albums),
                      ],
                    'topSongs' => _topSongs(context, d),
                    'favoriteSongs' => _favoriteSongs(context, d),
                    'similarArtists' => [SliverPadding(padding: const EdgeInsets.fromLTRB(32, 32, 32, 0), sliver: SliverToBoxAdapter(child: _similar(context, d)))],
                    _ => [SliverPadding(padding: const EdgeInsets.fromLTRB(32, 32, 32, 0), sliver: SliverToBoxAdapter(child: _bio(context, d)))],
                  },
                const SliverToBoxAdapter(child: SizedBox(height: 32)),
              ]),
              if (_sticky)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    height: 65,
                    color: Color.lerp(_tint ?? SatsumaColors.surface, Colors.black, 0.75),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(children: [
                      Material(
                        color: Colors.white,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: d.songs.isEmpty ? null : () => playDefault(app, d.songs),
                          child: const SizedBox.square(dimension: 48, child: Icon(RemixIcons.play_fill, color: Colors.black, size: 22)),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: displayFont, fontSize: 36, fontWeight: FontWeight.w700))),
                    ]),
                  ),
                ),
            ]),
          );
        },
      );

  Widget _header(BuildContext context, _ArtistData d) {
    final app = widget.app;
    final nav = NavScope.of(context);
    final name = Uri.encodeComponent(widget.name);
    final links = [
      ('lastfm', 'Last.fm', 'https://www.last.fm/music/$name'),
      ('musicbrainz', 'MusicBrainz', 'https://musicbrainz.org/search?type=artist&query=$name'),
      ('qobuz', 'Qobuz', 'https://www.qobuz.com/us-en/search/artists/$name'),
      ('spotify', 'Spotify', 'https://open.spotify.com/search/$name/artists'),
    ];
    final dot = Text('  •  ', style: TextStyle(fontSize: 14, color: SatsumaColors.muted));
    Widget link(String label, VoidCallback onTap, {IconData? icon}) => InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 5),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 16), const SizedBox(width: 8)],
              Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
            ]),
          ),
        );
    return Stack(children: [
      Positioned.fill(
        child: app.get<bool>('artistBackground')
            ? HeaderBackground(image: d.info.image ?? app.subsonic?.coverUrl('ar-${widget.id}', size: 600), blur: app.get<int>('artistBackgroundBlur'), fallback: app.subsonic?.coverUrl(d.albums.firstOrNull?.coverArt, size: 600))
            : CustomPaint(painter: FadePainter(Color.lerp(_tint ?? const Color(0xFF7A7A7A), Colors.black, 0.34)!)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(32, 83, 32, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Container(
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 20, offset: Offset(0, 6))]),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: d.info.image != null
                    ? Image.network(d.info.image!, width: 225, height: 225, fit: BoxFit.cover, errorBuilder: (_, _, _) => Cover(app, d.albums.firstOrNull?.coverArt, size: 225, radius: 5))
                    : Cover(app, 'ar-${widget.id}', size: 225, radius: 5),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('ALBUM ARTIST', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Text(widget.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: DetailHeader.titleSize(context, widget.name), fontWeight: FontWeight.w800, height: 1.2)),
                const SizedBox(height: 6),
                Row(children: [
                  Text(count(d.albums.length, 'album'), style: const TextStyle(fontSize: 14)),
                  dot,
                  Text(count(d.albums.fold(0, (t, a) => t + a.songCount), 'track'), style: const TextStyle(fontSize: 14)),
                ]),
                const SizedBox(height: 20),
                Row(children: [
                  PlayPills(app: app, songs: d.songs),
                  const Spacer(),
                  Stars(
                    rating: _rating,
                    size: 16,
                    onRate: (r) {
                      final old = _rating;
                      setState(() => _rating = r);
                      app.setRating(widget.id, r, old).then((ok) => ok || !mounted ? null : setState(() => _rating = old));
                    },
                  ),
                  const SizedBox(width: 28),
                  if (showFavorites) IconButton(
                    tooltip: _starred ? 'Remove from favorites' : 'Add to favorites',
                    iconSize: 16,
                    icon: Icon(_starred ? RemixIcons.heart_fill : LucideIcons.heart, color: _starred ? SatsumaColors.primary : null),
                    onPressed: () {
                      setState(() => _starred = !_starred);
                      app.setStarred(widget.id, _starred).then((ok) => ok || !mounted ? null : setState(() => _starred = !_starred));
                    },
                  ),
                  const SizedBox(width: 16),
                  Builder(
                    builder: (context) => IconButton(
                      tooltip: 'More',
                      iconSize: 16,
                      icon: const Icon(LucideIcons.ellipsis),
                      onPressed: () {
                        final box = context.findRenderObject() as RenderBox;
                        _menu(context, d.songs, box.localToGlobal(Offset(0, box.size.height)));
                      },
                    ),
                  ),
                ]),
              ]),
            ),
          ]),
          const SizedBox(height: 44),
          Wrap(spacing: 18, children: [
            link('VIEW DISCOGRAPHY', () => nav.open(NavEntry('albums', (_) => AlbumListPage(app: app, title: widget.name, subtitle: 'Discography', kind: 'artist-albums', panelOpen: false, load: () async => d.albums)))),
            link('VIEW ALL TRACKS', () => nav.open(NavEntry('albums', (_) => SongListPage(app: app, title: widget.name, subtitle: 'Tracks', panelOpen: false, kind: 'artist-tracks', load: () async => d.songs)))),
            link('ARTIST RADIO', _radio, icon: LucideIcons.radio),
          ]),
          if (app.get<bool>('externalLinks')) ...[
            const SizedBox(height: 32),
            const Text('EXTERNAL LINKS', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            ExternalLinks(app, links),
          ],
        ]),
      ),
    ]);
  }

  Future<void> _menu(BuildContext context, List<Song> songs, Offset at) async {
    final app = widget.app;
    final choice = await showMenu<String>(
      popUpAnimationStyle: AnimationStyle.noAnimation, // 1.2 menus open and close at once
      context: context,
      position: menuAt(context, at),
      items: const [
        PopupMenuItem(value: 'shuffle', height: 36, child: Text('Shuffle')),
        PopupMenuItem(value: 'playlist', height: 36, child: Text('Add to playlist')),
        PopupMenuItem(value: 'radio', height: 36, child: Text('Artist radio')),
      ],
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'shuffle':
        await app.engine!.setQueue([...songs]..shuffle(), 0);
      case 'playlist':
        await addToPlaylistDialog(context, app, songs);
      case 'radio':
        await _radio();
    }
  }

  /// Search, sort and order for the albums below (1.2: "Release date").
  Widget _albumBar() => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 12),
        child: SizedBox(
          height: 36,
          child: Row(children: [
            Expanded(child: _RoundSearch(onChanged: (q) => setState(() => _albumQuery = q))),
            const SizedBox(width: 18),
            SortMenu(
              sorts: const [('year', 'Release date'), ('name', 'Name'), ('plays', 'Play count'), ('rating', 'Rating'), ('songs', 'Song count'), ('duration', 'Duration')],
              value: _albumSort,
              onChanged: (s) => setState(() => _albumSort = s),
            ),
            const SizedBox(width: 10),
            ToolIcon(icon: _albumAsc ? LucideIcons.arrowUpNarrowWide : LucideIcons.arrowDownWideNarrow, tooltip: _albumAsc ? 'Ascending' : 'Descending', onTap: () => setState(() => _albumAsc = !_albumAsc)),
          ]),
        ),
      );

  /// Albums grouped by release type (Album, EP, Single, ...), each with a header row.
  List<Widget> _albumGroups(BuildContext context, List<Album> all) {
    final app = widget.app;
    final q = _albumQuery;
    final index = q.isEmpty ? null : librarySearchIndex(app, () {
      if (mounted) setState(() {});
    });
    var list = sortAlbums([for (final a in all) if (q.isEmpty || matchesQuery(albumSearchText(a), q) || (index?.album(a.id, q) ?? false)) a], _albumSort, 0);
    if (!_albumAsc) list = list.reversed.toList();
    final byType = <String, List<Album>>{};
    for (final a in list) {
      byType.putIfAbsent(a.releaseType, () => []).add(a);
    }
    // Settings > Artist release type configuration: the order, and the hidden types. A type the
    // list doesn't name (a tag of its own) comes after the others.
    final order = itemOrder(widget.app, 'artistReleaseTypes', releaseTypeLabels.keys);
    final hidden = {for (final (id, on) in order) if (!on) id};
    int rank(String t) {
      final i = order.indexWhere((o) => o.$1 == t.toLowerCase());
      return i < 0 ? order.length : i;
    }
    final groups = {
      for (final t in byType.keys.where((t) => !hidden.contains(t.toLowerCase())).toList()..sort((a, b) => rank(a).compareTo(rank(b)))) t: byType[t]!,
    };
    return [
      for (final MapEntry(key: type, value: albums) in groups.entries) ...[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(32, 4, 32, 24),
          sliver: SliverToBoxAdapter(
            child: _SectionTitle(
              title: type,
              count: albums.length,
              onPlay: (how) async {
                final songs = [for (final l in await Future.wait(albums.map((a) => app.subsonic!.albumSongs(a.id)))) ...l];
                await playSongs(app, songs, how);
              },
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(32, 0, 32, 24),
          sliver: SliverLayoutBuilder(builder: (context, c) {
            const gap = 12.0;
            final per = ((c.crossAxisExtent + gap) / (180 + gap)).floor().clamp(1, 12);
            final w = (c.crossAxisExtent - (per - 1) * gap) / per;
            return SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: per, crossAxisSpacing: gap, mainAxisSpacing: 24, childAspectRatio: w / (w + 72)),
              itemCount: albums.length,
              itemBuilder: (context, i) {
                final a = albums[i];
                return MediaCard(
                  width: w,
                  image: Cover(app, a.coverArt, size: w, radius: 5),
                  title: a.name,
                  subtitle: a.artist,
                  detail: a.year == null ? '' : '${a.year}',
                  onTap: () => NavScope.of(context).open(albumEntry(app, a)),
                  onPlay: (how) async => playSongs(app, await app.subsonic!.albumSongs(a.id), how),
                  onMenu: (at) => showAlbumMenu(context, app, a, at),
                );
              },
            );
          }),
        ),
      ],
    ];
  }

  /// Top songs: Last.fm's (Community) or the ones you play most (Personal).
  List<Widget> _topSongs(BuildContext context, _ArtistData d) {
    final app = widget.app;
    final q = _topQuery.toLowerCase();
    final source = _personal ? ([...d.songs.where((s) => s.playCount > 0)]..sort((a, b) => b.playCount - a.playCount)).take(20).toList() : d.top;
    final songs = [for (final s in source) if (q.isEmpty || matchesQuery(songSearchText(s), q)) s];
    final columns = songColumns('artist-top');
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(32, 4, 32, 0),
        sliver: SliverToBoxAdapter(
          child: Column(children: [
            _SectionTitle(title: 'Top songs', count: songs.length, onPlay: songs.isEmpty ? null : (how) => playSongs(app, songs, how)),
            const SizedBox(height: 24),
            SizedBox(
              height: 36,
              child: Row(children: [
                Expanded(child: _RoundSearch(onChanged: (v) => setState(() => _topQuery = v))),
                const SizedBox(width: 10),
                Segmented<bool>(value: _personal, options: const [(false, 'Community'), (true, 'Personal')], onChanged: (v) => setState(() => _personal = v)),
                const SizedBox(width: 10),
                songColumnsMenu('artist-top', columns, () => setState(() {})),
              ]),
            ),
            const SizedBox(height: 8),
          ]),
        ),
      ),
      if (songs.isEmpty)
        SliverToBoxAdapter(
          child: Padding(padding: const EdgeInsets.all(32), child: Center(child: Text('The query returned no results', style: mutedText(context, size: 13)))),
        )
      else ...[
        songTableHeader(columns: columns, hPad: 32),
        SliverList.builder(itemCount: songs.length, itemBuilder: (context, i) => TrackRow(app: app, songs: songs, index: i, columns: columns, hPad: 32)),
      ],
    ];
  }

  /// Your favorite songs by this artist (1.2's Favorite songs section).
  List<Widget> _favoriteSongs(BuildContext context, _ArtistData d) {
    final app = widget.app;
    final songs = [for (final s in d.songs) if (s.starred) s];
    if (songs.isEmpty) return const [];
    final columns = songColumns('artist-top');
    return [
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 8),
        sliver: SliverToBoxAdapter(child: _SectionTitle(title: 'Favorite songs', count: songs.length, onPlay: (how) => playSongs(app, songs, how))),
      ),
      songTableHeader(columns: columns, hPad: 32),
      SliverList.builder(itemCount: songs.length, itemBuilder: (context, i) => TrackRow(app: app, songs: songs, index: i, columns: columns, hPad: 32)),
    ];
  }

  Widget _similar(BuildContext context, _ArtistData d) {
    final app = widget.app;
    final nav = NavScope.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (d.info.similar.isNotEmpty) ...[
        CarouselRow(
          title: 'Similar artists',
          count: d.info.similar.length,
          item: (context, i, w) => MediaCard(
            width: w,
            image: Cover(app, d.info.similar[i].coverArt, size: w, radius: w / 2),
            title: d.info.similar[i].name,
            onTap: () => nav.open(artistEntry(app, d.info.similar[i].id, d.info.similar[i].name)),
          ),
        ),
      ],
    ]);
  }

  Widget _bio(BuildContext context, _ArtistData d) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (d.info.bio.isNotEmpty) ...[
        Text('About ${widget.name}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(d.info.bio, style: mutedText(context, size: 14).copyWith(height: 1.5)),
      ],
    ]);
  }
}

/// The artist page sections, in their default order, for Settings > Album artist page configuration.
const artistItemLabels = {
  'recentAlbums': 'Albums',
  'topSongs': 'Top songs',
  'favoriteSongs': 'Favorite songs',
  'similarArtists': 'Similar artists',
  'biography': 'Biography',
};

/// The release type groups, in their default order (Settings > Artist release type configuration).
const releaseTypeLabels = {
  'album': 'Album',
  'ep': 'EP',
  'single': 'Single',
  'compilation': 'Compilation',
  'live': 'Live',
  'soundtrack': 'Soundtrack',
  'remix': 'Remix',
  'mixtape/street': 'Mixtape/Street',
  'dj-mix': 'DJ-mix',
  'demo': 'Demo',
  'spokenword': 'Spoken word',
  'audiobook': 'Audiobook',
  'audio drama': 'Audio drama',
  'interview': 'Interview',
  'broadcast': 'Broadcast',
  'field recording': 'Field recording',
  'other': 'Other',
};

/// 1.2's section title: name, count badge, a rule, and play / add next / add last.
class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.count, this.onPlay});
  final String title;
  final int count;
  final void Function(String how)? onPlay;

  @override
  Widget build(BuildContext context) => Row(children: [
        Text(title, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
        Container(
          margin: const EdgeInsets.only(left: 12, right: 12),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
          decoration: BoxDecoration(color: SatsumaColors.surface, borderRadius: BorderRadius.circular(5), border: Border.all(color: SatsumaColors.track)),
          child: Text('$count', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500, height: 1.6)),
        ),
        Expanded(child: Divider(height: 2, thickness: 2, color: SatsumaColors.border)),
        const SizedBox(width: 16),
        for (final (how, icon, tip) in const [('now', RemixIcons.play_line, 'Play'), ('next', LucideIcons.cornerUpRight, 'Add next'), ('last', LucideIcons.chevronLast, 'Add last')])
          ToolIcon(icon: icon, size: 14, tooltip: tip, onTap: onPlay == null ? null : () => onPlay!(how)),
      ]);
}

/// The round search field of 1.2 detail pages.
class _RoundSearch extends StatelessWidget {
  const _RoundSearch({required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        onChanged: onChanged,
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
      );
}
