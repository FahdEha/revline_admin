import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../data/models/admin_calcs.dart' show tierNeedsRecalc;
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';

// ───────────────────────── Tokens & Assets ─────────────────────────
const _kBgAsset = 'assets/images/admin_bg_revline.png';

const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 320);

const _wine = Color(0xFF0A0508);
const _glassPanel = Color(0xFF14080E);
const _fillRedTop = Color(0xD0731030);
const _fillRedBot = Color(0xE03A0A1B);
const _red = Color(0xFFE0123F);
const _redHi = Color(0xFFFF2E5F);
const _up = Color(0xFF34D17A);
const _down = Color(0xFFFF3B62);
const _gold = Color(0xFFF2C46C);
const _sky = Color(0xFF56C8FF);
const _violet = Color(0xFFC06BFF);
const _silver = Color(0xFFB4BCC8);
const _bronze = Color(0xFFCD7F32);

const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

TextStyle _pj(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) =>
    GoogleFonts.plusJakartaSans(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls, height: h);

TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls);

Color _fade(Color c, double k) => c.withValues(alpha: math.min(1.0, math.max(0.0, c.a * k)));

// ───────────────────────── Helpers ─────────────────────────
Color _tierColor(String t) {
  switch (t) {
    case 'Platinum':
      return _sky;
    case 'Gold':
      return _gold;
    case 'Silver':
      return _silver;
    default:
      return _bronze;
  }
}

String _initials(String n) {
  final p = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  if (p.length == 1) return p[0][0].toUpperCase();
  return (p[0][0] + p[1][0]).toUpperCase();
}

String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
double _parseD(String s) => double.tryParse(s.trim().replaceAll(',', '.')) ?? 0;
DateTime _ms(int v) => DateTime.fromMillisecondsSinceEpoch(v);
String _signed(int d) => '${d > 0 ? '+' : (d < 0 ? '−' : '')}${Fmt.number(d.abs())}';

String _dayLabelOf(DateTime d) {
  final n = DateTime.now();
  final diff = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return Fmt.date(d);
}

class _LogSt {
  const _LogSt(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

_LogSt _logSt(AppLoyaltyLog l) {
  switch (l.type) {
    case 'redeem':
      return const _LogSt('Redeemed', _violet, LucideIcons.gift);
    case 'bonus':
      return const _LogSt('Bonus', _gold, LucideIcons.star);
    case 'campaign':
      return const _LogSt('Campaign', _sky, LucideIcons.users);
    case 'earn':
      return const _LogSt('Earned', _up, LucideIcons.trendingUp);
    default:
      return l.delta < 0
          ? const _LogSt('Deducted', _down, LucideIcons.minus)
          : const _LogSt('Added', _up, LucideIcons.plus);
  }
}

Future<void> _try(BuildContext ctx, Future<void> Function() f, {String? title, String message = ''}) async {
  try {
    await f();
    if (!ctx.mounted) return;
    if (title != null) Toast.show(ctx, title: title, message: message);
  } catch (e) {
    if (!ctx.mounted) return;
    Toast.show(ctx, title: 'Could not update', message: '$e', tone: StatusTone.warning);
  }
}

// ───────────────────────── Overlays ─────────────────────────
Future<T?> _showDrawer<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.52),
    transitionDuration: const Duration(milliseconds: 440),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8 * fade.value, sigmaY: 8 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          SlideTransition(
            position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(move),
            child: FadeTransition(opacity: fade, child: child),
          ),
        ],
      );
    },
  );
}

Future<T?> _showSheetDialog<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.56),
    transitionDuration: const Duration(milliseconds: 400),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: _ease, reverseCurve: Curves.easeInCubic);
      final pop = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10 * fade.value, sigmaY: 10 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(move),
              child: ScaleTransition(scale: Tween<double>(begin: 0.92, end: 1).animate(pop), child: child),
            ),
          ),
        ],
      );
    },
  );
}

Future<void> showAdjust(BuildContext context, {String? memberId}) =>
    _showDrawer<void>(context, (_) => _AdjustDrawer(memberId: memberId));
void _showMember(BuildContext context, String id) => _showDrawer<void>(context, (_) => _MemberDrawer(id: id));
void _showReward(BuildContext context, [AppLoyaltyReward? r]) => _showSheetDialog<void>(context, (_) => _RewardDialog(edit: r));
void _showRule(BuildContext context, [AppLoyaltyRule? r]) => _showSheetDialog<void>(context, (_) => _RuleDialog(edit: r));

// ───────────────────────── Page ─────────────────────────
class LoyaltyPage extends ConsumerStatefulWidget {
  const LoyaltyPage({super.key});

  @override
  ConsumerState<LoyaltyPage> createState() => _LoyaltyPageState();
}

class _LoyaltyPageState extends ConsumerState<LoyaltyPage> {
  String _tab = 'overview';

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(loyaltyMembersProvider);
    final members = async.asData?.value;
    final cfg = ref.watch(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();
    final rewards = ref.watch(loyaltyRewardsProvider).asData?.value ?? const <AppLoyaltyReward>[];
    final total = members?.fold<int>(0, (a, m) => a + m.points) ?? 0;
    final pendingClaims = ref.watch(rewardClaimsProvider).asData?.value.where((c) => c.isPending).length ?? 0;

    Widget content;
    switch (_tab) {
      case 'claims':
        content = const _ClaimsTab();
        break;
      case 'members':
        content = const _MembersTab();
        break;
      case 'rewards':
        content = const _RewardsTab();
        break;
      case 'activity':
        content = const _ActivityTab();
        break;
      case 'program':
        content = const _ProgramTab();
        break;
      default:
        content = _OverviewTab(onTab: (t) => setState(() => _tab = t));
    }

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: _CrimsonBackdrop()),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              _CommandBar(
                enabled: cfg.enabled,
                subtitle: members == null
                    ? 'Loading balances…'
                    : '${Fmt.number(total)} pts live · ${Fmt.egp(cfg.valueOf(total))} redemption liability',
                onAdjust: () => showAdjust(context),
              ),
              const SizedBox(height: 20),
              const _LoyaltyTitle(),
              const SizedBox(height: 22),
              if (members == null)
                (async.hasError ? _ErrorBox(message: '${async.error}') : const _Skeleton())
              else ...[
                _FadeSlide(
                  delay: const Duration(milliseconds: 100),
                  dy: 10,
                  child: _Segmented(
                    items: const ['overview', 'members', 'rewards', 'claims', 'activity', 'program'],
                    labels: const {
                      'overview': 'Overview',
                      'members': 'Members',
                      'rewards': 'Rewards',
                      'claims': 'Claims',
                      'activity': 'Activity',
                      'program': 'Program',
                    },
                    counts: {'members': members.length, 'rewards': rewards.length, 'claims': pendingClaims},
                    value: _tab,
                    onChanged: (v) => setState(() => _tab = v),
                  ),
                ),
                const SizedBox(height: 18),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  switchInCurve: _ease,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder: (current, previous) => Stack(
                    alignment: Alignment.topCenter,
                    children: [...previous, if (current != null) current],
                  ),
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween<Offset>(begin: const Offset(0, 0.025), end: Offset.zero).animate(a),
                      child: c,
                    ),
                  ),
                  child: KeyedSubtree(key: ValueKey(_tab), child: content),
                ),
                const SizedBox(height: 14),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Backdrop & Header ─────────────────────────
class _CrimsonBackdrop extends StatelessWidget {
  const _CrimsonBackdrop();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth.isFinite ? c.maxWidth : 1200.0;
            final imgH = math.min(860.0, math.max(400.0, w * 0.58));
            return Stack(
              fit: StackFit.expand,
              children: [
                const ColoredBox(color: _wine),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: imgH,
                  child: ClipRect(
                    child: RtlMirror(child: Image.asset(
                      _kBgAsset,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    )),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: imgH,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          _wine.withValues(alpha: 0.0),
                          _wine.withValues(alpha: 0.22),
                          _wine.withValues(alpha: 0.82),
                          _wine,
                        ],
                        stops: const [0, 0.40, 0.84, 1],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: imgH,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        colors: [
                          _wine.withValues(alpha: 0.74),
                          _wine.withValues(alpha: 0.30),
                          _wine.withValues(alpha: 0.0),
                        ],
                        stops: const [0, 0.36, 0.70],
                      ),
                    ),
                  ),
                ),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(0.95, 1.0),
                        radius: 0.95,
                        colors: [Color(0x42B10E36), Color(0x00B10E36)],
                      ),
                    ),
                  ),
                ),
                const Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(-1.0, 0.15),
                        radius: 0.6,
                        colors: [Color(0x1EE0123F), Color(0x00E0123F)],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CommandBar extends StatelessWidget {
  const _CommandBar({required this.enabled, required this.subtitle, required this.onAdjust});
  final bool enabled;
  final String subtitle;
  final VoidCallback onAdjust;

  @override
  Widget build(BuildContext context) {
    return _FadeSlide(
      dy: 10,
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StatusPill(
                label: enabled ? 'Program Live' : 'Program Paused',
                color: enabled ? _up : _gold,
                pulse: enabled,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _mono(11, c: Colors.white.withValues(alpha: 0.56)),
                ),
              ),
            ],
          ),
          _ActionPill(
            label: 'Adjust points',
            icon: LucideIcons.plus,
            primary: true,
            height: 40,
            onTap: onAdjust,
          ),
        ],
      ),
    );
  }
}

class _LoyaltyTitle extends StatelessWidget {
  const _LoyaltyTitle();

