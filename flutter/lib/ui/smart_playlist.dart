import 'package:file_picker/file_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import '../core/navidrome.dart';
import 'screens.dart';
import 'theme.dart';

/// Asks for the Navidrome password (when the keychain has none, or it stopped working).
/// False when the user cancels.
Future<bool> navidromeSignInDialog(BuildContext context, AppState app) async {
  final password = TextEditingController();
  var failed = false;
  return await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, set) {
            Future<void> go() async {
              final ok = await app.navidromeSignIn(password.text);
              if (ok && c.mounted) Navigator.pop(c, true);
              if (!ok) set(() => failed = true);
            }

            return AlertDialog(
              title: const Text('Sign in to Navidrome'),
              content: SizedBox(
                width: 360,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('This needs your Navidrome password (for ${app.subsonic!.user}). It is kept in this device\'s secure storage.',
                      style: TextStyle(color: SatsumaColors.muted, fontSize: 13)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: password,
                    autofocus: true,
                    obscureText: true,
                    decoration: InputDecoration(labelText: 'Password', errorText: failed ? 'Navidrome did not accept that password' : null),
                    onSubmitted: (_) => go(),
                  ),
                ]),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                FilledButton(onPressed: go, child: const Text('Sign in')),
              ],
            );
          },
        ),
      ) ==
      true;
}

/// Runs a Navidrome API call, asking for a sign-in first (or again, when the session ran out),
/// and shows a failure as a message. Returns false when it did not happen.
Future<bool> withNavidrome(BuildContext context, AppState app, Future<void> Function(NavidromeApi nd) run) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      await run(app.navidrome!);
      return true;
    } on NeedsSignIn {
      if (attempt == 1 || !context.mounted || !await navidromeSignInDialog(context, app)) return false;
    } catch (e) {
      app.onMessage?.call('$e'.replaceFirst('Exception: ', ''));
      return false;
    }
  }
  return false;
}

/// 1.2's smart playlist editor: name, a rule group (match all/any, nested groups), sort and limit.
/// Creates a new smart playlist, or saves new rules on [edit].
Future<void> smartPlaylistDialog(BuildContext context, AppState app, {String name = '', Playlist? edit}) async {
  var root = SmartGroup(rules: [SmartRule(field: 'rating', op: 'gt', value: '2')]);
  var sort = 'dateadded', desc = false;
  final limit = TextEditingController();
  final nameCtl = TextEditingController(text: edit?.name ?? name);
  if (edit != null) {
    Map<String, dynamic>? rules;
    if (!await withNavidrome(context, app, (nd) async => rules = (await nd.playlist(edit.id))['rules'] as Map<String, dynamic>?)) return;
    if (rules != null) {
      root = SmartGroup.fromJson(rules!);
      final s = '${rules!['sort'] ?? 'dateadded'}';
      desc = s.startsWith('-') || rules!['order'] == 'desc';
      sort = s.replaceFirst(RegExp(r'^[+-]'), '').split(',').first.toLowerCase();
      if (rules!['limit'] != null) limit.text = '${rules!['limit']}';
    }
  }
  final playlists = await loadPlaylists(app).catchError((_) => <Playlist>[]);
  if (!context.mounted) return;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(edit == null ? 'Create smart playlist' : 'Edit rules'),
        content: SizedBox(
          width: 760,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextField(controller: nameCtl, autofocus: edit == null && name.isEmpty, decoration: const InputDecoration(labelText: 'Name')),
              const SizedBox(height: 16),
              const Text('Query Editor', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              _GroupEditor(group: root, level: 0, playlists: playlists, onChanged: () => set(() {})),
              const SizedBox(height: 16),
              Row(children: [
                SizedBox(
                  width: 200,
                  child: _Drop<String>(
                    label: 'Sort by',
                    value: smartSorts.any((s) => s.$1 == sort) ? sort : 'dateadded',
                    items: [for (final s in smartSorts) (s.$1, s.$2)],
                    onChanged: (v) => set(() => sort = v),
                  ),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 160,
                  child: _Drop<bool>(label: 'Order', value: desc, items: const [(false, 'Ascending'), (true, 'Descending')], onChanged: (v) => set(() => desc = v)),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 140,
                  child: TextField(controller: limit, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Limit', hintText: 'No limit')),
                ),
              ]),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(edit == null ? 'Create' : 'Save')),
        ],
      ),
    ),
  );
  if (ok != true || nameCtl.text.trim().isEmpty || !context.mounted) return;
  final rules = {
    ...root.toJson(),
    'sort': sort,
    'order': desc ? 'desc' : 'asc',
    if (int.tryParse(limit.text.trim()) case final n? when n > 0) 'limit': n,
  };
  final done = await withNavidrome(context, app, (nd) async {
    if (edit == null) {
      await nd.createSmartPlaylist(nameCtl.text.trim(), rules);
    } else {
      await nd.updateSmartPlaylist(edit.id, nameCtl.text.trim(), rules);
    }
  });
  if (done) app.libraryChanged();
}

