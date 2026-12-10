import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/services.dart';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'nav.dart';
import 'screens.dart';
import 'smart_playlist.dart';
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
    // Ask for a few fixed sizes only: a size that follows the layout changes the URL on every
    // pixel of a window resize, and each change downloads and decodes every cover again.
    final px = coverRes != 0 ? coverRes : const [96, 192, 320, 600].firstWhere((b) => b >= size * 2, orElse: () => 600);
    final url = app.subsonic?.coverUrl(id, size: px);
    final fit = nativeAspectRatio ? BoxFit.contain : BoxFit.cover;
    Widget image = saved != null
        ? Image.file(saved, fit: fit, gaplessPlayback: true, cacheWidth: px > 0 ? px : null)
        : url == null
            ? _placeholder()
            : Image.network(url, fit: fit, gaplessPlayback: true, errorBuilder: (_, _, _) => _placeholder());
    if (blurExplicit && explicitCovers.contains(id)) {
      image = ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: size / 8, sigmaY: size / 8, tileMode: TileMode.decal), child: image);
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(roundedCorners ? radius : 0),
      child: SizedBox.square(dimension: size, child: image),
    );
  }

  Widget _placeholder() => ColoredBox(
        color: SatsumaColors.border,
        child: Icon(Icons.music_note, size: size / 3, color: SatsumaColors.muted),
      );
}

/// 1.2's "Show favorites" and "Show star ratings" (Settings > General > Application).
bool showFavorites = true, showRatings = true;

/// 1.2's "Use native cover art aspect ratio", "Blur explicit images" and "Image resolution"
/// (0: sized to fit, -1: the original file, else that many pixels).
bool nativeAspectRatio = false, blurExplicit = false;

/// The phone's Rounded corners setting (1.2 Android): covers drawn square when off.
bool roundedCorners = true;
int coverRes = 0;

/// 0-5 stars; tap a star to set it, tap the current one to clear. Hidden with Show star
/// ratings off, unless [always] (the Rate dialogs).
class Stars extends StatelessWidget {
  const Stars({super.key, required this.rating, this.onRate, this.size = 16, this.always = false});
  final int rating;
  final void Function(int)? onRate;
  final double size;
  final bool always;

  @override
  Widget build(BuildContext context) => !showRatings && !always ? const SizedBox.shrink() : Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          Clickable(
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
        onMenu: (at) => showAlbumMenu(context, app, album, at),
      );
}

PopupMenuItem<String> _menuItem(String v, IconData icon, String label) =>
    PopupMenuItem(value: v, height: 36, child: Row(children: [Icon(icon, size: 16), const SizedBox(width: 12), Text(label, style: const TextStyle(fontSize: 14))]));

const _playItems = [('now', RemixIcons.play_fill, 'Play'), ('next', LucideIcons.cornerUpRight, 'Add next'), ('last', LucideIcons.chevronLast, 'Add last')];

/// The plain card menu: 'now', 'next' or 'last' (or null).
Future<String?> showPlayMenu(BuildContext context, Offset at) => showMenu<String>(
      popUpAnimationStyle: AnimationStyle.noAnimation, // 1.2 menus open and close at once
      context: context,
      position: menuAt(context, at),
      items: [for (final (v, i, l) in _playItems) _menuItem(v, i, l)],
    );

