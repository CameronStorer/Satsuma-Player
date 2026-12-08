import 'dart:async';

import 'package:flutter/foundation.dart';

import 'player.dart';

/// The 1.2 sleep timer: pause after a number of minutes, at the end of this song, or at the
/// end of this album.
class SleepTimer extends ChangeNotifier {
  SleepTimer(this.engine) {
    engine.addListener(_onEngine);
  }
  final PlayerEngine engine;

  /// null (off), 'timed', 'endOfSong' or 'endOfAlbum'.
  String? mode;
  DateTime? endsAt;
  Timer? _timer;
  Timer? _tick;
  String? _songId;
  String? _albumId;

  bool get active => mode != null;
  Duration get remaining => endsAt == null ? Duration.zero : endsAt!.difference(DateTime.now()).isNegative ? Duration.zero : endsAt!.difference(DateTime.now());

  void start(String mode, {int minutes = 0}) {
    cancel(notify: false);
    this.mode = mode;
    _songId = engine.current?.id;
    _albumId = engine.current?.albumId;
    if (mode == 'timed') {
      endsAt = DateTime.now().add(Duration(minutes: minutes));
      _timer = Timer(Duration(minutes: minutes), _fire);
      _tick = Timer.periodic(const Duration(seconds: 1), (_) => notifyListeners());
    }
    notifyListeners();
  }

  void cancel({bool notify = true}) {
    _timer?.cancel();
    _tick?.cancel();
    mode = null;
    endsAt = null;
    if (notify) notifyListeners();
  }

  void _fire() {
    engine.pause();
    cancel();
  }

  void _onEngine() {
    final s = engine.current;
    if (mode == null || s == null || s.id == _songId) return;
    if (mode == 'endOfSong' || (mode == 'endOfAlbum' && s.albumId != _albumId)) {
      _fire();
      return;
    }
    _songId = s.id;
  }

  @override
  void dispose() {
    engine.removeListener(_onEngine);
    cancel(notify: false);
    super.dispose();
  }
}
