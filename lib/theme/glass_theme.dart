import 'package:flutter/material.dart';

/// Cool, mineral colors used by the clock workspace and its glass surfaces.
abstract final class GlassPalette {
  static const accent = Color(0xFF18A7B8);
  static const accentDeep = Color(0xFF087B8D);
  static const ink = Color(0xFF12313C);
  static const mutedInk = Color(0xFF4B6870);
  static const ice = Color(0xFFF3FAF8);
  static const fallback = Color(0xFFF2F7F5);
  static const fallbackRaised = Color(0xFFFCFEFD);
  static const edge = Color(0xD9FFFFFF);
  static const edgeSoft = Color(0x66718B8D);
  static const surfaceTint = Color(0x5CF5FFFC);
  static const surfaceTintLow = Color(0x38D9EEE9);
  static const selected = Color(0xFFC8F1EE);
  static const today = Color(0xFFB8E8E3);
  static const holiday = Color(0xFFD47A63);
  static const solarTerm = Color(0xFF3D9B79);
}

abstract final class GlassTheme {
  static const bodyFontFamily = 'Noto Sans SC';
  static const clockFontFamily = 'Cascadia Mono';

  static ThemeData get light => ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: const ColorScheme.light(
          primary: GlassPalette.accentDeep,
          onPrimary: Colors.white,
          secondary: GlassPalette.accent,
          onSecondary: GlassPalette.ink,
          tertiary: GlassPalette.solarTerm,
          onTertiary: Colors.white,
          surface: GlassPalette.fallbackRaised,
          onSurface: GlassPalette.ink,
          error: Color(0xFFB84848),
          onError: Colors.white,
          outline: Color(0xFF8CA7A8),
          outlineVariant: Color(0xFFD2E1DE),
          surfaceTint: GlassPalette.accent,
        ),
        fontFamily: bodyFontFamily,
        scaffoldBackgroundColor: Colors.transparent,
        dividerColor: const Color(0x387A96A7),
        textTheme: const TextTheme().apply(
          fontFamily: bodyFontFamily,
          bodyColor: GlassPalette.ink,
          displayColor: GlassPalette.ink,
        ),
        iconTheme: const IconThemeData(color: GlassPalette.mutedInk),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: GlassPalette.fallbackRaised.withAlpha(225),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: GlassPalette.edgeSoft),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: GlassPalette.edgeSoft),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(
              color: GlassPalette.accentDeep,
              width: 1.4,
            ),
          ),
          labelStyle: const TextStyle(color: GlassPalette.mutedInk),
          hintStyle: const TextStyle(color: GlassPalette.mutedInk),
        ),
      );
}
