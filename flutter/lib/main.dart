import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:media_kit/media_kit.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/media_controls.dart';
import 'ui/library.dart';
import 'ui/pages.dart';
import 'ui/player_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final app = await AppState.load();
  MediaControls? controls;
  if (Platform.isAndroid || Platform.isMacOS) {
    controls = await AudioService.init(
      builder: MediaControls.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.finsuma.flutter.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationOngoing: true,
      ),
    );
    controls.bind(app.engine);
    app.addListener(() => controls!.bind(app.engine));
  }
  runApp(SatsumaApp(app: app));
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
        theme: ThemeData(colorSchemeSeed: Colors.orange, brightness: Brightness.dark),
        home: ListenableBuilder(
          listenable: widget.app,
          builder: (context, _) => widget.app.subsonic == null ? LoginPage(app: widget.app) : Shell(app: widget.app),
        ),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key, required this.app});
  final AppState app;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [HomePage(app: widget.app), LibraryPage(app: widget.app), SearchPage(app: widget.app), SettingsPage(app: widget.app)];
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _tab, children: pages)),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        MiniPlayer(app: widget.app),
        NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
            NavigationDestination(icon: Icon(Icons.library_music), label: 'Library'),
            NavigationDestination(icon: Icon(Icons.search), label: 'Search'),
            NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
          ],
        ),
      ]),
    );
  }
}
