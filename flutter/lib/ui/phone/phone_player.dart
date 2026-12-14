import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show PlaylistMode;

import '../devices.dart';
import '../../core/app_state.dart';
import '../../core/models.dart';
import '../nav.dart';
import '../player_bar.dart' show showPlayRandom;
import '../player_ui.dart' show LyricsView;
import '../screens.dart' show artistEntry;
import '../widgets.dart';
import 'phone_theme.dart';

/// Opens the 1.2 Android player: it slides up over everything and is dragged down to close.
Future<void> showPhonePlayer(BuildContext context, AppState app) {
  final nav = NavScope.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(),
    builder: (_) => NavScope(nav: nav, child: PhonePlayer(app: app)),
  );
}

/// The 1.2 Android player (inner_fragment_player_controller_layout.xml): playback speed, quality
/// and info on top; cover and lyrics pages; title and artist; rating, heart and menu; the time
/// bar; shuffle, previous, play, next and repeat; sleep timer, queue, Auto DJ and lyrics.
class PhonePlayer extends StatefulWidget {
  const PhonePlayer({super.key, required this.app});
  final AppState app;
  @override
  State<PhonePlayer> createState() => _PhonePlayerState();
}

class _PhonePlayerState extends State<PhonePlayer> {
  final _pages = PageController();
  double? _drag; // seek bar position while dragging, 0-1

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final engine = app.engine!;
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: Listenable.merge([engine, app, app.sleepTimer]),
      builder: (context, _) {
        final s = engine.current;
        if (s == null) return const SizedBox(height: 200, child: Center(child: Text('Nothing playing')));
        return Stack(children: [
          // Blurred cover behind everything, like player_background_art.
          Positioned.fill(
            child: Opacity(
              opacity: 0.35,
              child: ImageFiltered(
                imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
                child: FittedBox(fit: BoxFit.cover, clipBehavior: Clip.hardEdge, child: Cover(app, s.coverArt, size: 300, radius: 0)),
              ),
            ),
          ),
          Column(children: [
            Center(child: Container(width: 32, height: 4, margin: const EdgeInsets.only(top: 8), decoration: BoxDecoration(color: Colors.white38, borderRadius: BorderRadius.circular(2)))),
            _qualityRow(context, s),
            Expanded(
              // Swiping the cover changes songs (left: next, right: previous), so the pages don't
              // scroll by hand: the lyrics button opens lyrics, and swiping right on them goes back.
              child: PageView(controller: _pages, physics: const NeverScrollableScrollPhysics(), children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragEnd: (d) {
                    final v = d.primaryVelocity ?? 0;
                    if (v < -300) engine.next();
                    if (v > 300) engine.previous();
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                    child: Center(child: LayoutBuilder(builder: (context, box) => Cover(app, s.coverArt, size: box.biggest.shortestSide, radius: 8))),
                  ),
                ),
                GestureDetector(
                  onHorizontalDragEnd: (d) {
                    if ((d.primaryVelocity ?? 0) > 300) _pages.animateToPage(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
                  },
                  child: LyricsView(app: app),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: PhoneText.title)),
                GestureDetector(
                  onTap: s.artistId == null
                      ? null
                      : () {
                          Navigator.pop(context);
                          NavScope.of(context).open(artistEntry(app, s.artistId!, s.artist));
                        },
                  child: Text(s.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, color: PhoneText.subtitle)),
                ),
                const SizedBox(height: 4),
                Row(children: [
                  Stars(
                    rating: s.rating,
                    size: 20,
                    onRate: (r) {
                      final old = s.rating;
                      s.rating = r;
                      engine.touch();
                      app.setRating(s.id, r, old);
                    },
                  ),
                  const Spacer(),
                  IconButton(
                    icon: Icon(s.starred ? Icons.favorite : Icons.favorite_border, color: s.starred ? scheme.primary : null),
                    onPressed: () {
                      s.starred = !s.starred;
                      engine.touch();
                      app.setStarred(s.id, s.starred);
                    },
                  ),
                  Builder(
                    builder: (context) => IconButton(
                      icon: const Icon(Icons.more_vert),
                      onPressed: () => showSongMenu(context, app, s, Offset.zero, onChanged: engine.touch),
                    ),
                  ),
                ]),
              ]),
            ),
            _timeBar(context),
            _controls(context, scheme),
            _quickActions(context, scheme),
            const SizedBox(height: 8),
          ]),
        ]);
      },
    );
  }

  Widget _qualityRow(BuildContext context, Song s) {
    final engine = widget.app.engine!;
    final rate = engine.rate;
    return SizedBox(
      height: 48,
      child: Row(children: [
        const SizedBox(width: 8),
        TextButton(
          onPressed: () => _speedDialog(context),
          child: Text('${rate == rate.roundToDouble() ? rate.toInt() : rate}x', style: const TextStyle(fontSize: 13)),
        ),
        const Spacer(),
        if (s.bitRate > 0) Text('${s.bitRate} kbps', style: TextStyle(fontSize: 12, color: PhoneText.subtitle)),
        if (s.suffix.isNotEmpty) ...[
          const SizedBox(width: 8),
          Chip(label: Text(s.suffix.toUpperCase(), style: const TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact, padding: EdgeInsets.zero),
        ],
        const Spacer(),
        IconButton(icon: const Icon(Icons.info_outline), onPressed: () => showSongInfo(context, widget.app, s)),
        const SizedBox(width: 8),
      ]),
    );
  }

  /// PlaybackSpeedDialog: 0.5x to 2x.
  Future<void> _speedDialog(BuildContext context) async {
    final engine = widget.app.engine!;
    final picked = await showDialog<double>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Playback speed'),
        children: [
          for (final r in const [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
            ListTile(
              title: Text('${r}x'),
              trailing: engine.rate == r ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(c, r),
            ),
        ],
      ),
    );
    if (picked != null) await engine.setRate(picked);
  }

  Widget _timeBar(BuildContext context) {
    final engine = widget.app.engine!;
    return ListenableBuilder(
      listenable: engine.withProgress,
      builder: (context, _) {
        final total = engine.duration.inMilliseconds;
        final frac = _drag ?? (total > 0 ? (engine.position.inMilliseconds / total).clamp(0.0, 1.0) : 0.0);
        return Row(children: [
          const SizedBox(width: 24),
          SizedBox(width: 40, child: Text(fmtTime(Duration(milliseconds: (frac * total).round())), style: TextStyle(fontSize: 12, color: PhoneText.subtitle))),
          Expanded(
            child: Slider(
              value: frac,
              onChanged: total > 0 ? (v) => setState(() => _drag = v) : null,
              onChangeEnd: (v) {
                engine.seek(Duration(milliseconds: (v * total).round()));
                setState(() => _drag = null);
              },
            ),
          ),
          SizedBox(width: 40, child: Text(fmtTime(engine.duration), textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: PhoneText.subtitle))),
          const SizedBox(width: 24),
        ]);
      },
    );
  }

  Widget _controls(BuildContext context, ColorScheme scheme) {
    final engine = widget.app.engine!;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        IconButton(iconSize: 26, isSelected: engine.shuffle, icon: const Icon(Icons.shuffle), onPressed: engine.toggleShuffle),
        IconButton(iconSize: 40, icon: const Icon(Icons.skip_previous), onPressed: engine.previous),
        SizedBox.square(
          dimension: 72,
          child: IconButton.filled(
            iconSize: 40,
            style: IconButton.styleFrom(backgroundColor: scheme.primaryContainer, foregroundColor: scheme.onPrimaryContainer),
            icon: Icon(engine.playing ? Icons.pause : Icons.play_arrow),
            onPressed: engine.toggle,
          ),
        ),
        IconButton(iconSize: 40, icon: const Icon(Icons.skip_next), onPressed: engine.next),
        IconButton(
          iconSize: 26,
          color: engine.repeat == PlaylistMode.none ? null : scheme.primary,
          icon: Icon(engine.repeat == PlaylistMode.single ? Icons.repeat_one : Icons.repeat),
          onPressed: engine.cycleRepeat,
        ),
      ]),
    );
  }

  Widget _quickActions(BuildContext context, ColorScheme scheme) {
    final app = widget.app;
    final timer = app.sleepTimer!;
    return SizedBox(
      height: 56,
      child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        Column(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            icon: Icon(timer.active ? Icons.bedtime : Icons.bedtime_outlined, color: timer.active ? scheme.primary : null),
            tooltip: 'Sleep timer',
            onPressed: () => _sleepDialog(context),
          ),
          if (timer.active && timer.mode == 'timed') Text(fmtTime(timer.remaining), style: const TextStyle(fontSize: 9)),
        ]),
        IconButton(icon: const Icon(Icons.queue_music), tooltip: 'Queue', onPressed: () => showPhoneQueue(context, app)),
        if (app.get<bool>('phonePlayerDevices') || app.engine?.cast != null)
          IconButton(
            icon: Icon(Icons.devices_other, color: app.engine?.cast != null ? scheme.primary : null),
            tooltip: 'Your devices',
            onPressed: () => showPhoneDevices(context, app),
          ),
        AutoDjButton(app: app),
        IconButton(
          icon: const Icon(Icons.lyrics_outlined),
          tooltip: 'Lyrics',
          onPressed: () => _pages.animateToPage(_pages.page == 1 ? 0 : 1, duration: const Duration(milliseconds: 250), curve: Curves.easeOut),
        ),
      ]),
    );
  }

  /// SleepTimerDialog.
  Future<void> _sleepDialog(BuildContext context) async {
    final timer = widget.app.sleepTimer!;
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Sleep timer'),
        children: [
          if (timer.active) ListTile(title: const Text('Cancel timer'), onTap: () => Navigator.pop(c, 'cancel')),
          ListTile(title: const Text('End of current song'), onTap: () => Navigator.pop(c, 'endOfSong')),
          ListTile(title: const Text('End of current album'), onTap: () => Navigator.pop(c, 'endOfAlbum')),
          for (final m in const [5, 10, 15, 30, 45, 60, 120]) ListTile(title: Text(m < 60 ? '$m minutes' : '${m ~/ 60} hour${m > 60 ? 's' : ''}'), onTap: () => Navigator.pop(c, '$m')),
        ],
      ),
    );
    switch (picked) {
      case null:
        return;
      case 'cancel':
        timer.cancel();
      case 'endOfSong' || 'endOfAlbum':
        timer.start(picked);
      default:
        timer.start('timed', minutes: int.parse(picked));
    }
  }
}

