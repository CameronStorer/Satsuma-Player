import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:http/http.dart' as http;
import 'package:windows_notification/notification_message.dart';
import 'package:windows_notification/windows_notification.dart';

import 'player.dart';

/// 1.2's "Enable song notifications": a desktop notification with the cover when the song
/// changes. Linux (and other freedesktop desktops) through org.freedesktop.Notifications;
/// Windows as a silent toast, under an app ID the app registers for itself (no shortcut needed).
class SongNotifications {
  SongNotifications(this.engine);
  final PlayerEngine engine;

  bool enabled = false;
  String? _shown;
  int _replaces = 0;
  int _flip = 0;
  DBusClient? _bus;

  static bool get supported => Platform.isLinux || Platform.isWindows;

  static const _windowsAppId = 'Finsuma.SatsumaPlayer';
  WindowsNotification? _toasts;

  void start() => engine.addListener(_changed);

  void dispose() {
    engine.removeListener(_changed);
    _bus?.close();
  }

  void _changed() {
    final s = engine.current;
    if (!enabled || s == null || !engine.playing || s.id == _shown) return;
    _shown = s.id;
    _notify(s.id, s.title, [s.artist, s.album].where((t) => t.isNotEmpty).join(' - '), engine.subsonic.coverUrl(s.coverArt, size: 128));
  }

  Future<void> _notify(String id, String title, String body, String? cover) async {
    try {
      var image = '';
      if (cover != null) {
        final res = await http.get(Uri.parse(cover)).timeout(const Duration(seconds: 5));
        if (res.statusCode == 200) {
          // Two files, so the server never reads one that is being rewritten.
          final f = File('${Directory.systemTemp.path}/satsuma-cover-${_flip ^= 1}.jpg');
          await f.writeAsBytes(res.bodyBytes);
          image = f.path;
        }
      }
      if (_shown != id) return; // the song changed again meanwhile
      if (Platform.isWindows) return await _toast(title, body, image);
      final bus = _bus ??= DBusClient.session();
      final r = await bus.callMethod(
        destination: 'org.freedesktop.Notifications',
        path: DBusObjectPath('/org/freedesktop/Notifications'),
        interface: 'org.freedesktop.Notifications',
        name: 'Notify',
        values: [
          const DBusString('Satsuma Player'),
          DBusUint32(_replaces),
          DBusString(image),
          DBusString(_escape(title)),
          DBusString(_escape(body)),
          DBusArray.string(const []),
          DBusDict.stringVariant({
            if (image.isNotEmpty) 'image-path': DBusString(image),
            'desktop-entry': const DBusString('com.finsuma.satsuma'),
            'transient': const DBusBoolean(true),
          }),
          const DBusInt32(5000),
        ],
        replySignature: DBusSignature('u'),
      );
      _replaces = (r.values.first as DBusUint32).value;
    } catch (_) {
      // No notification server (or it refused): nothing to show.
    }
  }

  Future<void> _toast(String title, String body, String image) async {
    if (_toasts == null) {
      // Toasts from an unpackaged app need its app ID registered with a name and an icon.
      final key = r'HKCU\Software\Classes\AppUserModelId\' + _windowsAppId;
      final icon = '${File(Platform.resolvedExecutable).parent.path}\\data\\flutter_assets\\assets\\icon.png';
      await Process.run('reg', ['add', key, '/v', 'DisplayName', '/t', 'REG_SZ', '/d', 'Satsuma Player', '/f']);
      await Process.run('reg', ['add', key, '/v', 'IconUri', '/t', 'REG_SZ', '/d', icon, '/f']);
      _toasts = WindowsNotification(applicationId: _windowsAppId);
    }
    final t = _toasts!;
    await t.removeNotificationGroup('song').catchError((_) {});
    final img = image.isEmpty ? '' : '<image placement="appLogoOverride" src="${_escape(Uri.file(image).toString())}"/>';
    await t.showNotificationCustomTemplate(
      NotificationMessage.fromCustomTemplate('song-$_flip', group: 'song'),
      '<toast duration="short"><visual><binding template="ToastGeneric"><text>${_escape(title)}</text><text>${_escape(body)}</text>$img</binding></visual><audio silent="true"/></toast>',
    );
  }

  // Notification servers may read the body as markup.
  static String _escape(String t) => t.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}
