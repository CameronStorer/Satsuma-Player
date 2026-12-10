import 'dart:math';
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' show PlaylistMode;
import 'package:remixicon/remixicon.dart';

import '../core/app_state.dart';
import 'devices.dart';
import 'theme.dart';
import 'widgets.dart';

/// The 1.2 desktop player bar (90 px): song on the left; stop, shuffle, previous, play, next,
/// repeat and Play random over the progress bar in the middle; rating and Auto DJ above the sleep
/// timer, player settings, lyrics, favorite, queue and volume on the right.
class PlayerBar extends StatelessWidget {
  const PlayerBar({super.key, required this.app, required this.panel, required this.onPanel, this.sidebarOpen = true});
  final AppState app;
  final String? panel;
  final void Function(String) onPanel;

  /// The cover's expand button moves the art into the sidebar, so it needs an open sidebar.
  final bool sidebarOpen;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    return Container(
      height: 90,
      // 1.2: border-top 1px of the theme border (white 10%) at half alpha.
      decoration: BoxDecoration(color: SatsumaColors.backgroundAlt, border: Border(top: BorderSide(color: SatsumaColors.divider))),
      child: ListenableBuilder(
        listenable: Listenable.merge([engine.withProgress, app]),
        builder: (context, _) {
          final s = engine.current;
          final total = engine.duration.inMilliseconds;
          final at = engine.position.inMilliseconds;
          // Narrow windows: a tighter middle, and the volume slider moves into a popover, so every
          // button still fits.
          final narrow = MediaQuery.sizeOf(context).width < 1000;
          final skips = app.get<bool>('skipButtons');
          final bs = app.get<int>('buttonSize').toDouble(); // 1.2 Player bar button size
          return Row(children: [
            // Left: cover and song.
            Expanded(
              flex: narrow ? 4 : 1,
              child: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Row(children: [
                  // 1.2: with the art expanded into the sidebar, the bar shows none.
                  if (!(sidebarOpen && app.get<bool>('sidebarArtButton') && app.get<bool>('sidebarArt'))) ...[
                    _BarCover(
                      app: app,
                      onTap: s == null || !app.get<bool>('playerBarFullscreen') ? null : () => onPanel('fullscreen'),
                      onExpand: s != null && sidebarOpen && app.get<bool>('sidebarArtButton') ? () => app.set('sidebarArt', true) : null,
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Flexible(child: Text(s?.title ?? '-', maxLines: 1, overflow: TextOverflow.ellipsis, style: _line(SatsumaColors.foreground))),
                        if (s != null)
                          Builder(
                            builder: (context) => InkWell(
                              borderRadius: BorderRadius.circular(3),
                              onTap: () {
                                final box = context.findRenderObject() as RenderBox;
                                showSongMenu(context, app, s, box.localToGlobal(Offset(0, box.size.height)));
                              },
                              child: Padding(padding: EdgeInsets.all(4), child: Icon(LucideIcons.ellipsisVertical, size: 12, color: SatsumaColors.foreground)),
                            ),
                          ),
                      ]),
                      const SizedBox(height: 4),
                      Text(s?.artist ?? '-', maxLines: 1, overflow: TextOverflow.ellipsis, style: _line(SatsumaColors.muted)),
                      if (s != null) ...[
                        const SizedBox(height: 4),
                        Text(s.album, maxLines: 1, overflow: TextOverflow.ellipsis, style: _line(SatsumaColors.muted)),
                      ],
                    ]),
                  ),
                ]),
              ),
            ),
            // Center: controls and progress.
            SizedBox(
              width: (narrow ? 244 : 300) + (skips ? 64 : 0) + max(0, bs - 15) * 10,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                const SizedBox(height: 4),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  BarButton(icon: RemixIcons.stop_fill, size: bs - 2, tooltip: 'Stop', onTap: engine.stop),
                  BarButton(size: bs, icon: LucideIcons.shuffle, tooltip: engine.shuffle ? 'Shuffle: on' : 'Shuffle: off', active: engine.shuffle, onTap: engine.toggleShuffle),
                  BarButton(size: bs, icon: RemixIcons.skip_back_fill, tooltip: 'Previous', onTap: engine.previous),
                  if (skips)
                    BarButton(
                      size: bs,
                      icon: RemixIcons.rewind_fill,
                      tooltip: 'Skip backward ${app.get<int>('skipBackSeconds')} s',
                      onTap: () => engine.seek(engine.position - Duration(seconds: app.get<int>('skipBackSeconds'))),
                    ),
                  const SizedBox(width: 2),
                  Tooltip(
                    message: engine.playing ? 'Pause' : 'Play',
                    child: Material(
                      color: SatsumaColors.foreground,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: engine.toggle,
                        child: SizedBox.square(
                          dimension: bs * 2.4,
                          child: Icon(engine.playing ? RemixIcons.pause_fill : RemixIcons.play_fill, size: bs + 3, color: SatsumaColors.background),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  if (skips)
                    BarButton(
                      size: bs,
                      icon: RemixIcons.speed_fill,
                      tooltip: 'Skip forward ${app.get<int>('skipForwardSeconds')} s',
                      onTap: () => engine.seek(engine.position + Duration(seconds: app.get<int>('skipForwardSeconds'))),
                    ),
                  BarButton(size: bs, icon: RemixIcons.skip_forward_fill, tooltip: 'Next', onTap: engine.next),
                  BarButton(size: bs, 
                    icon: engine.repeat == PlaylistMode.single ? RemixIcons.repeat_one_line : RemixIcons.repeat_2_line,
                    tooltip: switch (engine.repeat) { PlaylistMode.none => 'Repeat: off', PlaylistMode.loop => 'Repeat: all', _ => 'Repeat: one' },
                    active: engine.repeat != PlaylistMode.none,
                    onTap: engine.cycleRepeat,
                  ),
                  BarButton(size: bs, icon: RemixIcons.play_list_add_line, tooltip: 'Play random', onTap: () => showPlayRandom(context, app)),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  SizedBox(width: 40, child: Text(fmtTime(engine.position), textAlign: TextAlign.right, style: _time)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: app.get<String>('playerbarSlider') == 'waveform' && engine.current != null && engine.current!.url == null
                        ? WaveformBar(
                            app: app,
                            songId: engine.current!.id,
                            value: total > 0 ? (at / total).clamp(0.0, 1.0) : 0,
                            onChanged: total > 0 ? (v) => engine.seek(Duration(milliseconds: (v * total).round())) : null,
                          )
                        : BarSlider(
                            value: total > 0 ? (at / total).clamp(0.0, 1.0) : 0,
                            onChanged: total > 0 ? (v) => engine.seek(Duration(milliseconds: (v * total).round())) : null,
                          ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(width: 40, child: Text(fmtTime(engine.duration), style: _time)),
                ]),
              ]),
            ),
            // Right: rating and Auto DJ, then the buttons and volume.
            Expanded(
              flex: narrow ? 6 : 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  SizedBox(
                    height: 22,
                    child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      if (s != null)
                        Stars(rating: s.rating, size: 11, onRate: (r) {
                          final old = s.rating;
                          s.rating = r;
                          app.setRating(s.id, r, old);
                          engine.touch();
                        }),
                      const SizedBox(width: 12),
                      AutoDjButton(app: app),
                    ]),
                  ),
                  const Spacer(),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    _Popover(
                      builder: (context) => DevicesList(app: app),
                      child: (c) => BarButton(icon: LucideIcons.monitorSpeaker, size: 16, tooltip: 'Your devices', active: engine.cast != null, onTap: () => c.isOpen ? c.close() : c.open()),
                    ),
                    const SizedBox(width: 8),
                    SleepTimerButton(app: app),
                    const SizedBox(width: 8),
                    PlayerSettingsButton(app: app),
                    const SizedBox(width: 8),
                    BarButton(icon: LucideIcons.micVocal, size: 16, tooltip: 'Lyrics', active: panel == 'lyrics', onTap: () => onPanel('lyrics')),
                    if (showFavorites) const SizedBox(width: 8),
                    if (showFavorites) BarButton(
                      icon: s?.starred == true ? RemixIcons.heart_fill : LucideIcons.heart,
                      size: 16,
                      tooltip: s?.starred == true ? 'Remove from favorites' : 'Add to favorites',
                      active: s?.starred == true,
                      onTap: s == null
                          ? null
                          : () {
                              s.starred = !s.starred;
                              app.setStarred(s.id, s.starred);
                              engine.touch();
                            },
                    ),
                    const SizedBox(width: 8),
                    BarButton(
                      icon: panel == 'queue' ? LucideIcons.panelRightClose : LucideIcons.panelRightOpen,
                      size: 16,
                      tooltip: 'View queue',
                      onTap: () => onPanel('queue'),
                    ),
                    const SizedBox(width: 6),
                    if (narrow)
                      _Popover(
                        builder: (context) => ListenableBuilder(
                          listenable: engine,
                          builder: (context, _) => Row(mainAxisSize: MainAxisSize.min, children: [
                            BarButton(icon: engine.volume == 0 ? LucideIcons.volumeX : LucideIcons.volume2, size: 18, tooltip: engine.volume == 0 ? 'Unmute' : 'Mute', onTap: engine.toggleMute),
                            const SizedBox(width: 6),
                            SizedBox(width: 120, child: _wheelVolume(BarSlider(value: engine.volume / 100, onChanged: (v) => engine.setVolume(v * 100)))),
                          ]),
                        ),
                        child: (c) => BarButton(
                          icon: engine.volume == 0 ? LucideIcons.volumeX : engine.volume > 50 ? LucideIcons.volume2 : LucideIcons.volume1,
                          size: 18,
                          tooltip: 'Volume',
                          onTap: () => c.isOpen ? c.close() : c.open(),
                        ),
                      )
                    else ...[
                      BarButton(
                        icon: engine.volume == 0 ? LucideIcons.volumeX : engine.volume > 50 ? LucideIcons.volume2 : LucideIcons.volume1,
                        size: 18,
                        tooltip: engine.volume == 0 ? 'Unmute' : 'Mute',
                        onTap: engine.toggleMute,
                      ),
                      const SizedBox(width: 6),
                      SizedBox(width: app.get<int>('volumeWidth').toDouble(), child: _wheelVolume(BarSlider(value: engine.volume / 100, onChanged: (v) => engine.setVolume(v * 100)))),
                    ],
                  ]),
                  Spacer(),
                ]),
              ),
            ),
          ]);
        },
      ),
    );
  }

  /// 1.2: the mouse wheel over the volume slider changes the volume by the Volume wheel step.
  Widget _wheelVolume(Widget slider) => Listener(
        onPointerSignal: (e) {
          if (e is! PointerScrollEvent) return;
          final engine = app.engine!;
          final step = app.get<int>('volumeWheelStep').toDouble();
          engine.setVolume((engine.volume + (e.scrollDelta.dy < 0 ? step : -step)).clamp(0, 100));
        },
        child: slider,
      );

  static TextStyle _line(Color c) => TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c, height: 1.25);
  static TextStyle get _time => TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: SatsumaColors.muted);
}