/// Right click on an album: play it, add it to a playlist, or go to the artist.
Future<void> showAlbumMenu(BuildContext context, AppState app, Album album, Offset at) async {
  final nav = NavScope.of(context);
  final v = phoneUi
      ? await phoneSheet(
          context,
          header: SheetHeader(image: Cover(app, album.coverArt, size: 54), title: album.name, subtitle: album.artist),
          items: [
            ('radio', 'Instant mix'),
            ('shuffle', 'Shuffle'),
            ('next', 'Play next'),
            ('last', 'Add to queue'),
            if (app.offline != null) ('offline', 'Download all'),
            ('playlist', 'Add to playlist'),
            if (album.artistId != null) ('artist', 'Go to artist'),
            ('share', 'Share'),
          ],
        )
      : await showMenu<String>(
      popUpAnimationStyle: AnimationStyle.noAnimation, // 1.2 menus open and close at once
    context: context,
    position: menuAt(context, at),
    items: [
      for (final (v, i, l) in _playItems) _menuItem(v, i, l),
      const PopupMenuDivider(),
      _menuItem('playlist', LucideIcons.listPlus, 'Add to playlist...'),
      if (album.artistId != null) _menuItem('artist', LucideIcons.user, 'Go to artist'),
    ],
  );
  if (v == null || !context.mounted) return;
  switch (v) {
    case 'playlist':
      final songs = await app.subsonic!.albumSongs(album.id);
      if (context.mounted) await addToPlaylistDialog(context, app, songs);
    case 'artist':
      nav.open(artistEntry(app, album.artistId!, album.artist));
    case 'radio':
      await app.engine!.setQueue(await app.subsonic!.similar(album.id, count: app.get<int>('radioCount')), 0);
    case 'shuffle':
      await app.engine!.setQueue((await app.subsonic!.albumSongs(album.id))..shuffle(), 0);
    case 'offline':
      app.offline!.download(await app.subsonic!.albumSongs(album.id));
    case 'share':
      await shareLink(app, album.id);
    default:
      await playSongs(app, await app.subsonic!.albumSongs(album.id), v);
  }
}

/// How a play button adds songs: 'now', 'next', 'last' or 'shuffle' (1.2's Play, Add next,
/// Add last, Shuffle).
Future<void> playSongs(AppState app, List<Song> songs, String how) async {
  if (songs.isEmpty) return;
  final engine = app.engine!;
  if (how == 'play') how = app.get('playButtonBehavior');
  switch (how) {
    case 'now':
      await engine.setQueue(songs, 0);
    case 'shuffle':
      await engine.setQueue([...songs]..shuffle(), 0);
    case 'next':
      await engine.addNext(songs);
    default:
      await engine.append(songs);
  }
}

/// A plain Play button: 1.2's "Play button behavior" setting decides what it does.
Future<void> playDefault(AppState app, List<Song> songs) => playSongs(app, songs, app.get('playButtonBehavior'));

/// The 1.2 grid card: square image (radius 5), title and muted subtitle; on hover the image
/// darkens and shows the Add next / Play / Add last buttons.
class MediaCard extends StatefulWidget {
  const MediaCard({super.key, required this.width, required this.image, required this.title, this.subtitle, this.onTap, this.onPlay, this.label, this.detail, this.onMenu});
  final double width;

  /// Right click. Without it, cards that play get Play / Add next / Add last.
  final void Function(Offset at)? onMenu;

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
            onSecondaryTapUp: widget.onMenu != null
                ? (d) => widget.onMenu!(d.globalPosition)
                : widget.onPlay == null
                    ? null
                    : (d) async {
                        final how = await showPlayMenu(context, d.globalPosition);
                        if (how != null) widget.onPlay!(how);
                      },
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
                  child: Text(widget.detail!, maxLines: 1, style: TextStyle(fontSize: 13, color: SatsumaColors.muted, height: 1.3)),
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
      b('play', RemixIcons.play_fill, 48, 'Play'),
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
      PillButton(icon: LucideIcons.shuffle, tooltip: 'Shuffle', onPressed: none ? null : () => engine.playShuffled(songs)),
      PillButton(icon: LucideIcons.cornerUpRight, tooltip: 'Add next', onPressed: none ? null : () => engine.addNext(songs)),
      PillButton(icon: LucideIcons.chevronLast, tooltip: 'Add last', onPressed: none ? null : () => engine.append(songs)),
    ]);
  }
}

