import 'package:flutter/material.dart';

/// Ice glass with clear sky-blue accents used across the clock workspace.
abstract final class GlassPalette {
  static const accent = Color(0xFF258BE0);
  static const accentDeep = Color(0xFF155B98);
  static const ink = Color(0xFF152A40);
  static const mutedInk = Color(0xFF405F7A);
  static const ice = Color(0xFFE8F4FF);
  static const fallback = Color(0xFFD8EBFC);
  static const fallbackRaised = Color(0xFFF2F8FF);
  static const windowTint = Color(0x3D71B7F0);
  static const glassCanvas = Color(0x6686BCEB);
  static const edge = Color(0xE8FFFFFF);
  static const edgeSoft = Color(0x806F94B5);
  static const surfaceTint = Color(0x6688C7F5);
  static const surfaceTintLow = Color(0x449ACBF2);
  static const selected = Color(0xFF1269B1);
  static const today = Color(0xFFD2E9FF);
  static const holiday = Color(0xFFB94E5B);
  static const solarTerm = Color(0xFF236BA7);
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
          error: Color(0xFFAD414B),
          onError: Colors.white,
          onSurfaceVariant: GlassPalette.mutedInk,
          outline: Color(0xFF718EAA),
          outlineVariant: Color(0xFFC5D8E9),
          surfaceTint: GlassPalette.accent,
        ),
        fontFamily: bodyFontFamily,
        scaffoldBackgroundColor: Colors.transparent,
        dividerColor: const Color(0x66729AC2),
        textTheme: const TextTheme().apply(
          fontFamily: bodyFontFamily,
          bodyColor: GlassPalette.ink,
          displayColor: GlassPalette.ink,
        ),
        iconTheme: const IconThemeData(color: GlassPalette.mutedInk),
        dialogTheme: DialogTheme(
          backgroundColor: const Color(0xF5EAF4FF),
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: GlassPalette.edgeSoft),
          ),
          titleTextStyle: const TextStyle(
            color: GlassPalette.ink,
            fontFamily: bodyFontFamily,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
          contentTextStyle: const TextStyle(
            color: GlassPalette.mutedInk,
            fontFamily: bodyFontFamily,
            fontSize: 14,
            height: 1.5,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(76, 38),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            shape: const StadiumBorder(),
            textStyle: const TextStyle(
                fontFamily: bodyFontFamily, fontWeight: FontWeight.w700),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(72, 38),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: const StadiumBorder(),
            side: const BorderSide(color: GlassPalette.edgeSoft),
            textStyle: const TextStyle(
                fontFamily: bodyFontFamily, fontWeight: FontWeight.w600),
          ),
        ),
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
