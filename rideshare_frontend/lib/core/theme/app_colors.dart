import 'package:flutter/widgets.dart';

/// Brand colours (from assets/logo.png) plus the tokens of the Home design
/// (assets/main ride screen/DESIGN.md). The design's lavender
/// surfaces were replaced by green-white ones: next to the brand green they
/// looked grey.
abstract final class AppColors {
  // Brand
  static const Color primary = Color(0xFF055842); // dark green (logo lines)
  static const Color accent = Color(0xFF84F4BC); // mint (logo highlights)

  static const List<Color> brandGradient = [
    Color(0xFF004337),
    Color(0xFF055842),
    Color(0xFF0F8A6A),
  ];
  static const List<Color> dangerGradient = [
    Color(0xFF8C1D18),
    Color(0xFFB3261E),
    Color(0xFFE0483E),
  ];
  static const Color onBrandSoft = Color(0xFFCFF5E4);

  /// Under white cards. Green, because a black shadow looks grey on mint.
  static const List<BoxShadow> softShadow = [
    BoxShadow(color: Color(0x14055842), blurRadius: 22, offset: Offset(0, 8)),
  ];

  // Design tokens
  static const Color primaryDeep = Color(0xFF004337);
  static const Color primaryContainer = Color(0xFF0D5C4D);
  static const Color onPrimaryContainer = Color(0xFF8DD2BF);
  static const Color secondary = Color(0xFF006B58);
  static const Color secondaryContainer = Color(0xFF92F1D7);
  static const Color secondaryFixed = Color(0xFF95F4D9);
  static const Color secondaryFixedDim = Color(0xFF78D8BE);
  static const Color tertiary = Color(0xFF5E2D00); // departure countdown
  static const Color tertiaryFixed = Color(0xFFFFDCC5); // rating chip
  static const Color onTertiaryFixed = Color(0xFF301400);
  static const Color surface = Color(0xFFF5FBF8); // screen background
  static const Color surfaceLow = Color(0xFFEDF7F2); // inputs, timelines
  static const Color surfaceContainer = Color(0xFFE2F3EB); // chips
  static const Color surfaceHigh = Color(0xFFD5ECE1);
  static const Color onSurface = Color(0xFF10231C);
  static const Color onSurfaceVariant = Color(0xFF3F4945);
  static const Color outline = Color(0xFF6F7975);
  static const Color outlineVariant = Color(0xFFBFC9C4);
  static const Color errorContainer = Color(0xFFFFDAD6);
  static const Color onErrorContainer = Color(0xFF93000A);

  // Solid tints for status cards. Never put a see-through green on a coloured
  // background: it turns grey.
  static const Color greenTint = Color(0xFFD9F7EA);
  static const Color amberTint = Color(0xFFFFEEDD);
  static const Color greyTint = Color(0xFFEBEFED);

  // Women-only rides
  static const Color rose = Color(0xFF8E244D);
  static const Color roseTint = Color(0xFFFDF2F4);
  static const Color roseCard = Color(0xFFFFFBFB);
  static const Color roseLine = Color(0xFFF6B4CB);

  // General
  static const Color warning = Color(0xFFFFA000); // amber for alerts (per spec)
  static const Color error = Color(0xFFC62828);
  static const Color errorSurface = Color(0xFFFDECEA);
  static const Color background = Color(0xFFFFFFFF);
  static const Color inputFill = Color(0xFFF1FAF6);
  static const Color border = Color(0xFFCDE6DB);
  static const Color textPrimary = Color(0xFF1B1F1D);
  static const Color textSecondary = Color(0xFF5F6B66);
}