  @override
  Widget build(BuildContext context) {
    final style = _pj(38, c: const Color(0xFFF5F2F4), w: FontWeight.w700, ls: -1.3, h: 1.05);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FadeSlide(
          delay: const Duration(milliseconds: 60),
          dy: 16,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('Loyalty ', style: style),
              _ShineText('ledger', style),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _FadeSlide(
          delay: const Duration(milliseconds: 140),
          dy: 12,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Text(
              'Track member balances, tier progression, reward claims and point rules across your center.',
              style: _pj(13, c: Colors.white.withValues(alpha: 0.62), w: FontWeight.w400, h: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1100),
          curve: _ease,
          builder: (context, t, _) => Container(
            width: 8 + 42 * t,
            height: 3,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              gradient: const LinearGradient(colors: [_red, _redHi]),
              boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.5 * t), blurRadius: 10)],
            ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Overview (Asymmetric Stage + Rail) ─────────────────────────
class _OverviewTab extends ConsumerWidget {
  const _OverviewTab({required this.onTab});
  final ValueChanged<String> onTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(loyaltyMembersProvider).asData?.value ?? const <AppLoyaltyMember>[];
    final cfg = ref.watch(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();
    final log = ref.watch(loyaltyLogProvider).asData?.value ?? const <AppLoyaltyLog>[];
    final pendingClaims = ref.watch(rewardClaimsProvider).asData?.value.where((c) => c.isPending).length ?? 0;

    final now = DateTime.now();
    final d30 = now.subtract(const Duration(days: 30));
    final totalPts = members.fold<int>(0, (a, m) => a + m.points);
    final earned30 = log.where((l) => l.at >= d30.millisecondsSinceEpoch && l.delta > 0).fold<int>(0, (a, l) => a + l.delta);
    final spent30 = log.where((l) => l.at >= d30.millisecondsSinceEpoch && l.delta < 0).fold<int>(0, (a, l) => a + l.delta.abs());
    final active30 = members.where((m) => m.lastVisit.isAfter(d30)).length;
    final avg = members.isEmpty ? 0 : (totalPts / members.length).round();
    final claims = members.fold<int>(0, (a, m) => a + m.claims.length);
    final counts = {for (final t in AppLoyaltyConfig.tierNames) t: members.where((m) => m.tier == t).length};
    final top = ([...members]..sort((a, b) => b.points.compareTo(a.points))).take(5).toList();

    // Son 3 ay net puan akışı
    final months = [for (var i = 2; i >= 0; i--) DateTime(now.year, now.month - i, 1)];
    final netByMonth = [
      for (final m in months)
        log.where((l) {
          if (l.at <= 0) return false;
          final d = _ms(l.at);
          return d.year == m.year && d.month == m.month;
        }).fold<int>(0, (a, l) => a + l.delta),
    ];
    final monthLabels = [for (final m in months) _monthShort[m.month - 1]];

    final primaryStage = _Glass(
      radius: 26,
      tint: const Color(0xFF8A1030),
      active: cfg.enabled,
      delay: const Duration(milliseconds: 140),
      child: Stack(
        children: [
          PositionedDirectional(top: -85, end: -65, child: _BreathingGlow(color: _redHi, size: 320)),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('POINTS OUTSTANDING', style: _pj(10, c: Colors.white.withValues(alpha: 0.56), ls: 1.5, w: FontWeight.w600)),
                    const Spacer(),
                    Text('${cfg.redeemRate} pts = 1 EGP', style: _mono(10.5, c: _gold)),
                  ],
                ),
                const SizedBox(height: 10),
                _CountUp(
                  value: totalPts.toDouble(),
                  format: (v) => Fmt.number(v.round()),
                  style: _pj(42, c: Colors.white, w: FontWeight.w700, ls: -1.2),
                ),
                const SizedBox(height: 4),
                Text(
                  'Worth ${Fmt.egp(cfg.valueOf(totalPts))} in customer redemptions',
                  style: _pj(12, c: Colors.white.withValues(alpha: 0.58)),
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  children: [
                    _StageMetric(label: 'Earned · 30d', value: '+${Fmt.number(earned30)}', color: _up),
                    _StageMetric(label: 'Spent · 30d', value: '−${Fmt.number(spent30)}', color: _down),
                    _StageMetric(label: 'Avg balance', value: Fmt.number(avg), color: _gold),
                  ],
                ),
                const SizedBox(height: 20),
                _ThreeMonthPulse(values: netByMonth, labels: monthLabels),
              ],
            ),
          ),
        ],
      ),
    );

    final telemetryRail = Column(
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final twoCols = c.maxWidth >= 380;
            final mTile = _MiniTelemetry(
              icon: LucideIcons.users,
              label: 'Members',
              value: members.length.toDouble(),
              fmt: (v) => '${v.round()}',
              hint: '$active30 active in 30d',
              accent: _redHi,
              delay: const Duration(milliseconds: 200),
            );
            final rTile = _MiniTelemetry(
              icon: LucideIcons.gift,
              label: 'Claimed',
              value: claims.toDouble(),
              fmt: (v) => '${v.round()}',
              hint: 'All-time rewards',
              accent: _violet,
              delay: const Duration(milliseconds: 250),
            );
            final gTile = _MiniTelemetry(
              icon: LucideIcons.star,
              label: 'Gold+',
              value: ((counts['Gold'] ?? 0) + (counts['Platinum'] ?? 0)).toDouble(),
              fmt: (v) => '${v.round()}',
              hint: '${counts['Platinum'] ?? 0} platinum',
              accent: _gold,
              delay: const Duration(milliseconds: 300),
            );
            final lTile = _MiniTelemetry(
              icon: LucideIcons.creditCard,
              label: 'Liability',
              value: cfg.valueOf(totalPts),
              fmt: (v) => Fmt.egp(v),
              hint: 'Full redemption',
              accent: _sky,
              delay: const Duration(milliseconds: 350),
            );
            if (twoCols) {
              return Column(
                children: [
                  Row(children: [Expanded(child: mTile), const SizedBox(width: 12), Expanded(child: rTile)]),
                  const SizedBox(height: 12),
                  Row(children: [Expanded(child: gTile), const SizedBox(width: 12), Expanded(child: lTile)]),
                ],
              );
            }
            return Column(
              children: [mTile, const SizedBox(height: 12), rTile, const SizedBox(height: 12), gTile, const SizedBox(height: 12), lTile],
            );
          },
        ),
        const SizedBox(height: 14),
        _TierBreakdownGlass(members: members, counts: counts, delay: const Duration(milliseconds: 380)),
      ],
    );

    final topCard = _Glass(
      radius: 26,
      delay: const Duration(milliseconds: 420),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.trophy, size: 17, color: _gold),
              const SizedBox(width: 9),
              const _SectionTitle('Top Members'),
              const Spacer(),
              _MiniLink('See all', () => onTab('members')),
            ],
          ),
          const SizedBox(height: 14),
          if (top.isEmpty)
            const _MiniEmpty(icon: LucideIcons.users, title: 'No members yet', text: 'Customers connected to your center appear here.')
          else
            for (var i = 0; i < top.length; i++) ...[
              _Tap(
                radius: 14,
                onTap: () => _showMember(context, top[i].id),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: Text(
                          '${i + 1}',
                          style: _mono(11.5, c: i < 3 ? _redHi : Colors.white.withValues(alpha: 0.38), w: FontWeight.w700),
                        ),
                      ),
                      _Avatar(top[i].name, tier: top[i].tier, size: 36),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(top[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(13, c: Colors.white, w: FontWeight.w600)),
                            Text(top[i].tier, style: _pj(10.5, c: _tierColor(top[i].tier), w: FontWeight.w500)),
                          ],
                        ),
                      ),
                      Text(Fmt.number(top[i].points), style: _mono(13.5, c: _gold, w: FontWeight.w600)),
                      const SizedBox(width: 4),
                      Text('pts', style: _pj(10, c: Colors.white.withValues(alpha: 0.48))),
                    ],
                  ),
                ),
              ),
              if (i < top.length - 1) Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
            ],
        ],
      ),
    );

    final recent = log.take(6).toList();
    final recentCard = _Glass(
      radius: 26,
      delay: const Duration(milliseconds: 480),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.activity, size: 17, color: _redHi),
              const SizedBox(width: 9),
              const _SectionTitle('Recent Activity'),
              const Spacer(),
              _MiniLink('See all', () => onTab('activity')),
            ],
          ),
          const SizedBox(height: 14),
          if (recent.isEmpty)
            const _MiniEmpty(icon: LucideIcons.clock, title: 'No activity yet', text: 'Point adjustments and redemptions are logged here.')
          else
            for (var i = 0; i < recent.length; i++) ...[
              _LogRow(recent[i]),
              if (i < recent.length - 1) Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
            ],
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 980;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pendingClaims > 0) ...[
              _ClaimsBanner(count: pendingClaims, onTap: () => onTab('claims')),
              const SizedBox(height: 16),
            ],
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 56, child: primaryStage),
                  const SizedBox(width: 16),
                  Expanded(flex: 44, child: telemetryRail),
                ],
              )
            else ...[
              primaryStage,
              const SizedBox(height: 16),
              telemetryRail,
            ],
            const SizedBox(height: 16),
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: topCard),
                  const SizedBox(width: 16),
                  Expanded(flex: 6, child: recentCard),
                ],
              )
            else ...[
              topCard,
              const SizedBox(height: 16),
              recentCard,
            ],
          ],
        );
      },
    );
  }
}

class _StageMetric extends StatelessWidget {
  const _StageMetric({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: _pj(9.5, c: Colors.white.withValues(alpha: 0.5), ls: 1)),
          const SizedBox(height: 3),
          Text(value, style: _mono(16, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _ThreeMonthPulse extends StatelessWidget {
  const _ThreeMonthPulse({required this.values, required this.labels});
  final List<int> values;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    final maxAbs = math.max(1, values.map((e) => e.abs()).fold<int>(0, math.max));
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.24),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('3-MONTH NET POINT FLOW', style: _pj(9.5, c: Colors.white.withValues(alpha: 0.52), ls: 1.1, w: FontWeight.w600)),
              const Spacer(),
              Text('Live ledger', style: _mono(9.5, c: _redHi)),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (var i = 0; i < values.length; i++) ...[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(labels[i], style: _pj(10.5, c: Colors.white.withValues(alpha: 0.65), w: FontWeight.w600)),
                          const Spacer(),
                          Text(
                            _signed(values[i]),
                            style: _mono(10.5, c: values[i] >= 0 ? _up : _down, w: FontWeight.w600),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      _ProgressBar(
                        value: values[i].abs() / maxAbs,
                        color: values[i] >= 0 ? _redHi : _down,
                      ),
                    ],
                  ),
                ),
                if (i < values.length - 1) const SizedBox(width: 12),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniTelemetry extends StatelessWidget {
  const _MiniTelemetry({
    required this.icon,
    required this.label,
    required this.value,
    required this.fmt,
    required this.hint,
    required this.accent,
    required this.delay,
  });
  final IconData icon;
  final String label;
  final double value;
  final String Function(double) fmt;
  final String hint;
  final Color accent;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 20,
      delay: delay,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 17, color: accent),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(9, c: Colors.white.withValues(alpha: 0.5), ls: 1)),
                const SizedBox(height: 2),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: value),
                  duration: const Duration(milliseconds: 950),
                  curve: _ease,
                  builder: (_, v, __) => Text(fmt(v), maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(19, c: Colors.white, w: FontWeight.w700, ls: -0.4)),
                ),
                Text(hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(10, c: Colors.white.withValues(alpha: 0.45))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TierRingPainter extends CustomPainter {
  const _TierRingPainter({required this.fractions, required this.colors, required this.progress});
  final List<double> fractions;
  final List<Color> colors;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - 12) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 7
        ..color = Colors.white.withValues(alpha: 0.08),
    );

    var start = -math.pi / 2;
    for (var i = 0; i < fractions.length; i++) {
      final sweep = 2 * math.pi * fractions[i] * progress;
      if (sweep > 0.01) {
        final c = colors[i];
        canvas.drawArc(
          rect,
          start,
          math.max(0.0, sweep - 0.04),
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 7
            ..strokeCap = StrokeCap.round
            ..color = c,
        );
      }
      start += 2 * math.pi * fractions[i] * progress;
    }
  }

  @override
  bool shouldRepaint(covariant _TierRingPainter o) =>
      o.progress != progress || o.fractions != fractions || o.colors != colors;
}

class _TierBreakdownGlass extends StatelessWidget {
  const _TierBreakdownGlass({required this.members, required this.counts, required this.delay});
  final List<AppLoyaltyMember> members;
  final Map<String, int> counts;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final ordered = AppLoyaltyConfig.tierNames.reversed.toList();
    final total = math.max(1, members.length);
    final fracs = [for (final t in ordered) (counts[t] ?? 0) / total];
    final cols = [for (final t in ordered) _tierColor(t)];

