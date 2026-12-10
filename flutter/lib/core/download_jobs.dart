import 'dart:async';

import 'package:flutter/foundation.dart';

import 'hub.dart';
import 'subsonic.dart';

/// The Satsuma server's YouTube/SoundCloud download jobs, as the 1.2 desktop app followed them:
/// polled every 1.5 s while something is running (8 s otherwise) while a download page is open.
/// A newly finished job is announced, and a successful one asks the music server to rescan so
/// the songs show up right away.
class DownloadJobs extends ChangeNotifier {
  DownloadJobs({required this.hub, required this.subsonic, this.onMessage, this.onLibraryChanged});
  final Hub hub;
  final Subsonic subsonic;
  void Function(String message)? onMessage;
  VoidCallback? onLibraryChanged;

  List<Map<String, dynamic>> jobs = const [];

  /// Why the list couldn't be loaded last time (null: it was).
  String? problem;
  Set<String>? _knownFinished;
  Timer? _timer;
  int _watchers = 0;

  static bool _finished(Map<String, dynamic> j) => j['status'] == 'done' || j['status'] == 'failed';

  /// Pages that show downloads call this while open, and [unwatch] when closed.
  void watch() {
    if (_watchers++ == 0) refresh();
  }

  void unwatch() {
    if (--_watchers <= 0) {
      _watchers = 0;
      _timer?.cancel();
    }
  }

  Future<void> refresh() async {
    _timer?.cancel();
    var next = const Duration(seconds: 15);
    try {
      jobs = await hub.jobs();
      problem = null;
      notifyListeners();
      _announce();
      next = jobs.any((j) => !_finished(j)) ? const Duration(milliseconds: 1500) : const Duration(seconds: 8);
    } catch (e) {
      problem = "Can't reach the Satsuma server (${'$e'.replaceFirst('Exception: ', '')})";
      notifyListeners();
    }
    if (_watchers > 0) _timer = Timer(next, refresh);
  }

  void _announce() {
    final known = _knownFinished;
    if (known == null) {
      _knownFinished = jobs.where(_finished).map((j) => '${j['id']}').toSet();
      return;
    }
    final done = jobs.where((j) => _finished(j) && !known.contains('${j['id']}')).toList();
    if (done.isEmpty) return;
    for (final j in done) {
      known.add('${j['id']}');
      final name = '${j['title'] ?? j['url']}';
      final files = (j['files'] as List?)?.length ?? 0;
      onMessage?.call(j['status'] == 'done'
          ? 'Download finished: $name - $files ${files == 1 ? 'song' : 'songs'} added'
          : 'Download failed: $name');
    }
    if (done.any((j) => j['status'] == 'done' && ((j['files'] as List?)?.isNotEmpty ?? false))) {
      subsonic.startScan().then((_) {
        // Give the scan a moment, then refresh library views.
        Timer(const Duration(seconds: 4), () => onLibraryChanged?.call());
      }, onError: (_) {});
    }
  }

  /// Download manager: queue a failed job again, with the same choices.
  Future<void> retry(Map<String, dynamic> job) async {
    await hub.download('${job['url']}', '${job['mode']}', artist: job['set_artist'] as String?, title: job['set_title'] as String?);
    started();
  }

  /// Queued from a page or the link form: show it at once and poll fast.
  void started() => refresh();
}
