import 'dart:async';
import 'dart:io';
import 'dart:ui' show Rect, Size;

import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import 'app_state.dart';
import 'player.dart';

/// Desktop extras from the 1.2 app: a tray icon with playback controls, and closing the window
/// to the tray (setting). Media keys come from audio_service (SMTC on Windows, MPRIS on Linux).
class DesktopIntegration {
  DesktopIntegration(this.app) {
    instance = this;
  }
  final AppState app;

  /// The running integration, for the app menu's Quit.
  static DesktopIntegration? instance;
  TrayIcon? _tray;
  MenuItem? _playPause;

  static bool get supported => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  Future<void> start() async {
    // Small enough for a corner of the screen, big enough that the sidebar rail, a song list and
    // the player bar all fit.
    // (Not on the phone-layout test rig, SATSUMA_PHONE=1, which runs at phone size.)
    if (Platform.environment['SATSUMA_PHONE'] != '1') _window?.minimumSize = const Size(760, 520).toNative();
    _restoreBounds();
    // Closing the window hides it to the tray when that setting is on.
    _window?.addListener((event) {
      if (event is WindowMovedEvent || event is WindowResizedEvent || event is WindowMaximizedEvent || event is WindowRestoredEvent) {
        _boundsTimer?.cancel();
        _boundsTimer = Timer(const Duration(milliseconds: 500), _saveBounds);
      }
      if (event is! WindowCloseRequestedEvent || _exiting) return;
      event.request.cancel();
      if (!_quitting && _tray != null && app.get<bool>('closeToTray')) {
        _window?.hide();
      } else {
        _exit();
      }
    });

    final tray = _tray = TrayIcon.create();
    if (tray == null) return; // no tray host (e.g. GNOME without the AppIndicator extension)
    tray.icon = ImageAsset.fromAsset('assets/tray.png');
    tray.setTooltip('Satsuma Player');
    final menu = Menu.create()!;
    MenuItem item(String label, void Function() onClick) {
      final i = MenuItem.createWithLabelAndType(label, MenuItemType.normal)!;
      i.addListener((e) {
        if (e is MenuItemClickedEvent) onClick();
      });
      menu.addItem(i);
      return i;
    }

    item('Show Satsuma Player', show);
    menu.addSeparator();
    _playPause = item('Play', () => app.engine?.toggle());
    item('Next', () => app.engine?.next());
    item('Previous', () => app.engine?.previous());
    menu.addSeparator();
    item('Quit', quit);
    tray.setContextMenu(menu);
    tray.setContextMenuTrigger(ContextMenuTrigger.rightClicked);
    tray.addListener((e) {
      if (e is TrayIconClickedEvent) show();
    });
    tray.setVisible(true);
    _bindEngine();
    app.addListener(_bindEngine);
  }

  PlayerEngine? _engine;
  void _bindEngine() {
    if (identical(_engine, app.engine)) return;
    _engine?.removeListener(_updateMenu);
    _engine = app.engine;
    app.engine?.addListener(_updateMenu);
    _updateMenu();
  }

  void _updateMenu() {
    final label = app.engine?.playing == true ? 'Pause' : 'Play';
    if (_playPause?.label != label) _playPause?.label = label;
  }

  Window? get _window => WindowManager.instance.getCurrent();

  // Where the window was and how big, so it opens the same way next time (1.2 did).
  Timer? _boundsTimer;
  void _restoreBounds() {
    final w = _window;
    final saved = app.prefs.getString('windowBounds')?.split(',').map(double.tryParse).toList();
    if (w == null || Platform.environment['SATSUMA_PHONE'] == '1') return;
    if (saved != null && saved.length == 4 && !saved.contains(null) && saved[2]! >= 400 && saved[3]! >= 300 && saved[0]! > -200 && saved[1]! > -200) {
      final r = Rect.fromLTWH(saved[0]!, saved[1]!, saved[2]!, saved[3]!).toNative();
      w.bounds = r;
      // Some window systems place a new window after the first frame: put it back once more.
      Future<void>.delayed(const Duration(milliseconds: 300), () => w.bounds = r);
    }
    if (app.prefs.getBool('windowMaximized') ?? false) w.maximize();
  }

  void _saveBounds() {
    final w = _window;
    if (w == null || w.isMinimized || w.isFullScreen) return;
    app.prefs.setBool('windowMaximized', w.isMaximized);
    if (w.isMaximized) return; // keep the size it had before, for un-maximizing next time
    final r = w.bounds.toRect();
    app.prefs.setString('windowBounds', '${r.left},${r.top},${r.width},${r.height}');
  }
  bool _quitting = false;

  void show() {
    _window
      ?..show()
      ..focus();
  }

  void quit() {
    _quitting = true;
    _window?.close();
  }

  /// Closing for real: hide the window at once (so closing feels instant), stop playback and
  /// save where it stopped, remove the tray icon (Windows leaves a ghost icon otherwise), exit.
  bool _exiting = false;
  Future<void> _exit() async {
    _exiting = true;
    _saveBounds();
    _window?.hide();
    _tray?.setVisible(false);
    await app.shutdown().timeout(const Duration(seconds: 3), onTimeout: () {});
    exit(0);
  }
}
