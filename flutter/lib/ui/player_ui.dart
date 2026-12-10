import 'dart:math';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show PlaylistMode;

import '../core/app_state.dart';
import '../core/lyrics.dart';
import '../core/models.dart';
import 'dominant_color.dart';
import 'screens.dart' show FadePainter;
import 'theme.dart';
import 'track_table.dart';
import 'widgets.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    return ListenableBuilder(
      listenable: engine.withProgress,
      builder: (context, _) {
        final s = engine.current;
        if (s == null) return const SizedBox.shrink();
        final total = engine.duration.inMilliseconds;
        return Material(
          elevation: 8,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            LinearProgressIndicator(value: total > 0 ? engine.position.inMilliseconds / total : 0, minHeight: 2),
            ListTile(
              leading: Cover(app, s.coverArt),
              title: Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => NowPlayingPage(app: app))),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(icon: Icon(engine.playing ? Icons.pause : Icons.play_arrow), onPressed: engine.toggle),
                IconButton(icon: const Icon(Icons.skip_next), onPressed: engine.next),
              ]),
            ),
          ]),
        );
      },
    );
  }
}

class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    return Scaffold(
      appBar: AppBar(title: const Text('Now playing')),
      body: ListenableBuilder(
        listenable: engine.withProgress,
        builder: (context, _) {
          final s = engine.current;
          if (s == null) return const Center(child: Text('Nothing playing'));
          final total = engine.duration.inMilliseconds.toDouble();
          return Column(children: [
            const SizedBox(height: 16),
            Cover(app, s.coverArt, size: 240),
            const SizedBox(height: 12),
            Text(s.title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            Text('${s.artist} - ${s.album}', textAlign: TextAlign.center),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Text(fmtTime(engine.position)),
                Expanded(
                  child: Slider(
                    value: total > 0 ? engine.position.inMilliseconds.clamp(0, total).toDouble() : 0,
                    max: total > 0 ? total : 1,
                    onChanged: (v) => engine.seek(Duration(milliseconds: v.round())),
                  ),
                ),
                Text(fmtTime(engine.duration)),
              ]),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(tooltip: engine.shuffle ? 'Shuffle: on' : 'Shuffle: off', isSelected: engine.shuffle, icon: const Icon(Icons.shuffle), onPressed: engine.toggleShuffle),
              IconButton(iconSize: 36, icon: const Icon(Icons.skip_previous), onPressed: engine.previous),
              IconButton.filled(iconSize: 48, icon: Icon(engine.playing ? Icons.pause : Icons.play_arrow), onPressed: engine.toggle),
              IconButton(iconSize: 36, icon: const Icon(Icons.skip_next), onPressed: engine.next),
              IconButton(
                tooltip: 'Repeat',
                icon: Icon(engine.repeat == PlaylistMode.single ? Icons.repeat_one : Icons.repeat,
                    color: engine.repeat == PlaylistMode.none ? null : Colors.orange),
                onPressed: engine.cycleRepeat,
              ),
            ]),
            Row(children: [
              const Padding(padding: EdgeInsets.only(left: 16), child: Icon(Icons.volume_up, size: 18)),
              Expanded(child: Slider(value: engine.volume, max: 100, onChanged: engine.setVolume)),
              const Text('Auto DJ'),
              Switch(value: app.autoDj, onChanged: (v) => app.set('autoDj', v)),
              const SizedBox(width: 8),
            ]),
            Expanded(
              child: DefaultTabController(
                length: 2,
                child: Column(children: [
                  Row(children: [
                    Expanded(
                      child: TabBar(
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        dividerHeight: 0,
                        tabs: [Tab(text: 'Queue (${engine.queue.length})'), const Tab(text: 'Lyrics')],
                      ),
                    ),
                    TextButton(onPressed: engine.clearUpcoming, child: const Text('Clear upcoming')),
                    const SizedBox(width: 8),
                  ]),
                  Expanded(child: TabBarView(children: [QueueList(app: app), LyricsView(app: app)])),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// The queue: drag to reorder, x to remove, tap to jump.
class QueueList extends StatelessWidget {
  const QueueList({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) => ReorderableListView.builder(
        itemCount: engine.queue.length,
        onReorderItem: engine.move,
        itemBuilder: (context, i) {
          final q = engine.queue[i];
          return ListTile(
            key: ValueKey('$i-${q.id}'),
            dense: true,
            selected: i == engine.index,
            leading: Cover(app, q.coverArt, size: 40),
            title: Text(q.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(q.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => engine.jump(i),
            trailing: i == engine.index
                ? const Icon(Icons.graphic_eq)
                : IconButton(tooltip: 'Remove', icon: const Icon(Icons.close, size: 16), onPressed: () => engine.removeAt(i)),
          );
        },
      ),
    );
  }
}

/// Lyrics for the current song; synced lines follow playback and seek on tap.
class LyricsView extends StatefulWidget {
  const LyricsView({super.key, required this.app});
  final AppState app;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  final _current = GlobalKey();
  int _shown = -2;
  int _offsetMs = 0; // 1.2's lyric offset buttons
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final engine = widget.app.engine!;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: ListenableBuilder(
        listenable: engine.withProgress,
        builder: (context, _) {
          final song = engine.current;
          if (song == null) return const _Note('Nothing playing');
          return FutureBuilder<Lyrics?>(
            key: ValueKey(song.id),
            future: widget.app.lyrics!.forSong(song),
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
              final l = snap.data;
              final at = l?.lineAt(engine.position + Duration(milliseconds: _offsetMs)) ?? -1;
              if (l != null && at != _shown && widget.app.get<bool>('followLyric')) {
                _shown = at;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final c = _current.currentContext;
                  if (c != null && c.mounted) Scrollable.ensureVisible(c, alignment: 0.4, duration: const Duration(milliseconds: 600), curve: Curves.easeOutCubic);
                });
              }
              return Stack(children: [
                if (l == null)
                  const _Note('No lyrics found')
                else
                  // 1.2: lines fade out toward the top and bottom edges.
                  ShaderMask(
                    shaderCallback: (r) => const LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
                      stops: [0, 0.15, 0.85, 1],
                    ).createShader(r),
                    blendMode: BlendMode.dstIn,
                    // All lines are built (lyrics are short) so the current one can always be scrolled to.
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 96, 16, 160),
                      children: [
                        for (var i = 0; i < l.lines.length; i++) _line(l, i, at),
                        Padding(padding: const EdgeInsets.only(top: 24), child: Text('Lyrics: ${l.source}', textAlign: TextAlign.center, style: mutedText(context, size: 12))),
                      ],
                    ),
                  ),
                // Offset and refresh, shown on hover like 1.2.
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 8,
                  child: AnimatedOpacity(
                    opacity: _hover ? 1 : 0,
                    duration: const Duration(milliseconds: 200),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      IconButton(tooltip: 'Decrease lyric offset', iconSize: 16, onPressed: () => setState(() => _offsetMs -= 250), icon: const Icon(LucideIcons.minus)),
                      SizedBox(width: 64, child: Text('${_offsetMs >= 0 ? '+' : ''}${(_offsetMs / 1000).toStringAsFixed(2)}s', textAlign: TextAlign.center, style: mutedText(context, size: 12))),
                      IconButton(tooltip: 'Increase lyric offset', iconSize: 16, onPressed: () => setState(() => _offsetMs += 250), icon: const Icon(LucideIcons.plus)),
                      const SizedBox(width: 4),
                      TextButton(
                        onPressed: () => setState(() => widget.app.lyrics!.forget(song)),
                        child: Text('Refresh', style: TextStyle(fontSize: 13, color: SatsumaColors.foreground)),
                      ),
                    ]),
                  ),
                ),
              ]);
            },
          );
        },
      ),
    );
  }

  // 1.2: centered lines, 600 weight; the current line full size and bright, the others smaller
  // and faded, easing between the two.
  Widget _line(Lyrics l, int i, int at) {
    final engine = widget.app.engine!;
    final line = l.lines[i];
    final active = !l.synced || i == at;
    return MouseRegion(
      key: i == at ? _current : null,
      cursor: line.at == null ? MouseCursor.defer : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: line.at == null ? null : () => engine.seek(line.at! - Duration(milliseconds: _offsetMs)),
        child: AnimatedOpacity(
          opacity: active ? 1 : 0.5,
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          child: AnimatedScale(
            scale: active ? 1 : 0.95,
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeOutCubic,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(line.text.isEmpty ? '\u266A' : line.text,
                  textAlign: TextAlign.center, style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600, height: 1.2, color: SatsumaColors.foreground)),
            ),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(child: Text(text, style: mutedText(context, size: 14)));
}

/// 1.2's desktop full screen player: it covers everything above the player bar, tinted with the
/// cover's color. The cover sits in the middle; Up next, Related and Lyrics open on the right half.
class FullScreenPlayer extends StatefulWidget {
  const FullScreenPlayer({super.key, required this.app, required this.onClose});
  final AppState app;
  final VoidCallback onClose;

  @override
  State<FullScreenPlayer> createState() => _FullScreenPlayerState();
}

class _FullScreenPlayerState extends State<FullScreenPlayer> {
  String? _tab; // 'queue', 'related' or 'lyrics'
  String? _tintFor;
  Color _tint = SatsumaColors.track;
  String? _relatedFor;
  Future<List<Song>>? _related;

  void _tintFrom(Song s) {
    if (_tintFor == s.coverArt) return;
    _tintFor = s.coverArt;
    final url = widget.app.subsonic?.coverUrl(s.coverArt, size: 64);
    if (url == null) return;
    dominantColor(NetworkImage(url)).then((c) {
      if (c != null && mounted) setState(() => _tint = c);
    });
  }

  Widget _tabButton(IconData icon, String id, String tooltip) => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Tooltip(
          message: tooltip,
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => setState(() => _tab = _tab == id ? null : id),
            child: SizedBox.square(dimension: 36, child: Icon(icon, size: 16, color: _tab == id ? SatsumaColors.primary : SatsumaColors.foreground)),
          ),
        ),
      );

  Widget _songs(List<Song> songs, {required bool queue}) => ListView.builder(
        itemCount: songs.length,
        itemBuilder: (context, i) => TrackRow(
          app: widget.app,
          songs: songs,
          index: i,
          columns: const {'duration', 'album', 'genre', 'year'},
          transparent: true,
          onPlay: queue ? () => widget.app.engine!.jump(i) : null,
        ),
      );

  Widget _panel(Song s) {
    final engine = widget.app.engine!;
    switch (_tab) {
      case 'queue':
        return _songs(engine.queue, queue: true);
      case 'related':
        if (_relatedFor != s.id) {
          _relatedFor = s.id;
          _related = widget.app.subsonic!.similar(s.id);
        }
        return FutureBuilder(
          future: _related,
          builder: (context, snap) => snap.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : (snap.data ?? const []).isEmpty
                  ? const _Note('No related songs found')
                  : _songs(snap.data!, queue: false),
        );
      default:
        return LyricsView(app: widget.app);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app, engine = app.engine!;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final s = engine.current;
        if (s != null) _tintFrom(s);
        return Stack(children: [
          Positioned.fill(child: CustomPaint(painter: FadePainter(Color.lerp(_tint, Colors.black, 0.25)!, fade: 1000))),
          LayoutBuilder(builder: (context, box) {
            final colW = _tab == null ? box.maxWidth : box.maxWidth / 2;
            final size = min(colW - 180, box.maxHeight - 250).clamp(120.0, 1000.0);
            return Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Row(children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 400),
                  curve: Curves.easeOut,
                  width: colW,
                  alignment: Alignment.center,
                  child: s == null
                      ? const SizedBox()
                      : Container(
                          width: size,
                          height: size,
                          decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8))]),
                          child: Cover(app, s.coverArt, size: size, radius: 5),
                        ),
                ),
                if (_tab != null && s != null)
                  Expanded(child: Padding(padding: const EdgeInsets.only(right: 64, bottom: 24), child: _panel(s))),
              ]),
            );
          }),
          Positioned(
            left: 8,
            top: 8,
            child: Tooltip(
              message: 'Close',
              child: InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: widget.onClose,
                child: const SizedBox.square(dimension: 36, child: Icon(LucideIcons.chevronDown, size: 16)),
              ),
            ),
          ),
          Positioned(
            right: 8,
            bottom: 8,
            child: Row(children: [
              _tabButton(LucideIcons.list, 'queue', 'Up next'),
              _tabButton(LucideIcons.sparkle, 'related', 'Related'),
              _tabButton(LucideIcons.micVocal, 'lyrics', 'Lyrics'),
            ]),
          ),
        ]);
      },
    );
  }
}

