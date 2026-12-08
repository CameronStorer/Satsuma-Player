import 'package:media_kit/media_kit.dart' show PlaylistMode;
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

import '../core/app_state.dart';
import '../core/models.dart';
import 'downloads.dart';
import 'nav.dart';
import 'pages.dart';
import 'player_ui.dart';
import 'screens.dart';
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

  void _toggle(String p) => setState(() => _panel = _panel == p ? null : p);

  @override
  void dispose() {
    nav.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NavScope(
        nav: nav,
        child: LayoutBuilder(builder: (context, box) {
          final content = ListenableBuilder(
            listenable: nav,
            builder: (context, _) => KeyedSubtree(key: ObjectKey(nav.current), child: nav.current.build(context)),
          );
          if (box.maxWidth < 900) return _MobileShell(app: widget.app, nav: nav, content: content);
          return Scaffold(
            body: Column(children: [
              Expanded(
                child: Row(children: [
                  SizedBox(width: (box.maxWidth * 0.28).clamp(240, 400), child: Sidebar(app: widget.app, nav: nav)),
                  const VerticalDivider(width: 1),
                  Expanded(child: content),
                  if (_panel != null) ...[
                    const VerticalDivider(width: 1),
                    SizedBox(width: 360, child: _panel == 'queue' ? QueuePanel(app: widget.app) : LyricsView(app: widget.app)),
                  ],
                ]),
              ),
              PlayerBar(app: widget.app, panel: _panel, onPanel: _toggle),
            ]),
          );
        }),
      );
}

/// The top-level sections, shared by the sidebar and the phone's bottom bar.
NavEntry section(AppState app, String id) => switch (id) {
      'playlists' => NavEntry(id, (_) => PlaylistsScreen(app: app)),
      'tracks' => NavEntry(id, (_) => TracksScreen(app: app)),
      'favorites' => NavEntry(id, (_) => FavoritesScreen(app: app)),
      'albums' => NavEntry(id, (_) => AlbumsScreen(app: app)),
      'youtube' => NavEntry(id, (_) => SiteBrowser(key: const ValueKey('youtube'), app: app, home: 'https://www.youtube.com/')),
      'soundcloud' => NavEntry(id, (_) => SiteBrowser(key: const ValueKey('soundcloud'), app: app, home: 'https://soundcloud.com/discover')),
      'downloads' => NavEntry(id, (_) => DownloadsScreen(app: app)),
      'offline' => NavEntry(id, (_) => OfflineScreen(app: app)),
      'settings' => NavEntry(id, (_) => SettingsPage(app: app)),
      _ => NavEntry('home', (_) => HomeScreen(app: app)),
    };

class Sidebar extends StatelessWidget {
  const Sidebar({super.key, required this.app, required this.nav});
  final AppState app;
  final AppNav nav;

  static const _items = [
    ('playlists', 'Playlists', Icons.queue_music),
    ('tracks', 'Tracks', Icons.music_note_outlined),
    ('home', 'Home', Icons.home_outlined),
    ('youtube', 'YouTube', RemixIcons.youtube_line),
    ('soundcloud', 'SoundCloud', RemixIcons.soundcloud_line),
    ('favorites', 'Favorites', Icons.favorite_border),
    ('albums', 'Albums', Icons.album_outlined),
    ('offline', 'Offline', Icons.offline_pin_outlined),
    ('downloads', 'Downloads', Icons.download_outlined),
    ('settings', 'Settings', Icons.settings_outlined),
  ];

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: SatsumaColors.backgroundAlt,
        child: ListenableBuilder(
          listenable: nav,
          builder: (context, _) => Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    decoration: const InputDecoration(hintText: 'Search', prefixIcon: Icon(Icons.search, size: 18)),
                    onChanged: (q) => searchAsYouType(nav, app, 'search', q),
                  ),
                ),
                const SizedBox(width: 8),
                _SquareButton(icon: Icons.chevron_left, onPressed: nav.canBack ? nav.back : null),
                const SizedBox(width: 8),
                _SquareButton(icon: Icons.chevron_right, onPressed: nav.canForward ? nav.forward : null),
              ]),
              const SizedBox(height: 24),
              const Padding(padding: EdgeInsets.only(left: 12, bottom: 8), child: Text('My Library', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
              for (final (id, label, icon) in _items)
                _NavItem(label: label, icon: icon, selected: nav.current.section == id, onTap: () => nav.root(section(app, id))),
              const SizedBox(height: 12),
              const Divider(),
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 8),
                child: Row(children: [
                  const Expanded(child: Text('Playlists', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
                  IconButton(iconSize: 18, tooltip: 'Create playlist', icon: const Icon(Icons.add), onPressed: () => createPlaylistDialog(context, app)),
                ]),
              ),
              Expanded(child: SidebarPlaylists(app: app, nav: nav)),
            ]),
          ),
        ),
      );
}

