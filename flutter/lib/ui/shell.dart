import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import 'collections.dart';
import 'downloads.dart';
import 'browse_pages.dart';
import 'command_palette.dart';
import 'home.dart';
import 'hotkeys.dart';
import 'settings_page.dart';
import 'library_pages.dart';
import 'nav.dart';
import 'phone/phone_shell.dart';
import 'player_ui.dart';
import 'screens.dart';
import 'player_bar.dart';
import 'radio.dart';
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

  // 1.2's "Fullscreen player auto-open timeout": no input for that long while playing.
  Timer? _idle;
  void _active([Object? _]) {
    _idle?.cancel();
    final m = widget.app.get<int>('fullscreenAfter');
    if (m <= 0 || _fullScreen) return;
    _idle = Timer(Duration(minutes: m), () {
      if (mounted && (widget.app.engine?.playing ?? false) && !_fullScreen) setState(() => _fullScreen = true);
    });
  }

  @override
  void initState() {
    super.initState();
    _active();
    widget.app.engine?.addListener(_onEngine);
  }

  /// 1.2's "Confirm queue changes" dialog.
  Future<bool> _confirmReplace() async {
    if (!widget.app.get<bool>('confirmQueue') || !mounted) return true;
    var again = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Discard the current queue?'),
        content: StatefulBuilder(
          builder: (context, set) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('This will remove all items from the current queue.'),
            const SizedBox(height: 12),
            CheckboxListTile(
              value: again,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Do not show this again', style: TextStyle(fontSize: 14)),
              onChanged: (v) => set(() => again = v ?? false),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (ok == true && again) widget.app.set('confirmQueue', false);
    return ok == true;
  }

  bool _wasPlaying = false;
  void _onEngine() {
    final p = widget.app.engine?.playing ?? false;
    if (p && !_wasPlaying) _active(); // the clock starts when playback does
    _wasPlaying = p;
  }

  void _toggle(String p) => setState(() => p == 'fullscreen' ? _fullScreen = !_fullScreen : _panel = _panel == p ? null : p);

  @override
  void dispose() {
    _idle?.cancel();
    widget.app.engine?.removeListener(_onEngine);
    nav.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The engine can be new since the last build (signed in again).
    if (!phoneUi) widget.app.engine?.confirmReplace = _confirmReplace;
    return _build(context);
  }

  Widget _build(BuildContext context) => NavScope(
    nav: nav,
    child: LayoutBuilder(
      builder: (context, box) {
        final content = ListenableBuilder(
          listenable: nav,
          // Pages fade in, like 1.2's page animation.
          builder: (context, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            switchInCurve: Curves.easeOut,
            layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
            child: KeyedSubtree(key: GlobalObjectKey(nav.current), child: nav.current.build(context)),
          ),
        );
        // Windows, Linux and macOS keep the sidebar at any width (narrow windows get the rail); phones
        // get the 1.2 Android layout.
        if (phoneUi && box.maxWidth < 900) return PhoneShell(app: widget.app, nav: nav, content: content);
        final collapsed = _collapsed || box.maxWidth < 800;
        final sidebarW = collapsed ? 80.0 : _sidebarW;
        // Keeps at least 360 px for the page.
        final queueW = _queueW.clamp(250.0, (box.maxWidth - sidebarW - 360).clamp(250.0, 960.0));
        final drawer = widget.app.get<String>('sideQueueType') == 'sideDrawerQueue';
        final vertical = widget.app.get<String>('sideQueueLayout') == 'vertical';
        Widget panel() => _panel == 'queue' ? QueuePanel(app: widget.app) : LyricsView(app: widget.app);
        final hotkeys = appHotkeys(widget.app, nav, _toggle, palette: () => showCommandPalette(context, widget.app, nav));
        syncGlobalHotkeys(widget.app, hotkeys);
        return Listener(
          onPointerDown: _active,
          onPointerHover: _active,
          onPointerSignal: _active,
          child: Focus(
          autofocus: true,
          // While typing (search, dialogs) only Ctrl+K and Ctrl+F act; the other keys (Space,
          // Shift/Ctrl+arrows) belong to the text field.
          onKeyEvent: (node, event) {
            _active();
            if (event is KeyUpEvent) return KeyEventResult.ignored;
            final typing = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() != null;
            for (final (label, _, activator, action) in hotkeys) {
              if (activator == null || registeredGlobalHotkeys.contains(label) || (typing && label != 'Command palette' && label != 'In-page search')) continue;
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
                                  child: Sidebar(app: widget.app, nav: nav, collapsed: collapsed, onFullScreen: () => _toggle('fullscreen'), onCollapse: box.maxWidth < 800 ? null : () => setState(() => _collapsed = !_collapsed)),
                                ),
                                VerticalDivider(width: 1, color: SatsumaColors.surface),
                                // 1.2's Side play queue layout: Vertical puts the panel under the page.
                                if (_panel != null && !drawer && vertical)
                                  Expanded(
                                    child: Column(children: [
                                      Expanded(child: content),
                                      Divider(height: 1, color: SatsumaColors.divider),
                                      SizedBox(height: 320, child: panel()),
                                    ]),
                                  )
                                else
                                  Expanded(child: content),
                                if (_panel != null && !drawer && !vertical) ...[
                                  const VerticalDivider(width: 1),
                                  SizedBox(width: queueW, child: panel()),
                                ],
                              ],
                            ),
                            // 1.2's Side play queue style: Floating opens it over the page.
                            if (_panel != null && drawer) ...[
                              Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => setState(() => _panel = null))),
                              Positioned(
                                right: 8,
                                top: 8,
                                bottom: 8,
                                width: queueW,
                                child: Material(
                                  elevation: 16,
                                  color: SatsumaColors.backgroundAlt,
                                  borderRadius: BorderRadius.circular(6),
                                  clipBehavior: Clip.antiAlias,
                                  child: panel(),
                                ),
                              ),
                            ],
                            if (!collapsed)
                              Positioned(
                                left: sidebarW - 4,
                                top: 0,
                                bottom: 0,
                                child: _ResizeHandle(onDrag: (dx) => _drag('sidebarWidth', _sidebarW + dx, 260, 400), onEnd: () => _save('sidebarWidth')),
                              ),
                            if (_panel != null && !drawer && !vertical)
                              Positioned(
                                right: queueW - 4,
                                top: 0,
                                bottom: 0,
                                child: _ResizeHandle(onDrag: (dx) => _drag('queueWidth', _queueW - dx, 250, 960), onEnd: () => _save('queueWidth')),
                              ),
                          ],
                        ),
                ),
                PlayerBar(app: widget.app, panel: _panel, onPanel: _toggle, sidebarOpen: !_collapsed && MediaQuery.sizeOf(context).width >= 800),
              ],
            ),
          ),
          ),
        );
      },
    ),
  );
}

