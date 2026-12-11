import 'dart:io';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';

import '../core/app_state.dart';
import '../core/version.dart';
import '../core/desktop.dart';
import '../core/models.dart';
import 'command_palette.dart';
import 'nav.dart';
import 'screens.dart';
import 'shell.dart' show section;
import 'collections.dart';
import 'theme.dart';
import 'widgets.dart';

/// The 1.2 desktop sidebar (400 px): search with the menu, back and forward buttons, the
/// "My Library" list, then the playlists.
/// 1.2's sidebar items that are off by default (Settings > Sidebar configuration).
const sidebarExtraItems = [
  ('artists', 'Artists', RemixIcons.user_voice_line, RemixIcons.user_voice_fill),
  ('genres', 'Genres', RemixIcons.flag_2_line, RemixIcons.flag_2_fill),
  ('folders', 'Folders', RemixIcons.folder_3_line, RemixIcons.folder_3_fill),
  ('radio', 'Radio', RemixIcons.radio_line, RemixIcons.radio_fill),
];

class Sidebar extends StatefulWidget {
  const Sidebar({super.key, required this.app, required this.nav, this.collapsed = false, this.onCollapse, this.onFullScreen});
  final AppState app;
  final AppNav nav;
  final VoidCallback? onFullScreen;

  /// 1.2's collapsed sidebar: a narrow rail of icons.
  final bool collapsed;
  final VoidCallback? onCollapse;

  @override
  State<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<Sidebar> {
  bool _libraryOpen = true;
  bool _playlistsOpen = true;
  bool _collectionsOpen = true;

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


  // 1.2's collapsed sidebar (80 px): the menu, each item as an icon over a small label, then the
  // playlists as covers. All of it scrolls together.
  Widget _rail(AppState app, AppNav nav) => ColoredBox(
        color: SatsumaColors.backgroundAlt,
        child: ListenableBuilder(
          listenable: Listenable.merge([nav, app]),
          builder: (context, _) => SingleChildScrollView(
            child: Column(children: [
              AppMenu(app: app, nav: nav, collapsed: true, onCollapse: widget.onCollapse),
              // 1.2's "Sidebar (collapsed) navigation" switch.
              if (app.get<bool>('railNavigation'))
                for (final (id, label, icon, activeIcon) in [..._items, ...sidebarExtraItems.where((e) => app.get<String>('sidebarExtra').split(',').contains(e.$1))])
                  _RailItem(icon: nav.current.id == id ? activeIcon : icon, label: label, active: nav.current.id == id, onTap: () => nav.root(section(app, id))),
              if (app.get<bool>('sidebarPlaylists')) ...[
                Padding(padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Divider(height: 1, color: SatsumaColors.raised)),
                Clickable(
                  onTap: () => nav.root(section(app, 'playlists')),
                  child: Text('Playlists', style: mutedText(context, size: 12).copyWith(fontWeight: FontWeight.w600)),
                ),
                const SizedBox(height: 4),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _HeaderIcon(icon: _playlistsOpen ? LucideIcons.chevronUp : LucideIcons.chevronDown, tooltip: _playlistsOpen ? 'Collapse' : 'Expand', onTap: () => setState(() => _playlistsOpen = !_playlistsOpen)),
                  const SizedBox(width: 10),
                  _HeaderIcon(icon: LucideIcons.plus, tooltip: 'Create playlist', onTap: () => createPlaylistDialog(context, app)),
                ]),
                const SizedBox(height: 8),
                if (_playlistsOpen) SidebarPlaylists(app: app, nav: nav, covers: true),
                const SizedBox(height: 8),
              ],
            ]),
          ),
        ),
      );

  /// 1.2's Collections list: saved Tracks/Albums filters, with Rename and Delete.
  List<Widget> _collections(BuildContext context, AppState app, AppNav nav) {
    final list = Collection.all(app);
    if (list.isEmpty) return const [];
    return [
      const SizedBox(height: 4),
      Divider(height: 1, color: SatsumaColors.raised),
      const SizedBox(height: 10),
      _Header('Collections', open: _collectionsOpen, onToggle: () => setState(() => _collectionsOpen = !_collectionsOpen)),
      const SizedBox(height: 2),
      if (_collectionsOpen) ...[
        for (final c in list)
          GestureDetector(
            onSecondaryTapUp: (d) => _collectionMenu(context, app, nav, c, d.globalPosition),
            child: _NavItem(
              label: c.name,
              icon: c.type == 'album' ? RemixIcons.album_line : RemixIcons.music_2_line,
              activeIcon: c.type == 'album' ? RemixIcons.album_fill : RemixIcons.music_2_fill,
              selected: nav.current.id == 'collection:${c.id}',
              onTap: () => nav.root(section(app, 'collection:${c.id}')),
              onMore: (at) => _collectionMenu(context, app, nav, c, at),
            ),
          ),
        const SizedBox(height: 12),
      ],
    ];
  }

  Future<void> _collectionMenu(BuildContext context, AppState app, AppNav nav, Collection c, Offset at) async {
    final pick = await showMenu<String>(
      popUpAnimationStyle: AnimationStyle.noAnimation, // 1.2 menus open and close at once
      context: context,
      position: menuAt(context, at),
      items: const [
        PopupMenuItem(value: 'rename', height: 36, child: Text('Rename')),
        PopupMenuItem(value: 'delete', height: 36, child: Text('Delete', style: TextStyle(color: Color(0xFFFF6B6B)))),
      ],
    );
    if (!context.mounted) return;
    if (pick == 'rename') await renameCollection(context, app, c);
    if (pick == 'delete') {
      if (nav.current.id == 'collection:${c.id}') nav.root(section(app, c.type == 'album' ? 'albums' : 'tracks'));
      await deleteCollection(app, c);
    }
  }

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
            ..._collections(context, app, nav),
            if (app.get<bool>('sidebarPlaylists')) ...[
            const SizedBox(height: 4),
            Divider(height: 1, color: SatsumaColors.raised),
            const SizedBox(height: 10),
            _Header('Playlists', open: _playlistsOpen, onToggle: () => setState(() => _playlistsOpen = !_playlistsOpen), actions: [
              _HeaderIcon(icon: LucideIcons.plus, tooltip: 'Create playlist', onTap: () => createPlaylistDialog(context, app)),
              const SizedBox(width: 18),
              _HeaderIcon(icon: LucideIcons.list, tooltip: 'View playlists', onTap: () => nav.root(section(app, 'playlists'))),
              const SizedBox(width: 19),
            ]),
            const SizedBox(height: 5),
            ],
            // The playlist list, and under it the expanded album art (at most 70% of the space).
            Expanded(
              child: LayoutBuilder(builder: (context, c) {
                final art = app.get<bool>('sidebarArtButton') && app.get<bool>('sidebarArt') && app.engine?.current != null;
                return Column(children: [
                  if (app.get<bool>('sidebarPlaylists') && _playlistsOpen) Expanded(child: SidebarPlaylists(app: app, nav: nav)) else const Spacer(),
                  if (art) _SidebarArt(app: app, size: math.min(c.maxWidth, c.maxHeight * 0.7) - 32, onTap: widget.onFullScreen),
                ]);
              }),
            ),
          ]),
        ),
      ),
    );
  }
}

