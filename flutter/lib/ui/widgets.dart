import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'nav.dart';
import 'screens.dart';
import 'theme.dart';

String fmtTime(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// "6m 53s", "1h 2m": the sidebar's playlist length.
String fmtLength(int seconds) {
  final d = Duration(seconds: seconds);
  if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m';
  if (d.inMinutes > 0) return '${d.inMinutes}m ${d.inSeconds % 60}s';
  return '${d.inSeconds}s';
}

class Cover extends StatelessWidget {
  const Cover(this.app, this.id, {super.key, this.size = 48, this.radius = 4});
  final AppState app;
  final String? id;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = app.subsonic?.coverUrl(id, size: (size * 2).clamp(64, 600).round());
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: url == null
            ? _placeholder()
            : Image.network(url, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => _placeholder()),
      ),
    );
  }

  Widget _placeholder() => ColoredBox(
        color: const Color(0xFF2A2A2A),
        child: Icon(Icons.music_note, size: size / 3, color: SatsumaColors.muted),
      );
}

/// 0-5 stars; tap a star to set it, tap the current one to clear.
class Stars extends StatelessWidget {
  const Stars({super.key, required this.rating, this.onRate, this.size = 16});
  final int rating;
  final void Function(int)? onRate;
  final double size;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          GestureDetector(
            onTap: onRate == null ? null : () => onRate!(i == rating ? 0 : i),
            child: Icon(i <= rating ? Icons.star : Icons.star_border, size: size, color: i <= rating ? SatsumaColors.primary : SatsumaColors.muted),
          ),
      ]);
}

/// Album tile from the desktop home rows and grids: square cover, then name, artist and year.
class AlbumCard extends StatelessWidget {
  const AlbumCard({super.key, required this.app, required this.album, required this.onTap, this.width = 186});
  final AppState app;
  final Album album;
  final VoidCallback onTap;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Cover(app, album.coverArt, size: width),
            const SizedBox(height: 8),
            Text(album.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
            Text(album.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: mutedText(context)),
            if (album.year != null) Text('${album.year}', style: mutedText(context)),
          ]),
        ),
      );
}

/// White pill buttons under a page title (play, play next, add to queue), as on desktop.
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.icon, required this.onPressed, this.tooltip});
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip ?? '',
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onPressed,
            child: SizedBox(width: 66, height: 36, child: Icon(icon, color: Colors.black, size: 22)),
          ),
        ),
      );
}

/// Play / play next / add to queue for a list of songs.
class PlayPills extends StatelessWidget {
  const PlayPills({super.key, required this.app, required this.songs});
  final AppState app;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    final none = songs.isEmpty;
    return Wrap(spacing: 12, runSpacing: 8, children: [
      PillButton(icon: Icons.play_arrow, tooltip: 'Play', onPressed: none ? null : () => engine.setQueue(songs, 0)),
      PillButton(icon: Icons.redo, tooltip: 'Play next', onPressed: none ? null : () async {
        for (final s in songs.reversed) {
          await engine.playNext(s);
        }
      }),
      PillButton(icon: Icons.last_page, tooltip: 'Add to queue', onPressed: none ? null : () => engine.append(songs)),
    ]);
  }
}

