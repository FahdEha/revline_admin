import 'package:flutter/material.dart' hide Text;
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/animations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../shared/animations/magnetic_button.dart';
import '../../../shared/animations/split_text.dart';
import '../../../shared/widgets/premium_button.dart';
import '../../../core/i18n/i18n.dart';

class Chapter {
  const Chapter({required this.index, required this.title});

  final int index;
  final String title;
}

const chapterCount = 4;

const _chapterMeta = [
  ('01', 'The showroom'),
  ('02', 'The service code'),
  ('03', 'The living system'),
  ('04', 'The quiet engine'),
];

/// The four story beats shown while the car is on stage.
///
/// Each chapter is a value object so the page only has to diff an int to swap
/// content — the cross-fade is handled by an [AnimatedSwitcher] upstream.
class LandingChapter extends StatelessWidget {
  const LandingChapter({super.key, required this.index, required this.width});

  final int index;
  final double width;

  @override
  Widget build(BuildContext context) {
    final meta = _chapterMeta[index.clamp(0, 3)];
    return Column(
      key: ValueKey(index),
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ChapterProgress(index: index, label: meta.$2),
        const SizedBox(height: 26),
        switch (index) {
          0 => _Hero(width: width),
          1 => _Code(width: width),
          2 => _System(width: width),
          _ => _Engine(width: width),
        },
      ],
    );
  }
}

class _ChapterProgress extends StatelessWidget {
  const _ChapterProgress({required this.index, required this.label});

  final int index;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text('0${index + 1}', style: AppTextStyles.mono.copyWith(fontSize: 11, color: AppColors.aurum)),
        const SizedBox(width: 10),
        Expanded(
          child: Row(
            children: [
              for (var i = 0; i < chapterCount; i++) ...[
                Expanded(
                  child: AnimatedContainer(
                    duration: Motion.slow,
                    height: 1.5,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: BoxDecoration(
                      color: i <= index ? AppColors.aurum.withValues(alpha: i == index ? 0.95 : 0.4) : Colors.white.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        Text(label.toUpperCase(), style: AppTextStyles.monoSmall.copyWith(fontSize: 8.5, letterSpacing: 1.4)),
      ],
    );
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: AppColors.hairlineAurum),
                color: AppColors.aurum.withValues(alpha: 0.06),
              ),
              child: Text(
                'SUBSCRIPTION OS FOR SERVICE CENTERS',
                style: AppTextStyles.monoSmall.copyWith(fontSize: 8.5, color: AppColors.aurum, letterSpacing: 1.3),
              ),
            ),
          ],
        )
            .animate()
            .fadeIn(duration: 500.ms, curve: Motion.out)
            .slideX(begin: -0.06, end: 0, duration: 600.ms, curve: Motion.out),
        const SizedBox(height: 28),
        SplitText(
          'Every service\ncenter. One\nsystem.',
          style: AppTextStyles.mega.copyWith(fontSize: width < 1280 ? 58 : 72),
          step: const Duration(milliseconds: 14),
        ),
        const SizedBox(height: 26),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 430),
          child: Text(
            'Appointments, vehicles, job orders, inventory, invoices and loyalty — '
            'in one panel your customers reach with a six-character code.',
            style: AppTextStyles.subtitle.copyWith(fontSize: 14.5, color: AppColors.textSecondary, height: 1.6),
          ),
        )
            .animate(delay: 420.ms)
            .fadeIn(duration: 700.ms)
            .slideY(begin: 0.12, end: 0, curve: Motion.out),
        const SizedBox(height: 34),
        Row(
          children: [
            Magnetic(
              child: PremiumButton(
                label: 'Start 3-day trial',
                trailingIcon: LucideIcons.arrowRight,
                onTap: () => context.go('/register'),
              ),
            ),
            const SizedBox(width: 14),
            PremiumButton(
              label: 'Sign in',
              kind: ButtonKind.outline,
              onTap: () => context.go('/login'),
            ),
          ],
        ).animate(delay: 560.ms).fadeIn(duration: 600.ms).slideY(begin: 0.3, end: 0, curve: Motion.out),
        const SizedBox(height: 46),
        _HeroStats(),
      ],
    );
  }
}

class _HeroStats extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    const stats = [
      ('412', 'centers on the platform'),
      ('145K', 'vehicles serviced'),
      ('99.98%', 'code uptime'),
    ];
    return Row(
      children: [
        for (var i = 0; i < stats.length; i++) ...[
          if (i > 0) Container(width: 1, height: 30, color: AppColors.hairline, margin: const EdgeInsets.symmetric(horizontal: 20)),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(stats[i].$1, style: AppTextStyles.metric.copyWith(fontSize: 19)),
              const SizedBox(height: 3),
              Text(stats[i].$2, style: AppTextStyles.micro.copyWith(fontSize: 9.5, color: AppColors.textTertiary)),
            ],
          ).animate(delay: (700 + i * 90).ms).fadeIn(duration: 600.ms).moveY(begin: 10, end: 0),
        ],
      ],
    );
  }
}

