import 'package:flutter/material.dart' hide Text;
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/animations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../data/mock/mock_data.dart';
import '../../../data/models/models.dart';
import '../../../shared/animations/animated_counter.dart';
import '../../../shared/animations/gradient_border.dart';
import '../../../shared/animations/magnetic_button.dart';
import '../../../shared/animations/scroll_reveal.dart';
import '../../../shared/animations/split_text.dart';
import '../../../shared/widgets/brand_mark.dart';
import '../../../shared/widgets/kit.dart';
import '../../../shared/widgets/plan_card.dart';
import '../../../shared/widgets/premium_button.dart';
import '../../../core/i18n/i18n.dart';

/* ========================================================================== */
/* Navigation                                                                 */
/* ========================================================================== */

class LandingNav extends StatelessWidget {
  const LandingNav({super.key, required this.onPricing, required this.scrolled});

  final VoidCallback onPricing;
  final bool scrolled;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 900;
    return AnimatedContainer(
      duration: Motion.normal,
      height: 76,
      padding: const EdgeInsets.symmetric(horizontal: 34),
      decoration: BoxDecoration(
        color: scrolled ? const Color(0xFF0A0C11) : Colors.transparent,
        border: Border(bottom: BorderSide(color: scrolled ? AppColors.hairline : Colors.transparent)),
      ),
      child: Row(
        children: [
          const BrandMark(size: 30),
          const SizedBox(width: 11),
          const BrandWordmark(compact: true, subtitle: 'service intelligence'),
          const Spacer(),
          if (wide) ...[
            _navLink('Product', () => _scrollTo(context, 0)),
            _navLink('The code', () => _scrollTo(context, 1)),
            _navLink('Pricing', onPricing),
            const SizedBox(width: 18),
          ],
          PremiumButton(
            label: 'Sign in',
            kind: ButtonKind.ghost,
            dense: true,
            magnetic: false,
            onTap: () => context.go('/login'),
          ),
          const SizedBox(width: 8),
          PremiumButton(
            label: 'Start free trial',
            dense: true,
            magnetic: false,
            trailingIcon: LucideIcons.arrowRight,
            onTap: () => context.go('/register'),
          ),
        ],
      ),
    );
  }

  Widget _navLink(String label, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13),
      child: TextButton(
        onPressed: onTap,
        child: Text(label, style: AppTextStyles.body.copyWith(fontSize: 12.5, color: AppColors.textSecondary)),
      ),
    );
  }

  void _scrollTo(BuildContext context, int chapter) {
    final h = MediaQuery.sizeOf(context).height;
    Scrollable.of(context).position.animateTo(h * chapter * 0.72, duration: const Duration(milliseconds: 900), curve: Motion.inOut);
  }
}

/* ========================================================================== */
/* Features                                                                   */
/* ========================================================================== */

class LandingFeatures extends StatelessWidget {
  const LandingFeatures({super.key});

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final columns = w > 1400 ? 3 : (w > 900 ? 2 : 1);
    const features = [
      (LucideIcons.calendarClock, 'Appointments that arrive already qualified', 'The customer picks a service, a slot and a bay. The board updates before they hang up.'),
      (LucideIcons.clipboardList, 'A job board the whole workshop understands', 'Five stages, drag to advance, automatic time-in-stage and technician load balancing.'),
      (LucideIcons.package, 'Inventory that orders itself', 'Reorder thresholds per part, supplier lead times, and a ledger of what every job consumed.'),
      (LucideIcons.creditCard, 'Invoicing with Egyptian VAT built in', '14% VAT, EGP formatting, PDF or Excel export, and a paid/unpaid trail per customer.'),
      (LucideIcons.gift, 'Loyalty that keeps the bay full', 'Points per EGP, tiers, referrals and birthday credit — all adjustable without code.'),
      (LucideIcons.bell, 'Updates customers actually see', 'Push notifications and live job status reach the customer app the moment you send them.'),
    ];

    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionHead(
            eyebrow: 'The console',
            title: 'Everything a center runs on,\nin one quiet surface.',
            body: 'Nineteen screens that share one dataset. No exports, no double entry, no "let me check the other system".',
          ),
          const SizedBox(height: 54),
          LayoutBuilder(
            builder: (context, c) {
              final gap = 16.0;
              final width = (c.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (var i = 0; i < features.length; i++)
                    SizedBox(
                      width: width,
                      child: ScrollReveal(
                        delay: Duration(milliseconds: 60 * i),
                        child: _FeatureCard(
                          icon: features[i].$1,
                          title: features[i].$2,
                          body: features[i].$3,
                          index: i,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _FeatureCard extends StatefulWidget {
  const _FeatureCard({required this.icon, required this.title, required this.body, required this.index});

  final IconData icon;
  final String title;
  final String body;
  final int index;

  @override
  State<_FeatureCard> createState() => _FeatureCardState();
}

class _FeatureCardState extends State<_FeatureCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: Motion.normal,
        curve: Motion.out,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: _hover
                ? [const Color(0xFF171C24), const Color(0xFF0C0F14)]
                : [const Color(0xFF10141A), const Color(0xFF0A0C11)],
          ),
          border: Border.all(color: _hover ? AppColors.aurum.withValues(alpha: 0.25) : AppColors.hairline),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: _hover ? 0.5 : 0.25),
              blurRadius: _hover ? 34 : 18,
              offset: Offset(0, _hover ? 16 : 8),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: AppColors.aurum.withValues(alpha: _hover ? 0.14 : 0.07),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.aurum.withValues(alpha: _hover ? 0.35 : 0.15)),
                  ),
                  child: Icon(widget.icon, size: 16, color: AppColors.aurum),
                ),
                const Spacer(),
                Text(
                  '0${widget.index + 1}',
                  style: AppTextStyles.mono.copyWith(fontSize: 10, color: AppColors.textDisabled),
                ),
              ],
            ),
            const SizedBox(height: 22),
            Text(widget.title, style: AppTextStyles.h3.copyWith(fontSize: 15.5, height: 1.35)),
            const SizedBox(height: 9),
            Text(widget.body, style: AppTextStyles.small.copyWith(fontSize: 12, height: 1.6, color: AppColors.textTertiary)),
          ],
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Plans                                                                      */
/* ========================================================================== */

