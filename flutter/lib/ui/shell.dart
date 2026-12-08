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
import 'widgets.dart';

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
        return CallbackShortcuts(
          bindings: {for (final (_, _, keys, action) in appHotkeys(widget.app, nav, _toggle, palette: () => showCommandPalette(context, widget.app, nav))) keys: action},
          child: Focus(
            autofocus: true,
            child: Scaffold(
              floatingActionButtonLocation: const _ContinueCardLocation(),
              floatingActionButton: ContinueCard(app: widget.app),
              body: Column(
                children: [
                  Expanded(
                    child: _fullScreen
                        ? FullScreenPlayer(app: widget.app, onClose: () => setState(() => _fullScreen = false))
                        : Row(
                            children: [
                              SizedBox(
                                width: collapsed ? 80 : (box.maxWidth >= 1100 ? 400 : 300),
                                child: Sidebar(app: widget.app, nav: nav, collapsed: collapsed, onCollapse: box.maxWidth < 800 ? null : () => setState(() => _collapsed = !_collapsed)),
                              ),
                              const VerticalDivider(width: 1, color: SatsumaColors.surface),
                              Expanded(child: content),
                              if (_panel != null) ...[
                                const VerticalDivider(width: 1),
                                SizedBox(
                                  width: 360,
                                  child: _panel == 'queue' ? QueuePanel(app: widget.app) : LyricsView(app: widget.app),
                                ),
                              ],
                            ],
                          ),
                  ),
                  PlayerBar(app: widget.app, panel: _panel, onPanel: _toggle),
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

/// The play queue beside the content on desktop.
class QueuePanel extends StatelessWidget {
  const QueuePanel({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) => Column(
        children: [
          ListTile(
            title: Text('Queue (${engine.queue.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
            trailing: TextButton(onPressed: engine.clearUpcoming, child: const Text('Clear upcoming')),
          ),
          const Divider(),
          // Songs dragged from a table go to the end of the queue.
          Expanded(
            child: SongDropTarget(
              onDrop: engine.append,
              builder: (context, over) => Container(
                decoration: BoxDecoration(border: Border.all(color: over ? SatsumaColors.primary : Colors.transparent)),
                child: QueueList(app: app),
              ),
            ),
          ),
        ],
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
  Offset getOffset(ScaffoldPrelayoutGeometry g) =>
      Offset(g.scaffoldSize.width - g.floatingActionButtonSize.width - 24, g.scaffoldSize.height - g.floatingActionButtonSize.height - 112);
}
