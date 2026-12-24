import 'package:flutter/material.dart';

/// Unified spacing scale (4px base grid) for FreeSign PDF.
class AppSpacing {
  AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
}

/// Unified corner radius hierarchy across cards, controls, chips, and sheets.
class AppRadius {
  AppRadius._();

  static const double chip = 8;
  static const double control = 12;
  static const double card = 16;
  static const double sheet = 24;
}

/// Semantic color tokens — "Executive Ink & Paper" palette (Decision 4A).
class AppColors extends ThemeExtension<AppColors> {
  final Color canvasBg;
  final Color surface;
  final Color surfaceSubtle;
  final Color border;
  final Color brandPrimary;
  final Color brandPrimarySubtle;
  final Color onBrandPrimary;
  final Color textPrimary;
  final Color textSecondary;
  final Color proText;
  final Color proBg;
  final Color success;
  final Color successSubtle;
  final Color danger;
  final Color dangerSubtle;

  const AppColors({
    required this.canvasBg,
    required this.surface,
    required this.surfaceSubtle,
    required this.border,
    required this.brandPrimary,
    required this.brandPrimarySubtle,
    required this.onBrandPrimary,
    required this.textPrimary,
    required this.textSecondary,
    required this.proText,
    required this.proBg,
    required this.success,
    required this.successSubtle,
    required this.danger,
    required this.dangerSubtle,
  });

