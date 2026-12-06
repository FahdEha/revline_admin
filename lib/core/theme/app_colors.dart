import 'package:flutter/material.dart';

/// The OtoGaraj palette.
///
/// A near-black "showroom" canvas, warm white type, and a single metallic
/// accent (Aurum) that behaves like brushed brass under studio light. A cold
/// Plasma violet is used sparingly as the secondary signal so the interface
/// never feels monochrome-gold.
abstract final class AppColors {
  // ---- surfaces -----------------------------------------------------------
  static const voidBlack = Color(0xFF05060A);
  static const obsidian = Color(0xFF080A0E);
  static const graphite = Color(0xFF0D1015);
  static const slate = Color(0xFF12161C);
  static const slateLight = Color(0xFF191E26);
  static const steel = Color(0xFF232A34);

  // ---- accents ------------------------------------------------------------
  static const aurum = Color(0xFFD9A76A);
  static const aurumSoft = Color(0xFFF0D3A6);
  static const aurumDeep = Color(0xFF8E5E2A);
  static const plasma = Color(0xFF6E7CFF);
  static const plasmaSoft = Color(0xFFA5AEFF);

  // ---- semantic -----------------------------------------------------------
  static const jade = Color(0xFF3ED598);
  static const jadeDim = Color(0xFF1B6B4C);
  static const amber = Color(0xFFF0B24A);
  static const crimson = Color(0xFFFF5D5D);
  static const crimsonDim = Color(0xFF7A2222);
  static const cyan = Color(0xFF4FD8E8);

  // ---- type ---------------------------------------------------------------
  static const textPrimary = Color(0xFFF4F1EA);
  static const textSecondary = Color(0xFF9BA3AE);
  static const textTertiary = Color(0xFF5F6874);
  static const textDisabled = Color(0xFF3C434D);

  // ---- strokes ------------------------------------------------------------
  static const hairline = Color(0x12FFFFFF); // white @ 7%
  static const hairlineStrong = Color(0x22FFFFFF); // white @ 13%
  static const hairlineAurum = Color(0x4DD9A76A);

  // ---- gradients ----------------------------------------------------------
  static const aurumGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [aurumSoft, aurum, aurumDeep],
  );

  static const aurumSheen = LinearGradient(
    begin: Alignment(-1, -1),
    end: Alignment(1, 1),
    colors: [Color(0x00FFFFFF), Color(0x33FFFFFF), Color(0x00FFFFFF)],
    stops: [0.35, 0.5, 0.65],
  );

  static const obsidianVeil = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFF0C0F14), Color(0xFF05060A)],
  );

  /// Card fill used across the admin surfaces.
  static const panel = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF11151B), Color(0xFF0A0C11)],
  );

  static Color alpha(Color c, double a) => c.withValues(alpha: a);
  static Color get aurlineSafe => aurum.withValues(alpha: 0.2);
}

/// Semantic status helpers shared by badges, charts and tables.
enum StatusTone { positive, warning, danger, info, neutral, accent, error }

extension StatusToneColor on StatusTone {
  Color get color => switch (this) {
        StatusTone.positive => AppColors.jade,
        StatusTone.warning => AppColors.amber,
        StatusTone.danger => AppColors.crimson,
        StatusTone.info => AppColors.cyan,
        StatusTone.neutral => AppColors.textSecondary,
        StatusTone.accent => AppColors.aurum,
    // TODO: Handle this case.
    StatusTone.error => throw UnimplementedError(),
      };
}