    return _Glass(
      radius: 24,
      delay: delay,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle('Tier Distribution'),
          const SizedBox(height: 14),
          Row(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: 1),
                duration: const Duration(milliseconds: 1400),
                curve: _ease,
                builder: (_, p, __) => SizedBox(
                  width: 82,
                  height: 82,
                  child: CustomPaint(
                    painter: _TierRingPainter(fractions: fracs, colors: cols, progress: p),
                    child: Center(
                      child: Text('${members.length}', style: _mono(16, c: Colors.white, w: FontWeight.w700)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  children: [
                    for (final t in ordered)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Container(width: 8, height: 8, decoration: BoxDecoration(color: _tierColor(t), shape: BoxShape.circle)),
                            const SizedBox(width: 8),
                            Expanded(child: Text(t, style: _pj(12, c: Colors.white.withValues(alpha: 0.85)))),
                            Text(
                              members.isEmpty ? '0%' : '${((counts[t] ?? 0) * 100 / members.length).round()}%',
                              style: _mono(10, c: Colors.white.withValues(alpha: 0.48)),
                            ),
                            const SizedBox(width: 10),
                            Text('${counts[t] ?? 0}', style: _mono(12, w: FontWeight.w600)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LogRow extends StatelessWidget {
  const _LogRow(this.l, {this.showName = true});
  final AppLoyaltyLog l;
  final bool showName;

  @override
  Widget build(BuildContext context) {
    final st = _logSt(l);
    final pos = l.delta >= 0;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: st.color.withValues(alpha: 0.14), shape: BoxShape.circle),
            child: Icon(st.icon, size: 15, color: st.color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  showName && l.customerName.isNotEmpty ? l.customerName : st.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _pj(12.5, c: Colors.white, w: FontWeight.w600),
                ),
                Text(
                  [
                    if (showName) st.label,
                    if (l.reason.isNotEmpty) l.reason,
                    if (l.at > 0) Fmt.ago(_ms(l.at)),
                  ].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _pj(10.5, c: Colors.white.withValues(alpha: 0.48)),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(_signed(l.delta), style: _mono(13, c: pos ? _up : _down, w: FontWeight.w600)),
              Text('bal ${Fmt.number(l.balanceAfter)}', style: _mono(9.5, c: Colors.white.withValues(alpha: 0.42))),
            ],
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Members ─────────────────────────
class _MembersTab extends ConsumerStatefulWidget {
  const _MembersTab();

  @override
  ConsumerState<_MembersTab> createState() => _MembersTabState();
}

class _MembersTabState extends ConsumerState<_MembersTab> {
  String _query = '';
  String _tier = 'All';
  String _sort = 'points';
  int _limit = 40;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(loyaltyMembersProvider).asData?.value ?? const <AppLoyaltyMember>[];
    final cfg = ref.watch(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();
    final q = _query.trim().toLowerCase();

    final filtered = all.where((m) {
      if (m.archived) return false;
      if (_tier != 'All' && m.tier != _tier) return false;
      if (q.isEmpty) return true;
      return m.name.toLowerCase().contains(q) || m.phone.contains(q);
    }).toList()
      ..sort((a, b) {
        switch (_sort) {
          case 'spend':
            return b.totalSpend.compareTo(a.totalSpend);
          case 'recent':
            return b.lastVisit.compareTo(a.lastVisit);
          case 'name':
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          default:
            return b.points.compareTo(a.points);
        }
      });
    final shown = filtered.take(_limit).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Glass(
          radius: 22,
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _Segmented(
                    items: const ['points', 'spend', 'recent', 'name'],
                    labels: const {'points': 'Points', 'spend': 'Spend', 'recent': 'Last visit', 'name': 'Name'},
                    value: _sort,
                    itemWidth: 100,
                    onChanged: (v) => setState(() => _sort = v),
                  ),
                  SearchField(
                    width: 260,
                    hint: 'Search name or phone',
                    onChanged: (v) => setState(() {
                      _query = v;
                      _limit = 40;
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _PickChip(label: 'All tiers · ${all.length}', selected: _tier == 'All', onTap: () => setState(() => _tier = 'All')),
                  for (final t in AppLoyaltyConfig.tierNames)
                    _PickChip(
                      label: '$t · ${all.where((m) => m.tier == t).length}',
                      selected: _tier == t,
                      color: _tierColor(t),
                      onTap: () => setState(() {
                        _tier = t;
                        _limit = 40;
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: _ease,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, if (current != null) current],
          ),
          transitionBuilder: (c, a) => FadeTransition(
            opacity: a,
            child: SlideTransition(position: Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero).animate(a), child: c),
          ),
          child: KeyedSubtree(
            key: ValueKey('$_tier|$q|$_sort'),
            child: shown.isEmpty
                ? _Empty(
              icon: LucideIcons.users,
              title: all.isEmpty ? 'No members yet' : 'Nobody matches',
              text: all.isEmpty ? 'Customers connected to your center appear here automatically.' : 'Try another tier or search term.',
            )
                : _Group(
              inset: 64,
              children: [
                for (var i = 0; i < shown.length; i++)
                  _FadeSlide(
                    delay: Duration(milliseconds: math.min(i * 22, 220)),
                    dy: 8,
                    child: _MemberRow(m: shown[i], cfg: cfg, rank: _sort == 'points' ? i + 1 : null),
                  ),
              ],
            ),
          ),
        ),
        if (filtered.length > shown.length) ...[
          const SizedBox(height: 14),
          Center(
            child: _ActionPill(
              label: 'Show more (${filtered.length - shown.length})',
              icon: LucideIcons.chevronDown,
              onTap: () => setState(() => _limit += 40),
            ),
          ),
        ],
      ],
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.m, required this.cfg, this.rank});
  final AppLoyaltyMember m;
  final AppLoyaltyConfig cfg;
  final int? rank;

  @override
  Widget build(BuildContext context) {
    final next = cfg.nextTier(m.tier);
    double progress = 1;
    String hint = 'Top tier';
    if (next != null) {
      final lo = cfg.thresholdOf(m.tier);
      final hi = cfg.thresholdOf(next);
      progress = hi > lo ? ((m.totalSpend - lo) / (hi - lo)).clamp(0.0, 1.0) : 1.0;
      hint = '${Fmt.compact(math.max(0.0, hi - m.totalSpend))} EGP to $next';
    }
    final color = _tierColor(next ?? m.tier);

    return _Tap(
      radius: 0,
      onTap: () => _showMember(context, m.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= 720;
            final nameCol = Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(13, c: Colors.white, w: FontWeight.w600)),
                  Text(
                    wide ? (m.phone.isEmpty ? '—' : m.phone) : m.tier,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: wide ? _mono(10.5, c: Colors.white.withValues(alpha: 0.48)) : _pj(10.5, c: _tierColor(m.tier)),
                  ),
                ],
              ),
            );
            final pts = SizedBox(
              width: 92,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(Fmt.number(m.points), style: _mono(13.5, c: _gold, w: FontWeight.w600)),
                  Text('points', style: _pj(9.5, c: Colors.white.withValues(alpha: 0.48))),
                ],
              ),
            );
            return Row(
              children: [
                if (rank != null && wide)
                  SizedBox(
                    width: 26,
                    child: Text(
                      '$rank'.padLeft(2, '0'),
                      style: _mono(10.5, c: rank! <= 3 ? _redHi : Colors.white.withValues(alpha: 0.35)),
                    ),
                  ),
                _Avatar(m.name, tier: m.tier, size: 38),
                const SizedBox(width: 12),
                nameCol,
                if (wide) ...[
                  SizedBox(width: 98, child: Align(alignment: AlignmentDirectional.centerStart, child: _TierBadge(m.tier))),
                  Expanded(
                    flex: 3,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.only(end: 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _ProgressBar(value: progress, color: color),
                          const SizedBox(height: 5),
                          Text(hint, style: _pj(9.5, c: Colors.white.withValues(alpha: 0.48))),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(width: 78, child: Text(Fmt.compact(m.totalSpend), textAlign: TextAlign.end, style: _mono(11, c: Colors.white.withValues(alpha: 0.72)))),
                  const SizedBox(width: 10),
                ],
                pts,
                const SizedBox(width: 8),
                _IconAction(
                  icon: LucideIcons.plus,
                  tooltip: tr('Adjust points'),
                  color: _redHi,
                  onTap: () => showAdjust(context, memberId: m.id),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ───────────────────────── Rewards ─────────────────────────
class _RewardsTab extends ConsumerWidget {
  const _RewardsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rewards = ref.watch(loyaltyRewardsProvider).asData?.value ?? const <AppLoyaltyReward>[];
    final members = ref.watch(loyaltyMembersProvider).asData?.value ?? const <AppLoyaltyMember>[];
    final cfg = ref.watch(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();
    final actions = ref.read(loyaltyActionsProvider);

    int claimed(AppLoyaltyReward r) => members.fold<int>(
      0,
          (a, m) => a + m.claims.where((c) => c.rewardId == r.id || (c.rewardId.isEmpty && c.title == r.title)).length,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              '${rewards.length} reward${rewards.length == 1 ? '' : 's'} · ${rewards.where((r) => r.active).length} active',
              style: _pj(12, c: Colors.white.withValues(alpha: 0.56)),
            ),
            const Spacer(),
            _ActionPill(label: 'New reward', icon: LucideIcons.plus, primary: true, height: 38, onTap: () => _showReward(context)),
          ],
        ),
        const SizedBox(height: 14),
        if (rewards.isEmpty)
          _Empty(
            icon: LucideIcons.gift,
            title: 'No rewards yet',
            text: 'Create the perks customers can redeem their points for, or start from a few suggestions.',
            action: _ActionPill(
              label: 'Add suggested rewards',
              icon: LucideIcons.gift,
              primary: true,
              onTap: () => _try(context, actions.seedDefaultRewards, title: 'Rewards added', message: 'Edit or remove them any time.'),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, c) {
              final cols = c.maxWidth >= 1100 ? 3 : (c.maxWidth >= 700 ? 2 : 1);
              final w = (c.maxWidth - 14 * (cols - 1)) / cols;
              return Wrap(
                spacing: 14,
                runSpacing: 14,
                children: [
                  for (var i = 0; i < rewards.length; i++)
                    SizedBox(
                      width: w,
                      child: _RewardCard(
                        r: rewards[i],
                        cfg: cfg,
                        claimed: claimed(rewards[i]),
                        actions: actions,
                        delay: Duration(milliseconds: math.min(i * 55, 360)),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _RewardCard extends StatelessWidget {
  const _RewardCard({
    required this.r,
    required this.cfg,
    required this.claimed,
    required this.actions,
    required this.delay,
  });
  final AppLoyaltyReward r;
  final AppLoyaltyConfig cfg;
  final int claimed;
  final LoyaltyActions actions;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 22,
      delay: delay,
      active: r.active,
      onTap: () => _showReward(context, r),
      child: Stack(
        children: [
          if (r.active) PositionedDirectional(top: -40, end: -30, child: _BreathingGlow(color: _redHi, size: 150)),
          Opacity(
            opacity: r.active ? 1 : 0.56,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(13),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [_redHi.withValues(alpha: 0.34), _red.withValues(alpha: 0.10)],
                          ),
                        ),
                        child: const Icon(LucideIcons.gift, size: 18, color: Colors.white),
                      ),
                      const Spacer(),
                      _Switch(
                        value: r.active,
                        color: _up,
                        onChanged: () => _try(context, () => actions.setRewardActive(r.id, !r.active)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(16, c: Colors.white, w: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(
                    r.description.isEmpty ? 'No description' : r.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _pj(11.5, c: Colors.white.withValues(alpha: 0.55), h: 1.4),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(Fmt.number(r.cost), style: _mono(18, c: _gold, w: FontWeight.w700)),
                      const SizedBox(width: 5),
                      Text('pts', style: _pj(11, c: Colors.white.withValues(alpha: 0.52))),
                      const Spacer(),
                      _Badge(label: '$claimed claimed', color: _violet, icon: LucideIcons.checkCircle2),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('≈ ${Fmt.egp(cfg.valueOf(r.cost))} of value', style: _mono(10.5, c: Colors.white.withValues(alpha: 0.44))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Activity ─────────────────────────
class _ActivityTab extends ConsumerStatefulWidget {
  const _ActivityTab();

  @override
  ConsumerState<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends ConsumerState<_ActivityTab> {
  String _f = 'all';
  String _q = '';
  int _limit = 40;

  @override
  Widget build(BuildContext context) {
    final log = ref.watch(loyaltyLogProvider).asData?.value ?? const <AppLoyaltyLog>[];
    final q = _q.trim().toLowerCase();
    final filtered = log.where((l) {
      if (_f == 'added' && l.delta <= 0) return false;
      if (_f == 'deducted' && !(l.delta < 0 && l.type != 'redeem')) return false;
      if (_f == 'redeemed' && l.type != 'redeem') return false;
      if (q.isEmpty) return true;
      return l.customerName.toLowerCase().contains(q) || l.reason.toLowerCase().contains(q);
    }).take(_limit).toList();

    final groups = <MapEntry<String, List<AppLoyaltyLog>>>[];
    for (final l in filtered) {
      final label = l.at > 0 ? _dayLabelOf(_ms(l.at)) : 'Earlier';
      if (groups.isEmpty || groups.last.key != label) groups.add(MapEntry(label, <AppLoyaltyLog>[]));
      groups.last.value.add(l);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Glass(
          radius: 22,
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Segmented(
                items: const ['all', 'added', 'deducted', 'redeemed'],
                labels: const {'all': 'All', 'added': 'Added', 'deducted': 'Deducted', 'redeemed': 'Redeemed'},
                value: _f,
                itemWidth: 100,
                onChanged: (v) => setState(() {
                  _f = v;
                  _limit = 40;
                }),
              ),
              SearchField(width: 260, hint: 'Search customer or reason', onChanged: (v) => setState(() => _q = v)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: _ease,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.topCenter,
            children: [...previous, if (current != null) current],
          ),
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
          child: KeyedSubtree(
            key: ValueKey('$_f|$q'),
            child: groups.isEmpty
                ? const _Empty(icon: LucideIcons.clock, title: 'No activity', text: 'Adjustments, campaigns and redemptions will be listed here.')
                : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final g in groups) ...[
                  Padding(padding: const EdgeInsetsDirectional.only(start: 4, bottom: 8, top: 4), child: _SectionTitle(g.key)),
                  _Group(children: [for (final l in g.value) _LogRow(l)], inset: 54),
                  const SizedBox(height: 14),
                ],
              ],
            ),
          ),
        ),
        if (log.length > filtered.length && filtered.length >= _limit)
          Center(child: _ActionPill(label: 'Show more', icon: LucideIcons.chevronDown, onTap: () => setState(() => _limit += 40))),
      ],
    );
  }
}

// ───────────────────────── Program (Settings & Rules) ─────────────────────────
class _ProgramTab extends ConsumerStatefulWidget {
  const _ProgramTab();

  @override
  ConsumerState<_ProgramTab> createState() => _ProgramTabState();
}

class _ProgramTabState extends ConsumerState<_ProgramTab> {
  late bool _enabled;
  late int _earn;
  late int _redeem;
  final _silverC = TextEditingController();
  final _goldC = TextEditingController();
  final _platC = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    final c = ref.read(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();
    _enabled = c.enabled;
    _earn = math.max(1, c.earnRate.round());
    _redeem = math.max(1, c.redeemRate);
    _silverC.text = _num(c.silverAt);
    _goldC.text = _num(c.goldAt);
    _platC.text = _num(c.platinumAt);
  }

  @override
  void dispose() {
    _silverC.dispose();
    _goldC.dispose();
    _platC.dispose();
    super.dispose();
  }

  AppLoyaltyConfig get _draft => AppLoyaltyConfig(
    enabled: _enabled,
    earnRate: _earn.toDouble(),
    redeemRate: _redeem,
    silverAt: _parseD(_silverC.text),
    goldAt: _parseD(_goldC.text),
    platinumAt: _parseD(_platC.text),
  );

  bool _dirty(AppLoyaltyConfig c) {
    final d = _draft;
    return d.enabled != c.enabled ||
        d.earnRate != c.earnRate ||
        d.redeemRate != c.redeemRate ||
        d.silverAt != c.silverAt ||
        d.goldAt != c.goldAt ||
        d.platinumAt != c.platinumAt;
  }

  void _discard(AppLoyaltyConfig c) {
    setState(() {
      _enabled = c.enabled;
      _earn = math.max(1, c.earnRate.round());
      _redeem = math.max(1, c.redeemRate);
      _silverC.text = _num(c.silverAt);
      _goldC.text = _num(c.goldAt);
      _platC.text = _num(c.platinumAt);
      _error = null;
    });
  }

  Future<void> _save() async {
    final d = _draft;
    if (d.silverAt < 0 || d.goldAt <= d.silverAt || d.platinumAt <= d.goldAt) {
      setState(() => _error = 'Tier thresholds must increase: Silver < Gold < Platinum.');
      return;
    }
    setState(() => _error = null);
    await _try(context, () => ref.read(loyaltyActionsProvider).setConfig(d), title: 'Program saved', message: 'New rules apply to future activity.');
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();
    final members = ref.watch(loyaltyMembersProvider).asData?.value ?? const <AppLoyaltyMember>[];
    final rules = ref.watch(loyaltyRulesLiveProvider).asData?.value ?? const <AppLoyaltyRule>[];
    final actions = ref.read(loyaltyActionsProvider);
    final dirty = _dirty(cfg);
    final draft = _draft;
    final outOfSync = members.where((m) => tierNeedsRecalc(m, cfg)).length;
    final preview = {for (final t in AppLoyaltyConfig.tierNames) t: members.where((m) => draft.tierFor(m.totalSpend) == t).length};

    final leftCol = Column(
      children: [
        _SwitchRow(
          icon: LucideIcons.gift,
          title: 'Loyalty program',
          subtitle: _enabled ? 'Customers earn and redeem points' : 'Paused — balances are kept but frozen',
          color: _up,
          value: _enabled,
          onChanged: (v) => setState(() => _enabled = v),
        ),
        const SizedBox(height: 14),
        _Glass(
          radius: 24,
          delay: const Duration(milliseconds: 80),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _SectionTitle('Earning & Redemption'),
              const SizedBox(height: 14),
              _SettingRow(
                title: 'Earn rate',
                subtitle: '1 point for every',
                child: _Stepper(value: _earn, suffix: 'EGP', max: 100000, onChanged: (v) => setState(() => _earn = v)),
              ),
              const SizedBox(height: 12),
              _SettingRow(
                title: 'Redemption value',
                subtitle: 'Points that equal 1 EGP',
                child: _Stepper(value: _redeem, suffix: 'pts', max: 100000, onChanged: (v) => setState(() => _redeem = v)),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _red.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _redHi.withValues(alpha: 0.28)),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.star, size: 15, color: _gold),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'A 1,000 EGP invoice earns ${Fmt.number(draft.pointsFor(1000))} pts · 1,000 pts redeem for ${Fmt.egp(draft.valueOf(1000))}.',
                        style: _pj(11.5, c: Colors.white.withValues(alpha: 0.85), h: 1.4),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final rightCol = Column(
      children: [
        _Glass(
          radius: 24,
          delay: const Duration(milliseconds: 140),
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _SectionTitle('Tier Thresholds · Lifetime Spend'),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final e in [('Silver', _silverC), ('Gold', _goldC), ('Platinum', _platC)]) ...[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Label(e.$1),
                          _Field(
                            controller: e.$2,
                            hint: '0',
                            prefix: 'EGP ',
                            keyboard: const TextInputType.numberWithOptions(decimal: true),
                            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                            onChanged: (_) => setState(() => _error = null),
                          ),
                        ],
                      ),
                    ),
                    if (e.$1 != 'Platinum') const SizedBox(width: 10),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final t in AppLoyaltyConfig.tierNames) _Badge(label: '$t · ${preview[t]}', color: _tierColor(t), icon: LucideIcons.star)],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      dirty
                          ? 'Save your changes before recalculating member tiers.'
                          : (outOfSync == 0 ? 'Every member is on the right tier.' : '$outOfSync member${outOfSync == 1 ? ' is' : 's are'} on a different tier than their spend suggests.'),
                      style: _pj(11.5, c: Colors.white.withValues(alpha: 0.56), h: 1.4),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _ActionPill(
                    label: 'Recalculate tiers',
                    icon: LucideIcons.rotateCcw,
                    height: 36,
                    onTap: (dirty || outOfSync == 0)
                        ? () {}
                        : () async {
                      try {
                        final n = await actions.recalcTiers(members, cfg);
                        if (!context.mounted) return;
                        Toast.show(context, title: 'Tiers updated', message: '$n member${n == 1 ? '' : 's'} moved.');
                      } catch (e) {
                        if (!context.mounted) return;
                        Toast.show(context, title: 'Could not update', message: '$e', tone: StatusTone.warning);
                      }
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );

    final rulesSection = _Glass(
      radius: 24,
      delay: const Duration(milliseconds: 200),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const _SectionTitle('Quick-Award Rules'),
              const Spacer(),
              _MiniLink('Add rule', () => _showRule(context), icon: LucideIcons.plus),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Shortcuts that pre-fill the Adjust points drawer with a reason and amount.',
            style: _pj(11, c: Colors.white.withValues(alpha: 0.52)),
          ),
          const SizedBox(height: 12),
          if (rules.isEmpty)
            _Empty(
              icon: LucideIcons.star,
              title: 'No rules yet',
              text: 'Rules make awarding points one tap, like a welcome bonus or a referral.',
              action: _ActionPill(
                label: 'Add suggested rules',
                icon: LucideIcons.plus,
                primary: true,
                onTap: () => _try(context, actions.seedDefaultRules, title: 'Rules added', message: 'Edit values any time.'),
              ),
            )
          else
            for (var i = 0; i < rules.length; i++) ...[
              _Tap(
                radius: 14,
                onTap: () => _showRule(context, rules[i]),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
                  child: Row(
                    children: [
                      Expanded(
                        child: Opacity(
                          opacity: rules[i].enabled ? 1 : 0.5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(rules[i].label, style: _pj(13, c: Colors.white, w: FontWeight.w600)),
                              if (rules[i].description.isNotEmpty)
                                Text(rules[i].description, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.48))),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(color: _gold.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                        child: Text('+${Fmt.number(rules[i].points)}', style: _mono(11, c: _gold, w: FontWeight.w600)),
                      ),
                      const SizedBox(width: 12),
                      _Switch(
                        value: rules[i].enabled,
                        color: _up,
                        onChanged: () => _try(context, () => actions.setRuleEnabled(rules[i].id, !rules[i].enabled)),
                      ),
                    ],
                  ),
                ),
              ),
              if (i < rules.length - 1) Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
            ],
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 900;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (wide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: leftCol),
                  const SizedBox(width: 14),
                  Expanded(child: rightCol),
                ],
              )
            else ...[
              leftCol,
              const SizedBox(height: 14),
              rightCol,
            ],
            const SizedBox(height: 14),
            rulesSection,
            const SizedBox(height: 14),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: !dirty && _error == null
                  ? const SizedBox(width: double.infinity)
                  : Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: _red.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: _redHi.withValues(alpha: 0.45)),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.alertTriangle, size: 15, color: _gold),
                        const SizedBox(width: 9),
                        Text(
                          _error ?? 'You have unsaved changes',
                          style: _pj(12, c: _error == null ? Colors.white : _down, w: FontWeight.w600),
                        ),
                      ],
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ActionPill(label: 'Discard', height: 36, onTap: () => _discard(cfg)),
                        const SizedBox(width: 8),
                        _ActionPill(label: 'Save changes', icon: LucideIcons.check, primary: true, height: 36, onTap: _save),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.title, required this.subtitle, required this.child});
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: _pj(13, c: Colors.white, w: FontWeight.w600)),
              Text(subtitle, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.48))),
            ],
          ),
        ),
        child,
      ],
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onChanged, this.suffix, this.min = 1, this.max = 100000});
  final int value;
  final ValueChanged<int> onChanged;
  final String? suffix;
  final int min;
  final int max;

  @override
  Widget build(BuildContext context) {
    Widget btn(IconData icon, VoidCallback? onTap) => _Tap(
      radius: 10,
      onTap: onTap,
      child: SizedBox(
        width: 34,
        height: 34,
        child: Icon(icon, size: 15, color: onTap == null ? Colors.white.withValues(alpha: 0.25) : Colors.white),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(LucideIcons.minus, value > min ? () => onChanged(value - 1) : null),
          SizedBox(
            width: 78,
            child: Center(
              child: AnimatedSwitcher(
                duration: _fast,
                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                child: Text('$value${suffix == null ? '' : ' $suffix'}', key: ValueKey(value), style: _mono(12.5, w: FontWeight.w600)),
              ),
            ),
          ),
          btn(LucideIcons.plus, value < max ? () => onChanged(value + 1) : null),
        ],
      ),
    );
  }
}

// ───────────────────────── Member Drawer ─────────────────────────
class _MemberDrawer extends ConsumerStatefulWidget {
  const _MemberDrawer({required this.id});
  final String id;

  @override
  ConsumerState<_MemberDrawer> createState() => _MemberDrawerState();
}

class _MemberDrawerState extends ConsumerState<_MemberDrawer> {
  AppLoyaltyMember? _last;
  bool _redeemOpen = false;
  String? _armed;

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(loyaltyMembersProvider).asData?.value ?? const <AppLoyaltyMember>[];
    for (final e in list) {
      if (e.id == widget.id) {
        _last = e;
        break;
      }
    }
    final m = _last;
    if (m == null) return const SizedBox.shrink();

    final cfg = ref.watch(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();
    final rewards = (ref.watch(loyaltyRewardsProvider).asData?.value ?? const <AppLoyaltyReward>[]).where((r) => r.active).toList();
    final log = (ref.watch(loyaltyLogProvider).asData?.value ?? const <AppLoyaltyLog>[]).where((l) => l.customerId == m.id).take(15).toList();
    final actions = ref.read(loyaltyActionsProvider);
    final color = _tierColor(m.tier);
    final next = cfg.nextTier(m.tier);
    double progress = 1;
    String hint = 'Top tier reached';
    if (next != null) {
      final lo = cfg.thresholdOf(m.tier);
      final hi = cfg.thresholdOf(next);
      progress = hi > lo ? ((m.totalSpend - lo) / (hi - lo)).clamp(0.0, 1.0) : 1.0;
      hint = '${Fmt.egp(math.max(0.0, hi - m.totalSpend))} more spend to reach $next';
    }

    final sections = <Widget>[
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.26), _red.withValues(alpha: 0.08)]),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('POINT BALANCE', style: _pj(10, c: Colors.white.withValues(alpha: 0.56), ls: 1.4, w: FontWeight.w600)),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _CountUp(value: m.points.toDouble(), format: (v) => Fmt.number(v.round()), style: _pj(36, c: Colors.white, w: FontWeight.w700, ls: -0.8)),
                const SizedBox(width: 8),
                Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('pts', style: _pj(12, c: Colors.white.withValues(alpha: 0.55)))),
              ],
            ),
            Text('≈ ${Fmt.egp(cfg.valueOf(m.points))} · ${Fmt.number(m.lifetimePoints)} earned all-time', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.55))),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: _ActionPill(label: 'Adjust', icon: LucideIcons.plus, primary: true, height: 38, onTap: () => showAdjust(context, memberId: m.id))),
                const SizedBox(width: 8),
                Expanded(
                  child: _ActionPill(
                    label: _redeemOpen ? 'Hide rewards' : 'Redeem',
                    icon: LucideIcons.gift,
                    height: 38,
                    onTap: () => setState(() {
                      _redeemOpen = !_redeemOpen;
                      _armed = null;
                    }),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      AnimatedSize(
        duration: _med,
        curve: _ease,
        alignment: Alignment.topCenter,
        child: !_redeemOpen
            ? const SizedBox(width: double.infinity)
            : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionTitle('Redeem a reward'),
            const SizedBox(height: 8),
            if (rewards.isEmpty)
              const _MiniEmpty(icon: LucideIcons.gift, title: 'No active rewards', text: 'Create rewards from the Rewards tab first.')
            else
              _Group(
                inset: 16,
                children: [
                  for (final r in rewards)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(13, c: Colors.white, w: FontWeight.w600)),
                                Text(
                                  m.points >= r.cost ? '${Fmt.number(r.cost)} pts' : 'Needs ${Fmt.number(r.cost - m.points)} more pts',
                                  style: _mono(10, c: m.points >= r.cost ? _gold : Colors.white.withValues(alpha: 0.4)),
                                ),
                              ],
                            ),
                          ),
                          _ActionPill(
                            label: _armed == r.id ? 'Confirm' : 'Redeem',
                            primary: _armed == r.id,
                            height: 34,
                            onTap: m.points < r.cost
                                ? () {}
                                : () async {
                              if (_armed != r.id) {
                                setState(() => _armed = r.id);
                                return;
                              }
                              setState(() => _armed = null);
                              await _try(context, () => actions.redeem(customerId: m.id, customerName: m.name, reward: r),
                                  title: 'Reward redeemed', message: '${m.name} · ${r.title}');
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
      _Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const _SectionTitle('Tier'),
                const Spacer(),
                _TierBadge(m.tier),
              ],
            ),
            const SizedBox(height: 14),
            _ProgressBar(value: progress, color: _tierColor(next ?? m.tier)),
            const SizedBox(height: 8),
            Text(hint, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.55))),
            const SizedBox(height: 14),
            const _Label('Set tier manually'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in AppLoyaltyConfig.tierNames)
                  _PickChip(
                    label: t,
                    selected: m.tier == t,
                    color: _tierColor(t),
                    onTap: () {
                      if (m.tier == t) return;
                      _try(context, () => actions.setMemberTier(m.id, t), title: 'Tier updated', message: '${m.name} · $t');
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
      _Card(
        child: Wrap(
          spacing: 16,
          runSpacing: 14,
          children: [
            _KV('Total spend', Fmt.egp(m.totalSpend), mono: true),
            _KV('Visits', '${m.visits}', mono: true),
            _KV('Member since', Fmt.date(m.joinedAt)),
            _KV('Last visit', Fmt.ago(m.lastVisit)),
          ],
        ),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionTitle('Rewards claimed · ${m.claims.length}'),
          const SizedBox(height: 8),
          m.claims.isEmpty
              ? const _MiniEmpty(icon: LucideIcons.gift, title: 'Nothing claimed yet', text: 'Redeemed rewards will show up here.')
              : _Group(
            inset: 56,
            children: [
              for (final c in m.claims.take(8))
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  child: Row(
                    children: [
                      Container(width: 32, height: 32, decoration: BoxDecoration(color: _violet.withValues(alpha: 0.15), shape: BoxShape.circle), child: const Icon(LucideIcons.gift, size: 14, color: _violet)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(12.5, c: Colors.white, w: FontWeight.w600)),
                            Text(
                              '${c.at > 0 ? Fmt.dateTime(_ms(c.at)) : c.status}${c.redemptionCode.isEmpty ? '' : ' · ${c.redemptionCode}'}',
                              style: _pj(10.5, c: Colors.white.withValues(alpha: 0.48)),
                            ),
                          ],
                        ),
                      ),
                      if (c.cost > 0) Text('−${Fmt.number(c.cost)}', style: _mono(11.5, c: _down)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle('Point history'),
          const SizedBox(height: 8),
          log.isEmpty
              ? const _MiniEmpty(icon: LucideIcons.clock, title: 'No movements yet', text: 'Adjustments and redemptions are listed here.')
              : _Group(inset: 56, children: [for (final l in log) _LogRow(l, showName: false)]),
        ],
      ),
    ];

    return _DrawerShell(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
            child: Row(
              children: [
                _Avatar(m.name, tier: m.tier, size: 48),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(19, c: Colors.white, w: FontWeight.w700)),
                      Text(m.phone.isEmpty ? 'No phone on file' : m.phone, style: _mono(11, c: Colors.white.withValues(alpha: 0.5))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
          ),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < sections.length; i++) ...[
                    _FadeSlide(delay: Duration(milliseconds: 40 * i), dy: 10, child: sections[i]),
                    if (i != sections.length - 1) const SizedBox(height: 14),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Adjust Drawer ─────────────────────────
class _AdjustDrawer extends ConsumerStatefulWidget {
  const _AdjustDrawer({this.memberId});
  final String? memberId;

  @override
  ConsumerState<_AdjustDrawer> createState() => _AdjustDrawerState();
}

class _AdjustDrawerState extends ConsumerState<_AdjustDrawer> {
  final _q = TextEditingController();
  final _amount = TextEditingController(text: '100');
  final _reason = TextEditingController();
  String _mode = 'single';
  String _kind = 'add';
  String? _memberId;
  String? _ruleId;
  String _audience = 'all';
  bool _armed = false;
  String? _error;

  static const _generic = ['Goodwill', 'Correction', 'Promotion', 'Compensation', 'Referral'];

  @override
  void initState() {
    super.initState();
    _memberId = widget.memberId;
  }

  @override
  void dispose() {
    _q.dispose();
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  int get _amt => int.tryParse(_amount.text.replaceAll(RegExp(r'\D'), '')) ?? 0;

  void _touch([VoidCallback? f]) => setState(() {
    f?.call();
    _armed = false;
    _error = null;
  });

  List<AppLoyaltyMember> _targets(List<AppLoyaltyMember> all) {
    switch (_audience) {
      case 'all':
        return all;
      case 'inactive':
        final cut = DateTime.now().subtract(const Duration(days: 60));
        return all.where((m) => m.lastVisit.isBefore(cut)).toList();
      default:
        return all.where((m) => m.tier == _audience).toList();
    }
  }

  String get _defaultReason => _kind == 'set' ? 'Balance correction' : (_kind == 'deduct' ? 'Manual deduction' : 'Manual award');

  Future<void> _apply(List<AppLoyaltyMember> all, AppLoyaltyMember? sel) async {
    final amt = _amt;
    final actions = ref.read(loyaltyActionsProvider);
    final reason = _reason.text.trim().isEmpty ? _defaultReason : _reason.text.trim();

    if (_mode == 'single') {
      if (sel == null) {
        setState(() => _error = 'Choose a customer first.');
        return;
      }
      if (_kind != 'set' && amt <= 0) {
        setState(() => _error = 'Enter a number of points greater than zero.');
        return;
      }
      if ((_kind == 'deduct' || _kind == 'set') && !_armed) {
        setState(() => _armed = true);
        return;
      }
      try {
        final bal = await actions.adjust(
          customerId: sel.id,
          customerName: sel.name,
          delta: _kind == 'deduct' ? -amt : amt,
          reason: reason,
          type: (_kind == 'add' && _ruleId != null) ? 'bonus' : 'adjust',
          absolute: _kind == 'set',
        );
        if (!mounted) return;
        Toast.show(context, title: 'Points updated', message: '${sel.name} · new balance ${Fmt.number(bal)}');
        Navigator.of(context).pop();
      } catch (e) {
        if (mounted) setState(() => _error = 'Could not save: $e');
      }
    } else {
      final targets = _targets(all);
      if (targets.isEmpty) {
        setState(() => _error = 'No members in this audience.');
        return;
      }
      if (amt <= 0) {
        setState(() => _error = 'Enter a number of points greater than zero.');
        return;
      }
      if (!_armed) {
        setState(() => _armed = true);
        return;
      }
      try {
        final n = await actions.bulkAdjust(targets, delta: _kind == 'deduct' ? -amt : amt, reason: reason, type: 'campaign');
        if (!mounted) return;
        Toast.show(context, title: 'Campaign applied', message: '${_kind == 'deduct' ? '−' : '+'}${Fmt.number(amt)} pts for $n member${n == 1 ? '' : 's'}');
        Navigator.of(context).pop();
      } catch (e) {
        if (mounted) setState(() => _error = 'Could not save: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = ref.watch(loyaltyMembersProvider).asData?.value ?? const <AppLoyaltyMember>[];
    final all = [for (final m in members) if (!m.archived) m]; // seçici ve toplu işlem: yalnızca aktif müşteriler
    final cfg = ref.watch(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();
    final rules = (ref.watch(loyaltyRulesLiveProvider).asData?.value ?? const <AppLoyaltyRule>[]).where((r) => r.enabled).toList();

    AppLoyaltyMember? sel;
    for (final m in members) {
      if (m.id == _memberId) {
        sel = m;
        break;
      }
    }
    final bulk = _mode == 'bulk';
    final amt = _amt;
    final targets = bulk ? _targets(all) : const <AppLoyaltyMember>[];
    final kindColor = _kind == 'deduct' ? _down : (_kind == 'set' ? _gold : _up);

    final before = sel?.points ?? 0;
    final after = _kind == 'add' ? before + amt : (_kind == 'deduct' ? math.max(0, before - amt) : amt);
    final delta = after - before;

    String applyLabel;
    if (_armed) {
      applyLabel = bulk ? 'Confirm · ${targets.length} members' : (_kind == 'set' ? 'Confirm new balance' : 'Confirm deduction');
    } else {
      applyLabel = bulk ? 'Apply to ${targets.length} member${targets.length == 1 ? '' : 's'}' : (_kind == 'deduct' ? 'Deduct points' : (_kind == 'set' ? 'Set balance' : 'Add points'));
    }

    return _DrawerShell(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: _red.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(13)),
                  child: const Icon(LucideIcons.gift, size: 18, color: _redHi),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Adjust points', style: _pj(18, c: Colors.white, w: FontWeight.w700)),
                      Text(bulk ? 'Award or remove points for a whole group' : 'Add, deduct or set one customer’s balance', style: _pj(11, c: Colors.white.withValues(alpha: 0.52))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _Segmented(
                items: const ['single', 'bulk'],
                labels: const {'single': 'Single customer', 'bulk': 'Bulk award'},
                value: _mode,
                itemWidth: 150,
                onChanged: (v) => _touch(() {
                  _mode = v;
                  if (v == 'bulk' && _kind == 'set') _kind = 'add';
                }),
              ),
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 280),
              switchInCurve: _ease,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                fit: StackFit.expand,
                children: [...previous, if (current != null) current],
              ),
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween<Offset>(begin: const Offset(0.04, 0), end: Offset.zero).animate(a), child: c),
              ),
              child: KeyedSubtree(
                key: ValueKey(_mode),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (!bulk) ...[
                        const _Step(1, 'Customer'),
                        AnimatedSize(
                          duration: _med,
                          curve: _ease,
                          alignment: Alignment.topCenter,
                          child: AnimatedSwitcher(duration: _fast, child: _picker(all, sel)),
                        ),
                      ] else ...[
                        const _Step(1, 'Audience'),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final a in const ['all', 'Bronze', 'Silver', 'Gold', 'Platinum', 'inactive'])
                              _PickChip(
                                label: '${a == 'all' ? 'Everyone' : (a == 'inactive' ? 'Inactive 60d+' : a)} · ${(() {
                                  final prev = _audience;
                                  _audience = a;
                                  final n = _targets(all).length;
                                  _audience = prev;
                                  return n;
                                })()}',
                                selected: _audience == a,
                                color: AppLoyaltyConfig.tierNames.contains(a) ? _tierColor(a) : null,
                                onTap: () => _touch(() => _audience = a),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 20),
                      const _Step(2, 'Action'),
                      _Segmented(
                        items: bulk ? const ['add', 'deduct'] : const ['add', 'deduct', 'set'],
                        labels: const {'add': 'Add', 'deduct': 'Deduct', 'set': 'Set balance'},
                        value: _kind,
                        itemWidth: 110,
                        onChanged: (v) => _touch(() => _kind = v),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          _IconAction(icon: LucideIcons.minus, tooltip: '−50', color: Colors.white70, size: 46, onTap: () => _touch(() => _amount.text = '${math.max(0, _amt - 50)}')),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _Field(
                              controller: _amount,
                              hint: '0',
                              big: true,
                              keyboard: TextInputType.number,
                              formatters: [FilteringTextInputFormatter.digitsOnly],
                              onChanged: (_) => _touch(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _IconAction(icon: LucideIcons.plus, tooltip: '+50', color: kindColor, size: 46, onTap: () => _touch(() => _amount.text = '${_amt + 50}')),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final v in const [50, 100, 250, 500, 1000])
                            _PickChip(label: Fmt.number(v), selected: amt == v, color: kindColor, onTap: () => _touch(() => _amount.text = '$v')),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const _Step(3, 'Reason'),
                      if (rules.isNotEmpty && _kind == 'add') ...[
                        const _Label('Quick rules'),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final r in rules)
                              _PickChip(
                                label: '${r.label} · +${Fmt.number(r.points)}',
                                icon: LucideIcons.star,
                                selected: _ruleId == r.id,
                                color: _gold,
                                onTap: () => _touch(() {
                                  _ruleId = r.id;
                                  _amount.text = '${r.points}';
                                  _reason.text = r.label;
                                }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final g in _generic)
                            _PickChip(
                              label: g,
                              selected: _reason.text.trim() == g && _ruleId == null,
                              onTap: () => _touch(() {
                                _ruleId = null;
                                _reason.text = g;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _Field(controller: _reason, hint: 'Reason shown in the activity log', icon: LucideIcons.fileText, onChanged: (_) => _touch(() => _ruleId = null)),
                      const SizedBox(height: 20),
                      const _Step(4, 'Preview'),
                      AnimatedSwitcher(
                        duration: _fast,
                        child: bulk
                            ? _bulkPreview(targets, cfg, amt, kindColor)
                            : (sel == null ? _hint('Pick a customer to preview the new balance.') : _singlePreview(before, after, delta, cfg, kindColor)),
                      ),
                      AnimatedSize(
                        duration: _med,
                        curve: _ease,
                        alignment: Alignment.topCenter,
                        child: _error == null
                            ? const SizedBox(width: double.infinity)
                            : Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(LucideIcons.alertTriangle, size: 13, color: _down),
                              const SizedBox(width: 7),
                              Expanded(child: Text(_error!, style: _pj(11.5, c: _down))),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Row(
              children: [
                _ActionPill(label: 'Cancel', height: 38, onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                Expanded(
                  child: _ActionPill(
                    label: applyLabel,
                    icon: _armed ? LucideIcons.alertTriangle : LucideIcons.check,
                    primary: true,
                    height: 38,
                    onTap: () => _apply(all, sel),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _hint(String text) => Container(
    key: const ValueKey('hint'),
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.03),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
    ),
    child: Text(text, style: _pj(12, c: Colors.white.withValues(alpha: 0.52))),
  );

  Widget _singlePreview(int before, int after, int delta, AppLoyaltyConfig cfg, Color color) {
    return Container(
      key: const ValueKey('single'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('BEFORE', style: _pj(9, c: Colors.white.withValues(alpha: 0.5), ls: 1)),
                  const SizedBox(height: 4),
                  Text(Fmt.number(before), style: _mono(18, c: Colors.white70)),
                ],
              ),
              const Padding(padding: EdgeInsets.symmetric(horizontal: 14), child: Icon(LucideIcons.arrowRight, size: 16, color: Colors.white54)),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('AFTER', style: _pj(9, c: Colors.white.withValues(alpha: 0.5), ls: 1)),
                  const SizedBox(height: 4),
                  _CountUp(value: after.toDouble(), format: (v) => Fmt.number(v.round()), style: _mono(24, c: color, w: FontWeight.w700)),
                ],
              ),
              const Spacer(),
              _Badge(label: '${_signed(delta)} pts', color: delta < 0 ? _down : (delta == 0 ? Colors.white54 : _up), icon: delta < 0 ? LucideIcons.minus : LucideIcons.plus),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'New balance is worth ${Fmt.egp(cfg.valueOf(after))}${(_kind == 'deduct' && _amt > before) ? ' · balance floors at 0' : ''}',
            style: _pj(11.5, c: Colors.white.withValues(alpha: 0.55)),
          ),
        ],
      ),
    );
  }

  Widget _bulkPreview(List<AppLoyaltyMember> targets, AppLoyaltyConfig cfg, int amt, Color color) {
    final total = targets.length * amt;
    return Container(
      key: const ValueKey('bulk'),
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('MEMBERS', style: _pj(9, c: Colors.white.withValues(alpha: 0.5), ls: 1)),
                    const SizedBox(height: 4),
                    _CountUp(value: targets.length.toDouble(), format: (v) => Fmt.number(v.round()), style: _mono(22, c: color, w: FontWeight.w700)),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TOTAL POINTS', style: _pj(9, c: Colors.white.withValues(alpha: 0.5), ls: 1)),
                    const SizedBox(height: 4),
                    _CountUp(value: total.toDouble(), format: (v) => Fmt.number(v.round()), style: _mono(22, c: color, w: FontWeight.w700)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${_kind == 'deduct' ? 'Removes' : 'Adds'} ${Fmt.number(amt)} pts per member · ≈ ${Fmt.egp(cfg.valueOf(total))} ${_kind == 'deduct' ? 'less' : 'more'} liability',
            style: _pj(11.5, c: Colors.white.withValues(alpha: 0.55)),
          ),
        ],
      ),
    );
  }

  Widget _picker(List<AppLoyaltyMember> all, AppLoyaltyMember? sel) {
    if (sel != null) {
      return Container(
        key: const ValueKey('picked'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _tierColor(sel.tier).withValues(alpha: 0.45)),
        ),
        child: Row(
          children: [
            _Avatar(sel.name, tier: sel.tier, size: 38),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(sel.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(13, c: Colors.white, w: FontWeight.w600)),
                  Text('${sel.tier} · ${Fmt.number(sel.points)} pts', style: _pj(10.5, c: _tierColor(sel.tier))),
                ],
              ),
            ),
            _Tap(
              radius: 9,
              onTap: () => _touch(() => _memberId = null),
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('Change', style: _pj(12, c: _redHi, w: FontWeight.w600))),
            ),
          ],
        ),
      );
    }
    final q = _q.text.trim().toLowerCase();
    final sorted = [...all]..sort((a, b) => b.lastVisit.compareTo(a.lastVisit));
    final matches = (q.isEmpty ? sorted : sorted.where((m) => m.name.toLowerCase().contains(q) || m.phone.contains(q))).take(q.isEmpty ? 4 : 6).toList();
    return Column(
      key: const ValueKey('search'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Field(controller: _q, hint: 'Search customer by name or phone', icon: LucideIcons.search, onChanged: (_) => setState(() {})),
        const SizedBox(height: 6),
        if (matches.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text('No member found.', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.5))))
        else
          for (final m in matches)
            _Tap(
              radius: 12,
              onTap: () => _touch(() {
                _memberId = m.id;
                _q.clear();
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    _Avatar(m.name, tier: m.tier, size: 30),
                    const SizedBox(width: 10),
                    Expanded(child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(12.5, c: Colors.white))),
                    Text('${Fmt.number(m.points)} pts', style: _mono(10.5, c: _gold)),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

// ───────────────────────── Dialogs ─────────────────────────
class _RewardDialog extends ConsumerStatefulWidget {
  const _RewardDialog({this.edit});
  final AppLoyaltyReward? edit;

  @override
  ConsumerState<_RewardDialog> createState() => _RewardDialogState();
}

class _RewardDialogState extends ConsumerState<_RewardDialog> {
  final _title = TextEditingController();
  final _desc = TextEditingController();
  final _cost = TextEditingController(text: '500');
  bool _active = true;
  bool _confirmDelete = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _title.text = e.title;
      _desc.text = e.description;
      _cost.text = '${e.cost}';
      _active = e.active;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _cost.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final cost = int.tryParse(_cost.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Give the reward a name.');
      return;
    }
    if (cost <= 0) {
      setState(() => _error = 'Cost must be at least 1 point.');
      return;
    }
    try {
      await ref.read(loyaltyActionsProvider).saveReward(id: widget.edit?.id, title: _title.text.trim(), description: _desc.text.trim(), cost: cost, active: _active);
      if (!mounted) return;
      Toast.show(context, title: widget.edit == null ? 'Reward created' : 'Reward updated', message: _title.text.trim());
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: $e');
    }
  }

  Future<void> _delete() async {
    final host = Navigator.of(context).context;
    final id = widget.edit!.id;
    final name = widget.edit!.title;
    final actions = ref.read(loyaltyActionsProvider);
    Navigator.of(context).pop();
    try {
      await actions.deleteReward(id);
      if (host.mounted) Toast.show(host, title: 'Reward deleted', message: name, tone: StatusTone.warning);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final cfg = ref.watch(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();
    final cost = int.tryParse(_cost.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    return _DialogShell(
      maxWidth: 480,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(width: 40, height: 40, decoration: BoxDecoration(color: _red.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(12)), child: const Icon(LucideIcons.gift, size: 18, color: _redHi)),
                const SizedBox(width: 12),
                Expanded(child: Text(widget.edit == null ? 'New reward' : 'Edit reward', style: _pj(18, c: Colors.white, w: FontWeight.w700))),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 18),
            const _Label('Name'),
            _Field(controller: _title, hint: 'e.g. Free car wash', icon: LucideIcons.gift, onChanged: (_) => setState(() => _error = null)),
            const SizedBox(height: 14),
            const _Label('Description (optional)'),
            _Field(controller: _desc, hint: 'What the customer gets', maxLines: 2),
            const SizedBox(height: 14),
            const _Label('Cost in points'),
            _Field(controller: _cost, hint: '500', keyboard: TextInputType.number, formatters: [FilteringTextInputFormatter.digitsOnly], onChanged: (_) => setState(() => _error = null)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final v in const [250, 500, 1000, 2000, 5000]) _PickChip(label: Fmt.number(v), selected: cost == v, onTap: () => setState(() => _cost.text = '$v'))],
            ),
            const SizedBox(height: 6),
            Text('≈ ${Fmt.egp(cfg.valueOf(cost))} of value for the customer', style: _pj(11, c: Colors.white.withValues(alpha: 0.5))),
            const SizedBox(height: 14),
            _SwitchRow(icon: LucideIcons.checkCircle2, title: 'Active', subtitle: 'Inactive rewards are hidden from redemption', color: _up, value: _active, onChanged: (v) => setState(() => _active = v)),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: _pj(11.5, c: _down))),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                if (widget.edit != null)
                  AnimatedSwitcher(
                    duration: _fast,
                    child: _confirmDelete
                        ? Row(
                      key: const ValueKey('ask'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Delete?', style: _pj(11.5, c: _down)),
                        _MiniLink('Keep', () => setState(() => _confirmDelete = false)),
                        _MiniLink('Delete', _delete, color: _down),
                      ],
                    )
                        : _MiniLink('Delete', () => setState(() => _confirmDelete = true), key: const ValueKey('del'), icon: LucideIcons.trash2, color: _down),
                  ),
                const Spacer(),
                _ActionPill(label: 'Cancel', height: 38, onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _ActionPill(label: widget.edit == null ? 'Create reward' : 'Save', icon: LucideIcons.check, primary: true, height: 38, onTap: _save),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RuleDialog extends ConsumerStatefulWidget {
  const _RuleDialog({this.edit});
  final AppLoyaltyRule? edit;

  @override
  ConsumerState<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends ConsumerState<_RuleDialog> {
  final _label = TextEditingController();
  final _desc = TextEditingController();
  final _points = TextEditingController(text: '100');
  bool _enabled = true;
  bool _confirmDelete = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _label.text = e.label;
      _desc.text = e.description;
      _points.text = '${e.points}';
      _enabled = e.enabled;
    }
  }

  @override
  void dispose() {
    _label.dispose();
    _desc.dispose();
    _points.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final pts = int.tryParse(_points.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    if (_label.text.trim().isEmpty) {
      setState(() => _error = 'Name the rule.');
      return;
    }
    if (pts <= 0) {
      setState(() => _error = 'Points must be at least 1.');
      return;
    }
    try {
      await ref.read(loyaltyActionsProvider).saveRule(id: widget.edit?.id, label: _label.text.trim(), description: _desc.text.trim(), points: pts, enabled: _enabled);
      if (!mounted) return;
      Toast.show(context, title: widget.edit == null ? 'Rule added' : 'Rule updated', message: _label.text.trim());
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: $e');
    }
  }

  Future<void> _delete() async {
    final id = widget.edit!.id;
    final actions = ref.read(loyaltyActionsProvider);
    Navigator.of(context).pop();
    try {
      await actions.deleteRule(id);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final pts = int.tryParse(_points.text.replaceAll(RegExp(r'\D'), '')) ?? 0;
    return _DialogShell(
      maxWidth: 460,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(width: 40, height: 40, decoration: BoxDecoration(color: _gold.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)), child: const Icon(LucideIcons.star, size: 18, color: _gold)),
                const SizedBox(width: 12),
                Expanded(child: Text(widget.edit == null ? 'New rule' : 'Edit rule', style: _pj(18, c: Colors.white, w: FontWeight.w700))),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 18),
            const _Label('Name'),
            _Field(controller: _label, hint: 'e.g. Referral', icon: LucideIcons.star, onChanged: (_) => setState(() => _error = null)),
            const SizedBox(height: 14),
            const _Label('Description (optional)'),
            _Field(controller: _desc, hint: 'When this applies'),
            const SizedBox(height: 14),
            const _Label('Points awarded'),
            _Field(controller: _points, hint: '100', keyboard: TextInputType.number, formatters: [FilteringTextInputFormatter.digitsOnly], onChanged: (_) => setState(() => _error = null)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final v in const [25, 50, 100, 200, 500]) _PickChip(label: '+$v', selected: pts == v, onTap: () => setState(() => _points.text = '$v'))],
            ),
            const SizedBox(height: 14),
            _SwitchRow(icon: LucideIcons.checkCircle2, title: 'Enabled', subtitle: 'Shown as a quick rule when adjusting points', color: _up, value: _enabled, onChanged: (v) => setState(() => _enabled = v)),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: _pj(11.5, c: _down))),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                if (widget.edit != null)
                  AnimatedSwitcher(
                    duration: _fast,
                    child: _confirmDelete
                        ? Row(
                      key: const ValueKey('ask'),
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Delete?', style: _pj(11.5, c: _down)),
                        _MiniLink('Keep', () => setState(() => _confirmDelete = false)),
                        _MiniLink('Delete', _delete, color: _down),
                      ],
                    )
                        : _MiniLink('Delete', () => setState(() => _confirmDelete = true), key: const ValueKey('del'), icon: LucideIcons.trash2, color: _down),
                  ),
                const Spacer(),
                _ActionPill(label: 'Cancel', height: 38, onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _ActionPill(label: widget.edit == null ? 'Add rule' : 'Save', icon: LucideIcons.check, primary: true, height: 38, onTap: _save),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Glass & Motion Primitives ─────────────────────────
class _Glass extends StatefulWidget {
  const _Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.blur = 28,
    this.shadow = true,
    this.useBlur = true,
    this.delay = Duration.zero,
    this.dy = 16,
    this.onTap,
    this.active = false,
    this.enter = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final Color? tint;
  final double blur;
  final bool shadow;
  final bool useBlur;
  final Duration delay;
  final double dy;
  final VoidCallback? onTap;
  final bool active;
  final bool enter;

  @override
  State<_Glass> createState() => _GlassState();
}

class _GlassState extends State<_Glass> with TickerProviderStateMixin {
  late final AnimationController _in;
  late final Animation<double> _enter;
  late final AnimationController _hv;
  late final AnimationController _pr;
  late final AnimationController _ac;

  @override
  void initState() {
    super.initState();
    final total = 700 + widget.delay.inMilliseconds;
    _in = AnimationController(vsync: this, duration: Duration(milliseconds: total));
    _enter = CurvedAnimation(parent: _in, curve: Interval(widget.delay.inMilliseconds / total, 1, curve: _ease));
    _hv = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
    _pr = AnimationController(vsync: this, duration: const Duration(milliseconds: 120));
    _ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 400), value: widget.active ? 1 : 0);
    if (widget.enter) {
      _in.forward();
    } else {
      _in.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant _Glass old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      widget.active ? _ac.forward() : _ac.reverse();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _hv.dispose();
    _pr.dispose();
    _ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tappable = widget.onTap != null;
    Widget out = AnimatedBuilder(
      animation: Listenable.merge([_enter, _hv, _pr, _ac]),
      builder: (context, _) {
        final t = math.min(1.0, math.max(0.0, _enter.value));
        final h = Curves.easeOut.transform(_hv.value);
        final p = _pr.value;
        final ac = _ease.transform(_ac.value);
        final r = BorderRadius.circular(widget.radius);

        Color top;
        Color bottom;
        final tint = widget.tint;
        if (tint != null) {
          top = tint.withValues(alpha: 0.30 + 0.05 * h);
          bottom = tint.withValues(alpha: 0.06);
        } else {
          top = Colors.white.withValues(alpha: 0.085 + 0.035 * h);
          bottom = Colors.white.withValues(alpha: 0.03 + 0.015 * h);
        }
        top = Color.lerp(top, _fillRedTop, ac)!;
        bottom = Color.lerp(bottom, _fillRedBot, ac)!;
        top = _fade(top, t);
        bottom = _fade(bottom, t);

        final sigma = math.max(0.001, widget.blur * t);

        Widget body = DecoratedBox(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom])),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: const Alignment(0, -0.1),
                colors: [Colors.white.withValues(alpha: 0.045 * t), Colors.white.withValues(alpha: 0)],
              ),
            ),
            child: Padding(
              padding: widget.padding,
              child: Opacity(opacity: t, child: widget.child),
            ),
          ),
        );
        if (widget.useBlur) {
          body = BackdropFilter(filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: body);
        }
        body = ClipRRect(borderRadius: r, child: body);
        body = CustomPaint(
          painter: _ShadowPainter(
            radius: widget.radius,
            alpha: widget.shadow ? 0.30 * t * (1 + 0.25 * h) : 0,
            color: Color.lerp(Colors.black, _red, ac * 0.55)!,
          ),
          foregroundPainter: _BevelPainter(radius: widget.radius, alpha: t, tint: tint, mix: ac, boost: h),
          child: body,
        );
        return Transform.translate(
          offset: Offset(0, (1 - t) * widget.dy - h * 1.5),
          child: Transform.scale(scale: 1 - p * 0.012, child: body),
        );
      },
    );

    if (tappable) {
      out = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _hv.forward(),
        onExit: (_) => _hv.reverse(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _pr.forward(),
          onTapUp: (_) => _pr.reverse(),
          onTapCancel: () => _pr.reverse(),
          onTap: widget.onTap,
          child: out,
        ),
      );
    }
    return out;
  }
}

