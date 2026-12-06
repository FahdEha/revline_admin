import 'package:flutter/material.dart' hide Text;
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/animations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils.dart';
import '../../data/models/models.dart';
import '../animations/custom_cursor.dart';
import '../animations/gradient_border.dart';
import '../../core/i18n/i18n.dart';

/// Subscription plan card — used on the landing page, the plan chooser and the
/// upgrade sheet. The highlighted tier gets a rotating gradient hairline.
class PlanCard extends StatefulWidget {
  const PlanCard({
    super.key,
    required this.plan,
    required this.period,
    this.current = false,
    this.selected = false,
    this.onSelect,
    this.ctaLabel,
    this.compact = false,
  });

  final SubscriptionPlan plan;
  final BillingPeriod period;
  final bool current;
  final bool selected;
  final VoidCallback? onSelect;
  final String? ctaLabel;
  final bool compact;

  @override
  State<PlanCard> createState() => _PlanCardState();
}

class _PlanCardState extends State<PlanCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.plan;
    final price = p.priceFor(widget.period);
    final accent = p.highlight ? AppColors.aurum : AppColors.plasma;

    final card = AnimatedContainer(
      duration: Motion.normal,
      curve: Motion.out,
      transform: Matrix4.identity()
        ..setEntry(3, 2, 0.001)
        ..rotateX(_hover ? -0.012 : 0)
        ..rotateY(_hover ? 0.02 : 0),
      transformAlignment: Alignment.center,
      padding: EdgeInsets.all(widget.compact ? 20 : 26),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: p.highlight
              ? [const Color(0xFF191410), const Color(0xFF0B0C0F)]
              : [const Color(0xFF11151C), const Color(0xFF0A0C11)],
        ),
        border: Border.all(
          color: widget.selected
              ? accent.withValues(alpha: 0.6)
              : p.highlight
                  ? AppColors.aurum.withValues(alpha: 0.28)
                  : AppColors.hairline,
        ),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 32, offset: const Offset(0, 18)),
          if (p.highlight)
            BoxShadow(color: AppColors.aurum.withValues(alpha: _hover ? 0.14 : 0.07), blurRadius: 60, spreadRadius: -12),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                p.name.toUpperCase(),
                style: AppTextStyles.eyebrow.copyWith(
                  color: p.highlight ? AppColors.aurum : AppColors.textTertiary,
                  fontSize: 9.5,
                ),
              ),
              const Spacer(),
              if (p.highlight)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.aurum.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: AppColors.aurum.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    'MOST CHOSEN',
                    style: AppTextStyles.monoSmall.copyWith(fontSize: 7.5, color: AppColors.aurum, letterSpacing: 1),
                  ),
                ),
              if (widget.current)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppColors.jade.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    'CURRENT',
                    style: AppTextStyles.monoSmall.copyWith(fontSize: 7.5, color: AppColors.jade, letterSpacing: 1),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Text(p.tagline, style: AppTextStyles.small.copyWith(fontSize: 12, height: 1.55, color: AppColors.textTertiary)),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                Fmt.egp(price, symbol: false),
                style: AppTextStyles.metric.copyWith(fontSize: widget.compact ? 26 : 32),
              ),
              const SizedBox(width: 6),
              Padding(
                padding: const EdgeInsets.only(bottom: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('EGP', style: AppTextStyles.monoSmall.copyWith(fontSize: 9, color: AppColors.aurum)),
                    Text(
                      widget.period == BillingPeriod.monthly ? '/ month' : '/ year',
                      style: AppTextStyles.micro.copyWith(fontSize: 9.5, color: AppColors.textTertiary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            widget.period == BillingPeriod.yearly
                ? 'Billed yearly · saves ${Fmt.egp(p.yearlySaving)}'
                : 'Billed monthly · cancel anytime',
            style: AppTextStyles.micro.copyWith(fontSize: 10, color: AppColors.textDisabled),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: accent.withValues(alpha: 0.16)),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.smartphone, size: 12, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    p.appIdentity,
                    style: AppTextStyles.micro.copyWith(fontSize: 10, color: AppColors.textSecondary, height: 1.35),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Divider(height: 1),
          const SizedBox(height: 18),
          for (final f in p.features)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: Icon(LucideIcons.check, size: 12, color: p.highlight ? AppColors.aurum : AppColors.jade),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      f,
                      style: AppTextStyles.small.copyWith(fontSize: 11.5, color: AppColors.textSecondary, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: _PlanButton(
              label: widget.ctaLabel ?? (widget.current ? 'Current plan' : 'Choose ${p.name}'),
              highlight: p.highlight,
              disabled: widget.current,
              onTap: widget.onSelect,
            ),
          ),
        ],
      ),
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: p.highlight
          ? GradientBorder(
              radius: 20,
              active: _hover,
              opacity: _hover ? 0.85 : 0.35,
              child: card,
            )
          : card,
    );
  }
}

class _PlanButton extends StatefulWidget {
  const _PlanButton({required this.label, required this.highlight, required this.disabled, this.onTap});

  final String label;
  final bool highlight;
  final bool disabled;
  final VoidCallback? onTap;

  @override
  State<_PlanButton> createState() => _PlanButtonState();
}

class _PlanButtonState extends State<_PlanButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return CursorZone(
      mode: widget.disabled ? CursorMode.idle : CursorMode.click,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.disabled ? null : widget.onTap,
          child: AnimatedContainer(
            duration: Motion.fast,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.highlight
                  ? AppColors.aurum
                  : (_hover ? Colors.white.withValues(alpha: 0.07) : Colors.transparent),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: widget.highlight ? Colors.transparent : AppColors.hairlineStrong,
              ),
              boxShadow: widget.highlight
                  ? [BoxShadow(color: AppColors.aurum.withValues(alpha: _hover ? 0.4 : 0.2), blurRadius: 22, spreadRadius: -4)]
                  : null,
            ),
            child: Text(
              widget.label,
              style: AppTextStyles.bodyStrong.copyWith(
                fontSize: 12.5,
                color: widget.highlight ? const Color(0xFF100C06) : AppColors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
