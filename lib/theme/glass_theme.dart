import 'package:flutter/material.dart';

/// Cool, mineral colors used by the clock workspace and its glass surfaces.
abstract final class GlassPalette {
  static const accent = Color(0xFF42C2E3);
  static const accentDeep = Color(0xFF197F9F);
  static const ink = Color(0xFF18364B);
  static const mutedInk = Color(0xFF607B8D);
  static const ice = Color(0xFFF2FAFD);
  static const fallback = Color(0xFFF0F6F9);
  static const fallbackRaised = Color(0xFFFAFCFD);
  static const edge = Color(0xBFFFFFFF);
  static const edgeSoft = Color(0x667990A2);
  static const surfaceTint = Color(0x59F6FCFF);
  static const surfaceTintLow = Color(0x38DDEEF5);
  static const selected = Color(0xFFDBF4FA);
  static const today = Color(0xFFBCEAF5);
  static const holiday = Color(0xFFCB775B);
  static const solarTerm = Color(0xFF428C75);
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
          outline: Color(0xFF91A8B7),
          outlineVariant: Color(0xFFD3E0E7),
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
