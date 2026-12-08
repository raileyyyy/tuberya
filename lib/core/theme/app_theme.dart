import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'app_styles.dart';

class AppTheme {
  AppTheme._();
  static ThemeData get lightTheme => _build(false);
  static ThemeData get darkTheme => _build(true);
  static ThemeData _build(bool dark) {
    final background = dark
        ? AppColors.darkBackground
        : AppColors.lightBackground;
    final surface = dark
        ? AppColors.darkCardBackground
        : AppColors.lightCardBackground;
    final text = dark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary;
    final secondary = dark
        ? AppColors.darkTextSecondary
        : AppColors.lightTextSecondary;
    final muted = dark
        ? AppColors.darkTextTertiary
        : AppColors.lightTextTertiary;
    final border = dark
        ? AppColors.darkBorderColor
        : AppColors.lightBorderColor;
    final accent = dark ? AppColors.darkPrimary : AppColors.lightPrimary;
    final error = dark
        ? AppColors.darkLeakDetected
        : AppColors.lightLeakDetected;
    final scheme = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: dark ? Brightness.dark : Brightness.light,
      primary: accent,
      onPrimary: dark ? AppColors.darkBackground : Colors.white,
      surface: surface,
      onSurface: text,
      error: error,
    );
    TextStyle heading(double size, FontWeight weight) => TextStyle(
      fontFamily: 'Poppins',
      fontSize: size,
      fontWeight: weight,
      color: text,
      height: 1.45,
      letterSpacing: -0.4,
    );
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.large),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.medium),
      borderSide: BorderSide(color: border),
    );
    return ThemeData(
      useMaterial3: true,
      fontFamily: 'Inter',
      brightness: dark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      visualDensity: VisualDensity.standard,
      textTheme: TextTheme(
        displayLarge: heading(32, FontWeight.w700),
        displayMedium: heading(28, FontWeight.w700),
        displaySmall: heading(24, FontWeight.w600),
        headlineLarge: heading(28, FontWeight.w600),
        headlineMedium: heading(22, FontWeight.w600),
        headlineSmall: heading(20, FontWeight.w600),
        titleLarge: heading(18, FontWeight.w600),
        titleMedium: heading(16, FontWeight.w600),
        titleSmall: heading(14, FontWeight.w600),
        bodyLarge: TextStyle(fontSize: 16, height: 1.5, color: text),
        bodyMedium: TextStyle(fontSize: 14, height: 1.5, color: text),
        bodySmall: TextStyle(fontSize: 12, height: 1.5, color: secondary),
        labelLarge: TextStyle(
          fontSize: 14,
          height: 1.4,
          fontWeight: FontWeight.w600,
          color: text,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          height: 1.4,
          fontWeight: FontWeight.w500,
          color: secondary,
        ),
        labelSmall: TextStyle(fontSize: 11, height: 1.4, color: muted),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: text,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: heading(20, FontWeight.w600),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: const EdgeInsets.symmetric(vertical: 6),
        shape: shape.copyWith(side: BorderSide(color: border)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark
            ? AppColors.darkInputBackground
            : AppColors.lightCardBackgroundAlt,
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: inputBorder.copyWith(
          borderSide: BorderSide(color: accent, width: 1.5),
        ),
        errorBorder: inputBorder.copyWith(borderSide: BorderSide(color: error)),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        hintStyle: TextStyle(color: muted, fontWeight: FontWeight.w400),
        prefixIconColor: muted,
        suffixIconColor: muted,
        errorMaxLines: 3,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.darkHeaderGradientStart,
          foregroundColor: Colors.white,
          disabledBackgroundColor: border,
          disabledForegroundColor: muted,
          minimumSize: const Size(48, 52),
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: accent,
          side: BorderSide(color: border),
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.medium),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: accent,
          minimumSize: const Size(48, 48),
          textStyle: const TextStyle(
            fontFamily: 'Inter',
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: surface,
        selectedItemColor: accent,
        unselectedItemColor: muted,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedLabelStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 11,
        ),
      ),
      iconTheme: IconThemeData(color: secondary, size: 22),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      listTileTheme: const ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: dark
            ? AppColors.darkCardBackgroundAlt
            : AppColors.lightTextPrimary,
        contentTextStyle: const TextStyle(
          fontFamily: 'Inter',
          color: Colors.white,
        ),
        behavior: SnackBarBehavior.floating,
        shape: shape,
      ),
    );
  }
}