/// A small icon button of the player bar: 32 px square, orange when [active].
class BarButton extends StatelessWidget {
  const BarButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.size = 15, this.active = false});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onTap,
          child: SizedBox.square(
            dimension: max(32, size + 14),
            child: Icon(icon, size: size, color: onTap == null ? SatsumaColors.muted : active ? SatsumaColors.primary : SatsumaColors.foreground),
          ),
        ),
      );
}

/// The 1.2 progress and volume bars: 8 px, rounded, grey track and light fill.
class BarSlider extends StatelessWidget {
  const BarSlider({super.key, required this.value, required this.onChanged});
  final double value;
  final ValueChanged<double>? onChanged;

  @override
  // No LayoutBuilder: the slider also sits in popover menus, which measure intrinsic sizes.
  Widget build(BuildContext context) => sliderSemantics(value, onChanged, Builder(builder: (context) {
        void at(Offset p) => onChanged?.call((p.dx / context.size!.width).clamp(0.0, 1.0));
        return MouseRegion(
          cursor: onChanged == null ? MouseCursor.defer : SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => at(d.localPosition),
            onHorizontalDragUpdate: (d) => at(d.localPosition),
            child: SizedBox(
              height: 16,
              child: Center(
                child: Container(
                  height: 8,
                  decoration: BoxDecoration(color: SatsumaColors.track, borderRadius: BorderRadius.circular(16)),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: value.clamp(0.0, 1.0),
                    child: Container(decoration: BoxDecoration(color: SatsumaColors.foreground, borderRadius: BorderRadius.circular(16))),
                  ),
                ),
              ),
            ),
          ),
        );
      }));
}

