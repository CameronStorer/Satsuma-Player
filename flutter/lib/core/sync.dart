import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'hub.dart';
import 'models.dart';
import 'player.dart';
import 'subsonic.dart';

/// Live device sync, same rules as the desktop and Android apps: whichever device started
/// playing last has the music; the others pause and hold the same queue. When idle, opening the
/// app picks up the newest session, loaded paused.
class DeviceSync {
  DeviceSync({required this.engine, required this.hub, required this.subsonic, required this.deviceId, required this.deviceName});

  final PlayerEngine engine;
  final Hub hub;
  final Subsonic subsonic;
  final String deviceId;
  final String deviceName;
  bool enabled = true;

  /// Shown to the user, e.g. "Now playing on Pixel".
  void Function(String message)? onMessage;

  /// 1.2's "Continue from Phone at 1:23" card: another device's newer session, until this
  /// device plays or the card is dismissed.
  final offer = ValueNotifier<({HubDevice device, double now})?>(null);
  double? _dismissed;

  Timer? _heartbeat;
  Timer? _poll;
  DateTime _lastReport = DateTime.fromMillisecondsSinceEpoch(0);
  String? _lastKey;
  String? _followed;
  bool _busy = false;
  bool _wasPlaying = false;

  void start() {
    _heartbeat = Timer.periodic(const Duration(seconds: 15), (_) {
      if (engine.playing) report(force: true);
    });
    _poll = Timer.periodic(const Duration(seconds: 10), (_) => _checkNewer());
    Timer(const Duration(seconds: 2), pickup);
    _listening = true;
    _listen();
  }

  void stop() {
    _heartbeat?.cancel();
    _poll?.cancel();
    _listening = false;
  }

  bool _listening = false;

  /// Remote control from the user's other devices: a long poll on the hub, so commands land
  /// within a second without polling often.
  Future<void> _listen() async {
    while (_listening) {
      final commands = await hub.takeCommands(deviceId);
      if (!_listening) return;
      if (commands == null) {
        await Future<void>.delayed(const Duration(seconds: 10)); // hub away
        continue;
      }
      if (!enabled) continue;
      for (final c in commands) {
        try {
          await _run(c['cmd'] as String, c['value']);
        } catch (_) {}
      }
    }
  }

  Future<void> _run(String cmd, Object? value) async {
    switch (cmd) {
      case 'toggle':
        await engine.toggle();
      case 'play':
        await engine.play();
      case 'pause':
        await engine.pause();
      case 'next':
        await engine.next();
      case 'previous':
        await engine.previous();
      case 'seek':
        await engine.seek(Duration(milliseconds: ((value as num) * 1000).round()));
      case 'volume':
        engine.setVolume((value as num).toDouble().clamp(0, 100));
      case 'pull':
        final r = await hub.devices();
        final d = r?.devices.where((x) => x.id == value && x.song != null).firstOrNull;
        if (d != null) await playHere(d, r!.now);
    }
  }

  /// Takes over another device's session and plays it here; that device then pauses.
  Future<void> playHere(HubDevice d, double now) async {
    offer.value = null;
    if (d.id == deviceId) return engine.play();
    await _hold(d, now);
    await engine.play();
  }

  /// Engine changed: report it, and pressing play on a held session catches up with the other device.
  void onEngineChange() {
    report();
    if (engine.playing && !_wasPlaying) {
      offer.value = null;
      _catchUp();
    }
    _wasPlaying = engine.playing;
  }

  Future<void> report({bool force = false}) async {
    if (engine.privateMode) return;
    final song = engine.current;
    // While paused the position only moves by seeking (or a restore landing), so it is part of the key.
    final key = '${song?.id}|${engine.playing}|${engine.queue.length}|${engine.playing ? '' : engine.position.inSeconds ~/ 2}';
    final now = DateTime.now();
    if (!force && key == _lastKey && now.difference(_lastReport) < const Duration(seconds: 15)) return;
    _lastKey = key;
    _lastReport = now;
    final start = (engine.index - 50).clamp(0, engine.queue.length);
    await hub.putDevice(deviceId, {
      'name': deviceName,
      'platform': 'flutter',
      'playing': engine.playing,
      'position': engine.position.inMilliseconds / 1000,
      'index': engine.index - start,
      'song': song?.url == null ? song?.toHub() : null,
      // Radio stations are left out: other devices (and a restart) resolve songs by library id.
      'queue': [for (final s in engine.queue.skip(start).take(500)) if (s.url == null) s.id],
    });
  }

