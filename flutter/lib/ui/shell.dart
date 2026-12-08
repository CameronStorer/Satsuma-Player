import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

import '../core/app_state.dart';
import 'downloads.dart';
import 'browse_pages.dart';
import 'command_palette.dart';
import 'home.dart';
import 'hotkeys.dart';
import 'settings_page.dart';
import 'library_pages.dart';
import 'nav.dart';
import 'player_ui.dart';
import 'screens.dart';
import 'player_bar.dart';
import 'sidebar.dart';
import 'site_browser.dart';
import 'theme.dart';
import 'track_table.dart' show TrackRow;
import 'widgets.dart';
import 'window_bar.dart';

/// Desktop layout (sidebar, content, player bar, optional queue on the right) on wide windows;
/// the phone layout (bottom navigation and mini player) on narrow ones.
class Shell extends StatefulWidget {
  const Shell({super.key, required this.app});
  final AppState app;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late final AppNav nav = AppNav(section(widget.app, 'home'));
  String? _panel; // 'queue' or 'lyrics' beside the content
  bool _collapsed = false;
  bool _fullScreen = false;

  // 1.2's dragged sidebar widths (left 260-400, right 250-960), saved when the drag ends.
  late double _sidebarW = widget.app.get<int>('sidebarWidth').toDouble();
  late double _queueW = widget.app.get<int>('queueWidth').toDouble();

  void _drag(String key, double w, double min, double max) => setState(() {
        if (key == 'sidebarWidth') {
          _sidebarW = w.clamp(min, max);
        } else {
          _queueW = w.clamp(min, max);
        }
      });

  void _save(String key) => widget.app.set(key, (key == 'sidebarWidth' ? _sidebarW : _queueW).round());

  void _toggle(String p) => setState(() => p == 'fullscreen' ? _fullScreen = !_fullScreen : _panel = _panel == p ? null : p);

