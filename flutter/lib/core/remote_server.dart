import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'player.dart';

/// 1.2 desktop's remote control server: a web page on the local network (default port 4333)
/// that shows what is playing and controls it, with the queue and playlists. Basic auth when a
/// username or password is set.
class RemoteServer {
  RemoteServer(this.engine, {required this.setStarred, required this.setRating});
  final PlayerEngine engine;
  final void Function(String id, bool on) setStarred;
  final void Function(String id, int rating, int previous) setRating;

  HttpServer? _server;
  String _config = '';
  String _auth = '';

  /// Starts, restarts (new port or credentials) or stops the server. Returns an error, if any.
  Future<String?> apply({required bool enabled, required int port, required String user, required String password}) async {
    final config = enabled ? '$port|$user|$password' : '';
    if (config == _config) return null;
    _config = config;
    await _server?.close(force: true);
    _server = null;
    if (!enabled) return null;
    _auth = user.isEmpty && password.isEmpty ? '' : 'Basic ${base64.encode(utf8.encode('$user:$password'))}';
    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, port)
        ..listen(_handle, onError: (_) {});
      return null;
    } catch (e) {
      _config = '';
      return 'Remote control server: port $port is not available';
    }
  }

  Future<void> dispose() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    try {
      if (_auth.isNotEmpty && req.headers.value(HttpHeaders.authorizationHeader) != _auth) {
        res.statusCode = HttpStatus.unauthorized;
        res.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Basic realm="Satsuma Player"');
        await res.close();
        return;
      }
      switch ((req.method, req.uri.path)) {
        case ('GET', '/'):
          res.headers.contentType = ContentType.html;
          res.write(remotePage);
        case ('GET', '/api/state'):
          _json(res, _state());
        case ('GET', '/api/playlists'):
          _json(res, [
            for (final p in await engine.subsonic.playlists()) {'id': p.id, 'name': p.name, 'songs': p.songCount, 'cover': p.coverArt},
          ]);
        case ('GET', '/api/cover'):
          final url = engine.subsonic.coverUrl(req.uri.queryParameters['id'], size: int.tryParse(req.uri.queryParameters['size'] ?? '') ?? 300);
          final r = url == null ? null : await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
          if (r == null || r.statusCode != 200) {
            res.statusCode = HttpStatus.notFound;
          } else {
            res.headers.set(HttpHeaders.contentTypeHeader, r.headers['content-type'] ?? 'image/jpeg');
            res.headers.set(HttpHeaders.cacheControlHeader, 'max-age=86400');
            res.add(r.bodyBytes);
          }
        case ('POST', '/api/cmd'):
          final body = jsonDecode(await utf8.decodeStream(req)) as Map<String, dynamic>;
          await _command(body['cmd'] as String? ?? '', body['value']);
          await Future<void>.delayed(const Duration(milliseconds: 200)); // let the player settle
          _json(res, _state());
        default:
          res.statusCode = HttpStatus.notFound;
      }
    } catch (e) {
      res.statusCode = HttpStatus.internalServerError;
      res.write('$e');
    }
    await res.close();
  }

  void _json(HttpResponse res, Object body) {
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(body));
  }

  Map<String, dynamic> _state() {
    final s = engine.current;
    final q = engine.queue;
    final from = (engine.index - 50).clamp(0, q.length);
    final to = (engine.index + 150).clamp(0, q.length);
    return {
      'song': s == null
          ? null
          : {'id': s.id, 'title': s.title, 'artist': s.artist, 'album': s.album, 'cover': s.coverArt, 'starred': s.starred, 'rating': s.rating},
      'playing': engine.playing,
      'position': engine.position.inMilliseconds / 1000,
      'duration': engine.duration.inMilliseconds / 1000,
      'volume': engine.volume,
      'repeat': engine.repeat.name,
      'index': engine.index,
      'queueStart': from,
      'queue': [for (var i = from; i < to; i++) {'title': q[i].title, 'artist': q[i].artist}],
    };
  }

  Future<void> _command(String cmd, Object? value) async {
    final s = engine.current;
    switch (cmd) {
      case 'toggle':
        await engine.toggle();
      case 'next':
        await engine.next();
      case 'previous':
        await engine.previous();
      case 'seek':
        await engine.seek(Duration(milliseconds: ((value as num) * 1000).round()));
      case 'volume':
        engine.setVolume((value as num).toDouble().clamp(0, 100));
      case 'jump':
        await engine.jump(value as int);
      case 'repeat':
        await engine.cycleRepeat();
      case 'shuffle':
        await engine.shuffleUpcoming();
      case 'favorite' when s != null:
        s.starred = !s.starred;
        setStarred(s.id, s.starred);
        engine.touch();
      case 'rate' when s != null:
        final old = s.rating;
        s.rating = value as int;
        setRating(s.id, s.rating, old);
        engine.touch();
      case 'playlist':
        final songs = await engine.subsonic.playlistSongs(value as String);
        if (songs.isNotEmpty) await engine.setQueue(songs, 0);
    }
  }
}

