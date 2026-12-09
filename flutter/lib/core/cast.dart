import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Where the engine sends the music while casting. The engine keeps the queue; the output plays
/// one song at a time and reports back.
abstract class CastOutput {
  String get name;

  /// Playing, position, and whether the song just played to its end.
  void Function(bool playing, Duration position, bool ended)? onStatus;

  Future<void> load({required String url, required String title, required String artist, required String album, String? cover, required int seconds, Duration start, bool play});
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration d);
  Future<void> setVolume(double v);
  Future<void> stop();
  void dispose();
}

/// A UPnP/DLNA media renderer on the local network (smart speakers, TVs, Kodi, receivers), like
/// the old Android app's casting.
class UpnpRenderer {
  UpnpRenderer({required this.name, required this.location, required this.avTransport, this.renderingControl});
  final String name;
  final Uri location;
  final Uri avTransport;
  final Uri? renderingControl;

  /// Looks for renderers with SSDP for [timeout].
  static Future<List<UpnpRenderer>> discover({Duration timeout = const Duration(seconds: 3)}) async {
    final found = <String, UpnpRenderer>{};
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final pending = <Future<void>>[];
    final seen = <String>{};
    socket.listen((e) {
      if (e != RawSocketEvent.read) return;
      final d = socket.receive();
      if (d == null) return;
      final m = RegExp(r'^location:\s*(\S+)', caseSensitive: false, multiLine: true).firstMatch(utf8.decode(d.data, allowMalformed: true));
      if (m == null || !seen.add(m.group(1)!)) return;
      pending.add(_describe(Uri.parse(m.group(1)!)).then((r) {
        if (r != null) found[r.avTransport.toString()] = r;
      }));
    });
    const search = 'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n';
    for (var i = 0; i < 2; i++) {
      socket.send(utf8.encode(search), InternetAddress('239.255.255.250'), 1900);
      await Future<void>.delayed(timeout ~/ 2);
    }
    socket.close();
    await Future.wait(pending);
    return found.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  static Future<UpnpRenderer?> _describe(Uri location) async {
    try {
      final xml = (await http.get(location).timeout(const Duration(seconds: 3))).body;
      String? tag(String src, String t) => RegExp('<(?:\\w+:)?$t>([^<]*)</(?:\\w+:)?$t>').firstMatch(src)?.group(1)?.trim();
      Uri? control(String type) {
        for (final s in RegExp(r'<(?:\w+:)?service>(.*?)</(?:\w+:)?service>', dotAll: true).allMatches(xml)) {
          final body = s.group(1)!;
          if (tag(body, 'serviceType')?.contains(':service:$type:') ?? false) {
            final url = tag(body, 'controlURL');
            if (url != null) return location.resolve(url);
          }
        }
        return null;
      }

      final av = control('AVTransport');
      if (av == null) return null;
      return UpnpRenderer(name: _unescape(tag(xml, 'friendlyName') ?? location.host), location: location, avTransport: av, renderingControl: control('RenderingControl'));
    } catch (_) {
      return null;
    }
  }

  Future<String> _soap(Uri url, String service, String action, Map<String, String> args) async {
    final body = '<?xml version="1.0" encoding="utf-8"?>'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/"><s:Body>'
        '<u:$action xmlns:u="urn:schemas-upnp-org:service:$service:1">'
        '${args.entries.map((e) => '<${e.key}>${_escape(e.value)}</${e.key}>').join()}'
        '</u:$action></s:Body></s:Envelope>';
    final res = await http
        .post(url, headers: {'Content-Type': 'text/xml; charset="utf-8"', 'SOAPACTION': '"urn:schemas-upnp-org:service:$service:1#$action"'}, body: body)
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) throw HttpException('$action: HTTP ${res.statusCode}');
    return res.body;
  }

  Future<String> av(String action, [Map<String, String> args = const {}]) => _soap(avTransport, 'AVTransport', action, {'InstanceID': '0', ...args});

  Future<void> volume(int v) async {
    if (renderingControl != null) await _soap(renderingControl!, 'RenderingControl', 'SetVolume', {'InstanceID': '0', 'Channel': 'Master', 'DesiredVolume': '$v'});
  }