class _Code extends StatelessWidget {
  const _Code({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Give them a code.\nThey connect.\nYou grow.', style: AppTextStyles.display.copyWith(fontSize: width < 1280 ? 40 : 48)),
        const SizedBox(height: 24),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            'Every center gets a permanent service code. A customer types it once into the '
            'Revline app and their vehicle, history and loyalty balance appear under your brand.',
            style: AppTextStyles.subtitle.copyWith(fontSize: 14, height: 1.65),
          ),
        ),
        const SizedBox(height: 30),
        _CodeChip(),
        const SizedBox(height: 26),
        const _StepList(),
      ],
    )
        .animate()
        .fadeIn(duration: 500.ms)
        .slideY(begin: 0.06, end: 0, duration: 600.ms, curve: Motion.out);
  }
}

class _CodeChip extends StatefulWidget {
  @override
  State<_CodeChip> createState() => _CodeChipState();
}

class _CodeChipState extends State<_CodeChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: Motion.normal,
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(colors: [
            AppColors.aurum.withValues(alpha: _hover ? 0.14 : 0.08),
            Colors.transparent,
          ]),
          border: Border.all(color: AppColors.aurum.withValues(alpha: _hover ? 0.45 : 0.22)),
          boxShadow: [BoxShadow(color: AppColors.aurum.withValues(alpha: _hover ? 0.12 : 0.05), blurRadius: 40, spreadRadius: -10)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.keyRound, size: 12, color: AppColors.aurum),
                const SizedBox(width: 7),
                Text('YOUR SERVICE CODE', style: AppTextStyles.monoSmall.copyWith(fontSize: 8.5, letterSpacing: 1.4)),
                const Spacer(),
                Text('ACTIVE', style: AppTextStyles.monoSmall.copyWith(fontSize: 8.5, color: AppColors.jade)),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'SMOUHA-7K2P',
              style: AppTextStyles.mono.copyWith(
                fontSize: 26,
                letterSpacing: 2.4,
                fontWeight: FontWeight.w500,
                color: AppColors.aurumSoft,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Customers enter this in the app · 2,481 connections',
              style: AppTextStyles.micro.copyWith(fontSize: 10, color: AppColors.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepList extends StatelessWidget {
  const _StepList();

  @override
  Widget build(BuildContext context) {
    const steps = [
      ('Register your center', '3-day trial starts immediately. No card required.'),
      ('Share the code', 'QR, WhatsApp, or printed at reception.'),
      ('Watch the board fill', 'Bookings, vehicles and revenue land in real time.'),
    ];
    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.hairlineStrong),
                  ),
                  child: Text('${i + 1}', style: AppTextStyles.monoSmall.copyWith(fontSize: 9, color: AppColors.aurum)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(steps[i].$1, style: AppTextStyles.bodyStrong.copyWith(fontSize: 12)),
                      const SizedBox(height: 2),
                      Text(steps[i].$2, style: AppTextStyles.small.copyWith(fontSize: 11, color: AppColors.textTertiary)),
                    ],
                  ),
                ),
              ],
            ),
          ).animate(delay: (120 + i * 90).ms).fadeIn(duration: 500.ms).slideX(begin: 0.04, end: 0, curve: Motion.out),
      ],
    );
  }
}

class _System extends StatelessWidget {
  const _System({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    const capabilities = [
      ('Appointments', 'Live queue with approve / reject'),
      ('Job orders', 'Kanban from reception to pickup'),
      ('Inventory', 'Reorder alerts, supplier ledger'),
      ('Invoicing', 'VAT-ready, PDF in one tap'),
      ('Loyalty', 'Points, tiers, referrals'),
      ('Notifications', 'Push messages to your customers'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('One system.\nEvery service center.', style: AppTextStyles.display.copyWith(fontSize: width < 1280 ? 40 : 48)),
        const SizedBox(height: 22),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 410),
          child: Text(
            'The panel is one product, not a bundle of tools. Everything shares the same '
            'customer, the same vehicle and the same money.',
            style: AppTextStyles.subtitle.copyWith(fontSize: 14, height: 1.65),
          ),
        ),
        const SizedBox(height: 28),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < capabilities.length; i++)
              Container(
                width: 196,
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.02),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(capabilities[i].$1, style: AppTextStyles.bodyStrong.copyWith(fontSize: 11.5)),
                    const SizedBox(height: 3),
                    Text(capabilities[i].$2, style: AppTextStyles.micro.copyWith(fontSize: 9.5, color: AppColors.textTertiary)),
                  ],
                ),
              ).animate(delay: (80 + i * 60).ms).fadeIn(duration: 480.ms).moveY(begin: 12, end: 0, curve: Motion.out),
          ],
        ),
      ],
    );
  }
}

class _Engine extends StatelessWidget {
  const _Engine({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Built like\nyour best\nmechanic.', style: AppTextStyles.display.copyWith(fontSize: width < 1280 ? 40 : 48)),
        const SizedBox(height: 22),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Text(
            'Fast where it counts: the front desk at 9am, the bay at noon, the owner checking '
            'revenue at midnight from a phone.',
            style: AppTextStyles.subtitle.copyWith(fontSize: 14, height: 1.65),
          ),
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            Magnetic(child: PremiumButton(label: 'Open the console', trailingIcon: LucideIcons.arrowRight, onTap: () => context.go('/login'))),
            const SizedBox(width: 12),
            PremiumButton(label: 'See pricing', kind: ButtonKind.outline, onTap: () => context.go('/register')),
          ],
        ),
      ],
    )
        .animate()
        .fadeIn(duration: 520.ms)
        .slideY(begin: 0.07, end: 0, duration: 620.ms, curve: Motion.out);
  }
}