/// Right-click / long-press menu for a song.
/// [selection]: the selected rows the click was on (for Add to playlist and Delete).
Future<void> showSongMenu(BuildContext context, AppState app, Song s, Offset at, {VoidCallback? onChanged, List<Song>? selection}) async {
  final picked = selection != null && selection.length > 1 && selection.contains(s) ? selection : [s];
  final engine = app.engine!;
  final nav = NavScope.of(context);
  final h = isDesktop || MediaQuery.sizeOf(context).width >= 900 ? 36.0 : kMinInteractiveDimension; // compact on desktop, like 1.2
  final v = phoneUi
      ? await phoneSheet(
          context,
          header: SheetHeader(
            image: Cover(app, s.coverArt, size: 54),
            title: picked.length == 1 ? s.title : '${picked.length} songs',
            subtitle: s.artist,
            trailing: _HeartToggle(app: app, song: s, onChanged: onChanged),
          ),
          items: [
            ('next', 'Play next'),
            ('queue', 'Add to queue'),
            ('radio', 'Instant mix'),
            ('playlist', 'Add to playlist'),
            ('rateDialog', 'Rate'),
            if (app.offline != null) ('offline', app.offline!.has(s.id) ? 'Remove from device' : 'Download'),
            ('share', 'Share'),
            if (s.albumId != null) ('album', 'Go to album'),
            if (s.artistId != null) ('artist', 'Go to artist'),
            ('info', 'Get info'),
            if (app.navidrome?.isAdmin != false) ('delete', picked.length == 1 ? 'Delete from server' : 'Delete ${picked.length} songs from server'),
          ],
        )
      : await showMenu<String>(
      popUpAnimationStyle: AnimationStyle.noAnimation, // 1.2 menus open and close at once
    context: context,
    position: menuAt(context, at),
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
      if (app.navidrome?.isAdmin != false)
        PopupMenuItem(
          value: 'delete',
          height: h,
          child: Text(picked.length == 1 ? 'Delete from server' : 'Delete ${picked.length} songs from server', style: const TextStyle(color: Color(0xFFEF5350))),
        ),
      PopupMenuItem(
        value: 'rate',
        enabled: false,
        height: h,
        child: StatefulBuilder(
          builder: (context, set) => Stars(
            rating: s.rating,
            onRate: (r) {
              final old = s.rating;
              set(() => s.rating = r);
              app.setRating(s.id, r, old).then((ok) {
                if (!ok) s.rating = old;
                onChanged?.call();
              });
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
      if (!await app.setStarred(s.id, s.starred)) {
        s.starred = !s.starred;
        onChanged?.call();
      }
    case 'playlist':
      await addToPlaylistDialog(context, app, picked);
    case 'delete':
      await deleteSongsFromServer(context, app, picked);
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
      await shareLink(app, s.id);
    case 'info':
      await showSongInfo(context, app, s);
    case 'rateDialog':
      final r = await showDialog<int>(
        context: context,
        builder: (c) => AlertDialog(title: const Text('Rate'), content: Stars(rating: s.rating, size: 32, always: true, onRate: (r) => Navigator.pop(c, r))),
      );
      if (r == null) return;
      final old = s.rating;
      s.rating = r;
      onChanged?.call();
      if (!await app.setRating(s.id, r, old)) {
        s.rating = old;
        onChanged?.call();
      }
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

/// Windows, Linux and macOS always get the desktop layout (sidebar, player bar), whatever the
/// window width; phones and tablets pick by width.
final isDesktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// The 1.2 Android layout: phones, and the Linux test rig with SATSUMA_PHONE=1.
final phoneUi = Platform.isAndroid || Platform.isIOS || Platform.environment['SATSUMA_PHONE'] == '1';

/// A clickable area with the hand cursor, for taps that are not buttons (covers, links).
class Clickable extends StatelessWidget {
  const Clickable({super.key, required this.onTap, required this.child, this.onSecondaryTapDown});
  final VoidCallback? onTap;
  final GestureTapDownCallback? onSecondaryTapDown;
  final Widget child;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(onTap: onTap, onSecondaryTapDown: onSecondaryTapDown, child: child),
      );
}

/// Songs dragged out of a song table (1.2: drag onto a playlist or the queue).
class SongDrag {
  const SongDrag(this.songs);
  final List<Song> songs;
}

/// A drop zone for dragged songs; [builder] gets whether songs are over it.
class SongDropTarget extends StatelessWidget {
  const SongDropTarget({super.key, required this.onDrop, required this.builder});
  final void Function(List<Song> songs) onDrop;
  final Widget Function(BuildContext context, bool over) builder;

  @override
  Widget build(BuildContext context) => DragTarget<SongDrag>(
        onAcceptWithDetails: (d) => onDrop(d.data.songs),
        builder: (context, candidates, _) => builder(context, candidates.isNotEmpty),
      );
}

/// The chip that follows the pointer while dragging songs.
Widget songDragFeedback(List<Song> songs) => Material(
      color: SatsumaColors.surface,
      borderRadius: BorderRadius.circular(5),
      elevation: 6,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Text(songs.length == 1 ? songs.first.title : '${songs.length} songs', style: TextStyle(fontSize: 13, color: SatsumaColors.foreground)),
      ),
    );

/// Adds [songs] to [p]. Unless "Allow adding duplicates to playlist" is on, songs already in it
/// are left out (1.2 Android).
Future<void> addToPlaylist(BuildContext context, AppState app, Playlist p, List<Song> songs) async {
  final messenger = ScaffoldMessenger.of(context);
  var add = songs;
  if (!app.get<bool>('playlistDuplicates')) {
    try {
      final have = {for (final s in await app.subsonic!.playlistSongs(p.id)) s.id};
      add = [for (final s in songs) if (!have.contains(s.id)) s];
    } catch (_) {}
  }
  final what = songs.length == 1 ? songs.first.title : '${songs.length} songs';
  if (add.isEmpty) {
    messenger.showSnackBar(SnackBar(content: Text('${songs.length == 1 ? '$what is' : 'These songs are'} already in ${p.name}')));
    return;
  }
  await app.subsonic!.addToPlaylist(p.id, [for (final s in add) s.id]);
  app.libraryChanged();
  final skipped = songs.length - add.length;
  messenger.showSnackBar(SnackBar(content: Text('Added ${add.length == 1 ? add.first.title : '${add.length} songs'} to ${p.name}${skipped > 0 ? ' ($skipped already there)' : ''}')));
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
  if (picked == null || !context.mounted) return;
  await addToPlaylist(context, app, picked, songs);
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
    return ClipRRect(borderRadius: BorderRadius.circular(roundedCorners ? radius : 0), child: GradientCover(spec: c, size: size));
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
  final choice = phoneUi
      ? await phoneSheet(
          context,
          header: SheetHeader(image: PlaylistCover(app, p, size: 54), title: p.name, subtitle: count(p.songCount, 'song')),
          items: [
            ('next', 'Play next'),
            ('last', 'Add to queue'),
            ('share', 'Share'),
            null,
            ('pin', p.pinned ? 'Unpin' : 'Pin to top'),
            ('rate', 'Rate'),
            ('cover', 'Edit cover'),
            ('image', 'Upload cover image'),
            if (p.smart) ('rules', 'Edit rules'),
            if (o != null) ('offline', saved ? 'Remove download' : 'Download for offline'),
            ('rename', 'Rename'),
            ('delete', 'Delete'),
          ],
        )
      : await showMenu<String>(
      popUpAnimationStyle: AnimationStyle.noAnimation, // 1.2 menus open and close at once
    context: context,
    position: menuAt(context, at),
    items: [
      item('now', RemixIcons.play_fill, 'Play'),
      item('next', LucideIcons.cornerUpRight, 'Add next'),
      item('last', LucideIcons.chevronLast, 'Add last'),
      const PopupMenuDivider(),
      item('pin', LucideIcons.pin, p.pinned ? 'Unpin' : 'Pin to top'),
      item('rate', LucideIcons.star, 'Rate'),
      item('cover', LucideIcons.palette, 'Edit cover'),
      item('image', LucideIcons.imageUp, 'Upload cover image'),
      if (p.smart) item('rules', LucideIcons.listFilter, 'Edit rules'),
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
    case 'share':
      await shareLink(app, p.id);
    case 'pin':
      p.pinned = !p.pinned;
      await app.savePlaylistPref(p);
      app.libraryChanged();
    case 'rate':
      final r = await showDialog<int>(
        context: context,
        builder: (c) => AlertDialog(title: Text('Rate ${p.name}'), content: Stars(rating: p.rating, size: 28, always: true, onRate: (r) => Navigator.pop(c, r))),
      );
      if (r != null) {
        p.rating = r;
        await app.savePlaylistPref(p);
        app.libraryChanged();
      }
    case 'cover':
      await editPlaylistCover(context, app, p);
    case 'image':
      await uploadPlaylistImage(context, app, p);
    case 'rules':
      await smartPlaylistDialog(context, app, edit: p);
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
          TextButton(onPressed: () => Navigator.pop(c, 'upload'), child: const Text('Upload image...')),
          TextButton(onPressed: () => Navigator.pop(c, 'unupload'), child: const Text('Remove uploaded image')),
          if (p.cover != null) TextButton(onPressed: () => Navigator.pop(c, 'reset'), child: const Text('Use album covers')),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, 'save'), child: const Text('Save')),
        ],
      ),
    ),
  );
  if (result == null || !context.mounted) return;
  if (result == 'upload') return uploadPlaylistImage(context, app, p);
  if (result == 'unupload') return removePlaylistImage(context, app, p);
  p.cover = result == 'save' ? {...spec, 'letters': letters.text.replaceAll(' ', '').toUpperCase()} : null;
  await app.savePlaylistPref(p);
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

/// 1.2's "Generate playlist covers": give the checked playlists a gradient cover with their
/// initials (or put back the album covers).
Future<void> generateCoversDialog(BuildContext context, AppState app, List<Playlist> playlists) async {
  var style = 'gradient';
  var replace = false;
  final picked = <String>{for (final p in playlists) if (p.cover == null) p.id};
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Generate playlist covers'),
        content: SizedBox(
          width: 460,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'gradient', label: Text('Gradient')), ButtonSegment(value: 'default', label: Text('Default (4 albums)'))],
              selected: {style},
              onSelectionChanged: (v) => set(() => style = v.first),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: replace,
              onChanged: (v) => set(() {
                replace = v;
                if (v) picked.addAll(playlists.map((p) => p.id));
              }),
              title: const Text('Also replace covers I already set', style: TextStyle(fontSize: 14)),
            ),
            Row(children: [
              Text('${picked.length} of ${playlists.length} selected', style: mutedText(c, size: 12)),
              const Spacer(),
              TextButton(onPressed: () => set(() => picked.addAll(playlists.map((p) => p.id))), child: const Text('All')),
              TextButton(onPressed: () => set(picked.clear), child: const Text('None')),
            ]),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 320),
              child: ListView(shrinkWrap: true, children: [
                for (final p in playlists)
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: picked.contains(p.id),
                    enabled: replace || p.cover == null,
                    onChanged: (v) => set(() => v == true ? picked.add(p.id) : picked.remove(p.id)),
                    secondary: PlaylistCover(app, p, size: 36),
                    title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ]),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: picked.isEmpty ? null : () => Navigator.pop(c, true), child: const Text('Apply')),
        ],
      ),
    ),
  );
  if (ok != true) return;
  for (final p in playlists) {
    if (!picked.contains(p.id) || (!replace && p.cover != null)) continue;
    p.cover = style == 'gradient' ? randomGradient(initialsFor(p.name)) : null;
    await app.savePlaylistPref(p);
  }
  app.libraryChanged();
}

