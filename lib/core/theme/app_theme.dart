import 'package:flutter/material.dart';

abstract final class AppColors {
  static const blue = Color(0xFF0866F5),
      bright = Color(0xFF258FFF),
      cyan = Color(0xFF04BCE0),
      background = Color(0xFFF4F8FD),
      navy = Color(0xFF101638),
      muted = Color(0xFF7C879C),
      green = Color(0xFF15B88A),
      red = Color(0xFFD9457C),
      // Neutral attention tone: "due today" and other soft warnings must
      // never read as overdue (red) or as an error.
      amber = Color(
        0xFFD97706,
      ),
      purple = Color(0xFF8854F7),
      white = Colors.white,
      line = Color(0xFFE6ECF4);
}

/// One spacing scale for the whole product. Screens compose with these
/// values instead of inventing new paddings per module.
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;

  /// Default screen gutter used by lists and scroll bodies.
  static const double page = 18;
}

/// One border-radius scale: chips/small surfaces, inputs, cards, banners.
abstract final class AppRadius {
  static const double sm = 10;
  static const double md = 13;
  static const double lg = 17;
  static const double xl = 20;
  static const double pill = 999;
}

/// The single soft card shadow: a barely-there blue tint that keeps the
/// light SaaS surface readable without heavy elevation.
abstract final class AppShadow {
  static List<BoxShadow> get soft => [
    BoxShadow(
      color: AppColors.blue.withValues(alpha: .035),
      blurRadius: 20,
      offset: const Offset(0, 6),
    ),
  ];
}

ThemeData appTheme({
  Color primary = AppColors.blue,
  Color secondary = AppColors.navy,
  Color accent = AppColors.cyan,
}) => ThemeData(
  useMaterial3: true,
  fontFamilyFallback: const ['Nirmala', 'Noto Sans Bengali'],
  scaffoldBackgroundColor: AppColors.background,
  colorScheme: ColorScheme.fromSeed(
    seedColor: primary,
    primary: primary,
    secondary: secondary,
    tertiary: accent,
    brightness: Brightness.light,
  ),
  textTheme: const TextTheme(
    bodyMedium: TextStyle(color: AppColors.navy),
    titleLarge: TextStyle(
      fontSize: 22,
      fontWeight: FontWeight.w800,
      color: AppColors.navy,
    ),
    titleMedium: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      color: AppColors.navy,
    ),
    titleSmall: TextStyle(
      fontSize: 13,
      fontWeight: FontWeight.w700,
      color: AppColors.navy,
    ),
    labelMedium: TextStyle(
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: AppColors.muted,
    ),
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: AppColors.background,
    foregroundColor: AppColors.navy,
    centerTitle: true,
    elevation: 0,
    titleTextStyle: TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w800,
      color: AppColors.navy,
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: AppColors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: AppColors.line),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
      borderSide: const BorderSide(color: AppColors.line),
    ),
    contentPadding: const EdgeInsets.all(16),
  ),
  navigationBarTheme: const NavigationBarThemeData(
    backgroundColor: AppColors.white,
    indicatorColor: Color(0xFFE8F3FF),
    height: 72,
    // Explicit label styling keeps destinations legible on 320 px phones.
    labelTextStyle: WidgetStatePropertyAll(
      TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
    ),
  ),
);
