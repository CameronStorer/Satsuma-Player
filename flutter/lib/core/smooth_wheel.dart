import 'dart:async';
import 'dart:math';
import 'dart:ui';

/// Smooth mouse wheel scrolling everywhere, like the 1.2 desktop app (Chromium): each wheel
/// notch is handed to the app as a quick run of small scrolls that ease out, instead of one
/// jump. New notches during the glide add to it. Trackpads (small deltas) pass straight through.
class SmoothWheel {
  static PointerDataPacketCallback? _forward;
  static PointerData? _last;
  static double _dx = 0, _dy = 0;
  static Timer? _timer;

  /// Glide time constant: about 95% of a notch is scrolled after 3x this.
  static const _tau = 40.0;
  static const _tick = Duration(milliseconds: 8);

  static void install() {
    final d = PlatformDispatcher.instance;
    final forward = d.onPointerDataPacket;
    if (forward == null || _forward != null) return;
    _forward = forward;
    d.onPointerDataPacket = (packet) {
      final pass = <PointerData>[];
      for (final p in packet.data) {
        if (p.signalKind == PointerSignalKind.scroll && p.kind == PointerDeviceKind.mouse && max(p.scrollDeltaX.abs(), p.scrollDeltaY.abs()) >= 20) {
          // A new direction drops what's left of the old glide.
          if (_dy != 0 && p.scrollDeltaY.sign != _dy.sign) _dy = 0;
          if (_dx != 0 && p.scrollDeltaX.sign != _dx.sign) _dx = 0;
          _dx += p.scrollDeltaX;
          _dy += p.scrollDeltaY;
          _last = p;
          _timer ??= Timer.periodic(_tick, (_) => _step());
        } else {
          pass.add(p);
        }
      }
      if (pass.isNotEmpty) forward(PointerDataPacket(data: pass));
    };
  }

  static void _step() {
    final k = 1 - exp(-_tick.inMilliseconds / _tau);
    var sx = _dx * k, sy = _dy * k;
    if (_dx.abs() < 1) sx = _dx;
    if (_dy.abs() < 1) sy = _dy;
    _dx -= sx;
    _dy -= sy;
    final p = _last!;
    if (sx != 0 || sy != 0) {
      _forward!(PointerDataPacket(data: [
        PointerData(
          viewId: p.viewId,
          timeStamp: p.timeStamp,
          change: p.change,
          kind: p.kind,
          signalKind: PointerSignalKind.scroll,
          device: p.device,
          pointerIdentifier: p.pointerIdentifier,
          physicalX: p.physicalX,
          physicalY: p.physicalY,
          buttons: p.buttons,
          scrollDeltaX: sx,
          scrollDeltaY: sy,
        ),
      ]));
    }
    if (_dx == 0 && _dy == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }
}
