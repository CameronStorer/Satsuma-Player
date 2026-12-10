import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'models.dart';
import 'player.dart';

/// Discord Rich Presence (1.2 desktop's setting): shows the song playing on your Discord profile,
/// through the Discord app's local IPC socket (a named pipe on Windows). Off by default.
class DiscordPresence {
  DiscordPresence(this.engine);
  final PlayerEngine engine;

  bool enabled = false;
  String clientId = '';
  bool showPaused = true;
  bool listening = false;

  _Pipe? _pipe;
  String? _pipeClient;
  String _sent = '';
  Timer? _debounce;
  DateTime _retryAfter = DateTime.fromMillisecondsSinceEpoch(0);

  void start() {
    engine.addListener(_changed);
    engine.progress.addListener(_seeked);
    _changed();
  }

  Duration _lastPos = Duration.zero;

  /// A jump in the position (a seek) moves the time bar on Discord.
  void _seeked() {
    final p = engine.position;
    if ((p - _lastPos).inSeconds.abs() > 3) _changed();
    _lastPos = p;
  }

  /// Settings changed or the player did: send at most about once a second.
  void _changed() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), _update);
  }

  void apply({required bool enabled, required String clientId, required bool showPaused, required bool listening}) {
    final changedClient = clientId != this.clientId;
    this.enabled = enabled;
    this.clientId = clientId;
    this.showPaused = showPaused;
    this.listening = listening;
    if (changedClient || !enabled) _close();
    _sent = '';
    _changed();
  }

  bool _busy = false;

  Future<void> _update() async {
    if (_busy) return _changed(); // one at a time
    _busy = true;
    try {
      await _updateNow();
    } finally {
      _busy = false;
    }
  }

  Future<void> _updateNow() async {
    final song = engine.current;
    final show = enabled && clientId.isNotEmpty && !engine.privateMode && song != null && (engine.playing || showPaused);
    if (!show) {
      if (_pipe != null && _sent != 'clear') {
        await _send(null);
        _sent = 'clear';
      }
      return;
    }
    final activity = _activity(song);
    final key = jsonEncode(activity);
    if (key == _sent) return;
    if (await _send(activity)) _sent = key;
  }

  Map<String, dynamic> _activity(Song s) {
    String cut(String v) => v.length < 2 ? v.padRight(2) : (v.length > 127 ? '${v.substring(0, 126)}…' : v);
    final start = DateTime.now().subtract(engine.position).millisecondsSinceEpoch;
    return {
      'type': listening ? 2 : 0,
      'details': cut(s.title),
      'state': cut(s.artist.isEmpty ? 'Unknown artist' : s.artist),
      if (engine.playing && s.duration > 0) 'timestamps': {'start': (start ~/ 1000) * 1000, 'end': (start ~/ 1000) * 1000 + s.duration * 1000},
      'assets': {
        'large_image': 'icon',
        'large_text': cut(s.album.isEmpty ? 'Unknown album' : s.album),
        'small_image': engine.playing ? 'playing' : 'paused',
        'small_text': engine.playing ? 'Playing' : 'Paused',
      },
      'instance': false,
    };
  }

  Future<bool> _send(Map<String, dynamic>? activity) async {
    final pipe = await _connect();
    if (pipe == null) return false;
    try {
      pipe.write(1, {
        'cmd': 'SET_ACTIVITY',
        'args': {'pid': pid, 'activity': activity},
        'nonce': '${DateTime.now().microsecondsSinceEpoch}',
      });
      pipe.drain();
      return true;
    } catch (_) {
      _close(); // Discord closed: try again later
      return false;
    }
  }

  Future<_Pipe?> _connect() async {
    if (_pipe != null && _pipeClient == clientId) return _pipe;
    if (DateTime.now().isBefore(_retryAfter)) return null;
    _close();
    for (var i = 0; i < 10 && _pipe == null; i++) {
      for (final path in _paths(i)) {
        try {
          final p = Platform.isWindows ? _WindowsPipe.open(path) : await _UnixPipe.open(path);
          if (p == null) continue;
          p.write(0, {'v': 1, 'client_id': clientId});
          _pipe = p;
          _pipeClient = clientId;
          break;
        } catch (_) {}
      }
    }
    if (_pipe == null) _retryAfter = DateTime.now().add(const Duration(seconds: 30)); // Discord not running
    return _pipe;
  }

  static List<String> _paths(int i) {
    if (Platform.isWindows) return ['\\\\?\\pipe\\discord-ipc-$i'];
    final env = Platform.environment;
    final base = (env['XDG_RUNTIME_DIR'] ?? env['TMPDIR'] ?? env['TMP'] ?? env['TEMP'] ?? '/tmp').replaceAll(RegExp(r'/+$'), '');
    return [
      '$base/discord-ipc-$i',
      '$base/app/com.discordapp.Discord/discord-ipc-$i', // Flatpak
      '$base/snap.discord/discord-ipc-$i', // Snap
      '$base/.flatpak/dev.vencord.Vesktop/xdg-run/discord-ipc-$i', // Vesktop
    ];
  }

  void _close() {
    _pipe?.close();
    _pipe = null;
    _pipeClient = null;
  }

  void dispose() {
    engine.removeListener(_changed);
    engine.progress.removeListener(_seeked);
    _debounce?.cancel();
    final pipe = _pipe;
    if (pipe != null) {
      try {
        pipe.write(1, {'cmd': 'SET_ACTIVITY', 'args': {'pid': pid, 'activity': null}, 'nonce': 'bye'});
      } catch (_) {}
    }
    _close();
  }
}

