// lib/features/shell/subscription_lock_view.dart
//
// Abonelik kilitliyken sayfa gövdesinin yerine gösterilen ekran.
// Sidebar + TopBar yerinde kalır (çıkış yapma, hesap menüsü çalışır);
// yalnızca sayfa içeriği yerine bu ekran gelir.

import 'package:flutter/material.dart' hide Text;
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils.dart';
import '../../providers/subscription_gate.dart';
import '../../shared/widgets/premium_button.dart';
import '../../core/i18n/i18n.dart';

class SubscriptionLockView extends StatelessWidget {
  const SubscriptionLockView({super.key, required this.gate});

  final SubscriptionGate gate;

  String get _title {
    switch (gate.reason) {
      case SubLockReason.trialEnded:
        return 'Your free trial has ended';
      case SubLockReason.expired:
        return 'Your subscription has expired';
      case SubLockReason.inactive:
      case SubLockReason.none:
        return 'Your workspace is locked';
    }
  }

  String get _message {
    switch (gate.reason) {
      case SubLockReason.trialEnded:
        return 'Choose a plan to unlock your workspace again. Nothing was deleted — all your customers, vehicles and job orders are exactly where you left them.';
      case SubLockReason.expired:
        return 'Renew your plan to unlock your workspace. Nothing was deleted — all your data is safe and returns the moment your subscription is active.';
      case SubLockReason.inactive:
      case SubLockReason.none:
        return 'Your subscription is currently inactive. Renew your plan or contact support to restore access. Your data is safe.';
    }
  }

  String? get _endedLine {
    if (gate.endedAt <= 0) return null;
    final label = gate.reason == SubLockReason.trialEnded ? 'Trial ended' : 'Period ended';
    return '$label ${Fmt.date(DateTime.fromMillisecondsSinceEpoch(gate.endedAt))}';
  }

  @override
  Widget build(BuildContext context) {
    final ended = _endedLine;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Container(
            padding: const EdgeInsets.fromLTRB(32, 34, 32, 30),
            decoration: BoxDecoration(
              color: AppColors.graphite,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.hairlineStrong),
              boxShadow: [
                BoxShadow(
                  color: AppColors.crimson.withValues(alpha: 0.10),
                  blurRadius: 60,
                  spreadRadius: -10,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.crimson.withValues(alpha: 0.12),
                    border: Border.all(color: AppColors.crimson.withValues(alpha: 0.35)),
                  ),
                  child: const Icon(LucideIcons.lock, size: 26, color: AppColors.crimson),
                ),
                const SizedBox(height: 22),
                Text(_title, textAlign: TextAlign.center, style: AppTextStyles.h2.copyWith(fontSize: 22)),
                const SizedBox(height: 10),
                Text(
                  _message,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.body.copyWith(color: AppColors.textSecondary, height: 1.55),
                ),
                if (ended != null) ...[
                  const SizedBox(height: 14),
                  Text(ended, style: AppTextStyles.monoSmall.copyWith(color: AppColors.textTertiary)),
                ],
                const SizedBox(height: 22),
                _Note(icon: LucideIcons.qrCode, text: 'Customers cannot connect with your service code while the workspace is locked.'),
                const SizedBox(height: 8),
                _Note(icon: LucideIcons.shieldCheck, text: 'Your data is kept safe and is restored instantly after payment.'),
                const SizedBox(height: 26),
                PremiumButton(
                  label: gate.reason == SubLockReason.trialEnded ? 'Choose a plan' : 'Renew subscription',
                  icon: LucideIcons.creditCard,
                  expand: true,
                  onTap: () => context.go('/app/subscription'),
                ),
                const SizedBox(height: 14),
                Text(
                  'Need help? ${AppInfo.supportEmail}',
                  style: AppTextStyles.micro.copyWith(color: AppColors.textTertiary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 14, color: AppColors.textTertiary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: AppTextStyles.micro.copyWith(color: AppColors.textSecondary, height: 1.5, fontSize: 12),
          ),
        ),
      ],
    );
  }
}
