import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:audio_service_mpris/audio_service_mpris.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart' show FontLoader;
import 'package:media_kit/media_kit.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/desktop.dart';
import 'core/media_controls.dart';
import 'core/smooth_wheel.dart';
import 'ui/pages.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/phone/phone_theme.dart';
import 'ui/widgets.dart' show isDesktop, phoneUi, showFavorites, showRatings, nativeAspectRatio, blurExplicit, coverRes, roundedCorners;

/// Linux: the release tarball carries libmpv in lib/ for systems without it. A system libmpv
/// still wins, since it matches the system's audio setup.
String? _bundledMpv() {
  if (!Platform.isLinux) return null;
  for (final name in const ['libmpv.so', 'libmpv.so.2', 'libmpv.so.1']) {
    try {
      DynamicLibrary.open(name);
      return null;
    } catch (_) {}
  }
  final bundled = '${File(Platform.resolvedExecutable).parent.path}/lib/libmpv.so.2';
  return File(bundled).existsSync() ? bundled : null;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Headphone media buttons arrive as key presses, which would switch Flutter to keyboard focus
  // rings and leave a grey highlight on the last tapped button (the play button). Phones never
  // show those.
  if (phoneUi) FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
  if (isDesktop && !phoneUi) SmoothWheel.install();
  MediaKit.ensureInitialized(libmpv: _bundledMpv());
  final app = await AppState.load();
  final desktop = DesktopIntegration.supported ? DesktopIntegration(app) : null;
  // Draw the first frame before the slower start-up work (media controls, tray), so the
  // window never sits blank while they load.
  runApp(SatsumaApp(app: app));
  if (Platform.isLinux) AudioServiceMpris.init(dBusName: 'satsuma', identity: 'Satsuma Player', onRaiseRequest: desktop?.show);
  // OS media controls everywhere: Android notification, macOS Now Playing, Windows SMTC, Linux MPRIS.
  try {
    final controls = await AudioService.init(
      builder: MediaControls.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.finsuma.flutter.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationOngoing: true,
        androidBrowsableRootExtras: {'android.media.browse.SEARCH_SUPPORTED': true}, // Android Auto voice search
      ),
    );
    final asked = app.prefs.getInt('bluetoothPlayAt');
    if (asked != null) {
      app.prefs.remove('bluetoothPlayAt');
      controls.playWhenReady(DateTime.fromMillisecondsSinceEpoch(asked));
    }
    controls.bind(app.engine);
    app.addListener(() => controls.bind(app.engine));
  } catch (e) {
    debugPrint('Media controls unavailable: $e');
  }
  try {
    await desktop?.start();
  } catch (e) {
    debugPrint('Tray unavailable: $e');
  }
}

class SatsumaApp extends StatefulWidget {
  const SatsumaApp({super.key, required this.app});
  final AppState app;
  @override
  State<SatsumaApp> createState() => _SatsumaAppState();
}

