import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/animations.dart';
import '../../core/constants.dart';
import '../../providers/providers.dart'; // shellProvider (collapse/expand)
import '../../providers/provider1.dart' as branch_scope; // gerçek (RTDB) randevu rozeti
import '../../providers/shell_info_provider.dart';
import '../../data/models/shell_info_model.dart';
import '../../core/i18n/i18n.dart';
import '../../providers/finance_providers.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  Palette (bu dosyaya özel, AppColors'a bağımlılık yok)
// ─────────────────────────────────────────────────────────────────────────────
class _C {
  static const bg1 = Color(0xFF0C0D12);
  static const bg2 = Color(0xFF06070A);
  static const rose = Color(0xFFF43F5E);
  static const roseSoft = Color(0xFFFF8CA3);
  static const roseDeep = Color(0xFF9F1239);
  static const maroon = Color(0xFF5B0F26);
  static const jade = Color(0xFF10D98C);
  static const gold = Color(0xFFF5B942);
  static const amber = Color(0xFFF59E0B);
  static const crimson = Color(0xFFEF4444);
  static const text = Color(0xFFF4F4F6);
  static const textDim = Color(0xFF9A9BA7);
  static const textMute = Color(0xFF6A6B78);
}

const _expandedWidth = 280.0;
const _collapsedWidth = 84.0;
const _ease = Curves.easeOutCubic;

// ─────────────────────────────────────────────────────────────────────────────
//  SIDEBAR
// ─────────────────────────────────────────────────────────────────────────────
class Sidebar extends ConsumerStatefulWidget {
  const Sidebar({
    super.key,
    required this.location,
    this.systemOnline = true,
    this.onLogout,
  });

  final String location;

  /// "System Online" kartını yönetir (bağlantı / backend durumunu bağlayabilirsin).
  final bool systemOnline;

  /// Çıkış butonu. Verilmezse '/login' rotasına gider.
  final VoidCallback? onLogout;

  @override
  ConsumerState<Sidebar> createState() => _SidebarState();
}

class _SidebarState extends ConsumerState<Sidebar> with SingleTickerProviderStateMixin {
  late final AnimationController _ambient =
      AnimationController(vsync: this, duration: const Duration(seconds: 9))..repeat();

