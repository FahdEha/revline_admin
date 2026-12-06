// lib/features/auth/widgets/trial_started_view.dart
//
// Kayıt onaylandıktan sonra gösterilen "3 günlük deneme başladı" ekranı.
// Animasyonlu halka + konfeti patlaması + canlı geri sayım + buzlu cam kartlar.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../../core/i18n/i18n.dart';
import 'auth_shell.dart';

class TrialStartedView extends StatefulWidget {
  const TrialStartedView({
    super.key,
    required this.centerName,
    required this.serviceCode,
    required this.trialEnd,
    required this.onOpenDashboard,
    required this.onViewPlans,
  });

  final String centerName;
  final String serviceCode;

  /// Deneme bitiş zamanı (ms since epoch).
  final int trialEnd;
  final VoidCallback onOpenDashboard;
  final VoidCallback onViewPlans;

  @override
  State<TrialStartedView> createState() => _TrialStartedViewState();
}

class _TrialStartedViewState extends State<TrialStartedView> with TickerProviderStateMixin {
  late final AnimationController _intro;
  late final AnimationController _loop;
  Timer? _tick;
  Duration _left = Duration.zero;

  @override
  void initState() {
    super.initState();
    _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..forward();
    _loop = AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat();
    _refresh();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted) HapticFeedback.mediumImpact();
    });
  }

  void _refresh() {
    final ms = widget.trialEnd - DateTime.now().millisecondsSinceEpoch;
    if (!mounted) return;
    setState(() => _left = Duration(milliseconds: ms < 0 ? 0 : ms));
  }

  @override
  void dispose() {
    _tick?.cancel();
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  String get _countdown {
    final h = _left.inHours;
    final m = _left.inMinutes.remainder(60);
    final s = _left.inSeconds.remainder(60);
    return '${_two(h)}:${_two(m)}:${_two(s)}';
  }

  @override
  Widget build(BuildContext context) {
    final end = DateTime.fromMillisecondsSinceEpoch(widget.trialEnd);
    final endLabel = DateFormat('d MMM yyyy · h:mm a').format(end);

    const perks = <String>[
      '1 branch',
      'Unlimited customers',
      'Custom logo',
      'Standard reports & exports',
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Hero: ring + number + confetti ─────────────────────────────
        SizedBox(
          height: 214,
          child: AnimatedBuilder(
            animation: Listenable.merge([_intro, _loop]),
            builder: (context, _) {
              final t = Curves.easeOutCubic.transform(_intro.value);
              final pulse = 0.5 + 0.5 * math.sin(_loop.value * math.pi * 2);
              return Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  // soft glow
                  Container(
                    width: 210,
                    height: 210,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          AuthTheme.crimsonGlow.withValues(alpha: 0.22 + 0.10 * pulse),
                          AuthTheme.crimson.withValues(alpha: 0.06),
                          Colors.transparent,
                        ],
                        stops: const [0, 0.55, 1],
                      ),
                    ),
                  ),
                  // progress ring
                  SizedBox(
                    width: 178,
                    height: 178,
                    child: CustomPaint(painter: _RingPainter(progress: t, spin: _loop.value)),
                  ),
                  // glass core
                  ClipOval(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        width: 122,
                        height: 122,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AuthTheme.glassInput,
                          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AuthGradientText(
                              '${(t * 3).clamp(0, 3).ceil()}',
                              style: AuthTheme.display(54, weight: FontWeight.w800, height: 1),
                            ),
                            const SizedBox(height: 2),
                            Text('DAYS FREE', style: AuthTheme.label(9.5, color: AuthTheme.textSecondary)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // confetti burst
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(painter: _ConfettiPainter(t: _intro.value)),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 10),

        AuthReveal(
          delay: const Duration(milliseconds: 500),
          child: Column(
            children: [
              Text(
                'Your 3-day trial has started',
                textAlign: TextAlign.center,
                style: AuthTheme.display(22),
              ),
              const SizedBox(height: 6),
              Text(
                '${widget.centerName} is live on Revline. Every Standard feature is unlocked.',
                textAlign: TextAlign.center,
                style: AuthTheme.body(12.5, color: AuthTheme.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // ── Live countdown ────────────────────────────────────────────
        AuthReveal(
          delay: const Duration(milliseconds: 650),
          child: _Glass(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: AuthTheme.ctaGradient,
                    boxShadow: [BoxShadow(color: AuthTheme.crimson.withValues(alpha: 0.4), blurRadius: 14)],
                  ),
                  child: const Icon(CupertinoIcons.timer, size: 16, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('TIME REMAINING', style: AuthTheme.label(9.5)),
                      const SizedBox(height: 2),
                      Text(_countdown, style: AuthTheme.mono(19, weight: FontWeight.w700)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('ENDS', style: AuthTheme.label(9.5)),
                    const SizedBox(height: 2),
                    Text(endLabel, style: AuthTheme.body(11.5, color: AuthTheme.textPrimary, weight: FontWeight.w600)),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // ── Service code ──────────────────────────────────────────────
        AuthReveal(
          delay: const Duration(milliseconds: 780),
          child: _Glass(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                const Icon(CupertinoIcons.lock_shield, size: 17, color: AuthTheme.crimsonSoft),
                const SizedBox(width: 12),
                Expanded(child: Text('Service code', style: AuthTheme.body(12, color: AuthTheme.textSecondary))),
                Text(widget.serviceCode, style: AuthTheme.mono(14.5, weight: FontWeight.w700)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        // ── Perks ─────────────────────────────────────────────────────
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < perks.length; i++)
              AuthReveal(
                delay: Duration(milliseconds: 900 + i * 90),
                child: _Perk(label: perks[i]),
              ),
          ],
        ),
        const SizedBox(height: 18),

        AuthReveal(
          delay: const Duration(milliseconds: 1250),
          child: AuthButton(
            label: 'Open my dashboard',
            icon: CupertinoIcons.arrow_right,
            expand: true,
            onTap: widget.onOpenDashboard,
          ),
        ),
        const SizedBox(height: 10),
        AuthReveal(
          delay: const Duration(milliseconds: 1350),
          child: Center(
            child: AuthTextLink(label: 'Compare plans', size: 12, onTap: widget.onViewPlans),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── pieces ─────────────────────────

class _Glass extends StatelessWidget {
  const _Glass({required this.child, required this.padding});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: AuthTheme.glassInput,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _Perk extends StatelessWidget {
  const _Perk({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            color: AuthTheme.glassPill,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(CupertinoIcons.checkmark_alt, size: 12, color: AuthTheme.crimsonSoft),
              const SizedBox(width: 6),
              Text(label, style: AuthTheme.body(11, color: AuthTheme.textPrimary, weight: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.spin});
  final double progress;
  final double spin;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 8;
    final rect = Rect.fromCircle(center: c, radius: r);

    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = Colors.white.withValues(alpha: 0.08);
    canvas.drawCircle(c, r, track);

    // three day markers
    for (var i = 0; i < 3; i++) {
      final a = -math.pi / 2 + i * 2 * math.pi / 3;
      final p = c + Offset(math.cos(a), math.sin(a)) * r;
      final lit = progress >= (i + 0.2) / 3;
      canvas.drawCircle(p, lit ? 4.2 : 3, Paint()..color = (lit ? AuthTheme.crimsonSoft : Colors.white.withValues(alpha: 0.18)));
    }

    final sweep = 2 * math.pi * progress;
    if (sweep > 0.001) {
      final shader = SweepGradient(
        startAngle: 0,
        endAngle: 2 * math.pi,
        colors: const [AuthTheme.crimsonDeep, AuthTheme.crimson, AuthTheme.crimsonGlow, AuthTheme.crimsonSoft],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect);

      canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 11
          ..strokeCap = StrokeCap.round
          ..shader = shader
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9)
          ..color = Colors.white.withValues(alpha: 0.5),
      );
      canvas.drawArc(
        rect,
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..shader = shader,
      );
    }

    // orbiting spark
    final oa = spin * 2 * math.pi - math.pi / 2;
    final op = c + Offset(math.cos(oa), math.sin(oa)) * (r + 11);
    canvas.drawCircle(op, 2.4, Paint()..color = Colors.white.withValues(alpha: 0.55));
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress || old.spin != spin;
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.t});
  final double t;

  static final List<_Particle> _parts = () {
    final rnd = math.Random(11);
    const colors = [
      AuthTheme.crimsonGlow,
      AuthTheme.crimsonSoft,
      Color(0xFFFFFFFF),
      Color(0xFFFFB3C1),
      Color(0xFFFF6B88),
    ];
    return List.generate(34, (i) {
      return _Particle(
        angle: rnd.nextDouble() * math.pi * 2,
        speed: 70 + rnd.nextDouble() * 70,
        size: 3 + rnd.nextDouble() * 4,
        spin: rnd.nextDouble() * 6,
        color: colors[rnd.nextInt(colors.length)],
        delay: 0.38 + rnd.nextDouble() * 0.1,
      );
    });
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (final p in _parts) {
      final local = ((t - p.delay) / (1 - p.delay)).clamp(0.0, 1.0);
      if (local <= 0 || local >= 1) continue;
      final e = Curves.easeOutCubic.transform(local);
      final fall = local * local * 26; // slight gravity
      final pos = c + Offset(math.cos(p.angle), math.sin(p.angle)) * (p.speed * e) + Offset(0, fall);
      final opacity = (1 - local).clamp(0.0, 1.0);
      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(p.spin * local * 4);
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: p.size * 1.6, height: p.size),
        const Radius.circular(1.5),
      );
      canvas.drawRRect(rect, Paint()..color = p.color.withValues(alpha: opacity));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter old) => old.t != t;
}

class _Particle {
  const _Particle({
    required this.angle,
    required this.speed,
    required this.size,
    required this.spin,
    required this.color,
    required this.delay,
  });
  final double angle;
  final double speed;
  final double size;
  final double spin;
  final Color color;
  final double delay;
}
