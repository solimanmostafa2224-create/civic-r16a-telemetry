import 'package:material_ui/material_ui.dart';

/// Civic 8th Gen (2009/2010 R16A) Cockpit Theme.
/// Engineered for 2GB RAM Android Head Units: no BackdropFilter, no heavy blurs.
class CivicTheme {
  CivicTheme._();

  // Exact Civic Black & Red Interior + Stock Blue Cluster Palette
  static const Color bgObsidian = Color(0xFF080A0E);
  static const Color cardSlate = Color(0xFF12161E);
  static const Color cardSlateElevated = Color(0xFF181D28);
  static const Color cardBorder = Color(0xFF1F2633);
  static const Color civicBlue = Color(0xFF00D4FF);
  static const Color civicDeepBlue = Color(0xFF0088FF);
  static const Color typeRRed = Color(0xFFFF1E3C);
  static const Color typeRRedAccent = Color(0xFFE63946);
  static const Color emeraldHealthy = Color(0xFF00E676);
  static const Color amberWarn = Color(0xFFFFB300);
  static const Color textPrimary = Color(0xFFF1F5F9);
  static const Color textSecondary = Color(0xFF8E9BB0);
  static const Color textMuted = Color(0xFF5A667A);

  // Typography helpers
  static TextStyle gaugeOrbitron({
    double size = 28,
    Color color = civicBlue,
    double letterSpacing = 1.0,
  }) =>
      TextStyle(
        fontFamily: 'Orbitron',
        fontWeight: FontWeight.w700,
        fontSize: size,
        color: color,
        letterSpacing: letterSpacing,
      );

  static TextStyle telemetryNumber({
    double size = 24,
    Color color = textPrimary,
    FontWeight weight = FontWeight.w700,
  }) =>
      TextStyle(
        fontFamily: 'Rajdhani',
        fontWeight: weight,
        fontSize: size,
        color: color,
        height: 1.05,
      );

  static TextStyle labelEn({
    double size = 12,
    Color color = textSecondary,
    FontWeight weight = FontWeight.w600,
    double letterSpacing = 0.8,
  }) =>
      TextStyle(
        fontFamily: 'Rajdhani',
        fontWeight: weight,
        fontSize: size,
        color: color,
        letterSpacing: letterSpacing,
      );

  static TextStyle arabic({
    double size = 12,
    Color color = textSecondary,
    FontWeight weight = FontWeight.w600,
    double height = 1.35,
  }) =>
      TextStyle(
        fontFamily: 'Cairo',
        fontWeight: weight,
        fontSize: size,
        color: color,
        height: height,
      );

  static BoxDecoration cardDecoration({
    Color? borderColor,
    Color? bgColor,
    double radius = 14,
  }) =>
      BoxDecoration(
        color: bgColor ?? cardSlate,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: borderColor ?? cardBorder,
          width: 1,
        ),
      );

  static ThemeData buildTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: bgObsidian,
      canvasColor: bgObsidian,
      colorScheme: const ColorScheme.dark(
        primary: civicBlue,
        secondary: typeRRed,
        surface: cardSlate,
        error: typeRRed,
        onPrimary: bgObsidian,
        onSecondary: textPrimary,
        onSurface: textPrimary,
      ),
      cardTheme: CardThemeData(
        color: cardSlate,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: cardBorder, width: 1),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: bgObsidian,
        foregroundColor: textPrimary,
        elevation: 0,
        centerTitle: false,
      ),
      dividerTheme: const DividerThemeData(
        color: cardBorder,
        thickness: 1,
        space: 1,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(64, 48),
          backgroundColor: civicDeepBlue,
          foregroundColor: textPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Rajdhani',
            fontWeight: FontWeight.w700,
            fontSize: 15,
            letterSpacing: 0.6,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          foregroundColor: civicBlue,
          side: const BorderSide(color: cardBorder, width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Rajdhani',
            fontWeight: FontWeight.w700,
            fontSize: 15,
            letterSpacing: 0.6,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(56, 48),
          foregroundColor: civicBlue,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardSlateElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: cardBorder, width: 1),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: cardSlate,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardSlate,
        indicatorColor: civicBlue.withValues(alpha: 0.16),
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: 'Rajdhani',
            fontWeight: FontWeight.w700,
            fontSize: 11,
            color: selected ? civicBlue : textSecondary,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? civicBlue : textSecondary,
            size: 22,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: cardSlate,
        indicatorColor: civicBlue.withValues(alpha: 0.16),
        selectedIconTheme: const IconThemeData(color: civicBlue, size: 24),
        unselectedIconTheme: const IconThemeData(color: textSecondary, size: 22),
        selectedLabelTextStyle: const TextStyle(
          fontFamily: 'Rajdhani',
          fontWeight: FontWeight.w700,
          fontSize: 12,
          color: civicBlue,
        ),
        unselectedLabelTextStyle: const TextStyle(
          fontFamily: 'Rajdhani',
          fontWeight: FontWeight.w600,
          fontSize: 11,
          color: textSecondary,
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: cardSlateElevated,
        contentTextStyle: TextStyle(
          fontFamily: 'Cairo',
          color: textPrimary,
          fontSize: 13,
        ),
      ),
      textTheme: base.textTheme.apply(
        fontFamily: 'Rajdhani',
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ),
    );
  }
}