/// 1.2's album art in the sidebar (the player bar cover's expand button); hover shows collapse.
class _SidebarArt extends StatefulWidget {
  const _SidebarArt({required this.app, required this.size, this.onTap});
  final AppState app;
  final double size;
  final VoidCallback? onTap;

  @override
  State<_SidebarArt> createState() => _SidebarArtState();
}

class _SidebarArtState extends State<_SidebarArt> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.app.engine!,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.all(16),
          child: MouseRegion(
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: Builder(
              builder: (context) => Stack(children: [
                Tooltip(
                  message: 'Toggle fullscreen player',
                  child: Clickable(onTap: widget.onTap, child: Cover(widget.app, widget.app.engine!.current?.coverArt, size: math.max(0, widget.size), radius: 5)),
                ),
                if (_hover)
                  Positioned(
                    top: 16,
                    right: 16,
                    child: Material(
                      color: const Color(0xCC000000),
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => widget.app.set('sidebarArt', false),
                        child: const SizedBox.square(dimension: 28, child: Icon(RemixIcons.arrow_down_s_line, size: 22, color: Colors.white)),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      );
}


/// The sidebar's search field's focus, for the global search hotkey.
final searchFocus = FocusNode(debugLabel: 'sidebar search');

class _SearchField extends StatelessWidget {
  const _SearchField({required this.onChanged});
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        focusNode: searchFocus,
        onChanged: onChanged,
        style: TextStyle(fontSize: 13, color: SatsumaColors.foreground),
        decoration: InputDecoration(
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

  static const version = appVersion;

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
      builder: (context, c, _) => collapsed
          ? _RailItem(icon: LucideIcons.menu, label: 'Menu', iconSize: 30, onTap: () => c.isOpen ? c.close() : c.open())
          : SidebarButton(icon: LucideIcons.menu, tooltip: 'Menu', onTap: () => c.isOpen ? c.close() : c.open()),
    );
  }
}

/// One collapsed sidebar item: icon over a 12 px label, an orange bar on the left when active.
class _RailItem extends StatelessWidget {
  const _RailItem({required this.icon, required this.label, required this.onTap, this.active = false, this.iconSize = 25});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final double iconSize;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        child: Stack(children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 5),
            child: Column(children: [
              Icon(icon, size: iconSize, color: active ? SatsumaColors.primary : SatsumaColors.muted),
              const SizedBox(height: 2),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: active ? SatsumaColors.foreground : SatsumaColors.muted)),
            ]),
          ),
          if (active) Positioned(left: 3, top: 8, bottom: 8, child: SizedBox(width: 2, child: ColoredBox(color: SatsumaColors.primary))),
        ]),
      );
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
              Icon(open ? LucideIcons.chevronDown : LucideIcons.chevronRight, size: 16, color: SatsumaColors.foreground),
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