class _ShadowPainter extends CustomPainter {
  const _ShadowPainter({required this.radius, required this.alpha, required this.color});
  final double radius;
  final double alpha;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003) return;
    final rr = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    final clip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(-90, -90, size.width + 180, size.height + 180))
      ..addRRect(rr);
    canvas.save();
    canvas.clipPath(clip);
    canvas.drawRRect(
      rr.shift(const Offset(0, 12)),
      Paint()
        ..color = color.withValues(alpha: math.min(1.0, math.max(0.0, alpha)))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShadowPainter o) => o.radius != radius || o.alpha != alpha || o.color != color;
}

class _BevelPainter extends CustomPainter {
  const _BevelPainter({required this.radius, required this.alpha, this.tint, this.mix = 0, this.boost = 0});
  final double radius;
  final double alpha;
  final Color? tint;
  final double mix;
  final double boost;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003 || size.isEmpty) return;
    final rect = Offset.zero & size;
    var base = Colors.white;
    if (tint != null) base = Color.lerp(base, tint!, 0.30)!;
    base = Color.lerp(base, _redHi, math.min(1.0, math.max(0.0, mix)))!;
    final strong = (0.26 + 0.22 * mix + 0.08 * boost) * alpha;

    final outer = RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(math.max(0, radius - 0.5)));
    canvas.drawRRect(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base.withValues(alpha: strong),
            base.withValues(alpha: 0.045 * alpha),
            base.withValues(alpha: 0.03 * alpha),
            base.withValues(alpha: strong * 0.5),
          ],
          stops: const [0, 0.38, 0.62, 1],
        ).createShader(rect),
    );

    final inner = RRect.fromRectAndRadius(rect.deflate(1.7), Radius.circular(math.max(0, radius - 1.7)));
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.085 * alpha),
            Colors.white.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0.09 * alpha),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _BevelPainter o) =>
      o.radius != radius || o.alpha != alpha || o.mix != mix || o.boost != boost || o.tint != tint;
}

