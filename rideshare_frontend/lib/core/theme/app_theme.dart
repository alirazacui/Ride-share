import '../ui.dart';

import '../widgets/brand_backdrop.dart';
import 'app_colors.dart';

abstract final class AppTheme {
  static const fontFamily = 'PlusJakartaSans';
  static const _radius = BorderRadius.all(Radius.circular(14));

  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.primary,
      primary: AppColors.primary,
      secondary: AppColors.accent,
      surface: AppColors.background,
      error: AppColors.error,
    );
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: _radius,
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      fontFamilyFallback: const ['NotoNaskhUrdu'],
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent, // BrandBackdrop is behind
      hoverColor: AppColors.accent.withValues(alpha: .10),
      highlightColor: AppColors.accent.withValues(alpha: .14),
      splashColor: AppColors.accent.withValues(alpha: .28),
      // Bars stay the colour of the screen when content scrolls under them.
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      // Same movement and background on every platform.
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values)
            platform: const BrandPageTransitions(),
        },
      ),
      textTheme: Typography.blackMountainView.apply(
        fontFamily: fontFamily,
        fontFamilyFallback: const ['NotoNaskhUrdu'],
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),
      dialogTheme: const DialogThemeData(backgroundColor: Colors.white),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.inputFill,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        prefixIconColor: AppColors.textSecondary,
        suffixIconColor: AppColors.textSecondary,
        labelStyle: const TextStyle(color: AppColors.textSecondary),
        floatingLabelStyle: const TextStyle(
          color: AppColors.primary,
          fontWeight: FontWeight.w600,
        ),
        border: border(AppColors.border),
        enabledBorder: border(AppColors.border),
        focusedBorder: border(AppColors.primary, 1.6),
        errorBorder: border(AppColors.error),
        focusedErrorBorder: border(AppColors.error, 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          shape: const RoundedRectangleBorder(borderRadius: _radius),
          backgroundBuilder: _gloss,
          foregroundBuilder: _press,
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: ['NotoNaskhUrdu'],
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(54),
          foregroundColor: AppColors.primary,
          backgroundColor: Colors.white,
          foregroundBuilder: _press,
          side: const BorderSide(color: AppColors.primary, width: 1.4),
          shape: const RoundedRectangleBorder(borderRadius: _radius),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontFamilyFallback: ['NotoNaskhUrdu'],
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.3,
          ),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Light from above on a filled button, over whatever colour it has.
  static Widget _gloss(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: states.contains(WidgetState.disabled)
            ? const [Color(0x00FFFFFF), Color(0x00FFFFFF)]
            : const [Color(0x30FFFFFF), Color(0x00FFFFFF), Color(0x14000000)],
      ),
    ),
    child: child,
  );

  /// The label gives way under the finger.
  static Widget _press(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => AnimatedScale(
    scale: states.contains(WidgetState.pressed) ? .95 : 1,
    duration: const Duration(milliseconds: 120),
    child: child,
  );
}
