import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:multicast_dns/multicast_dns.dart';

import 'cast.dart';

/// A Chromecast (or Google/Nest speaker, Android TV) found over mDNS.
class ChromecastDevice {
  ChromecastDevice({required this.name, required this.host, this.port = 8009});
  final String name;
  final String host;
  final int port;

  static Future<List<ChromecastDevice>> discover({Duration timeout = const Duration(seconds: 2)}) async {
    final client = MDnsClient();
    const lock = MethodChannel('satsuma/multicast'); // Android: see MainActivity
    if (Platform.isAndroid) await lock.invokeMethod<void>('acquire').catchError((_) {});
    const short = Duration(seconds: 1); // devices answer with SRV/TXT/A right away
    try {
      await client.start();
      final ptrs = await client.lookup<PtrResourceRecord>(ResourceRecordQuery.serverPointer('_googlecast._tcp.local'), timeout: timeout).toList();
      final devices = await Future.wait([
        for (final ptr in {for (final p in ptrs) p.domainName})
          () async {
            final (srvs, txts) = await (
              client.lookup<SrvResourceRecord>(ResourceRecordQuery.service(ptr), timeout: short).toList(),
              client.lookup<TxtResourceRecord>(ResourceRecordQuery.text(ptr), timeout: short).toList(),
            ).wait;
            final srv = srvs.firstOrNull;
            if (srv == null) return null;
            final fn = txts.expand((t) => t.text.split('\n')).where((l) => l.startsWith('fn=')).firstOrNull;
            final ip = await client.lookup<IPAddressResourceRecord>(ResourceRecordQuery.addressIPv4(srv.target), timeout: short).first.timeout(short);
            return ChromecastDevice(name: fn?.substring(3) ?? ptr.split('.').first, host: ip.address.address, port: srv.port);
          }().catchError((_) => null),
      ]);
      return devices.nonNulls.toList();
    } catch (_) {
      return []; // no multicast on this network or platform
    } finally {
      client.stop();
      if (Platform.isAndroid) await lock.invokeMethod<void>('release').catchError((_) {});
    }
  }
}

/// Casting to a Chromecast with Google's Default Media Receiver (Cast v2: protobuf frames over
/// TLS on port 8009, JSON payloads).
class ChromecastOutput extends CastOutput {
  ChromecastOutput(this.device);
  final ChromecastDevice device;

  static const _appId = 'CC1AD845'; // Default Media Receiver
  static const _nsConnection = 'urn:x-cast:com.google.cast.tp.connection';
  static const _nsHeartbeat = 'urn:x-cast:com.google.cast.tp.heartbeat';
  static const _nsReceiver = 'urn:x-cast:com.google.cast.receiver';
  static const _nsMedia = 'urn:x-cast:com.google.cast.media';

  SecureSocket? _socket;
  final _buffer = BytesBuilder();
  Timer? _heartbeat, _watch;
  int _requestId = 1;
  String? _transportId, _sessionId;
  int? _mediaSession;
  final _waiting = <int, Completer<Map<String, dynamic>>>{};
  bool _playing = false;
  bool _loaded = false;
  int _seconds = 0;

  @override
  String get name => device.name;

