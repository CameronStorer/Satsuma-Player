import 'dart:convert';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import 'library_pages.dart';
import 'theme.dart';

/// 1.2's saved collections: a Tracks or Albums list with its filters and sort, kept under a
/// name in the sidebar.
class Collection {
  Collection({required this.id, required this.name, required this.type, required this.filters, this.sort, this.asc = true});
  final String id;
  String name;

  /// 'song' (Tracks) or 'album' (Albums).
  final String type;
  Map<String, dynamic> filters;
  String? sort;
  bool asc;

  factory Collection.fromJson(Map<String, dynamic> j) => Collection(
        id: '${j['id']}',
        name: '${j['name']}',
        type: j['type'] == 'album' ? 'album' : 'song',
        filters: (j['filters'] as Map?)?.cast<String, dynamic>() ?? const {},
        sort: j['sort'] as String?,
        asc: j['asc'] != false,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'type': type, 'filters': filters, 'sort': sort, 'asc': asc};

  static List<Collection> all(AppState app) {
    try {
      return [for (final c in jsonDecode(app.get<String>('collections')) as List) Collection.fromJson((c as Map).cast())];
    } catch (_) {
      return [];
    }
  }

  static Future<void> saveAll(AppState app, List<Collection> list) => app.set('collections', jsonEncode([for (final c in list) c.toJson()]));

  static Collection? byId(AppState app, String id) {
    for (final c in all(app)) {
      if (c.id == id) return c;
    }
    return null;
  }
}

extension ListFiltersJson on ListFilters {
  Map<String, dynamic> toJson() => {
        'favorited': ?favorited,
        'rated': ?rated,
        'compilation': ?compilation,
        if (recent) 'recent': true,
        if (artists.isNotEmpty) 'artists': [...artists],
        if (genres.isNotEmpty) 'genres': [...genres],
      };

  void load(Map<String, dynamic> j) {
    favorited = j['favorited'] as bool?;
    rated = j['rated'] as bool?;
    compilation = j['compilation'] as bool?;
    recent = j['recent'] == true;
    artists = {for (final a in (j['artists'] as List? ?? const [])) '$a'};
    genres = {for (final g in (j['genres'] as List? ?? const [])) '$g'};
  }
}

/// "Save as collection": a new name, or override one of the same kind (1.2's popover).
Future<void> saveAsCollection(BuildContext context, AppState app, String type, ListFilters filters, String sort, bool asc) async {
  final name = TextEditingController();
  final same = Collection.all(app).where((c) => c.type == type).toList();
  final picked = await showDialog<Object>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Save as collection'),
      content: SizedBox(
        width: 320,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: name,
            autofocus: true,
            maxLength: 128,
            decoration: const InputDecoration(labelText: 'Name'),
            onSubmitted: (v) => Navigator.pop(c, v),
          ),
          if (same.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('Override existing', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            const SizedBox(height: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView(shrinkWrap: true, children: [
                for (final col in same)
                  ListTile(dense: true, title: Text(col.name), trailing: const Icon(LucideIcons.save, size: 14), onTap: () => Navigator.pop(c, col)),
              ]),
            ),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, name.text), child: const Text('Save')),
      ],
    ),
  );
  final list = Collection.all(app);
  if (picked is Collection) {
    final c = list.firstWhere((x) => x.id == picked.id);
    c
      ..filters = filters.toJson()
      ..sort = sort
      ..asc = asc;
  } else if (picked is String && picked.trim().isNotEmpty) {
    list.add(Collection(
      id: DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      name: picked.trim(),
      type: type,
      filters: filters.toJson(),
      sort: sort,
      asc: asc,
    ));
  } else {
    return;
  }
  await Collection.saveAll(app, list);
  app.onMessage?.call(picked is Collection ? 'Collection ${picked.name} updated' : 'Collection ${(picked as String).trim()} saved');
}

/// The sidebar's Collections rows: open, rename, delete.
Future<void> renameCollection(BuildContext context, AppState app, Collection c) async {
  final name = TextEditingController(text: c.name);
  final v = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Rename'),
      content: TextField(controller: name, autofocus: true, maxLength: 128, onSubmitted: (v) => Navigator.pop(d, v)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, name.text), child: const Text('Save')),
      ],
    ),
  );
  if (v == null || v.trim().isEmpty) return;
  final list = Collection.all(app);
  list.firstWhere((x) => x.id == c.id).name = v.trim();
  await Collection.saveAll(app, list);
}

Future<void> deleteCollection(AppState app, Collection c) => Collection.saveAll(app, Collection.all(app)..removeWhere((x) => x.id == c.id));

/// The full-width button at the bottom of the filter panel.
class SaveCollectionButton extends StatelessWidget {
  const SaveCollectionButton({super.key, required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        child: Material(
          color: const Color(0xFF141414),
          borderRadius: BorderRadius.circular(3),
          child: InkWell(
            borderRadius: BorderRadius.circular(3),
            onTap: onTap,
            child: const SizedBox(
              height: 36,
              child: Center(child: Text('Save as collection', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: SatsumaColors.foreground))),
            ),
          ),
        ),
      );
}
