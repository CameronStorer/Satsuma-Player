import 'dart:io';
import 'dart:math';

import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hub.dart';
import 'player.dart';
import 'subsonic.dart';
import 'sync.dart';

/// The signed-in session and the app's few settings.
class AppState extends ChangeNotifier {
  AppState(this._prefs);

  static Future<AppState> load() async {
    final state = AppState(await SharedPreferences.getInstance());
    state._restore();
    return state;
  }

  final SharedPreferences _prefs;
  Subsonic? subsonic;
  Hub? hub;
  PlayerEngine? engine;
  DeviceSync? sync;
  void Function(String message)? onMessage;

  /// Bumped when playlists change, so lists showing them reload.
  final library = ValueNotifier(0);
  void libraryChanged() => library.value++;

  String get hubUrl => _prefs.getString('hubUrl') ?? '';
  String get hubToken => _prefs.getString('hubToken') ?? '';
  bool get liveSync => _prefs.getBool('liveSync') ?? true;
  bool get autoDj => _prefs.getBool('autoDj') ?? false;
  bool get smoothTransitions => _prefs.getBool('smoothTransitions') ?? true;
  int get crossfade => _prefs.getInt('crossfade') ?? 0;
  String get replayGain => _prefs.getString('replayGain') ?? 'track';

  /// Streaming quality in kbps per network (0 = original).
  int get wifiBitRate => _prefs.getInt('wifiBitRate') ?? 0;
  int get mobileBitRate => _prefs.getInt('mobileBitRate') ?? 0;
  bool _onMobile = false;
  StreamSubscription? _network;

  String get deviceId {
    var id = _prefs.getString('deviceId');
    if (id == null) {
      final r = Random.secure();
      id = 'flutter-${List.generate(12, (_) => r.nextInt(16).toRadixString(16)).join()}';
      _prefs.setString('deviceId', id);
    }
    return id;
  }

  String get deviceName {
    if (kIsWeb) return 'Web player';
    if (Platform.isAndroid) return 'Satsuma (Android)';
    if (Platform.isWindows) return 'Satsuma (Windows)';
    if (Platform.isMacOS) return 'Satsuma (Mac)';
    return 'Satsuma (Linux)';
  }

  void _restore() {
    final server = _prefs.getString('server');
    final user = _prefs.getString('user');
    final token = _prefs.getString('token');
    final salt = _prefs.getString('salt');
    if (server != null && user != null && token != null && salt != null) {
      _start(Subsonic(server: server, user: user, token: token, salt: salt));
    }
  }

  Future<void> login(String server, String user, String password) async {
    final client = await Subsonic.login(server, user, password);
    await _prefs.setString('server', client.server);
    await _prefs.setString('user', client.user);
    await _prefs.setString('token', client.token);
    await _prefs.setString('salt', client.salt);
    _start(client);
    notifyListeners();
  }

  Future<void> logout() async {
    sync?.stop();
    engine?.dispose();
    subsonic = hub = engine = sync = null;
    for (final k in ['server', 'user', 'token', 'salt']) {
      await _prefs.remove(k);
    }
    notifyListeners();
  }

  void _start(Subsonic client) {
    subsonic = client;
    hub = Hub(client, base: hubUrl, token: hubToken);
    engine = PlayerEngine(subsonic: client, hub: hub!, deviceId: deviceId)
      ..autoDj = autoDj
      ..smoothTransitions = smoothTransitions
      ..crossfade = crossfade
      ..maxBitRate = _bitRate;
    engine!.setReplayGain(replayGain);
    _network ??= Connectivity().onConnectivityChanged.listen((r) {
      _onMobile = r.contains(ConnectivityResult.mobile) && !r.contains(ConnectivityResult.wifi) && !r.contains(ConnectivityResult.ethernet);
      engine?.maxBitRate = _bitRate;
    }, onError: (_) {}); // no network service (some Linux setups): treat as Wi-Fi
    sync = DeviceSync(engine: engine!, hub: hub!, subsonic: client, deviceId: deviceId, deviceName: deviceName)
      ..enabled = liveSync
      ..onMessage = (m) => onMessage?.call(m);
    engine!.onStateChange = sync!.onEngineChange;
    sync!.start();
    _pullSharedSettings();
  }

  /// Auto DJ settings are shared with the other apps through the hub.
  Future<void> _pullSharedSettings() async {
    final remote = (await hub?.settings())?['autoDJ'];
    if (remote is! Map) return;
    if (remote['enabled'] is bool) await setAutoDj(remote['enabled'] as bool, share: false);
    if (remote['smoothTransitions'] is bool) await setSmooth(remote['smoothTransitions'] as bool, share: false);
  }

  Future<void> _share() async {
    final remote = (await hub?.settings())?['autoDJ'];
    await hub?.putSettings({
      'autoDJ': {...(remote is Map ? remote : const {}), 'enabled': autoDj, 'smoothTransitions': smoothTransitions},
    });
  }

  Future<void> setAutoDj(bool on, {bool share = true}) async {
    await _prefs.setBool('autoDj', on);
    engine?.setAutoDj(on);
    if (share) _share();
    notifyListeners();
  }

  Future<void> setSmooth(bool on, {bool share = true}) async {
    await _prefs.setBool('smoothTransitions', on);
    engine?.smoothTransitions = on;
    if (share) _share();
    notifyListeners();
  }

  int get _bitRate => _onMobile ? mobileBitRate : wifiBitRate;

  /// Applies to songs queued from now on.
  Future<void> setBitRate({int? wifi, int? mobile}) async {
    if (wifi != null) await _prefs.setInt('wifiBitRate', wifi);
    if (mobile != null) await _prefs.setInt('mobileBitRate', mobile);
    engine?.maxBitRate = _bitRate;
    notifyListeners();
  }

  Future<void> setCrossfade(int seconds) async {
    await _prefs.setInt('crossfade', seconds);
    engine?.crossfade = seconds;
    notifyListeners();
  }

  Future<void> setReplayGain(String mode) async {
    await _prefs.setString('replayGain', mode);
    await engine?.setReplayGain(mode);
    notifyListeners();
  }

  Future<void> setLiveSync(bool on) async {
    await _prefs.setBool('liveSync', on);
    sync?.enabled = on;
    notifyListeners();
  }

  /// Satsuma server address and token; empty means the music server address + /finsuma with Navidrome login.
  Future<void> setHub(String url, String token) async {
    await _prefs.setString('hubUrl', url.trim());
    await _prefs.setString('hubToken', token.trim());
    final client = subsonic;
    if (client != null) {
      sync?.stop();
      engine?.dispose();
      _start(client);
    }
    notifyListeners();
  }
}