/// Where a menu opened at the pointer ([at], global) goes, in the overlay's own coordinates,
/// which differ from global ones when the zoom setting isn't 100%.
RelativeRect menuAt(BuildContext context, Offset at) {
  final p = (Overlay.of(context).context.findRenderObject()! as RenderBox).globalToLocal(at);
  return RelativeRect.fromLTRB(p.dx, p.dy, p.dx + 1, p.dy + 1);
}


/// Copies a Navidrome share link for a song, album or playlist.
Future<void> shareLink(AppState app, String id) async {
  try {
    final url = await app.subsonic!.share([id]);
    if (url == null) throw Exception();
    await Clipboard.setData(ClipboardData(text: url));
    app.onMessage?.call('Share link copied');
  } catch (_) {
    app.onMessage?.call('Sharing is off on your Navidrome server (EnableSharing)');
  }
}

/// A 1.2 Android bottom-sheet menu (bottom_sheet_song_dialog.xml and friends): the item at the top,
/// then plain text options; null makes a divider. Returns the picked value.
Future<String?> phoneSheet(BuildContext context, {required Widget header, required List<(String, String)?> items}) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.85),
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              header,
              const Divider(height: 16),
              for (final it in items)
                if (it == null)
                  const Divider(height: 8)
                else
                  InkWell(
                    onTap: () => Navigator.pop(c, it.$1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                      child: Text(it.$2, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: it.$1 == 'delete' ? const Color(0xFFEF5350) : null)),
                    ),
                  ),
              const SizedBox(height: 8),
            ]),
          ),
        ),
      ),
    );

