import 'package:flutter/services.dart';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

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
    final saved = app.offline?.coverFile(id);
    final url = app.subsonic?.coverUrl(id, size: (size * 2).clamp(64, 600).round());
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: saved != null
            ? Image.file(saved, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: (size * 2).round())
            : url == null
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
  Widget build(BuildContext context) => MediaCard(
        width: width,
        image: Cover(app, album.coverArt, size: width, radius: 5),
        title: album.name,
        subtitle: album.artist,
        onTap: onTap,
        onPlay: (how) async => playSongs(app, await app.subsonic!.albumSongs(album.id), how),
      );
}

/// How a play button adds songs: 'now', 'next' or 'last' (1.2's Play, Add next, Add last).
Future<void> playSongs(AppState app, List<Song> songs, String how) async {
  if (songs.isEmpty) return;
  final engine = app.engine!;
  switch (how) {
    case 'now':
      await engine.setQueue(songs, 0);
    case 'next':
      for (final s in songs.reversed) {
        await engine.playNext(s);
      }
    default:
      await engine.append(songs);
  }
}

/// The 1.2 grid card: square image (radius 5), title and muted subtitle; on hover the image
/// darkens and shows the Add next / Play / Add last buttons.
class MediaCard extends StatefulWidget {
  const MediaCard({super.key, required this.width, required this.image, required this.title, this.subtitle, this.onTap, this.onPlay, this.label, this.detail});
  final double width;

  /// A third line under the subtitle (album years on the Albums page).
  final String? detail;
  final Widget image;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final void Function(String how)? onPlay;

  /// Text drawn over the bottom of the image (mix names).
  final String? label;

  @override
  State<MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<MediaCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.width,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          cursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
          child: GestureDetector(
            onTap: widget.onTap,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: SizedBox.square(
                  dimension: widget.width,
                  child: Stack(fit: StackFit.expand, children: [
                    widget.image,
                    if (widget.label != null)
                      Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(8),
                          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xBF000000)])),
                          child: Text(widget.label!, maxLines: 2, style: const TextStyle(fontSize: 17.6, fontWeight: FontWeight.w700, color: Colors.white, height: 1.1)),
                        ),
                      ),
                    AnimatedOpacity(
                      opacity: _hover ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: IgnorePointer(ignoring: !_hover, child: ColoredBox(color: const Color(0x66000000), child: widget.onPlay == null ? null : Center(child: PlayButtons(onPlay: widget.onPlay!)))),
                    ),
                  ]),
                ),
              ),
              if (widget.title.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, height: 1.3)),
              ],
              if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(widget.subtitle!, maxLines: widget.label != null ? 2 : 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: widget.label != null ? 11 : 14, color: SatsumaColors.muted, height: 1.3)),
                ),
              if (widget.detail != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(widget.detail!, maxLines: 1, style: const TextStyle(fontSize: 13, color: SatsumaColors.muted, height: 1.3)),
                ),
            ]),
          ),
        ),
      );
}

/// 1.2's PlayButtonGroup: white circles for Add next (32), Play (48) and Add last (32).
class PlayButtons extends StatelessWidget {
  const PlayButtons({super.key, required this.onPlay});
  final void Function(String how) onPlay;

