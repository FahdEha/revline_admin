import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Typographic scale for the product.
///
/// Display sizes are tightly tracked (-0.03em … -0.045em) — the single most
/// effective trick for making interface type feel engineered rather than
/// default. Body copy uses Inter for legibility at 12–14px; numerals, plates
/// and codes use JetBrains Mono so money aligns in columns.
abstract final class AppTextStyles {
  static const displayFamily = 'Sora';
  static const bodyFamily = 'Inter';
  static const monoFamily = 'JetBrainsMono';

  /// Landing hero — the largest type in the product.
  static const mega = TextStyle(
    fontFamily: displayFamily,
    fontSize: 76,
    height: 0.94,
    letterSpacing: -3.4,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static const display = TextStyle(
    fontFamily: displayFamily,
    fontSize: 52,
    height: 1.02,
    letterSpacing: -2.1,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static const h1 = TextStyle(
    fontFamily: displayFamily,
    fontSize: 34,
    height: 1.1,
    letterSpacing: -1.2,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static const h2 = TextStyle(
    fontFamily: displayFamily,
    fontSize: 24,
    height: 1.2,
    letterSpacing: -0.7,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static const h3 = TextStyle(
    fontFamily: displayFamily,
    fontSize: 17,
    height: 1.3,
    letterSpacing: -0.35,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
  );

  static const subtitle = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 15,
    height: 1.55,
    letterSpacing: -0.1,
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  static const body = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 13.5,
    height: 1.5,
    letterSpacing: -0.05,
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  static const bodyStrong = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 13.5,
    height: 1.45,
    letterSpacing: -0.05,
    fontWeight: FontWeight.w500,
    color: AppColors.textPrimary,
  );

  static const small = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 12,
    height: 1.4,
    letterSpacing: 0,
    fontWeight: FontWeight.w400,
    color: AppColors.textSecondary,
  );

  static const micro = TextStyle(
    fontFamily: bodyFamily,
    fontSize: 11,
    height: 1.3,
    letterSpacing: 0.02,
    fontWeight: FontWeight.w500,
    color: AppColors.textTertiary,
  );

  /// All-caps label used above sections and inside KPI cards.
  static const eyebrow = TextStyle(
    fontFamily: monoFamily,
    fontSize: 10,
    height: 1.2,
    letterSpacing: 2.2,
    fontWeight: FontWeight.w500,
    color: AppColors.aurum,
  );

  static const mono = TextStyle(
    fontFamily: monoFamily,
    fontSize: 12.5,
    height: 1.35,
    letterSpacing: -0.2,
    fontWeight: FontWeight.w400,
    color: AppColors.textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const monoSmall = TextStyle(
    fontFamily: monoFamily,
    fontSize: 10.5,
    height: 1.3,
    letterSpacing: 0.4,
    fontWeight: FontWeight.w400,
    color: AppColors.textTertiary,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Oversized numeric readout for KPI cards.
  static const metric = TextStyle(
    fontFamily: displayFamily,
    fontSize: 30,
    height: 1.05,
    letterSpacing: -1.1,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
    fontFeatures: [FontFeature.tabularFigures()],
  );
}
