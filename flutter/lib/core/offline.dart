import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'models.dart';
import 'subsonic.dart';

/// Songs saved on this device to play without a connection. Files live in the app's support
/// folder, one folder per server and user, with an index.json of the songs' details.
class OfflineStore extends ChangeNotifier {
  OfflineStore(String supportDir, Subsonic s)
      : _subsonic = s,
        dir = Directory('$supportDir/offline/${md5.convert(utf8.encode('${s.server}|${s.user}')).toString().substring(0, 10)}');

  final Subsonic _subsonic;
  final Directory dir;
  final _http = http.Client();

  /// Saved songs, oldest first.
  final songs = <String, Song>{};

  /// Waiting or downloading, in order.
  final pending = <Song>[];
  bool _running = false;

  File get _index => File('${dir.path}/index.json');
  File _file(String id) => File('${dir.path}/songs/$id');
  File _cover(String id) => File('${dir.path}/covers/$id');

  Future<void> load() async {
    try {
      final j = jsonDecode(await _index.readAsString()) as List;
      for (final s in j) {
        final song = Song.fromJson(s as Map<String, dynamic>);
        if (_file(song.id).existsSync()) songs[song.id] = song;
      }
      notifyListeners();
    } catch (_) {} // nothing saved yet
  }

  bool has(String id) => songs.containsKey(id);
  bool isPending(String id) => pending.any((s) => s.id == id);

  /// The saved file to play instead of streaming, if there is one.
  String? fileFor(String id) => has(id) ? _file(id).path : null;

  /// A saved cover, so covers show offline too.
  File? coverFile(String? coverArt) {
    if (coverArt == null) return null;
    final f = _cover(coverArt);
    return f.existsSync() ? f : null;
  }

  int get bytes {
    var total = 0;
    for (final id in songs.keys) {
      try {
        total += _file(id).lengthSync();
      } catch (_) {}
    }
    return total;
  }

  /// Saves the songs not saved yet, one at a time, in the original quality.
  void download(Iterable<Song> list) {
    pending.addAll(list.where((s) => !has(s.id) && !isPending(s.id)));
    notifyListeners();
    _run();
  }

  /// False holds downloads back (Download on Wi-Fi only, on mobile data).
  bool Function() canDownload = () => true;

  /// Starts the held downloads again (the network changed).
  void resume() => _run();

  Future<void> _run() async {
    if (_running) return;
    _running = true;
    while (pending.isNotEmpty && canDownload()) {
      final s = pending.first;
      try {
        await _save(_subsonic.url('download', {'id': s.id}), _file(s.id));
        if (s.coverArt != null && !_cover(s.coverArt!).existsSync()) {
          await _save(Uri.parse(_subsonic.coverUrl(s.coverArt, size: 600)!), _cover(s.coverArt!)).catchError((_) {});
        }
        songs[s.id] = s;
        await _writeIndex();
      } catch (e) {
        debugPrint('Offline download of ${s.id} failed: $e');
      }
      if (pending.isNotEmpty) pending.removeAt(0);
      notifyListeners();
    }
    _running = false;
  }

  Future<void> _save(Uri url, File to) async {
    await to.parent.create(recursive: true);
    final res = await _http.send(http.Request('GET', url));
    if (res.statusCode != 200 || (res.headers['content-type'] ?? '').contains('json')) {
      throw Exception('HTTP ${res.statusCode}');
    }
    final part = File('${to.path}.part');
    await res.stream.pipe(part.openWrite());
    await part.rename(to.path);
  }

  Future<void> remove(Iterable<String> ids) async {
    for (final id in ids.toList()) {
      pending.removeWhere((s) => s.id == id);
      if (songs.remove(id) != null) {
        try {
          await _file(id).delete();
        } catch (_) {}
      }
    }
    await _writeIndex();
    notifyListeners();
  }

  Future<void> _writeIndex() async {
    await dir.create(recursive: true);
    await _index.writeAsString(jsonEncode([for (final s in songs.values) s.toJson()]));
  }
}
