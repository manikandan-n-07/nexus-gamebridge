import 'package:flutter/material.dart';

/// Strict Black & White monochrome palette for maximum legibility and OLED contrast.
abstract final class BwColors {
  static const Color bg = Color(0xFF000000);
  static const Color surface = Color(0xFF0B0B0B);
  static const Color card = Color(0xFF141414);
  static const Color cardRaised = Color(0xFF1E1E1E);
  static const Color border = Color(0xFF3E3E3E);
  static const Color borderStrong = Color(0xFFFFFFFF);
  static const Color white = Color(0xFFFFFFFF);
  static const Color muted = Color(0xFFB5B5B5);
  static const Color dim = Color(0xFF6B6B6B);
  static const Color black = Color(0xFF000000);
}

ThemeData buildBwTheme() {
  const scheme = ColorScheme.dark(
    brightness: Brightness.dark,
    primary: BwColors.white,
    onPrimary: BwColors.black,
    secondary: BwColors.white,
    onSecondary: BwColors.black,
    surface: BwColors.surface,
    onSurface: BwColors.white,
    error: BwColors.white,
    onError: BwColors.black,
    outline: BwColors.border,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: BwColors.bg,
    canvasColor: BwColors.bg,
    cardColor: BwColors.card,
    dividerColor: BwColors.border,
    textTheme: const TextTheme(
      bodyLarge: TextStyle(color: BwColors.white),
      bodyMedium: TextStyle(color: BwColors.white),
      bodySmall: TextStyle(color: BwColors.muted),
      titleMedium: TextStyle(color: BwColors.white, fontWeight: FontWeight.w700),
      labelLarge: TextStyle(color: BwColors.white, fontWeight: FontWeight.w700),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: BwColors.bg,
      labelStyle: const TextStyle(color: BwColors.muted, fontSize: 13),
      hintStyle: const TextStyle(color: BwColors.dim, fontSize: 13),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: BwColors.border, width: 1.2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: BwColors.white, width: 1.8),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: BwColors.white,
        foregroundColor: BwColors.black,
        disabledBackgroundColor: BwColors.cardRaised,
        disabledForegroundColor: BwColors.dim,
        elevation: 0,
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        backgroundColor: BwColors.bg,
        foregroundColor: BwColors.white,
        side: const BorderSide(color: BwColors.white, width: 1.4),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: BwColors.white,
      inactiveTrackColor: BwColors.border,
      thumbColor: BwColors.white,
      overlayColor: Color(0x33FFFFFF),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? BwColors.black : BwColors.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? BwColors.white : BwColors.cardRaised,
      ),
      trackOutlineColor: WidgetStateProperty.all(BwColors.border),
    ),
  );
}