/// The top-level sections, shared by the sidebar and the phone's bottom bar.
NavEntry section(AppState app, String id) {
  if (phoneUi && const {'home', 'playlists', 'tracks', 'library', 'albums'}.contains(id)) return PhoneShell.tab(app, id == 'albums' ? 'library' : id);
  final e = _section(app, id);
  return NavEntry(e.section, e.build, id: e.section);
}

NavEntry _section(AppState app, String id) => switch (id) {
  _ when id.startsWith('collection:') => _collection(app, id),
  'playlists' => NavEntry(id, (_) => PlaylistsScreen(app: app)),
  'tracks' => NavEntry(id, (_) => TracksScreen(app: app)),
  'favorites' => NavEntry(id, (_) => FavoritesScreen(app: app)),
  'albums' => NavEntry(id, (_) => AlbumsScreen(app: app)),
  // Phones get the mobile sites, like the 1.2 Android app.
  'youtube' => NavEntry(id, (_) => SiteBrowser(key: const ValueKey('youtube'), app: app, home: phoneUi ? 'https://m.youtube.com/' : 'https://www.youtube.com/')),
  'soundcloud' => NavEntry(id, (_) => SiteBrowser(key: const ValueKey('soundcloud'), app: app, home: phoneUi ? 'https://m.soundcloud.com/discover' : 'https://soundcloud.com/discover')),
  'downloads' => NavEntry(id, (_) => DownloadsScreen(app: app)),
  'offline' => NavEntry(id, (_) => OfflineScreen(app: app)),
  'settings' => NavEntry(id, (_) => SettingsPage(app: app)),
  'artists' => NavEntry(id, (_) => ArtistsScreen(app: app)),
  'genres' => NavEntry(id, (_) => GenresScreen(app: app)),
  'folders' => NavEntry(id, (_) => FoldersScreen(app: app)),
  'radio' => NavEntry(id, (_) => RadioScreen(app: app)),
  _ => NavEntry('home', (_) => HomeScreen(app: app)),
};

