import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// The old Android app's fast scrollbar (FastScrollbar.java, layout_fast_scrollbar.xml): a thin
/// handle on the right that shows while scrolling; drag it to jump through the list, with a
/// bubble showing the letter of the row you are at.
class FastScroller extends StatefulWidget {
  const FastScroller({super.key, required this.controller, required this.itemCount, required this.label, required this.child});
  final ScrollController controller;
  final int itemCount;

  /// The bubble text for row [i], e.g. the first letter of its title.
  final String Function(int i) label;
  final Widget child;

  /// The first letter, upper case; '#' for anything that does not start with a letter.
  static String letter(String s) {
    final t = s.trimLeft();
    if (t.isEmpty) return '#';
    final c = t.characters.first.toUpperCase();
    return c.toLowerCase() != c ? c : '#';
  }

  @override
  State<FastScroller> createState() => _FastScrollerState();
}

class _FastScrollerState extends State<FastScroller> {
  static const _handleH = 32.0;
  bool _visible = false;
  bool _dragging = false;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_scrolled);
  }

  @override
  void didUpdateWidget(FastScroller old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_scrolled);
      widget.controller.addListener(_scrolled);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_scrolled);
    _hide?.cancel();
    super.dispose();
  }

  void _scrolled() {
    if (!_visible) setState(() => _visible = true);
    if (!_dragging) _scheduleHide();
    if (_dragging) setState(() {}); // move the bubble text along
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && !_dragging) setState(() => _visible = false);
    });
  }

  double get _fraction {
    final c = widget.controller;
    if (!c.hasClients || c.position.maxScrollExtent <= 0) return 0;
    return (c.offset / c.position.maxScrollExtent).clamp(0.0, 1.0);
  }

  void _jump(double y, double height) {
    final c = widget.controller;
    if (!c.hasClients) return;
    final f = ((y - _handleH / 2) / (height - _handleH)).clamp(0.0, 1.0);
    c.jumpTo(f * c.position.maxScrollExtent);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final h = box.maxHeight;
      final top = _fraction * (h - _handleH);
      final shown = (_visible || _dragging) && widget.itemCount > 30;
      final row = widget.itemCount == 0 ? 0 : (_fraction * (widget.itemCount - 1)).round();
      return Stack(children: [
        // Our handle replaces the platform scrollbar.
        ScrollConfiguration(behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false), child: widget.child),
        Positioned(
          key: const ValueKey('handle'),
          right: 0,
          top: 0,
          bottom: 0,
          width: 28,
          child: IgnorePointer(
            ignoring: !shown,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragStart: (d) {
                _hide?.cancel();
                setState(() => _dragging = true);
                _jump(d.localPosition.dy, h);
              },
              onVerticalDragUpdate: (d) => _jump(d.localPosition.dy, h),
              onVerticalDragEnd: (_) {
                setState(() => _dragging = false);
                _scheduleHide();
              },
              child: AnimatedOpacity(
                opacity: shown ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: Stack(children: [
                  Positioned(
                    right: 8,
                    top: top,
                    child: Container(
                      width: 4,
                      height: _handleH,
                      decoration: BoxDecoration(color: _dragging ? scheme.primary : scheme.primaryContainer, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                ]),
              ),
            ),
          ),
        ),
        // After the handle, so adding it never rebuilds the handle and ends the drag.
        if (shown && _dragging && widget.label(row).isNotEmpty)
          Positioned(
            right: 28,
            top: (top + _handleH - 88).clamp(0.0, h - 88),
            child: Container(
              width: 88,
              height: 88,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: const BorderRadius.only(topLeft: Radius.circular(44), topRight: Radius.circular(44), bottomLeft: Radius.circular(44)),
              ),
              child: FittedBox(child: Padding(padding: const EdgeInsets.all(12), child: Text(widget.label(row), style: TextStyle(fontSize: 48, color: scheme.onPrimary)))),
            ),
          ),
      ]);
    });
  }
}
