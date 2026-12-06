import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_text_styles.dart';

/// The single dark theme used everywhere — landing, auth and admin.
///
/// It is deliberately low-chrome: dividers are hairlines, elevation is faked
/// with gradients and borders instead of shadows, and the scaffold is the
/// deepest surface in the system so panels read as lifted cards.
abstract final class AppTheme {
  static ThemeData build() {
    const scheme = ColorScheme.dark(
      primary: AppColors.aurum,
      onPrimary: Color(0xFF100C06),
      secondary: AppColors.plasma,
      onSecondary: Colors.white,
      surface: AppColors.graphite,
      onSurface: AppColors.textPrimary,
      surfaceContainerHighest: AppColors.slate,
      error: AppColors.crimson,
      onError: Colors.white,
      outline: AppColors.hairlineStrong,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.voidBlack,
      canvasColor: AppColors.voidBlack,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      fontFamily: AppTextStyles.bodyFamily,
    );

    return base.copyWith(
      textTheme: base.textTheme.apply(
        fontFamily: AppTextStyles.bodyFamily,
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),
      dividerTheme: const DividerThemeData(
        color: AppColors.hairline,
        thickness: 1,
        space: 1,
      ),
      iconTheme: const IconThemeData(color: AppColors.textSecondary, size: 18),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(5),
        radius: const Radius.circular(99),
        thumbColor: WidgetStatePropertyAll(AppColors.aurum.withValues(alpha: 0.28)),
        trackColor: const WidgetStatePropertyAll(Colors.transparent),
        thumbVisibility: const WidgetStatePropertyAll(false),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: AppColors.slateLight,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.hairlineStrong),
        ),
        textStyle: AppTextStyles.small.copyWith(fontSize: 11.5),
        waitDuration: const Duration(milliseconds: 420),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF0A0D12),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        hintStyle: AppTextStyles.body.copyWith(color: AppColors.textTertiary),
        labelStyle: AppTextStyles.small.copyWith(color: AppColors.textTertiary),
        floatingLabelStyle: AppTextStyles.small.copyWith(color: AppColors.aurum),
        border: _border(AppColors.hairlineStrong),
        enabledBorder: _border(AppColors.hairlineStrong),
        disabledBorder: _border(AppColors.hairline),
        focusedBorder: _border(AppColors.aurum.withValues(alpha: 0.62), width: 1.2),
        errorBorder: _border(AppColors.crimson.withValues(alpha: 0.5)),
        focusedErrorBorder: _border(AppColors.crimson, width: 1.2),
        errorStyle: AppTextStyles.small.copyWith(color: AppColors.crimson, fontSize: 11.5),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.aurum,
          foregroundColor: const Color(0xFF100C06),
          textStyle: AppTextStyles.bodyStrong.copyWith(fontSize: 13),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          textStyle: AppTextStyles.bodyStrong.copyWith(fontSize: 13),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.textPrimary,
          side: const BorderSide(color: AppColors.hairlineStrong),
          textStyle: AppTextStyles.bodyStrong.copyWith(fontSize: 13),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? const Color(0xFF100C06) : AppColors.textTertiary,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.aurum : AppColors.steel,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackOutlineWidth: const WidgetStatePropertyAll(0),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? AppColors.aurum : Colors.transparent,
        ),
        checkColor: const WidgetStatePropertyAll(Color(0xFF100C06)),
        side: const BorderSide(color: AppColors.textTertiary, width: 1.2),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppColors.slate,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: AppColors.hairlineStrong),
        ),
        textStyle: AppTextStyles.body,
      ),
      dialogTheme: const DialogThemeData(backgroundColor: Colors.transparent),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppColors.aurum,
        linearTrackColor: AppColors.hairline,
        circularTrackColor: Colors.transparent,
      ),
      tabBarTheme: const TabBarThemeData(
        dividerColor: Colors.transparent,
        labelColor: AppColors.textPrimary,
        unselectedLabelColor: AppColors.textTertiary,
        indicatorColor: AppColors.aurum,
      ),
    );
  }

  static OutlineInputBorder _border(Color color, {double width = 1}) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide(color: color, width: width),
      );

  /// The soft ambient glow behind panels. Used on auth and hero surfaces.
  static BoxShadow get ambientGlow => BoxShadow(
        color: AppColors.aurum.withValues(alpha: 0.06),
        blurRadius: 90,
        spreadRadius: 10,
      );

  static BoxShadow get lift => BoxShadow(
        color: Colors.black.withValues(alpha: 0.5),
        blurRadius: 40,
        offset: const Offset(0, 18),
      );
}