const remotePage = r'''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#0c0c0c">
<title>Satsuma Player remote</title>
<style>
:root { --bg:#0c0c0c; --surface:#161616; --fg:#e1e1e1; --muted:#969696; --accent:#ff8c00; }
* { box-sizing:border-box; -webkit-tap-highlight-color:transparent; }
body { margin:0; background:var(--bg); color:var(--fg); font:15px/1.4 Inter, system-ui, sans-serif; padding-bottom:64px; }
main { max-width:520px; margin:0 auto; padding:16px; }
nav { position:fixed; bottom:0; left:0; right:0; display:flex; background:#080808; border-top:1px solid #1c1c1c; }
nav button { flex:1; padding:16px 0; background:none; border:0; color:var(--muted); font:inherit; font-weight:600; }
nav button.on { color:var(--accent); }
.page { display:none; } .page.on { display:block; }
#art { width:100%; aspect-ratio:1; border-radius:6px; background:var(--surface) center/cover; margin:8px 0 20px; }
h1 { font-size:22px; margin:0; } .sub { color:var(--muted); margin:2px 0 0; }
.row { display:flex; align-items:center; justify-content:space-between; gap:8px; }
.controls { justify-content:center; gap:20px; margin:16px 0; }
.btn { background:none; border:0; color:var(--fg); font-size:22px; width:48px; height:48px; border-radius:50%; }
.btn.big { background:var(--fg); color:var(--bg); width:64px; height:64px; font-size:26px; }
.btn.on { color:var(--accent); }
input[type=range] { width:100%; accent-color:var(--accent); }
.time { color:var(--muted); font-size:12px; }
.stars { justify-content:center; gap:4px; }
.stars button { background:none; border:0; font-size:22px; color:#555; padding:0 2px; }
.stars button.on { color:var(--accent); }
.item { padding:12px 8px; border-bottom:1px solid #1c1c1c; cursor:pointer; }
.item.on .t { color:var(--accent); }
.item .a { color:var(--muted); font-size:13px; }
</style>
</head>
<body>
<main>
<section id="now" class="page on">
  <div id="art"></div>
  <div class="row"><div><h1 id="title">Nothing playing</h1><p class="sub" id="artist"></p></div>
    <button class="btn" id="fav" onclick="cmd('favorite')">&#9825;</button></div>
  <input type="range" id="seek" min="0" max="1" step="0.1" value="0">
  <div class="row time"><span id="pos">0:00</span><span id="dur">0:00</span></div>
  <div class="row controls">
    <button class="btn" onclick="cmd('shuffle')" title="Shuffle">&#8644;</button>
    <button class="btn" onclick="cmd('previous')">&#9198;</button>
    <button class="btn big" id="play" onclick="cmd('toggle')">&#9654;</button>
    <button class="btn" onclick="cmd('next')">&#9197;</button>
    <button class="btn" id="repeat" onclick="cmd('repeat')" title="Repeat">&#8635;</button>
  </div>
  <div class="row stars" id="stars"></div>
  <div class="row" style="margin-top:12px"><span>&#128264;</span><input type="range" id="vol" min="0" max="100"><span>&#128266;</span></div>
</section>
<section id="queue" class="page"></section>
<section id="lists" class="page"></section>
</main>
<nav><button class="on" data-p="now">Now playing</button><button data-p="queue">Queue</button><button data-p="lists">Playlists</button></nav>
<script>
let st = null, seeking = false, cover = null;
const $ = (id) => document.getElementById(id);
const fmt = (s) => { s = Math.max(0, Math.floor(s)); return Math.floor(s / 60) + ':' + String(s % 60).padStart(2, '0'); };
const esc = (t) => String(t).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
async function cmd(c, value) {
  const r = await fetch('api/cmd', { method: 'POST', body: JSON.stringify({ cmd: c, value }) });
  if (r.ok) show(await r.json());
}
async function poll() {
  try { const r = await fetch('api/state'); if (r.ok) show(await r.json()); } catch (e) {}
}
function show(s) {
  st = s;
  const song = s.song;
  $('title').textContent = song ? song.title : 'Nothing playing';
  $('artist').textContent = song ? song.artist + ' - ' + song.album : '';
  if (song && song.cover !== cover) { cover = song.cover; $('art').style.backgroundImage = cover ? 'url(api/cover?size=600&id=' + encodeURIComponent(cover) + ')' : ''; }
  $('play').innerHTML = s.playing ? '&#10074;&#10074;' : '&#9654;';
  $('fav').innerHTML = song && song.starred ? '&#9829;' : '&#9825;';
  $('fav').classList.toggle('on', !!(song && song.starred));
  $('repeat').classList.toggle('on', s.repeat !== 'none');
  $('repeat').innerHTML = s.repeat === 'single' ? '&#8635;1' : '&#8635;';
  if (!seeking) { $('seek').max = s.duration || 1; $('seek').value = s.position; }
  $('pos').textContent = fmt(s.position); $('dur').textContent = fmt(s.duration);
  if (document.activeElement !== $('vol')) $('vol').value = s.volume;
  $('stars').innerHTML = song ? [1, 2, 3, 4, 5].map((n) => '<button class="' + (n <= song.rating ? 'on' : '') + '" onclick="cmd(\'rate\',' + (n === song.rating ? 0 : n) + ')">&#9733;</button>').join('') : '';
  $('queue').innerHTML = s.queue.map((q, i) => { const n = s.queueStart + i;
    return '<div class="item' + (n === s.index ? ' on' : '') + '" onclick="cmd(\'jump\',' + n + ')"><div class="t">' + esc(q.title) + '</div><div class="a">' + esc(q.artist) + '</div></div>'; }).join('') || '<p class="sub">The queue is empty</p>';
}
$('seek').oninput = () => { seeking = true; $('pos').textContent = fmt($('seek').value); };
$('seek').onchange = () => { seeking = false; cmd('seek', Number($('seek').value)); };
$('vol').onchange = () => cmd('volume', Number($('vol').value));
document.querySelectorAll('nav button').forEach((b) => b.onclick = async () => {
  document.querySelectorAll('nav button, .page').forEach((e) => e.classList.remove('on'));
  b.classList.add('on'); $(b.dataset.p).classList.add('on');
  if (b.dataset.p === 'queue') { const on = document.querySelector('#queue .item.on'); if (on) on.scrollIntoView({ block: 'center' }); }
  if (b.dataset.p === 'lists') {
    const r = await fetch('api/playlists');
    const lists = r.ok ? await r.json() : [];
    $('lists').innerHTML = lists.map((p) => '<div class="item" onclick="cmd(\'playlist\',\'' + esc(p.id) + '\')"><div class="t">' + esc(p.name) + '</div><div class="a">' + p.songs + ' songs</div></div>').join('') || '<p class="sub">No playlists</p>';
  }
});
poll(); setInterval(poll, 1000);
</script>
</body>
</html>
''';
