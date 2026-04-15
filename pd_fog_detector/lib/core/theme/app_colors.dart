import 'package:flutter/material.dart';

/// Medical-grade color palette for the FOG Detection app.
/// 
/// Design considerations:
/// - Primary: Calming blue for trust and medical professionalism
/// - Success/Warning/Error: Clear status indicators
/// - Neutral grays: Clean, readable interface
/// - High contrast for accessibility (WCAG AA compliant)
class AppColors {
  AppColors._();

  // Primary Colors - Medical Blue
  static const Color primary = Color(0xFF0066CC);
  static const Color primaryLight = Color(0xFFE6F0FA);
  static const Color primaryDark = Color(0xFF004C99);

  // Secondary Colors - Teal accent
  static const Color secondary = Color(0xFF00A3A3);
  static const Color secondaryLight = Color(0xFFE6F7F7);

  // Status Colors
  static const Color success = Color(0xFF28A745);
  static const Color successLight = Color(0xFFE8F5EA);
  
  static const Color warning = Color(0xFFFFC107);
  static const Color warningLight = Color(0xFFFFF8E1);
  
  static const Color error = Color(0xFFDC3545);
  static const Color errorLight = Color(0xFFFCE8EA);

  // Risk Level Colors
  static const Color riskLow = Color(0xFF28A745);
  static const Color riskModerate = Color(0xFFFFC107);
  static const Color riskHigh = Color(0xFFFD7E14);
  static const Color riskCritical = Color(0xFFDC3545);

  // Neutral Colors
  static const Color background = Color(0xFFF8FAFC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color inputBackground = Color(0xFFF1F5F9);
  
  // Text Colors
  static const Color textPrimary = Color(0xFF1E293B);
  static const Color textSecondary = Color(0xFF64748B);
  static const Color textTertiary = Color(0xFF94A3B8);
  static const Color textOnPrimary = Color(0xFFFFFFFF);

  // Border & Divider
  static const Color border = Color(0xFFE2E8F0);
  static const Color divider = Color(0xFFF1F5F9);

  // Shadows
  static const Color shadowLight = Color(0x0A000000);
  static const Color shadowMedium = Color(0x14000000);

  // Chart Colors
  static const List<Color> chartColors = [
    Color(0xFF0066CC),
    Color(0xFF00A3A3),
    Color(0xFF28A745),
    Color(0xFFFFC107),
    Color(0xFFFD7E14),
  ];

  // Gradient for hero sections
  static const LinearGradient primaryGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF0066CC),
      Color(0xFF0052A3),
    ],
  );

  // Get risk color based on probability
  static Color getRiskColor(double probability) {
    if (probability < 0.25) return riskLow;
    if (probability < 0.50) return riskModerate;
    if (probability < 0.75) return riskHigh;
    return riskCritical;
  }

  // Get risk background color
  static Color getRiskBackgroundColor(double probability) {
    if (probability < 0.25) return successLight;
    if (probability < 0.50) return warningLight;
    if (probability < 0.75) return const Color(0xFFFFF0E6);
    return errorLight;
  }
}
