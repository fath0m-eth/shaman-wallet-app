import 'package:flutter/material.dart';
import 'package:cake_wallet/themes/core/material_base_theme.dart';
import 'package:cake_wallet/themes/core/custom_theme_colors.dart';
import 'package:cake_wallet/themes/custom_theme_colors/dark_theme_custom_colors.dart';

class DarkTheme extends MaterialThemeBase {
  @override
  Brightness get brightness => Brightness.dark;

  @override
  ThemeMode get themeMode => ThemeMode.dark;

  @override
  Color get primaryColor => const Color(0xFF3DF08A);

  @override
  Color get secondaryColor => const Color(0xFF5CE1E6);

  @override
  Color get errorColor => const Color(0xFFFF6B78);

  @override
  Color get surfaceColor => const Color(0xFF0A0D0B);

  @override
  Color get tertiaryColor => const Color(0xFF111813);

  @override
  ColorScheme get colorScheme => ColorScheme.dark(
        primary: primaryColor,
        // Shaman palette: shaman-wallet docs/design/WORKFLOW.md, "Visual system".
        onPrimary: const Color(0xFF06120A),
        primaryContainer: const Color(0xFF12341F),
        onPrimaryContainer: const Color(0xFFBFF8D4),
        secondary: secondaryColor,
        onSecondary: const Color(0xFF00292B),
        secondaryContainer: const Color(0xFF172019),
        onSecondaryContainer: const Color(0xFFE6F2E9),
        tertiary: tertiaryColor,
        onTertiary: const Color(0xFFE6F2E9),
        tertiaryContainer: const Color(0xFF172019),
        onTertiaryContainer: const Color(0xFF8FA396),
        error: errorColor,
        onError: const Color(0xFF3B0009),
        errorContainer: const Color(0xFF5C1720),
        onErrorContainer: const Color(0xFFFFDADD),
        surface: surfaceColor,
        onSurface: const Color(0xFFE6F2E9),
        surfaceDim: const Color(0xFF070908),
        onSurfaceVariant: const Color(0xFF8FA396),
        surfaceContainerLowest: const Color(0xFF0D110E),
        surfaceContainerLow: const Color(0xFF111813),
        surfaceContainer: const Color(0xFF141C16),
        surfaceContainerHigh: const Color(0xFF172019),
        surfaceContainerHighest: const Color(0xFF223026),
        outline: const Color(0xFF5E7266),
        outlineVariant: const Color(0xFF223026),
      );
  // Shaman design: Inter for body text, JetBrains Mono for headings and numbers.
  static const String fontFamily = 'Inter';
  static const String monoFontFamily = 'JetBrains Mono';
  @override
  TextTheme get textTheme => TextTheme(
        displayLarge: TextStyle(
          fontFamily: monoFontFamily,
          fontSize: 57,
          fontWeight: FontWeight.w400,
          letterSpacing: -0.25,
          color: colorScheme.onSurface,
        ),
        displayMedium: TextStyle(
          fontFamily: monoFontFamily,
          fontSize: 45,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          color: colorScheme.onSurface,
        ),
        displaySmall: TextStyle(
          fontFamily: monoFontFamily,
          fontSize: 36,
          fontWeight: FontWeight.w400,
          letterSpacing: 0,
          color: colorScheme.onSurface,
        ),
        headlineLarge: TextStyle(
          fontFamily: monoFontFamily,
          fontSize: 22,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          color: colorScheme.onSurface,
        ),
        headlineMedium: TextStyle(
          fontFamily: monoFontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          color: colorScheme.onSurface,
        ),
        headlineSmall: TextStyle(
          fontFamily: monoFontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w600,
          letterSpacing: 0,
          color: colorScheme.onSurface,
        ),
        titleLarge: TextStyle(
          fontFamily: monoFontFamily,
          fontSize: 22,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          color: colorScheme.onSurface,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.15,
          color: colorScheme.onSurface,
        ),
        titleSmall: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.1,
          color: colorScheme.onSurface,
        ),
        bodyLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          letterSpacing: 0.5,
          color: colorScheme.onSurface,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          letterSpacing: 0.25,
          color: colorScheme.onSurface,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          letterSpacing: 0.4,
          color: colorScheme.onSurface,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.1,
          color: colorScheme.onSurface,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.5,
          color: colorScheme.onSurface,
        ),
        labelSmall: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.5,
          color: colorScheme.onSurface,
        ),
      );

  @override
  ThemeData get themeData => ThemeData(
        useMaterial3: true,
        fontFamily: fontFamily,
        brightness: brightness,
        colorScheme: colorScheme,
        textTheme: textTheme,
        appBarTheme: AppBarTheme(
          backgroundColor: colorScheme.surface,
          foregroundColor: colorScheme.onSurface,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: colorScheme.surface,
          elevation: 1,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            backgroundColor: colorScheme.primary,
            foregroundColor: colorScheme.onPrimary,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: colorScheme.primary,
            side: BorderSide(color: colorScheme.outline),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: colorScheme.primary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: colorScheme.surfaceContainer,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: colorScheme.primary),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: colorScheme.error),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide(color: colorScheme.error),
          ),
          disabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(18),
            borderSide: BorderSide.none,
          ),
        ),
      );

  @override
  String get title => 'Shaman Dark';

  @override
  ThemeType get type => ThemeType.dark;

  @override
  int get raw => 1;

  @override
  CustomThemeColors get customColors => DarkThemeCustomColors();

  @override
  String? get themeFamily => null;

  @override
  String? get accentColorId => null;

  @override
  String? get accentColorName => null;
}