class _SquareButton extends StatelessWidget {
  const _SquareButton({required this.icon, required this.onPressed});
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Material(
        color: SatsumaColors.surface,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onPressed,
          child: SizedBox(width: 44, height: 36, child: Icon(icon, size: 18, color: onPressed == null ? SatsumaColors.muted : null)),
        ),
      );
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? SatsumaColors.primary : SatsumaColors.foreground;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 36,
        child: Row(children: [
          const SizedBox(width: 12),
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(fontSize: 15, color: color)),
        ]),
      ),
    );
  }
}

class SidebarPlaylists extends StatelessWidget {
  const SidebarPlaylists({super.key, required this.app, required this.nav});
  final AppState app;
  final AppNav nav;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: app.library,
        builder: (context, version, _) => FutureBuilder(
          key: ValueKey(version),
          future: loadPlaylists(app),
          builder: (context, snap) {
            final items = snap.data ?? const <Playlist>[];
            return ListView.builder(
              itemCount: items.length,
              itemBuilder: (context, i) {
                final p = items[i];
                return InkWell(
                  onTap: () => nav.open(playlistEntry(app, p)),
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Row(children: [
                      PlaylistCover(app, p, size: 48),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            if (p.pinned) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.push_pin, size: 12)),
                            Flexible(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5))),
                          ]),
                          const SizedBox(height: 2),
                          Row(children: [
                            const Icon(Icons.music_note_outlined, size: 12, color: SatsumaColors.muted),
                            Text(' ${p.songCount}', style: mutedText(context)),
                            const SizedBox(width: 10),
                            const Icon(Icons.schedule, size: 12, color: SatsumaColors.muted),
                            Text(' ${fmtLength(p.duration)}', style: mutedText(context)),
                          ]),
                        ]),
                      ),
                    ]),
                  ),
                );
              },
            );
          },
        ),
      );
}