  static const AppColors light = AppColors(
    canvasBg: Color(0xFFF7F8FA),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF1F3F5),
    border: Color(0xFFE2E6EC),
    brandPrimary: Color(0xFF1B3B6F),
    brandPrimarySubtle: Color(0xFFEBF1FA),
    onBrandPrimary: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF5B6472),
    proText: Color(0xFF92400E),
    proBg: Color(0xFFFEF3C7),
    success: Color(0xFF0F766E),
    successSubtle: Color(0xFFECFDF5),
    danger: Color(0xFFDC2626),
    dangerSubtle: Color(0xFFFEF2F2),
  );

  static const AppColors dark = AppColors(
    canvasBg: Color(0xFF0B1120),
    surface: Color(0xFF131C2E),
    surfaceSubtle: Color(0xFF1C2840),
    border: Color(0xFF26344D),
    brandPrimary: Color(0xFF60A5FA),
    brandPrimarySubtle: Color(0xFF1E2F4D),
    onBrandPrimary: Color(0xFF0B1120),
    textPrimary: Color(0xFFE5E7EB),
    textSecondary: Color(0xFF94A3B8),
    proText: Color(0xFFFCD34D),
    proBg: Color(0xFF422006),
    success: Color(0xFF34D399),
    successSubtle: Color(0xFF064E3B),
    danger: Color(0xFFF87171),
    dangerSubtle: Color(0xFF450A0A),
  );

  static AppColors of(BuildContext context) {
    final ext = Theme.of(context).extension<AppColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  AppColors copyWith({
    Color? canvasBg,
    Color? surface,
    Color? surfaceSubtle,
    Color? border,
    Color? brandPrimary,
    Color? brandPrimarySubtle,
    Color? onBrandPrimary,
    Color? textPrimary,
    Color? textSecondary,
    Color? proText,
    Color? proBg,
    Color? success,
    Color? successSubtle,
    Color? danger,
    Color? dangerSubtle,
  }) {
    return AppColors(
      canvasBg: canvasBg ?? this.canvasBg,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      border: border ?? this.border,
      brandPrimary: brandPrimary ?? this.brandPrimary,
      brandPrimarySubtle: brandPrimarySubtle ?? this.brandPrimarySubtle,
      onBrandPrimary: onBrandPrimary ?? this.onBrandPrimary,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      proText: proText ?? this.proText,
      proBg: proBg ?? this.proBg,
      success: success ?? this.success,
      successSubtle: successSubtle ?? this.successSubtle,
      danger: danger ?? this.danger,
      dangerSubtle: dangerSubtle ?? this.dangerSubtle,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      canvasBg: Color.lerp(canvasBg, other.canvasBg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSubtle: Color.lerp(surfaceSubtle, other.surfaceSubtle, t)!,
      border: Color.lerp(border, other.border, t)!,
      brandPrimary: Color.lerp(brandPrimary, other.brandPrimary, t)!,
      brandPrimarySubtle: Color.lerp(brandPrimarySubtle, other.brandPrimarySubtle, t)!,
      onBrandPrimary: Color.lerp(onBrandPrimary, other.onBrandPrimary, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      proText: Color.lerp(proText, other.proText, t)!,
      proBg: Color.lerp(proBg, other.proBg, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSubtle: Color.lerp(successSubtle, other.successSubtle, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSubtle: Color.lerp(dangerSubtle, other.dangerSubtle, t)!,
    );
  }
}

/// Centralized Material 3 themes powered by Executive Ink & Paper tokens.
class AppTheme {
  AppTheme._();

  static const String fontFamily = 'Assistant';

  static ThemeData get lightTheme => _buildTheme(Brightness.light, AppColors.light);
  static ThemeData get darkTheme => _buildTheme(Brightness.dark, AppColors.dark);

  static ThemeData _buildTheme(Brightness brightness, AppColors c) {
    final isDark = brightness == Brightness.dark;

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: c.brandPrimary,
      onPrimary: c.onBrandPrimary,
      primaryContainer: c.brandPrimarySubtle,
      onPrimaryContainer: c.brandPrimary,
      secondary: c.success,
      onSecondary: isDark ? const Color(0xFF0B1120) : Colors.white,
      secondaryContainer: c.successSubtle,
      onSecondaryContainer: c.success,
      error: c.danger,
      onError: isDark ? const Color(0xFF0B1120) : Colors.white,
      errorContainer: c.dangerSubtle,
      onErrorContainer: c.danger,
      surface: c.surface,
      onSurface: c.textPrimary,
      onSurfaceVariant: c.textSecondary,
      surfaceContainerLowest: c.surface,
      surfaceContainerLow: c.canvasBg,
      surfaceContainer: c.surface,
      surfaceContainerHigh: c.surfaceSubtle,
      surfaceContainerHighest: c.surfaceSubtle,
      outline: c.border,
      outlineVariant: c.border,
    );

    final textTheme = TextTheme(
      headlineSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 22,
        fontWeight: FontWeight.w700,
        color: c.textPrimary,
        letterSpacing: -0.3,
      ),
      titleLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 18,
        fontWeight: FontWeight.w700,
        color: c.textPrimary,
      ),
      titleMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: c.textPrimary,
      ),
      titleSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: c.textPrimary,
      ),
      bodyLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 16,
        fontWeight: FontWeight.w400,
        color: c.textPrimary,
      ),
      bodyMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w400,
        color: c.textPrimary,
      ),
      bodySmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: c.textSecondary,
      ),
      labelLarge: TextStyle(
        fontFamily: fontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: c.textPrimary,
      ),
      labelMedium: TextStyle(
        fontFamily: fontFamily,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: c.textSecondary,
      ),
      labelSmall: TextStyle(
        fontFamily: fontFamily,
        fontSize: 11,
        fontWeight: FontWeight.w600,
        color: c.textSecondary,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: fontFamily,
      colorScheme: colorScheme,
      textTheme: textTheme,
      scaffoldBackgroundColor: c.canvasBg,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.canvasBg,
        foregroundColor: c.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: true,
        iconTheme: IconThemeData(color: c.textPrimary),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: c.textPrimary,
        ),
      ),
      cardTheme: CardThemeData(
        color: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: c.border, width: 1),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: c.brandPrimary,
          foregroundColor: c.onBrandPrimary,
          disabledBackgroundColor: c.surfaceSubtle,
          disabledForegroundColor: c.textSecondary,
          elevation: 0,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: c.brandPrimary,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: BorderSide(color: c.border, width: 1.2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: c.brandPrimary,
          minimumSize: const Size(44, 44),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: c.brandPrimary,
        foregroundColor: c.onBrandPrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: c.surfaceSubtle,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        labelStyle: TextStyle(color: c.textSecondary, fontSize: 13),
        hintStyle: TextStyle(color: c.textSecondary, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: c.border, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: c.border, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: c.brandPrimary, width: 1.5),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 68,
        indicatorColor: c.brandPrimarySubtle,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? c.brandPrimary : c.textSecondary,
            size: 24,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontFamily: fontFamily,
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? c.brandPrimary : c.textSecondary,
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: c.surface,
        indicatorColor: c.brandPrimarySubtle,
        selectedIconTheme: IconThemeData(color: c.brandPrimary),
        unselectedIconTheme: IconThemeData(color: c.textSecondary),
        selectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: c.brandPrimary,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: c.textSecondary,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: c.border, width: 1),
        ),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: c.textPrimary,
        ),
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: c.textSecondary,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: c.border,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? c.surfaceSubtle : const Color(0xFF111827),
        contentTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: isDark ? c.textPrimary : Colors.white,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return c.onBrandPrimary;
          return c.textSecondary;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return c.brandPrimary;
          return c.surfaceSubtle;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return c.brandPrimary;
          return c.border;
        }),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: c.brandPrimary,
        inactiveTrackColor: c.border,
        thumbColor: c.brandPrimary,
        overlayColor: c.brandPrimary.withValues(alpha: 0.14),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: c.surfaceSubtle,
        selectedColor: c.brandPrimary,
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        labelStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: c.textPrimary,
        ),
      ),
    );
  }
}