  static String _escape(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');
  static String _unescape(String s) => s.replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&quot;', '"').replaceAll('&amp;', '&');
}

/// Plays through a [UpnpRenderer], watching it once a second.
class UpnpOutput extends CastOutput {
  UpnpOutput(this.renderer);
  final UpnpRenderer renderer;
  Timer? _watch;
  bool _playing = false;
  bool _loaded = false;
  int _seconds = 0;
  Duration _pos = Duration.zero;
  DateTime _grace = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  String get name => renderer.name;

  @override
  Future<void> load({required String url, required String title, required String artist, required String album, String? cover, required int seconds, Duration start = Duration.zero, bool play = true}) async {
    _seconds = seconds;
    _loaded = false;
    final didl = '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/" '
        'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/"><item id="0" parentID="-1" restricted="1">'
        '<dc:title>${UpnpRenderer._escape(title)}</dc:title><dc:creator>${UpnpRenderer._escape(artist)}</dc:creator>'
        '<upnp:artist>${UpnpRenderer._escape(artist)}</upnp:artist><upnp:album>${UpnpRenderer._escape(album)}</upnp:album>'
        '${cover == null ? '' : '<upnp:albumArtURI>${UpnpRenderer._escape(cover)}</upnp:albumArtURI>'}'
        '<upnp:class>object.item.audioItem.musicTrack</upnp:class>'
        '<res protocolInfo="http-get:*:audio/mpeg:*" duration="${_hms(Duration(seconds: seconds))}">${UpnpRenderer._escape(url)}</res></item></DIDL-Lite>';
    try {
      await renderer.av('Stop');
    } catch (_) {} // some renderers refuse Stop when idle
    await renderer.av('SetAVTransportURI', {'CurrentURI': url, 'CurrentURIMetaData': didl});
    // Renderers report STOPPED for a moment after a new song; that is not its end.
    _grace = DateTime.now().add(const Duration(seconds: 4));
    if (play) await renderer.av('Play', {'Speed': '1'});
    if (start > const Duration(seconds: 1)) {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      await seek(start);
    }
    _playing = play;
    _loaded = true;
    _watch ??= Timer.periodic(const Duration(seconds: 1), (_) => _poll());
  }

  Future<void> _poll() async {
    if (!_loaded) return;
    try {
      final info = await renderer.av('GetTransportInfo');
      final state = RegExp(r'<CurrentTransportState>([^<]*)<').firstMatch(info)?.group(1) ?? '';
      final pos = await renderer.av('GetPositionInfo');
      final rel = RegExp(r'<RelTime>([^<]*)<').firstMatch(pos)?.group(1);
      if (rel != null && rel.contains(':')) _pos = _parse(rel);
      final playing = state == 'PLAYING' || state == 'TRANSITIONING';
      final ended = state == 'STOPPED' && _playing && DateTime.now().isAfter(_grace) && (_seconds == 0 || _pos.inSeconds >= _seconds - 5 || _pos == Duration.zero);
      if (ended) {
        _loaded = false;
        _playing = false;
        onStatus?.call(false, Duration(seconds: _seconds), true);
        return;
      }
      if (state == 'PAUSED_PLAYBACK' || state == 'STOPPED') _playing = false;
      if (playing) _playing = true;
      onStatus?.call(_playing, _pos, false);
    } catch (_) {}
  }

  @override
  Future<void> play() async {
    await renderer.av('Play', {'Speed': '1'});
    _playing = true;
    _grace = DateTime.now().add(const Duration(seconds: 2));
    onStatus?.call(true, _pos, false);
  }

  @override
  Future<void> pause() async {
    _playing = false; // first, so the watcher never mistakes the pause for the song's end
    await renderer.av('Pause');
    onStatus?.call(false, _pos, false);
  }

  @override
  Future<void> seek(Duration d) async {
    _pos = d;
    await renderer.av('Seek', {'Unit': 'REL_TIME', 'Target': _hms(d)});
  }

  @override
  Future<void> setVolume(double v) => renderer.volume(v.round().clamp(0, 100));

  @override
  Future<void> stop() async {
    _loaded = false;
    _playing = false;
    try {
      await renderer.av('Stop');
    } catch (_) {}
  }

  @override
  void dispose() => _watch?.cancel();

  static String _hms(Duration d) => '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  static Duration _parse(String t) {
    final p = t.split('.').first.split(':').map((x) => int.tryParse(x) ?? 0).toList();
    while (p.length < 3) {
      p.insert(0, 0);
    }
    return Duration(hours: p[0], minutes: p[1], seconds: p[2]);
  }
}
