import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The 1.2 Android app's look: Material You colors from the wallpaper (Android 12+), Satsuma
/// orange elsewhere, and the AMOLED (pure black) dark style.
ThemeData phoneTheme(ColorScheme? dynamic, {bool amoled = true}) {
  var scheme = dynamic ?? ColorScheme.fromSeed(seedColor: SatsumaColors.primary, brightness: Brightness.dark);
  if (amoled) scheme = scheme.copyWith(surface: Colors.black, surfaceContainerLowest: Colors.black);
  final bg = scheme.surface;
  final base = ThemeData(colorScheme: scheme, brightness: Brightness.dark, fontFamily: 'Inter', useMaterial3: true);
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

/// The 1.2 Android text styles (styles.xml), dark mode colors.
class PhoneText {
  static const title = Color(0xFFDADADA);
  static const subtitle = Color(0xFF9B9B9B);
  static const labelMedium = TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: title);
  static const labelSmall = TextStyle(fontSize: 12, fontWeight: FontWeight.w400, color: subtitle);
  static const titleLarge = TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: title);
  static const headlineMedium = TextStyle(fontSize: 24, fontWeight: FontWeight.w700, color: title);
  static const titleMedium = TextStyle(fontSize: 14, fontWeight: FontWeight.w400, color: subtitle);
}