/// Screen readers and keyboard-less assistive tech: a 0-100 % slider, 5 % per step.
Widget sliderSemantics(double value, ValueChanged<double>? onChanged, Widget child) => Semantics(
      slider: true,
      enabled: onChanged != null,
      value: '${(value.clamp(0.0, 1.0) * 100).round()}%',
      increasedValue: '${((value + 0.05).clamp(0.0, 1.0) * 100).round()}%',
      decreasedValue: '${((value - 0.05).clamp(0.0, 1.0) * 100).round()}%',
      onIncrease: onChanged == null ? null : () => onChanged((value + 0.05).clamp(0.0, 1.0)),
      onDecrease: onChanged == null ? null : () => onChanged((value - 0.05).clamp(0.0, 1.0)),
      child: child,
    );

/// 1.2's waveform seek bar (Playerbar slider: Waveform). The Satsuma server makes the peaks;
/// until they arrive, or without a server, it is the plain bar.
class WaveformBar extends StatefulWidget {
  const WaveformBar({super.key, required this.app, required this.songId, required this.value, required this.onChanged});
  final AppState app;
  final String songId;
  final double value;
  final ValueChanged<double>? onChanged;

  @override
  State<WaveformBar> createState() => _WaveformBarState();
}

class _WaveformBarState extends State<WaveformBar> {
  static final _peaks = <String, List<double>?>{};

