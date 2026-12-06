import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/constants.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/shell_info_model.dart';
import '../../data/models/model1.dart';
import '../../providers/providers.dart'; // shellProvider, clockProvider
import '../../providers/provider1.dart' as branch_scope;
import '../../providers/shell_info_provider.dart';
import '../../shared/widgets/kit.dart';
import 'glow_badge.dart';
import '../../core/i18n/i18n.dart';
import '../../providers/subscription_gate.dart';
import '../../core/i18n/language_switcher.dart';
import '../../providers/finance_providers.dart';

// ─────────────────────────────────────────────────────────────
//  DESIGN TOKENS
// ─────────────────────────────────────────────────────────────
const Color _kCrimsonDeep = Color(0xFF6E0A24);
const Color _kCrimsonMid = Color(0xFF9E1038);
const Color _kCrimsonBright = Color(0xFFC4194A);
const Color _kPink = Color(0xFFFF2D55);
const Color _kBarTop = Color(0xFF12141A);
const Color _kBarBottom = Color(0xFF0B0D12);
const Color _kGreen = Color(0xFF12E58A);

const double _kBarHeight = 52;
const double _kBarRadius = 18;

TextStyle _t(
  double size, {
  FontWeight w = FontWeight.w500,
  Color color = Colors.white,
  double? ls,
  bool tabular = false,
}) {
  return GoogleFonts.inter(
    fontSize: size,
    fontWeight: w,
    color: color,
    letterSpacing: ls,
    height: 1.2,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
  );
}

const Color _kMuted = Color(0xFF8B8F9A);
const Color _kMutedSoft = Color(0xFF6B6F7A);
const Color _kLine = Color(0x1AFFFFFF);

const String _kMainBranchKey = '__main_branch__';

// ─────────────────────────────────────────────────────────────
//  SMALL REUSABLE PIECES
// ─────────────────────────────────────────────────────────────

/// Hover + press (scale) wrapper. Hafif, sadece kendi alanını yeniden çizer.
class _Interactive extends StatefulWidget {
  const _Interactive({
    required this.builder,
    this.onTap,
    this.pressScale = 0.97,
  });

  final Widget Function(BuildContext context, bool hovered) builder;
  final VoidCallback? onTap;
  final double pressScale;

  @override
  State<_Interactive> createState() => _InteractiveState();
}

class _InteractiveState extends State<_Interactive> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    Widget child = AnimatedScale(
      scale: _down ? widget.pressScale : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: widget.builder(context, _hover),
    );

    if (widget.onTap != null) {
      child = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: child,
      );
    }

    return MouseRegion(
      cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: child,
    );
  }
}

class _VDivider extends StatelessWidget {
  const _VDivider({this.height = 20, this.color = _kLine});
  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(width: 1, height: height, color: color);
}

// ─────────────────────────────────────────────────────────────
//  TOP BAR
// ─────────────────────────────────────────────────────────────
class TopBar extends ConsumerWidget {
  const TopBar({super.key, required this.location});

  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final infoAsync = ref.watch(shellInfoProvider);
    final info = infoAsync.asData?.value ?? ShellInfo.empty();

    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 1150;
    final tiny = width < 900;

