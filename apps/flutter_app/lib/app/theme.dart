import 'package:flutter/material.dart';
// google_fonts removed for compatibility with current build environment.

ThemeData buildAppTheme({Brightness brightness = Brightness.light}) {
  final isDark = brightness == Brightness.dark;
  const primary = Color(0xFF545F72);
  final primaryContainer =
      isDark ? const Color(0xFF334155) : const Color(0xFFD8E3FA);
  final onPrimary = isDark ? const Color(0xFFE6EDF7) : const Color(0xFFF6F7FF);
  final surface = isDark ? const Color(0xFF0F1720) : const Color(0xFFF5FAFF);
  final surfaceLow =
      isDark ? const Color(0xFF1A2632) : const Color(0xFFECF5FC);
  final surfaceCard =
      isDark ? const Color(0xFF17212B) : const Color(0xFFFFFFFF);
  final onSurface =
      isDark ? const Color(0xFFE6EDF5) : const Color(0xFF23353F);
  final secondary = isDark ? const Color(0xFF9DB1C8) : const Color(0xFF516075);
  const error = Color(0xFFBA1A1A);

  final colorScheme =
      ColorScheme.fromSeed(seedColor: primary, brightness: brightness)
          .copyWith(
    primary: primary,
    onPrimary: onPrimary,
    secondary: secondary,
    surface: surface,
    onSurface: onSurface,
    error: error,
    primaryContainer: primaryContainer,
  );

  final baseTextTheme =
      (isDark ? ThemeData.dark() : ThemeData.light()).textTheme;
  final textTheme = baseTextTheme.apply(
    bodyColor: onSurface,
    displayColor: onSurface,
  );
  final bodyTextStyle = textTheme.bodyMedium ?? const TextStyle();

  return ThemeData(
    useMaterial3: true,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: surface,
    textTheme:
        textTheme.copyWith(bodyMedium: bodyTextStyle, bodyLarge: bodyTextStyle),
    appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        iconTheme: IconThemeData(color: onSurface)),
    cardTheme: CardThemeData(
      color: surfaceCard,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: isDark
              ? const Color.fromRGBO(130, 151, 168, 0.28)
              : const Color.fromRGBO(162, 180, 193, 0.18),
        ),
      ),
      margin: EdgeInsets.zero,
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle:
            const TextStyle(fontWeight: FontWeight.w700, fontFamily: 'Manrope'),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle:
            const TextStyle(fontWeight: FontWeight.w700, fontFamily: 'Manrope'),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: secondary,
        side: BorderSide(
          color: isDark
              ? const Color.fromRGBO(130, 151, 168, 0.8)
              : const Color.fromRGBO(162, 180, 193, 0.8),
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
        textStyle:
            const TextStyle(fontWeight: FontWeight.w600, fontFamily: 'Manrope'),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: const TextStyle(
              fontWeight: FontWeight.w700, fontFamily: 'Manrope')),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: surfaceLow,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: isDark
                ? const Color.fromRGBO(130, 151, 168, 0.6)
                : const Color.fromRGBO(162, 180, 193, 0.6),
          )),
      enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(
            color: isDark
                ? const Color.fromRGBO(130, 151, 168, 0.6)
                : const Color.fromRGBO(162, 180, 193, 0.6),
          )),
      focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: primary, width: 1.5)),
    ),
    dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
  );
}