/// The top of a phone bottom-sheet menu: 54 dp cover, title, subtitle and an optional toggle.
class SheetHeader extends StatelessWidget {
  const SheetHeader({super.key, required this.image, required this.title, required this.subtitle, this.trailing});
  final Widget image;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 16, 0),
        child: Row(children: [
          image,
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: SatsumaColors.muted)),
            ]),
          ),
          ?trailing,
        ]),
      );
}

/// The heart in a song's bottom sheet: saves right away and reverts if the server says no.
class _HeartToggle extends StatefulWidget {
  const _HeartToggle({required this.app, required this.song, this.onChanged});
  final AppState app;
  final Song song;
  final VoidCallback? onChanged;
  @override
  State<_HeartToggle> createState() => _HeartToggleState();
}

class _HeartToggleState extends State<_HeartToggle> {
  @override
  Widget build(BuildContext context) {
    final s = widget.song;
    return IconButton(
      icon: Icon(s.starred ? Icons.favorite : Icons.favorite_border, color: s.starred ? Theme.of(context).colorScheme.primary : null),
      onPressed: () async {
        setState(() => s.starred = !s.starred);
        widget.onChanged?.call();
        if (!await widget.app.setStarred(s.id, s.starred)) {
          if (mounted) setState(() => s.starred = !s.starred);
          widget.onChanged?.call();
        }
      },
    );
  }
}

