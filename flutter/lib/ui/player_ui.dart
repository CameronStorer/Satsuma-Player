import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show PlaylistMode;

import '../core/app_state.dart';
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
            ListTile(
              dense: true,
              title: Text('Queue (${engine.queue.length})'),
              trailing: TextButton(onPressed: engine.clearUpcoming, child: const Text('Clear upcoming')),
            ),
            Expanded(child: QueueList(app: app)),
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
