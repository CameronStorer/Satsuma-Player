import 'package:material_ui/material_ui.dart';

import '../../core/app_state.dart';
import '../nav.dart';
import '../player_bar.dart' show showPlayRandom;
import '../player_ui.dart' show ContinueCard;
import '../shell.dart' show section;
import '../widgets.dart';
import 'phone_home.dart';
import 'phone_pages.dart';
import 'phone_player.dart';
import 'phone_theme.dart';

/// The 1.2 Android app's frame: the page, the mini player and the bottom bar (Home, Playlists,
/// Tracks, Library), icons only.
class PhoneShell extends StatelessWidget {
  const PhoneShell({super.key, required this.app, required this.nav, required this.content});
  final AppState app;
  final AppNav nav;
  final Widget content;

  static const _tabs = [
    ('home', Icons.home_outlined, Icons.home),
    ('playlists', Icons.queue_music, Icons.queue_music),
    ('tracks', Icons.music_note_outlined, Icons.music_note),
    ('library', Icons.library_music_outlined, Icons.library_music),
  ];

  static NavEntry tab(AppState app, String id) => switch (id) {
        'home' => NavEntry('home', (_) => PhoneHome(app: app), id: 'home'),
        'playlists' => NavEntry('playlists', (_) => PhonePlaylists(app: app), id: 'playlists'),
        'tracks' => NavEntry('tracks', (_) => PhoneTracks(app: app), id: 'tracks'),
        _ => NavEntry('library', (_) => PhoneLibrary(app: app), id: 'library'),
      };

  /// Opens a bottom bar tab. Other tabs sit on Home, so the back button goes Home first and
  /// leaves the app only from there.
  static void goTab(AppNav nav, AppState app, String id) =>
      id == 'home' ? nav.root(tab(app, 'home')) : nav.rootOver(tab(app, 'home'), tab(app, id));

  static const _tabIds = {'home', 'playlists', 'tracks', 'library'};

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: nav,
        builder: (context, _) {
          var selected = _tabs.indexWhere((t) => t.$1 == nav.current.section);
          if (selected < 0) {
            // A page opened from a tab: light up the tab it was opened from.
            final from = nav.history.lastWhere((e) => _tabIds.contains(e.id), orElse: () => nav.start);
            selected = _tabs.indexWhere((t) => t.$1 == from.section);
          }
          if (selected < 0) selected = ['albums', 'genres', 'artists', 'favorites', 'folders'].contains(nav.current.section) ? 3 : 0;
          return PopScope(
            canPop: !nav.canBack,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) nav.goBack();
            },
            child: Scaffold(
              floatingActionButton: ContinueCard(app: app),
              appBar: nav.canBack && !nav.current.ownBar && !_tabIds.contains(nav.current.id) ? AppBar(leading: BackButton(onPressed: nav.goBack), toolbarHeight: 56, title: _barTitle(nav.current.section)) : null,
              body: SafeArea(bottom: false, child: content),
              bottomNavigationBar: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PhoneMiniPlayer(app: app),
                  NavigationBar(
                    selectedIndex: selected,
                    onDestinationSelected: (i) => goTab(nav, app, _tabs[i].$1),
                    destinations: [
                      for (final t in _tabs) NavigationDestination(icon: Icon(t.$2), selectedIcon: Icon(t.$3), label: ''),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      );
}

/// The 1.2 Android mini player (player_header_bottom_sheet.xml): 56 dp, a 42 dp cover, title and
/// artist, then Play random, Auto DJ, previous, play and next; the progress line under it.
class PhoneMiniPlayer extends StatelessWidget {
  const PhoneMiniPlayer({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([engine.withProgress, app]),
      builder: (context, _) {
        final s = engine.current;
        if (s == null) return const SizedBox.shrink();
        final total = engine.duration.inMilliseconds;
        Widget button(IconData icon, VoidCallback onTap, {double size = 24, Color? color}) =>
            SizedBox.square(dimension: 44, child: IconButton(padding: EdgeInsets.zero, iconSize: size, color: color ?? PhoneText.title, icon: Icon(icon), onPressed: onTap));
        return Material(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: InkWell(
            onTap: () => showPhonePlayer(context, app),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                height: 56,
                child: Row(children: [
                  const SizedBox(width: 12),
                  Cover(app, s.coverArt, size: 42, radius: 4),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium),
                        Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelSmall),
                      ]),
                    ),
                  ),
                  button(Icons.casino, () => showPlayRandom(context, app), size: 22),
                  AutoDjButton(app: app, size: 22),
                  button(Icons.skip_previous, engine.previous, size: 28),
                  button(engine.playing ? Icons.pause : Icons.play_arrow, engine.toggle, size: 30),
                  button(Icons.skip_next, engine.next, size: 28),
                  const SizedBox(width: 4),
                ]),
              ),
              LinearProgressIndicator(
                value: total > 0 ? (engine.position.inMilliseconds / total).clamp(0.0, 1.0) : 0,
                minHeight: 2,
                color: scheme.onSurfaceVariant,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ]),
          ),
        );
      },
    );
  }
}