  @override
  void dispose() {
    nav.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NavScope(
    nav: nav,
    child: LayoutBuilder(
      builder: (context, box) {
        final content = ListenableBuilder(
          listenable: nav,
          builder: (context, _) => KeyedSubtree(key: GlobalObjectKey(nav.current), child: nav.current.build(context)),
        );
        // Windows, Linux and macOS keep the sidebar at any width (narrow windows get the rail).
        if (!isDesktop && box.maxWidth < 900) return _MobileShell(app: widget.app, nav: nav, content: content);
        final collapsed = _collapsed || box.maxWidth < 800;
        final sidebarW = collapsed ? 80.0 : _sidebarW;
        // Keeps at least 360 px for the page.
        final queueW = _queueW.clamp(250.0, (box.maxWidth - sidebarW - 360).clamp(250.0, 960.0));
        final hotkeys = appHotkeys(widget.app, nav, _toggle, palette: () => showCommandPalette(context, widget.app, nav));
        return Focus(
          autofocus: true,
          // While typing (search, dialogs) only Ctrl+K and Ctrl+F act; the other keys (Space,
          // Shift/Ctrl+arrows) belong to the text field.
          onKeyEvent: (node, event) {
            if (event is KeyUpEvent) return KeyEventResult.ignored;
            final typing = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() != null;
            for (final (_, keys, activator, action) in hotkeys) {
              if (typing && keys != 'Ctrl+K' && keys != 'Ctrl+F') continue;
              if (activator.accepts(event, HardwareKeyboard.instance)) {
                action();
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: Scaffold(
            floatingActionButtonLocation: const _ContinueCardLocation(),
            floatingActionButton: ContinueCard(app: widget.app),
            body: Column(
              children: [
                WindowBar(app: widget.app),
                Expanded(
                  child: _fullScreen
                      ? FullScreenPlayer(app: widget.app, onClose: () => setState(() => _fullScreen = false))
                      : Stack(
                          children: [
                            Row(
                              children: [
                                SizedBox(
                                  width: sidebarW,
                                  child: Sidebar(app: widget.app, nav: nav, collapsed: collapsed, onCollapse: box.maxWidth < 800 ? null : () => setState(() => _collapsed = !_collapsed)),
                                ),
                                const VerticalDivider(width: 1, color: SatsumaColors.surface),
                                Expanded(child: content),
                                if (_panel != null) ...[
                                  const VerticalDivider(width: 1),
                                  SizedBox(width: queueW, child: _panel == 'queue' ? QueuePanel(app: widget.app) : LyricsView(app: widget.app)),
                                ],
                              ],
                            ),
                            if (!collapsed)
                              Positioned(
                                left: sidebarW - 4,
                                top: 0,
                                bottom: 0,
                                child: _ResizeHandle(onDrag: (dx) => _drag('sidebarWidth', _sidebarW + dx, 260, 400), onEnd: () => _save('sidebarWidth')),
                              ),
                            if (_panel != null)
                              Positioned(
                                right: queueW - 4,
                                top: 0,
                                bottom: 0,
                                child: _ResizeHandle(onDrag: (dx) => _drag('queueWidth', _queueW - dx, 250, 960), onEnd: () => _save('queueWidth')),
                              ),
                          ],
                        ),
                ),
                PlayerBar(app: widget.app, panel: _panel, onPanel: _toggle),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// The top-level sections, shared by the sidebar and the phone's bottom bar.
NavEntry section(AppState app, String id) {
  final e = _section(app, id);
  return NavEntry(e.section, e.build, id: e.section);
}

NavEntry _section(AppState app, String id) => switch (id) {
  'playlists' => NavEntry(id, (_) => PlaylistsScreen(app: app)),
  'tracks' => NavEntry(id, (_) => TracksScreen(app: app)),
  'favorites' => NavEntry(id, (_) => FavoritesScreen(app: app)),
  'albums' => NavEntry(id, (_) => AlbumsScreen(app: app)),
  'youtube' => NavEntry(id, (_) => SiteBrowser(key: const ValueKey('youtube'), app: app, home: 'https://www.youtube.com/')),
  'soundcloud' => NavEntry(id, (_) => SiteBrowser(key: const ValueKey('soundcloud'), app: app, home: 'https://soundcloud.com/discover')),
  'downloads' => NavEntry(id, (_) => DownloadsScreen(app: app)),
  'offline' => NavEntry(id, (_) => OfflineScreen(app: app)),
  'settings' => NavEntry(id, (_) => SettingsPage(app: app)),
  'artists' => NavEntry(id, (_) => ArtistsScreen(app: app)),
  'genres' => NavEntry(id, (_) => GenresScreen(app: app)),
  'folders' => NavEntry(id, (_) => FoldersScreen(app: app)),
  _ => NavEntry('home', (_) => HomeScreen(app: app)),
};

/// 1.2's right sidebar: the play queue with its toolbar, and (setting) the lyrics below it.
class QueuePanel extends StatefulWidget {
  const QueuePanel({super.key, required this.app});
  final AppState app;

  @override
  State<QueuePanel> createState() => _QueuePanelState();
}

class _QueuePanelState extends State<QueuePanel> {
  final _scroll = ScrollController();
  String _query = '';
  bool _searching = false;

  AppState get app => widget.app;

  void _goToCurrent() {
    final at = app.engine!.index * 66.0;
    if (_scroll.hasClients) _scroll.animateTo(at.clamp(0, _scroll.position.maxScrollExtent), duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  Future<void> _save() async {
    final e = app.engine!;
    await app.subsonic!.savePlayQueue([for (final s in e.queue) s.id], e.current?.id, e.position);
    app.onMessage?.call('Queue saved to the server');
  }

  Future<void> _restore() async {
    final q = await app.subsonic!.playQueue();
    if (q.songs.isEmpty) return app.onMessage?.call('No saved queue on the server');
    final i = q.songs.indexWhere((s) => s.id == q.current);
    await app.engine!.setQueue(q.songs, i < 0 ? 0 : i, at: q.position, play: false);
  }

  Future<void> _toPlaylist() async {
    final name = TextEditingController(text: 'Queue');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Create playlist from queue'),
        content: TextField(controller: name, autofocus: true, onSubmitted: (_) => Navigator.pop(c, true)),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Create'))],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    await app.subsonic!.createPlaylist(name.text.trim(), [for (final s in app.engine!.queue) s.id]);
    app.libraryChanged();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    Widget tool(IconData icon, String tip, VoidCallback onTap, {bool active = false}) => Tooltip(
          message: tip,
          child: InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: onTap,
            child: SizedBox.square(dimension: 36, child: Icon(icon, size: 16, color: active ? SatsumaColors.primary : SatsumaColors.foreground)),
          ),
        );
    final queue = ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final q = _query.toLowerCase();
        final songs = engine.queue;
        final shown = [for (var i = 0; i < songs.length; i++) if (q.isEmpty || '${songs[i].title} ${songs[i].artist} ${songs[i].album}'.toLowerCase().contains(q)) i];
        // Songs dragged from a table go to the end of the queue.
        return SongDropTarget(
          onDrop: engine.append,
          builder: (context, over) => Container(
            decoration: BoxDecoration(border: Border.all(color: over ? SatsumaColors.primary : Colors.transparent)),
            child: ReorderableListView.builder(
              scrollController: _scroll,
              buildDefaultDragHandles: false,
              itemCount: shown.length,
              onReorderItem: q.isEmpty ? engine.move : (_, _) {},
              itemBuilder: (context, n) {
                final i = shown[n];
                return ReorderableDragStartListener(
                  key: ValueKey('$i-${songs[i].id}'),
                  index: n,
                  enabled: q.isEmpty,
                  child: TrackRow(
                    app: app,
                    songs: songs,
                    index: i,
                    columns: const {'duration', 'favorite'},
                    hPad: 0,
                    songDrag: false,
                    onPlay: () => engine.jump(i),
                    onRemove: i == engine.index ? null : () => engine.removeAt(i),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
    return ColoredBox(
      color: SatsumaColors.backgroundAlt,
      child: ListenableBuilder(
        listenable: app,
        builder: (context, _) => Column(children: [
          SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                tool(LucideIcons.upload, 'Save queue to server', _save),
                tool(LucideIcons.download, 'Restore queue from server', _restore),
                tool(LucideIcons.shuffle, 'Shuffle', engine.shuffleUpcoming),
                tool(LucideIcons.trash2, 'Clear queue', engine.clearUpcoming),
                tool(LucideIcons.cornerDownRight, 'Go to current', _goToCurrent),
                tool(LucideIcons.listPlus, 'Create playlist from queue', _toPlaylist),
                const SizedBox(height: 20, child: VerticalDivider(width: 17)),
                tool(LucideIcons.search, 'Search', () => setState(() {
                      _searching = !_searching;
                      if (!_searching) _query = '';
                    }), active: _searching),
                if (_searching)
                  Expanded(
                    child: TextField(
                      autofocus: true,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(isDense: true, hintText: 'Search the queue', border: InputBorder.none),
                      onChanged: (v) => setState(() => _query = v),
                    ),
                  )
                else
                  const Spacer(),
                MenuAnchor(
                  menuChildren: [
                    CheckboxMenuButton(value: app.get<bool>('sidebarLyrics'), onChanged: (v) => app.set('sidebarLyrics', v == true), child: const Text('Show lyrics', style: TextStyle(fontSize: 13))),
                  ],
                  builder: (context, c, _) => tool(LucideIcons.settings2, 'Queue settings', () => c.isOpen ? c.close() : c.open()),
                ),
              ]),
            ),
          ),
          const Divider(height: 1, color: Color(0x0DFFFFFF)),
          Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              const SizedBox(width: 24, child: Center(child: Text('#', style: TextStyle(fontSize: 13)))),
              const SizedBox(width: 16),
              const Expanded(child: Text('TITLE', style: TextStyle(fontSize: 13))),
              const SizedBox(width: 51, child: Center(child: Icon(LucideIcons.clock, size: 13))),
              const SizedBox(width: 40, child: Center(child: Icon(LucideIcons.heart, size: 13))),
              SizedBox(width: engine.queue.isEmpty ? 0 : 40),
            ]),
          ),
          Expanded(flex: 3, child: queue),
          if (app.get<bool>('sidebarLyrics')) ...[
            const Divider(height: 1, color: Color(0x0DFFFFFF)),
            Expanded(flex: 2, child: LyricsView(app: app)),
          ],
        ]),
      ),
    );
  }
}

/// Phone layout from the Android app: content above a mini player and the bottom bar
/// (Home, Playlists, Tracks, Library).
class _MobileShell extends StatelessWidget {
  const _MobileShell({required this.app, required this.nav, required this.content});
  final AppState app;
  final AppNav nav;
  final Widget content;

  static const _tabs = [
    ('home', 'Home', Icons.home_outlined),
    ('playlists', 'Playlists', Icons.queue_music),
    ('tracks', 'Tracks', Icons.music_note_outlined),
    ('library', 'Library', Icons.library_music_outlined),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: nav,
    builder: (context, _) {
      var selected = _tabs.indexWhere((t) => t.$1 == nav.current.section);
      if (selected < 0) selected = ['favorites', 'albums', 'settings', 'youtube', 'soundcloud', 'downloads', 'offline'].contains(nav.current.section) ? 3 : 0;
      return PopScope(
        canPop: !nav.canBack,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) nav.back();
        },
        child: Scaffold(
          floatingActionButton: ContinueCard(app: app),
          appBar: nav.canBack ? AppBar(leading: BackButton(onPressed: nav.back)) : null,
          body: SafeArea(bottom: false, child: content),
          bottomNavigationBar: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              MiniPlayer(app: app),
              NavigationBar(
                selectedIndex: selected,
                onDestinationSelected: (i) => nav.root(i == 3 ? NavEntry('library', (_) => _LibraryMenu(app: app)) : section(app, _tabs[i].$1)),
                destinations: [for (final t in _tabs) NavigationDestination(icon: Icon(t.$3), label: t.$2)],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _LibraryMenu extends StatelessWidget {
  const _LibraryMenu({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final nav = NavScope.of(context);
    return ListView(
      children: [
        const PageTitle('Library'),
        ListTile(leading: const Icon(RemixIcons.youtube_line), title: const Text('YouTube'), onTap: () => nav.open(section(app, 'youtube'))),
        ListTile(leading: const Icon(RemixIcons.soundcloud_line), title: const Text('SoundCloud'), onTap: () => nav.open(section(app, 'soundcloud'))),
        ListTile(leading: const Icon(Icons.favorite_border), title: const Text('Favorites'), onTap: () => nav.open(section(app, 'favorites'))),
        ListTile(leading: const Icon(Icons.album_outlined), title: const Text('Albums'), onTap: () => nav.open(section(app, 'albums'))),
        ListTile(
          leading: const Icon(Icons.search),
          title: TextField(
            decoration: const InputDecoration(hintText: 'Search'),
            onChanged: (q) => searchAsYouType(nav, app, 'library', q),
          ),
        ),
        ListTile(leading: const Icon(Icons.offline_pin_outlined), title: const Text('Offline'), onTap: () => nav.open(section(app, 'offline'))),
        ListTile(leading: const Icon(Icons.download_outlined), title: const Text('Downloads'), onTap: () => nav.open(section(app, 'downloads'))),
        ListTile(leading: const Icon(Icons.settings_outlined), title: const Text('Settings'), onTap: () => nav.open(section(app, 'settings'))),
      ],
    );
  }
}

/// The continue card sits bottom right, just above the 90 px player bar (1.2: right 1.5rem, bottom 7rem).
class _ContinueCardLocation extends FloatingActionButtonLocation {
  const _ContinueCardLocation();
  @override
  Offset getOffset(ScaffoldPrelayoutGeometry g) => Offset(g.scaffoldSize.width - g.floatingActionButtonSize.width - 24, g.scaffoldSize.height - g.floatingActionButtonSize.height - 112);
}

/// 1.2's ResizeHandle: a 1 px line with a wider grab area that turns the cursor into a column resizer.
class _ResizeHandle extends StatefulWidget {
  const _ResizeHandle({required this.onDrag, required this.onEnd});
  final void Function(double dx) onDrag;
  final VoidCallback onEnd;
  @override
  State<_ResizeHandle> createState() => _ResizeHandleState();
}

class _ResizeHandleState extends State<_ResizeHandle> {
  bool _active = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _active = true),
        onExit: (_) => setState(() => _active = false),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: (d) => widget.onDrag(d.delta.dx),
          onHorizontalDragEnd: (_) => widget.onEnd(),
          child: SizedBox(
            width: 9,
            child: Center(child: Container(width: _active ? 3 : 1, color: _active ? Theme.of(context).colorScheme.primary : Colors.transparent)),
          ),
        ),
      );
}
