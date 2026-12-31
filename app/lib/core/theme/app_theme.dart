import 'package:material_ui/material_ui.dart';
import 'package:studyecho_app/core/ui/echo_ui.dart';

class AppTheme {
  static ThemeData light() {
    const p = EchoPalette.light;
    final scheme = ColorScheme.light(
      primary: p.ink,
      onPrimary: p.ctaFg,
      secondary: p.slateFg,
      onSecondary: Colors.white,
      surface: p.canvas,
      onSurface: p.ink,
      error: p.terracottaFg,
      outline: p.border,
      surfaceContainerHighest: p.surfaceMuted,
    );
    return _buildTheme(scheme, p);
  }

  /// Low-glare midnight theme crafted for calm bedtime listening.
  static ThemeData dark() {
    const p = EchoPalette.dark;
    final scheme = ColorScheme.dark(
      primary: p.ink,
      onPrimary: p.ctaFg,
      secondary: p.slateFg,
      onSecondary: p.canvas,
      surface: p.canvas,
      onSurface: p.ink,
      error: p.terracottaFg,
      outline: p.border,
      surfaceContainerHighest: p.surfaceMuted,
    );
    return _buildTheme(scheme, p);
  }

  static ThemeData _buildTheme(ColorScheme scheme, EchoPalette p) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: p.canvas,
      splashFactory: InkSparkle.splashFactory,
      dividerTheme: DividerThemeData(color: p.border, thickness: 1, space: 1),
      cardTheme: CardThemeData(
        color: p.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border, width: 1),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: p.canvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: p.ink,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          color: p.ink,
          fontSize: 26,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.6,
          height: 1.2,
        ),
        headlineSmall: TextStyle(
          color: p.ink,
          fontSize: 22,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          height: 1.25,
        ),
        titleLarge: TextStyle(
          color: p.ink,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
        ),
        titleMedium: TextStyle(
          color: p.ink,
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
          height: 1.45,
        ),
        bodyLarge: TextStyle(
          color: p.ink,
          fontSize: 15.5,
          height: 1.6,
        ),
        bodyMedium: TextStyle(
          color: p.ink,
          fontSize: 14,
          height: 1.55,
        ),
        bodySmall: TextStyle(
          color: p.inkSecondary,
          fontSize: 12.5,
          height: 1.4,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: p.surfaceMuted,
        hintStyle: TextStyle(color: p.inkMuted, fontSize: 14),
        labelStyle: TextStyle(color: p.inkSecondary, fontSize: 13.5),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: p.border.withValues(alpha: 0.7)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(11),
          borderSide: BorderSide(color: p.ink, width: 1.3),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: p.border),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: p.ctaBg,
        contentTextStyle: TextStyle(color: p.ctaFg, fontSize: 13.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: p.ink,
        inactiveTrackColor: p.border,
        thumbColor: p.ink,
        overlayColor: p.ink.withValues(alpha: 0.1),
      ),
    );
  }
}