/// The 1.2 Android queue: the songs in play order, the current one lit up and scrolled to the
/// top; drag the handle to reorder, swipe to remove. Play random, Auto DJ, shuffle and clear
/// at the top. Settings > Queue history shows the songs already played above the current one.
Future<void> showPhoneQueue(BuildContext context, AppState app) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      builder: (c) => SizedBox(height: MediaQuery.sizeOf(c).height * 0.85, child: _PhoneQueue(app: app)),
    );

class _PhoneQueue extends StatefulWidget {
  const _PhoneQueue({required this.app});
  final AppState app;

  @override
  State<_PhoneQueue> createState() => _PhoneQueueState();
}

class _PhoneQueueState extends State<_PhoneQueue> {
  static const _rowHeight = 60.0;
  late final bool _history = widget.app.get('queueHistory');
  // Opens with the current song at the top: played songs (if shown) are above it.
  late final _scroll = ScrollController(initialScrollOffset: _history ? widget.app.engine!.index * _rowHeight : 0);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _note(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    final scheme = Theme.of(context).colorScheme;
    // A Scaffold of its own, so toasts show over the sheet instead of under it.
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListenableBuilder(
        listenable: app.engine!,
        builder: (context, _) {
          final engine = app.engine!;
          // Without history the list starts at the current song.
          final first = _history ? 0 : engine.index.clamp(0, engine.queue.length);
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
              child: Row(children: [
                Expanded(child: Text('Queue', style: PhoneText.titleLarge)),
                IconButton(icon: const Icon(Icons.casino_outlined), tooltip: 'Play random', onPressed: () => showPlayRandom(context, app)),
                AutoDjButton(app: app),
                IconButton(
                  isSelected: engine.shuffle,
                  color: engine.shuffle ? null : PhoneText.title,
                  tooltip: engine.shuffle ? 'Shuffle is on' : 'Shuffle is off',
                  style: engine.shuffle ? IconButton.styleFrom(backgroundColor: scheme.primaryContainer, foregroundColor: scheme.onPrimaryContainer) : null,
                  icon: const Icon(Icons.shuffle),
                  onPressed: () {
                    final on = !engine.shuffle;
                    engine.setShuffle(on);
                    _note(on ? 'Shuffle on: upcoming songs play in random order' : 'Shuffle off: upcoming songs back in order');
                  },
                ),
                IconButton(icon: const Icon(Icons.clear_all), tooltip: 'Clear upcoming', onPressed: engine.clearUpcoming),
              ]),
            ),
            Expanded(
              child: ReorderableListView.builder(
                scrollController: _scroll,
                buildDefaultDragHandles: false,
                itemExtent: _rowHeight,
                itemCount: engine.queue.length - first,
                onReorderItem: (from, to) => engine.move(from + first, to + first),
                itemBuilder: (context, row) {
                  final i = row + first;
                  final q = engine.queue[i];
                  final current = i == engine.index;
                  return Dismissible(
                    key: ValueKey('$i-${q.id}'),
                    direction: current ? DismissDirection.none : DismissDirection.horizontal,
                    onDismissed: (_) => engine.removeAt(i),
                    child: Opacity(
                      // Played songs, dimmed.
                      opacity: i < engine.index ? 0.55 : 1,
                      child: InkWell(
                        onTap: () => engine.jump(i),
                        child: SizedBox(
                          height: _rowHeight,
                          child: Row(children: [
                            const SizedBox(width: 16),
                            Cover(app, q.coverArt, size: 52),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(q.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelMedium.copyWith(color: current ? scheme.primary : null)),
                                Text('${q.artist} • ${fmtLength(q.duration)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: PhoneText.labelSmall),
                              ]),
                            ),
                            ReorderableDragStartListener(index: row, child: Padding(padding: const EdgeInsets.all(12), child: Icon(Icons.drag_handle, color: PhoneText.subtitle))),
                            const SizedBox(width: 4),
                          ]),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// Your devices and cast targets, as a bottom sheet (player and Home's cast button).
Future<void> showPhoneDevices(BuildContext context, AppState app) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 16), child: Center(child: DevicesList(app: app)))),
    );

/// Auto DJ on/off, plainly: a filled, tinted button while on, a bare outline while off, and a
/// short note each time it changes.
class AutoDjButton extends StatelessWidget {
  const AutoDjButton({super.key, required this.app, this.size});
  final AppState app;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = app.autoDj;
    final button = IconButton(
      iconSize: size,
      padding: size != null ? EdgeInsets.zero : null,
      color: on ? null : PhoneText.title,
      isSelected: on,
      tooltip: on ? 'Auto DJ is on' : 'Auto DJ is off',
      style: on ? IconButton.styleFrom(backgroundColor: scheme.primaryContainer, foregroundColor: scheme.onPrimaryContainer) : null,
      icon: const Icon(Icons.headphones_outlined),
      selectedIcon: const Icon(Icons.headphones),
      onPressed: () {
        app.set('autoDj', !on);
        if (!on) app.engine?.startAutoDj();
        ScaffoldMessenger.maybeOf(context)
          ?..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(on ? 'Auto DJ off' : 'Auto DJ on: it adds ${app.get<int>('autoDjCount')} similar songs as the queue runs out'),
            duration: const Duration(seconds: 2),
          ));
      },
    );
    // The mini player's compact size: a 36 dp tinted circle in a 44 dp slot.
    return size == null ? button : SizedBox.square(dimension: 44, child: Center(child: SizedBox.square(dimension: 36, child: button)));
  }
}
