import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'nav.dart';
import 'screens.dart';
import 'shell.dart' show section;
import 'theme.dart';
import 'widgets.dart';

typedef _Entry = ({IconData? icon, Widget? image, String title, String? subtitle, VoidCallback run});

/// 1.2's command palette (Ctrl+K): go to pages and run commands, or search the library as you
/// type. Up/Down picks, Enter runs.
Future<void> showCommandPalette(BuildContext context, AppState app, AppNav nav) => showDialog<void>(
      context: context,
      barrierColor: const Color(0x99000000),
      builder: (c) => Align(
        alignment: const Alignment(0, -0.6),
        child: Material(
          color: const Color(0xFF141414),
          borderRadius: BorderRadius.circular(5),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(width: 600, height: 460, child: _Palette(app: app, nav: nav)),
        ),
      ),
    );

class _Palette extends StatefulWidget {
  const _Palette({required this.app, required this.nav});
  final AppState app;
  final AppNav nav;

  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  String _query = '';
  ({List<Album> albums, List<Song> songs})? _results;
  Timer? _debounce;
  int _selected = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _changed(String q) {
    setState(() {
      _query = q;
      _selected = 0;
    });
    _debounce?.cancel();
    if (q.trim().length < 2) {
      setState(() => _results = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () async {
      final r = await widget.app.subsonic!.search(q.trim()).catchError((_) => (albums: <Album>[], songs: <Song>[]));
      if (mounted && q == _query) setState(() => _results = r);
    });
  }

  List<(String, List<_Entry>)> _groups() {
    final app = widget.app, nav = widget.nav;
    void go(String id) => nav.root(section(app, id));
    final commands = <_Entry>[
      for (final (id, label, icon) in const [
        ('home', 'Go to Home', LucideIcons.house),
        ('tracks', 'Go to Tracks', LucideIcons.music2),
        ('albums', 'Go to Albums', LucideIcons.disc3),
        ('playlists', 'Go to Playlists', LucideIcons.listMusic),
        ('favorites', 'Go to Favorites', LucideIcons.heart),
        ('artists', 'Go to Artists', LucideIcons.micVocal),
        ('genres', 'Go to Genres', LucideIcons.flag),
        ('folders', 'Go to Folders', LucideIcons.folder),
        ('youtube', 'Go to YouTube', LucideIcons.tvMinimalPlay),
        ('soundcloud', 'Go to SoundCloud', LucideIcons.cloud),
        ('downloads', 'Go to Downloads', LucideIcons.download),
        ('settings', 'Go to Settings', LucideIcons.settings2),
      ])
        (icon: icon, image: null, title: label, subtitle: null, run: () => go(id)),
      (icon: LucideIcons.listPlus, image: null, title: 'Create playlist', subtitle: null, run: () => createPlaylistDialog(context, app)),
      (icon: LucideIcons.shuffle, image: null, title: 'Play random songs', subtitle: null, run: () async => app.engine!.setQueue(await app.subsonic!.random(size: 50), 0)),
      (
        icon: LucideIcons.eyeOff,
        image: null,
        title: app.privateMode ? 'Turn off private mode' : 'Turn on private mode',
        subtitle: null,
        run: () => app.setPrivateMode(!app.privateMode),
      ),
    ];
    final q = _query.toLowerCase().trim();
    final r = _results;
    return [
      if (r != null && r.albums.isNotEmpty)
        (
          'Albums',
          [
            for (final a in r.albums.take(5))
              (icon: null, image: Cover(app, a.coverArt, size: 36, radius: 4), title: a.name, subtitle: a.artist, run: () => nav.open(albumEntry(app, a))),
          ],
        ),
      if (r != null && r.songs.isNotEmpty)
        (
          'Songs',
          [
            for (final s in r.songs.take(8))
              (icon: null, image: Cover(app, s.coverArt, size: 36, radius: 4), title: s.title, subtitle: s.artist, run: () => app.engine!.setQueue([s], 0)),
          ],
        ),
      ('Commands', [for (final c in commands) if (q.isEmpty || c.title.toLowerCase().contains(q)) c]),
    ].where((g) => g.$2.isNotEmpty).toList();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups();
    final flat = [for (final g in groups) ...g.$2];
    void run(_Entry e) {
      Navigator.pop(context);
      e.run();
    }

    var n = 0;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => setState(() => _selected = (_selected + 1).clamp(0, flat.length - 1)),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => setState(() => _selected = (_selected - 1).clamp(0, flat.length - 1)),
      },
      child: Column(children: [
        TextField(
          autofocus: true,
          onChanged: _changed,
          onSubmitted: (_) {
            if (flat.isNotEmpty) run(flat[_selected.clamp(0, flat.length - 1)]);
          },
          style: const TextStyle(fontSize: 15),
          decoration: const InputDecoration(
            hintText: 'Search or run a command...',
            filled: false,
            prefixIcon: Icon(LucideIcons.search, size: 16, color: SatsumaColors.muted),
            contentPadding: EdgeInsets.symmetric(vertical: 16),
            border: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF2A2A2A))),
            enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF2A2A2A))),
            focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF2A2A2A))),
          ),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(vertical: 6), children: [
            for (final (title, entries) in groups) ...[
              Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 4), child: Text(title.toUpperCase(), style: mutedText(context, size: 11).copyWith(fontWeight: FontWeight.w600))),
              for (final e in entries)
                (() {
                  final i = n++;
                  return InkWell(
                    onTap: () => run(e),
                    child: Container(
                      color: i == _selected ? const Color(0xFF242424) : null,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: Row(children: [
                        SizedBox(width: 36, height: 36, child: e.image ?? Icon(e.icon, size: 16)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
                            if (e.subtitle != null) Text(e.subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: mutedText(context, size: 12)),
                          ]),
                        ),
                      ]),
                    ),
                  );
                })(),
            ],
          ]),
        ),
      ]),
    );
  }
}