  @override
  Widget build(BuildContext context) {
    Widget b(String how, IconData icon, double size, String tip) => Tooltip(
          message: tip,
          child: Material(
            color: Colors.white,
            shape: const CircleBorder(),
            child: InkWell(customBorder: const CircleBorder(), onTap: () => onPlay(how), child: SizedBox.square(dimension: size, child: Icon(icon, size: 16, color: SatsumaColors.background))),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      b('next', LucideIcons.cornerUpRight, 32, 'Add next'),
      const SizedBox(width: 8),
      b('now', RemixIcons.play_fill, 48, 'Play'),
      const SizedBox(width: 8),
      b('last', LucideIcons.chevronLast, 32, 'Add last'),
    ]);
  }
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
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onPressed,
            child: SizedBox(width: 66, height: 36, child: Icon(icon, color: Colors.black, size: 16)),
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
      PillButton(icon: RemixIcons.play_fill, tooltip: 'Play', onPressed: none ? null : () => engine.setQueue(songs, 0)),
      PillButton(icon: LucideIcons.cornerUpRight, tooltip: 'Add next', onPressed: none ? null : () async {
        for (final s in songs.reversed) {
          await engine.playNext(s);
        }
      }),
      PillButton(icon: LucideIcons.chevronLast, tooltip: 'Add last', onPressed: none ? null : () => engine.append(songs)),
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
      PopupMenuItem(value: 'radio', height: h, child: const Text('Track radio')),
      const PopupMenuDivider(),
      PopupMenuItem(value: 'playlist', height: h, child: const Text('Add to playlist...')),
      PopupMenuItem(value: 'star', height: h, child: Text(s.starred ? 'Remove from favorites' : 'Add to favorites')),
      if (app.offline != null)
        PopupMenuItem(value: 'offline', height: h, child: Text(app.offline!.has(s.id) ? 'Remove download' : 'Download')),
      if (s.albumId != null) PopupMenuItem(value: 'album', height: h, child: const Text('Go to album')),
      if (s.artistId != null) PopupMenuItem(value: 'artist', height: h, child: const Text('Go to artist')),
      PopupMenuItem(value: 'share', height: h, child: const Text('Share')),
      PopupMenuItem(value: 'info', height: h, child: const Text('Get info')),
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
    case 'offline':
      final o = app.offline!;
      o.has(s.id) ? await o.remove([s.id]) : o.download([s]);
    case 'album':
      nav.open(albumEntry(app, Album(id: s.albumId!, name: s.album, artist: s.artist, artistId: s.artistId, coverArt: s.coverArt, year: s.year)));
    case 'artist':
      nav.open(artistEntry(app, s.artistId!, s.artist));
    case 'radio':
      final radio = await app.subsonic!.similar(s.id, count: app.get<int>('radioCount'));
      await engine.setQueue([s, ...radio.where((r) => r.id != s.id)], 0);
    case 'share':
      try {
        final url = await app.subsonic!.share([s.id]);
        if (url == null) throw Exception();
        await Clipboard.setData(ClipboardData(text: url));
        app.onMessage?.call('Share link copied');
      } catch (_) {
        app.onMessage?.call('Sharing is off on your Navidrome server (EnableSharing)');
      }
    case 'info':
      await showSongInfo(context, app, s);
  }
}

/// 1.2's Get info: the song's details as the server reports them.
Future<void> showSongInfo(BuildContext context, AppState app, Song s) async {
  final info = await app.subsonic!.songInfo(s.id).catchError((_) => <String, dynamic>{});
  if (!context.mounted) return;
  String size(num b) => '${(b / (1 << 20)).toStringAsFixed(2)} MiB';
  final rows = <(String, String)>[
    ('Title', s.title),
    ('Artist', s.artist),
    ('Album', s.album),
    if (info['albumArtist'] != null) ('Album artist', '${info['albumArtist']}'),
    if (info['genre'] != null) ('Genre', '${info['genre']}'),
    if (info['year'] != null) ('Year', '${info['year']}'),
    if (info['track'] != null) ('Track', '${info['track']}${info['discNumber'] != null ? ' (disc ${info['discNumber']})' : ''}'),
    ('Duration', fmtTime(Duration(seconds: s.duration))),
    if (info['suffix'] != null) ('Format', '${info['suffix']}'.toUpperCase()),
    if (info['bitRate'] != null) ('Bitrate', '${info['bitRate']} kbps'),
    if (info['samplingRate'] != null) ('Sample rate', '${info['samplingRate']} Hz'),
    if (info['bitDepth'] != null && info['bitDepth'] != 0) ('Bit depth', '${info['bitDepth']}'),
    if (info['channelCount'] != null) ('Channels', '${info['channelCount']}'),
    if (info['size'] is num) ('Size', size(info['size'] as num)),
    ('Plays', '${info['playCount'] ?? s.playCount}'),
    if (info['played'] != null) ('Last played', '${info['played']}'.split('.').first.replaceFirst('T', ' ')),
    if (info['created'] != null) ('Added', '${info['created']}'.split('T').first),
    if (info['bpm'] != null && info['bpm'] != 0) ('BPM', '${info['bpm']}'),
    if (info['comment'] != null && '${info['comment']}'.isNotEmpty) ('Comment', '${info['comment']}'),
    if (info['path'] != null) ('Path', '${info['path']}'),
  ];
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Song details'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Table(
            columnWidths: const {0: IntrinsicColumnWidth()},
            children: [
              for (final (k, v) in rows)
                TableRow(children: [
                  Padding(padding: const EdgeInsets.fromLTRB(0, 5, 24, 5), child: Text(k, style: mutedText(context, size: 13))),
                  Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: SelectableText(v, style: const TextStyle(fontSize: 13))),
                ]),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close'))],
    ),
  );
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
/// The 1.2 grid carousel: a 24 px title (with refresh), arrows on the right, and one row of
/// cards as wide as fits (about 195 px), paged by the arrows.
class CarouselRow extends StatefulWidget {
  const CarouselRow({super.key, required this.title, required this.count, required this.item, this.onRefresh, this.minWidth = 180});
  final String title;
  final int count;
  final Widget Function(BuildContext context, int i, double width) item;
  final VoidCallback? onRefresh;
  final double minWidth;

