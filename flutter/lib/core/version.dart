/// The app version shown in Settings and the app menu (keep in step with pubspec.yaml).
const appVersion = '2.1.0';

/// True when [a] (like 2.1.0) is a later version than [b].
bool isNewerVersion(String a, String b) {
  List<int> parts(String v) => [for (final p in v.split(RegExp(r'[.+-]')).take(3)) int.tryParse(p) ?? 0];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
    if (d != 0) return d > 0;
  }
  return false;
}