class _SatsumaAppState extends State<SatsumaApp> with WidgetsBindingObserver {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    widget.app.onMessage = (m) => _messenger.currentState?.showSnackBar(SnackBar(content: Text(m)));
    // Coming back to the app: pick up a session another device played since.
    _lifecycle = AppLifecycleListener(onResume: () => widget.app.sync?.pickup());
    widget.app.addListener(_themeChanged);
    WidgetsBinding.instance.addObserver(this);
    _theme = _themeKey();
  }

  @override
  void didChangePlatformBrightness() => _themeChanged();

  /// Settings > General > Theme (1.2's themes, system light/dark, accent color).
  String _applyDesktopTheme() {
    final app = widget.app;
    final light = app.get<bool>('followSystemTheme') && WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light;
    final id = app.get<String>(light ? 'appThemeLight' : 'appTheme');
    final accent = app.get<bool>('useThemeAccent') ? null : Color(app.get<int>('accentColor'));
    SatsumaColors.apply(appThemes[id] ?? appThemes['default-dark']!, accent: accent);
    final system = app.get<String>('systemFont').trim();
    final custom = app.get<String>('customFont');
    final family = 'custom-${custom.hashCode}';
    appFont = switch (app.get<String>('fontType')) {
      'system' when system.isNotEmpty => system,
      'custom' when _fonts.contains(family) => family,
      _ => app.get<String>('font'),
    };
    if (app.get<String>('fontType') == 'custom' && custom.isNotEmpty && !_fonts.contains(family)) _loadFont(custom, family);
    return '$id ${accent?.toARGB32()} $appFont';
  }

  /// Custom font files loaded so far (by family name).
  final _fonts = <String>{};

  Future<void> _loadFont(String path, String family) async {
    try {
      final bytes = await File(path).readAsBytes();
      await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      _fonts.add(family);
      _themeChanged();
    } catch (e) {
      widget.app.onMessage?.call('Could not load the font file: $e');
    }
  }

  String _theme = '';

  /// Rebuilds the app (new theme) only when a phone look setting changes.
  String _themeKey() {
    roundedCorners = !phoneUi || widget.app.get<bool>('phoneRounded');
    return phoneUi
      ? '${widget.app.get<bool>('phoneDynamicColor')}${widget.app.get<bool>('phoneAmoled')} ${_phoneLight()} ${widget.app.get<int>('phoneAccent')} ${widget.app.get<bool>('phoneRounded')} ${widget.app.get<String>('phoneFont')}'
      : _applyDesktopTheme();
  }

  /// The phone's Theme setting: Dark, Light, or the system's.
  bool _phoneLight() => switch (widget.app.get<String>('phoneThemeMode')) {
        'light' => true,
        'system' => WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light,
        _ => false,
      };

  void _themeChanged() {
    final t = _themeKey();
    if (t != _theme) {
      setState(() {});
      // Colors are read while building, so every widget builds again with the new ones.
      void rebuild(Element e) {
        e.markNeedsBuild();
        e.visitChildren(rebuild);
      }
      (context as Element).visitChildren(rebuild);
    }
    _theme = t;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.app.removeListener(_themeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  // Phones take the wallpaper colors (Material You), like the 1.2 Android app.
  Widget build(BuildContext context) => DynamicColorBuilder(
        builder: (light, dark) => MaterialApp(
            title: 'Satsuma Player',
            scaffoldMessengerKey: _messenger,
            theme: phoneUi
                ? phoneTheme(
                    widget.app.get<bool>('phoneDynamicColor') ? (_phoneLight() ? light : dark) : null,
                    amoled: widget.app.get<bool>('phoneAmoled'),
                    light: _phoneLight(),
                    accent: Color(widget.app.get<int>('phoneAccent')),
                    font: widget.app.get<String>('phoneFont') == 'system' ? null : widget.app.get<String>('phoneFont'),
                  )
                : satsumaTheme(),
            debugShowCheckedModeBanner: false,
            builder: (context, child) => isDesktop
                ? _Zoom(app: widget.app, child: child!)
                // Phone text size, on top of the system's own setting.
                : MediaQuery.withClampedTextScaling(
                    minScaleFactor: 0,
                    child: Builder(
                      builder: (context) => MediaQuery(
                        data: MediaQuery.of(context).copyWith(
                          textScaler: TextScaler.linear(MediaQuery.textScalerOf(context).scale(1) * widget.app.get<int>('phoneTextScale') / 100),
                        ),
                        child: child!,
                      ),
                    ),
                  ),
            home: ListenableBuilder(
              listenable: widget.app,
              builder: (context, _) => widget.app.subsonic == null ? LoginPage(app: widget.app) : Shell(app: widget.app),
            ),
          ),
      );
}


/// Settings > Zoom percentage (1.2's zoom factor): lays the app out at window size / zoom and
/// scales it to fit. Always wrapped, so changing the zoom keeps the app's state.
class _Zoom extends StatelessWidget {
  const _Zoom({required this.app, required this.child});
  final AppState app;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          showFavorites = app.get('showFavorites');
          showRatings = app.get('showRatings');
          nativeAspectRatio = app.get('nativeAspectRatio');
          blurExplicit = app.get('blurExplicit');
          coverRes = app.get('imageRes');
          final mq = MediaQuery.of(context);
          final size = mq.size / (app.get<int>('zoom').clamp(50, 300) / 100);
          return FittedBox(
            fit: BoxFit.fill,
            alignment: Alignment.topLeft,
            child: SizedBox.fromSize(size: size, child: MediaQuery(data: mq.copyWith(size: size), child: child)),
          );
        },
      );
}
