import 'package:material_ui/material_ui.dart';

import 'themes.dart';

export 'themes.dart';

/// Colors and type from the 1.2 desktop app's default dark theme
/// (legacy branch, desktop/src/shared/themes/default.ts).
/// Set from the chosen theme ([apply]); the defaults are 1.2's Default Dark.
class SatsumaColors {
  static Color background = const Color(0xFF0C0C0C);
  static Color backgroundAlt = const Color(0xFF080808); // sidebar
  static Color surface = const Color(0xFF141414);
  static Color hover = const Color(0xFF131313);
  static Color foreground = const Color(0xFFE1E1E1);
  static Color muted = const Color(0xFF969696);
  static Color primary = const Color(0xFFFF8C00);
  static Color divider = const Color(0xFF1C1C1C);

  /// Menus, popovers and raised cards.
  static Color raised = const Color(0xFF161616);

  /// Thin borders and the empty part of sliders.
  static Color border = const Color(0xFF2A2A2A);
  static Color track = Color(0xFF3A3A3A);
  static bool dark = true;

  static void apply(AppThemeColors t, {Color? accent}) {
    Color mix(double f) => Color.lerp(t.background, t.foreground, f)!;
    background = t.background;
    backgroundAlt = t.backgroundAlt;
    surface = t.surface;
    foreground = t.foreground;
    muted = t.muted;
    primary = accent ?? t.primary;
    dark = t.dark;
    hover = Color.lerp(t.background, t.surface, 0.6)!;
    divider = mix(0.06);
    raised = Color.lerp(t.surface, t.foreground, 0.02)!;
    border = mix(0.13);
    track = mix(0.2);
  }
}

/// Settings > Font (1.2's built-in, system or custom font). Big titles use Inter's display cut,
/// like the browser picks for large text; any other font is used as is.
String appFont = 'Inter';
String get displayFont => appFont == 'Inter' ? 'InterDisplay' : appFont;

ThemeData satsumaTheme() {
  final scheme = (SatsumaColors.dark ? ColorScheme.dark : ColorScheme.light)(
    primary: SatsumaColors.primary,
    onPrimary: SatsumaColors.dark ? Colors.black : Colors.white,
    secondary: SatsumaColors.primary,
    surface: SatsumaColors.background,
    onSurface: SatsumaColors.foreground,
    surfaceContainerHighest: SatsumaColors.surface,
    outline: SatsumaColors.divider,
  );
  final base = ThemeData(colorScheme: scheme, brightness: SatsumaColors.dark ? Brightness.dark : Brightness.light, fontFamily: appFont, useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: SatsumaColors.background,
    // Keyboard focus (Tab) needs to be visible: the default 12 % overlay vanishes on these dark surfaces.
    focusColor: SatsumaColors.primary.withValues(alpha: 0.3),
    canvasColor: SatsumaColors.background,
    dividerColor: SatsumaColors.divider,
    dividerTheme: DividerThemeData(color: SatsumaColors.divider, space: 1, thickness: 1),
    listTileTheme: ListTileThemeData(selectedColor: SatsumaColors.primary, iconColor: SatsumaColors.foreground),
    iconTheme: IconThemeData(color: SatsumaColors.foreground, size: 20),
    textTheme: base.textTheme.apply(bodyColor: SatsumaColors.foreground, displayColor: SatsumaColors.foreground),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: SatsumaColors.foreground,
      inactiveTrackColor: SatsumaColors.track,
      thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
      overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
      thumbColor: SatsumaColors.foreground,
    ),
    // Menus and dialogs on a raised dark surface with a thin border, like 1.2's Mantine popovers.
    popupMenuTheme: PopupMenuThemeData(
      color: SatsumaColors.raised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(side: BorderSide(color: SatsumaColors.border), borderRadius: BorderRadius.all(Radius.circular(5))),
      textStyle: TextStyle(fontSize: 13, color: SatsumaColors.foreground),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(SatsumaColors.raised),
        surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        side: WidgetStatePropertyAll(BorderSide(color: SatsumaColors.border)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(5)))),
      ),
    ),
    dialogTheme: DialogThemeData(backgroundColor: SatsumaColors.surface, surfaceTintColor: Colors.transparent),
    appBarTheme: AppBarTheme(backgroundColor: SatsumaColors.background, elevation: 0, scrolledUnderElevation: 0),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: SatsumaColors.backgroundAlt, indicatorColor: SatsumaColors.primary.withValues(alpha: 0.2)),
    inputDecorationTheme: InputDecorationTheme(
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