class _FadeSlide extends StatefulWidget {
  const _FadeSlide({required this.child, this.delay = Duration.zero, this.dy = 18});
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  State<_FadeSlide> createState() => _FadeSlideState();
}

class _FadeSlideState extends State<_FadeSlide> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 640));
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: _ease);

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      builder: (context, child) => Opacity(
        opacity: _a.value,
        child: Transform.translate(offset: Offset(0, (1 - _a.value) * widget.dy), child: child),
      ),
      child: widget.child,
    );
  }
}

class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.format, required this.style});
  final double value;
  final String Function(double) format;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: const Duration(milliseconds: 1050),
      curve: _ease,
      builder: (context, v, _) => Text(format(v), style: style),
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color, this.size = 6});
  final Color color;
  final double size;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s * 3,
      height: s * 3,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: s + (s * 2) * t,
                height: s + (s * 2) * t,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.35 * (1 - t))),
              ),
              Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
            ],
          );
        },
      ),
    );
  }
}

class _BreathingGlow extends StatefulWidget {
  const _BreathingGlow({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  State<_BreathingGlow> createState() => _BreathingGlowState();
}

class _BreathingGlowState extends State<_BreathingGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_c.value);
          return Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [widget.color.withValues(alpha: 0.13 + 0.10 * t), Colors.transparent]),
            ),
          );
        },
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color, this.pulse = false});
  final String label;
  final Color color;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(pulse ? 6 : 12, 3, 12, 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse) _PulseDot(color: color, size: 5),
          if (pulse) const SizedBox(width: 1),
          Text(label, style: _pj(11.5, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _ShineText extends StatefulWidget {
  const _ShineText(this.text, this.style);
  final String text;
  final TextStyle style;

  @override
  State<_ShineText> createState() => _ShineTextState();
}

class _ShineTextState extends State<_ShineText> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: const [Color(0xFFC4153F), Color(0xFFFF4D78), Color(0xFFC4153F)],
            stops: [math.max(0.0, t - 0.35), t, math.min(1.0, t + 0.35)],
            tileMode: TileMode.clamp,
          ).createShader(r),
          child: Text(widget.text, style: widget.style.copyWith(color: Colors.white)),
        );
      },
    );
  }
}

