import 'package:material_ui/material_ui.dart';

/// Colors and type from the 1.2 desktop app's default dark theme
/// (archive/electron-android branch, desktop/src/shared/themes/default.ts).
class SatsumaColors {
  static const background = Color(0xFF0C0C0C);
  static const backgroundAlt = Color(0xFF080808); // sidebar
  static const surface = Color(0xFF141414);
  static const hover = Color(0xFF131313);
  static const foreground = Color(0xFFE1E1E1);
  static const muted = Color(0xFF969696);
  static const primary = Color(0xFFFF8C00);
  static const divider = Color(0xFF1C1C1C);
}

ThemeData satsumaTheme() {
  const scheme = ColorScheme.dark(
    primary: SatsumaColors.primary,
    onPrimary: Colors.black,
    secondary: SatsumaColors.primary,
    surface: SatsumaColors.background,
    onSurface: SatsumaColors.foreground,
    surfaceContainerHighest: SatsumaColors.surface,
    outline: SatsumaColors.divider,
  );
  final base = ThemeData(colorScheme: scheme, brightness: Brightness.dark, fontFamily: 'Inter', useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: SatsumaColors.background,
    canvasColor: SatsumaColors.background,
    dividerColor: SatsumaColors.divider,
    dividerTheme: const DividerThemeData(color: SatsumaColors.divider, space: 1, thickness: 1),
    listTileTheme: const ListTileThemeData(selectedColor: SatsumaColors.primary, iconColor: SatsumaColors.foreground),
    iconTheme: const IconThemeData(color: SatsumaColors.foreground, size: 20),
    textTheme: base.textTheme.apply(bodyColor: SatsumaColors.foreground, displayColor: SatsumaColors.foreground),
    sliderTheme: const SliderThemeData(
      trackHeight: 4,
      activeTrackColor: SatsumaColors.foreground,
      inactiveTrackColor: Color(0xFF3A3A3A),
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
      thumbColor: SatsumaColors.foreground,
    ),
    // Menus and dialogs on a raised dark surface with a thin border, like 1.2's Mantine popovers.
    popupMenuTheme: const PopupMenuThemeData(
      color: Color(0xFF161616),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(side: BorderSide(color: Color(0xFF2A2A2A)), borderRadius: BorderRadius.all(Radius.circular(5))),
      textStyle: TextStyle(fontSize: 13, color: SatsumaColors.foreground),
    ),
    menuTheme: const MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Color(0xFF161616)),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        side: WidgetStatePropertyAll(BorderSide(color: Color(0xFF2A2A2A))),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(5)))),
      ),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: Color(0xFF141414), surfaceTintColor: Colors.transparent),
    appBarTheme: const AppBarTheme(backgroundColor: SatsumaColors.background, elevation: 0, scrolledUnderElevation: 0),
    navigationBarTheme: const NavigationBarThemeData(backgroundColor: SatsumaColors.backgroundAlt, indicatorColor: Color(0x33FF8C00)),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: SatsumaColors.surface,
      isDense: true,
      border: OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(4))),
    ),
  );
}

/// Muted secondary text, as in the desktop tables.
TextStyle mutedText(BuildContext context, {double size = 13}) =>
    TextStyle(color: SatsumaColors.muted, fontSize: size);