  void _load() {
    final id = widget.songId;
    if (_peaks.containsKey(id)) return;
    _peaks[id] = null;
    if (_peaks.length > 200) _peaks.remove(_peaks.keys.first);
    widget.app.hub?.waveform(id).then((p) {
      _peaks[id] = p;
      if (mounted) setState(() {});
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(WaveformBar old) {
    super.didUpdateWidget(old);
    if (old.songId != widget.songId) _load();
  }

  @override
  Widget build(BuildContext context) {
    final peaks = _peaks[widget.songId];
    if (peaks == null || peaks.isEmpty) return BarSlider(value: widget.value, onChanged: widget.onChanged);
    return sliderSemantics(widget.value, widget.onChanged, Builder(builder: (context) {
      void at(Offset p) => widget.onChanged?.call((p.dx / context.size!.width).clamp(0.0, 1.0));
      return MouseRegion(
        cursor: widget.onChanged == null ? MouseCursor.defer : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => at(d.localPosition),
          onHorizontalDragUpdate: (d) => at(d.localPosition),
          child: SizedBox(
            height: 22,
            child: CustomPaint(painter: _WavePainter(peaks, widget.value, SatsumaColors.foreground, SatsumaColors.track), size: Size.infinite),
          ),
        ),
      );
    }));
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.peaks, this.value, this.played, this.rest);
  final List<double> peaks;
  final double value;
  final Color played, rest;

  @override
  void paint(Canvas canvas, Size size) {
    final bars = max(1, min(peaks.length, size.width ~/ 3));
    final w = size.width / bars;
    final on = Paint()..color = played;
    final off = Paint()..color = rest;
    for (var i = 0; i < bars; i++) {
      final p = peaks[(i * peaks.length / bars).floor()];
      final h = max(2.0, p * size.height);
      final x = i * w;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, (size.height - h) / 2, max(1.0, w - 1), h), const Radius.circular(1)),
        (x + w / 2) / size.width <= value ? on : off,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.value != value || old.peaks != peaks || old.played != played;
}

/// The player bar's 60 px cover; on hover, 1.2's expand button (art into the sidebar).
class _BarCover extends StatefulWidget {
  const _BarCover({required this.app, required this.onTap, required this.onExpand});
  final AppState app;
  final VoidCallback? onTap;
  final VoidCallback? onExpand;

  @override
  State<_BarCover> createState() => _BarCoverState();
}

class _BarCoverState extends State<_BarCover> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.app.engine!.current;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Stack(children: [
        Clickable(
          onTap: widget.onTap,
          child: s == null
              ? Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(color: const Color(0xFF878787).withValues(alpha: 0.4), borderRadius: BorderRadius.circular(5)),
                  child: Icon(LucideIcons.music, size: 15, color: SatsumaColors.foreground),
                )
              : Cover(widget.app, s.coverArt, size: 60, radius: 5),
        ),
        if (_hover && widget.onExpand != null)
          Positioned(
            top: 2,
            right: 2,
            child: Tooltip(
              message: 'Expand',
              child: Material(
                color: const Color(0xCC000000),
                borderRadius: BorderRadius.circular(6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: widget.onExpand,
                  child: const SizedBox.square(dimension: 20, child: Icon(RemixIcons.arrow_up_s_line, size: 18, color: Colors.white)),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Panels that open above the player bar (Auto DJ, player settings, sleep timer).
class _Popover extends StatelessWidget {
  const _Popover({required this.builder, required this.child});
  final Widget Function(BuildContext context) builder;
  final Widget Function(MenuController c) child;

  @override
  Widget build(BuildContext context) => MenuAnchor(
        alignmentOffset: const Offset(0, -8),
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(SatsumaColors.raised),
          padding: WidgetStatePropertyAll(EdgeInsets.all(8)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(5)), side: BorderSide(color: SatsumaColors.divider))),
        ),
        menuChildren: [Builder(builder: builder)],
        builder: (context, c, _) => child(c),
      );
}

/// "AUTO DJ" in orange when on; opens the 1.2 Auto DJ panel.
class AutoDjButton extends StatelessWidget {
  const AutoDjButton({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => _Popover(
        builder: (context) => ListenableBuilder(listenable: app, builder: (context, _) => _AutoDjPanel(app: app)),
        child: (c) => InkWell(
          onTap: () => c.isOpen ? c.close() : c.open(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            child: Text('AUTO DJ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, letterSpacing: 0.3, color: app.autoDj ? SatsumaColors.primary : SatsumaColors.foreground)),
          ),
        ),
      );
}

class _AutoDjPanel extends StatelessWidget {
  const _AutoDjPanel({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final albums = app.get<String>('autoDjMode') == 'albums';
    return SizedBox(
      width: 400,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Paper(children: [_Option('Enable Auto DJ', control: Switch(value: app.autoDj, onChanged: (v) => app.set('autoDj', v)))]),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [ButtonSegment(value: 'songs', label: Text('Songs')), ButtonSegment(value: 'albums', label: Text('Albums'))],
          selected: {app.get<String>('autoDjMode')},
          onSelectionChanged: (v) => app.set('autoDjMode', v.first),
        ),
        const SizedBox(height: 8),
        _Paper(children: [
          _Option(
            albums ? 'Album selection mode' : 'Song selection mode',
            control: DropdownButton<String>(
              value: app.get<String>('autoDjSource'),
              underline: const SizedBox(),
              items: const [DropdownMenuItem(value: 'similar', child: Text('Similar')), DropdownMenuItem(value: 'library_random', child: Text('Random'))],
              onChanged: (v) => app.set('autoDjSource', v!),
            ),
          ),
          _Option(
            'Item count',
            description: 'The number of items attempted to be added to the queue',
            control: _Stepper(value: app.get<int>('autoDjCount'), min: 1, max: 50, onChanged: (v) => app.set('autoDjCount', v)),
          ),
          _Option(
            'Timing',
            description: 'The number of songs remaining in the queue before auto DJ is triggered',
            control: SizedBox(
              width: 150,
              child: Slider(value: app.get<int>('autoDjTiming').toDouble(), min: 1, max: 5, divisions: 4, label: '${app.get<int>('autoDjTiming')}', onChanged: (v) => app.set('autoDjTiming', v.round())),
            ),
          ),
        ]),
        const SizedBox(height: 8),
        _Paper(children: [
          _Option(
            'Allow duplicates',
            description: 'Allow songs or albums already in the queue to be added again by Auto DJ',
            control: Switch(value: app.get('allowRepeats'), onChanged: (v) => app.set('allowRepeats', v)),
          ),
          _Option(
            'Only similar',
            description: 'Only add items that are similar to the triggering song',
            control: Switch(value: app.get('onlySimilar'), onChanged: (v) => app.set('onlySimilar', v)),
          ),
          _Option(
            'Smooth transitions',
            description: 'Blend Auto DJ songs into each other',
            control: Switch(value: app.get('smoothTransitions'), onChanged: (v) => app.set('smoothTransitions', v)),
          ),
        ]),
      ]),
    );
  }
}

/// The 1.2 player settings popover (sliders icon): crossfade and playback speed.
class PlayerSettingsButton extends StatelessWidget {
  const PlayerSettingsButton({super.key, required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) => _Popover(
        builder: (context) => ListenableBuilder(
          listenable: Listenable.merge([app, app.engine!]),
          builder: (context, _) => SizedBox(
            width: 360,
            child: _Paper(children: [
              _Option(
                'Crossfade duration',
                description: app.crossfade == 0 ? 'Off (gapless)' : '${app.crossfade} s',
                control: SizedBox(
                  width: 150,
                  child: Slider(value: app.crossfade.toDouble(), max: 15, divisions: 15, label: '${app.crossfade}', onChanged: (v) => app.set('crossfade', v.round())),
                ),
              ),
              _Option(
                'Playback speed',
                description: '${app.engine!.rate.toStringAsFixed(2)}x',
                control: SizedBox(
                  width: 150,
                  child: Slider(value: app.engine!.rate.clamp(0.5, 2), min: 0.5, max: 2, divisions: 30, onChanged: (v) => app.engine!.setRate(double.parse(v.toStringAsFixed(2)))),
                ),
              ),
              // 1.2's pitch buttons: with pitch not preserved, speed steps by semitones (or cents).
              if (!app.get<bool>('preservePitch')) _PitchControls(app: app),
              _Option(
                'Preserve pitch',
                control: Transform.scale(
                  scale: 0.7,
                  child: Switch(
                    value: app.get('preservePitch'),
                    inactiveThumbColor: SatsumaColors.foreground,
                    inactiveTrackColor: SatsumaColors.track,
                    trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
                    onChanged: (v) => app.set('preservePitch', v),
                  ),
                ),
              ),
            ]),
          ),
        ),
        child: (c) => BarButton(icon: LucideIcons.slidersHorizontal, size: 16, tooltip: 'Player settings', onTap: () => c.isOpen ? c.close() : c.open()),
      );
}

class _PitchControls extends StatelessWidget {
  const _PitchControls({required this.app});
  final AppState app;

  @override
  Widget build(BuildContext context) {
    final engine = app.engine!;
    final st = 12 * log(engine.rate) / ln2;
    void step(double d) => engine.setRate(pow(2, (st + d) / 12).toDouble().clamp(0.25, 4));
    Widget b(String label, double d) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: Material(
              color: SatsumaColors.border,
              borderRadius: BorderRadius.circular(4),
              child: InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => step(d),
                child: SizedBox(height: 26, child: Center(child: Text(label, style: const TextStyle(fontSize: 12)))),
              ),
            ),
          ),
        );
    final micro = app.get<bool>('microtonalPitch');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(children: [
        b('-1st', -1),
        if (micro) b('-10ct', -0.1),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Text(
            '${engine.rate.toStringAsFixed(2)}x ${st.abs() < 0.005 ? '±' : st > 0 ? '+' : ''}${st.toStringAsFixed(2)}st',
            style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
          ),
        ),
        if (micro) b('+10ct', 0.1),
        b('+1st', 1),
      ]),
    );
  }
}

/// The 1.2 sleep timer menu.
class SleepTimerButton extends StatelessWidget {
  const SleepTimerButton({super.key, required this.app});
  final AppState app;