  @override
  State<CarouselRow> createState() => _CarouselRowState();
}

class _CarouselRowState extends State<CarouselRow> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    if (widget.count == 0) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) {
      const gap = 12.0;
      final per = ((box.maxWidth + gap) / (widget.minWidth + gap)).floor().clamp(1, 12);
      final width = (box.maxWidth - (per - 1) * gap) / per;
      final pages = (widget.count / per).ceil();
      final page = _page.clamp(0, pages - 1);
      Widget arrow(IconData icon, bool enabled, int dir) => InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: enabled ? () => setState(() => _page = page + dir) : null,
            child: SizedBox.square(dimension: 34, child: Icon(icon, size: 16, color: enabled ? SatsumaColors.foreground : SatsumaColors.muted)),
          );
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          height: 32,
          child: Row(children: [
            Flexible(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700))),
            if (widget.onRefresh != null)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: InkWell(onTap: widget.onRefresh, borderRadius: BorderRadius.circular(4), child: const Padding(padding: EdgeInsets.all(4), child: Icon(LucideIcons.rotateCw, size: 13))),
              ),
            const Spacer(),
            arrow(LucideIcons.chevronLeft, page > 0, -1),
            arrow(LucideIcons.chevronRight, page < pages - 1, 1),
          ]),
        ),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = page * per; i < (page + 1) * per && i < widget.count; i++) ...[
            if (i > page * per) const SizedBox(width: gap),
            widget.item(context, i, width),
          ],
        ]),
      ]);
    });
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

/// A playlist's cover: the generated gradient when it has one, else the server's cover.
class PlaylistCover extends StatelessWidget {
  const PlaylistCover(this.app, this.playlist, {super.key, this.size = 48, this.radius = 4});
  final AppState app;
  final Playlist playlist;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = playlist.cover;
    if (c == null) return Cover(app, playlist.coverArt, size: size, radius: radius);
    return ClipRRect(borderRadius: BorderRadius.circular(radius), child: GradientCover(spec: c, size: size));
  }
}

/// Generated playlist cover from the 1.2 apps: a three-colour gradient, soft light from the
/// top-left and 1-4 white letters.
class GradientCover extends StatelessWidget {
  const GradientCover({super.key, required this.spec, required this.size});
  final Map<String, dynamic> spec;
  final double size;

  static Color _hex(Object? s) => Color(int.tryParse('$s'.replaceFirst('#', 'FF'), radix: 16) ?? 0xFF444444);

