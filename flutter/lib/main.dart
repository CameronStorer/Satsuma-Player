import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_service_mpris/audio_service_mpris.dart';
import 'package:media_kit/media_kit.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/desktop.dart';
import 'core/media_controls.dart';
import 'ui/pages.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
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

class _SatsumaAppState extends State<SatsumaApp> {
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    widget.app.onMessage = (m) => _messenger.currentState?.showSnackBar(SnackBar(content: Text(m)));
    // Coming back to the app: pick up a session another device played since.
    _lifecycle = AppLifecycleListener(onResume: () => widget.app.sync?.pickup());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Satsuma Player',
        scaffoldMessengerKey: _messenger,
        theme: satsumaTheme(),
        debugShowCheckedModeBanner: false,
        home: ListenableBuilder(
          listenable: widget.app,
          builder: (context, _) => widget.app.subsonic == null ? LoginPage(app: widget.app) : Shell(app: widget.app),
        ),
      );
}