    final bar = Container(
      height: _kBarHeight,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_kBarRadius),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_kBarTop, _kBarBottom],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          const _Logo(),
          const SizedBox(width: 11),
          const _VDivider(height: 20),
          const SizedBox(width: 11),

          // ACTIVE BRANCH (dinamik)
          const _BranchSelector(),
          const SizedBox(width: 14),

          // APP NAME
          if (!tiny) ...[
            const _AppLabel(),
            const SizedBox(width: 14),
          ],

          // SEARCH
          Expanded(child: _PaletteTrigger(compact: compact)),
          const SizedBox(width: 11),
          const _VDivider(height: 20),
          const SizedBox(width: 11),

          // CLOCK
          _Clock(compact: compact),
          const SizedBox(width: 8),

          // LANGUAGE (AR / EN)
          TopbarLanguageButton(compact: compact),
          const SizedBox(width: 8),

          // QUICK ACTIONS
          _IconAction(
            icon: LucideIcons.bell,
            badge: true,
            tooltip: tr('Notifications'),
            onTap: () => context.go('/app/notifications'),
          ),
          const SizedBox(width: 8),
          const _VDivider(height: 16),
          const SizedBox(width: 8),
          _IconAction(
            icon: LucideIcons.activity,
            tooltip: tr('Live board'),
            pulsing: true,
            onTap: () => context.go('/app/live'),
          ),
          const SizedBox(width: 8),
          const _VDivider(height: 16),
          const SizedBox(width: 10),

          // ACCOUNT
          _AccountMenu(info: info, compact: compact),
        ],
      ),
    );

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeOutCubic,
        child: bar,
        builder: (context, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(offset: Offset(0, (1 - v) * -12), child: child),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  LOGO
// ─────────────────────────────────────────────────────────────
class _Logo extends StatelessWidget {
  const _Logo();

  @override
  Widget build(BuildContext context) {
    return _Interactive(
      builder: (context, hovered) => AnimatedScale(
        scale: hovered ? 1.08 : 1,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutBack,
        child: ShaderMask(
          shaderCallback: (r) => const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_kPink, _kCrimsonMid],
          ).createShader(r),
          blendMode: BlendMode.srcIn,
          child: Text(
            'R',
            style: GoogleFonts.exo2(
              fontSize: 30,
              fontWeight: FontWeight.w900,
              fontStyle: FontStyle.italic,
              color: Colors.white,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  BRANCH SELECTOR  (kırmızı hap buton, dinamik şube seçimi)
// ─────────────────────────────────────────────────────────────
class _BranchSelector extends ConsumerWidget {
  const _BranchSelector();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final branches = ref.watch(branch_scope.branchesProvider).asData?.value ?? const <AppBranch>[];
    final active = ref.watch(branch_scope.activeBranchIdProvider);

    String selectedName = 'Main branch';
    if (active != null) {
      for (final b in branches) {
        if (b.id == active) {
          selectedName = b.name;
          break;
        }
      }
    }

    // Personel modunda yalnızca atandığı şubeler seçilebilir.
    final access = ref.watch(accessScopeProvider);
    final others = branches.where((b) => !b.isCenter && access.canBranch(b.id)).toList(growable: false);
    final mainAllowed = access.canBranch('main');

    return PopupMenuButton<String>(
      tooltip: tr('Switch branch'),
      offset: const Offset(0, 42),
      color: const Color(0xFF14161C),
      elevation: 12,
      constraints: const BoxConstraints(minWidth: 190),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.09)),
      ),
      onSelected: (id) {
        ref.read(branch_scope.activeBranchIdProvider.notifier).state = id == _kMainBranchKey ? null : id;
      },
      itemBuilder: (context) => [
        if (mainAllowed) _branchItem(_kMainBranchKey, 'Main branch', active == null),
        if (mainAllowed && others.isNotEmpty) const PopupMenuDivider(height: 6),
        for (final b in others) _branchItem(b.id, b.name, b.id == active),
      ],
      child: _Interactive(
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: hovered
                  ? const [_kCrimsonBright, _kCrimsonDeep]
                  : const [_kCrimsonMid, Color(0xFF5E0A22)],
            ),
            border: Border.all(color: _kPink.withValues(alpha: hovered ? 0.55 : 0.30)),
            boxShadow: [
              BoxShadow(
                color: _kPink.withValues(alpha: hovered ? 0.35 : 0.18),
                blurRadius: hovered ? 18 : 11,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(LucideIcons.gitBranch, size: 14, color: Colors.white),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 240),
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(
                      position: Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(a),
                      child: c,
                    ),
                  ),
                  child: Text(
                    selectedName,
                    key: ValueKey(selectedName),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(11.5, w: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              AnimatedRotation(
                turns: hovered ? 0.5 : 0,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: const Icon(LucideIcons.chevronDown, size: 13, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  PopupMenuItem<String> _branchItem(String value, String label, bool selected) {
    return PopupMenuItem<String>(
      value: value,
      height: 36,
      child: Row(
        children: [
          Icon(
            LucideIcons.gitBranch,
            size: 13,
            color: selected ? _kPink : _kMuted,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _t(11.5, w: selected ? FontWeight.w600 : FontWeight.w500),
            ),
          ),
          if (selected) const Icon(LucideIcons.check, size: 13, color: _kPink),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  APP LABEL ("Revline")
// ─────────────────────────────────────────────────────────────
class _AppLabel extends StatelessWidget {
  const _AppLabel();

  @override
  Widget build(BuildContext context) {
    return _Interactive(
      builder: (context, hovered) {
        final c = hovered ? Colors.white : _kMuted;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.layoutGrid, size: 15, color: c),
            const SizedBox(width: 8),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: _t(12, w: FontWeight.w500, color: c),
              child: const Text(AppInfo.name),
            ),
          ],
        );
      },
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  SEARCH / PALETTE
// ─────────────────────────────────────────────────────────────
class _PaletteTrigger extends ConsumerWidget {
  const _PaletteTrigger({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Align(
      alignment: Alignment.center,
      child: _Interactive(
        pressScale: 0.985,
        onTap: () => ref.read(shellProvider.notifier).setPalette(true),
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          height: 34,
          constraints: const BoxConstraints(maxWidth: 560),
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(17),
            color: Colors.white.withValues(alpha: hovered ? 0.07 : 0.045),
            border: Border.all(
              color: hovered ? _kPink.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.08),
            ),
            boxShadow: hovered
                ? [BoxShadow(color: _kPink.withValues(alpha: 0.10), blurRadius: 14)]
                : const [],
          ),
          child: Row(
            children: [
              Icon(LucideIcons.search, size: 15, color: hovered ? Colors.white : _kMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Search or jump to…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _t(12, color: _kMutedSoft),
                ),
              ),
              if (!compact)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                  ),
                  child: Text('⌘K', style: _t(10, w: FontWeight.w600, color: _kMuted)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  CLOCK
// ─────────────────────────────────────────────────────────────
class _Clock extends ConsumerWidget {
  const _Clock({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Sadece dakika değiştiğinde yeniden çizilir (kasma yok).
    final stamp = ref.watch(clockProvider.select((d) => '${Fmt.time24(d)}|${Fmt.weekday(d)}'));
    final parts = stamp.split('|');
    final time = parts.first;
    final day = parts.length > 1 ? parts[1] : '';
    final dayShort = day.length > 3 ? day.substring(0, 3) : day;

    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 11),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(15),
        color: Colors.white.withValues(alpha: 0.035),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const PulsingDot(color: _kGreen, size: 6),
          const SizedBox(width: 8),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (c, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween<Offset>(begin: const Offset(0, 0.35), end: Offset.zero).animate(a),
                child: c,
              ),
            ),
            child: Text(
              time,
              key: ValueKey(time),
              style: _t(12, w: FontWeight.w500, color: const Color(0xFFD6D8DE), tabular: true),
            ),
          ),
          if (!compact) ...[
            const SizedBox(width: 7),
            Text(dayShort, style: _t(12, color: _kMutedSoft)),
          ],
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  ICON ACTIONS
// ─────────────────────────────────────────────────────────────
class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    this.onTap,
    this.tooltip,
    this.badge = false,
    this.pulsing = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final bool badge;
  final bool pulsing;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(tooltip ?? ''),
      waitDuration: const Duration(milliseconds: 500),
      child: _Interactive(
        onTap: onTap,
        pressScale: 0.9,
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withValues(alpha: hovered ? 0.07 : 0),
          ),
          child: Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Icon(icon, size: 17, color: hovered ? Colors.white : const Color(0xFFC9CCD3)),
              if (badge)
                PositionedDirectional(
                  top: 5,
                  end: 6,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _kPink,
                      shape: BoxShape.circle,
                      border: Border.all(color: _kBarTop, width: 1.3),
                      boxShadow: [BoxShadow(color: _kPink.withValues(alpha: 0.7), blurRadius: 7)],
                    ),
                  ),
                ),
              if (pulsing)
                const PositionedDirectional(
                  bottom: 7,
                  end: 7,
                  child: PulsingDot(color: _kGreen, size: 4),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  ACCOUNT MENU
// ─────────────────────────────────────────────────────────────
class _AccountMenu extends ConsumerWidget {
  const _AccountMenu({required this.info, required this.compact});

  final ShellInfo info;
  final bool compact;

  String _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PopupMenuButton<String>(
      offset: const Offset(0, 42),
      color: const Color(0xFF14161C),
      elevation: 12,
      tooltip: '',
      constraints: const BoxConstraints(minWidth: 200),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: Colors.white.withValues(alpha: 0.09)),
      ),
      onSelected: (value) async {
        switch (value) {
          case 'signout':
            await branch_scope.signOutAndReset(ref);
            if (context.mounted) context.go('/login');
            break;
          case 'plan':
            context.go('/app/subscription');
            break;
          case 'settings':
            context.go('/app/settings');
            break;
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem<String>(
          enabled: false,
          height: 50,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(info.ownerName, style: _t(12, w: FontWeight.w600)),
              const SizedBox(height: 3),
              Text(info.merchantName, style: _t(10, color: _kMutedSoft)),
            ],
          ),
        ),
        const PopupMenuDivider(),
        _menuItem('plan', LucideIcons.crown, 'Subscription · ${info.planName}'),
        _menuItem('settings', LucideIcons.settings, 'Workspace settings'),
        _menuItem('signout', LucideIcons.logOut, 'Sign out'),
      ],
      child: _Interactive(
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.fromLTRB(3, 3, 8, 3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: Colors.white.withValues(alpha: hovered ? 0.05 : 0),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF232634), Color(0xFF171923)],
                  ),
                  border: Border.all(color: Colors.white.withValues(alpha: hovered ? 0.22 : 0.10)),
                ),
                child: Text(
                  _initials(info.ownerName),
                  style: _t(11, w: FontWeight.w600, color: const Color(0xFFE6E8EE)),
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 9),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 120),
                  child: Text(
                    info.ownerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(12, w: FontWeight.w600),
                  ),
                ),
              ],
              const SizedBox(width: 7),
              AnimatedRotation(
                turns: hovered ? 0.5 : 0,
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                child: const Icon(LucideIcons.chevronDown, size: 13, color: Color(0xFFC9CCD3)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  PopupMenuItem<String> _menuItem(String value, IconData icon, String label) {
    return PopupMenuItem<String>(
      value: value,
      height: 36,
      child: Row(
        children: [
          Icon(icon, size: 13, color: _kMuted),
          const SizedBox(width: 10),
          Text(label, style: _t(11.5)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  SUBSCRIPTION / TRIAL BANNER
// ─────────────────────────────────────────────────────────────
class SubscriptionBanner extends ConsumerStatefulWidget {
  const SubscriptionBanner({super.key});

  @override
  ConsumerState<SubscriptionBanner> createState() => _SubscriptionBannerState();
}

class _SubscriptionBannerState extends ConsumerState<SubscriptionBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(seconds: 14))..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final infoAsync = ref.watch(shellInfoProvider);
    final info = infoAsync.asData?.value ?? ShellInfo.empty();

    // Yüklenmeden (ör. hesap değişiminde) banner gösterilmez; abonelik aktifse ve trial değilse gizli
    if (!info.isLoaded || (info.isSubActive && !info.isTrial && !info.isExpired)) {
      return const SizedBox.shrink();
    }

    final compact = MediaQuery.sizeOf(context).width < 900;
    final expired = info.isExpired;
    final gate = ref.watch(subscriptionGateProvider);

    final String title;
    final String? status;
    final String message;

    if (gate.inGrace) {
      // Ücretli abonelik bitti: hesap donmadan önce 3 günlük yenileme süresi.
      final msLeft = gate.graceUntil - DateTime.now().millisecondsSinceEpoch;
      final daysLeft = (msLeft / 86400000).ceil().clamp(1, 3);
      title = 'Subscription ended';
      status = daysLeft == 1 ? '1 day left' : '$daysLeft days left';
      message = 'Renew now. If it is not renewed in time, your account will be frozen.';
    } else if (expired) {
      title = 'Account Frozen';
      status = null;
      message = info.isTrial
          ? 'Your trial has expired. Renew now to keep your service code active.'
          : 'Your subscription has ended. Renew now to keep your service code active.';
    } else {
      title = 'Trial';
      // Bitiş tarihi kayıtlı değilse uydurma gün sayısı gösterilmez.
      status = !info.hasEndDate ? null : (info.daysLeft == 1 ? '1 day left' : '${info.daysLeft} days left');
      message = info.hasEndDate && info.daysLeft <= 1
          ? 'Your trial ends tomorrow. Choose a plan to keep your service code live.'
          : 'Everything is unlocked during your trial. Pick a plan before it ends to avoid interruption.';
    }

    final content = Container(
      height: 44,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _kPink.withValues(alpha: 0.20)),
        boxShadow: [
          BoxShadow(color: _kCrimsonDeep.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 8)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Stack(
          children: [
            // Flutter ile çizilen arka plan şekilleri
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: _BannerPainter(_ctrl)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Row(
                children: [
                  // Hourglass kutusu
                  AnimatedBuilder(
                    animation: _ctrl,
                    builder: (context, child) => Transform.rotate(
                      angle: math.sin(_ctrl.value * math.pi * 2 * 7) * 0.10,
                      child: child,
                    ),
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            _kCrimsonBright.withValues(alpha: 0.55),
                            _kCrimsonDeep.withValues(alpha: 0.75),
                          ],
                        ),
                        border: Border.all(color: _kPink.withValues(alpha: 0.30)),
                      ),
                      child: Icon(
                        expired ? LucideIcons.lock : LucideIcons.hourglass,
                        size: 15,
                        color: const Color(0xFFFF4A6E),
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  const _VDivider(height: 20, color: Color(0x55FFFFFF)),
                  const SizedBox(width: 11),
                  Text(title, style: _t(12, w: FontWeight.w500)),
                  if (status != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      width: 3,
                      height: 3,
                      decoration: const BoxDecoration(color: _kPink, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Text(status, style: _t(12, w: FontWeight.w600, color: _kPink)),
                  ],
                  const SizedBox(width: 11),
                  const _VDivider(height: 20, color: Color(0x55FFFFFF)),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Text(
                      message,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _t(11.5, color: const Color(0xFFC4C6CE)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _ChoosePlanButton(
                    label: expired ? 'Fix Billing' : 'Choose Plan',
                    compact: compact,
                    onTap: () => context.go('/app/subscription'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 750),
        curve: Curves.easeOutCubic,
        child: content,
        builder: (context, v, child) => Opacity(
          opacity: v,
          child: Transform.translate(offset: Offset(0, (1 - v) * -8), child: child),
        ),
      ),
    );
  }
}

class _ChoosePlanButton extends StatelessWidget {
  const _ChoosePlanButton({required this.label, required this.onTap, required this.compact});

  final String label;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return _Interactive(
      onTap: onTap,
      pressScale: 0.95,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
        height: 29,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: hovered
                ? const [_kCrimsonBright, _kCrimsonDeep]
                : const [_kCrimsonMid, Color(0xFF5E0A22)],
          ),
          border: Border.all(color: _kPink.withValues(alpha: hovered ? 0.65 : 0.35)),
          boxShadow: [
            BoxShadow(
              color: _kPink.withValues(alpha: hovered ? 0.45 : 0.22),
              blurRadius: hovered ? 18 : 12,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: _t(12, w: FontWeight.w600)),
            const SizedBox(width: 8),
            AnimatedSlide(
              offset: Offset(hovered ? 0.25 : 0, 0),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: const Icon(LucideIcons.arrowRight, size: 14, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  BANNER BACKGROUND PAINTER (akıcı dalga şekilleri)
// ─────────────────────────────────────────────────────────────
class _BannerPainter extends CustomPainter {
  _BannerPainter(this.anim) : super(repaint: anim);

  final Animation<double> anim;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final t = anim.value * math.pi * 2;
    final rect = Offset.zero & size;

    // Zemin
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFF3A0A1B), Color(0xFF260813), Color(0xFF3B0B1D)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(rect),
    );

    // Sol yumuşak parıltı (hourglass arkası)
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(-0.97 + math.sin(t) * 0.02, 0),
          radius: 0.55,
          colors: [_kPink.withValues(alpha: 0.16), Colors.transparent],
        ).createShader(rect),
    );

    // Dalga 1 (sağ-orta, çapraz)
    final dx1 = math.sin(t) * w * 0.012;
    final p1 = Path()
      ..moveTo(w * 0.60 + dx1, h + 4)
      ..cubicTo(w * 0.67 + dx1, h * 0.60, w * 0.76 + dx1, h * 0.10, w * 0.83 + dx1, -4)
      ..lineTo(w + 4, -4)
      ..lineTo(w + 4, h + 4)
      ..close();
    canvas.drawPath(
      p1,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [_kCrimsonBright.withValues(alpha: 0.0), _kCrimsonBright.withValues(alpha: 0.30)],
        ).createShader(Rect.fromLTWH(w * 0.55, 0, w * 0.45, h)),
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * 0.60 + dx1, h + 4)
        ..cubicTo(w * 0.67 + dx1, h * 0.60, w * 0.76 + dx1, h * 0.10, w * 0.83 + dx1, -4),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = _kPink.withValues(alpha: 0.18),
    );

    // Dalga 2 (daha sağda, daha parlak)
    final dx2 = math.cos(t) * w * 0.010;
    final p2 = Path()
      ..moveTo(w * 0.86 + dx2, h + 4)
      ..cubicTo(w * 0.90 + dx2, h * 0.70, w * 0.94 + dx2, h * 0.30, w * 0.985 + dx2, -4)
      ..lineTo(w + 4, -4)
      ..lineTo(w + 4, h + 4)
      ..close();
    canvas.drawPath(
      p2,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [_kCrimsonMid.withValues(alpha: 0.10), _kPink.withValues(alpha: 0.26)],
        ).createShader(Rect.fromLTWH(w * 0.85, 0, w * 0.15, h)),
    );

    // Üst kenar ince ışık çizgisi
    canvas.drawLine(
      const Offset(0, 0.5),
      Offset(w, 0.5),
      Paint()
        ..strokeWidth = 1
        ..shader = LinearGradient(
          colors: [Colors.transparent, Colors.white.withValues(alpha: 0.10), Colors.transparent],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _BannerPainter old) => old.anim != anim;
}