  @override
  Widget build(BuildContext context) {
    final rad = ((spec['angle'] as num?) ?? 0) * math.pi / 180;
    final colors = [for (final c in (spec['colors'] as List? ?? const [])) _hex(c)];
    final letters = '${spec['letters'] ?? ''}';
    final n = letters.characters.length.clamp(0, 4);
    const scale = [0, 0.52, 0.42, 0.32, 0.25];
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: colors.length == 3 ? colors : const [Color(0xFF444444), Color(0xFF444444)],
            begin: Alignment(-math.cos(rad), -math.sin(rad)),
            end: Alignment(math.cos(rad), math.sin(rad)),
          ),
        ),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(center: Alignment(-0.5, -0.6), radius: 1.4, colors: [Color(0x38FFFFFF), Color(0x00FFFFFF)], stops: [0, 0.6]),
          ),
          child: n == 0
              ? null
              : Center(
                  child: Text(
                    letters,
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: size * scale[n],
                      height: 1,
                      shadows: [Shadow(color: const Color(0x47000000), blurRadius: size * 0.03, offset: Offset(0, size * 0.01))],
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

final _rng = math.Random();

/// Hues that sit near each other or spread out, saturated but dark enough for white letters (as in 1.2).
Map<String, dynamic> randomGradient(String letters) {
  final base = _rng.nextDouble() * 360;
  final spread = _rng.nextDouble() < 0.6 ? 28 + _rng.nextDouble() * 32 : 90 + _rng.nextDouble() * 40;
  String hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  return {
    'angle': _rng.nextInt(360),
    'colors': [
      for (var i = 0; i < 3; i++)
        hex(HSLColor.fromAHSL(1, (base + spread * i) % 360, (62 + _rng.nextDouble() * 24) / 100, (40 + _rng.nextDouble() * 16 - i * 3) / 100).toColor()),
    ],
    'letters': letters,
  };
}

/// "Programming Jams" -> "PJ", "chill" -> "C": up to two words, like contact avatars.
String initialsFor(String name) => name
    .replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ' ')
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .take(2)
    .map((w) => w.characters.first)
    .join()
    .toUpperCase();

/// Pick a generated cover for a playlist, or go back to the server's cover.
/// The playlist menu (1.2 "more" button and right click): play, pin, rate, cover, offline,
/// rename, delete.
Future<void> showPlaylistMenu(BuildContext context, AppState app, Playlist p, Offset at, {List<Song>? songs, VoidCallback? onDeleted}) async {
  Future<List<Song>> load() async => songs ?? await app.subsonic!.playlistSongs(p.id);
  final o = app.offline;
  final list = songs ?? const <Song>[];
  final saved = o != null && list.isNotEmpty && list.every((s) => o.has(s.id));
  PopupMenuItem<String> item(String v, IconData icon, String label) =>
      PopupMenuItem(value: v, height: 36, child: Row(children: [Icon(icon, size: 16), const SizedBox(width: 12), Text(label, style: const TextStyle(fontSize: 14))]));
  final choice = await showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx + 1, at.dy + 1),
    items: [
      item('now', RemixIcons.play_fill, 'Play'),
      item('next', LucideIcons.cornerUpRight, 'Add next'),
      item('last', LucideIcons.chevronLast, 'Add last'),
      const PopupMenuDivider(),
      item('pin', LucideIcons.pin, p.pinned ? 'Unpin' : 'Pin to top'),
      item('rate', LucideIcons.star, 'Rate'),
      item('cover', LucideIcons.palette, 'Edit cover'),
      if (o != null) item('offline', saved ? LucideIcons.circleCheck : LucideIcons.download, saved ? 'Remove download' : 'Download for offline'),
      const PopupMenuDivider(),
      item('rename', LucideIcons.pencil, 'Rename'),
      item('delete', LucideIcons.trash2, 'Delete'),
    ],
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'now' || 'next' || 'last':
      await playSongs(app, await load(), choice);
    case 'pin':
      p.pinned = !p.pinned;
      await app.hub!.setPlaylistPref(p);
      app.libraryChanged();
    case 'rate':
      final r = await showDialog<int>(
        context: context,
        builder: (c) => AlertDialog(title: Text('Rate ${p.name}'), content: Stars(rating: p.rating, size: 28, onRate: (r) => Navigator.pop(c, r))),
      );
      if (r != null) {
        p.rating = r;
        await app.hub!.setPlaylistPref(p);
        app.libraryChanged();
      }
    case 'cover':
      await editPlaylistCover(context, app, p);
    case 'offline':
      if (saved) {
        o.remove(list.map((s) => s.id));
      } else {
        o?.download(await load());
      }
    case 'rename':
      final name = TextEditingController(text: p.name);
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Rename playlist'),
          content: TextField(controller: name, autofocus: true, onSubmitted: (_) => Navigator.pop(c, true)),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))],
        ),
      );
      if (ok == true && name.text.trim().isNotEmpty) {
        await app.subsonic!.renamePlaylist(p.id, name.text.trim());
        app.libraryChanged();
      }
    case 'delete':
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Delete playlist'),
          content: Text('Delete "${p.name}"? This cannot be undone.'),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete'))],
        ),
      );
      if (ok == true) {
        await app.subsonic!.deletePlaylist(p.id);
        app.libraryChanged();
        onDeleted?.call();
      }
  }
}