/// A bottom-bar page of the 1.2 Android app (FinsumaTabBar): one toolbar row with the title (and a
/// count under it) and plain action icons; the search icon turns the title into a search field.
class PhoneTabPage extends StatefulWidget {
  const PhoneTabPage({super.key, required this.title, this.subtitle, this.actions = const [], this.trailing = const [], required this.body, this.onRefresh});
  final String title;
  final String? subtitle;

  /// Icons before search.
  final List<Widget> actions;

  /// Icons after search.
  final List<Widget> trailing;
  final Widget Function(String query) body;
  final Future<void> Function()? onRefresh;

  @override
  State<PhoneTabPage> createState() => _PhoneTabPageState();
}

class _PhoneTabPageState extends State<PhoneTabPage> {
  bool _searching = false;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final body = widget.body(_query);
    return Column(children: [
      SizedBox(
        height: 64,
        child: Row(children: [
          const SizedBox(width: 16),
          Expanded(
            child: _searching
                ? TextField(
                    autofocus: true,
                    decoration: const InputDecoration(hintText: 'Search', border: InputBorder.none),
                    style: const TextStyle(fontSize: 18),
                    onChanged: (v) => setState(() => _query = v),
                  )
                : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 22, color: PhoneText.title)),
                    if (widget.subtitle != null) Text(widget.subtitle!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: PhoneText.title)),
                  ]),
          ),
          if (!_searching) ...widget.actions,
          IconButton(
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              _query = '';
            }),
          ),
          if (!_searching) ...widget.trailing,
          const SizedBox(width: 4),
        ]),
      ),
      Expanded(child: widget.onRefresh == null ? body : RefreshIndicator(onRefresh: widget.onRefresh!, child: body)),
    ]);
  }
}

/// A grid with the 1.2 Android pinch gesture: pinch out for bigger tiles (fewer columns), in for
/// more; the column count is kept per page.
class PinchGrid extends StatefulWidget {
  const PinchGrid({super.key, required this.app, required this.id, required this.count, required this.tile, this.padding = const EdgeInsets.all(4), this.spacing = 4, this.extraHeight = 56, this.controller});
  final AppState app;
  final String id;
  final int count;
  final Widget Function(BuildContext context, int i, double size) tile;
  final EdgeInsets padding;
  final double spacing;

  /// Height under each square cover (labels).
  final double extraHeight;

  /// For a fast scrollbar around the grid.
  final ScrollController? controller;

  @override
  State<PinchGrid> createState() => _PinchGridState();
}

class _PinchGridState extends State<PinchGrid> {
  late int _span = widget.app.get<int>('phoneSpan');
  late final String _key = 'phoneSpan.${widget.id}';
  double _scale = 1;

  @override
  void initState() {
    super.initState();
    final saved = widget.app.prefs.getInt(_key);
    if (saved != null) _span = saved;
  }

  void _setSpan(int s) {
    s = s.clamp(1, 8);
    if (s == _span) return;
    setState(() => _span = s);
    widget.app.prefs.setInt(_key, s);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onScaleStart: (_) => _scale = 1,
        onScaleUpdate: (d) {
          if (d.pointerCount < 2) return;
          if (d.scale / _scale > 1.3) {
            _scale = d.scale;
            _setSpan(_span - 1);
          } else if (d.scale / _scale < 0.77) {
            _scale = d.scale;
            _setSpan(_span + 1);
          }
        },
        child: LayoutBuilder(builder: (context, box) {
          final size = (box.maxWidth - widget.padding.horizontal - widget.spacing * (_span - 1)) / _span;
          return GridView.builder(
            controller: widget.controller,
            padding: widget.padding,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: _span,
              crossAxisSpacing: widget.spacing,
              mainAxisSpacing: 0,
              mainAxisExtent: size + widget.extraHeight,
            ),
            itemCount: widget.count,
            itemBuilder: (context, i) => widget.tile(context, i, size),
          );
        }),
      );
}

/// The top bar's title for pages that have no title of their own.
Widget? _barTitle(String section) => switch (section) {
      'youtube' => const Text('YouTube'),
      'soundcloud' => const Text('SoundCloud'),
      'downloads' => const Text('Downloads'),
      'radio' => const Text('Radio'),
      'settings' => const Text('Settings'),
      _ => null,
    };

/// 1.2 Android's download icon: pick the site to download from.
Future<void> showSiteChooser(BuildContext context, AppState app) async {
  final nav = NavScope.of(context);
  final site = await showDialog<String>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Download from'),
      children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'youtube'), child: const ListTile(leading: Icon(Icons.smart_display_outlined), title: Text('YouTube'))),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'soundcloud'), child: const ListTile(leading: Icon(Icons.cloud_outlined), title: Text('SoundCloud'))),
        SimpleDialogOption(onPressed: () => Navigator.pop(c, 'downloads'), child: const ListTile(leading: Icon(Icons.download_outlined), title: Text('Download manager'))),
      ],
    ),
  );
  if (site != null) nav.open(section(app, site));
}

/// The sort icon's popup, with a check next to the current choice.
Widget sortButton<T>(T current, List<(T, String)> options, void Function(T) onPick) => PopupMenuButton<T>(
      icon: const Icon(Icons.sort),
      tooltip: 'Sort',
      onSelected: onPick,
      itemBuilder: (_) => [for (final (v, l) in options) CheckedPopupMenuItem(value: v, checked: v == current, child: Text(l))],
    );