class _ActionPill extends StatefulWidget {
  const _ActionPill({
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.height = 42,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool primary;
  final double height;

  @override
  State<_ActionPill> createState() => _ActionPillState();
}

class _ActionPillState extends State<_ActionPill> with SingleTickerProviderStateMixin {
  late final AnimationController _sh = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));
  bool _hover = false;
  bool _down = false;

  @override
  void initState() {
    super.initState();
    if (widget.primary) _sh.repeat();
  }

  @override
  void didUpdateWidget(covariant _ActionPill old) {
    super.didUpdateWidget(old);
    if (widget.primary && !_sh.isAnimating) {
      _sh.repeat();
    } else if (!widget.primary && _sh.isAnimating) {
      _sh.stop();
    }
  }

  @override
  void dispose() {
    _sh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.height / 2;
    final primary = widget.primary;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          Icon(widget.icon, size: 15, color: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.86)),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _pj(12.5, c: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.9), w: FontWeight.w600),
          ),
        ),
      ],
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: _ease,
          child: AnimatedContainer(
            duration: _med,
            curve: _ease,
            height: widget.height,
            transform: Matrix4.translationValues(0, _hover ? -1.5 : 0, 0),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(r),
              color: primary ? null : Colors.white.withValues(alpha: _hover ? 0.12 : 0.065),
              gradient: primary
                  ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _hover ? const [Color(0xFFDD1A4D), Color(0xFF960F30)] : const [Color(0xFFC4153F), Color(0xFF7E0D29)],
              )
                  : null,
              boxShadow: primary
                  ? [BoxShadow(color: _red.withValues(alpha: _hover ? 0.45 : 0.30), blurRadius: _hover ? 26 : 18, offset: const Offset(0, 6), spreadRadius: -4)]
                  : const [],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(r),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (primary)
                    Positioned.fill(
                      child: LayoutBuilder(
                        builder: (context, c) => AnimatedBuilder(
                          animation: _sh,
                          builder: (context, _) {
                            final x = -90 + (c.maxWidth + 180) * Curves.easeInOut.transform(_sh.value);
                            return Transform.translate(
                              offset: Offset(x, 0),
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: Transform(
                                  transform: Matrix4.skewX(-0.35),
                                  child: Container(
                                    width: 44,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0)],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  content,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DrawerShell extends StatelessWidget {
  const _DrawerShell({required this.child, this.maxWidth = 540});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = math.min(maxWidth, mq.size.width - 24);
    return AnimatedPadding(
      duration: _fast,
      curve: _ease,
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: w,
            height: double.infinity,
            child: Material(
              color: _glassPanel,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(26),
                side: BorderSide(color: _redHi.withValues(alpha: 0.22)),
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogShell extends StatelessWidget {
  const _DialogShell({required this.child, required this.maxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.of(context).viewInsets;
    return AnimatedPadding(
      duration: _fast,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(16, 24, 16, 24 + insets.bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Material(
            color: _glassPanel,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(26),
              side: BorderSide(color: _redHi.withValues(alpha: 0.24)),
            ),
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    );
  }
}

class _CloseX extends StatelessWidget {
  const _CloseX();

  @override
  Widget build(BuildContext context) {
    return _Tap(
      radius: 12,
      onTap: () => Navigator.of(context).pop(),
      child: SizedBox(width: 34, height: 34, child: Icon(LucideIcons.x, size: 16, color: Colors.white.withValues(alpha: 0.6))),
    );
  }
}

class _Tap extends StatefulWidget {
  const _Tap({required this.child, this.onTap, this.onHover, this.radius = 12});
  final Widget child;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onHover;
  final double radius;

  @override
  State<_Tap> createState() => _TapState();
}

class _TapState extends State<_Tap> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: (_down && widget.onTap != null) ? 0.985 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(widget.radius),
          hoverColor: Colors.white.withValues(alpha: 0.03),
          splashColor: _red.withValues(alpha: 0.12),
          highlightColor: Colors.transparent,
          onTap: widget.onTap,
          onHover: widget.onHover,
          onHighlightChanged: (v) => setState(() => _down = v),
          child: widget.child,
        ),
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 20,
      padding: const EdgeInsets.all(16),
      child: child,
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children, this.inset = 16});
  final List<Widget> children;
  final double inset;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 22,
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Container(height: 1, margin: EdgeInsets.only(left: inset), color: Colors.white.withValues(alpha: 0.065)),
            children[i],
          ],
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(text.toUpperCase(), style: _pj(10.5, c: Colors.white.withValues(alpha: 0.56), ls: 1.3, w: FontWeight.w600));
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.items, required this.labels, required this.value, required this.onChanged, this.counts, this.itemWidth = 114});
  final List<String> items;
  final Map<String, String> labels;
  final String value;
  final ValueChanged<String> onChanged;
  final Map<String, int>? counts;
  final double itemWidth;

  @override
  Widget build(BuildContext context) {
    final idx = math.max(0, items.indexOf(value));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
        ),
        child: SizedBox(
          width: itemWidth * items.length,
          height: 36,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: _med,
                curve: Curves.easeOutBack,
                left: idx * itemWidth,
                top: 0,
                bottom: 0,
                width: itemWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFFC4153F), Color(0xFF8A0F2C)]),
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 2))],
                  ),
                ),
              ),
              Row(
                children: [
                  for (final it in items)
                    SizedBox(
                      width: itemWidth,
                      height: 36,
                      child: _Tap(
                        radius: 11,
                        onTap: () => onChanged(it),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedDefaultTextStyle(
                                duration: _fast,
                                style: _pj(12, c: it == value ? Colors.white : Colors.white.withValues(alpha: 0.56), w: it == value ? FontWeight.w700 : FontWeight.w500),
                                child: Text(labels[it] ?? it),
                              ),
                              if (counts != null && counts!.containsKey(it)) ...[
                                const SizedBox(width: 6),
                                AnimatedDefaultTextStyle(
                                  duration: _fast,
                                  style: _mono(9.5, c: it == value ? _gold : Colors.white.withValues(alpha: 0.42)),
                                  child: Text('${counts![it]}'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {required this.tier, this.size = 34});
  final String name;
  final String tier;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = _tierColor(tier);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [c.withValues(alpha: 0.28), c.withValues(alpha: 0.08)]),
        border: Border.all(color: c.withValues(alpha: 0.5), width: 1.4),
      ),
      child: Text(_initials(name), style: _pj(size * 0.34, c: c, w: FontWeight.w700)),
    );
  }
}

class _TierBadge extends StatelessWidget {
  const _TierBadge(this.tier);
  final String tier;

  @override
  Widget build(BuildContext context) => _Badge(label: tier, color: _tierColor(tier), icon: LucideIcons.star);
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color, required this.icon});
  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.34)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: color),
          const SizedBox(width: 4),
          Text(label, style: _pj(10.5, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _KV extends StatelessWidget {
  const _KV(this.label, this.value, {this.mono = false});
  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: _pj(9.5, c: Colors.white.withValues(alpha: 0.5), ls: 1)),
          const SizedBox(height: 4),
          Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: mono ? _mono(12.5) : _pj(12.5, c: Colors.white)),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 6,
        child: Stack(
          children: [
            Container(color: Colors.white.withValues(alpha: 0.08)),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 900),
              curve: _ease,
              builder: (_, t, __) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: t,
                child: Container(decoration: BoxDecoration(color: color, boxShadow: [BoxShadow(color: color.withValues(alpha: 0.55), blurRadius: 8)])),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Switch extends StatelessWidget {
  const _Switch({required this.value, required this.color, required this.onChanged});
  final bool value;
  final Color color;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return _Tap(
      radius: 20,
      onTap: onChanged,
      child: AnimatedContainer(
        duration: _med,
        curve: _ease,
        width: 44,
        height: 26,
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          color: value ? color : Colors.white.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(20),
          boxShadow: value ? [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 10, spreadRadius: -2)] : const [],
        ),
        child: AnimatedAlign(
          duration: _med,
          curve: Curves.easeOutBack,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 21,
            height: 21,
            decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 4)]),
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.icon, required this.title, required this.subtitle, required this.color, required this.value, required this.onChanged});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 20,
      active: value,
      onTap: () => onChanged(!value),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 17, color: value ? color : Colors.white.withValues(alpha: 0.55)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: _pj(13, c: Colors.white, w: FontWeight.w600)),
                Text(subtitle, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5))),
              ],
            ),
          ),
          _Switch(value: value, color: color, onChanged: () => onChanged(!value)),
        ],
      ),
    );
  }
}