  static const _minutes = [5, 10, 15, 30, 45, 60, 120, 180, 240];

  @override
  Widget build(BuildContext context) {
    final timer = app.sleepTimer!;
    return ListenableBuilder(
      listenable: timer,
      builder: (context, _) => MenuAnchor(
        alignmentOffset: const Offset(0, -8),
        menuChildren: [
          if (timer.active) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Text(
                timer.mode == 'timed' ? '${fmtTime(timer.remaining)} remaining' : timer.mode == 'endOfSong' ? 'End of current song' : 'End of current album',
                style: mutedText(context, size: 12),
              ),
            ),
            MenuItemButton(onPressed: timer.cancel, child: const Text('Cancel timer')),
            const Divider(),
          ],
          MenuItemButton(onPressed: () => timer.start('endOfSong'), child: const Text('End of current song')),
          MenuItemButton(onPressed: () => timer.start('endOfAlbum'), child: const Text('End of current album')),
          for (final m in _minutes) MenuItemButton(onPressed: () => timer.start('timed', minutes: m), child: Text(m < 60 ? '$m min' : '${m ~/ 60} hr')),
        ],
        builder: (context, c, _) => BarButton(
          icon: timer.active ? LucideIcons.timer : LucideIcons.timerOff,
          size: 16,
          active: timer.active,
          tooltip: 'Sleep timer',
          onTap: () => c.isOpen ? c.close() : c.open(),
        ),
      ),
    );
  }
}