  Future<void> _connect() async {
    if (_socket != null) return;
    // Cast devices use self-signed certificates.
    final s = await SecureSocket.connect(device.host, device.port, onBadCertificate: (_) => true, timeout: const Duration(seconds: 5));
    _socket = s;
    s.listen(_onData, onDone: _closed, onError: (_) => _closed(), cancelOnError: true);
    _send(_nsConnection, {'type': 'CONNECT'});
    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) => _send(_nsHeartbeat, {'type': 'PING'}));
    final status = await _request(_nsReceiver, {'type': 'LAUNCH', 'appId': _appId}, until: (m) => m['type'] == 'RECEIVER_STATUS' && _app(m) != null);
    final app = _app(status)!;
    _transportId = app['transportId'] as String;
    _sessionId = app['sessionId'] as String?;
    _send(_nsConnection, {'type': 'CONNECT'}, to: _transportId!);
  }

  Map<String, dynamic>? _app(Map<String, dynamic> m) => ((m['status'] as Map?)?['applications'] as List?)
      ?.cast<Map<String, dynamic>>()
      .where((a) => a['appId'] == _appId)
      .firstOrNull;

  void _closed() {
    _heartbeat?.cancel();
    _socket = null;
    _transportId = null;
    _mediaSession = null;
    for (final c in _waiting.values) {
      if (!c.isCompleted) c.completeError(const SocketException('Cast device disconnected'));
    }
    _waiting.clear();
  }

  // Requests that wait for a reply: the reply carries the same requestId (LAUNCH's
  // RECEIVER_STATUS may arrive more than once; [until] picks the one that answers).
  final _until = <int, bool Function(Map<String, dynamic>)>{};

  Future<Map<String, dynamic>> _request(String ns, Map<String, dynamic> body, {String? to, bool Function(Map<String, dynamic>)? until}) {
    final id = _requestId++;
    final c = Completer<Map<String, dynamic>>();
    _waiting[id] = c;
    if (until != null) _until[id] = until;
    _send(ns, {...body, 'requestId': id}, to: to);
    return c.future.timeout(const Duration(seconds: 15), onTimeout: () {
      _waiting.remove(id);
      _until.remove(id);
      throw TimeoutException('No answer from ${device.name}');
    });
  }

  void _send(String ns, Map<String, dynamic> body, {String? to}) =>
      _socket?.add(encodeCastMessage(source: 'sender-0', destination: to ?? 'receiver-0', namespace: ns, payload: jsonEncode(body)));

  void _onData(Uint8List data) {
    _buffer.add(data);
    var bytes = _buffer.toBytes();
    while (bytes.length >= 4) {
      final len = ByteData.sublistView(bytes, 0, 4).getUint32(0);
      if (bytes.length < 4 + len) break;
      final msg = decodeCastMessage(bytes.sublist(4, 4 + len));
      bytes = bytes.sublist(4 + len);
      if (msg != null) _onMessage(msg.namespace, msg.payload);
    }
    _buffer.clear();
    _buffer.add(bytes);
  }

  void _onMessage(String ns, String payload) {
    final Map<String, dynamic> m;
    try {
      m = jsonDecode(payload) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
    if (ns == _nsHeartbeat && m['type'] == 'PING') return _send(_nsHeartbeat, {'type': 'PONG'});
    if (ns == _nsConnection && m['type'] == 'CLOSE') return _socket?.destroy();
    final id = m['requestId'] as int? ?? 0;
    final c = _waiting[id];
    if (c != null && (_until[id]?.call(m) ?? true)) {
      _waiting.remove(id);
      _until.remove(id);
      c.complete(m);
    }
    if (ns == _nsMedia && m['type'] == 'MEDIA_STATUS') _onMediaStatus(m);
  }

  void _onMediaStatus(Map<String, dynamic> m) {
    final status = (m['status'] as List?)?.cast<Map<String, dynamic>>().firstOrNull;
    if (status == null) return;
    _mediaSession = status['mediaSessionId'] as int? ?? _mediaSession;
    final state = status['playerState'] as String? ?? '';
    final pos = Duration(milliseconds: (((status['currentTime'] as num?) ?? 0) * 1000).round());
    if (state == 'IDLE' && status['idleReason'] == 'FINISHED' && _loaded) {
      _loaded = false;
      _playing = false;
      onStatus?.call(false, Duration(seconds: _seconds), true);
      return;
    }
    if (state == 'PLAYING' || state == 'BUFFERING') _playing = true;
    if (state == 'PAUSED') _playing = false;
    onStatus?.call(_playing, pos, false);
  }

  @override
  Future<void> load({required String url, required String title, required String artist, required String album, String? cover, required int seconds, Duration start = Duration.zero, bool play = true}) async {
    await _connect();
    _seconds = seconds;
    _loaded = false;
    await _request(_nsMedia, {
      'type': 'LOAD',
      'autoplay': play,
      'currentTime': start.inMilliseconds / 1000,
      'media': {
        'contentId': url,
        'contentType': 'audio/mpeg',
        'streamType': 'BUFFERED',
        'duration': seconds,
        'metadata': {
          'metadataType': 3, // music track
          'title': title,
          'artist': artist,
          'albumName': album,
          if (cover != null) 'images': [{'url': cover}],
        },
      },
    }, to: _transportId, until: (m) => m['type'] == 'MEDIA_STATUS' || m['type'] == 'LOAD_FAILED' || m['type'] == 'LOAD_CANCELLED');
    _playing = play;
    _loaded = true;
    // The device sends MEDIA_STATUS on changes only; ask for the position each second.
    _watch ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (_loaded && _transportId != null) _send(_nsMedia, {'type': 'GET_STATUS', 'requestId': 0}, to: _transportId);
    });
  }

  Future<void> _media(String type, [Map<String, dynamic> extra = const {}]) async {
    if (_mediaSession == null || _transportId == null) return;
    _send(_nsMedia, {'type': type, 'mediaSessionId': _mediaSession, 'requestId': _requestId++, ...extra}, to: _transportId);
  }

  @override
  Future<void> play() async {
    _playing = true;
    await _media('PLAY');
  }

  @override
  Future<void> pause() async {
    _playing = false;
    await _media('PAUSE');
  }

  @override
  Future<void> seek(Duration d) => _media('SEEK', {'currentTime': d.inMilliseconds / 1000});

  @override
  Future<void> setVolume(double v) async {
    if (_socket == null) return;
    _send(_nsReceiver, {'type': 'SET_VOLUME', 'volume': {'level': (v / 100).clamp(0.0, 1.0)}, 'requestId': _requestId++});
  }

  @override
  Future<void> stop() async {
    _loaded = false;
    _watch?.cancel();
    _watch = null;
    if (_sessionId != null) _send(_nsReceiver, {'type': 'STOP', 'sessionId': _sessionId, 'requestId': _requestId++});
    await _socket?.flush().catchError((_) {});
    _socket?.destroy();
    _closed();
  }

  @override
  void dispose() {
    _watch?.cancel();
    _heartbeat?.cancel();
    _socket?.destroy();
  }
}

