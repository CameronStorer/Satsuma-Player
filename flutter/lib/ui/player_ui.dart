import 'package:material_ui/material_ui.dart';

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
              IconButton(iconSize: 36, icon: const Icon(Icons.skip_previous), onPressed: engine.previous),
              IconButton.filled(iconSize: 48, icon: Icon(engine.playing ? Icons.pause : Icons.play_arrow), onPressed: engine.toggle),
              IconButton(iconSize: 36, icon: const Icon(Icons.skip_next), onPressed: engine.next),
            ]),
            Row(children: [
              const Padding(padding: EdgeInsets.only(left: 16), child: Icon(Icons.volume_up, size: 18)),
              Expanded(child: Slider(value: engine.volume, max: 100, onChanged: engine.setVolume)),
              const Text('Auto DJ'),
              Switch(value: app.autoDj, onChanged: (v) => app.setAutoDj(v)),
              const SizedBox(width: 8),
            ]),
            const Divider(),
            Expanded(
              child: ListView.builder(
                itemCount: engine.queue.length,
                itemBuilder: (context, i) {
                  final q = engine.queue[i];
                  return ListTile(
                    dense: true,
                    selected: i == engine.index,
                    title: Text(q.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(q.artist, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => engine.jump(i),
                  );
                },
              ),
            ),
          ]);
        },
      ),
    );
  }
}
