import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:dbus/dbus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'discord.dart';
import 'remote_server.dart';
import 'home_widget_sync.dart';
import 'song_notifications.dart';
import 'download_jobs.dart';
import 'hub.dart';
import 'lyrics.dart';
import 'models.dart';
import 'navidrome.dart';
import 'offline.dart';
import 'player.dart';
import 'player_filters.dart';
import 'sleep_timer.dart';
import 'subsonic.dart';
import 'sync.dart';
import 'version.dart';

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

  /// For UI state that isn't a setting (grid columns per page).
  SharedPreferences get prefs => _prefs;
  Subsonic? subsonic;
  Hub? hub;
  NavidromeApi? navidrome;
  PlayerEngine? engine;
  LyricsService? lyrics;
  OfflineStore? offline;
  DownloadJobs? downloads;
  SleepTimer? sleepTimer;
  DiscordPresence? discord;
  SongNotifications? songNotes;
  RemoteServer? remote;
  HomeWidgetSync? homeWidget;
  bool _awake = false;
  String _supportDir = '';
  String get supportDir => _supportDir;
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
    'queueLyricsSplit': 40, // % of the queue sidebar for lyrics; 0 = folded
    'homeCarousel': true,
    'sidebarPlaylistMode': 'expanded', // or compact (name only)
    'sidebarPlaylistSorting': false,
    'sidebarPlaylistOrder': '', // playlist ids, your drag-and-drop order
    'sidebarPlaylistFolders': false,
    'playlistFolderSeparator': '/',
    'railNavigation': true, // 1.2 Sidebar (collapsed) navigation
    'sideQueueType': 'sideQueue', // 1.2 Side play queue style: sideQueue (attached) or sideDrawerQueue (floating)
    'sideQueueLayout': 'horizontal', // horizontal: beside the page; vertical: under it
    'followCurrentSong': true,
    'homeItems': '', // 1.2 Home page configuration (ui/item_config.dart)
    'artistItems': '',
    'artistReleaseTypes': '',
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
    'zoom': 100, // desktop zoom, percent (1.2: 50-300)
    'sidebarWidth': 400, // dragged sidebar widths (1.2: 260-400 and 250-960)
    'queueWidth': 600,
    'skipBelowRating': 0, // Players: skip songs rated under this many stars (1.2 Android)
    'eqOn': false, // equalizer (from the 1.2 Android app)
    'eqGains': '0,0,0,0,0,0,0,0,0,0',
    'eqPreamp': 0,
    'phoneDynamicColor': true,
    'phoneAmoled': true,
    'phoneThemeMode': 'dark', // 1.2 Android Theme: dark, light or system
    'phoneAccent': 0xFFFF8C00, // used when wallpaper colors are off
    'phoneRounded': true,
    'phoneFont': 'Inter', // Inter, Poppins or 'system' (the phone's own font)
    'phoneTextScale': 100, // percent
    'showSongRating': false, // 1.2 Android: stars in song lists
    'showTrackNumber': true, // 1.2 Android: track numbers on album pages
    'recentChronological': true, // 1.2 Android: recent searches newest first (off: A-Z) // 1.2 Android Rounded corners (covers and cards)
    'bluetoothAutoPlay': true, // play when Bluetooth audio connects (read by BluetoothAutoPlay.java)
    'phonePlaylistSort': 'order', // song order on phone playlist pages
    'phonePlayerDevices': false, // devices button on the phone player (off: the bottom row stays tidy)
    'phoneSpan': 3, // phone grid columns (pinch changes them per page)
    'phonePlaylistGrid': true,
    'phonePlaylistsSort': 'name',
    'phoneTracksGrid': false,
    'phoneTracksSort': 'title',
    'phoneLibraryView': 'albums', // the Library tab: albums, artists or genres
    'phoneAlbumSort': 'name',
    'phoneAlbumsGrid': true,
    'phoneArtistSort': 'name',
    'phoneArtistsGrid': true,
    // From the 1.2 Android app's settings.
    'hotkeyBindings': '', // JSON: hotkey label -> keys, only those changed from the defaults
    'globalHotkeys': '', // comma list of hotkey labels registered with the system
    'followLyric': true, // 1.2: scroll the lyrics to the current line
    'onlineLyrics': true, // LRCLIB when the music server has no lyrics
    'extrasWifiOnly': false, // online lyrics and server lookups wait for Wi-Fi
    'metadataAutoFill': false, // daily: the Satsuma server fills missing artists and covers
    'showQuality': false, // bitrate and format on song rows
    'showAlbumYear': true, // year under albums on artist pages
    'playlistDuplicates': false, // false: songs already in a playlist aren't added again
    'syncStarredOffline': false, // keep favorite songs saved on this device
    'updateCheck': true, // look for a newer Satsuma Player release on GitHub
    // Discord rich presence (1.2 desktop; same default application as 1.2).
    'skipButtons': false, // 1.2 player bar skip backward/forward buttons
    'skipBackSeconds': 5,
    'skipForwardSeconds': 10,
    'rgPreamp': 0,
    'rgClip': true,
    'rgFallback': 0,
    'preservePitch': true,
    'sidebarPlaylistRegex': '',
    'fullscreenAfter': 0, // minutes idle while playing before the full screen player opens (0: off)
    'appTheme': 'default-dark', // 1.2 themes (ui/themes.dart)
    'appThemeLight': 'default-light',
    'followSystemTheme': false,
    'useThemeAccent': true,
    'accentColor': 0xFFFF8C00,
    'link_lastfm': true, // 1.2 per-site external link switches
    'link_listenbrainz': true,
    'link_musicbrainz': true,
    'link_qobuz': true,
    'link_spotify': true,
    'spotifyApp': false,
    'sidebarArtButton': true, // 1.2 Expand album art button
    'sidebarArt': false, // the art is expanded into the sidebar
    'buttonSize': 15, // 1.2 Player bar button size (px)
    'volumeWidth': 70, // px
    'playerbarSlider': 'slider', // 1.2 Playerbar slider: slider or waveform
    'playerFilters': '[]', // 1.2 Player Filters (core/player_filters.dart)
    'confirmQueue': true, // 1.2 Confirm queue changes
    'upNextQueue': true,
    'queueHistory': true, // phone queue: played songs above the current one
    'playButtonBehavior': 'now', // now, next, last or shuffle
    'fadeOnStatus': true, // 1.2 Audio fade on status change
    'sampleRate': 0, // Hz; under 8000: the song's own
    'compressor': false,
    'microtonalPitch': false,
    'fontType': 'builtin', // 1.2 Font type: builtin, system or custom
    'font': 'Inter', // built-in font
    'systemFont': '', // a font family installed on this computer
    'customFont': '', // path to a .ttf/.otf file
    'albumBackground': false,
    'albumBackgroundBlur': 6, // rem, as in 1.2
    'artistBackground': true,
    'artistBackgroundBlur': 6,
    'nativeAspectRatio': false,
    'blurExplicit': false,
    'imageRes': 0, // 0: sized to fit, -1: original file, else pixels
    'showFavorites': true,
    'showRatings': true,
    'collections': '[]', // saved Tracks/Albums filters (1.2 "Save as collection")
    'remoteEnabled': false, // 1.2 remote control server (desktop)
    'remotePort': 4333,
    'remoteUsername': 'satsuma',
    'remotePassword': '', // made up on first use, like 1.2's random default
    'alwaysOnDisplay': false, // 1.2 Android: keep the screen on while the app is open
    'songNotifications': false, // 1.2: desktop notification on song change
    'discord': false,
    'discordClientId': '1165957668758900787',
    'discordShowPaused': true,
    'discordListening': false,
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

  /// Settings > Advanced > Export: every setting and its value (no sign-in details).
  Map<String, Object> exportSettings() => {for (final k in [...shared.keys, ...local.keys]) k: get<Object>(k)};

  /// Settings > Advanced > Import: applies the settings it knows, of the right type; returns how many.
  Future<int> importSettings(Map<String, dynamic> values) async {
    var n = 0;
    for (final MapEntry(:key, :value) in values.entries) {
      final fallback = shared[key]?.$3 ?? local[key];
      if (fallback == null || value == null) continue;
      final v = fallback is int && value is num ? value.toInt() : value;
      if (v.runtimeType != fallback.runtimeType) continue;
      await set(key, v as Object);
      n++;
    }
    return n;
  }

  /// A list page's last sort, order and filters (by page kind), kept across restarts.
  Map<String, dynamic> listView(String page) {
    try {
      return jsonDecode(_prefs.getString('listView.$page') ?? '{}') as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }

  /// Saves [listView]; cheap to call on every build, it writes only when something changed.
  void setListView(String page, Map<String, Object?> view) {
    final v = jsonEncode(view);
    if (_prefs.getString('listView.$page') != v) _prefs.setString('listView.$page', v);
  }

  List<double> get eqGains => [for (final g in get<String>('eqGains').split(',')) double.tryParse(g) ?? 0];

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
    if (key == 'syncStarredOffline' && value == true) syncStarred();
    notifyListeners();
  }

  /// Online extras (lyrics lookups, metadata fill) are allowed on this network.
  bool get extrasAllowed => !(_onMobile && get<bool>('extrasWifiOnly'));

  /// "Sync starred tracks for offline use": saves favorite songs not saved yet.
  Future<void> syncStarred() async {
    if (!get<bool>('syncStarredOffline') || offline == null) return;
    try {
      offline!.download(await subsonic!.starredSongs());
    } catch (_) {}
  }

  /// Asks the Satsuma server to fill missing artists and covers. [manual]: from Settings, always
  /// runs and says what happened; otherwise the daily run, which follows the settings.
  Future<void> fillMetadata({bool manual = false}) async {
    final h = hub;
    if (h == null) return;
    if (!manual) {
      final last = _prefs.getInt('lastMetadataFill') ?? 0;
      if (!get<bool>('metadataAutoFill') || !extrasAllowed || DateTime.now().millisecondsSinceEpoch - last < 86400000) return;
      if (h.status.value != HubStatus.connected) return;
      await _prefs.setInt('lastMetadataFill', DateTime.now().millisecondsSinceEpoch);
    }
    try {
      final started = await h.fillMetadata();
      if (manual) onMessage?.call(started ? 'The Satsuma server is filling in missing artists and covers' : 'The server is already working on it');
    } catch (e) {
      if (manual) onMessage?.call("Couldn't start: ${'$e'.replaceFirst('Exception: ', '')}");
    }
  }

  /// The newest Satsuma Player release on GitHub, when it is newer than this app.
  Future<String?> newerRelease() async {
    try {
      final res = await http.get(Uri.parse('https://api.github.com/repos/CameronStorer/Satsuma-Player/releases?per_page=10'),
          headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      for (final r in jsonDecode(res.body) as List) {
        final tag = '${r['tag_name']}';
        if (r['draft'] == true || r['prerelease'] == true || !tag.startsWith('satsuma-v')) continue;
        final v = tag.substring('satsuma-v'.length);
        return isNewerVersion(v, appVersion) ? v : null;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _checkForUpdate() async {
    if (!get<bool>('updateCheck')) return;
    final v = await newerRelease();
    if (v != null) onMessage?.call('Satsuma Player $v is out: get it from the GitHub releases page');
  }

  int? _sampleRate;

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
      ..scrobbleSeconds = get('scrobbleSeconds')
      ..skipBelowRating = get('skipBelowRating')
      ..exclude = PlayerFilter.matcher(get('playerFilters'))
      ..upNextQueue = get('upNextQueue')
      ..fadeOnStatus = get('fadeOnStatus');
    if (e.autoDj != autoDj) e.setAutoDj(autoDj);
    if (e.compressor != get<bool>('compressor')) e.setCompressor(get('compressor'));
    if (_sampleRate != get<int>('sampleRate')) e.setSampleRate(_sampleRate = get<int>('sampleRate'));
    if (e.replayGain != replayGain) e.setReplayGain(replayGain);
    e.setEqualizer(get<bool>('eqOn') ? eqGains : null, preamp: get<int>('eqPreamp').toDouble());
    e.setAudioOptions(
      preamp: get<int>('rgPreamp').toDouble(),
      clip: get('rgClip'),
      fallback: get<int>('rgFallback').toDouble(),
      preservePitch: get('preservePitch'),
    );
    songNotes?.enabled = get('songNotifications');
    if (!kIsWeb && Platform.isAndroid && get<bool>('alwaysOnDisplay') != _awake) {
      _awake = get<bool>('alwaysOnDisplay');
      WakelockPlus.toggle(enable: _awake).then((_) {}, onError: (_) {});
    }
    if (remote != null) {
      if (get<bool>('remoteEnabled') && get<String>('remotePassword').isEmpty) {
        final r = Random.secure();
        set('remotePassword', String.fromCharCodes([for (var i = 0; i < 8; i++) 'abcdefghjkmnpqrstuvwxyz23456789'.codeUnitAt(r.nextInt(31))]));
      }
      remote!
          .apply(enabled: get('remoteEnabled'), port: get<int>('remotePort'), user: get<String>('remoteUsername'), password: get<String>('remotePassword'))
          .then((error) => error == null ? null : onMessage?.call(error));
    }
    discord?.apply(
      enabled: get('discord'),
      clientId: get<String>('discordClientId').trim(),
      showPaused: get('discordShowPaused'),
      listening: get('discordListening'),
    );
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

  // This device's own last queue, song, position and volume, kept locally so a restart picks
  // up where it stopped even without the Satsuma server or live sync.
  Timer? _sessionTimer, _sessionTick;
  // Songs from the Satsuma server (mixes, On repeat, other devices) carry no rating or favorite:
  // read the playing song's from the music server, so the player shows what is saved there.
  String? _checkedStats;
  void _refreshStats() {
    final s = engine?.current;
    if (s == null || s.id == _checkedStats || s.url != null) return;
    _checkedStats = s.id;
    subsonic?.song(s.id).then((fresh) {
      if (fresh != null && (fresh.rating != s.rating || fresh.starred != s.starred)) _patch(s.id, rating: fresh.rating, starred: fresh.starred);
    }, onError: (_) {});
  }

  void _sessionChanged() {
    _refreshStats();
    _sessionTimer?.cancel();
    _sessionTimer = Timer(const Duration(seconds: 2), _saveSession);
  }

  Future<void> _saveSession() async {
    _sessionTimer?.cancel();
    final e = engine;
    if (e == null) return;
    if (_prefs.getDouble('volume') != e.volume) await _prefs.setDouble('volume', e.volume);
    if (_prefs.getBool('shuffle') != e.shuffle) await _prefs.setBool('shuffle', e.shuffle);
    final local = [for (final s in e.queue) if (s.url == null) s]; // not radio streams
    if (local.isEmpty || e.current == null) return;
    final at = local.indexOf(e.current!);
    if (at < 0) return;
    final from = max(0, at - 100);
    final part = local.sublist(from, min(local.length, at + 400));
    await _prefs.setString('lastSession', jsonEncode({
      'queue': [for (final s in part) s.toJson()],
      'index': at - from,
      'position': e.position.inMilliseconds,
    }));
  }

  Future<void> _restoreSession() async {
    final raw = _prefs.getString('lastSession');
    final e = engine;
    if (raw == null || e == null || e.queue.isNotEmpty) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final songs = [for (final s in j['queue'] as List) Song.fromJson(s as Map<String, dynamic>)];
      if (songs.isEmpty) return;
      await e.setQueue(songs, (j['index'] as int).clamp(0, songs.length - 1), at: Duration(milliseconds: j['position'] as int? ?? 0), play: false);
    } catch (_) {
      // An old or broken save: start empty.
    }
  }

  /// Saves a rating or favorite on the server: tries again once, then says so when it fails,
  /// so a change is never lost without a word. True when saved.
  Future<bool> _save(Future<void> Function() call, String what) async {
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        await call();
        return true;
      } catch (_) {
        if (attempt < 2) await Future<void>.delayed(Duration(seconds: 1 + attempt * 2));
      }
    }
    onMessage?.call('Could not save $what to the server. Check the connection and try again.');
    return false;
  }

  /// Lets cached lists pick up a rating or favorite changed somewhere else.
  void Function(String id, int? rating, bool? starred)? onItemSaved;

  void _patch(String id, {int? rating, bool? starred}) {
    for (final s in engine?.queue ?? const <Song>[]) {
      if (s.id != id) continue;
      if (rating != null) s.rating = rating;
      if (starred != null) s.starred = starred;
    }
    onItemSaved?.call(id, rating, starred);
    engine?.touch(); // repaint the player bar
  }

  /// Saves a rating; when it can't, every copy goes back to [previous]. True when saved.
  Future<bool> setRating(String id, int rating, int previous) async {
    _patch(id, rating: rating);
    final ok = await _save(() => subsonic!.rate(id, rating), 'the rating');
    if (!ok) _patch(id, rating: previous);
    return ok;
  }

  Future<bool> setStarred(String id, bool on) async {
    _patch(id, starred: on);
    final ok = await _save(() => subsonic!.star(id, on), on ? 'the favorite' : 'removing the favorite');
    if (!ok) _patch(id, starred: !on);
    return ok;
  }
  Future<bool> savePlaylistPref(Playlist p) => _save(() => hub!.setPlaylistPref(p), 'the playlist change');

  /// Before the app exits: tell the other devices where playback stopped, then stop the player.
  Future<void> shutdown() async {
    await _saveSession();
    try {
      await sync?.report(force: true).timeout(const Duration(seconds: 2));
    } catch (_) {}
    sync?.stop();
    discord?.dispose();
    discord = null;
    songNotes?.dispose();
    songNotes = null;
    remote?.dispose();
    remote = null;
    homeWidget?.dispose();
    homeWidget = null;
    engine?.dispose();
    engine = null;
  }

  /// A fresh Navidrome session from the password (its own API needs one; Subsonic doesn't).
  /// The password goes to the system keychain so later sessions renew without asking.
  Future<bool> navidromeSignIn(String password) async {
    final jwt = await NavidromeApi.signIn(subsonic!.server, subsonic!.user, password);
    if (jwt == null) return false;
    navidrome!.jwt = jwt;
    await _prefs.setString('ndToken', jwt);
    await _savePassword(password);
    return true;
  }

  /// The system keychain: Keychain (macOS), Android Keystore, Windows DPAPI, libsecret
  /// (Linux). Every call fails soft: without a keychain the app just asks for the password.
  static const _keychain = FlutterSecureStorage();
  static const _passwordKey = 'navidromePassword';

  /// On Linux the keyring is a D-Bus service (Secret Service). The keychain plugin takes the
  /// whole app down on any keyring error there (Flutter's Linux engine breaks C++ exceptions
  /// in plugins), so only use it when the service is running and its default keyring is
  /// unlocked. Checked on every use: a keyring can lock later.
  static Future<bool> _hasKeychain() async {
    if (kIsWeb || !Platform.isLinux) return true;
    DBusClient? bus;
    try {
      bus = DBusClient.session();
      Future<bool> check() async {
        if (!(await bus!.listNames()).contains('org.freedesktop.secrets')) return false;
        final service = DBusRemoteObject(bus!, name: 'org.freedesktop.secrets', path: DBusObjectPath('/org/freedesktop/secrets'));
        final alias = (await service.callMethod('org.freedesktop.Secret.Service', 'ReadAlias', [const DBusString('default')],
                replySignature: DBusSignature('o')))
            .returnValues
            .first as DBusObjectPath;
        if (alias.value == '/') return false;
        final locked = await DBusRemoteObject(bus!, name: 'org.freedesktop.secrets', path: alias)
            .getProperty('org.freedesktop.Secret.Collection', 'Locked', signature: DBusSignature('b'));
        return locked == const DBusBoolean(false);
      }

      return await check().timeout(const Duration(seconds: 3));
    } catch (_) {
      return false;
    } finally {
      bus?.close().ignore();
    }
  }

  Future<void> _savePassword(String password) async {
    try {
      if (await _hasKeychain()) await _keychain.write(key: _passwordKey, value: password);
    } catch (_) {}
  }

  Future<String?> _renewSession() async {
    final s = subsonic;
    if (s == null) return null;
    try {
      if (!await _hasKeychain()) return null;
      final password = await _keychain.read(key: _passwordKey);
      if (password == null) return null;
      final jwt = await NavidromeApi.signIn(s.server, s.user, password);
      if (jwt == null) await _keychain.delete(key: _passwordKey); // changed password: ask again
      return jwt;
    } catch (_) {
      return null;
    }
  }

  Future<void> login(String server, String user, String password) async {
    final client = await Subsonic.login(server, user, password);
    await _prefs.setString('server', client.server);
    await _prefs.setString('user', client.user);
    await _prefs.setString('token', client.token);
    await _prefs.setString('salt', client.salt);
    final jwt = await NavidromeApi.signIn(client.server, client.user, password);
    if (jwt != null) {
      await _prefs.setString('ndToken', jwt);
      await _savePassword(password);
    }
    _start(client, jwt);
    notifyListeners();
  }

  Future<void> logout() async {
    sync?.stop();
    sleepTimer?.dispose();
    sleepTimer = null;
    discord?.dispose();
    discord = null;
    songNotes?.dispose();
    songNotes = null;
    remote?.dispose();
    remote = null;
    homeWidget?.dispose();
    homeWidget = null;
    engine?.dispose();
    subsonic = hub = engine = sync = null;
    navidrome = null;
    try {
      if (await _hasKeychain()) await _keychain.delete(key: _passwordKey);
    } catch (_) {}
    for (final k in ['server', 'user', 'token', 'salt', 'ndToken']) {
      await _prefs.remove(k);
    }
    notifyListeners();
  }

  void _start(Subsonic client, [String? jwt]) {
    subsonic = client;
    navidrome = NavidromeApi(client.server, jwt, (t) => t == null ? _prefs.remove('ndToken') : _prefs.setString('ndToken', t),
        renew: _renewSession)
      ..touch();
    hub = Hub(client, base: hubUrl, token: hubToken);
    lyrics = LyricsService(client)..online = (() => get<bool>('onlineLyrics') && extrasAllowed);
    offline = OfflineStore(_supportDir, client)
      ..canDownload = (() => !(_onMobile && get<bool>('downloadWifiOnly')))
      ..load();
    downloads = DownloadJobs(hub: hub!, subsonic: client, onMessage: (m) => onMessage?.call(m), onLibraryChanged: libraryChanged);
    _sampleRate = null;
    engine = PlayerEngine(subsonic: client, hub: hub!, deviceId: deviceId, offline: offline)..maxBitRate = _bitRate;
    engine!.setVolume(_prefs.getDouble('volume') ?? 100);
    engine!.shuffle = _prefs.getBool('shuffle') ?? false;
    engine!.onAutoDjAdded = (n) => onMessage?.call('Auto DJ added $n ${n == 1 ? 'song' : 'songs'}');
    _restoreSession();
    engine!.addListener(_sessionChanged);
    _sessionTick ??= Timer.periodic(const Duration(seconds: 15), (_) {
      if (engine?.playing ?? false) _saveSession(); // the position, in case the app is killed
    });
    sleepTimer = SleepTimer(engine!);
    discord?.dispose();
    discord = !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS) ? (DiscordPresence(engine!)..start()) : null;
    songNotes?.dispose();
    songNotes = !kIsWeb && SongNotifications.supported ? (SongNotifications(engine!)..start()) : null;
    homeWidget?.dispose();
    homeWidget = !kIsWeb && HomeWidgetSync.supported ? (HomeWidgetSync(engine!)..start()) : null;
    remote?.dispose();
    remote = !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS)
        ? RemoteServer(engine!, setStarred: setStarred, setRating: setRating)
        : null;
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
    hub!.check().then((_) {
      _pullSharedSettings();
      fillMetadata();
    });
    syncStarred();
    Future.delayed(const Duration(seconds: 8), _checkForUpdate);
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
