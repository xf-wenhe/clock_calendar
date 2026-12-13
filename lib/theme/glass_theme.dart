import 'package:flutter/material.dart';

/// Warm paper, forest ink, and copper colors used across the clock workspace.
abstract final class GlassPalette {
  static const accent = Color(0xFFB75F43);
  static const accentDeep = Color(0xFF245A4A);
  static const ink = Color(0xFF17211B);
  static const mutedInk = Color(0xFF59635B);
  static const ice = Color(0xFFF4F1E9);
  static const fallback = Color(0xFFF3F0E8);
  static const fallbackRaised = Color(0xFFFBF9F3);
  static const edge = Color(0xBFFFFFFF);
  static const edgeSoft = Color(0x667D8279);
  static const surfaceTint = Color(0x59F8F3E9);
  static const surfaceTintLow = Color(0x38E8E2D5);
  static const selected = Color(0xFF245A4A);
  static const today = Color(0xFFDDE7D9);
  static const holiday = Color(0xFFB75F43);
  static const solarTerm = Color(0xFF54806A);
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
          outline: Color(0xFF9B9A8F),
          outlineVariant: Color(0xFFDDD9CE),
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
