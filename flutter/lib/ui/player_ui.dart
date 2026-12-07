import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show PlaylistMode;

import '../core/app_state.dart';
import '../core/lyrics.dart';
import 'theme.dart';
import 'widgets.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    return ListenableBuilder(
      listenable: engine,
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
        listenable: engine,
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
              IconButton(tooltip: 'Shuffle what\'s next', icon: const Icon(Icons.shuffle), onPressed: engine.shuffleUpcoming),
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

  @override
  Widget build(BuildContext context) {
    final engine = widget.app.engine!;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final song = engine.current;
        if (song == null) return const _Note('Nothing playing');
        return FutureBuilder<Lyrics?>(
          key: ValueKey(song.id),
          future: widget.app.lyrics!.forSong(song),
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final l = snap.data;
            if (l == null) return const _Note('No lyrics found for this song');
            final at = l.lineAt(engine.position);
            if (at != _shown) {
              _shown = at;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final c = _current.currentContext;
                if (c != null && c.mounted) Scrollable.ensureVisible(c, alignment: 0.4, duration: const Duration(milliseconds: 300));
              });
            }
            // All lines are built (lyrics are short) so the current one can always be scrolled to.
            return ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 64),
              children: [
                for (var i = 0; i < l.lines.length; i++) _line(l, i, at),
                Padding(padding: const EdgeInsets.only(top: 24), child: Text('Lyrics: ${l.source}', style: mutedText(context, size: 12))),
              ],
            );
          },
        );
      },
    );
  }

  Widget _line(Lyrics l, int i, int at) {
    final engine = widget.app.engine!;
    final line = l.lines[i];
    final style = TextStyle(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      height: 1.3,
      color: !l.synced || i == at ? SatsumaColors.foreground : SatsumaColors.muted.withValues(alpha: i < at ? 0.5 : 0.8),
    );
    return InkWell(
      key: i == at ? _current : null,
      onTap: line.at == null ? null : () => engine.seek(line.at!),
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(line.text.isEmpty ? '\u266A' : line.text, style: style)),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Center(child: Text(text, style: mutedText(context, size: 14)));
}