/// The desktop player bar: song on the left, controls and progress in the middle, rating,
/// Auto DJ, favorite, queue and volume on the right.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key, required this.app, required this.panel, required this.onPanel});
  final AppState app;
  final String? panel;
  final void Function(String) onPanel;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    return Container(
      height: 90,
      decoration: const BoxDecoration(color: SatsumaColors.background, border: Border(top: BorderSide(color: SatsumaColors.divider))),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: ListenableBuilder(
        listenable: Listenable.merge([engine, app]),
        builder: (context, _) {
          final s = engine.current;
          final total = engine.duration.inMilliseconds.toDouble();
          return Row(children: [
            Expanded(
              child: Row(children: [
                Cover(app, s?.coverArt, size: 60),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s?.title ?? '-', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text(s?.artist ?? '-', maxLines: 1, overflow: TextOverflow.ellipsis, style: mutedText(context, size: 14)),
                    if (s != null) Text(s.album, maxLines: 1, overflow: TextOverflow.ellipsis, style: mutedText(context, size: 14)),
                  ]),
                ),
              ]),
            ),
            SizedBox(
              width: 420,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  IconButton(tooltip: 'Shuffle what\'s next', icon: const Icon(Icons.shuffle, size: 18), onPressed: engine.shuffleUpcoming),
                  IconButton(tooltip: 'Previous', icon: const Icon(Icons.skip_previous), onPressed: engine.previous),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: SatsumaColors.foreground, foregroundColor: Colors.black),
                    icon: Icon(engine.playing ? Icons.pause : Icons.play_arrow),
                    onPressed: engine.toggle,
                  ),
                  IconButton(tooltip: 'Next', icon: const Icon(Icons.skip_next), onPressed: engine.next),
                  IconButton(
                    tooltip: 'Repeat',
                    icon: Icon(engine.repeat == PlaylistMode.single ? Icons.repeat_one : Icons.repeat, size: 18,
                        color: engine.repeat == PlaylistMode.none ? null : SatsumaColors.primary),
                    onPressed: engine.cycleRepeat,
                  ),
                  IconButton(
                    tooltip: 'Queue',
                    icon: Icon(Icons.queue_music, size: 18, color: panel == 'queue' ? SatsumaColors.primary : null),
                    onPressed: () => onPanel('queue'),
                  ),
                  IconButton(
                    tooltip: 'Lyrics',
                    icon: Icon(Icons.lyrics_outlined, size: 18, color: panel == 'lyrics' ? SatsumaColors.primary : null),
                    onPressed: () => onPanel('lyrics'),
                  ),
                ]),
                Row(children: [
                  Text(fmtTime(engine.position), style: mutedText(context, size: 12)),
                  Expanded(
                    child: Slider(
                      value: total > 0 ? engine.position.inMilliseconds.clamp(0, total).toDouble() : 0,
                      max: total > 0 ? total : 1,
                      onChanged: (v) => engine.seek(Duration(milliseconds: v.round())),
                    ),
                  ),
                  Text(fmtTime(engine.duration), style: mutedText(context, size: 12)),
                ]),
              ]),
            ),
            Expanded(
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                if (s != null)
                  Stars(rating: s.rating, size: 14, onRate: (r) {
                    s.rating = r;
                    app.subsonic!.rate(s.id, r);
                    engine.touch();
                  }),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => app.set('autoDj', !app.autoDj),
                  child: Text('AUTO DJ', style: TextStyle(fontSize: 12, color: app.autoDj ? SatsumaColors.primary : SatsumaColors.foreground)),
                ),
                if (s != null)
                  IconButton(
                    icon: Icon(s.starred ? Icons.favorite : Icons.favorite_border, size: 18, color: s.starred ? SatsumaColors.primary : null),
                    onPressed: () {
                      s.starred = !s.starred;
                      app.subsonic!.star(s.id, s.starred);
                      engine.touch();
                    },
                  ),
                const Icon(Icons.volume_up, size: 18),
                SizedBox(width: 100, child: Slider(value: engine.volume, max: 100, onChanged: engine.setVolume)),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

/// The play queue beside the content on desktop.
class QueuePanel extends StatelessWidget {
  const QueuePanel({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) => Column(children: [
        ListTile(
          title: Text('Queue (${engine.queue.length})', style: const TextStyle(fontWeight: FontWeight.w600)),
          trailing: TextButton(onPressed: engine.clearUpcoming, child: const Text('Clear upcoming')),
        ),
        const Divider(),
        Expanded(child: QueueList(app: app)),
      ]),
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
    ('youtube', 'YouTube', RemixIcons.youtube_line),
    ('soundcloud', 'SoundCloud', RemixIcons.soundcloud_line),
    ('playlists', 'Playlists', Icons.queue_music),
    ('tracks', 'Tracks', Icons.music_note_outlined),
    ('library', 'Library', Icons.library_music_outlined),
  ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: nav,
        builder: (context, _) {
          var selected = _tabs.indexWhere((t) => t.$1 == nav.current.section);
          if (selected < 0) selected = ['favorites', 'albums', 'settings'].contains(nav.current.section) ? 3 : 0;
          return PopScope(
            canPop: !nav.canBack,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) nav.back();
            },
            child: Scaffold(
              appBar: nav.canBack ? AppBar(leading: BackButton(onPressed: nav.back)) : null,
              body: SafeArea(bottom: false, child: content),
              bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
                MiniPlayer(app: app),
                NavigationBar(
                  selectedIndex: selected,
                  onDestinationSelected: (i) => nav.root(i == 3 ? NavEntry('library', (_) => _LibraryMenu(app: app)) : section(app, _tabs[i].$1)),
                  destinations: [for (final t in _tabs) NavigationDestination(icon: Icon(t.$3), label: t.$2)],
                ),
              ]),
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
    return ListView(children: [
      const PageTitle('Library'),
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
    ]);
  }
}
