import 'dart:async';
import 'dart:io';

import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'player.dart';

/// Keeps the Android home screen widget (SatsumaWidget.java) showing the current song.
class HomeWidgetSync {
  HomeWidgetSync(this.engine);
  final PlayerEngine engine;

  static bool get supported => Platform.isAndroid;

  String _sent = '';
  String? _coverFor;
  Timer? _progress;

  void start() {
    engine.addListener(_changed);
    // The progress line moves on its own clock; every 15 s is enough for a home screen.
    _progress = Timer.periodic(const Duration(seconds: 15), (_) {
      if (engine.playing) _push(force: true);
    });
    _changed();
  }

  void dispose() {
    engine.removeListener(_changed);
    _progress?.cancel();
  }

  void _changed() => _push();

  Future<void> _push({bool force = false}) async {
    final s = engine.current;
    final key = '${s?.id}|${engine.playing}';
    if (!force && key == _sent) return;
    _sent = key;
    try {
      final total = engine.duration.inMilliseconds;
      await HomeWidget.saveWidgetData<String>('title', s?.title);
      await HomeWidget.saveWidgetData<String>('artist', s?.artist);
      await HomeWidget.saveWidgetData<bool>('playing', engine.playing);
      await HomeWidget.saveWidgetData<int>('progress', total > 0 ? (engine.position.inMilliseconds * 1000 ~/ total).clamp(0, 1000) : 0);
      if (s != null && s.coverArt != _coverFor) {
        _coverFor = s.coverArt;
        String? path;
        final url = engine.subsonic.coverUrl(s.coverArt, size: 192);
        if (url != null) {
          final res = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
          if (res.statusCode == 200) {
            final f = File('${(await getApplicationSupportDirectory()).path}/widget_cover.jpg');
            await f.writeAsBytes(res.bodyBytes);
            path = f.path;
          }
        }
        await HomeWidget.saveWidgetData<String>('cover', path, deleteFile: false);
      }
      await HomeWidget.updateWidget(qualifiedAndroidName: 'com.finsuma.satsuma.SatsumaWidget');
    } catch (_) {
      // No widget on the home screen, or the cover failed: nothing to show.
    }
  }
}
