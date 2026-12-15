import 'package:flutter/material.dart';

class AppTheme {
  static const ink = Color(0xFFF4F0FF);
  static const muted = Color(0xFFA3A0BA);
  static const teal = Color(0xFFAA96FF);
  static const canvas = Color(0xFF0D0E18);
  static const surface = Color(0xFF191B2A);
  static const surfaceRaised = Color(0xFF22243A);
  static const line = Color(0xFF363852);

  // Semantic accents shared by the Geo-Scrapbook and adventure features.
  static const success = Color(0xFF9EE3A2);
  static const successSoft = Color(0xFFBDF2C1);
  static const successMuted = Color(0xFF2F5A42);
  static const successSurface = Color(0xFF31563E);
  static const danger = Color(0xFFFFB4A8);
  static const dangerStrong = Color(0xFF8C3B42);

  static ThemeData get dark => ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: canvas,
    colorScheme: const ColorScheme.dark(
      primary: teal,
      secondary: Color(0xFF71E1CE),
      surface: surface,
      onSurface: ink,
      onPrimary: Color(0xFF171425),
    ),
    fontFamily: 'Roboto',
    appBarTheme: const AppBarTheme(
      backgroundColor: canvas,
      foregroundColor: ink,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surfaceRaised,
      hintStyle: const TextStyle(color: muted),
      labelStyle: const TextStyle(color: muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: teal, width: 1.4),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    ),
  );
}