/// One Cast v2 frame: a 4-byte big-endian length, then a CastMessage protobuf with
/// protocol_version (1) = 0, source_id (2), destination_id (3), namespace (4),
/// payload_type (5) = STRING and payload_utf8 (6).
Uint8List encodeCastMessage({required String source, required String destination, required String namespace, required String payload}) {
  final b = BytesBuilder();
  void varint(int v) {
    while (v >= 0x80) {
      b.addByte((v & 0x7F) | 0x80);
      v >>= 7;
    }
    b.addByte(v);
  }

  void str(int field, String s) {
    final bytes = utf8.encode(s);
    varint(field << 3 | 2);
    varint(bytes.length);
    b.add(bytes);
  }

  varint(1 << 3);
  varint(0);
  str(2, source);
  str(3, destination);
  str(4, namespace);
  varint(5 << 3);
  varint(0);
  str(6, payload);
  final body = b.toBytes();
  return (BytesBuilder()
        ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
        ..add(body))
      .toBytes();
}

/// The namespace and text payload of a CastMessage body (without the length prefix).
({String namespace, String payload})? decodeCastMessage(Uint8List data) {
  var i = 0;
  int varint() {
    var v = 0, shift = 0;
    while (true) {
      final byte = data[i++];
      v |= (byte & 0x7F) << shift;
      if (byte < 0x80) return v;
      shift += 7;
    }
  }

  String? namespace, payload;
  try {
    while (i < data.length) {
      final key = varint();
      final field = key >> 3;
      switch (key & 7) {
        case 0:
          varint();
        case 2:
          final len = varint();
          final bytes = data.sublist(i, i + len);
          i += len;
          if (field == 4) namespace = utf8.decode(bytes);
          if (field == 6) payload = utf8.decode(bytes, allowMalformed: true);
        default:
          return null; // binary payloads and unknown wire types: not for us
      }
    }
  } catch (_) {
    return null;
  }
  return namespace == null || payload == null ? null : (namespace: namespace, payload: payload);
}
