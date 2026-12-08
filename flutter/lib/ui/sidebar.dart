import 'dart:io';

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

import '../core/app_state.dart';
import '../core/desktop.dart';
import '../core/models.dart';
import 'command_palette.dart';
import 'nav.dart';
import 'screens.dart';
import 'shell.dart' show section;
import 'theme.dart';
import 'widgets.dart';

/// The 1.2 desktop sidebar (400 px): search with the menu, back and forward buttons, the
/// "My Library" list, then the playlists.
/// 1.2's sidebar items that are off by default (Settings > Sidebar configuration).
const sidebarExtraItems = [
  ('artists', 'Artists', RemixIcons.user_voice_line, RemixIcons.user_voice_fill),
  ('genres', 'Genres', RemixIcons.flag_2_line, RemixIcons.flag_2_fill),
  ('folders', 'Folders', RemixIcons.folder_3_line, RemixIcons.folder_3_fill),
];

class Sidebar extends StatefulWidget {
  const Sidebar({super.key, required this.app, required this.nav, this.collapsed = false, this.onCollapse});
  final AppState app;
  final AppNav nav;

  /// 1.2's collapsed sidebar: a narrow rail of icons.
  final bool collapsed;
  final VoidCallback? onCollapse;

  @override
  State<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<Sidebar> {
  bool _libraryOpen = true;
  bool _playlistsOpen = true;

  // id, label, icon, icon when active (1.2's Remix sidebar icons).
  static const _items = [
    ('playlists', 'Playlists', RemixIcons.play_list_line, RemixIcons.play_list_fill),
    ('tracks', 'Tracks', RemixIcons.music_2_line, RemixIcons.music_2_fill),
    ('home', 'Home', RemixIcons.home_6_line, RemixIcons.home_6_fill),
    ('youtube', 'YouTube', RemixIcons.youtube_line, RemixIcons.youtube_fill),
    ('soundcloud', 'SoundCloud', RemixIcons.soundcloud_line, RemixIcons.soundcloud_fill),
    ('favorites', 'Favorites', RemixIcons.heart_line, RemixIcons.heart_fill),
    ('albums', 'Albums', RemixIcons.album_line, RemixIcons.album_fill),
  ];


  Widget _rail(AppState app, AppNav nav) => ColoredBox(
        color: SatsumaColors.backgroundAlt,
        child: ListenableBuilder(
          listenable: Listenable.merge([nav, app]),
          builder: (context, _) => Padding(
            padding: const EdgeInsets.fromLTRB(8, 15, 8, 0),
            child: Column(children: [
              AppMenu(app: app, nav: nav, collapsed: true, onCollapse: widget.onCollapse),
              const SizedBox(height: 16),
              for (final (id, label, icon, activeIcon) in [..._items, ...sidebarExtraItems.where((e) => app.get<String>('sidebarExtra').split(',').contains(e.$1))])
                Tooltip(
                  message: label,
                  preferBelow: false,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(5),
                    onTap: () => nav.root(section(app, id)),
                    child: SizedBox(
                      height: 44,
                      width: double.infinity,
                      child: Icon(nav.current.id == id ? activeIcon : icon, size: 20, color: nav.current.id == id ? SatsumaColors.primary : SatsumaColors.foreground),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final app = widget.app, nav = widget.nav;
    if (widget.collapsed) return _rail(app, nav);
    return ColoredBox(
      color: SatsumaColors.backgroundAlt,
      child: ListenableBuilder(
        listenable: Listenable.merge([nav, app]),
        builder: (context, _) => Padding(
          padding: const EdgeInsets.fromLTRB(12, 15, 12, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 36,
              child: Row(children: [
                Expanded(child: _SearchField(onChanged: (q) => searchAsYouType(nav, app, 'search', q))),
                const SizedBox(width: 8),
                AppMenu(app: app, nav: nav, onCollapse: widget.onCollapse),
                const SizedBox(width: 9),
                SidebarButton(icon: LucideIcons.chevronLeft, tooltip: 'Go back', onTap: nav.canBack ? nav.back : null),
                const SizedBox(width: 8),
                SidebarButton(icon: LucideIcons.chevronRight, tooltip: 'Go forward', onTap: nav.canForward ? nav.forward : null),
              ]),
            ),
            const SizedBox(height: 20),
            _Header('My Library', open: _libraryOpen, onToggle: () => setState(() => _libraryOpen = !_libraryOpen)),
            const SizedBox(height: 2),
            if (_libraryOpen) ...[
              for (final (id, label, icon, activeIcon) in [..._items, ...sidebarExtraItems.where((e) => app.get<String>('sidebarExtra').split(',').contains(e.$1))])
                _NavItem(label: label, icon: icon, activeIcon: activeIcon, selected: nav.current.id == id, onTap: () => nav.root(section(app, id))),
              const SizedBox(height: 12),
            ],
            if (app.get<bool>('sidebarPlaylists')) ...[
            const SizedBox(height: 4),
            const Divider(height: 1, color: Color(0xFF1A1A1A)),
            const SizedBox(height: 10),
            _Header('Playlists', open: _playlistsOpen, onToggle: () => setState(() => _playlistsOpen = !_playlistsOpen), actions: [
              _HeaderIcon(icon: LucideIcons.plus, tooltip: 'Create playlist', onTap: () => createPlaylistDialog(context, app)),
              const SizedBox(width: 18),
              _HeaderIcon(icon: LucideIcons.list, tooltip: 'View playlists', onTap: () => nav.root(section(app, 'playlists'))),
              const SizedBox(width: 19),
            ]),
            const SizedBox(height: 5),
            if (_playlistsOpen) Expanded(child: SidebarPlaylists(app: app, nav: nav)),
            ],
          ]),
        ),
      ),
    );
  }
}

/// The sidebar search field's focus, for the global search hotkey.
final searchFocus = FocusNode(debugLabel: 'sidebar search');

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        focusNode: searchFocus,
        onChanged: onChanged,
        style: const TextStyle(fontSize: 13, color: Color(0xFFD7D7D7)),
        decoration: const InputDecoration(
          hintText: 'Search',
          hintStyle: TextStyle(fontSize: 13, color: SatsumaColors.muted),
          prefixIcon: Padding(padding: EdgeInsets.only(left: 11, right: 9), child: Icon(LucideIcons.search, size: 14, color: SatsumaColors.muted)),
          prefixIconConstraints: BoxConstraints(minWidth: 34, minHeight: 36),
          contentPadding: EdgeInsets.symmetric(vertical: 11),
          fillColor: SatsumaColors.surface,
          border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(3))),
        ),
      );
}

/// The 45 x 36 buttons beside the search field.
class SidebarButton extends StatelessWidget {
  const SidebarButton({super.key, required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: SatsumaColors.surface,
          borderRadius: BorderRadius.circular(3),
          child: InkWell(
            borderRadius: BorderRadius.circular(3),
            onTap: onTap,
            child: SizedBox(width: 45, height: 36, child: Icon(icon, size: 16, color: onTap == null ? SatsumaColors.muted : SatsumaColors.foreground)),
          ),
        ),
      );
}

/// The hamburger menu (1.2 app menu): settings and the rest of the app's pages, version, quit.
class AppMenu extends StatelessWidget {
  const AppMenu({super.key, required this.app, required this.nav, this.collapsed = false, this.onCollapse});
  final AppState app;
  final AppNav nav;
  final bool collapsed;
  final VoidCallback? onCollapse;