class _Drop<T> extends StatelessWidget {
  const _Drop({required this.value, required this.items, required this.onChanged, this.label});
  final T value;
  final List<(T, String)> items;
  final ValueChanged<T> onChanged;
  final String? label;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        isDense: true,
        decoration: InputDecoration(labelText: label, isDense: true),
        items: [for (final (v, l) in items) DropdownMenuItem(value: v, child: Text(l, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)))],
        onChanged: (v) => v == null ? null : onChanged(v),
      );
}

/// One rule group: Match all/any, add rule, a menu for groups, then its rules and groups.
class _GroupEditor extends StatelessWidget {
  const _GroupEditor({required this.group, required this.level, required this.playlists, required this.onChanged, this.onRemove});
  final SmartGroup group;
  final int level;
  final List<Playlist> playlists;
  final VoidCallback onChanged;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    void change(VoidCallback f) {
      f();
      onChanged();
    }

    return Container(
      margin: EdgeInsets.only(left: level > 0 ? 20 : 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(border: Border.all(color: SatsumaColors.border), borderRadius: BorderRadius.circular(6)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          SizedBox(
            width: 170,
            child: _Drop<bool>(value: group.any, items: const [(false, 'Match all'), (true, 'Match any')], onChanged: (v) => change(() => group.any = v)),
          ),
          IconButton(tooltip: 'Add rule', iconSize: 18, icon: const Icon(LucideIcons.plus), onPressed: () => change(() => group.rules.add(SmartRule()))),
          PopupMenuButton<String>(
            tooltip: 'More',
            icon: const Icon(LucideIcons.ellipsisVertical, size: 18),
            onSelected: (v) => change(() {
              if (v == 'group') group.groups.add(SmartGroup(any: !group.any, rules: [SmartRule()]));
              if (v == 'remove') onRemove?.call();
              if (v == 'clear') {
                group.rules.clear();
                group.groups.clear();
              }
            }),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'group', height: 36, child: Text('Add rule group')),
              if (onRemove != null) const PopupMenuItem(value: 'remove', height: 36, child: Text('Remove rule group')),
              if (onRemove == null) const PopupMenuItem(value: 'clear', height: 36, child: Text('Clear filters')),
            ],
          ),
        ]),
        for (final r in group.rules)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _RuleEditor(key: ObjectKey(r), rule: r, playlists: playlists, onChanged: onChanged, onRemove: () => change(() => group.rules.remove(r))),
          ),
        for (final g in group.groups)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _GroupEditor(group: g, level: level + 1, playlists: playlists, onChanged: onChanged, onRemove: () => group.groups.remove(g)),
          ),
      ]),
    );
  }
}

class _RuleEditor extends StatefulWidget {
  const _RuleEditor({super.key, required this.rule, required this.playlists, required this.onChanged, required this.onRemove});
  final SmartRule rule;
  final List<Playlist> playlists;
  final VoidCallback onChanged, onRemove;