  Future<void> _checkNewer() async {
    if (!enabled || _busy || !engine.playing) return;
    _busy = true;
    try {
      final r = await hub.devices();
      if (r == null || !engine.playing) return;
      final me = r.devices.where((d) => d.id == deviceId).firstOrNull;
      if (me == null || !me.playing) return;
      final newer = r.devices
          .where((d) => d.id != deviceId && d.online && d.playing && d.song != null && (d.started ?? 0) > (me.started ?? 0))
          .toList()
        ..sort((a, b) => (b.started ?? 0).compareTo(a.started ?? 0));
      if (newer.isEmpty) return;
      await engine.pause();
      await _hold(newer.first, r.now);
      onMessage?.call('Now playing on ${newer.first.name}');
    } finally {
      _busy = false;
    }
  }

  /// Opened or focused while idle: load the newest session, paused.
  Future<void> pickup() async {
    if (_busy || engine.playing) return;
    _busy = true;
    try {
      final r = await hub.resume(deviceId);
      final d = r?.device;
      if (r != null && d?.song != null && d!.id != deviceId && !engine.playing) {
        // Live sync loads it paused right away; the card offers to carry on from there.
        if (enabled) await _hold(d, r.now);
        if (d.updated != _dismissed && !engine.playing) offer.value = (device: d, now: r.now);
        return;
      }
      // Nothing newer elsewhere: on a fresh start, bring back this device's own last queue.
      if (!enabled || engine.queue.isNotEmpty) return;
      final all = await hub.devices();
      final me = all?.devices.where((x) => x.id == deviceId && x.song != null).firstOrNull;
      if (me != null && !engine.playing) await _hold(me, all!.now, own: true);
    } finally {
      _busy = false;
    }
  }

  Future<bool> _hold(HubDevice d, double now, {bool own = false}) async {
    if (!own) _followed = d.id;
    if (engine.current?.id == d.song!.id) return false;
    final ids = d.queue.isEmpty ? [d.song!.id] : d.queue;
    final from = (d.index - 50).clamp(0, ids.length);
    final wanted = ids.sublist(from, (d.index + 200).clamp(from, ids.length));
    final songs = <Song>[];
    for (var i = 0; i < wanted.length; i += 10) {
      final batch = await Future.wait(wanted.skip(i).take(10).map((id) => subsonic.song(id).then<Song?>((s) => s, onError: (_) => null)));
      songs.addAll(batch.whereType<Song>());
    }
    if (songs.isEmpty) return false;
    final at = songs.indexWhere((s) => s.id == d.song!.id);
    // Never past the end: a playing device's position is extrapolated, and it may be on the next song already.
    final secs = (own ? d.position : d.positionAt(now)).clamp(0, max(0, d.song!.duration - 1));
    await engine.setQueue(songs, at < 0 ? 0 : at, at: Duration(milliseconds: (secs * 1000).round()), play: false);
    return true;
  }

  Future<void> _catchUp() async {
    final from = _followed;
    _followed = null;
    await report(force: true); // claim the music now, so the other device pauses
    if (from == null) return;
    final r = await hub.devices();
    final d = r?.devices.where((x) => x.id == from).firstOrNull;
    if (r == null || d?.song == null || engine.current?.id != d!.song!.id) return;
    final target = d.positionAt(r.now);
    if ((target - engine.position.inMilliseconds / 1000).abs() > 2 && target < d.song!.duration) {
      await engine.seek(Duration(milliseconds: (target * 1000).round()));
    }
  }

  /// The card's Continue: load the other device's queue (if not held already) and play.
  Future<void> accept() async {
    final o = offer.value;
    if (o == null) return;
    offer.value = null;
    if (engine.current?.id != o.device.song!.id) {
      _followed = null;
      await _hold(o.device, o.now);
    }
    await engine.play();
  }

  void dismiss() {
    _dismissed = offer.value?.device.updated;
    offer.value = null;
  }

}
