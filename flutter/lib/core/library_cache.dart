import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'models.dart';

/// The big library lists (all tracks, all albums) saved on disk, so the first visit after a
/// restart shows them at once while the server's copy loads (the old Android app did the same).
class LibraryCache {
  LibraryCache(this.dir);
  final String dir;

  File _file(String key) => File('$dir/library_cache/${key.hashCode.toUnsigned(32).toRadixString(16)}.json');

  /// The saved list, or null when there is none (or it can't be read).
  Future<List<Object>?> read(String key, {required bool albums}) async {
    final f = _file(key);
    if (dir.isEmpty || !f.existsSync()) return null;
    try {
      final (items, explicit) = await Isolate.run(() {
        final j = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
        if (j['key'] != key) return (<Object>[], <String>[]);
        final maps = (j['items'] as List).cast<Map<String, dynamic>>();
        final explicit = [for (final m in maps) if (m['explicitStatus'] == 'explicit' && m['coverArt'] is String) m['coverArt'] as String];
        return (<Object>[for (final m in maps) albums ? Album.fromJson(m) : Song.fromJson(m)], explicit);
      });
      explicitCovers.addAll(explicit);
      return items.isEmpty ? null : items;
    } catch (_) {
      return null;
    }
  }

  Future<void> save(String key, List<Object> items) async {
    if (dir.isEmpty) return;
    final f = _file(key);
    final maps = [
      for (final i in items)
        if (i is Song) {...i.toJson(), if (explicitCovers.contains(i.coverArt)) 'explicitStatus': 'explicit'}
        else if (i is Album) {...i.toJson(), if (explicitCovers.contains(i.coverArt)) 'explicitStatus': 'explicit'},
    ];
    try {
      await Isolate.run(() {
        f.parent.createSync(recursive: true);
        final tmp = File('${f.path}.tmp')..writeAsStringSync(jsonEncode({'key': key, 'items': maps}));
        tmp.renameSync(f.path);
      });
    } catch (_) {
      // Only a speed-up: the list loads from the server next time.
    }
  }
}
