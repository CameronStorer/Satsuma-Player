import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import 'theme.dart';

/// 1.2's sortable item settings (Home page, Album artist page, Artist release type and Player
/// item configuration): a comma list of ids in order, "-id" for a hidden one.
///
/// Returns every id of [all] in the saved order; ids the setting doesn't know yet come last.
List<(String id, bool shown)> itemOrder(AppState app, String key, Iterable<String> all) {
  final known = all.toSet();
  final out = <(String, bool)>[];
  for (final raw in app.get<String>(key).split(',')) {
    final hidden = raw.startsWith('-');
    final id = hidden ? raw.substring(1) : raw;
    if (known.remove(id)) out.add((id, !hidden));
  }
  return [...out, for (final id in known) (id, true)];
}

/// The ids to show, in order.
List<String> shownItems(AppState app, String key, Iterable<String> all) => [for (final (id, on) in itemOrder(app, key, all)) if (on) id];

/// The Edit dialog: drag to reorder, tick to show.
Future<void> editItemOrder(BuildContext context, AppState app, String key, String title, Map<String, String> labels) async {
  var items = itemOrder(app, key, labels.keys);
  final saved = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (context, set) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 380,
          height: (items.length * 48.0).clamp(96, 480),
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            itemCount: items.length,
            onReorderItem: (from, to) => set(() => items.insert(to, items.removeAt(from))),
            itemBuilder: (context, i) {
              final (id, on) = items[i];
              return SizedBox(
                key: ValueKey(id),
                height: 48,
                child: Row(children: [
                  ReorderableDragStartListener(
                    index: i,
                    child: MouseRegion(cursor: SystemMouseCursors.grab, child: Padding(padding: const EdgeInsets.all(8), child: Icon(LucideIcons.gripVertical, size: 16, color: SatsumaColors.muted))),
                  ),
                  Checkbox(value: on, onChanged: (v) => set(() => items[i] = (id, v ?? true))),
                  Expanded(child: Text(labels[id] ?? id, style: TextStyle(fontSize: 14, color: on ? SatsumaColors.foreground : SatsumaColors.muted))),
                ]),
              );
            },
          ),
        ),
        actions: [
          TextButton(onPressed: () => set(() => items = [for (final id in labels.keys) (id, true)]), child: const Text('Reset')),
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
        ],
      ),
    ),
  );
  if (saved == true) app.set(key, [for (final (id, on) in items) on ? id : '-$id'].join(','));
}
