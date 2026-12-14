import 'package:flutter/material.dart';

/// Cool smoke, ice glass, and clear teal accents used across the clock workspace.
abstract final class GlassPalette {
  static const accent = Color(0xFF178E9B);
  static const accentDeep = Color(0xFF0D6673);
  static const ink = Color(0xFF142A32);
  static const mutedInk = Color(0xFF38535E);
  static const ice = Color(0xFFEAF2F5);
  static const fallback = Color(0xFFDCE7EB);
  static const fallbackRaised = Color(0xFFF1F6F8);
  static const glassCanvas = Color(0x66DCE8ED);
  static const edge = Color(0xE8FFFFFF);
  static const edgeSoft = Color(0x806D8790);
  static const surfaceTint = Color(0x59D8F3F5);
  static const surfaceTintLow = Color(0x38B8DDE2);
  static const selected = Color(0xFF126C78);
  static const today = Color(0xFFD5E8EC);
  static const holiday = Color(0xFFB94E5B);
  static const solarTerm = Color(0xFF267D88);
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
          outline: Color(0xFF78919A),
          outlineVariant: Color(0xFFCBD8DD),
          surfaceTint: GlassPalette.accent,
        ),
        fontFamily: bodyFontFamily,
        scaffoldBackgroundColor: Colors.transparent,
        dividerColor: const Color(0x667A9AA4),
        textTheme: const TextTheme().apply(
          fontFamily: bodyFontFamily,
          bodyColor: GlassPalette.ink,
          displayColor: GlassPalette.ink,
        ),
        iconTheme: const IconThemeData(color: GlassPalette.mutedInk),
        dialogTheme: DialogTheme(
          backgroundColor: const Color(0xECF1F6F8),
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
            textStyle: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(72, 38),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            shape: const StadiumBorder(),
            side: const BorderSide(color: GlassPalette.edgeSoft),
            textStyle: const TextStyle(fontWeight: FontWeight.w600),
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
