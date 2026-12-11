import 'package:flutter_test/flutter_test.dart';
import 'package:satsuma/core/chromecast.dart';

void main() {
  test('Cast v2 frames round-trip', () {
    final frame = encodeCastMessage(source: 'sender-0', destination: 'receiver-0', namespace: 'urn:x-cast:com.google.cast.media', payload: '{"type":"PLAY","é":1}');
    expect(frame.sublist(0, 4), [0, 0, 0, frame.length - 4]);
    final m = decodeCastMessage(frame.sublist(4))!;
    expect(m.namespace, 'urn:x-cast:com.google.cast.media');
    expect(m.payload, '{"type":"PLAY","é":1}');
  });
}
