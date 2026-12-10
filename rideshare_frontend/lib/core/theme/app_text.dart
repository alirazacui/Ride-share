import 'package:flutter/widgets.dart';

import 'app_colors.dart';

/// Type scale from the Home design (Plus Jakarta Sans).
abstract final class AppText {
  static const _family = 'PlusJakartaSans';

  static const headlineLgMobile = TextStyle(
    fontFamily: _family,
    fontSize: 24,
    height: 32 / 24,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
  );
  static const headlineSm = TextStyle(
    fontFamily: _family,
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w600,
    color: AppColors.onSurface,
  );
  static const labelLg = TextStyle(
    fontFamily: _family,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.14,
    color: AppColors.onSurface,
  );
  static const labelMd = TextStyle(
    fontFamily: _family,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.24,
    color: AppColors.onSurface,
  );
  static const labelSm = TextStyle(
    fontFamily: _family,
    fontSize: 11,
    height: 14 / 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.44,
    color: AppColors.onSurfaceVariant,
  );
  static const bodyMd = TextStyle(
    fontFamily: _family,
    fontSize: 14,
    height: 20 / 14,
    color: AppColors.onSurface,
  );
  static const bodySm = TextStyle(
    fontFamily: _family,
    fontSize: 12,
    height: 16 / 12,
    color: AppColors.onSurfaceVariant,
  );

  /// Tiny uppercase field labels ("PICKUP LOCATION").
  static const fieldLabel = TextStyle(
    fontFamily: _family,
    fontSize: 10,
    height: 14 / 10,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.8,
    color: AppColors.onSurfaceVariant,
  );
}
