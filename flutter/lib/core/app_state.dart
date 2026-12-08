import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'download_jobs.dart';
import 'hub.dart';
import 'lyrics.dart';
import 'navidrome.dart';
import 'offline.dart';
import 'player.dart';
import 'sleep_timer.dart';
import 'subsonic.dart';
import 'sync.dart';

/// The signed-in session and the app's few settings.
class AppState extends ChangeNotifier {
  AppState(this._prefs);

  static Future<AppState> load() async {
    final state = AppState(await SharedPreferences.getInstance());
    state._supportDir = (await getApplicationSupportDirectory()).path;
    state._restore();
    return state;
  }

  final SharedPreferences _prefs;
  Subsonic? subsonic;
  Hub? hub;
  NavidromeApi? navidrome;
  PlayerEngine? engine;
  LyricsService? lyrics;
  OfflineStore? offline;
  DownloadJobs? downloads;
  SleepTimer? sleepTimer;
  String _supportDir = '';
  DeviceSync? sync;
  void Function(String message)? onMessage;

  /// Bumped when playlists change, so lists showing them reload.
  final library = ValueNotifier(0);
  void libraryChanged() => library.value++;

  bool get privateMode => engine?.privateMode ?? false;

  /// Private mode for this session: no play history and no device status sent to the hub.
  void setPrivateMode(bool on) {
    engine?.privateMode = on;
    onMessage?.call(on ? 'Private mode on: plays stay out of your history and other devices' : 'Private mode off');
    notifyListeners();
  }

  String get hubUrl => _prefs.getString('hubUrl') ?? '';
  String get hubToken => _prefs.getString('hubToken') ?? '';
  bool get liveSync => _prefs.getBool('liveSync') ?? true;

  /// Settings that follow you across devices through the hub: local key -> (hub group, hub key,
  /// default). Auto DJ uses the 1.2 apps' names, so all apps read the same values.
  static const shared = <String, (String, String, Object)>{
    'autoDj': ('autoDJ', 'enabled', false),
    'smoothTransitions': ('autoDJ', 'smoothTransitions', true),
    'autoDjMode': ('autoDJ', 'mode', 'songs'),
    'autoDjSource': ('autoDJ', 'songStrategy', 'similar'),
    'onlySimilar': ('autoDJ', 'onlySimilar', false),
    'allowRepeats': ('autoDJ', 'allowDuplicates', false),
    'autoDjCount': ('autoDJ', 'itemCount', 5),
    'autoDjTiming': ('autoDJ', 'timing', 1),
    'crossfade': ('playback', 'crossfade', 0),
    'replayGain': ('playback', 'replayGain', 'track'),
    'scrobble': ('playback', 'scrobble', true),
    'theme': ('appearance', 'theme', 'dark'),
  };

  /// Settings that stay on this device.
  static const local = <String, Object>{
    'closeToTray': false,
    'homeCarousel': true,
    'externalLinks': true,
    'sidebarPlaylists': true,
    'sidebarExtra': '',
    'radioCount': 50,
    'scrobblePercent': 50,
    'scrobbleSeconds': 240,
    // Playlists page (1.2's list settings).
    'playlistGrid': false,
    'playlistImage': true,
    'playlistRatings': false,
    'playlistSize': 'default',
    'playlistPerRow': 0, // 0: as many as fit
    'playlistPaged': false,
    'playlistPerPage': 100,
    'playerBarFullscreen': true,
    'volumeWheelStep': 5,
    'downloadWifiOnly': false,
    'windowBar': 'auto', // auto, windows, macos or native
    'sidebarLyrics': true, // lyrics under the queue in the right sidebar
  };

  /// Settings > Reset to default: every setting back to its default (shared ones on all devices).
  Future<void> resetSettings() async {
    for (final k in [...shared.keys, ...local.keys]) {
      await _prefs.remove(k);
    }
    _applyEngine();
    for (final g in {for (final v in shared.values) v.$1}) {
      _share(g);
    }
    notifyListeners();
  }

  T get<T>(String key) => (_prefs.get(key) ?? shared[key]?.$3 ?? local[key]!) as T;

  bool get autoDj => get('autoDj');
  bool get smoothTransitions => get('smoothTransitions');
  int get crossfade => get('crossfade');
  String get replayGain => get('replayGain');
  String get theme => get('theme');

  /// Saves a shared setting, applies it, and (unless it came from the hub) shares it.
  Future<void> set(String key, Object value, {bool share = true}) async {
    switch (value) {
      case bool v:
        await _prefs.setBool(key, v);
      case int v:
        await _prefs.setInt(key, v);
      case String v:
        await _prefs.setString(key, v);
    }
    _applyEngine();
    if (share && shared.containsKey(key)) _share(shared[key]!.$1);
    notifyListeners();
  }

