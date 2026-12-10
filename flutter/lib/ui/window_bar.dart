import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:remixicon/remixicon.dart';
import 'package:window_manager/window_manager.dart';

import '../core/app_state.dart';
import '../core/desktop.dart';
import 'theme.dart';

/// Which window bar to draw: 'windows', 'macos' or 'native' (the system's own frame).
/// 1.2's defaults: its own bar on Windows and macOS, the system frame on Linux.
String windowBarStyle(AppState app) {
  final v = app.get<String>('windowBar');
  if (v != 'auto') return v;
  return Platform.isWindows ? 'windows' : Platform.isMacOS ? 'macos' : 'native';
}

/// The window title, as 1.2 writes it: "(Paused) (3 / 12) Song - Artist - Satsuma Player".
String windowTitle(AppState app) {
  final e = app.engine;
  final s = e?.current;
  final private = app.privateMode ? ' (Private mode)' : '';
  if (e == null || s == null || e.queue.isEmpty) return 'Satsuma Player$private';
  final paused = e.playing ? '' : '(Paused) ';
  return '$paused(${e.index + 1} / ${e.queue.length}) ${s.title} - ${s.artist} - Satsuma Player$private';
}

/// 1.2's own window bar (30 px): the app icon and title, dragging moves the window, double click
/// maximizes; Windows-style buttons on the right, or room for the macOS buttons on the left. It
/// also keeps the system title (taskbar) in step.
class WindowBar extends StatefulWidget {
  const WindowBar({super.key, required this.app});
  final AppState app;

  @override
  State<WindowBar> createState() => _WindowBarState();
}

class _WindowBarState extends State<WindowBar> {
  Window? get _window => WindowManager.instance.getCurrent();
  String? _style;
  String? _title;

  void _sync() {
    final window = _window;
    if (window == null) return;
    final style = windowBarStyle(widget.app);
    if (style != _style) {
      _style = style;
      window.titleBarStyle = style == 'native' ? TitleBarStyle.normal : TitleBarStyle.hidden;
    }
    final title = windowTitle(widget.app);
    if (title != _title) {
      _title = title;
      window.title = title;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.app, if (widget.app.engine != null) widget.app.engine!]),
        builder: (context, _) {
          if (!DesktopIntegration.supported) return const SizedBox.shrink();
          WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
          final style = windowBarStyle(widget.app);
          if (style == 'native') return const SizedBox.shrink();
          final title = Text(windowTitle(widget.app), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: SatsumaColors.foreground));
          return Container(
            height: 30,
            decoration: BoxDecoration(color: SatsumaColors.background, border: Border(bottom: BorderSide(color: SatsumaColors.divider))),
            child: Row(children: [
              if (style == 'macos') const SizedBox(width: 76), // the system's traffic lights
              Expanded(
                child: DragToMoveArea(
                  child: Padding(
                    padding: EdgeInsets.only(left: style == 'macos' ? 0 : 16),
                    child: Row(mainAxisAlignment: style == 'macos' ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
                      if (style == 'windows') ...[Image.asset('assets/icon.png', width: 16, height: 16), const SizedBox(width: 8)],
                      Flexible(child: title),
                    ]),
                  ),
                ),
              ),
              if (style == 'windows') ...[
                _Button(icon: RemixIcons.subtract_line, size: 19, onTap: () => _window?.minimize()),
                _Button(icon: RemixIcons.checkbox_blank_line, size: 13, onTap: () {
                  final w = _window;
                  if (w == null) return;
                  w.isMaximized ? w.unmaximize() : w.maximize();
                }),
                _Button(icon: RemixIcons.close_line, size: 19, close: true, onTap: () => _window?.close()),
              ],
            ]),
          );
        },
      );
}

class _Button extends StatefulWidget {
  const _Button({required this.icon, required this.size, required this.onTap, this.close = false});
  final IconData icon;
  final double size;
  final VoidCallback onTap;
  final bool close;

  @override
  State<_Button> createState() => _ButtonState();
}

class _ButtonState extends State<_Button> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 44,
            height: 30,
            color: _hover ? (widget.close ? const Color(0xFFE81123) : const Color(0x4D7D7D7D)) : Colors.transparent,
            child: Icon(widget.icon, size: widget.size, color: SatsumaColors.foreground),
          ),
        ),
      );
}