class _MiniLink extends StatelessWidget {
  const _MiniLink(this.label, this.onTap, {super.key, this.color, this.icon});
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? _redHi;
    return _Tap(
      radius: 8,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 13, color: c), const SizedBox(width: 6)],
            Text(label, style: _pj(11.5, c: c, w: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({required this.icon, required this.tooltip, required this.color, required this.onTap, this.size = 32});
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(tooltip),
      child: Material(
        color: color.withValues(alpha: 0.14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          hoverColor: color.withValues(alpha: 0.24),
          splashColor: color.withValues(alpha: 0.24),
          onTap: onTap,
          child: SizedBox(width: size, height: size, child: Icon(icon, size: 15, color: color)),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text(text.toUpperCase(), style: _pj(9.5, c: Colors.white.withValues(alpha: 0.52), ls: 1, w: FontWeight.w600)),
  );
}

class _Step extends StatelessWidget {
  const _Step(this.n, this.title);
  final int n;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _red.withValues(alpha: 0.2),
              border: Border.all(color: _redHi.withValues(alpha: 0.5)),
            ),
            child: Text('$n', style: _mono(10, c: _redHi, w: FontWeight.w700)),
          ),
          const SizedBox(width: 9),
          Text(title, style: _pj(13.5, c: Colors.white, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

OutlineInputBorder _ob(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: c));

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    this.icon,
    this.prefix,
    this.maxLines = 1,
    this.keyboard,
    this.formatters,
    this.onChanged,
    this.onSubmitted,
    this.big = false,
  });
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final String? prefix;
  final int maxLines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool big;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboard,
      inputFormatters: formatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      textAlign: big ? TextAlign.center : TextAlign.start,
      cursorColor: _redHi,
      style: big ? _mono(24, w: FontWeight.w700) : _pj(13, c: Colors.white),
      decoration: InputDecoration(
        isDense: true,
        hintText: tr(hint),
        hintStyle: big ? _mono(24, c: Colors.white24) : _pj(13, c: Colors.white38),
        prefixIcon: icon == null ? null : Icon(icon, size: 16, color: Colors.white54),
        prefixIconConstraints: const BoxConstraints(minWidth: 42),
        prefixText: tr(prefix),
        prefixStyle: _mono(12, c: Colors.white54),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.045),
        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: big ? 12 : 13),
        border: _ob(Colors.white.withValues(alpha: 0.12)),
        enabledBorder: _ob(Colors.white.withValues(alpha: 0.12)),
        focusedBorder: _ob(_redHi.withValues(alpha: 0.7)),
      ),
    );
  }
}

class _PickChip extends StatelessWidget {
  const _PickChip({required this.label, required this.selected, required this.onTap, this.icon, this.color});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? _redHi;
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      decoration: BoxDecoration(
        color: selected ? c.withValues(alpha: 0.18) : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? c.withValues(alpha: 0.6) : Colors.white.withValues(alpha: 0.10)),
      ),
      child: _Tap(
        radius: 20,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 12, color: selected ? c : Colors.white54), const SizedBox(width: 6)],
              Text(label, style: _pj(11.5, c: selected ? Colors.white : Colors.white70, w: selected ? FontWeight.w600 : FontWeight.w400)),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniEmpty extends StatelessWidget {
  const _MiniEmpty({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 22, color: Colors.white54),
          const SizedBox(height: 10),
          Text(title, style: _pj(14, c: Colors.white, w: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(text, textAlign: TextAlign.center, style: _pj(11.5, c: Colors.white54, h: 1.4)),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.icon, required this.title, required this.text, this.action});
  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 24,
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 30, color: _redHi),
            const SizedBox(height: 14),
            Text(title, style: _pj(16, c: Colors.white, w: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(text, textAlign: TextAlign.center, style: _pj(12, c: Colors.white54, h: 1.4)),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: _down.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _down.withValues(alpha: 0.35)),
      ),
      child: Text('Could not load loyalty data.\n$message', style: _pj(12, c: _down)),
    );
  }
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final o = 0.03 + 0.045 * _c.value;
        Widget block(double h) => Container(
          height: h,
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: _red.withValues(alpha: o), borderRadius: BorderRadius.circular(22)),
        );
        return Column(children: [block(42), block(170), block(90), block(210)]);
      },
    );
  }
}