/// One Discord IPC frame: opcode and length (little-endian 32-bit), then JSON.
Uint8List _frame(int op, Object body) {
  final json = utf8.encode(jsonEncode(body));
  final out = Uint8List(8 + json.length);
  ByteData.sublistView(out)
    ..setUint32(0, op, Endian.little)
    ..setUint32(4, json.length, Endian.little);
  out.setRange(8, out.length, json);
  return out;
}

abstract class _Pipe {
  void write(int op, Object body);
  void drain();
  void close();
}

/// Linux and macOS: a Unix socket. Replies are read and dropped as they come.
class _UnixPipe implements _Pipe {
  _UnixPipe(this._socket) {
    _socket.listen((_) {}, onError: (_) => _closed = true, onDone: () => _closed = true, cancelOnError: true);
  }
  final Socket _socket;
  bool _closed = false;

  static Future<_Pipe?> open(String path) async {
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) return null;
    return _UnixPipe(await Socket.connect(InternetAddress(path, type: InternetAddressType.unix), 0, timeout: const Duration(seconds: 2)));
  }

  @override
  void write(int op, Object body) {
    if (_closed) throw const SocketException('closed');
    _socket.add(_frame(op, body));
  }

  @override
  void drain() {}

  @override
  void close() => _socket.destroy();
}

/// Windows: the named pipe, through kernel32 (dart:io can't open pipes for writing).
class _WindowsPipe implements _Pipe {
  _WindowsPipe(this._handle);
  final int _handle;

  static final _k32 = DynamicLibrary.open('kernel32.dll');
  static final _createFile = _k32.lookupFunction<
      IntPtr Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Void>, Uint32, Uint32, IntPtr),
      int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)>('CreateFileW');
  static final _writeFile = _k32.lookupFunction<
      Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
      int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)>('WriteFile');
  static final _readFile = _k32.lookupFunction<
      Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
      int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)>('ReadFile');
  static final _peek = _k32.lookupFunction<
      Int32 Function(IntPtr, Pointer<Void>, Uint32, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>),
      int Function(int, Pointer<Void>, int, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>)>('PeekNamedPipe');
  static final _closeHandle = _k32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

  static _Pipe? open(String path) {
    final name = path.toNativeUtf16();
    try {
      // GENERIC_READ | GENERIC_WRITE, OPEN_EXISTING
      final h = _createFile(name, 0x80000000 | 0x40000000, 0, nullptr, 3, 0, 0);
      return h == -1 || h == 0 ? null : _WindowsPipe(h);
    } finally {
      calloc.free(name);
    }
  }

  @override
  void write(int op, Object body) {
    final bytes = _frame(op, body);
    final buf = calloc<Uint8>(bytes.length);
    final done = calloc<Uint32>();
    try {
      buf.asTypedList(bytes.length).setAll(0, bytes);
      if (_writeFile(_handle, buf, bytes.length, done, nullptr) == 0) throw const FileSystemException('Discord pipe closed');
    } finally {
      calloc.free(buf);
      calloc.free(done);
    }
  }

  @override
  void drain() {
    final avail = calloc<Uint32>();
    try {
      if (_peek(_handle, nullptr, 0, nullptr, avail, nullptr) == 0 || avail.value == 0) return;
      final n = avail.value;
      final buf = calloc<Uint8>(n);
      final got = calloc<Uint32>();
      _readFile(_handle, buf, n, got, nullptr);
      calloc.free(buf);
      calloc.free(got);
    } finally {
      calloc.free(avail);
    }
  }

  @override
  void close() => _closeHandle(_handle);
}
