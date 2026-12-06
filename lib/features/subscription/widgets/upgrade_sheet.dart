import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/animations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils.dart';
import '../../../data/models/models.dart';
import '../../../providers/providers.dart';
import '../../../shared/animations/custom_cursor.dart';
import '../../../shared/widgets/glow_badge.dart';
import '../../../shared/widgets/modal.dart';
import '../../../shared/widgets/premium_button.dart';
import '../../../shared/widgets/toast.dart';
import '../../../core/i18n/i18n.dart';

/// Payment + confirmation flow for changing plan.
///
/// Handles all four Egyptian payment rails and shows the exact proration
/// number the server would charge, so there is no surprise on the invoice.
Future<void> showUpgradeSheet(
  BuildContext context, {
  required SubscriptionPlan target,
  required BillingPeriod period,
}) {
  return showSpringDialog<void>(
    context,
    maxWidth: 620,
    builder: (_) => _UpgradeSheet(target: target, period: period),
  );
}

class _UpgradeSheet extends ConsumerStatefulWidget {
  const _UpgradeSheet({required this.target, required this.period});

  final SubscriptionPlan target;
  final BillingPeriod period;

  @override
  ConsumerState<_UpgradeSheet> createState() => _UpgradeSheetState();
}

class _UpgradeSheetState extends ConsumerState<_UpgradeSheet> {
  PaymentMethod _method = PaymentMethod.card;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final sub = ref.watch(subscriptionProvider);
    final currentPlan = ref.read(subscriptionProvider.notifier).planFor(sub.plan);
    final upgrade = widget.target.tier.index > sub.plan.index;
    final proration = ref.read(subscriptionProvider.notifier).proratedCost(widget.target.tier, widget.period);
    final dueNow = upgrade ? proration : 0;
    final monthly = widget.target.priceFor(widget.period);

    return SpringDialog(
      eyebrow: upgrade ? 'Upgrade' : 'Downgrade',
      title: '${upgrade ? 'Upgrade to' : 'Switch to'} ${widget.target.name}',
      subtitle: upgrade
          ? 'Takes effect immediately. We charge the difference for the days left in this period.'
          : 'Your current plan stays active until ${Fmt.date(sub.renewsAt)}. The switch happens then.',
      icon: upgrade ? LucideIcons.arrowUpRight : LucideIcons.arrowLeft,
      maxWidth: 620,
      actions: [
        PremiumButton(
          label: 'Cancel',
          kind: ButtonKind.outline,
          dense: true,
          magnetic: false,
          onTap: () => Navigator.of(context).pop(),
        ),
        PremiumButton(
          label: _busy ? 'Processing…' : (upgrade ? 'Pay ${Fmt.egp(dueNow)} & upgrade' : 'Schedule change'),
          dense: true,
          magnetic: false,
          trailingIcon: LucideIcons.arrowRight,
          onTap: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  await ref.read(subscriptionProvider.notifier).changePlan(widget.target.tier, widget.period);
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                  Toast.show(
                    context,
                    title: upgrade ? 'Upgraded to ${widget.target.name}' : 'Switch scheduled',
                    message: upgrade
                        ? 'Your service code is now on ${widget.target.name}. White-label app provisioning started.'
                        : 'Your plan changes on ${Fmt.date(ref.read(subscriptionProvider).renewsAt)}.',
                  );
                },
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ---- summary table ------------------------------------------------
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.voidBlack.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.hairline),
            ),
            child: Column(
              children: [
                _row('Current plan', '${currentPlan.name} · ${sub.period == BillingPeriod.monthly ? 'monthly' : 'yearly'}', muted: true),
                const SizedBox(height: 10),
                _row('New plan', '${widget.target.name} · ${widget.period == BillingPeriod.monthly ? 'monthly' : 'yearly'}'),
                const SizedBox(height: 10),
                _row('Days remaining', '${sub.daysLeft} of 30', muted: true),
                const SizedBox(height: 10),
                _row(
                  upgrade ? 'Prorated charge today' : 'Charged on switch date',
                  Fmt.egp(upgrade ? dueNow : monthly),
                  accent: true,
                ),
                const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider(height: 1)),
                Row(
                  children: [
                    Text('Due now', style: AppTextStyles.bodyStrong.copyWith(fontSize: 12.5)),
                    const Spacer(),
                    Text(
                      Fmt.egp(upgrade ? dueNow : 0),
                      style: AppTextStyles.metric.copyWith(fontSize: 22, color: AppColors.aurum),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text('PAYMENT METHOD', style: AppTextStyles.micro.copyWith(fontSize: 9.5, letterSpacing: 1.3)),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 3.4,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            children: [
              for (final m in PaymentMethod.values)
                _MethodTile(
                  method: m,
                  selected: _method == m,
                  onTap: () => setState(() => _method = m),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.plasma.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: AppColors.plasma.withValues(alpha: 0.18)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(LucideIcons.info, size: 13, color: AppColors.plasmaSoft),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    widget.period == BillingPeriod.yearly
                        ? 'Yearly billing is charged once and saves ${Fmt.egp(widget.target.yearlySaving)} — two months free.'
                        : 'Card payments auto-renew. You get reminders 30, 7, 3 and 1 day before each charge.',
                    style: AppTextStyles.micro.copyWith(fontSize: 10.5, height: 1.5, color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value, {bool muted = false, bool accent = false}) {
    return Row(
      children: [
        Text(label, style: AppTextStyles.small.copyWith(fontSize: 11.5, color: AppColors.textTertiary)),
        const Spacer(),
        Text(
          value,
          style: AppTextStyles.bodyStrong.copyWith(
            fontSize: 11.5,
            color: accent ? AppColors.aurum : (muted ? AppColors.textSecondary : AppColors.textPrimary),
          ),
        ),
      ],
    );
  }
}

class _MethodTile extends StatelessWidget {
  const _MethodTile({required this.method, required this.selected, required this.onTap});

  final PaymentMethod method;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, icon) = switch (method) {
      PaymentMethod.card => ('Credit / debit card', LucideIcons.creditCard),
      PaymentMethod.bankTransfer => ('Bank transfer', LucideIcons.building2),
      PaymentMethod.instaPay => ('InstaPay', LucideIcons.zap),
      PaymentMethod.vodafoneCash => ('Vodafone Cash', LucideIcons.smartphone),
    };

    return CursorZone(
      mode: CursorMode.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: Motion.fast,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected ? AppColors.aurum.withValues(alpha: 0.09) : Colors.white.withValues(alpha: 0.02),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: selected ? AppColors.aurum.withValues(alpha: 0.45) : AppColors.hairline),
          ),
          child: Row(
            children: [
              Icon(icon, size: 14, color: selected ? AppColors.aurum : AppColors.textTertiary),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  style: AppTextStyles.body.copyWith(
                    fontSize: 11.5,
                    color: selected ? AppColors.textPrimary : AppColors.textSecondary,
                  ),
                ),
              ),
              if (selected) const PulsingDot(color: AppColors.aurum, size: 5),
            ],
          ),
        ),
      ),
    );
  }
}
