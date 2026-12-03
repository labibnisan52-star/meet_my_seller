import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/widgets/round_back_icon.dart';
import 'package:flutter/services.dart';

class AppTheme {
  /// The app's main colour (brand yellow). Use this for yellow everywhere.
  /// #FADB2A in sRGB is the designer's #F5DC54 measured in Display P3
  /// (Mac screenshots/design tools), so they look the same on screen.
  static const Color brand = Color(0xFFFADB2A);

  // Golden Colors
  static const Color primaryGold = brand;

  /// Status bar: brand yellow with dark icons (Android), dark text (iOS).
  static const SystemUiOverlayStyle statusBar = SystemUiOverlayStyle(
    statusBarColor: brand,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
  );
  static const Color secondaryGold = Color(0xFFB8860B);
  
  // Background Colors
  static const Color scaffoldBackground = Color(0xFFF5F6FA);
  static const Color cardColor = Colors.white;

  // Text Colors
  static const Color textPrimary = Color(0xFF1A1A2E);
  static const Color textSecondary = Colors.grey;

  // Auth Screen Colors
  static const Color authYellow = brand;
  static const Color authPillBg = Color(0xFFFCEC83);
  static const Color authNavy = Color(0xFF1B2A4A);
  static const Color authPageBg = Color(0xFFF7F8FA);
  static const Color authTextSecondary = Color(0xFF6B7280);
  static const Color authTextMuted = Color(0xFF9CA3AF);
  static const Color authInputBg = Color(0xFFF7F8FA);
  static const Color authInputBorder = Color(0xFFECEEF2);
  static const Color authDivider = Color(0xFFE5E7EB);
  static const Color authLinkBrown = Color(0xFF8C6B16);
  static const Color authInfoStripBg = Color(0xFFFEF9E3);
  static const Color authOtpActiveBg = Color(0xFFFEFBEB);
  static const Color authOtpActiveBorder = Color(0xFFEAB308);
  static const Color authErrorBg = Color(0xFFFEF2F2);
  static const Color authErrorText = Color(0xFFB91C1C);
  static const Color authFlagGreen = Color(0xFF006A4E);
  static const Color authFlagRed = Color(0xFFF42A41);
  static const Color authShadowColor = Color(0x0D0F172A);

  static ThemeData get lightTheme {
    return ThemeData(
      primaryColor: primaryGold,
      scaffoldBackgroundColor: scaffoldBackground,
      cardColor: cardColor,
      colorScheme: const ColorScheme.light(
        primary: primaryGold,
        secondary: secondaryGold,
        surface: cardColor,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: brand,
        foregroundColor: textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        systemOverlayStyle: statusBar,
        iconTheme: IconThemeData(color: textPrimary),
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
      ),
      // Every back button is the round "<" button.
      actionIconTheme: ActionIconThemeData(backButtonIconBuilder: (_) => const RoundBackIcon()),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: secondaryGold,
        unselectedItemColor: Colors.grey,
        showUnselectedLabels: true,
        type: BottomNavigationBarType.fixed,
      ),
      iconTheme: const IconThemeData(
        color: textPrimary,
      ),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: textPrimary),
        bodyMedium: TextStyle(color: textPrimary),
        titleLarge: TextStyle(color: textPrimary, fontWeight: FontWeight.bold),
      ),
    );
  }
}