// ───────────────────────── Claims (ödül talepleri) ─────────────────────────
// Müşteri uygulamasında ödül talep edilince merchants/{mid}/claims altına
// 6 haneli kupon koduyla düşer. Merkez burada kodu doğrular ve "teslim edildi" yapar.

class _ClaimView {
  const _ClaimView({
    required this.claim,
    required this.name,
    required this.phone,
    required this.tier,
    required this.title,
    required this.cost,
  });

  final AppRewardClaim claim;
  final String name;
  final String phone;
  final String tier;
  final String title;
  final int cost;
}

({String label, Color color, IconData icon}) _claimTone(AppRewardClaim c) {
  if (c.isDone) return (label: 'Redeemed', color: _up, icon: LucideIcons.checkCircle2);
  if (c.isCancelled) return (label: 'Cancelled', color: _down, icon: LucideIcons.xCircle);
  return (label: 'Awaiting delivery', color: _gold, icon: LucideIcons.clock);
}

List<_ClaimView> _claimViews(List<AppRewardClaim> claims, List<AppLoyaltyMember> members, List<AppLoyaltyReward> rewards) {
  final byMember = {for (final m in members) m.id: m};
  final byReward = {for (final r in rewards) r.id: r};
  return [
    for (final c in claims)
      () {
        final m = byMember[c.customerId];
        final r = byReward[c.rewardId];
        return _ClaimView(
          claim: c,
          name: m?.name ?? 'Unknown customer',
          phone: m?.phone ?? '',
          tier: m?.tier ?? 'Bronze',
          title: c.title.isNotEmpty ? c.title : (r?.title ?? 'Reward'),
          cost: c.cost > 0 ? c.cost : (r?.cost ?? 0),
        );
      }(),
  ];
}

class _ClaimsBanner extends StatelessWidget {
  const _ClaimsBanner({required this.count, required this.onTap});
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 20,
      tint: const Color(0xFF8A6A10),
      active: true,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: _gold.withValues(alpha: 0.16), shape: BoxShape.circle),
            child: const Icon(LucideIcons.gift, size: 16, color: _gold),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$count reward claim${count == 1 ? '' : 's'} waiting for delivery',
                  style: _pj(13.5, c: Colors.white, w: FontWeight.w700),
                ),
                Text('Verify the customer’s 6-digit code and hand over the reward.', style: _pj(11, c: Colors.white.withValues(alpha: 0.56))),
              ],
            ),
          ),
          const Icon(LucideIcons.chevronRight, size: 16, color: _gold),
        ],
      ),
    );
  }
}

class _ClaimsTab extends ConsumerStatefulWidget {
  const _ClaimsTab();

  @override
  ConsumerState<_ClaimsTab> createState() => _ClaimsTabState();
}

class _ClaimsTabState extends ConsumerState<_ClaimsTab> {
  final _code = TextEditingController();
  String _checked = '';
  String _filter = 'pending';

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _verify() {
    HapticFeedback.selectionClick();
    setState(() => _checked = _code.text.trim().toUpperCase());
  }

  Future<void> _deliver(_ClaimView v) async {
    final ok = await _showSheetDialog<bool>(context, (_) => _ClaimConfirmDialog(v: v, cancel: false));
    if (ok != true || !mounted) return;
    await _try(
      context,
      () => ref.read(loyaltyActionsProvider).fulfillClaim(v.claim),
      title: 'Marked as delivered',
      message: '${v.title} · ${v.name}',
    );
  }

  Future<void> _cancel(_ClaimView v) async {
    final refund = await _showSheetDialog<_CancelResult>(context, (_) => _ClaimConfirmDialog(v: v, cancel: true));
    if (refund == null || !mounted) return;
    await _try(
      context,
      () => ref.read(loyaltyActionsProvider).cancelClaim(
            v.claim,
            refundPoints: refund.refund ? v.cost : 0,
            customerName: v.name,
            reason: refund.reason,
          ),
      title: 'Claim cancelled',
      message: refund.refund && v.cost > 0 ? '${Fmt.number(v.cost)} pts refunded to ${v.name}' : v.name,
    );
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(rewardClaimsProvider);
    final members = ref.watch(loyaltyMembersProvider).asData?.value ?? const <AppLoyaltyMember>[];
    final rewards = ref.watch(loyaltyRewardsProvider).asData?.value ?? const <AppLoyaltyReward>[];

    if (async.hasError && !async.hasValue) {
      return _ErrorBox(message: '${async.error}');
    }
    if (!async.hasValue) return const _Skeleton();

    final all = _claimViews(async.value!, members, rewards);
    final pending = all.where((v) => v.claim.isPending).length;
    final done = all.where((v) => v.claim.isDone).length;
    final cancelled = all.where((v) => v.claim.isCancelled).length;
    final shown = all.where((v) => _filter == 'all' || v.claim.bucket == _filter).toList();

    // Kod doğrulama sonucu (canlı: teslim edilince kart kendiliğinden güncellenir)
    final hit = _checked.isEmpty ? <_ClaimView>[] : all.where((v) => v.claim.code.toUpperCase() == _checked).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Glass(
          radius: 24,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(color: _red.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(12)),
                    child: const Icon(LucideIcons.qrCode, size: 17, color: _redHi),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Verify redemption code', style: _pj(15, c: Colors.white, w: FontWeight.w700)),
                        Text('Enter the code the customer shows in the app.', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.56))),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, c) {
                  final field = _Field(
                    controller: _code,
                    hint: '000000',
                    big: true,
                    keyboard: TextInputType.text,
                    formatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')),
                      LengthLimitingTextInputFormatter(10),
                    ],
                    onChanged: (_) {
                      if (_checked.isNotEmpty) setState(() => _checked = '');
                    },
                    onSubmitted: (_) => _verify(),
                  );
                  final btn = _ActionPill(label: 'Verify', icon: LucideIcons.search, primary: true, height: 46, onTap: _verify);
                  if (c.maxWidth < 460) {
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [field, const SizedBox(height: 10), btn]);
                  }
                  return Row(children: [SizedBox(width: 260, child: field), const SizedBox(width: 12), btn]);
                },
              ),
              AnimatedSize(
                duration: _med,
                curve: _ease,
                alignment: Alignment.topCenter,
                child: _checked.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: hit.isEmpty
                            ? Row(
                                children: [
                                  const Icon(LucideIcons.xCircle, size: 16, color: _down),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text('No claim found for “$_checked”. Check the code and try again.', style: _pj(12, c: _down))),
                                ],
                              )
                            : Column(
                                children: [
                                  for (final v in hit)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: _ClaimCard(v: v, highlight: true, onDeliver: () => _deliver(v), onCancel: () => _cancel(v)),
                                    ),
                                ],
                              ),
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _Segmented(
          items: const ['pending', 'done', 'cancelled', 'all'],
          labels: const {'pending': 'Pending', 'done': 'Redeemed', 'cancelled': 'Cancelled', 'all': 'All'},
          counts: {'pending': pending, 'done': done, 'cancelled': cancelled, 'all': all.length},
          value: _filter,
          itemWidth: 118,
          onChanged: (v) => setState(() => _filter = v),
        ),
        const SizedBox(height: 14),
        if (shown.isEmpty)
          _Empty(
            icon: LucideIcons.gift,
            title: _filter == 'pending' ? 'No claims waiting' : 'Nothing here yet',
            text: _filter == 'pending'
                ? 'When a customer claims a reward in the app, it appears here with its 6-digit code.'
                : 'Claims with this status will be listed here.',
          )
        else
          for (var i = 0; i < shown.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _ClaimCard(v: shown[i], onDeliver: () => _deliver(shown[i]), onCancel: () => _cancel(shown[i])),
            ),
      ],
    );
  }
}

class _ClaimCard extends StatelessWidget {
  const _ClaimCard({required this.v, required this.onDeliver, required this.onCancel, this.highlight = false});
  final _ClaimView v;
  final VoidCallback onDeliver;
  final VoidCallback onCancel;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final c = v.claim;
    final tone = _claimTone(c);
    final when = c.isDone && c.redeemedAt > 0
        ? 'Delivered ${Fmt.ago(_ms(c.redeemedAt))}'
        : (c.isCancelled && c.cancelledAt > 0 ? 'Cancelled ${Fmt.ago(_ms(c.cancelledAt))}' : (c.at > 0 ? 'Claimed ${Fmt.ago(_ms(c.at))}' : ''));

    final info = Row(
      children: [
        _Avatar(v.name, tier: v.tier, size: 42),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(v.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(14, c: Colors.white, w: FontWeight.w700)),
              const SizedBox(height: 2),
              Row(
                children: [
                  const Icon(LucideIcons.gift, size: 12, color: _violet),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(v.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(12, c: Colors.white.withValues(alpha: 0.82), w: FontWeight.w600)),
                  ),
                  if (v.cost > 0) ...[
                    const SizedBox(width: 8),
                    Text('${Fmt.number(v.cost)} pts', style: _mono(10.5, c: _gold)),
                  ],
                ],
              ),
              if (v.phone.isNotEmpty || when.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Text(
                    [if (v.phone.isNotEmpty) v.phone, if (when.isNotEmpty) when].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _mono(10.5, c: Colors.white.withValues(alpha: 0.46)),
                  ),
                ),
            ],
          ),
        ),
      ],
    );

    final codeChip = _Tap(
      radius: 12,
      onTap: c.code.isEmpty
          ? null
          : () {
              Clipboard.setData(ClipboardData(text: c.code));
              Toast.show(context, title: 'Code copied', message: c.code);
            },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: tone.color.withValues(alpha: 0.4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(c.code.isEmpty ? '— — —' : c.code, style: _mono(18, c: Colors.white, w: FontWeight.w700, ls: 3)),
            if (c.code.isNotEmpty) ...[
              const SizedBox(width: 10),
              Icon(LucideIcons.copy, size: 13, color: Colors.white.withValues(alpha: 0.45)),
            ],
          ],
        ),
      ),
    );

    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _Badge(label: tone.label, color: tone.color, icon: tone.icon),
        if (c.isPending) ...[
          _ActionPill(label: 'Mark delivered', icon: LucideIcons.check, primary: true, height: 38, onTap: onDeliver),
          _ActionPill(label: 'Cancel', height: 38, onTap: onCancel),
        ],
      ],
    );

    return _Glass(
      radius: 22,
      active: highlight || c.isPending,
      tint: highlight ? const Color(0xFF8A1030) : null,
      enter: false,
      padding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth < 640) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [info, const SizedBox(height: 12), Align(alignment: AlignmentDirectional.centerStart, child: codeChip), const SizedBox(height: 12), actions],
            );
          }
          return Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: 16),
              codeChip,
              const SizedBox(width: 16),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class _CancelResult {
  const _CancelResult({required this.refund, required this.reason});
  final bool refund;
  final String reason;
}

/// Teslim onayı (cancel=false → bool) veya iptal + iade seçimi (cancel=true → _CancelResult).
class _ClaimConfirmDialog extends StatefulWidget {
  const _ClaimConfirmDialog({required this.v, required this.cancel});
  final _ClaimView v;
  final bool cancel;

  @override
  State<_ClaimConfirmDialog> createState() => _ClaimConfirmDialogState();
}

class _ClaimConfirmDialogState extends State<_ClaimConfirmDialog> {
  bool _refund = true;
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.v;
    final cancel = widget.cancel;
    final color = cancel ? _down : _up;
    return _DialogShell(
      maxWidth: 460,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)),
                  child: Icon(cancel ? LucideIcons.xCircle : LucideIcons.checkCircle2, size: 18, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(cancel ? 'Cancel this claim?' : 'Hand over this reward?', style: _pj(18, c: Colors.white, w: FontWeight.w700))),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 18),
            _Group(
              children: [
                _ClaimRow('Customer', v.name),
                _ClaimRow('Reward', v.title),
                _ClaimRow('Code', v.claim.code.isEmpty ? '—' : v.claim.code, mono: true),
                if (v.cost > 0) _ClaimRow('Cost', '${Fmt.number(v.cost)} pts', mono: true),
              ],
            ),
            if (cancel) ...[
              const SizedBox(height: 14),
              if (v.cost > 0)
                _SwitchRow(
                  icon: LucideIcons.rotateCcw,
                  title: 'Refund ${Fmt.number(v.cost)} points',
                  subtitle: 'Returns the points to the customer’s balance',
                  color: _up,
                  value: _refund,
                  onChanged: (x) => setState(() => _refund = x),
                ),
              const SizedBox(height: 12),
              const _Label('Reason (optional)'),
              _Field(controller: _reason, hint: 'e.g. Reward out of stock'),
            ] else ...[
              const SizedBox(height: 12),
              Text(
                'Confirm only after you have checked the customer’s code and delivered the reward. This cannot be undone.',
                style: _pj(11.5, c: Colors.white.withValues(alpha: 0.56), h: 1.4),
              ),
            ],
            const SizedBox(height: 18),
            Row(
              children: [
                const Spacer(),
                _ActionPill(label: cancel ? 'Keep claim' : 'Not yet', height: 38, onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _ActionPill(
                  label: cancel ? 'Cancel claim' : 'Confirm delivery',
                  icon: cancel ? LucideIcons.x : LucideIcons.check,
                  primary: true,
                  height: 38,
                  onTap: () {
                    HapticFeedback.mediumImpact();
                    if (cancel) {
                      Navigator.of(context).pop(_CancelResult(refund: _refund && v.cost > 0, reason: _reason.text));
                    } else {
                      Navigator.of(context).pop(true);
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ClaimRow extends StatelessWidget {
  const _ClaimRow(this.label, this.value, {this.mono = false});
  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Text(label, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.52))),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: mono ? _mono(13, c: Colors.white, w: FontWeight.w700) : _pj(13, c: Colors.white, w: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