/// Right-click / long-press menu for a song.
Future<void> showSongMenu(BuildContext context, AppState app, Song s, Offset at, {VoidCallback? onChanged}) async {
  final engine = app.engine!;
  final nav = NavScope.of(context);
  final h = MediaQuery.sizeOf(context).width >= 900 ? 36.0 : kMinInteractiveDimension; // compact on desktop, like 1.2
  final v = await showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
    items: [
      PopupMenuItem(value: 'play', height: h, child: const Text('Play')),
      PopupMenuItem(value: 'next', height: h, child: const Text('Play next')),
      PopupMenuItem(value: 'queue', height: h, child: const Text('Add to queue')),
      PopupMenuItem(value: 'playlist', height: h, child: const Text('Add to playlist...')),
      PopupMenuItem(value: 'star', height: h, child: Text(s.starred ? 'Remove from favorites' : 'Add to favorites')),
      if (s.albumId != null) PopupMenuItem(value: 'album', height: h, child: const Text('Go to album')),
      if (s.artistId != null) PopupMenuItem(value: 'artist', height: h, child: const Text('Go to artist')),
      PopupMenuItem(
        value: 'rate',
        enabled: false,
        height: h,
        child: StatefulBuilder(
          builder: (context, set) => Stars(
            rating: s.rating,
            onRate: (r) {
              set(() => s.rating = r);
              app.subsonic!.rate(s.id, r);
              onChanged?.call();
            },
          ),
        ),
      ),
    ],
  );
  if (!context.mounted) return;
  switch (v) {
    case 'play':
      await engine.setQueue([s], 0);
    case 'next':
      await engine.playNext(s);
    case 'queue':
      await engine.append([s]);
    case 'star':
      s.starred = !s.starred;
      onChanged?.call();
      await app.subsonic!.star(s.id, s.starred);
    case 'playlist':
      await addToPlaylistDialog(context, app, [s]);
    case 'album':
      nav.open(albumEntry(app, Album(id: s.albumId!, name: s.album, artist: s.artist, coverArt: s.coverArt)));
    case 'artist':
      nav.open(artistEntry(app, s.artistId!, s.artist));
  }
}

Future<void> addToPlaylistDialog(BuildContext context, AppState app, List<Song> songs) async {
  final lists = await app.subsonic!.playlists();
  if (!context.mounted) return;
  final picked = await showDialog<Playlist>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Add to playlist'),
      children: [for (final p in lists) SimpleDialogOption(onPressed: () => Navigator.pop(c, p), child: Text(p.name))],
    ),
  );
  if (picked == null) return;
  await app.subsonic!.addToPlaylist(picked.id, [for (final s in songs) s.id]);
  app.libraryChanged();
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Added to ${picked.name}')));
}

/// A horizontal row with a title and arrows, like the desktop home carousels.
class CarouselRow extends StatefulWidget {
  const CarouselRow({super.key, required this.title, required this.children, this.height = 262, this.onRefresh});
  final String title;
  final List<Widget> children;
  final double height;
  final VoidCallback? onRefresh;

  @override
  State<CarouselRow> createState() => _CarouselRowState();
}

class _CarouselRowState extends State<CarouselRow> {
  final _scroll = ScrollController();

  void _page(int dir) => _scroll.animateTo(
        (_scroll.offset + dir * _scroll.position.viewportDimension * 0.9).clamp(0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.children.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700)),
          if (widget.onRefresh != null) IconButton(iconSize: 14, icon: const Icon(Icons.refresh), onPressed: widget.onRefresh),
          const Spacer(),
          IconButton(iconSize: 16, icon: const Icon(Icons.chevron_left), onPressed: () => _page(-1)),
          IconButton(iconSize: 16, icon: const Icon(Icons.chevron_right), onPressed: () => _page(1)),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: widget.height,
          child: ListView.separated(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            itemCount: widget.children.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => widget.children[i],
          ),
        ),
      ]),
    );
  }
}

/// Big page title like the desktop's "Home" / "Playlists" headers.
class PageTitle extends StatelessWidget {
  const PageTitle(this.text, {super.key, this.trailing = const [], this.count});
  final String text;
  final List<Widget> trailing;
  final int? count;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(children: [
          Text(text, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
          if (count != null)
            Container(
              margin: const EdgeInsets.only(left: 14),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(border: Border.all(color: SatsumaColors.muted), borderRadius: BorderRadius.circular(4)),
              child: Text('$count', style: const TextStyle(fontSize: 12)),
            ),
          const Spacer(),
          ...trailing,
        ]),
      );
}

/// "1 track", "12 tracks".
String count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
