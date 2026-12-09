import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';

/// Internet radio stations from the server (the 1.2 Android Radio tab, now on both apps): tap to
/// play; add, edit and delete them (Navidrome lets admins do that).
class RadioScreen extends StatefulWidget {
  const RadioScreen({super.key, required this.app});
  final AppState app;
  @override
  State<RadioScreen> createState() => _RadioScreenState();
}

class _RadioScreenState extends State<RadioScreen> {
  late Future<List<RadioStation>> _stations = widget.app.subsonic!.radioStations();

  void _reload() => setState(() => _stations = widget.app.subsonic!.radioStations());

  Future<void> _edit([RadioStation? r]) async {
    final name = TextEditingController(text: r?.name);
    final url = TextEditingController(text: r?.streamUrl);
    final home = TextEditingController(text: r?.homePageUrl);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(r == null ? 'Add radio station' : 'Edit radio station'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, decoration: const InputDecoration(labelText: 'Name')),
          TextField(controller: url, decoration: const InputDecoration(labelText: 'Stream URL', hintText: 'https://...')),
          TextField(controller: home, decoration: const InputDecoration(labelText: 'Home page (optional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save')),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty || url.text.trim().isEmpty) return;
    try {
      await widget.app.subsonic!.saveRadioStation(id: r?.id, name: name.text.trim(), streamUrl: url.text.trim(), homePageUrl: home.text.trim());
      _reload();
    } catch (_) {
      widget.app.onMessage?.call('Could not save the station (only admins can change stations)');
    }
  }

  Future<void> _delete(RadioStation r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete radio station'),
        content: Text('Delete "${r.name}"?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.app.subsonic!.deleteRadioStation(r.id);
      _reload();
    } catch (_) {
      widget.app.onMessage?.call('Could not delete the station (only admins can change stations)');
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.app.engine!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Row(children: [
          const Expanded(child: Text('Radio', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600))),
          IconButton(icon: const Icon(Icons.add), tooltip: 'Add station', onPressed: _edit),
          IconButton(icon: const Icon(Icons.refresh), tooltip: 'Refresh', onPressed: _reload),
        ]),
      ),
      Expanded(
        child: FutureBuilder<List<RadioStation>>(
          future: _stations,
          builder: (context, snap) {
            if (snap.hasError) return const Center(child: Text('Could not load radio stations'));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final list = snap.data!;
            if (list.isEmpty) {
              return Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.radio, size: 48),
                  const SizedBox(height: 8),
                  const Text('No radio stations yet'),
                  TextButton(onPressed: _edit, child: const Text('Add one')),
                ]),
              );
            }
            return ListenableBuilder(
              listenable: engine,
              builder: (context, _) => ListView.builder(
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final r = list[i];
                  final playing = engine.current?.id == r.song.id;
                  return ListTile(
                    leading: CircleAvatar(child: Icon(playing && engine.playing ? Icons.graphic_eq : Icons.radio)),
                    title: Text(r.name, style: TextStyle(color: playing ? Theme.of(context).colorScheme.primary : null)),
                    subtitle: Text(r.streamUrl, maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: () => engine.setQueue([r.song], 0),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) => v == 'edit' ? _edit(r) : _delete(r),
                      itemBuilder: (_) => const [PopupMenuItem(value: 'edit', child: Text('Edit')), PopupMenuItem(value: 'delete', child: Text('Delete'))],
                    ),
                  );
                },
              ),
            );
          },
        ),
      ),
    ]);
  }
}

