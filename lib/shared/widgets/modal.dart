import 'dart:ui';

import 'package:flutter/material.dart' hide Text;

import '../../core/animations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import 'premium_button.dart';
import '../../core/i18n/i18n.dart';

/// Opens a dialog that springs in over a blurred scrim.
///
/// Material's default dialog fade is too polite for this product; a light
/// overshoot plus a 2px rise reads as a physical panel arriving.
Future<T?> showSpringDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  double maxWidth = 620,
  bool dismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: 'Dismiss',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (context, _, _) => const SizedBox.shrink(),
    transitionBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.elasticOut, reverseCurve: Motion.inCurve);
      final fade = CurvedAnimation(parent: animation, curve: const Interval(0, 0.5, curve: Curves.easeOut));
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8 * animation.value, sigmaY: 8 * animation.value),
        child: FadeTransition(
          opacity: fade,
          child: ScaleTransition(
            scale: Tween(begin: 0.92, end: 1.0).animate(curved),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: MediaQuery.sizeOf(context).height * 0.88),
                child: builder(context),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Shared dialog chrome: title row, hairline, body, action bar.
class SpringDialog extends StatelessWidget {
  const SpringDialog({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.actions = const [],
    this.maxWidth = 560,
    this.eyebrow,
    this.icon,
  });

  final String title;
  final String? subtitle;
  final String? eyebrow;
  final IconData? icon;
  final Widget child;
  final List<Widget> actions;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: maxWidth,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF101419), Color(0xFF080A0E)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.hairlineStrong),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.6), blurRadius: 60, offset: const Offset(0, 30)),
          BoxShadow(color: AppColors.aurum.withValues(alpha: 0.05), blurRadius: 80, spreadRadius: -20),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 22, 16, 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (icon != null) ...[
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.aurum.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: AppColors.hairlineAurum),
                    ),
                    child: Icon(icon, size: 16, color: AppColors.aurum),
                  ),
                  const SizedBox(width: 13),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (eyebrow != null) ...[
                        Text(eyebrow!.toUpperCase(), style: AppTextStyles.eyebrow.copyWith(fontSize: 9)),
                        const SizedBox(height: 6),
                      ],
                      Text(title, style: AppTextStyles.h2.copyWith(fontSize: 20)),
                      if (subtitle != null) ...[
                        const SizedBox(height: 5),
                        Text(subtitle!, style: AppTextStyles.small.copyWith(color: AppColors.textTertiary)),
                      ],
                    ],
                  ),
                ),
                GhostIconButton(
                  icon: Icons.close_rounded,
                  onTap: () => Navigator.of(context).maybePop(),
                  tooltip: tr('Close'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
              child: child,
            ),
          ),
          if (actions.isNotEmpty) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(width: 10),
                    actions[i],
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact confirm sheet used by destructive actions.
class ConfirmDialog extends StatelessWidget {
  const ConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    this.confirmLabel = 'Confirm',
    this.cancelLabel = 'Cancel',
    this.danger = false,
    this.icon,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final String cancelLabel;
  final bool danger;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SpringDialog(
      title: title,
      maxWidth: 460,
      icon: icon ?? Icons.warning_amber_rounded,
      actions: [
        PremiumButton(
          label: cancelLabel,
          kind: ButtonKind.outline,
          dense: true,
          magnetic: false,
          onTap: () => Navigator.of(context).pop(false),
        ),
        PremiumButton(
          label: confirmLabel,
          dense: true,
          magnetic: false,
          tone: danger ? AppColors.crimson : null,
          onTap: () => Navigator.of(context).pop(true),
        ),
      ],
      child: Text(message, style: AppTextStyles.body.copyWith(height: 1.6)),
    );
  }
}
