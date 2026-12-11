import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The 1.2 Android app's look: Material You colors from the wallpaper (Android 12+), or an
/// accent of your choice, in dark (optionally pure black, AMOLED) or light, like its Theme setting.
ThemeData phoneTheme(ColorScheme? dynamic, {bool amoled = true, bool light = false, Color accent = const Color(0xFFFF8C00), String? font = 'Inter'}) {
  final brightness = light ? Brightness.light : Brightness.dark;
  var scheme = dynamic ?? ColorScheme.fromSeed(seedColor: accent, brightness: brightness);
  if (amoled && !light) scheme = scheme.copyWith(surface: Colors.black, surfaceContainerLowest: Colors.black);
  PhoneText.apply(light);
  // Shared widgets (covers, lists, dialogs) read the desktop palette, so it follows along.
  SatsumaColors.apply(appThemes[light ? 'default-light' : 'default-dark']!, accent: scheme.primary);
  final bg = scheme.surface;
  final base = ThemeData(colorScheme: scheme, brightness: brightness, fontFamily: font, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: bg,
    canvasColor: bg,
    appBarTheme: AppBarTheme(backgroundColor: bg, surfaceTintColor: Colors.transparent, scrolledUnderElevation: 0),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: bg,
      indicatorColor: scheme.secondaryContainer,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysHide,
      height: 64,
      iconTheme: WidgetStatePropertyAll(IconThemeData(color: scheme.onSurface, size: 24)),
    ),
  );
}

/// The 1.2 Android text styles (styles.xml), with its dark and light mode colors.
class PhoneText {
  static Color title = const Color(0xFFDADADA);
  static Color subtitle = const Color(0xFF9B9B9B);

  static void apply(bool light) {
    title = light ? const Color(0xFF1F1F1F) : const Color(0xFFDADADA);
    subtitle = light ? const Color(0xFF5F5F5F) : const Color(0xFF9B9B9B);
  }

  static TextStyle get labelMedium => TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: title);
  static TextStyle get labelSmall => TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: subtitle);
  static TextStyle get titleLarge => TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: title);
  static TextStyle get headlineMedium => TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: title);
  static TextStyle get titleMedium => TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: subtitle);
}