Future<void> editPlaylistCover(BuildContext context, AppState app, Playlist p) async {
  var spec = p.cover ?? randomGradient(initialsFor(p.name));
  final letters = TextEditingController(text: '${spec['letters'] ?? ''}');
  final result = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Playlist cover'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          ClipRRect(borderRadius: BorderRadius.circular(6), child: GradientCover(spec: {...spec, 'letters': letters.text}, size: 220)),
          const SizedBox(height: 16),
          SizedBox(
            width: 220,
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: letters,
                  maxLength: 4,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Letters', counterText: ''),
                  onChanged: (_) => set(() {}),
                ),
              ),
              IconButton(tooltip: 'New colors', icon: const Icon(Icons.shuffle), onPressed: () => set(() => spec = randomGradient(letters.text))),
            ]),
          ),
        ]),
        actions: [
          if (p.cover != null) TextButton(onPressed: () => Navigator.pop(c, 'reset'), child: const Text('Use album covers')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Save')),
        ],
      ),
    ),
  );
  if (result == null) return;
  p.cover = result == 'save' ? {...spec, 'letters': letters.text.replaceAll(' ', '').toUpperCase()} : null;
  await app.hub!.setPlaylistPref(p);
  app.libraryChanged();
}

/// Save a list of songs on this device, or remove them again once all are saved.
class OfflineButton extends StatelessWidget {
  const OfflineButton({super.key, required this.app, required this.songs});
  final AppState app;
  final List<Song> songs;

  @override
  Widget build(BuildContext context) {
    final o = app.offline;
    if (o == null || songs.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: o,
      builder: (context, _) {
        final saved = songs.where((s) => o.has(s.id)).length;
        final busy = songs.any((s) => o.isPending(s.id));
        if (busy) {
          return Tooltip(
            message: 'Saving $saved of ${songs.length}',
            child: SizedBox.square(dimension: 40, child: Padding(padding: const EdgeInsets.all(10), child: CircularProgressIndicator(strokeWidth: 2.5, value: saved / songs.length))),
          );
        }
        final all = saved == songs.length;
        return IconButton(
          tooltip: all ? 'Remove download' : 'Download to play offline',
          icon: Icon(all ? Icons.download_done : Icons.download_outlined, color: all ? SatsumaColors.primary : null),
          onPressed: () => all ? o.remove(songs.map((s) => s.id)) : o.download(songs),
        );
      },
    );
  }
}

String fmtBytes(int b) => b >= 1 << 30
    ? '${(b / (1 << 30)).toStringAsFixed(1)} GB'
    : b >= 1 << 20
        ? '${(b / (1 << 20)).toStringAsFixed(0)} MB'
        : '${(b / 1024).toStringAsFixed(0)} KB';