  void _applyEngine() {
    final e = engine;
    if (e == null) return;
    e
      ..smoothTransitions = smoothTransitions
      ..autoDjMode = get('autoDjMode')
      ..autoDjSource = get('autoDjSource')
      ..onlySimilar = get('onlySimilar')
      ..allowRepeats = get('allowRepeats')
      ..autoDjCount = get('autoDjCount')
      ..autoDjTiming = get('autoDjTiming')
      ..crossfade = crossfade
      ..scrobbling = get('scrobble')
      ..scrobblePercent = get('scrobblePercent')
      ..scrobbleSeconds = get('scrobbleSeconds');
    if (e.autoDj != autoDj) e.setAutoDj(autoDj);
    if (e.replayGain != replayGain) e.setReplayGain(replayGain);
  }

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
      _start(Subsonic(server: server, user: user, token: token, salt: salt), _prefs.getString('ndToken'));
    }
  }

  /// A fresh Navidrome session from the password (its own API needs one; Subsonic doesn't).
  Future<bool> navidromeSignIn(String password) async {
    final jwt = await NavidromeApi.signIn(subsonic!.server, subsonic!.user, password);
    if (jwt == null) return false;
    navidrome!.jwt = jwt;
    await _prefs.setString('ndToken', jwt);
    return true;
  }

  Future<void> login(String server, String user, String password) async {
    final client = await Subsonic.login(server, user, password);
    await _prefs.setString('server', client.server);
    await _prefs.setString('user', client.user);
    await _prefs.setString('token', client.token);
    await _prefs.setString('salt', client.salt);
    final jwt = await NavidromeApi.signIn(client.server, client.user, password);
    if (jwt != null) await _prefs.setString('ndToken', jwt);
    _start(client, jwt);
    notifyListeners();
  }

  Future<void> logout() async {
    sync?.stop();
    sleepTimer?.dispose();
    sleepTimer = null;
    engine?.dispose();
    subsonic = hub = engine = sync = null;
    navidrome = null;
    for (final k in ['server', 'user', 'token', 'salt', 'ndToken']) {
      await _prefs.remove(k);
    }
    notifyListeners();
  }

  void _start(Subsonic client, [String? jwt]) {
    subsonic = client;
    navidrome = NavidromeApi(client.server, jwt, (t) => t == null ? _prefs.remove('ndToken') : _prefs.setString('ndToken', t))..touch();
    hub = Hub(client, base: hubUrl, token: hubToken);
    lyrics = LyricsService(client);
    offline = OfflineStore(_supportDir, client)
      ..canDownload = (() => !(_onMobile && get<bool>('downloadWifiOnly')))
      ..load();
    downloads = DownloadJobs(hub: hub!, subsonic: client, onMessage: (m) => onMessage?.call(m), onLibraryChanged: libraryChanged);
    engine = PlayerEngine(subsonic: client, hub: hub!, deviceId: deviceId, offline: offline)..maxBitRate = _bitRate;
    sleepTimer = SleepTimer(engine!);
    _applyEngine();
    _network ??= Connectivity().onConnectivityChanged.listen((r) {
      _onMobile = r.contains(ConnectivityResult.mobile) && !r.contains(ConnectivityResult.wifi) && !r.contains(ConnectivityResult.ethernet);
      engine?.maxBitRate = _bitRate;
      offline?.resume();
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
    final remote = await hub?.settings();
    if (remote == null) return;
    for (final MapEntry(key: key, value: (group, hubKey, fallback)) in shared.entries) {
      final v = (remote[group] as Map?)?[hubKey];
      if (v != null && v.runtimeType == fallback.runtimeType && v != _prefs.get(key)) await set(key, v, share: false);
    }
  }

  /// Merges this device's values for [group] into the hub's copy, keeping keys other apps own.
  Future<void> _share(String group) async {
    final remote = (await hub?.settings())?[group];
    final mine = {
      for (final MapEntry(key: key, value: (g, hubKey, _)) in shared.entries)
        if (g == group) hubKey: get<Object>(key),
    };
    if (group == 'autoDJ') mine['albumStrategy'] = mine['songStrategy']!;
    await hub?.putSettings({group: {...(remote is Map ? remote : const {}), ...mine}});
  }

  int get _bitRate => _onMobile ? mobileBitRate : wifiBitRate;

  /// Applies to songs queued from now on.
  Future<void> setBitRate({int? wifi, int? mobile}) async {
    if (wifi != null) await _prefs.setInt('wifiBitRate', wifi);
    if (mobile != null) await _prefs.setInt('mobileBitRate', mobile);
    engine?.maxBitRate = _bitRate;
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