/// The 1.2 loading skeleton (Mantine Skeleton): grey placeholder rows or cards that pulse while
/// a page loads, instead of a spinner.
class LoadingSkeleton extends StatefulWidget {
  const LoadingSkeleton({super.key, this.grid = false, this.padding = const EdgeInsets.fromLTRB(8, 8, 8, 0)});
  final bool grid;
  final EdgeInsets padding;

  @override
  State<LoadingSkeleton> createState() => _LoadingSkeletonState();
}

class _LoadingSkeletonState extends State<LoadingSkeleton> with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  static Widget _bar(double w, double h, {double r = 4}) =>
      Container(width: w, height: h, decoration: BoxDecoration(color: SatsumaColors.border, borderRadius: BorderRadius.circular(r)));

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: 0.45, end: 1.0).animate(CurvedAnimation(parent: _pulse, curve: Curves.easeInOut)),
        child: LayoutBuilder(
          builder: (context, box) {
            if (widget.grid) {
              final per = math.max(1, (box.maxWidth - widget.padding.horizontal) ~/ 196);
              final w = (box.maxWidth - widget.padding.horizontal - (per - 1) * 16) / per;
              return Padding(
                padding: widget.padding,
                child: Wrap(spacing: 16, runSpacing: 20, children: [
                  for (var i = 0; i < per * 3; i++)
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      _bar(w, w, r: 6),
                      const SizedBox(height: 10),
                      _bar(w * 0.7, 12),
                      const SizedBox(height: 6),
                      _bar(w * 0.45, 10),
                    ]),
                ]),
              );
            }
            final rows = math.max(1, ((box.maxHeight.isFinite ? box.maxHeight : 600) - widget.padding.vertical) ~/ 56);
            return Padding(
              padding: widget.padding,
              child: Column(children: [
                for (var i = 0; i < rows; i++)
                  SizedBox(
                    height: 56,
                    child: Row(children: [
                      const SizedBox(width: 12),
                      _bar(18, 12),
                      const SizedBox(width: 18),
                      _bar(40, 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                          FractionallySizedBox(widthFactor: [0.35, 0.5, 0.28, 0.42][i % 4], child: _bar(double.infinity, 12)),
                          const SizedBox(height: 8),
                          FractionallySizedBox(widthFactor: [0.2, 0.25, 0.18, 0.3][i % 4], child: _bar(double.infinity, 10)),
                        ]),
                      ),
                      if (box.maxWidth > 700) ...[_bar(box.maxWidth * 0.18, 12), const SizedBox(width: 40)],
                      _bar(36, 12),
                      const SizedBox(width: 16),
                    ]),
                  ),
              ]),
            );
          },
        ),
      );
}