class LandingPlans extends StatefulWidget {
  const LandingPlans({super.key});

  @override
  State<LandingPlans> createState() => _LandingPlansState();
}

class _LandingPlansState extends State<LandingPlans> {
  BillingPeriod _period = BillingPeriod.monthly;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    final columns = w > 1280 ? 3 : 1;

    return _Section(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const _SectionHead(
            eyebrow: 'Subscription',
            title: 'One monthly line item.\nNo per-booking fees.',
            body: 'Three days free, then pick a tier. Yearly billing gives you two months on the house.',
            center: true,
          ),
          const SizedBox(height: 30),
          Segmented<BillingPeriod>(
            value: _period,
            options: const {
              BillingPeriod.monthly: 'Monthly',
              BillingPeriod.yearly: 'Yearly · 2 months free',
            },
            onChanged: (v) => setState(() => _period = v),
          ),
          const SizedBox(height: 34),
          LayoutBuilder(
            builder: (context, c) {
              final gap = 16.0;
              final width = columns == 1 ? c.maxWidth : (c.maxWidth - gap * 2) / 3;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                alignment: WrapAlignment.center,
                children: [
                  for (var i = 0; i < MockData.plans.length; i++)
                    SizedBox(
                      width: width,
                      child: ScrollReveal(
                        delay: Duration(milliseconds: 80 * i),
                        child: PlanCard(
                          plan: MockData.plans[i],
                          period: _period,
                          ctaLabel: 'Start with ${MockData.plans[i].name}',
                          onSelect: () => context.go('/register'),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 26),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(LucideIcons.lock, size: 12, color: AppColors.textTertiary),
              const SizedBox(width: 8),
              Text(
                'Card, bank transfer, InstaPay or Vodafone Cash · cancel anytime, data kept 90 days',
                style: AppTextStyles.micro.copyWith(fontSize: 10.5, color: AppColors.textTertiary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Metrics                                                                    */
/* ========================================================================== */

class LandingMetrics extends StatelessWidget {
  const LandingMetrics({super.key});

  @override
  Widget build(BuildContext context) {
    const metrics = [
      (412, 'service centers', 'Centers running Revline daily'),
      (145000, 'vehicles serviced', 'Jobs completed through the panel'),
      (38, 'million EGP billed', 'Invoiced through the platform'),
      (99.98, 'code uptime', 'Percent availability, last 12 months'),
    ];

    return _Section(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 30, vertical: 36),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF12161C), Color(0xFF0A0C11)],
          ),
          border: Border.all(color: AppColors.hairline),
        ),
        child: LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth > 800;
            final items = [
              for (var i = 0; i < metrics.length; i++)
                SizedBox(
                  width: wide ? c.maxWidth / 4 : c.maxWidth,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      AnimatedCounter(
                        value: metrics[i].$1,
                        suffix: metrics[i].$1 == 99.98 ? '%' : (i == 1 ? '+' : ''),
                        decimals: metrics[i].$1 == 99.98 ? 2 : 0,
                        compact: metrics[i].$1 > 10000,
                        style: AppTextStyles.metric.copyWith(fontSize: 34),
                        align: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        metrics[i].$2.toUpperCase(),
                        style: AppTextStyles.eyebrow.copyWith(fontSize: 9, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        metrics[i].$3,
                        textAlign: TextAlign.center,
                        style: AppTextStyles.micro.copyWith(fontSize: 10, color: AppColors.textDisabled),
                      ),
                    ],
                  ),
                ),
            ];
            return wide
                ? Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: items)
                : Column(children: [for (final i in items) Padding(padding: const EdgeInsets.only(bottom: 26), child: i)]);
          },
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* CTA + footer                                                               */
/* ========================================================================== */

class LandingCta extends StatelessWidget {
  const LandingCta({super.key});

  @override
  Widget build(BuildContext context) {
    return _Section(
      child: ScrollReveal(
        child: GradientBorder(
          radius: 22,
          active: true,
          opacity: 0.5,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 56),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: const RadialGradient(
                center: Alignment(0, -0.6),
                radius: 1.1,
                colors: [Color(0xFF1A1A18), Color(0xFF08090C)],
              ),
            ),
            child: Column(
              children: [
                Text(
                  'FOURTEEN DAYS. NO CARD.',
                  style: AppTextStyles.eyebrow.copyWith(fontSize: 9.5, letterSpacing: 2.4),
                ),
                const SizedBox(height: 22),
                SplitText(
                  'Put your center on the system\nyour competitors are afraid of.',
                  style: AppTextStyles.display.copyWith(fontSize: 40, height: 1.1),
                  textAlign: TextAlign.center,
                  step: const Duration(milliseconds: 9),
                ),
                const SizedBox(height: 26),
                Text(
                  'Register in three minutes. Your service code is generated instantly.',
                  style: AppTextStyles.subtitle.copyWith(fontSize: 13.5),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 34),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Magnetic(
                      child: PremiumButton(
                        label: 'Create your center',
                        trailingIcon: LucideIcons.arrowRight,
                        onTap: () => context.go('/register'),
                      ),
                    ),
                    const SizedBox(width: 14),
                    PremiumButton(
                      label: 'Talk to us',
                      kind: ButtonKind.outline,
                      icon: LucideIcons.phone,
                      onTap: () => context.go('/login'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LandingFooter extends StatelessWidget {
  const LandingFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 30),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.hairline))),
      child: Column(
        children: [
          Row(
            children: [
              const BrandMark(size: 26),
              const SizedBox(width: 10),
              const BrandWordmark(compact: true),
              const Spacer(),
              for (final label in ['Product', 'Pricing', 'Security', 'Status', 'Contact'])
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(label, style: AppTextStyles.small.copyWith(fontSize: 11.5, color: AppColors.textTertiary)),
                ),
            ],
          ),
          const SizedBox(height: 22),
          const Divider(height: 1),
          const SizedBox(height: 18),
          Row(
            children: [
              Text(
                '© 2026 Revline · Egypt',
                style: AppTextStyles.micro.copyWith(fontSize: 10, color: AppColors.textDisabled),
              ),
              const Spacer(),
              Text(
                'admin.revline.com',
                style: AppTextStyles.monoSmall.copyWith(fontSize: 9, color: AppColors.textDisabled),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Layout helpers                                                             */
/* ========================================================================== */

class _Section extends StatelessWidget {
  const _Section({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 72),
      child: Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1240), child: child),
      ),
    );
  }
}

class _SectionHead extends StatelessWidget {
  const _SectionHead({
    required this.eyebrow,
    required this.title,
    required this.body,
    this.center = false,
  });

  final String eyebrow;
  final String title;
  final String body;
  final bool center;

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return ScrollReveal(
      child: Column(
        crossAxisAlignment: center ? CrossAxisAlignment.center : CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 20, height: 1, color: AppColors.aurum.withValues(alpha: 0.6)),
              const SizedBox(width: 10),
              Text(eyebrow.toUpperCase(), style: AppTextStyles.eyebrow.copyWith(fontSize: 9)),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: center ? TextAlign.center : TextAlign.start,
            style: AppTextStyles.display.copyWith(fontSize: w > 1200 ? 44 : 34, height: 1.08),
          ),
          const SizedBox(height: 16),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Text(
              body,
              textAlign: center ? TextAlign.center : TextAlign.start,
              style: AppTextStyles.subtitle.copyWith(fontSize: 13.5, height: 1.65),
            ),
          ),
        ],
      ),
    );
  }
}
