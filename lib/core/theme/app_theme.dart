import 'package:flutter/material.dart';

/// Colors sampled from Coco's navy swimsuit, champagne hair, blue-grey eyes
/// and warm skin. Central tokens keep feature pages visually consistent.
abstract final class CocoColors {
  static const navy = Color(0xFF184775);
  static const navyDeep = Color(0xFF0E294D);
  static const navySoft = Color(0xFF315C91);
  static const eyeBlue = Color(0xFF4D739C);
  static const eyeBlueSoft = Color(0xFFDCE8F5);
  static const blonde = Color(0xFFE9CD82);
  static const blondeSoft = Color(0xFFF7EBC7);
  static const cream = Color(0xFFFFFFFF);
  static const canvas = Color(0xFFF2F6FA);
  static const peach = Color(0xFFF4D2BD);
  static const coral = Color(0xFFD98770);
  static const ink = Color(0xFF182638);
  static const inkMuted = Color(0xFF50657B);
  static const hairline = Color(0xFFE5EAF0);

  static const night = Color(0xFF0C1725);
  static const nightSurface = Color(0xFF132236);
  static const nightRaised = Color(0xFF192B42);
  static const nightHairline = Color(0xFF2A405A);
}

/// Coco's restrained, native-feeling visual system.
class AppTheme {
  static const seed = CocoColors.navy;

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData desktop(Brightness brightness) {
    final base = _build(brightness);
    final dark = brightness == Brightness.dark;
    final scheme = base.colorScheme.copyWith(
      primary: dark ? null : const Color(0xff164b7a),
      primaryContainer: dark ? null : const Color(0xffebf3ff),
      outlineVariant: dark ? null : const Color(0xffe2e8f0),
    );
    final line = BorderSide(color: scheme.outlineVariant);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(8),
    );
    final panel = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: line,
    );
    TextStyle style(double size, [FontWeight weight = FontWeight.w400]) =>
        TextStyle(
          fontFamily: 'Inter',
          fontFamilyFallback: const [
            'Segoe UI',
            'Microsoft YaHei UI',
            'HarmonyOS Sans SC',
            'Microsoft YaHei',
          ],
          fontSize: size,
          height: 1.42,
          fontWeight: weight,
          color: scheme.onSurface,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final heading = style(21, FontWeight.w700);
    final title = style(16, FontWeight.w600);
    final labels = style(13, FontWeight.w600);
    final text = TextTheme(
      displayLarge: heading,
      displayMedium: heading,
      displaySmall: heading,
      headlineLarge: heading,
      headlineMedium: heading,
      headlineSmall: heading,
      titleLarge: heading,
      titleMedium: title,
      titleSmall: labels,
      bodyLarge: style(14),
      bodyMedium: style(14),
      bodySmall: style(12),
      labelLarge: labels,
      labelMedium: style(13),
      labelSmall: style(12),
    );
    final hover = scheme.onSurface.withValues(alpha: .055);
    final button = ButtonStyle(
      shape: WidgetStatePropertyAll(shape),
      textStyle: WidgetStatePropertyAll(labels),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      minimumSize: const WidgetStatePropertyAll(Size(32, 40)),
      overlayColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.hovered) ? hover : null,
      ),
    );
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: line,
    );
    return base.copyWith(
      colorScheme: scheme,
      hoverColor: hover,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      scaffoldBackgroundColor: dark
          ? CocoColors.night
          : const Color(0xfff7f9fc),
      textTheme: text,
      primaryTextTheme: text,
      dividerColor: line.color,
      dividerTheme: DividerThemeData(color: line.color, space: 1, thickness: 1),
      cardTheme: CardThemeData(
        color: scheme.surface,
        shape: panel,
        elevation: 0,
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        shape: panel,
        elevation: 0,
        backgroundColor: scheme.surface,
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        isDense: true,
        fillColor: scheme.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(color: scheme.primary),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: button),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: button.copyWith(side: WidgetStatePropertyAll(line)),
      ),
      textButtonTheme: TextButtonThemeData(style: button),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(shape: WidgetStatePropertyAll(shape)),
      ),
      listTileTheme: ListTileThemeData(
        shape: shape,
        iconColor: scheme.primary,
        titleTextStyle: style(14),
        subtitleTextStyle: style(12).copyWith(color: scheme.onSurfaceVariant),
      ),
      chipTheme: base.chipTheme.copyWith(shape: shape, labelStyle: style(13)),
      appBarTheme: base.appBarTheme.copyWith(titleTextStyle: heading),
    );
  }

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final generated = ColorScheme.fromSeed(
      seedColor: CocoColors.navy,
      brightness: brightness,
    );
    final scheme = generated.copyWith(
      primary: isDark ? const Color(0xFFAFC9EC) : CocoColors.navy,
      onPrimary: isDark ? CocoColors.navyDeep : Colors.white,
      primaryContainer: isDark
          ? const Color(0xFF28496F)
          : const Color(0xFFDDEDFB),
      onPrimaryContainer: isDark
          ? const Color(0xFFE5EFFB)
          : CocoColors.navyDeep,
      secondary: isDark ? const Color(0xFF9FBCE0) : CocoColors.eyeBlue,
      onSecondary: isDark ? CocoColors.navyDeep : Colors.white,
      secondaryContainer: isDark
          ? const Color(0xFF233D5B)
          : CocoColors.eyeBlueSoft,
      onSecondaryContainer: isDark
          ? const Color(0xFFDCE9F8)
          : CocoColors.navyDeep,
      tertiary: isDark ? const Color(0xFFF0B49E) : CocoColors.coral,
      tertiaryContainer: isDark
          ? const Color(0xFF633E35)
          : const Color(0xFFFBE5DA),
      surface: isDark ? CocoColors.nightSurface : CocoColors.cream,
      surfaceContainerLowest: isDark ? CocoColors.night : Colors.white,
      surfaceContainerLow: isDark
          ? const Color(0xFF101D2D)
          : const Color(0xFFF8FAFC),
      surfaceContainer: isDark
          ? CocoColors.nightSurface
          : const Color(0xFFF1F4F8),
      surfaceContainerHigh: isDark
          ? CocoColors.nightRaised
          : const Color(0xFFEBF0F6),
      surfaceContainerHighest: isDark
          ? const Color(0xFF21344C)
          : const Color(0xFFE4EBF3),
      onSurface: isDark ? const Color(0xFFF2F4F7) : CocoColors.ink,
      onSurfaceVariant: isDark ? const Color(0xFFBAC7D8) : CocoColors.inkMuted,
      outline: isDark ? const Color(0xFFA5B7CE) : const Color(0xFF60758B),
      outlineVariant: isDark ? CocoColors.nightHairline : CocoColors.hairline,
      error: isDark ? const Color(0xFFFFB4A7) : const Color(0xFFB8564B),
    );

    final baseText = Typography.material2021(platform: TargetPlatform.windows)
        .black
        .apply(bodyColor: scheme.onSurface, displayColor: scheme.onSurface);

    return ThemeData(
      useMaterial3: true,
      splashFactory: NoSplash.splashFactory,
      visualDensity: VisualDensity.standard,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? CocoColors.night : CocoColors.canvas,
      canvasColor: isDark ? CocoColors.night : CocoColors.canvas,
      fontFamily: 'Segoe UI',
      fontFamilyFallback: const [
        'PingFang SC',
        'Microsoft YaHei',
        'sans-serif',
      ],
      textTheme: baseText.copyWith(
        displaySmall: baseText.displaySmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -1.1,
        ),
        headlineLarge: baseText.headlineLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.8,
        ),
        headlineMedium: baseText.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.5,
        ),
        titleLarge: baseText.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: -0.25,
        ),
        titleMedium: baseText.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
        ),
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: scheme.primary,
          fontFamily: 'Segoe UI',
          fontSize: 21,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shadowColor: CocoColors.navy.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide.none,
        ),
        margin: EdgeInsets.zero,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: 0.8),
        thickness: 0.7,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? CocoColors.nightRaised : const Color(0xFFF8FAFC),
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
        hintStyle: TextStyle(color: scheme.outline),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide(color: scheme.primary, width: 1.25),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 15,
          vertical: 14,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          textStyle: baseText.labelLarge?.copyWith(
            fontFamily: 'Segoe UI',
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          side: BorderSide(color: scheme.outlineVariant),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 1,
        highlightElevation: 2,
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dialogTheme: DialogThemeData(
        elevation: 18,
        surfaceTintColor: Colors.transparent,
        shadowColor: CocoColors.navy.withValues(alpha: .18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        backgroundColor: scheme.surface,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        elevation: 12,
        showDragHandle: true,
        backgroundColor: scheme.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 0,
        backgroundColor: isDark
            ? CocoColors.nightSurface
            : const Color(0xFFFFFFFF),
        surfaceTintColor: Colors.transparent,
        indicatorColor: isDark
            ? const Color(0xFF294A70)
            : scheme.primaryContainer,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.outline,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.outline,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.transparent,
        indicatorColor: isDark
            ? const Color(0xFF294A70)
            : scheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.primary),
        selectedLabelTextStyle: TextStyle(
          color: scheme.primary,
          fontWeight: FontWeight.w700,
        ),
      ),
      chipTheme: ChipThemeData(
        showCheckmark: true,
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        backgroundColor: scheme.surface,
        selectedColor: isDark
            ? const Color(0xFF294A70)
            : scheme.primaryContainer,
        labelStyle: TextStyle(color: scheme.onSurfaceVariant),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          side: const WidgetStatePropertyAll(BorderSide.none),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.surface,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? scheme.onPrimary
                : scheme.onSurfaceVariant,
          ),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.primary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: scheme.surfaceContainerHighest,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: CocoColors.navyDeep,
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
    );
  }
}

/// Shared shadow for the few surfaces that truly need elevation.
List<BoxShadow> softShadow(bool isDark) => isDark
    ? []
    : [
        BoxShadow(
          color: CocoColors.navy.withValues(alpha: 0.04),
          blurRadius: 16,
          offset: const Offset(0, 10),
        ),
      ];