  /// Arka plan / dalga / shimmer animasyonları için ~25 fps'e düşürülmüş değer.
  /// Yavaş ve yumuşak hareketlerde göz farkı görmez ama GPU/CPU yükü ciddi azalır.
  final ValueNotifier<double> _t = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _ambient.addListener(_tick);
  }

  void _tick() {
    final v = _ambient.value;
    if ((v - _t.value).abs() >= 0.004 || v < _t.value) _t.value = v;
  }

  @override
  void dispose() {
    _ambient.removeListener(_tick);
    _ambient.dispose();
    _t.dispose();
    super.dispose();
  }

  bool _isActive(NavItem item) =>
      widget.location == item.path || widget.location.startsWith('${item.path}/');

  @override
  Widget build(BuildContext context) {
    final expanded = ref.watch(shellProvider.select((s) => s.sidebarExpanded));
    final info = ref.watch(shellInfoProvider).when(
          data: (i) => i,
          loading: () => ShellInfo.empty(),
          error: (_, __) => ShellInfo.empty(),
        );

    final targetWidth = expanded ? _expandedWidth : _collapsedWidth;
    // Görülmemiş randevu sayısı (aktif şube kapsamında, canlı)
    final unseenAppointments = ref.watch(branch_scope.unseenAppointmentsCountProvider);

    // Navigasyon listesi (constants.dart'tan dinamik)
    final nav = <Widget>[];
    var i = 0;
    // Personel modunda yalnızca görüntüleme izni olan sayfalar.
    final access = ref.watch(accessScopeProvider);
    for (final group in navGroups) {
      final visible = group.items.where((e) => e.path != '/app/settings' && access.canRoute(e.path)).toList();
      final items = [
        ...visible.where((e) => e.path == '/app/live'),
        ...visible.where((e) => e.path != '/app/live'),
      ];
      if (items.isEmpty) continue;
      if (group.title != 'Overview') {
        nav.add(_Entrance(
          key: ValueKey('g-${group.title}'),
          delay: 120 + (i++) * 45,
          child: _GroupLabel(label: group.title, expanded: expanded),
        ));
      }
      for (final item in items) {
        nav.add(_Entrance(
          key: ValueKey('n-${item.path}'),
          delay: 120 + (i++) * 45,
          child: _NavTile(
            item: item,
            expanded: expanded,
            active: _isActive(item),
            ambient: _t,
            badge: item.path == '/app/appointments' ? unseenAppointments : 0,
          ),
        ));
      }
      nav.add(const SizedBox(height: 4));
    }

    return RepaintBoundary(
      child: Material(
      type: MaterialType.transparency,
      child: AnimatedContainer(
        duration: Motion.normal,
        curve: Motion.out,
        width: targetWidth,
        decoration: const BoxDecoration(
          border: Border(right: BorderSide(color: Color(0x14FFFFFF), width: 1)),
        ),
        child: ClipRect(
          child: Stack(
            children: [
              // Arka plan: gradient + kıpırdayan dalgalar + üst köşe parlaması
              Positioned.fill(
                child: RepaintBoundary(
                  child: CustomPaint(painter: _BackgroundPainter(_t)),
                ),
              ),
              // İçerik: hedef genişlikte yerleşir, kap büyürken "açılma" efekti verir
              OverflowBox(
                alignment: AlignmentDirectional.topStart,
                minWidth: targetWidth,
                maxWidth: targetWidth,
                child: Column(
                  children: [
                    _Header(expanded: expanded),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: expanded ? 14 : 18),
                      child: _SystemCard(
                        expanded: expanded,
                        online: widget.systemOnline,
                        ambient: _t,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: ScrollConfiguration(
                        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
                        child: ListView(
                          padding: EdgeInsets.fromLTRB(expanded ? 14 : 14, 2, expanded ? 14 : 14, 10),
                          children: nav,
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: expanded ? 14 : 18),
                      child: _PlanCard(expanded: expanded, info: info),
                    ),
                    _Footer(
                      expanded: expanded,
                      settingsActive: widget.location.startsWith('/app/settings'),
                      // Önceden yalnızca /login'e gidiyordu: Firebase oturumu açık kaldığı için
                      // yönlendirici kullanıcıyı panele geri gönderiyordu.
                      onLogout: widget.onLogout ??
                          () async {
                            await branch_scope.signOutAndReset(ref);
                            if (context.mounted) context.go('/login');
                          },
                    ),
                  ],
                ),
              ),
              // Kenar tutacağı (collapse / expand)
              PositionedDirectional(
                end: 0,
                top: 0,
                bottom: 0,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: _EdgeHandle(
                    expanded: expanded,
                    onTap: () => ref.read(shellProvider.notifier).toggleSidebar(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  HEADER
// ─────────────────────────────────────────────────────────────────────────────
class _Header extends StatelessWidget {
  const _Header({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 76,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: expanded ? 16 : 0),
        child: Row(
          mainAxisAlignment: expanded ? MainAxisAlignment.start : MainAxisAlignment.center,
          children: [
            const _LogoMark(size: 38),
            if (expanded) ...[
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppInfo.name,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: GoogleFonts.outfit(
                        fontSize: 21, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: -0.6, height: 1.05,
                      ),
                    ),
                    Text(
                      'Console',
                      style: GoogleFonts.inter(fontSize: 11.5, color: _C.textDim, letterSpacing: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LogoMark extends StatelessWidget {
  const _LogoMark({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(size * 0.3);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [BoxShadow(color: _C.rose.withValues(alpha: 0.30), blurRadius: 20, spreadRadius: -2)],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Image.asset(
          'assets/images/r_logo.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          filterQuality: FilterQuality.high,
          errorBuilder: (_, __, ___) => _FallbackLogo(size: size),
        ),
      ),
    );
  }
}

class _FallbackLogo extends StatelessWidget {
  const _FallbackLogo({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFC21F4B), _C.maroon],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
        boxShadow: [BoxShadow(color: _C.rose.withValues(alpha: 0.35), blurRadius: 20, spreadRadius: -2)],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: 0, left: 0, right: 0, height: size * 0.5,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.vertical(top: Radius.circular(size * 0.3)),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.white.withValues(alpha: 0.18), Colors.white.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
          Text(
            'R',
            style: GoogleFonts.outfit(
              fontSize: size * 0.62, fontWeight: FontWeight.w800, color: Colors.white, height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  SYSTEM STATUS CARD
// ─────────────────────────────────────────────────────────────────────────────
class _SystemCard extends StatelessWidget {
  const _SystemCard({required this.expanded, required this.online, required this.ambient});

  final bool expanded;
  final bool online;
  final ValueListenable<double> ambient;

  @override
  Widget build(BuildContext context) {
    final tone = online ? _C.jade : _C.crimson;

    if (!expanded) {
      return Tooltip(
        message: tr(online ? 'System Online' : 'System Offline'),
        child: Center(
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: Colors.white.withValues(alpha: 0.035),
              border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
            ),
            child: Center(child: _PulseDot(color: tone, size: 9)),
          ),
        ),
      );
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      curve: _ease,
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white.withValues(alpha: 0.055), Colors.white.withValues(alpha: 0.015)],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        children: [
          _PulseDot(color: tone, size: 9),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  online ? 'System Online' : 'System Offline',
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: GoogleFonts.inter(fontSize: 11.5, fontWeight: FontWeight.w500, color: _C.text),
                ),
                const SizedBox(height: 2),
                Text(
                  online ? 'All systems are running smoothly' : 'Reconnecting…',
                  maxLines: 1,
                  overflow: TextOverflow.clip,
                  style: GoogleFonts.inter(fontSize: 9.5, color: _C.textDim),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 40,
            height: 22,
            child: RepaintBoundary(
              child: CustomPaint(painter: _WavePainter(ambient, tone, online)),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  SECTION LABEL
// ─────────────────────────────────────────────────────────────────────────────
class _GroupLabel extends StatelessWidget {
  const _GroupLabel({required this.label, required this.expanded});

  final String label;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 22),
        child: Container(height: 1, color: Colors.white.withValues(alpha: 0.07)),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 6, 6),
      child: Row(
        children: [
          Text(
            label.toUpperCase(),
            style: GoogleFonts.inter(
              fontSize: 9, fontWeight: FontWeight.w600, letterSpacing: 2.2, color: _C.textMute,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 1,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [Colors.white.withValues(alpha: 0.10), Colors.white.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  NAV TILE
// ─────────────────────────────────────────────────────────────────────────────
class _NavTile extends StatelessWidget {
  const _NavTile({
    required this.item,
    required this.expanded,
    required this.active,
    required this.ambient,
    this.badge = 0,
  });

  final NavItem item;
  final bool expanded;
  final bool active;
  final ValueListenable<double> ambient;

  /// Okunmamış sayaç (0 ise gizli)
  final int badge;

  @override
  Widget build(BuildContext context) {
    final isLive = item.path == '/app/live';
    final label = isLive ? 'Live Status' : item.label;
    return _Interactive(
      tooltip: expanded ? null : (badge > 0 ? '${tr(label)} · $badge ${tr('new')}' : tr(label)),
      onTap: () => context.go(item.path),
      builder: (context, hover, down) =>
          isLive ? _liveTile(hover) : _regularTile(hover),
    );
  }

  // ── Featured "Live Status" ────────────────────────────────────────────────
  Widget _liveTile(bool hover) {
    const dur = Duration(milliseconds: 260);

    if (!expanded) {
      return Container(
        height: 46,
        margin: const EdgeInsets.only(bottom: 5),
        alignment: Alignment.center,
        child: AnimatedContainer(
          duration: dur,
          curve: _ease,
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: active
                  ? [const Color(0xFFC21F4B), _C.maroon]
                  : [Colors.white.withValues(alpha: hover ? 0.10 : 0.06), Colors.white.withValues(alpha: 0.02)],
            ),
            border: Border.all(color: active ? _C.rose.withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.08)),
            boxShadow: active ? [BoxShadow(color: _C.rose.withValues(alpha: 0.35), blurRadius: 16)] : null,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(item.icon, size: 16, color: Colors.white),
              const PositionedDirectional(top: 5, end: 5, child: _PulseDot(color: _C.rose, size: 5)),
            ],
          ),
        ),
      );
    }

    return AnimatedContainer(
      duration: dur,
      curve: _ease,
      height: 44,
      margin: const EdgeInsets.only(bottom: 5),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        gradient: LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: active
              ? [const Color(0xFF8A1236).withValues(alpha: 0.62), const Color(0xFF3A0D1E).withValues(alpha: 0.40)]
              : hover
                  ? [const Color(0xFF8A1236).withValues(alpha: 0.28), const Color(0xFF3A0D1E).withValues(alpha: 0.18)]
                  : [Colors.white.withValues(alpha: 0.05), Colors.white.withValues(alpha: 0.02)],
        ),
        border: Border.all(
          color: active
              ? _C.rose.withValues(alpha: 0.30)
              : hover
                  ? _C.rose.withValues(alpha: 0.18)
                  : Colors.white.withValues(alpha: 0.07),
        ),
        boxShadow: active ? [BoxShadow(color: _C.rose.withValues(alpha: 0.12), blurRadius: 24, offset: const Offset(0, 8))] : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            if (active)
              Positioned.fill(
                child: IgnorePointer(child: CustomPaint(painter: _ShimmerPainter(ambient))),
              ),
            // sol parlayan çubuk
            PositionedDirectional(
              start: 0,
              child: AnimatedContainer(
                duration: dur,
                curve: _ease,
                width: 4,
                height: active ? 24 : 0,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [_C.roseSoft, _C.rose],
                  ),
                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)),
                  boxShadow: [BoxShadow(color: _C.rose.withValues(alpha: 0.8), blurRadius: 12)],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  AnimatedScale(
                    scale: hover ? 1.1 : 1,
                    duration: dur,
                    curve: _ease,
                    child: Icon(item.icon, size: 17, color: Colors.white),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Live Status',
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      style: GoogleFonts.inter(
                        fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white, letterSpacing: -0.1,
                      ),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      color: _C.rose.withValues(alpha: 0.14),
                      border: Border.all(color: _C.rose.withValues(alpha: 0.45)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const _PulseDot(color: _C.rose, size: 4),
                        const SizedBox(width: 4),
                        Text(
                          'Live',
                          style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.w600, color: _C.roseSoft),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Regular tile ──────────────────────────────────────────────────────────
  Widget _regularTile(bool hover) {
    const dur = Duration(milliseconds: 240);
    final iconBox = AnimatedContainer(
      duration: dur,
      curve: _ease,
      width: expanded ? 30 : 36,
      height: expanded ? 30 : 36,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: active
              ? [_C.rose.withValues(alpha: 0.28), _C.maroon.withValues(alpha: 0.35)]
              : [const Color(0xFF1B1C23), const Color(0xFF111217)],
        ),
        border: Border.all(
          color: active
              ? _C.rose.withValues(alpha: 0.45)
              : hover
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.white.withValues(alpha: 0.05),
        ),
        boxShadow: active ? [BoxShadow(color: _C.rose.withValues(alpha: 0.25), blurRadius: 14)] : null,
      ),
      child: AnimatedScale(
        scale: hover ? 1.12 : 1,
        duration: dur,
        curve: _ease,
        child: Icon(
          item.icon,
          size: 14,
          color: active ? _C.roseSoft : (hover ? Colors.white : _C.text.withValues(alpha: 0.85)),
        ),
      ),
    );

    return AnimatedContainer(
      duration: dur,
      curve: _ease,
      height: 40,
      margin: const EdgeInsets.only(bottom: 3),
      padding: EdgeInsets.symmetric(horizontal: expanded ? 6 : 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        gradient: LinearGradient(
          colors: active
              ? [_C.rose.withValues(alpha: 0.16), _C.rose.withValues(alpha: 0.02)]
              : hover
                  ? [Colors.white.withValues(alpha: 0.05), Colors.white.withValues(alpha: 0.015)]
                  : [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0)],
        ),
        border: Border.all(
          color: active
              ? _C.rose.withValues(alpha: 0.22)
              : hover
                  ? Colors.white.withValues(alpha: 0.06)
                  : Colors.white.withValues(alpha: 0),
        ),
      ),
      child: expanded
          ? Row(
              children: [
                iconBox,
                const SizedBox(width: 10),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: dur,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: active || hover ? Colors.white : _C.text.withValues(alpha: 0.9),
                    ),
                    child: Text(item.label, maxLines: 1, overflow: TextOverflow.clip),
                  ),
                ),
                if (badge > 0) ...[
                  _CountBadge(count: badge),
                  const SizedBox(width: 4),
                ],
                AnimatedSlide(
                  offset: hover ? const Offset(0.35, 0) : Offset.zero,
                  duration: dur,
                  curve: _ease,
                  child: Icon(
                    LucideIcons.chevronRight,
                    size: 14,
                    color: active ? _C.roseSoft : (hover ? _C.text : _C.textMute),
                  ),
                ),
                const SizedBox(width: 3),
              ],
            )
          : Center(
              child: badge > 0
                  ? Stack(
                      clipBehavior: Clip.none,
                      children: [
                        iconBox,
                        PositionedDirectional(top: -5, end: -7, child: _CountBadge(count: badge, compact: true)),
                      ],
                    )
                  : iconBox,
            ),
    );
  }
}

/// Kenar çubuğu okunmamış sayacı (randevular). Sayı değişince yumuşak bir ölçek animasyonu yapar.
class _CountBadge extends StatelessWidget {
  const _CountBadge({required this.count, this.compact = false});

  final int count;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = count > 99 ? '99+' : '$count';
    return TweenAnimationBuilder<double>(
      key: ValueKey(count),
      tween: Tween<double>(begin: 0.6, end: 1),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOutBack,
      builder: (context, s, child) => Transform.scale(scale: s, child: child),
      child: Container(
        constraints: BoxConstraints(minWidth: compact ? 16 : 20),
        height: compact ? 16 : 20,
        padding: EdgeInsets.symmetric(horizontal: compact ? 4 : 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(colors: [_C.rose, _C.roseDeep]),
          border: Border.all(color: _C.roseSoft.withValues(alpha: 0.55), width: 0.8),
          boxShadow: [BoxShadow(color: _C.rose.withValues(alpha: 0.45), blurRadius: 10)],
        ),
        child: Text(
          text,
          maxLines: 1,
          style: GoogleFonts.inter(
            fontSize: compact ? 9 : 10.5,
            fontWeight: FontWeight.w700,
            color: Colors.white,
            height: 1,
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  PLAN CARD
// ─────────────────────────────────────────────────────────────────────────────
class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.expanded, required this.info});

  final bool expanded;
  final ShellInfo info;

  @override
  Widget build(BuildContext context) {
    final loading = !info.isLoaded;
    final expired = info.isExpired;
    final trial = info.isTrial;
    final tone = expired ? _C.crimson : (trial || info.isVerifying ? _C.amber : _C.rose);
    final icon = loading
        ? LucideIcons.crown
        : (expired ? LucideIcons.alertTriangle : (trial ? LucideIcons.sparkles : (info.isVerifying ? LucideIcons.clock : LucideIcons.crown)));
    final iconColor = expired ? _C.crimson : (trial || info.isVerifying ? _C.amber : _C.gold);

    final rawName = info.planName.trim();
    final title = loading
        ? 'Your plan'
        : expired
            ? (trial ? 'Trial ended' : 'Plan expired')
            : (rawName.toLowerCase().contains('plan') ? rawName : '$rawName Plan');
    final cta = expired ? 'Renew now' : (trial ? 'Choose a plan' : 'Manage Plan');

    if (!expanded) {
      return _Interactive(
        tooltip: loading ? tr(title) : '${tr(title)} · ${tr(_daysText())}',
        onTap: () => context.go('/app/subscription'),
        builder: (context, hover, down) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: _ease,
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [tone.withValues(alpha: hover ? 0.4 : 0.28), const Color(0xFF1A0A12)],
                ),
                border: Border.all(color: tone.withValues(alpha: hover ? 0.6 : 0.35)),
                boxShadow: [BoxShadow(color: tone.withValues(alpha: 0.18), blurRadius: 14)],
              ),
              child: Icon(icon, size: 17, color: iconColor),
            ),
          ),
        ),
      );
    }

    return _Interactive(
      onTap: () => context.go('/app/subscription'),
      builder: (context, hover, down) => AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: _ease,
        padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [tone.withValues(alpha: hover ? 0.42 : 0.32), const Color(0xFF16080F).withValues(alpha: 0.95)],
          ),
          border: Border.all(color: tone.withValues(alpha: hover ? 0.55 : 0.32)),
          boxShadow: [BoxShadow(color: tone.withValues(alpha: hover ? 0.28 : 0.14), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: ClipRRect(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              PositionedDirectional(
                end: -4,
                top: -17,
                child: IgnorePointer(
                  child: Text(
                    'R',
                    style: GoogleFonts.outfit(
                      fontSize: 72, fontWeight: FontWeight.w800, height: 1, color: Colors.white.withValues(alpha: 0.05),
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      AnimatedScale(
                        scale: hover ? 1.12 : 1,
                        duration: const Duration(milliseconds: 260),
                        curve: _ease,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            boxShadow: [BoxShadow(color: iconColor.withValues(alpha: 0.45), blurRadius: 16)],
                          ),
                          child: Icon(icon, size: 22, color: iconColor),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.clip,
                              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white),
                            ),
                            const SizedBox(height: 2),
                            _daysLine(expired, trial, tone),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    curve: _ease,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      color: Colors.white.withValues(alpha: hover ? 0.12 : 0.06),
                      border: Border.all(color: Colors.white.withValues(alpha: hover ? 0.18 : 0.09)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          cta,
                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          curve: _ease,
                          width: hover ? 10 : 6,
                        ),
                        const Icon(LucideIcons.chevronRight, size: 13, color: Colors.white),
                      ],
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

  /// Daraltılmış kart ipucu için düz metin.
  String _daysText() {
    if (info.isExpired) return info.isTrial ? 'Trial has ended' : 'Subscription has ended';
    if (!info.hasEndDate) return info.isVerifying ? 'Payment pending verification' : 'End date not set';
    final d = info.daysLeft;
    final days = d == 1 ? '1 day' : '$d days';
    if (info.isTrial) return 'Trial ends in $days';
    if (info.isVerifying) return 'Pending verification · $days left';
    if (info.isCancelling) return 'Ends in $days';
    return '$days remaining';
  }

  Widget _daysLine(bool expired, bool trial, Color tone) {
    final base = GoogleFonts.inter(fontSize: 10.5, color: _C.textDim);
    final strong = GoogleFonts.inter(fontSize: 10.5, color: tone == _C.rose ? _C.roseSoft : tone, fontWeight: FontWeight.w700);
    if (!info.isLoaded) {
      return Text('Loading subscription…', maxLines: 1, overflow: TextOverflow.clip, style: base);
    }
    if (expired) {
      return Text(trial ? 'Trial has ended' : 'Subscription has ended', maxLines: 1, overflow: TextOverflow.clip, style: base);
    }
    if (!info.hasEndDate) {
      return Text(
        info.isVerifying ? 'Payment pending verification' : 'End date not set',
        maxLines: 1,
        overflow: TextOverflow.clip,
        style: base,
      );
    }
    final d = info.daysLeft;
    final days = d == 1 ? '1 day' : '${d}d';
    final String lead;
    final String? tail;
    if (trial) {
      lead = 'Trial ends in ';
      tail = null;
    } else if (info.isVerifying) {
      lead = 'Verifying · ';
      tail = ' left';
    } else if (info.isCancelling) {
      lead = 'Ends in ';
      tail = null;
    } else {
      lead = 'Active for ';
      tail = ' remaining';
    }
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(text: lead),
          TextSpan(text: days, style: strong),
          if (tail != null) TextSpan(text: tail),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.clip,
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  FOOTER (settings + logout)
// ─────────────────────────────────────────────────────────────────────────────
class _Footer extends StatelessWidget {
  const _Footer({required this.expanded, required this.settingsActive, required this.onLogout});

  final bool expanded;
  final bool settingsActive;
  final VoidCallback onLogout;

  @override
  Widget build(BuildContext context) {
    final settings = _Interactive(
      tooltip: tr(expanded ? null : 'Settings'),
      onTap: () => context.go('/app/settings'),
      builder: (context, hover, down) => Row(
        mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: _ease,
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: settingsActive
                    ? [_C.rose.withValues(alpha: 0.3), _C.maroon.withValues(alpha: 0.4)]
                    : [const Color(0xFF1D1E26), const Color(0xFF111217)],
              ),
              border: Border.all(
                color: settingsActive
                    ? _C.rose.withValues(alpha: 0.5)
                    : Colors.white.withValues(alpha: hover ? 0.16 : 0.07),
              ),
            ),
            child: AnimatedRotation(
              turns: hover ? 0.02 : 0,
              duration: const Duration(milliseconds: 300),
              child: Icon(
                LucideIcons.user,
                size: 14,
                color: settingsActive ? _C.roseSoft : (hover ? Colors.white : _C.text),
              ),
            ),
          ),
          if (expanded) ...[
            const SizedBox(width: 8),
            Expanded(
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 220),
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: settingsActive ? FontWeight.w600 : FontWeight.w400,
                  color: settingsActive || hover ? Colors.white : _C.textDim,
                ),
                child: const Text('Settings', maxLines: 1, overflow: TextOverflow.clip),
              ),
            ),
          ],
        ],
      ),
    );

    final logout = _Interactive(
      tooltip: tr('Log out'),
      onTap: onLogout,
      builder: (context, hover, down) => AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: _ease,
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: hover ? _C.rose.withValues(alpha: 0.14) : Colors.transparent,
        ),
        child: AnimatedSlide(
          offset: hover ? const Offset(0.06, 0) : Offset.zero,
          duration: const Duration(milliseconds: 220),
          child: Icon(LucideIcons.logOut, size: 15, color: hover ? _C.roseSoft : _C.textDim),
        ),
      ),
    );

    if (!expanded) {
      return Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 12),
        child: Column(
          children: [settings, const SizedBox(height: 4), logout],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 12, 12),
      child: Row(
        children: [
          Expanded(child: settings),
          Container(width: 1, height: 20, color: Colors.white.withValues(alpha: 0.09)),
          const SizedBox(width: 8),
          logout,
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  EDGE HANDLE (collapse / expand)
// ─────────────────────────────────────────────────────────────────────────────
class _EdgeHandle extends StatelessWidget {
  const _EdgeHandle({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Interactive(
      tooltip: tr(expanded ? 'Collapse' : 'Expand'),
      onTap: onTap,
      builder: (context, hover, down) => AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: _ease,
        width: hover ? 18 : 12,
        height: hover ? 64 : 48,
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.horizontal(left: Radius.circular(12)),
          color: hover ? _C.rose.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.05),
          border: Border.all(color: hover ? _C.rose.withValues(alpha: 0.4) : Colors.white.withValues(alpha: 0.07)),
        ),
        child: Center(
          child: AnimatedRotation(
            turns: expanded ? 0 : 0.5,
            duration: const Duration(milliseconds: 400),
            curve: _ease,
            child: Icon(LucideIcons.chevronLeft, size: 12, color: hover ? Colors.white : _C.textDim),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  HELPERS: hover/press, entrance, pulse dot
// ─────────────────────────────────────────────────────────────────────────────
class _Interactive extends StatefulWidget {
  const _Interactive({required this.onTap, required this.builder, this.tooltip});

  final VoidCallback onTap;
  final Widget Function(BuildContext context, bool hover, bool down) builder;
  final String? tooltip;

  @override
  State<_Interactive> createState() => _InteractiveState();
}

class _InteractiveState extends State<_Interactive> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    Widget w = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() {
        _hover = false;
        _down = false;
      }),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOut,
          child: widget.builder(context, _hover, _down),
        ),
      ),
    );
    final tip = widget.tooltip;
    if (tip != null && tip.isNotEmpty) {
      w = Tooltip(message: tr(tip), waitDuration: const Duration(milliseconds: 300), child: w);
    }
    return w;
  }
}

/// Soldan kayarak + fade ile giren, gecikmeli (stagger) giriş animasyonu.
class _Entrance extends StatefulWidget {
  const _Entrance({super.key, required this.delay, required this.child});

  final int delay;
  final Widget child;

  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance> {
  bool _show = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delay), () {
      if (mounted) setState(() => _show = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSlide(
      offset: _show ? Offset.zero : const Offset(-0.10, 0),
      duration: const Duration(milliseconds: 520),
      curve: _ease,
      child: AnimatedOpacity(
        opacity: _show ? 1 : 0,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Nefes alan halkalı canlı nokta.
class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color, this.size = 8});

  final Color color;
  final double size;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _dot({double blur = 0}) => Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.color,
          boxShadow: blur > 0 ? [BoxShadow(color: widget.color.withValues(alpha: 0.8), blurRadius: blur)] : null,
        ),
      );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeOut.transform(_c.value);
          return Stack(
            alignment: Alignment.center,
            clipBehavior: Clip.none,
            children: [
              Opacity(
                opacity: (1 - t) * 0.55,
                child: Transform.scale(scale: 1 + t * 2.2, child: _dot()),
              ),
              _dot(blur: widget.size * 1.3),
            ],
          );
        },
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  PAINTERS
// ─────────────────────────────────────────────────────────────────────────────
class _BackgroundPainter extends CustomPainter {
  _BackgroundPainter(this.t) : super(repaint: t);

  final ValueListenable<double> t;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // taban
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_C.bg1, _C.bg2],
        ).createShader(rect),
    );

    final p = t.value * 2 * math.pi;

    // sol üst köşe kırmızı parlama (nefes alır)
    final glowR = size.width * (1.05 + 0.08 * math.sin(p));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.topLeft,
          radius: glowR / size.shortestSide * 0.9,
          colors: [_C.roseDeep.withValues(alpha: 0.34), _C.maroon.withValues(alpha: 0.10), Colors.transparent],
          stops: const [0, 0.45, 1],
        ).createShader(rect),
    );

    // alttaki yumuşak dalgalar
    void wave(double baseY, double amp, double phase, double alpha) {
      final path = Path()..moveTo(0, size.height);
      final y0 = size.height * baseY;
      path.lineTo(0, y0 + math.sin(p + phase) * amp);
      path.cubicTo(
        size.width * 0.35, y0 - amp * 2.2 + math.sin(p * 1.0 + phase + 1) * amp,
        size.width * 0.55, y0 + amp * 1.6 + math.cos(p + phase) * amp,
        size.width, y0 - size.height * 0.16 + math.sin(p + phase + 2) * amp,
      );
      path.lineTo(size.width, size.height);
      path.close();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: [_C.rose.withValues(alpha: alpha), _C.maroon.withValues(alpha: alpha * 0.2)],
          ).createShader(rect),
      );
    }

    wave(0.62, 14, 0, 0.085);
    wave(0.76, 12, 2.1, 0.07);
  }

  @override
  bool shouldRepaint(covariant _BackgroundPainter old) => false;
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.t, this.color, this.active) : super(repaint: t);

  final ValueListenable<double> t;
  final Color color;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = t.value * 2 * math.pi * 2; // hızlı akış
    final path = Path();
    for (double x = 0; x <= size.width; x += 1.5) {
      final u = x / size.width;
      final env = math.sin(math.pi * u).clamp(0.0, 1.0);
      final amp = active ? 1.0 : 0.25;
      final y = size.height / 2 +
          (math.sin(u * 2 * math.pi * 1.2 + phase) * size.height * 0.26 +
                  math.sin(u * 2 * math.pi * 2.6 - phase * 1.4) * size.height * 0.10) *
              env *
              amp;
      if (x == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final rect = Offset.zero & size;
    final shader = LinearGradient(colors: [color.withValues(alpha: 0), color, color]).createShader(rect);

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4)
        ..shader = shader
        ..color = color.withValues(alpha: 0.35),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) => old.color != color || old.active != active;
}

class _ShimmerPainter extends CustomPainter {
  _ShimmerPainter(this.t) : super(repaint: t);

  final ValueListenable<double> t;

  @override
  void paint(Canvas canvas, Size size) {
    // döngünün ilk %45'inde süpürür, kalanında bekler
    final v = (t.value / 0.45).clamp(0.0, 1.0);
    if (v >= 1) return;
    final eased = Curves.easeInOut.transform(v);
    final w = size.width * 0.45;
    final x = -w + (size.width + w * 2) * eased;
    final rect = Rect.fromLTWH(x, 0, w, size.height);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.09), Colors.white.withValues(alpha: 0)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _ShimmerPainter old) => false;
}