  @override
  State<_RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<_RuleEditor> {
  late final _value = TextEditingController(text: widget.rule.value);
  late final _value2 = TextEditingController(text: widget.rule.value2);

  @override
  Widget build(BuildContext context) {
    final r = widget.rule;
    final kind = ruleField(r.field).kind;
    final ops = ruleOperators[kind]!;
    if (!ops.any((o) => o.$1 == r.op)) r.op = ops.first.$1;
    Widget text(TextEditingController c, ValueChanged<String> on, {String? hint}) => TextField(
          controller: c,
          style: const TextStyle(fontSize: 14),
          keyboardType: kind == 'number' || r.op.contains('InTheLast') || r.op == 'inTheLast' ? TextInputType.number : null,
          decoration: InputDecoration(isDense: true, hintText: hint ?? (kind == 'date' && !r.op.contains('Last') ? 'YYYY-MM-DD' : null)),
          onChanged: on,
        );
    final Widget value = switch (kind) {
      'bool' => _Drop<String>(value: r.value == 'false' ? 'false' : 'true', items: const [('true', 'true'), ('false', 'false')], onChanged: (v) => setState(() => r.value = v)),
      'playlist' => _Drop<String>(
          value: widget.playlists.any((p) => p.id == r.value) ? r.value : (widget.playlists.isEmpty ? '' : widget.playlists.first.id),
          items: [for (final p in widget.playlists) (p.id, p.name), if (widget.playlists.isEmpty) ('', 'No playlists')],
          onChanged: (v) => setState(() => r.value = v),
        ),
      _ when r.op == 'inTheRange' => Row(children: [
          Expanded(child: text(_value, (v) => r.value = v, hint: 'From')),
          const SizedBox(width: 8),
          Expanded(child: text(_value2, (v) => r.value2 = v, hint: 'To')),
        ]),
      _ => text(_value, (v) => r.value = v, hint: r.field == 'rating' ? '0 - 5' : null),
    };
    if (kind == 'playlist' && r.value.isEmpty && widget.playlists.isNotEmpty) r.value = widget.playlists.first.id;
    return Row(children: [
      SizedBox(
        width: 200,
        child: _Drop<String>(
          value: r.field,
          items: [for (final f in ruleFields) (f.id, f.label), if (!ruleFields.any((f) => f.id == r.field)) (r.field, r.field)],
          onChanged: (v) => setState(() {
            if (ruleField(v).kind != kind) {
              r.value = _value.text = '';
              r.value2 = _value2.text = '';
            }
            r.field = v;
          }),
        ),
      ),
      const SizedBox(width: 8),
      SizedBox(width: 190, child: _Drop<String>(value: r.op, items: ops, onChanged: (v) => setState(() => r.op = v))),
      const SizedBox(width: 8),
      Expanded(child: value),
      IconButton(tooltip: 'Remove rule', iconSize: 16, icon: const Icon(LucideIcons.x), onPressed: widget.onRemove),
    ]);
  }
}

/// Navidrome 0.61+: pick an image file and make it the playlist's cover.
Future<void> uploadPlaylistImage(BuildContext context, AppState app, Playlist p) async {
  final files = await FilePicker.pickFiles(type: FileType.image, dialogTitle: 'Playlist cover');
  if (files.isEmpty || !context.mounted) return;
  final bytes = await files.first.readAsBytes();
  if (bytes.length > 10 << 20) {
    app.onMessage?.call('That image is over 10 MB');
    return;
  }
  if (!context.mounted) return;
  if (await withNavidrome(context, app, (nd) => nd.uploadPlaylistImage(p.id, bytes))) {
    if (p.cover != null) {
      p.cover = null; // show the uploaded image, not the generated cover
      await app.savePlaylistPref(p);
    }
    app.libraryChanged();
  }
}

Future<void> removePlaylistImage(BuildContext context, AppState app, Playlist p) async {
  if (await withNavidrome(context, app, (nd) => nd.deletePlaylistImage(p.id))) app.libraryChanged();
}

/// Deletes songs' files from the server (Navidrome admins), after asking.
Future<void> deleteSongsFromServer(BuildContext context, AppState app, List<Song> songs) async {
  final what = songs.length == 1 ? '"${songs.first.title}" by ${songs.first.artist}' : '${songs.length} songs';
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Delete from server'),
      content: Text('Delete $what from the server? The ${songs.length == 1 ? 'file is' : 'files are'} removed from your music folder for good.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
        FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC62828)), onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  List<String> deleted = const [];
  if (!await withNavidrome(context, app, (nd) async => deleted = await app.hub!.deleteSongs([for (final s in songs) s.id], await nd.session()))) return;
  final engine = app.engine!;
  for (final id in deleted) {
    final i = engine.queue.indexWhere((s) => s.id == id);
    if (i >= 0 && i != engine.index) await engine.removeAt(i);
  }
  app.onMessage?.call(deleted.length == songs.length
      ? 'Deleted ${deleted.length == 1 ? songs.first.title : '${deleted.length} songs'}'
      : 'Deleted ${deleted.length} of ${songs.length}. The Satsuma server could not find the other files: it needs to see your music folder (set NAVIDROME_MUSIC_FOLDER if its path differs from Navidrome\'s).');
  app.libraryChanged();
}