class _NavItem extends StatefulWidget {
  const _NavItem({required this.label, required this.icon, required this.activeIcon, required this.selected, required this.onTap, this.onMore});
  final String label;
  final IconData icon, activeIcon;
  final bool selected;
  final VoidCallback onTap;

  /// A ⋮ button shown on hover (collections).
  final void Function(Offset at)? onMore;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hover = false;

  static Color get _active => SatsumaColors.primary;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final color = w.selected ? _active : SatsumaColors.foreground;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        onTap: w.onTap,
        borderRadius: BorderRadius.circular(3),
        child: SizedBox(
          height: 36,
          child: Row(children: [
            const SizedBox(width: 13),
            Icon(w.selected ? w.activeIcon : w.icon, size: 14, color: color),
            const SizedBox(width: 12),
            Expanded(child: Text(w.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: color))),
            if (w.onMore != null && _hover)
              Builder(
                builder: (b) => InkWell(
                  onTap: () {
                    final box = b.findRenderObject() as RenderBox;
                    w.onMore!(box.localToGlobal(box.size.bottomLeft(Offset.zero)));
                  },
                  child: Padding(padding: EdgeInsets.all(6), child: Icon(LucideIcons.ellipsisVertical, size: 14, color: SatsumaColors.foreground)),
                ),
              ),
            const SizedBox(width: 6),
          ]),
        ),
      ),
    );
  }
}

/// The sidebar's playlists: 48 px cover, name, song count and length. With [covers] (the
/// collapsed rail) only the covers, in a column that scrolls with the rail. Songs dragged from a
/// table drop onto a playlist to add them.
RegExp? _hidePattern(String source) {
  if (source.trim().isEmpty) return null;
  try {
    return RegExp(source);
  } catch (_) {
    return null; // not a valid pattern: hide nothing
  }
}

class SidebarPlaylists extends StatefulWidget {
  const SidebarPlaylists({super.key, required this.app, required this.nav, this.covers = false});
  final AppState app;
  final AppNav nav;
  final bool covers;

  @override
  State<SidebarPlaylists> createState() => _SidebarPlaylistsState();
}

class _SidebarPlaylistsState extends State<SidebarPlaylists> {
  AppState get app => widget.app;
  AppNav get nav => widget.nav;
  bool get covers => widget.covers;

  /// Open folders (1.2's "Enable folders"), by path.
  final _open = <String>{};

