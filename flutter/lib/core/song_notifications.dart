import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:http/http.dart' as http;

import 'player.dart';

/// 1.2's "Enable song notifications": a desktop notification with the cover when the song
/// changes. Linux (and other freedesktop desktops) through org.freedesktop.Notifications.
class SongNotifications {
  SongNotifications(this.engine);
  final PlayerEngine engine;

  bool enabled = false;
  String? _shown;
  int _replaces = 0;
  int _flip = 0;
  DBusClient? _bus;

  static bool get supported => Platform.isLinux;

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

  // Notification servers may read the body as markup.
  static String _escape(String t) => t.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}