/// 1.2's "Continue from Phone at 2:31" card, bottom right above the player bar.
class ContinueCard extends StatelessWidget {
  const ContinueCard({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final sync = app.sync;
    if (sync == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: sync.offer,
      builder: (context, o, _) {
        final song = o?.device.song;
        if (o == null || song == null) return const SizedBox.shrink();
        final at = o.device.positionAt(o.now).clamp(0, max(0, song.duration - 1)).round();
        return Container(
          width: min(416, MediaQuery.sizeOf(context).width - 48),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: SatsumaColors.surface,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: const Color(0x1AFFFFFF)),
            boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 24, offset: Offset(0, 8))],
          ),
          child: Row(children: [
            Cover(app, song.coverArt, size: 56, radius: 4),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('Continue from ${o.device.name} at ${at ~/ 60}:${(at % 60).toString().padLeft(2, '0')}', maxLines: 2, overflow: TextOverflow.ellipsis, style: mutedText(context, size: 12)),
                Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                Text(song.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: mutedText(context, size: 12)),
              ]),
            ),
            const SizedBox(width: 16),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 30), padding: const EdgeInsets.symmetric(horizontal: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4))),
              onPressed: sync.accept,
              child: const Text('Continue', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(width: 8),
            IconButton(tooltip: 'Dismiss', iconSize: 16, onPressed: sync.dismiss, icon: const Icon(LucideIcons.x)),
          ]),
        );
      },
    );
  }
}