  Widget _cover(BuildContext context, Playlist p, bool active, bool over) => Tooltip(
        message: p.name,
        preferBelow: false,
        child: InkWell(
          onTap: () => nav.open(playlistEntry(app, p)),
          onSecondaryTapUp: (d) => showPlaylistMenu(context, app, p, d.globalPosition),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Center(
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: active || over ? SatsumaColors.primary : Colors.transparent, width: 2)),
                child: PlaylistCover(app, p, size: 44),
              ),
            ),
          ),
        ),
      );

  Widget _row(BuildContext context, Playlist p, bool active, bool over, {String? name, double indent = 0}) => app.get<String>('sidebarPlaylistMode') == 'compact'
      // 1.2's compact playlist mode: the name only.
      ? InkWell(
          onTap: () => nav.open(playlistEntry(app, p)),
          onSecondaryTapUp: (d) => showPlaylistMenu(context, app, p, d.globalPosition),
          borderRadius: BorderRadius.circular(5),
          child: Container(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), border: Border.all(color: over ? SatsumaColors.primary : Colors.transparent)),
            padding: EdgeInsets.fromLTRB(12 + indent, 8, 12, 8),
            child: Row(children: [
              if (p.pinned) Padding(padding: const EdgeInsets.only(right: 4), child: Icon(LucideIcons.pin, size: 12, color: SatsumaColors.primary)),
              Expanded(
                child: Text(name ?? p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: active ? _NavItemState._active : SatsumaColors.foreground)),
              ),
            ]),
          ),
        )
      : InkWell(
        onTap: () => nav.open(playlistEntry(app, p)),
        onSecondaryTapUp: (d) => showPlaylistMenu(context, app, p, d.globalPosition),
        borderRadius: BorderRadius.circular(5),
        child: Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(5), border: Border.all(color: over ? SatsumaColors.primary : Colors.transparent)),
          padding: EdgeInsets.fromLTRB(12 + indent, 4, 12, 4),
          child: Row(children: [
            PlaylistCover(app, p, size: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  if (p.pinned) Padding(padding: EdgeInsets.only(right: 4), child: Icon(LucideIcons.pin, size: 12, color: SatsumaColors.primary)),
                  Flexible(
                    child: Text(name ?? p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: active ? _NavItemState._active : SatsumaColors.foreground)),
                  ),
                ]),
                const SizedBox(height: 4),
                Row(children: [
                  Icon(LucideIcons.music, size: 13, color: SatsumaColors.muted),
                  Text('  ${p.songCount}', style: mutedText(context)),
                  const SizedBox(width: 12),
                  Icon(LucideIcons.clock3, size: 13, color: SatsumaColors.muted),
                  Text('  ${fmtLength(p.duration)}', style: mutedText(context)),
                ]),
              ]),
            ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: app.library,
        builder: (context, version, _) => FutureBuilder(
          key: ValueKey(version),
          future: loadPlaylists(app),
          builder: (context, snap) {
            // 1.2's "Playlist filter regex": hide playlists whose name matches.
            final hide = _hidePattern(app.get<String>('sidebarPlaylistRegex'));
            var items = [for (final p in snap.data ?? const <Playlist>[]) if (hide == null || !hide.hasMatch(p.name)) p];
            // 1.2's "Sidebar playlist sorting": your own drag-and-drop order instead of the server's.
            final sorting = app.get<bool>('sidebarPlaylistSorting');
            if (sorting) {
              final order = app.get<String>('sidebarPlaylistOrder').split(',');
              int rank(Playlist p) {
                final i = order.indexOf(p.id);
                return i < 0 ? order.length : i;
              }
              items = [...items]..sort((a, b) => rank(a).compareTo(rank(b)));
            }
            Widget entry(BuildContext context, Playlist p, {String? name, double indent = 0}) {
              final active = nav.current.id == 'playlist:${p.id}';
              return SongDropTarget(
                onDrop: (songs) => addToPlaylist(context, app, p, songs),
                builder: (context, over) => covers ? _cover(context, p, active, over) : _row(context, p, active, over, name: name, indent: indent),
              );
            }

            if (covers) return Column(children: [for (final p in items) entry(context, p)]);
            // 1.2's "Enable folders": names with the separator become a folder tree.
            final sep = app.get<String>('playlistFolderSeparator');
            if (app.get<bool>('sidebarPlaylistFolders') && sep.isNotEmpty && items.any((p) => p.name.contains(sep))) {
              return ListView(children: _tree(context, items, sep, '', 0, entry));
            }
            if (sorting) {
              return ReorderableListView.builder(
                buildDefaultDragHandles: false,
                itemCount: items.length,
                onReorderItem: (from, to) {
                  final ids = [for (final p in items) p.id];
                  ids.insert(to, ids.removeAt(from));
                  app.set('sidebarPlaylistOrder', ids.join(','));
                },
                itemBuilder: (context, i) => ReorderableDragStartListener(key: ValueKey(items[i].id), index: i, child: entry(context, items[i])),
              );
            }
            return ListView.builder(itemCount: items.length, itemBuilder: (context, i) => entry(context, items[i]));
          },
        ),
      );

  /// Folders first (each opens in place), then the playlists at this level.
  List<Widget> _tree(BuildContext context, List<Playlist> items, String sep, String path, int depth, Widget Function(BuildContext, Playlist, {String? name, double indent}) entry) {
    final folders = <String, List<Playlist>>{};
    final here = <Playlist>[];
    for (final p in items) {
      final rest = p.name.substring(path.length);
      final cut = rest.indexOf(sep);
      if (cut > 0) {
        folders.putIfAbsent(rest.substring(0, cut), () => []).add(p);
      } else {
        here.add(p);
      }
    }
    final indent = depth * 16.0;
    return [
      for (final MapEntry(key: name, value: list) in folders.entries) ...[
        InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () => setState(() => _open.contains('$path$name') ? _open.remove('$path$name') : _open.add('$path$name')),
          child: Padding(
            padding: EdgeInsets.fromLTRB(12 + indent, 8, 12, 8),
            child: Row(children: [
              Icon(_open.contains('$path$name') ? LucideIcons.folderOpen : LucideIcons.folder, size: 16, color: SatsumaColors.muted),
              const SizedBox(width: 10),
              Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500))),
              Text('${list.length}', style: mutedText(context, size: 12)),
            ]),
          ),
        ),
        if (_open.contains('$path$name')) ..._tree(context, list, sep, '$path$name$sep', depth + 1, entry),
      ],
      for (final p in here) entry(context, p, name: p.name.substring(path.length), indent: indent),
    ];
  }
}