/// A saved collection: Tracks or Albums with its filters and sort, under its name.
NavEntry _collection(AppState app, String id) {
  final c = Collection.byId(app, id.substring('collection:'.length));
  if (c == null) return NavEntry('home', (_) => HomeScreen(app: app));
  return NavEntry(
    id,
    (_) => c.type == 'album'
        ? AlbumListPage(key: ValueKey(id), app: app, title: c.name, cacheKey: 'albums', load: () => loadAllAlbums(app), collections: true, collection: c)
        : SongListPage(key: ValueKey(id), app: app, title: c.name, cacheKey: 'tracks', load: () => loadAllSongs(app), collections: true, collection: c),
  );
}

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

  // 1.2's Follow current song: the list scrolls to each new song.
  int _last = -1;
  void _follow() {
    final i = app.engine!.index;
    if (i != _last && app.get<bool>('followCurrentSong')) WidgetsBinding.instance.addPostFrameCallback((_) => _goToCurrent());
    _last = i;
  }

  @override
  void initState() {
    super.initState();
    _last = app.engine!.index;
    app.engine!.addListener(_follow);
  }

  void _goToCurrent() {
    final at = app.engine!.index * 66.0;
    if (_scroll.hasClients) _scroll.animateTo(at.clamp(0, _scroll.position.maxScrollExtent), duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  /// The queue with lyrics under it, split by a bar you can drag (1.2's sidebar lyrics). Dragging
  /// the lyrics to the bottom folds them into a strip; click or drag it up to open them again.
  double? _dragSplit;
  bool _stripDrag = false;
  Widget _withLyrics(Widget queue) => LayoutBuilder(builder: (context, box) {
        final total = box.maxHeight;
        final saved = app.get<int>('queueLyricsSplit') / 100;
        final split = _dragSplit ?? saved;
        final folded = split < 0.1;
        const strip = 30.0;
        final double lyricsH = folded ? strip : (total * split).clamp(90.0, max(90.0, total - 90));
        void open() => app.set('queueLyricsSplit', 40);
        void dragging(DragUpdateDetails d) => setState(() => _dragSplit = ((_dragSplit ?? (folded ? strip / total : split)) - d.delta.dy / total).clamp(0.0, 0.85));
        void dropped(DragEndDetails _) {
          final v = _dragSplit ?? split;
          setState(() => _dragSplit = null);
          app.set('queueLyricsSplit', v < 0.1 ? 0 : (v * 100).round());
        }
        return Column(children: [
          Expanded(child: queue),
          MouseRegion(
            cursor: SystemMouseCursors.resizeRow,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: dragging,
              onVerticalDragEnd: dropped,
              child: SizedBox(height: 7, child: Center(child: Divider(height: 1, color: SatsumaColors.divider))),
            ),
          ),
          SizedBox(
            height: lyricsH,
            // The same detector stays while dragging up from the folded strip, or the drag would
            // end the moment the lyrics replace the strip.
            child: GestureDetector(
              onVerticalDragStart: folded ? (_) => _stripDrag = true : null,
              onVerticalDragUpdate: folded || _stripDrag ? dragging : null,
              onVerticalDragEnd: folded || _stripDrag
                  ? (d) {
                      _stripDrag = false;
                      dropped(d);
                    }
                  : null,
              child: folded && _dragSplit == null
                  ? InkWell(
                      onTap: open,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Row(children: [
                          Text('Lyrics', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: SatsumaColors.muted)),
                          const Spacer(),
                          Icon(LucideIcons.chevronUp, size: 16, color: SatsumaColors.muted),
                        ]),
                      ),
                    )
                  : LyricsView(app: app),
            ),
          ),
        ]);
      });

  Future<void> _save() async {
    final e = app.engine!;
    await app.subsonic!.savePlayQueue([for (final s in e.queue) if (s.url == null) s.id], e.current?.url == null ? e.current?.id : null, e.position);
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
    app.engine!.removeListener(_follow);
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
          Divider(height: 1, color: SatsumaColors.divider),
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
          Expanded(child: app.get<bool>('sidebarLyrics') ? _withLyrics(queue) : queue),
        ]),
      ),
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