/// The 1.2 "Play random" dialog: random songs or albums, optionally by genre and years.
Future<void> showPlayRandom(BuildContext context, AppState app) => showDialog(context: context, builder: (_) => _PlayRandom(app: app));

class _PlayRandom extends StatefulWidget {
  const _PlayRandom({required this.app});
  final AppState app;

  @override
  State<_PlayRandom> createState() => _PlayRandomState();
}

class _PlayRandomState extends State<_PlayRandom> {
  String _kind = 'songs';
  int _count = 50;
  final _from = TextEditingController();
  final _to = TextEditingController();
  String? _genre;
  List<String> _genres = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    widget.app.subsonic!.genres().then((g) {
      if (mounted) setState(() => _genres = [for (final x in g) x.name]..sort());
    }, onError: (_) {});
  }

  Future<void> _play(String how) async {
    setState(() => _busy = true);
    final sub = widget.app.subsonic!;
    final engine = widget.app.engine!;
    try {
      final from = int.tryParse(_from.text), to = int.tryParse(_to.text);
      final songs = _kind == 'songs'
          ? await sub.random(size: _count, genre: _genre, fromYear: from, toYear: to)
          : [
              for (final a in await sub.albums(_genre != null ? 'byGenre' : (from != null || to != null ? 'byYear' : 'random'), size: _count, extra: {
                'genre': ?_genre,
                if (_genre == null && (from != null || to != null)) ...{'fromYear': '${from ?? 0}', 'toYear': '${to ?? 3000}'},
              }))
                ...await sub.albumSongs(a.id),
            ];
      if (_kind == 'albums' && _genre != null) songs.shuffle();
      if (songs.isEmpty) return;
      switch (how) {
        case 'now':
          await engine.setQueue(songs, 0);
        case 'next':
          await engine.addNext(songs);
        default:
          await engine.append(songs);
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Play random'),
        content: SizedBox(
          width: 400,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Random picks', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [ButtonSegment(value: 'songs', label: Text('Songs')), ButtonSegment(value: 'albums', label: Text('Albums'))],
              selected: {_kind},
              onSelectionChanged: (v) => setState(() {
                _kind = v.first;
                _count = _kind == 'songs' ? 50 : 5;
              }),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: Text(_kind == 'songs' ? 'How many songs?' : 'How many albums?', style: const TextStyle(fontSize: 13))),
              _Stepper(value: _count, min: 1, max: 500, onChanged: (v) => setState(() => _count = v)),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: TextField(controller: _from, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'From year'))),
              const SizedBox(width: 12),
              Expanded(child: TextField(controller: _to, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'To year'))),
            ]),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: _genre,
              decoration: const InputDecoration(labelText: 'Genre'),
              items: [const DropdownMenuItem(value: null, child: Text('Any')), for (final g in _genres) DropdownMenuItem(value: g, child: Text(g))],
              onChanged: (v) => setState(() => _genre = v),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: _busy ? null : () => _play('last'), child: const Text('Add to end')),
          TextButton(onPressed: _busy ? null : () => _play('next'), child: const Text('Play next')),
          FilledButton(onPressed: _busy ? null : () => _play('now'), child: const Text('Play')),
        ],
      );
}

class _Paper extends StatelessWidget {
  const _Paper({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(color: SatsumaColors.surface, borderRadius: BorderRadius.circular(8)),
        child: Column(children: children),
      );
}

class _Option extends StatelessWidget {
  const _Option(this.label, {required this.control, this.description});
  final String label;
  final String? description;
  final Widget control;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
              if (description != null) Text(description!, style: mutedText(context, size: 12)),
            ]),
          ),
          const SizedBox(width: 12),
          control,
        ]),
      );
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.min, required this.max, required this.onChanged});
  final int value, min, max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: SatsumaColors.divider, borderRadius: BorderRadius.circular(4)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(visualDensity: VisualDensity.compact, iconSize: 14, icon: const Icon(LucideIcons.minus), onPressed: value > min ? () => onChanged(value - 1) : null),
          SizedBox(width: 32, child: Text('$value', textAlign: TextAlign.center, style: const TextStyle(fontSize: 13))),
          IconButton(visualDensity: VisualDensity.compact, iconSize: 14, icon: const Icon(LucideIcons.plus), onPressed: value < max ? () => onChanged(value + 1) : null),
        ]),
      );
}
