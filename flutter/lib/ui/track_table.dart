import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'theme.dart';
import 'widgets.dart';

/// The song table from the desktop app: #, title (cover, title, artist), length, album, genre,
/// year, favorite. Narrow screens keep #, title, length and favorite.
class TrackTable extends StatelessWidget {
  const TrackTable({super.key, required this.app, required this.songs, this.header, this.footer, this.showAlbum = true, this.trackNumbers = false});
  final AppState app;
  final List<Song> songs;
  final Widget? header;
  final Widget? footer;
  final bool showAlbum;

  /// Album pages number by track and leave out covers, like the desktop album view.
  final bool trackNumbers;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 760;
        return ListenableBuilder(
          listenable: app.engine!,
          builder: (context, _) => CustomScrollView(slivers: [
            if (header != null) SliverToBoxAdapter(child: header),
            SliverPersistentHeader(pinned: true, delegate: _HeaderDelegate(wide: wide, showAlbum: showAlbum && !trackNumbers, covers: !trackNumbers)),
            SliverList.builder(
              itemCount: songs.length,
              itemBuilder: (context, i) => TrackRow(app: app, songs: songs, index: i, wide: wide, showAlbum: showAlbum && !trackNumbers, cover: !trackNumbers),
            ),
            if (songs.isEmpty)
              SliverToBoxAdapter(
                child: Padding(padding: const EdgeInsets.all(32), child: Center(child: Text('No songs here yet', style: mutedText(context, size: 14)))),
              ),
            if (footer != null) SliverToBoxAdapter(child: footer),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]),
        );
      });
}

class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  _HeaderDelegate({required this.wide, required this.showAlbum, required this.covers});
  final bool wide;
  final bool showAlbum;
  final bool covers;

  @override
  double get minExtent => 40;
  @override
  double get maxExtent => 40;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    const style = TextStyle(fontSize: 13, letterSpacing: 0.5, color: SatsumaColors.foreground);
    return Container(
      decoration: const BoxDecoration(color: SatsumaColors.background, border: Border(bottom: BorderSide(color: SatsumaColors.divider))),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(children: [
        const SizedBox(width: 32, child: Center(child: Text('#', style: style))),
        SizedBox(width: covers ? 16 : 32),
        const Expanded(flex: 4, child: Text('TITLE', style: style)),
        const SizedBox(width: 64, child: Center(child: Icon(Icons.schedule, size: 16))),
        if (wide && showAlbum) ...[
          const SizedBox(width: 24),
          const Expanded(flex: 3, child: Text('ALBUM', style: style)),
          const Expanded(flex: 3, child: Text('GENRE', style: style)),
          const SizedBox(width: 64, child: Text('YEAR', style: style)),
        ],
        const SizedBox(width: 40, child: Center(child: Icon(Icons.favorite_border, size: 16))),
      ]),
    );
  }

  @override
  bool shouldRebuild(_HeaderDelegate old) => old.wide != wide || old.showAlbum != showAlbum;
}

class TrackRow extends StatefulWidget {
  const TrackRow({super.key, required this.app, required this.songs, required this.index, this.wide = true, this.showAlbum = true, this.cover = true});
  final AppState app;
  final List<Song> songs;
  final int index;
  final bool wide;
  final bool showAlbum;
  final bool cover;

  @override
  State<TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends State<TrackRow> {
  bool _hover = false;

  void _play() => widget.app.engine!.setQueue(widget.songs, widget.index);

  @override
  Widget build(BuildContext context) {
    final s = widget.songs[widget.index];
    final playingThis = widget.app.engine!.current?.id == s.id;
    final titleColor = playingThis ? SatsumaColors.primary : SatsumaColors.foreground;
    final desktop = widget.wide;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Desktop plays on double click like the current app; phones on a tap.
        onDoubleTap: desktop ? _play : null,
        onTap: desktop ? null : _play,
        onSecondaryTapDown: (d) => showSongMenu(context, widget.app, s, d.globalPosition, onChanged: () => setState(() {})),
        onLongPressStart: (d) => showSongMenu(context, widget.app, s, d.globalPosition, onChanged: () => setState(() {})),
        child: Container(
          height: widget.cover ? 66 : 40,
          color: _hover || playingThis ? SatsumaColors.hover : null,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(children: [
            SizedBox(
              width: 32,
              child: Center(
                child: playingThis
                    ? const Icon(Icons.play_arrow, color: SatsumaColors.primary, size: 18)
                    : Text('${widget.index + 1}', style: mutedText(context, size: 14)),
              ),
            ),
            SizedBox(width: widget.cover ? 8 : 32),
            if (widget.cover) ...[Cover(widget.app, s.coverArt, size: 58), const SizedBox(width: 8)],
            Expanded(
              flex: 4,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, color: titleColor)),
                if (widget.cover) Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: mutedText(context)),
              ]),
            ),
            SizedBox(width: 64, child: Center(child: Text(fmtTime(Duration(seconds: s.duration)), style: mutedText(context, size: 14)))),
            if (widget.wide && widget.showAlbum) ...[
              const SizedBox(width: 24),
              Expanded(flex: 3, child: Text(s.album, maxLines: 1, overflow: TextOverflow.ellipsis, style: mutedText(context, size: 14))),
              Expanded(flex: 3, child: Text(s.genre ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: mutedText(context, size: 14))),
              SizedBox(width: 64, child: Text(s.year == null ? '' : '${s.year}', style: mutedText(context, size: 14))),
            ],
            SizedBox(
              width: 40,
              child: (s.starred || _hover || !desktop)
                  ? IconButton(
                      iconSize: 16,
                      padding: EdgeInsets.zero,
                      icon: Icon(s.starred ? Icons.favorite : Icons.favorite_border, color: s.starred ? SatsumaColors.primary : null),
                      onPressed: () async {
                        setState(() => s.starred = !s.starred);
                        await widget.app.subsonic!.star(s.id, s.starred);
                      },
                    )
                  : null,
            ),
          ]),
        ),
      ),
    );
  }
}