  static const version = '1.3.0';

  @override
  Widget build(BuildContext context) {
    MenuItemButton item(IconData icon, String label, VoidCallback onTap) =>
        MenuItemButton(leadingIcon: Icon(icon, size: 16), onPressed: onTap, child: Text(label, style: const TextStyle(fontSize: 14)));
    return MenuAnchor(
      alignmentOffset: const Offset(0, 4),
      menuChildren: [
        item(LucideIcons.search, 'Command palette', () => showCommandPalette(context, app, nav)),
        item(LucideIcons.arrowLeft, 'Go back', nav.back),
        item(LucideIcons.arrowRight, 'Go forward', nav.forward),
        if (onCollapse != null)
          item(collapsed ? LucideIcons.panelLeftOpen : LucideIcons.panelLeftClose, collapsed ? 'Expand sidebar' : 'Collapse sidebar', onCollapse!),
        const Divider(),
        item(LucideIcons.settings2, 'Settings', () => nav.open(section(app, 'settings'))),
        item(LucideIcons.download, 'Downloads', () => nav.open(section(app, 'downloads'))),
        item(LucideIcons.hardDriveDownload, 'Offline', () => nav.open(section(app, 'offline'))),
        item(app.privateMode ? LucideIcons.eye : LucideIcons.eyeOff, app.privateMode ? 'Turn off private mode' : 'Turn on private mode', () => app.setPrivateMode(!app.privateMode)),
        const Divider(),
        item(LucideIcons.info, 'Version $version', () => showAboutDialog(context: context, applicationName: 'Satsuma Player', applicationVersion: version)),
        if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) item(LucideIcons.x, 'Quit', () => DesktopIntegration.instance == null ? exit(0) : DesktopIntegration.instance!.quit()),
      ],
      builder: (context, c, _) => SidebarButton(icon: LucideIcons.menu, tooltip: 'Menu', onTap: () => c.isOpen ? c.close() : c.open()),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.title, {required this.open, required this.onToggle, this.actions = const []});
  final String title;
  final bool open;
  final VoidCallback onToggle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          height: 36,
          child: Padding(
            padding: const EdgeInsets.only(left: 12, right: 12),
            child: Row(children: [
              Expanded(child: Text(title, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
              ...actions,
              Icon(open ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 16, color: Colors.white),
            ]),
          ),
        ),
      );
}

class _HeaderIcon extends StatelessWidget {
  const _HeaderIcon({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(3), child: Icon(icon, size: 16, color: SatsumaColors.foreground)),
      );
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.label, required this.icon, required this.activeIcon, required this.selected, required this.onTap});
  final String label;
  final IconData icon, activeIcon;
  final bool selected;
  final VoidCallback onTap;

  static const _active = Color(0xFFFF971B);

  @override
  Widget build(BuildContext context) {
    final color = selected ? _active : SatsumaColors.foreground;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 36,
        child: Row(children: [
          const SizedBox(width: 13),
          Icon(selected ? activeIcon : icon, size: 14, color: color),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: color)),
        ]),
      ),
    );
  }
}

/// The sidebar's playlists: 48 px cover, name, song count and length.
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
                final active = nav.current.id == 'playlist:${p.id}';
                return InkWell(
                  onTap: () => nav.open(playlistEntry(app, p)),
                  borderRadius: BorderRadius.circular(5),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Row(children: [
                      PlaylistCover(app, p, size: 48),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            if (p.pinned) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(LucideIcons.pin, size: 12, color: SatsumaColors.primary)),
                            Flexible(
                              child: Text(p.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: active ? _NavItem._active : SatsumaColors.foreground)),
                            ),
                          ]),
                          const SizedBox(height: 4),
                          Row(children: [
                            const Icon(LucideIcons.music, size: 13, color: SatsumaColors.muted),
                            Text('  ${p.songCount}', style: mutedText(context)),
                            const SizedBox(width: 12),
                            const Icon(LucideIcons.clock3, size: 13, color: SatsumaColors.muted),
                            Text('  ${fmtLength(p.duration)}', style: mutedText(context)),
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
