import 'dart:async';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// The most common color of an image (fast-average-color's "dominant"), from a tiny copy.
Future<Color?> dominantColor(ImageProvider provider) async {
  final done = Completer<ui.Image?>();
  final stream = ResizeImage(provider, width: 24, height: 24).resolve(ImageConfiguration.empty);
  late final ImageStreamListener l;
  l = ImageStreamListener((info, _) {
    done.complete(info.image);
    stream.removeListener(l);
  }, onError: (_, _) {
    done.complete(null);
    stream.removeListener(l);
  });
  stream.addListener(l);
  final image = await done.future;
  final data = await image?.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) return null;
  final buckets = <int, List<int>>{};
  for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
    final r = data.getUint8(i), g = data.getUint8(i + 1), b = data.getUint8(i + 2), a = data.getUint8(i + 3);
    if (a < 128) continue;
    final key = (r >> 4) << 8 | (g >> 4) << 4 | (b >> 4);
    final sum = buckets.putIfAbsent(key, () => [0, 0, 0, 0]);
    sum[0] += r;
    sum[1] += g;
    sum[2] += b;
    sum[3]++;
  }
  if (buckets.isEmpty) return null;
  final top = buckets.values.reduce((a, b) => a[3] >= b[3] ? a : b);
  return Color.fromARGB(255, top[0] ~/ top[3], top[1] ~/ top[3], top[2] ~/ top[3]);
}
