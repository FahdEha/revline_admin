// lib/features/notifications/notifications_page.dart

import 'dart:async';
import 'dart:html' as html;
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/fcm_sender.dart';
import '../../core/file_download.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/admin_calcs.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/premium_button.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';

// ───────────────────────── Tokens & Backdrop ─────────────────────────
const _kBgAsset = 'assets/images/admin_bg_revline.png';

const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 340);

const _red = Color(0xFFE0123F);
const _redHi = Color(0xFFFF2E5F);
const _wine = Color(0xFF0A0508);
const _fillRedTop = Color(0xD0731030);
const _fillRedBot = Color(0xE03A0A1B);
const _up = Color(0xFF34D17A);
const _down = Color(0xFFFF3B62);
const _gold = Color(0xFFF2C46C);
const _cyan = Color(0xFF67D5FF);
const _plasma = Color(0xFFA78BFA);

TextStyle _pj(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) =>
    GoogleFonts.plusJakartaSans(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls, height: h);

TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls);

Color _fade(Color c, double k) => c.withValues(alpha: math.min(1.0, math.max(0.0, c.a * k)));

// ───────────────────────── Ülkeler / telefon ─────────────────────────
class _Country {
  const _Country(this.iso, this.name, this.dial);
  final String iso;
  final String name;
  final String dial;
}

const _countries = <_Country>[
  _Country('EG', 'Egypt', '20'),
  _Country('SA', 'Saudi Arabia', '966'),
  _Country('AE', 'United Arab Emirates', '971'),
  _Country('KW', 'Kuwait', '965'),
  _Country('QA', 'Qatar', '974'),
  _Country('BH', 'Bahrain', '973'),
  _Country('OM', 'Oman', '968'),
  _Country('JO', 'Jordan', '962'),
  _Country('LB', 'Lebanon', '961'),
  _Country('IQ', 'Iraq', '964'),
  _Country('SY', 'Syria', '963'),
  _Country('PS', 'Palestine', '970'),
  _Country('YE', 'Yemen', '967'),
  _Country('LY', 'Libya', '218'),
  _Country('TN', 'Tunisia', '216'),
  _Country('DZ', 'Algeria', '213'),
  _Country('MA', 'Morocco', '212'),
  _Country('SD', 'Sudan', '249'),
  _Country('TR', 'Türkiye', '90'),
  _Country('GB', 'United Kingdom', '44'),
  _Country('US', 'United States / Canada', '1'),
  _Country('DE', 'Germany', '49'),
  _Country('FR', 'France', '33'),
  _Country('IT', 'Italy', '39'),
  _Country('ES', 'Spain', '34'),
  _Country('NL', 'Netherlands', '31'),
  _Country('IN', 'India', '91'),
  _Country('PK', 'Pakistan', '92'),
];

_Country _countryByIso(String iso) {
  for (final c in _countries) {
    if (c.iso == iso) return c;
  }
  return _countries.first;
}

/// "+201012345678" / "00201012345678" yazılınca ülkeyi otomatik bulur.
({_Country country, String rest})? _detectCountry(String raw) {
  var d = raw.trim().replaceAll(RegExp(r'[\s\-()]'), '');
  if (d.startsWith('00')) d = '+${d.substring(2)}';
  if (!d.startsWith('+')) return null;
  final digits = d.substring(1);
  final sorted = [..._countries]..sort((a, b) => b.dial.length.compareTo(a.dial.length));
  for (final c in sorted) {
    if (digits.startsWith(c.dial)) return (country: c, rest: digits.substring(c.dial.length));
  }
  return null;
}

/// Her formatı E.164 rakamlarına çevirir (+ olmadan). Ülke kodu yoksa [dial] eklenir.
String _normalizePhone(String raw, String dial) {
  final s = raw.trim();
  if (s.isEmpty) return '';
  final plus = s.startsWith('+');
  final d = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.isEmpty) return '';
  if (plus) return d;
  if (d.startsWith('00')) return d.substring(2);
  if (d.startsWith('0')) return '$dial${d.substring(1)}';
  if (d.startsWith(dial) && d.length >= dial.length + 8) return d;
  return '$dial$d';
}

bool _validWa(String e164) => e164.length >= 9 && e164.length <= 15;
String _pretty(String e164) => e164.isEmpty ? '' : '+$e164';

/// Müşteri telefonunu E.164'e çevirir (ülke kodu yoksa merkezin koduyla).
String _e164Of(AppCustomer c, String fallbackDial) {
  final det = _detectCountry(c.phone);
  if (det != null) return _normalizePhone(c.phone, det.country.dial);
  return _normalizePhone(c.phone, fallbackDial);
}

// ───────────────────────── Şablonlar / segmentler ─────────────────────────
class _Tpl {
  _Tpl(this.key, this.title, this.body, this.icon, this.color);
  final String key;
  final String title;
  final String body;
  final IconData icon;
  final Color color;
}

final _templates = <_Tpl>[
  _Tpl('Car ready', 'Your car is ready', 'Hi {name}, your vehicle is ready for pickup at {center}. See you soon!', LucideIcons.checkCircle2, _up),
  _Tpl('Service due', 'Time for your service', 'Hi {name}, it has been a while! Book your next service at {center} and keep your car in top shape.', LucideIcons.wrench, _gold),
  _Tpl('Loyalty points', 'You have {points} points', 'Hi {name}, you have {points} loyalty points ({tier}) waiting at {center}. Redeem them on your next visit!', LucideIcons.star, const Color(0xFFF2BE62)),
  _Tpl('Special offer', 'A special offer for you', 'Hi {name}, enjoy an exclusive offer at {center} this week. Show this message at the desk.', LucideIcons.zap, _plasma),
  _Tpl('Booking reminder', 'Your booking is coming up', 'Hi {name}, a friendly reminder about your upcoming appointment at {center}.', LucideIcons.calendar, _cyan),
  _Tpl('We miss you', 'We miss you', 'Hi {name}, it has been a while since your last visit to {center}. Come back and enjoy a warm welcome.', LucideIcons.heart, _redHi),
  _Tpl('Thank you', 'Thank you!', 'Hi {name}, thank you for choosing {center}. We would love to hear how we did.', LucideIcons.checkCircle2, const Color(0xFFBDBAC4)),
];

const _tokens = ['{name}', '{points}', '{tier}', '{center}'];

class _Seg {
  _Seg(this.key, this.label, this.desc, this.icon, this.color);
  final String key;
  final String label;
  final String desc;
  final IconData icon;
  final Color color;
}

final _segDefs = <_Seg>[
  _Seg('all', 'All customers', 'Everyone connected to your center', LucideIcons.user, _gold),
  _Seg('platinum', 'Platinum', 'Top loyalty tier', LucideIcons.star, _cyan),
  _Seg('gold', 'Gold', 'Gold loyalty tier', LucideIcons.star, _gold),
  _Seg('silver', 'Silver', 'Silver loyalty tier', LucideIcons.star, const Color(0xFFBDBAC4)),
  _Seg('bronze', 'Bronze', 'Entry loyalty tier', LucideIcons.star, const Color(0xFFF2BE62)),
  _Seg('points', 'Has points', 'Customers with a points balance', LucideIcons.zap, _plasma),
  _Seg('redeem', 'Can redeem', 'Enough points for a reward', LucideIcons.checkCircle2, _up),
  _Seg('top', 'Top spenders', 'Your best 20% by spend', LucideIcons.wallet, _up),
  _Seg('recent', 'Recent visitors', 'Visited in the last 30 days', LucideIcons.clock, _cyan),
  _Seg('inactive', 'Win-back', 'No visit in 60+ days', LucideIcons.rotateCcw, _down),
  _Seg('booked', 'Booked this week', 'Upcoming appointments', LucideIcons.calendar, _plasma),
];

class _Ctx {
  _Ctx({required this.now, required this.minReward, required this.booked, required this.spendCut});
  final DateTime now;
  final int minReward;
  final Set<String> booked;
  final double spendCut;
}

bool _segTest(String k, AppCustomer c, _Ctx x) {
  switch (k) {
    case 'all':
      return true;
    case 'platinum':
    case 'gold':
    case 'silver':
    case 'bronze':
      return c.tier.toLowerCase() == k;
    case 'points':
      return c.points > 0;
    case 'redeem':
      return x.minReward > 0 && c.points >= x.minReward;
    case 'top':
      return x.spendCut > 0 && c.totalSpend >= x.spendCut;
    case 'recent':
      return c.visits > 0 && x.now.difference(c.lastVisit).inDays <= 30;
    case 'inactive':
      return c.visits > 0 && x.now.difference(c.lastVisit).inDays > 60;
    case 'booked':
      return x.booked.contains(c.id);
    default:
      return false;
  }
}

/// {name} {points} {tier} {center} değişkenlerini müşteriye göre doldurur.
String _fill(String t, AppCustomer? c, String center) {
  final full = (c == null || c.name.trim().isEmpty) ? 'there' : c.name.trim();
  final first = full == 'there' ? 'there' : full.split(RegExp(r'\s+')).first;
  return t
      .replaceAll('{name}', first)
      .replaceAll('{fullname}', full)
      .replaceAll('{points}', '${c?.points ?? 0}')
      .replaceAll('{tier}', c?.tier ?? 'Bronze')
      .replaceAll('{center}', center);
}

String _initials(String n) {
  final p = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  if (p.length == 1) return p[0][0].toUpperCase();
  return (p[0][0] + p[1][0]).toUpperCase();
}

PushTransport? _transportFor(AppPushConfig cfg) {
  // C-02: yalnızca güvenilir gateway; servis hesabı anahtarı tarayıcıda kullanılmaz.
  if (cfg.hasGateway) return GatewayTransport(cfg.gatewayUrl);
  return null;
}

({String label, Color color, IconData icon}) _campTone(String s) {
  switch (s) {
    case 'sent':
      return (label: 'Sent', color: _up, icon: LucideIcons.checkCircle2);
    case 'partial':
      return (label: 'Partial', color: const Color(0xFFF2BE62), icon: LucideIcons.alertTriangle);
    case 'failed':
      return (label: 'Failed', color: _down, icon: LucideIcons.xCircle);
    case 'inbox_only':
      return (label: 'Inbox only', color: _cyan, icon: LucideIcons.mail);
    case 'queued':
      return (label: 'Queued', color: const Color(0xFFF2BE62), icon: LucideIcons.clock);
    default:
      return (label: 'Sending', color: _cyan, icon: LucideIcons.send);
  }
}

({String label, Color color, IconData icon}) _resTone(String r) {
  switch (r) {
    case 'ok':
      return (label: 'Delivered to FCM', color: _up, icon: LucideIcons.checkCircle2);
    case 'inbox':
      return (label: 'In-app inbox', color: _cyan, icon: LucideIcons.mail);
    case 'failed':
      return (label: 'Failed', color: _down, icon: LucideIcons.xCircle);
    case 'invalid':
      return (label: 'Invalid token (removed)', color: const Color(0xFFF2BE62), icon: LucideIcons.alertTriangle);
    case 'no_token':
      return (label: 'No device', color: Colors.white.withValues(alpha: 0.45), icon: LucideIcons.smartphone);
    case 'opened':
      return (label: 'Chat opened', color: _up, icon: LucideIcons.messageCircle);
    case 'no_number':
      return (label: 'No number', color: Colors.white.withValues(alpha: 0.45), icon: LucideIcons.phone);
    case 'skipped':
      return (label: 'Skipped', color: Colors.white.withValues(alpha: 0.35), icon: LucideIcons.x);
    default:
      return (label: 'Pending', color: const Color(0xFFF2BE62), icon: LucideIcons.clock);
  }
}

// ───────────────────────── Merkez WhatsApp kanalı ─────────────────────────
class _WaChannel {
  const _WaChannel(this.e164, this.iso);
  final String e164; // E.164, + olmadan
  final String iso;
}

Map<dynamic, dynamic>? _dynMap(dynamic v) => v is Map ? Map<dynamic, dynamic>.from(v) : null;

/// merchants/{mid}/settings/channels — merkezin kendi WhatsApp numarası.
final _waChannelProvider = StreamProvider<_WaChannel?>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(null);
  return FirebaseDatabase.instance
      .ref('merchants')
      .child(mid)
      .child('settings')
      .child('channels')
      .onValue
      .map((e) {
    final m = _dynMap(e.snapshot.value);
    if (m == null) return null;
    final raw = m['whatsapp']?.toString().trim() ?? '';
    if (raw.isEmpty) return null;
    final e164 = _normalizePhone(raw, '20');
    final iso = m['waCountry']?.toString().trim() ?? '';
    return _WaChannel(e164, iso.isEmpty ? 'EG' : iso);
  });
});

// ───────────────────────── Overlay ─────────────────────────
Future<T?> _showSheet<T>(BuildContext context, Widget Function(BuildContext) builder, {bool dismissible = true}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.62),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: _ease, reverseCurve: Curves.easeInCubic);
      final pop = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8 * fade.value, sigmaY: 8 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero).animate(move),
              child: ScaleTransition(scale: Tween<double>(begin: 0.95, end: 1).animate(pop), child: child),
            ),
          ),
        ],
      );
    },
  );
}

/* ========================================================================== */
/* Backdrop & Glass & Motion Primitives                                       */
/* ========================================================================== */

class _PageBackdrop extends StatelessWidget {
  const _PageBackdrop();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (context, c) {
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
                      colors: [_wine.withValues(alpha: 0.0), _wine.withValues(alpha: 0.22), _wine.withValues(alpha: 0.82), _wine],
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
                      colors: [_wine.withValues(alpha: 0.76), _wine.withValues(alpha: 0.30), _wine.withValues(alpha: 0.0)],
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
                      colors: [Color(0x40B10E36), Color(0x00B10E36)],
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
                      colors: [Color(0x1CE0123F), Color(0x00E0123F)],
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _Glass extends StatefulWidget {
  const _Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.blur = 26,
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
    _enter = CurvedAnimation(parent: _in, curve: Interval(widget.delay.inMilliseconds / total, 1, curve: Curves.easeOutCubic));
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
        final ac = Curves.easeOutCubic.transform(_ac.value);
        final r = BorderRadius.circular(widget.radius);

        Color top;
        Color bottom;
        final tint = widget.tint;
        if (tint != null) {
          top = tint.withValues(alpha: 0.30 + 0.05 * h);
          bottom = tint.withValues(alpha: 0.05);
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
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom]),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: const Alignment(0, -0.1),
                colors: [Colors.white.withValues(alpha: 0.05 * t), Colors.white.withValues(alpha: 0)],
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
            alpha: widget.shadow ? 0.26 * t * (1 + 0.25 * h) : 0,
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
  const _FadeSlide({super.key, required this.child, this.delay = Duration.zero, this.dy = 18});
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  State<_FadeSlide> createState() => _FadeSlideState();
}

class _FadeSlideState extends State<_FadeSlide> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 640));
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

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
        child: Transform.translate(
          offset: Offset(0, (1 - _a.value) * widget.dy),
          child: child,
        ),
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
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutCubic,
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
              Container(
                width: s,
                height: s,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color),
              ),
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
              gradient: RadialGradient(
                colors: [widget.color.withValues(alpha: 0.12 + 0.10 * t), Colors.transparent],
              ),
            ),
          );
        },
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
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.height = 42,
    this.spin = false,
    this.disabled = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final bool primary;
  final double height;
  final bool spin;
  final bool disabled;

  @override
  State<_ActionPill> createState() => _ActionPillState();
}

class _ActionPillState extends State<_ActionPill> with TickerProviderStateMixin {
  late final AnimationController _sh = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));
  late final AnimationController _sp = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  bool _hover = false;
  bool _down = false;

  @override
  void initState() {
    super.initState();
    if (widget.primary && !widget.disabled) _sh.repeat();
    if (widget.spin) _sp.repeat();
  }

  @override
  void didUpdateWidget(covariant _ActionPill old) {
    super.didUpdateWidget(old);
    if (old.spin != widget.spin) {
      if (widget.spin) {
        _sp.repeat();
      } else {
        _sp.stop();
        _sp.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      }
    }
    if (widget.primary && !widget.disabled && !_sh.isAnimating) {
      _sh.repeat();
    } else if (widget.disabled && _sh.isAnimating) {
      _sh.stop();
    }
  }

  @override
  void dispose() {
    _sh.dispose();
    _sp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.height / 2;
    final primary = widget.primary;
    final off = widget.disabled || widget.onTap == null;

    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          RotationTransition(
            turns: _sp,
            child: Icon(widget.icon, size: 15, color: Colors.white.withValues(alpha: off ? 0.35 : (primary || _hover ? 1 : 0.86))),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _pj(12, c: Colors.white.withValues(alpha: off ? 0.35 : (primary || _hover ? 1 : 0.9)), w: FontWeight.w600),
          ),
        ),
      ],
    );

    return MouseRegion(
      cursor: off ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: off ? null : (_) => setState(() => _down = true),
        onTapUp: off ? null : (_) => setState(() => _down = false),
        onTapCancel: off ? null : () => setState(() => _down = false),
        onTap: off ? null : widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: _ease,
          child: AnimatedOpacity(
            duration: _fast,
            opacity: off ? 0.55 : 1,
            child: AnimatedContainer(
              duration: _med,
              curve: _ease,
              height: widget.height,
              transform: Matrix4.translationValues(0, !off && _hover ? -1.5 : 0, 0),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(r),
                color: primary ? null : Colors.white.withValues(alpha: _hover && !off ? 0.12 : 0.065),
                gradient: primary
                    ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: _hover && !off ? const [Color(0xFFDD1A4D), Color(0xFF960F30)] : const [Color(0xFFC4153F), Color(0xFF7E0D29)],
                )
                    : null,
                boxShadow: primary && !off
                    ? [BoxShadow(color: _red.withValues(alpha: _hover ? 0.45 : 0.30), blurRadius: _hover ? 26 : 18, offset: const Offset(0, 6), spreadRadius: -4)]
                    : const [],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(r),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (primary && !off)
                      Positioned.fill(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: const Alignment(0, 0.1),
                              colors: [Colors.white.withValues(alpha: 0.20), Colors.white.withValues(alpha: 0)],
                            ),
                          ),
                        ),
                      ),
                    if (primary && !off)
                      Positioned.fill(
                        child: LayoutBuilder(builder: (context, c) {
                          return AnimatedBuilder(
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
                                        gradient: LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0)]),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        }),
                      ),
                    content,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassSwitch extends StatelessWidget {
  const _GlassSwitch({super.key, required this.value, required this.onChanged, this.activeColor = _red});
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final dark = Color.lerp(activeColor, Colors.black, 0.36)!;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onChanged(!value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
          width: 48,
          height: 27,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: value ? null : Colors.white.withValues(alpha: 0.14),
            gradient: value ? LinearGradient(colors: [activeColor, dark]) : null,
            boxShadow: value ? [BoxShadow(color: activeColor.withValues(alpha: 0.42), blurRadius: 14, spreadRadius: -3)] : const [],
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutBack,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 21,
              height: 21,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 6)],
              ),
            ),
          ),
        ),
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
      padding: EdgeInsets.fromLTRB(pulse ? 6 : 11, 3, 11, 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse) _PulseDot(color: color, size: 5),
          if (pulse) const SizedBox(width: 1),
          Text(label, style: _pj(11, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ───────────────────────── Sayfa ─────────────────────────
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _search = TextEditingController();

  String _channel = 'push'; // push | whatsapp
  String _mode = 'segments'; // segments | people
  final Set<String> _segSel = <String>{};
  final Set<String> _picked = <String>{};
  bool _inbox = true;
  String _hist = 'all';
  int _histLimit = 8;

  @override
  void initState() {
    super.initState();
    for (final c in [_title, _body, _search]) {
      c.addListener(_r);
    }
  }

  void _r() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _search.dispose();
    super.dispose();
  }

  void _insertToken(String t) {
    final text = _body.text;
    final sel = _body.selection;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    _body.text = text.replaceRange(start, end, t);
    _body.selection = TextSelection.collapsed(offset: start + t.length);
  }

  void _applyTemplate(_Tpl t) {
    _title.text = t.title;
    _body.text = t.body;
  }

  String _audienceLabel(List<AppCustomer> customers) {
    final parts = <String>[];
    for (final s in _segDefs) {
      if (_segSel.contains(s.key)) parts.add(s.label);
    }
    if (_picked.isNotEmpty) {
      if (_picked.length == 1 && parts.isEmpty) {
        for (final c in customers) {
          if (c.id == _picked.first) return c.name;
        }
      }
      parts.add(_picked.length == 1 ? '1 hand-picked' : '${_picked.length} hand-picked');
    }
    return parts.isEmpty ? 'No audience' : parts.join(' + ');
  }

  void _send(List<AppCustomer> recipients, AppPushConfig cfg, String center, String audience) {
    if (recipients.isEmpty) {
      Toast.show(context, title: 'Choose your audience', message: 'Pick a segment or select customers first.', tone: StatusTone.warning);
      return;
    }
    if (_body.text.trim().isEmpty) {
      Toast.show(context, title: 'Write a message', message: 'The message cannot be empty.', tone: StatusTone.warning);
      return;
    }
    if (_channel == 'push') {
      if (_title.text.trim().isEmpty) {
        Toast.show(context, title: 'Add a title', message: 'Push notifications need a title.', tone: StatusTone.warning);
        return;
      }
      _showSheet<void>(
        context,
            (_) => _PushSendDialog(
          recipients: recipients,
          title: _title.text.trim(),
          body: _body.text.trim(),
          inbox: _inbox,
          center: center,
          transport: _transportFor(cfg),
          audience: audience,
        ),
        dismissible: false,
      );
    } else {
      _showSheet<void>(
        context,
            (_) => _WaWizard(
          recipients: recipients,
          title: _title.text.trim(),
          body: _body.text.trim(),
          center: center,
          audience: audience,
        ),
        dismissible: false,
      );
    }
  }

  void _reuse(AppCampaign c) {
    setState(() {
      _channel = c.channel;
      _title.text = c.title;
      _body.text = c.body;
    });
    Toast.show(context, title: 'Loaded into the composer', message: 'Pick an audience and send again.');
  }

  _Ctx _ctx(List<AppCustomer> customers, List<AppAppointment> appts, List<AppLoyaltyReward> rewards) {
    final now = DateTime.now();
    var minReward = 0;
    for (final r in rewards) {
      if (r.active && r.cost > 0 && (minReward == 0 || r.cost < minReward)) minReward = r.cost;
    }
    final booked = <String>{};
    for (final a in appts) {
      if (a.status == 'cancelled') continue;
      final d = a.start.difference(now);
      if (!d.isNegative && d.inDays <= 7 && a.customerId.isNotEmpty) booked.add(a.customerId);
    }
    final spend = customers.map((c) => c.totalSpend).toList()..sort();
    var cut = 0.0;
    if (spend.length >= 5) {
      final idx = (spend.length * 0.8).floor().clamp(0, spend.length - 1);
      cut = spend[idx];
    }
    return _Ctx(now: now, minReward: minReward, booked: booked, spendCut: cut);
  }

  List<AppCustomer> _resolveAudience(List<AppCustomer> customers, _Ctx x) {
    final byId = <String, AppCustomer>{};
    if (_segSel.isNotEmpty) {
      for (final c in customers) {
        for (final k in _segSel) {
          if (_segTest(k, c, x)) {
            byId[c.id] = c;
            break;
          }
        }
      }
    }
    for (final c in customers) {
      if (_picked.contains(c.id)) byId[c.id] = c;
    }
    final out = byId.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  void _toggleSeg(String k) => setState(() => _segSel.contains(k) ? _segSel.remove(k) : _segSel.add(k));
  void _togglePick(String id) => setState(() => _picked.contains(id) ? _picked.remove(id) : _picked.add(id));

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(customersProvider).asData?.value ?? const <AppCustomer>[];
    final campaigns = ref.watch(campaignsProvider).asData?.value ?? const <AppCampaign>[];
    final cfg = ref.watch(pushConfigProvider).asData?.value ?? const AppPushConfig();
    final merchant = ref.watch(merchantProvider).asData?.value;
    final appts = ref.watch(appointmentsProvider).asData?.value ?? const <AppAppointment>[];
    final rewards = ref.watch(loyaltyRewardsProvider).asData?.value ?? const <AppLoyaltyReward>[];
    final center = merchant?.name ?? 'our center';

    final x = _ctx(customers, appts, rewards);
    final audience = _resolveAudience(customers, x);
    final wide = MediaQuery.sizeOf(context).width > 1150;

    // Gerçek kayıtlardan: FCM kabulü (sent), müşteriye ulaşan (FCM + uygulama içi kutu) ve
    // gelen kutusu okundu takibinden açılma oranı. Ölçülemeyen metrik 0 değil "—" gösterilir.
    final stats = ref.watch(pushStatsProvider);
    final readers = ref.watch(campaignReadersProvider).asData?.value ?? const <String, Set<String>>{};

    final waDial = ref.watch(_waChannelProvider).asData?.value;
    final dial = waDial == null ? '20' : _countryByIso(waDial.iso).dial;
    final reachable = _channel == 'push'
        ? audience.where((c) => c.canPush).length
        : audience.where((c) => _validWa(_e164Of(c, dial))).length;
    final sample = audience.isNotEmpty ? audience.first : null;

    final composerCol = Column(
      children: [
        _composerGlass(context, customers, audience, x, cfg, center, dial, reachable, sample),
        const SizedBox(height: 16),
        _previewGlass(center, sample),
      ],
    );

    final historyCol = Column(
      children: [
        _kpiStripGlass(stats: stats, campaignCount: campaigns.length),
        const SizedBox(height: 16),
        _historyGlass(context, campaigns, customers, readers),
      ],
    );

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: _PageBackdrop()),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              _TitleHeader(
                configured: cfg.ready,
                channel: _channel,
                audienceCount: audience.length,
                reachableCount: reachable,
                onSendNow: () => _send(audience, cfg, center, _audienceLabel(customers)),
              ),
              const SizedBox(height: 24),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 58, child: composerCol),
                    const SizedBox(width: 16),
                    Expanded(flex: 42, child: historyCol),
                  ],
                )
              else ...[
                composerCol,
                const SizedBox(height: 16),
                historyCol,
              ],
              const SizedBox(height: 14),
            ],
          ),
        ),
      ],
    );
  }

  // ───────────────────────── Header ─────────────────────────
  Widget _TitleHeader({
    required bool configured,
    required String channel,
    required int audienceCount,
    required int reachableCount,
    required VoidCallback onSendNow,
  }) {
    final style = _pj(38, c: const Color(0xFFF5F2F4), w: FontWeight.w700, ls: -1.3, h: 1.05);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FadeSlide(
          dy: 10,
          child: Row(
            children: [
              _StatusPill(
                label: configured ? 'Push Live' : 'Inbox Only',
                color: configured ? _up : const Color(0xFFF2BE62),
                pulse: configured,
              ),
              const SizedBox(width: 10),
              Text('ENGAGE & BROADCAST', style: _mono(10, c: Colors.white.withValues(alpha: 0.45), ls: 2.2)),
              const Spacer(),
              _ActionPill(
                label: channel == 'push' ? 'Send Push' : 'Send WhatsApp',
                icon: channel == 'push' ? LucideIcons.send : LucideIcons.messageCircle,
                primary: true,
                height: 40,
                disabled: audienceCount == 0,
                onTap: onSendNow,
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        _FadeSlide(
          delay: const Duration(milliseconds: 60),
          dy: 16,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text('Customer ', style: style),
              _ShineText('notifications', style),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _FadeSlide(
          delay: const Duration(milliseconds: 140),
          dy: 12,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Text(
              'Reach your customers with push notifications or WhatsApp — no cloud functions needed.',
              style: _pj(13, c: Colors.white.withValues(alpha: 0.6), w: FontWeight.w400, h: 1.5),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 1100),
          curve: Curves.easeOutCubic,
          builder: (context, t, _) => Container(
            width: 8 + 38 * t,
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

  // ───────────────────────── KPI Strip ─────────────────────────
  Widget _kpiStripGlass({required PushStats stats, required int campaignCount}) {
    final sentOk = stats.sent;
    final delivered = stats.delivered;
    final rate = stats.openRate;
    return _Glass(
      radius: 24,
      delay: const Duration(milliseconds: 180),
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: _MetricTile(
              icon: LucideIcons.send,
              accent: _plasma,
              value: _CountUp(value: sentOk.toDouble(), format: (v) => Fmt.number(v.round()), style: _pj(20, c: Colors.white, w: FontWeight.w700, ls: -0.4)),
              label: 'Push Sent',
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _MetricTile(
              icon: LucideIcons.bellRing,
              accent: _up,
              value: _CountUp(value: delivered.toDouble(), format: (v) => Fmt.number(v.round()), style: _pj(20, c: Colors.white, w: FontWeight.w700, ls: -0.4)),
              label: 'Delivered',
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _MetricTile(
              icon: LucideIcons.eye,
              accent: _gold,
              value: Tooltip(
                message: tr(rate == null
                    ? 'No trackable deliveries yet. Opens are measured from in-app inbox copies.'
                    : '${stats.opened} of ${stats.trackable} trackable deliveries opened'),
                child: Text(rate == null ? '—' : Fmt.percent(rate), style: _pj(20, c: Colors.white, w: FontWeight.w700, ls: -0.4)),
              ),
              label: 'Open Rate',
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── Composer Glass ─────────────────────────
  Widget _composerGlass(
      BuildContext context,
      List<AppCustomer> customers,
      List<AppCustomer> audience,
      _Ctx x,
      AppPushConfig cfg,
      String center,
      String dial,
      int reachable,
      AppCustomer? sample,
      ) {
    final isPush = _channel == 'push';
    final channelColor = isPush ? _plasma : _up;

    return _Glass(
      radius: 26,
      tint: isPush ? const Color(0xFF7B1434) : const Color(0xFF124D3A),
      delay: const Duration(milliseconds: 120),
      child: Stack(
        children: [
          PositionedDirectional(top: -85, end: -65, child: _BreathingGlow(color: channelColor, size: 320)),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(isPush ? LucideIcons.bell : LucideIcons.messageCircle, size: 17, color: channelColor),
                    const SizedBox(width: 9),
                    Text('New Campaign', style: _pj(14.5, c: Colors.white, w: FontWeight.w700)),
                    const Spacer(),
                    _GlassSegmented<String>(
                      value: _channel,
                      onChanged: (v) => setState(() => _channel = v),
                      activeColor: channelColor,
                      items: const [
                        _SegItem('push', 'Push', LucideIcons.bell),
                        _SegItem('whatsapp', 'WhatsApp', LucideIcons.messageCircle),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Hedef kitle modu
                Row(
                  children: [
                    Text('TARGET AUDIENCE', style: _mono(9.5, c: Colors.white.withValues(alpha: 0.45), ls: 1.8)),
                    const Spacer(),
                    _GlassSegmented<String>(
                      value: _mode,
                      dense: true,
                      onChanged: (v) => setState(() => _mode = v),
                      activeColor: _redHi,
                      items: const [
                        _SegItem('segments', 'Segments', LucideIcons.users),
                        _SegItem('people', 'Pick people', LucideIcons.userCheck),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                AnimatedSwitcher(
                  duration: _med,
                  switchInCurve: _ease,
                  switchOutCurve: Curves.easeIn,
                  child: _mode == 'segments' ? _segmentPicker(customers, x) : _peoplePicker(customers, dial),
                ),

                const SizedBox(height: 20),
                Text('QUICK TEMPLATES', style: _mono(9.5, c: Colors.white.withValues(alpha: 0.45), ls: 1.8)),
                const SizedBox(height: 9),
                SizedBox(
                  height: 76,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _templates.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final t = _templates[i];
                      final active = _body.text.trim() == t.body.trim();
                      return _TemplateGlassChip(t: t, active: active, onTap: () => _applyTemplate(t));
                    },
                  ),
                ),

                const SizedBox(height: 18),
                _GlassField(
                  label: isPush ? 'Notification title' : 'Greeting (optional)',
                  hint: isPush ? 'e.g. Your car is ready' : 'e.g. Special offer for you',
                  controller: _title,
                ),
                const SizedBox(height: 12),
                _GlassField(
                  label: 'Message',
                  hint: 'Write your message…',
                  controller: _body,
                  maxLines: 4,
                  maxLength: 220,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final t in _tokens) _TokenGlassChip(label: t, onTap: () => _insertToken(t)),
                  ],
                ),

                if (isPush) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _cyan.withValues(alpha: 0.14),
                          ),
                          child: const Icon(LucideIcons.mail, size: 15, color: _cyan),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Also save to in-app inbox', style: _pj(12.5, c: Colors.white, w: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(
                                'Customers see it inside the app even without a device token.',
                                style: _pj(10.5, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w400),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        _GlassSwitch(
                          value: _inbox,
                          activeColor: _up,
                          onChanged: (v) => setState(() => _inbox = v),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                // Alt özet ve gönderim çubuğu
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.045),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: channelColor.withValues(alpha: 0.16),
                        ),
                        child: Icon(isPush ? LucideIcons.bell : LucideIcons.messageCircle, size: 16, color: channelColor),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _audienceLabel(customers),
                              style: _pj(12.5, c: Colors.white, w: FontWeight.w700),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '$reachable of ${audience.length} reachable by ${isPush ? 'push' : 'WhatsApp'}',
                              style: _pj(
                                10.5,
                                c: reachable == 0 && audience.isNotEmpty ? const Color(0xFFF2BE62) : Colors.white.withValues(alpha: 0.5),
                                w: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      _ActionPill(
                        label: isPush ? 'Send push' : 'Send via WhatsApp',
                        icon: isPush ? LucideIcons.send : LucideIcons.messageCircle,
                        primary: true,
                        height: 40,
                        disabled: audience.isEmpty,
                        onTap: () => _send(audience, cfg, center, _audienceLabel(customers)),
                      ),
                    ],
                  ),
                ),

                if (isPush && !cfg.ready) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF2BE62).withValues(alpha: 0.09),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFF2BE62).withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      children: [
                        const Icon(LucideIcons.alertTriangle, size: 14, color: Color(0xFFF2BE62)),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            'Push service not configured (platform/push) — messages will land in the in-app inbox only.',
                            style: _pj(11, c: const Color(0xFFF2BE62), w: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _segmentPicker(List<AppCustomer> customers, _Ctx x) {
    return Column(
      key: const ValueKey('segments'),
      children: [
        for (var i = 0; i < _segDefs.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                for (var k = i; k < math.min(i + 2, _segDefs.length); k++) ...[
                  if (k > i) const SizedBox(width: 8),
                  Expanded(
                    child: _SegmentGlassTile(
                      seg: _segDefs[k],
                      count: customers.where((c) => _segTest(_segDefs[k].key, c, x)).length,
                      selected: _segSel.contains(_segDefs[k].key),
                      onTap: () => _toggleSeg(_segDefs[k].key),
                    ),
                  ),
                ],
                if (i + 1 >= _segDefs.length) const Expanded(child: SizedBox()),
              ],
            ),
          ),
      ],
    );
  }

  Widget _peoplePicker(List<AppCustomer> customers, String dial) {
    final q = _search.text.trim().toLowerCase();
    final filtered = q.isEmpty
        ? customers
        : customers.where((c) =>
    c.name.toLowerCase().contains(q) ||
        c.phone.replaceAll(RegExp(r'\D'), '').contains(q.replaceAll(RegExp(r'\D'), '')) ||
        c.email.toLowerCase().contains(q));
    final list = filtered.take(60).toList();
    final matchSet = filtered.map((c) => c.id).toSet();
    final allMatchPicked = filtered.isNotEmpty && filtered.every((c) => _picked.contains(c.id));

    return Column(
      key: const ValueKey('people'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _GlassSearchBox(controller: _search, hint: 'Search by name, phone or email…'),
        const SizedBox(height: 9),
        Row(
          children: [
            Text('${_picked.length} selected', style: _mono(10.5, c: _redHi, w: FontWeight.w600)),
            const Spacer(),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => setState(() {
                  if (allMatchPicked) {
                    _picked.removeAll(matchSet);
                  } else {
                    _picked.addAll(matchSet);
                  }
                }),
                child: Text(
                  allMatchPicked && filtered.isNotEmpty ? 'Clear results' : 'Select all results',
                  style: _pj(11.5, c: _cyan, w: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Text('No customers match your search.', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.45))),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 264),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: list.length,
              separatorBuilder: (_, __) => const SizedBox(height: 5),
              itemBuilder: (_, i) => _CustomerGlassRow(
                c: list[i],
                selected: _picked.contains(list[i].id),
                onTap: () => _togglePick(list[i].id),
                channel: _channel,
                dial: dial,
              ),
            ),
          ),
      ],
    );
  }

  // ───────────────────────── Live Preview Glass ─────────────────────────
  Widget _previewGlass(String center, AppCustomer? sample) {
    final isPush = _channel == 'push';
    final accent = isPush ? _plasma : _up;
    final titleText = _fill(_title.text, sample, center);
    final bodyText = _fill(_body.text, sample, center);
    final hasTitle = _title.text.trim().isNotEmpty;
    final empty = bodyText.trim().isEmpty && !hasTitle;

    return _Glass(
      radius: 24,
      delay: const Duration(milliseconds: 240),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.eye, size: 15, color: accent),
              const SizedBox(width: 8),
              Text('Live Preview', style: _pj(13.5, c: Colors.white, w: FontWeight.w700)),
              if (sample != null) ...[
                const SizedBox(width: 8),
                Text('· ${sample.name}', style: _pj(11, c: Colors.white.withValues(alpha: 0.45))),
              ],
              const Spacer(),
              _StatusPill(label: isPush ? 'Push' : 'WhatsApp', color: accent, pulse: false),
            ],
          ),
          const SizedBox(height: 14),
          AnimatedContainer(
            duration: _med,
            curve: _ease,
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isPush ? Colors.white.withValues(alpha: 0.06) : const Color(0xCC0B141A),
              borderRadius: BorderRadius.circular(isPush ? 20 : 14),
              border: Border.all(color: accent.withValues(alpha: 0.24)),
              boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.14), blurRadius: 24, offset: const Offset(0, 8))],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [_red, _redHi]),
                        borderRadius: BorderRadius.circular(isPush ? 6.5 : 11),
                      ),
                      child: Text(_initials(center), style: _pj(9, c: Colors.white, w: FontWeight.w800)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        center,
                        style: _pj(11, c: Colors.white, w: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text('now', style: _mono(9.5, c: Colors.white.withValues(alpha: 0.42))),
                  ],
                ),
                const SizedBox(height: 8),
                if (hasTitle) ...[
                  Text(
                    isPush ? titleText : '*$titleText*',
                    style: _pj(12, c: Colors.white, w: FontWeight.w700),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                ],
                Text(
                  empty ? 'Your message will appear here…' : bodyText,
                  style: _pj(11.5, c: empty ? Colors.white.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.78), h: 1.5),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ───────────────────────── History Glass ─────────────────────────
  Widget _historyGlass(BuildContext context, List<AppCampaign> campaigns, List<AppCustomer> customers, Map<String, Set<String>> readers) {
    final filtered = _hist == 'all' ? campaigns : campaigns.where((c) => c.channel == _hist).toList();
    final shown = filtered.take(_histLimit).toList();
    final byId = {for (final c in customers) c.id: c};

    return _Glass(
      radius: 26,
      delay: const Duration(milliseconds: 280),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.history, size: 17, color: _redHi),
              const SizedBox(width: 9),
              Text('Campaign History', style: _pj(14.5, c: Colors.white, w: FontWeight.w700)),
              const Spacer(),
              _GlassSegmented<String>(
                value: _hist,
                dense: true,
                onChanged: (v) => setState(() => _hist = v),
                activeColor: _redHi,
                items: const [
                  _SegItem('all', 'All', LucideIcons.layers),
                  _SegItem('push', 'Push', LucideIcons.bell),
                  _SegItem('whatsapp', 'WA', LucideIcons.messageCircle),
                ],
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (shown.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Icon(LucideIcons.send, size: 24, color: Colors.white.withValues(alpha: 0.38)),
                  const SizedBox(height: 10),
                  Text(
                    'No campaigns yet — your sent messages will appear here.',
                    textAlign: TextAlign.center,
                    style: _pj(11.5, c: Colors.white.withValues(alpha: 0.5)),
                  ),
                ],
              ),
            )
          else
            for (var i = 0; i < shown.length; i++)
              _FadeSlide(
                delay: Duration(milliseconds: 340 + i * 65),
                dy: 10,
                child: _CampaignGlassTile(
                  key: ValueKey('${shown[i].node}/${shown[i].id}'),
                  campaign: shown[i],
                  byId: byId,
                  readers: readers[shown[i].id] ?? const <String>{},
                  onReuse: () => _reuse(shown[i]),
                ),
              ),
          if (filtered.length > _histLimit)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Center(
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => setState(() => _histLimit += 10),
                    child: Text('Show ${filtered.length - _histLimit} more', style: _pj(12, c: _cyan, w: FontWeight.w600)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ───────────────────────── Küçük Glass Yapı Taşları ─────────────────────────
class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.icon, required this.accent, required this.value, required this.label});
  final IconData icon;
  final Color accent;
  final Widget value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: accent),
          const SizedBox(height: 8),
          FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: value),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.55), w: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _SegItem<T> {
  const _SegItem(this.value, this.label, this.icon);
  final T value;
  final String label;
  final IconData icon;
}

class _GlassSegmented<T> extends StatelessWidget {
  const _GlassSegmented({
    required this.value,
    required this.onChanged,
    required this.items,
    this.activeColor = _redHi,
    this.dense = false,
  });

  final T value;
  final ValueChanged<T> onChanged;
  final List<_SegItem<T>> items;
  final Color activeColor;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.34),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final it in items) ...[
            if (it != items.first) const SizedBox(width: 3),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () => onChanged(it.value),
                child: AnimatedContainer(
                  duration: _fast,
                  curve: _ease,
                  padding: EdgeInsets.symmetric(horizontal: dense ? 10 : 13, vertical: dense ? 5 : 7),
                  decoration: BoxDecoration(
                    color: it.value == value ? activeColor.withValues(alpha: 0.22) : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: it.value == value ? activeColor.withValues(alpha: 0.55) : Colors.transparent),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(it.icon, size: dense ? 11.5 : 13, color: it.value == value ? activeColor : Colors.white.withValues(alpha: 0.52)),
                      const SizedBox(width: 6),
                      Text(
                        it.label,
                        style: _pj(dense ? 10.5 : 11.5, c: it.value == value ? Colors.white : Colors.white.withValues(alpha: 0.55), w: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SegmentGlassTile extends StatefulWidget {
  const _SegmentGlassTile({required this.seg, required this.count, required this.selected, required this.onTap});
  final _Seg seg;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_SegmentGlassTile> createState() => _SegmentGlassTileState();
}

class _SegmentGlassTileState extends State<_SegmentGlassTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.seg.color;
    final on = widget.selected || _hover;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _fast,
          curve: _ease,
          transform: Matrix4.translationValues(0, _hover ? -1 : 0, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: widget.selected ? c.withValues(alpha: 0.14) : Colors.white.withValues(alpha: _hover ? 0.07 : 0.035),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: widget.selected ? c.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.07)),
            boxShadow: widget.selected ? [BoxShadow(color: c.withValues(alpha: 0.18), blurRadius: 16, spreadRadius: -4)] : const [],
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: _fast,
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: on ? c.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(widget.seg.icon, size: 13, color: on ? c : Colors.white.withValues(alpha: 0.65)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.seg.label, style: _pj(11.5, c: Colors.white, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(widget.seg.desc, style: _pj(9.5, c: Colors.white.withValues(alpha: 0.45)), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TweenAnimationBuilder<double>(
                tween: Tween(end: widget.selected ? 1.0 : 0.0),
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                builder: (_, t, child) => Opacity(
                  opacity: 0.35 + 0.65 * t,
                  child: Text(Fmt.number(widget.count), style: _mono(12, c: Color.lerp(Colors.white.withValues(alpha: 0.48), c, t), w: FontWeight.w600)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TemplateGlassChip extends StatefulWidget {
  const _TemplateGlassChip({required this.t, required this.active, required this.onTap});
  final _Tpl t;
  final bool active;
  final VoidCallback onTap;

  @override
  State<_TemplateGlassChip> createState() => _TemplateGlassChipState();
}

class _TemplateGlassChipState extends State<_TemplateGlassChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.t.color;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _fast,
          curve: _ease,
          transform: Matrix4.translationValues(0, _hover ? -1.5 : 0, 0),
          width: 172,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: widget.active ? c.withValues(alpha: 0.14) : Colors.white.withValues(alpha: _hover ? 0.075 : 0.04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: widget.active ? c.withValues(alpha: 0.6) : Colors.white.withValues(alpha: _hover ? 0.14 : 0.07)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(widget.t.icon, size: 12.5, color: c),
                  const SizedBox(width: 6),
                  Expanded(child: Text(widget.t.title, style: _pj(11, c: Colors.white, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (widget.active) Icon(LucideIcons.check, size: 12, color: c),
                ],
              ),
              const SizedBox(height: 5),
              Expanded(
                child: Text(
                  widget.t.body.replaceAll(RegExp(r'\{[a-z]+\}'), '…'),
                  style: _pj(9.5, c: Colors.white.withValues(alpha: 0.48), h: 1.4),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomerGlassRow extends StatefulWidget {
  const _CustomerGlassRow({required this.c, required this.selected, required this.onTap, required this.channel, required this.dial});
  final AppCustomer c;
  final bool selected;
  final VoidCallback onTap;
  final String channel;
  final String dial;

  @override
  State<_CustomerGlassRow> createState() => _CustomerGlassRowState();
}

class _CustomerGlassRowState extends State<_CustomerGlassRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final reachable = widget.channel == 'push' ? c.canPush : _validWa(_e164Of(c, widget.dial));
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _fast,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8.5),
          decoration: BoxDecoration(
            color: widget.selected ? _red.withValues(alpha: 0.14) : Colors.white.withValues(alpha: _hover ? 0.05 : 0.02),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: widget.selected ? _redHi.withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.05)),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: _fast,
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: widget.selected ? _redHi : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: widget.selected ? _redHi : Colors.white.withValues(alpha: 0.28), width: 1.4),
                ),
                child: widget.selected ? const Icon(LucideIcons.check, size: 11, color: Colors.white) : null,
              ),
              const SizedBox(width: 10),
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: hueFor(c.name).withValues(alpha: 0.2),
                  shape: BoxShape.circle,
                  border: Border.all(color: hueFor(c.name).withValues(alpha: 0.45)),
                ),
                child: Text(_initials(c.name), style: _pj(10, c: hueFor(c.name), w: FontWeight.w700)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(c.name, style: _pj(12, c: Colors.white, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(
                      widget.channel == 'push'
                          ? (c.canPush ? '${c.fcmTokens.length} device${c.fcmTokens.length == 1 ? '' : 's'}' : 'no device token')
                          : (_validWa(_e164Of(c, widget.dial)) ? _pretty(_e164Of(c, widget.dial)) : 'no valid number'),
                      style: _mono(9.5, c: reachable ? Colors.white.withValues(alpha: 0.48) : _down),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              GlowBadge(label: c.tier, tone: StatusTone.neutral, dense: true),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassSearchBox extends StatefulWidget {
  const _GlassSearchBox({required this.controller, required this.hint});
  final TextEditingController controller;
  final String hint;

  @override
  State<_GlassSearchBox> createState() => _GlassSearchBoxState();
}

class _GlassSearchBoxState extends State<_GlassSearchBox> {
  final FocusNode _focus = FocusNode();
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refresh);
  }

  ThemeData _transparentFieldTheme(BuildContext context) {
    final base = Theme.of(context);
    return base.copyWith(
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: false,
        fillColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
      ),
    );
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _focus.hasFocus;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: _fast,
        curve: _ease,
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.055)
              : Colors.white.withValues(alpha: _hover ? 0.04 : 0.02),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active
                ? _redHi.withValues(alpha: 0.55)
                : Colors.white.withValues(alpha: _hover ? 0.14 : 0.07),
          ),
          boxShadow: active
              ? [BoxShadow(color: _red.withValues(alpha: 0.16), blurRadius: 16, spreadRadius: -4)]
              : const [],
        ),
        child: Row(
          children: [
            Icon(
              LucideIcons.search,
              size: 14,
              color: active ? _redHi : Colors.white.withValues(alpha: 0.48),
            ),
            const SizedBox(width: 9),
            // _GlassSearchBox içinde:
            Expanded(
              child: Theme(
                data: _transparentFieldTheme(context),
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  cursorColor: _redHi,
                  style: _pj(12, c: Colors.white),
                  decoration: InputDecoration(
                    filled: false,
                    fillColor: Colors.transparent,
                    hintText: tr(widget.hint),
                    hintStyle: _pj(12, c: Colors.white.withValues(alpha: 0.34)),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
            if (widget.controller.text.isNotEmpty)
              GestureDetector(
                onTap: widget.controller.clear,
                child: Icon(LucideIcons.x, size: 14, color: Colors.white.withValues(alpha: 0.55)),
              ),
          ],
        ),
      ),
    );
  }
}

class _GlassField extends StatefulWidget {
  const _GlassField({
    required this.label,
    required this.hint,
    required this.controller,
    this.maxLines = 1,
    this.maxLength,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final int maxLines;
  final int? maxLength;

  @override
  State<_GlassField> createState() => _GlassFieldState();
}

class _GlassFieldState extends State<_GlassField> {
  final FocusNode _focus = FocusNode();
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_refresh);
  }

  ThemeData _transparentFieldTheme(BuildContext context) {
    final base = Theme.of(context);
    return base.copyWith(
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        filled: false,
        fillColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        errorBorder: InputBorder.none,
        focusedErrorBorder: InputBorder.none,
      ),
    );
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _focus.hasFocus;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.label.toUpperCase(),
          style: _mono(
            9.5,
            c: active ? _redHi : Colors.white.withValues(alpha: 0.48),
            ls: 1.5,
          ),
        ),
        const SizedBox(height: 7),
        MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: AnimatedContainer(
            duration: _fast,
            curve: _ease,
            decoration: BoxDecoration(
              color: active
                  ? Colors.white.withValues(alpha: 0.055)
                  : Colors.white.withValues(alpha: _hover ? 0.04 : 0.02),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: active
                    ? _redHi.withValues(alpha: 0.55)
                    : Colors.white.withValues(alpha: _hover ? 0.14 : 0.07),
              ),
              boxShadow: active
                  ? [BoxShadow(color: _red.withValues(alpha: 0.16), blurRadius: 18, spreadRadius: -4)]
                  : const [],
            ),
            child: Theme(
              data: _transparentFieldTheme(context),
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                cursorColor: _redHi,
                maxLines: widget.maxLines,
                maxLength: widget.maxLength,
                style: _pj(12.5, c: Colors.white, h: 1.5),
                decoration: InputDecoration(
                  filled: false,
                  fillColor: Colors.transparent,
                  hintText: tr(widget.hint),
                  hintStyle: _pj(12.5, c: Colors.white.withValues(alpha: 0.32), h: 1.5),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  counterStyle: _mono(9.5, c: Colors.white.withValues(alpha: 0.38)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TokenGlassChip extends StatefulWidget {
  const _TokenGlassChip({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  State<_TokenGlassChip> createState() => _TokenGlassChipState();
}

class _TokenGlassChipState extends State<_TokenGlassChip> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _fast,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _hover ? _red.withValues(alpha: 0.20) : Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: _hover ? _redHi.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.09)),
          ),
          child: Text(widget.label, style: _mono(10, c: _hover ? Colors.white : Colors.white.withValues(alpha: 0.72), w: FontWeight.w600)),
        ),
      ),
    );
  }
}

// ───────────────────────── Geçmiş Kartı ─────────────────────────
class _CampaignGlassTile extends ConsumerStatefulWidget {
  const _CampaignGlassTile({super.key, required this.campaign, required this.byId, required this.readers, required this.onReuse});
  final AppCampaign campaign;
  final Map<String, AppCustomer> byId;

  /// Gelen kutusu kopyasını okumuş alıcılar (açılma takibi)
  final Set<String> readers;
  final VoidCallback onReuse;

  @override
  ConsumerState<_CampaignGlassTile> createState() => _CampaignGlassTileState();
}

class _CampaignGlassTileState extends ConsumerState<_CampaignGlassTile> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.campaign;
    final tone = _campTone(c.status);
    final isWa = c.channel == 'whatsapp';
    final at = DateTime.fromMillisecondsSinceEpoch(c.finishedAt > 0 ? c.finishedAt : c.createdAt);
    final results = c.results.entries.toList();
    final hasDetails = results.isNotEmpty;
    final chColor = isWa ? _up : _plasma;
    final reach = campaignReach(c, readers: widget.readers);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: hasDetails ? () => setState(() => _open = !_open) : null,
            borderRadius: BorderRadius.circular(18),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: chColor.withValues(alpha: 0.16),
                        ),
                        child: Icon(isWa ? LucideIcons.messageCircle : LucideIcons.bell, size: 14, color: chColor),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.title.isEmpty ? c.body : c.title,
                              style: _pj(12.5, c: Colors.white, w: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${Fmt.ago(at)} · ${Fmt.number(c.recipients)} recipients · ${c.audience.isEmpty ? '—' : c.audience}',
                              style: _pj(10, c: Colors.white.withValues(alpha: 0.48)),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      _StatusPill(label: tone.label, color: tone.color, pulse: c.status == 'sending'),
                      const SizedBox(width: 6),
                      _RowIcon(icon: LucideIcons.copy, tooltip: 'Reuse message', onTap: widget.onReuse),
                      _RowIcon(icon: LucideIcons.trash2, tooltip: 'Delete', tone: _down, onTap: () => _confirmDelete(context, c)),
                      if (hasDetails)
                        AnimatedRotation(
                          turns: _open ? 0.5 : 0,
                          duration: _fast,
                          child: Icon(LucideIcons.chevronDown, size: 14, color: Colors.white.withValues(alpha: 0.5)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _MiniStat(label: 'sent', value: c.sent, color: _up),
                      _MiniStat(label: 'delivered', value: isWa ? c.delivered : reach.delivered, color: _cyan),
                      if (isWa)
                        _MiniStat(label: 'opened', value: c.opened, color: _gold)
                      else
                        reach.trackable > 0
                            ? _MiniStat(label: 'opened', value: reach.opened, color: _gold)
                            : Tooltip(
                                message: tr('Opens are tracked only for in-app inbox copies.'),
                                child: Padding(
                                  padding: const EdgeInsetsDirectional.only(end: 12),
                                  child: Text('— opened', style: _pj(9, c: Colors.white.withValues(alpha: 0.4))),
                                ),
                              ),
                      _MiniStat(label: 'failed', value: c.failed, color: _down),
                      _MiniStat(label: 'no token', value: c.noToken, color: Colors.white.withValues(alpha: 0.5)),
                      const Spacer(),
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          onTap: () => _exportCsv(c),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(LucideIcons.download, size: 11.5, color: Colors.white.withValues(alpha: 0.55)),
                              const SizedBox(width: 4),
                              Text('CSV', style: _mono(9, c: Colors.white.withValues(alpha: 0.65), w: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (_open && hasDetails)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 13),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.07))),
              ),
              child: Column(
                children: [
                  for (final e in results.take(40))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Icon(_resTone(e.value).icon, size: 12.5, color: _resTone(e.value).color),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              widget.byId[e.key]?.name ?? e.key,
                              style: _pj(11.5, c: Colors.white.withValues(alpha: 0.78)),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (!isWa && widget.readers.contains(e.key)) ...[
                            Text(tr('Read'), style: _mono(9, c: _gold)),
                            const SizedBox(width: 8),
                          ],
                          Text(_resTone(e.value).label, style: _mono(9, c: _resTone(e.value).color)),
                        ],
                      ),
                    ),
                  if (results.length > 40)
                    Text('…and ${results.length - 40} more (see CSV)', style: _pj(10, c: Colors.white.withValues(alpha: 0.45))),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _exportCsv(AppCampaign c) {
    final buf = StringBuffer('uid,name,result\n');
    for (final e in c.results.entries) {
      buf.writeln('${e.key},"${widget.byId[e.key]?.name ?? e.key.replaceAll('"', '""')}","${e.value}"');
    }
    final stamp = DateTime.fromMillisecondsSinceEpoch(c.createdAt);
    downloadTextFile(
      fileName: 'campaign-${c.channel}-${stamp.year}${stamp.month.toString().padLeft(2, '0')}${stamp.day.toString().padLeft(2, '0')}.csv',
      content: buf.toString(),
    );
    Toast.show(context, title: 'CSV exported', message: '${c.results.length} rows downloaded.', tone: StatusTone.positive);
  }

  void _confirmDelete(BuildContext context, AppCampaign c) {
    _showSheet<void>(context, (ctx) {
      return _SheetShell(
        icon: LucideIcons.trash2,
        iconColor: _down,
        title: 'Delete campaign?',
        subtitle: 'This removes the history record only. Sent messages cannot be unsent.',
        actions: [
          PremiumButton(label: 'Cancel', kind: ButtonKind.outline, dense: true, onTap: () => Navigator.of(ctx).pop()),
          const SizedBox(width: 10),
          PremiumButton(
            label: 'Delete',
            dense: true,
            tone: _down,
            icon: LucideIcons.trash2,
            onTap: () async {
              Navigator.of(ctx).pop();
              await ref.read(notificationActionsProvider).deleteCampaign(c.id, node: c.node);
              if (context.mounted) Toast.show(context, title: 'Deleted', message: 'Campaign removed from history.', tone: StatusTone.neutral);
            },
          ),
        ],
        child: const SizedBox.shrink(),
      );
    });
  }
}

class _RowIcon extends StatefulWidget {
  const _RowIcon({required this.icon, this.onTap, this.tooltip, this.tone});
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? tone;

  @override
  State<_RowIcon> createState() => _RowIconState();
}

class _RowIconState extends State<_RowIcon> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.tone ?? Colors.white.withValues(alpha: 0.65);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: Tooltip(
          message: tr(widget.tooltip ?? ''),
          child: Padding(
            padding: const EdgeInsets.all(5),
            child: Icon(widget.icon, size: 13.5, color: _hover ? Colors.white : c),
          ),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, required this.color});
  final String label;
  final int value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(Fmt.number(value), style: _mono(10, c: color, w: FontWeight.w600)),
          const SizedBox(width: 4),
          Text(label, style: _pj(9, c: Colors.white.withValues(alpha: 0.45))),
        ],
      ),
    );
  }
}

// ───────────────────────── Push Gönderim Diyaloğu ─────────────────────────
class _PushSendDialog extends ConsumerStatefulWidget {
  const _PushSendDialog({
    required this.recipients,
    required this.title,
    required this.body,
    required this.inbox,
    required this.center,
    required this.transport,
    required this.audience,
  });
  final List<AppCustomer> recipients;
  final String title;
  final String body;
  final bool inbox;
  final String center;
  final PushTransport? transport;
  final String audience;

  @override
  ConsumerState<_PushSendDialog> createState() => _PushSendDialogState();
}

class _PushSendDialogState extends ConsumerState<_PushSendDialog> {
  String _phase = 'confirm'; // confirm | sending | done
  int _done = 0;
  int _total = 0;
  int _sent = 0;
  int _failed = 0;
  int _invalid = 0;
  int _noToken = 0;
  int _inboxed = 0;
  int _cleaned = 0;
  String? _campaignId;

  @override
  Widget build(BuildContext context) {
    final withToken = widget.recipients.where((c) => c.canPush).length;
    final noToken = widget.recipients.length - withToken;
    final transport = widget.transport;

    return _SheetShell(
      icon: LucideIcons.send,
      iconColor: _plasma,
      title: _phase == 'done' ? 'Campaign finished' : 'Send push notification',
      subtitle: widget.recipients.length == 1
          ? '1 recipient · ${widget.audience}'
          : '${widget.recipients.length} recipients · ${widget.audience}',
      actions: _phase == 'confirm'
          ? [
        PremiumButton(label: 'Cancel', kind: ButtonKind.outline, dense: true, onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 10),
        PremiumButton(
          label: transport == null ? 'Save to inbox' : 'Send now',
          icon: transport == null ? LucideIcons.mail : LucideIcons.send,
          dense: true,
          onTap: _start,
        ),
      ]
          : _phase == 'done'
          ? [
        PremiumButton(label: 'Done', dense: true, icon: LucideIcons.check, onTap: () => Navigator.of(context).pop()),
      ]
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.34),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.title, style: _pj(12.5, c: Colors.white, w: FontWeight.w700), maxLines: 2, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text(widget.body, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.65), h: 1.45), maxLines: 3, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (_phase == 'confirm') ...[
            _SummaryRow(icon: LucideIcons.smartphone, label: 'Devices reachable', value: '$withToken', color: _up),
            _SummaryRow(icon: LucideIcons.smartphone, label: 'No device token', value: '$noToken', color: noToken > 0 ? const Color(0xFFF2BE62) : Colors.white.withValues(alpha: 0.45)),
            _SummaryRow(
              icon: LucideIcons.radio,
              label: 'Transport',
              value: transport?.label ?? 'Not configured',
              color: transport == null ? const Color(0xFFF2BE62) : _cyan,
            ),
            _SummaryRow(icon: LucideIcons.mail, label: 'In-app inbox copy', value: widget.inbox ? 'Yes' : 'No', color: Colors.white.withValues(alpha: 0.72)),
            if (transport == null && !widget.inbox)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'Nothing will reach customers: enable the inbox copy or configure platform/push.',
                  style: _pj(11, c: _down),
                ),
              ),
          ] else if (_phase == 'sending') ...[
            Row(
              children: [
                const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: _plasma)),
                const SizedBox(width: 10),
                Text('Sending… $_done / $_total', style: _pj(12.5, c: Colors.white, w: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: _total == 0 ? 0 : _done / _total,
                minHeight: 6,
                backgroundColor: Colors.white.withValues(alpha: 0.1),
                valueColor: const AlwaysStoppedAnimation(_plasma),
              ),
            ),
            const SizedBox(height: 12),
            _SummaryRow(icon: LucideIcons.checkCircle2, label: 'Delivered to FCM', value: '$_sent', color: _up),
            _SummaryRow(icon: LucideIcons.xCircle, label: 'Failed', value: '$_failed', color: _down),
            _SummaryRow(icon: LucideIcons.mail, label: 'Inbox copies', value: '$_inboxed', color: _cyan),
          ] else ...[
            Row(
              children: [
                const Icon(LucideIcons.checkCircle2, size: 16, color: _up),
                const SizedBox(width: 8),
                Text('All done', style: _pj(13.5, c: Colors.white, w: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 12),
            _SummaryRow(icon: LucideIcons.checkCircle2, label: 'Delivered to FCM', value: '$_sent', color: _up),
            _SummaryRow(icon: LucideIcons.xCircle, label: 'Failed', value: '$_failed', color: _down),
            _SummaryRow(icon: LucideIcons.alertTriangle, label: 'Invalid tokens removed', value: '$_cleaned', color: const Color(0xFFF2BE62)),
            _SummaryRow(icon: LucideIcons.smartphone, label: 'No device token', value: '$_noToken', color: Colors.white.withValues(alpha: 0.45)),
            _SummaryRow(icon: LucideIcons.mail, label: 'Inbox copies', value: '$_inboxed', color: _cyan),
          ],
        ],
      ),
    );
  }

  Future<void> _start() async {
    final actions = ref.read(notificationActionsProvider);
    final results = <String, String>{};
    final msgs = <PushMessage>[];
    final msgIndex = <int, String>{};

    for (final c in widget.recipients) {
      if (c.canPush) {
        for (final t in c.fcmTokens) {
          msgIndex[msgs.length] = c.id;
          msgs.add(PushMessage(
            uid: c.id,
            token: t,
            title: _fill(widget.title, c, widget.center),
            body: _fill(widget.body, c, widget.center),
            // type → müşteri uygulaması dokunulunca bildirim merkezini açar.
            data: {
              'type': 'campaign',
              'campaignId': '',
              'merchantId': actions.mid,
              'customerId': c.id,
              'click_action': 'FLUTTER_NOTIFICATION_CLICK',
            },
          ));
        }
      } else {
        results[c.id] = 'no_token';
        _noToken++;
      }
    }

    setState(() {
      _phase = 'sending';
      _total = msgs.length;
    });

    final cid = await actions.createCampaign(<String, Object?>{
      'title': widget.title,
      'body': widget.body,
      'channel': 'push',
      'audience': widget.audience,
      'status': 'sending',
      'transport': widget.transport?.label ?? 'none',
      'recipients': widget.recipients.length,
      'reachable': msgs.isNotEmpty ? widget.recipients.where((c) => c.canPush).length : 0,
      'sent': 0,
      'failed': 0,
      'invalid': 0,
      'noToken': _noToken,
      'delivered': 0,
      'opened': 0,
      'inbox': widget.inbox,
      'results': results,
    });
    _campaignId = cid;

    for (final m in msgs) {
      m.data['campaignId'] = cid;
    }

    final transport = widget.transport;
    List<PushResult> res = const [];
    if (transport != null && msgs.isNotEmpty) {
      res = await transport.sendAll(msgs, onProgress: (d, t) {
        if (mounted) setState(() => _done = d);
      });
      final byUid = <String, List<PushResult>>{};
      for (var i = 0; i < res.length; i++) {
        byUid.putIfAbsent(msgIndex[i]!, () => []).add(res[i]);
      }
      for (final uid in byUid.keys.toList()) {
        final list = byUid[uid]!;
        final ok = list.where((r) => r.ok).length;
        final inv = list.where((r) => r.invalid).length;
        if (ok > 0) {
          results[uid] = 'ok';
          _sent++;
        } else if (inv == list.length) {
          results[uid] = 'invalid';
        } else {
          results[uid] = 'failed';
        }
        _failed = results.values.where((v) => v == 'failed').length;
      }
      for (var i = 0; i < res.length; i++) {
        if (res[i].invalid) {
          await actions.removeToken(msgIndex[i]!, msgs[i].token);
          _cleaned++;
        }
      }
    } else if (transport == null) {
      for (final c in widget.recipients) {
        results[c.id] = widget.inbox ? 'inbox' : 'failed';
      }
      _inboxed = widget.inbox ? widget.recipients.length : 0;
      _failed = widget.inbox ? 0 : widget.recipients.length;
    }

    if (widget.inbox) {
      final byUid = <String, Map<String, String>>{
        for (final c in widget.recipients)
          c.id: <String, String>{
            'title': _fill(widget.title, c, widget.center),
            'body': _fill(widget.body, c, widget.center),
          },
      };
      await actions.writeInbox(cid, widget.center, byUid, channel: 'push');
      if (transport != null) {
        _inboxed = widget.recipients.length;
      }
    }

    final status = transport == null
        ? (widget.inbox ? 'inbox_only' : 'failed')
        : (_sent == 0
        ? (widget.inbox ? 'inbox_only' : 'failed')
        : (_noToken > 0 || _failed > 0 || results.values.contains('invalid') ? 'partial' : 'sent'));
    await actions.updateCampaign(cid, <String, Object?>{
      'status': status,
      'sent': _sent,
      'failed': _failed,
      'invalid': results.values.where((v) => v == 'invalid').length,
      'noToken': _noToken,
      'results': results,
    }, finished: true);

    if (mounted) {
      setState(() => _phase = 'done');
      final ctx = context;
      if (status == 'sent' || status == 'partial') {
        Toast.show(ctx, title: 'Push sent', message: '$_sent delivered${_inboxed > 0 ? ' · $_inboxed inbox copies' : ''}.', tone: StatusTone.positive, icon: LucideIcons.bell);
      } else if (status == 'inbox_only') {
        Toast.show(ctx, title: 'Saved to inbox', message: 'Push transport is not configured, so messages went to the in-app inbox.', tone: StatusTone.info, icon: LucideIcons.mail);
      } else {
        Toast.show(ctx, title: 'Nothing was delivered', message: 'Check platform/push configuration or the customer device tokens.', tone: StatusTone.warning, icon: LucideIcons.alertTriangle);
      }
    }
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.icon, required this.label, required this.value, required this.color});
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      child: Row(
        children: [
          Icon(icon, size: 13.5, color: color),
          const SizedBox(width: 9),
          Expanded(child: Text(label, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.72)))),
          Text(value, style: _mono(11, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ───────────────────────── WhatsApp Sihirbazı ─────────────────────────
// ───────────────────────── WhatsApp Sihirbazı ─────────────────────────
class _WaWizard extends ConsumerStatefulWidget {
  const _WaWizard({
    required this.recipients,
    required this.title,
    required this.body,
    required this.center,
    required this.audience,
  });
  final List<AppCustomer> recipients;
  final String title;
  final String body;
  final String center;
  final String audience;

  @override
  ConsumerState<_WaWizard> createState() => _WaWizardState();
}

class _WaWizardState extends ConsumerState<_WaWizard> {
  int _step = 0; // 0: merkez numarası · 1: mesaj + alıcılar · 2: gönderim
  late final TextEditingController _centerNumber;
  final FocusNode _phoneFocus = FocusNode();
  bool _phoneHover = false;
  _Country _country = _countries.first;
  String? _campaignId;
  bool _saving = false;
  final Map<String, String> _results = {};
  bool _openingAll = false;

  @override
  void initState() {
    super.initState();
    final saved = ref.read(_waChannelProvider).asData?.value;
    if (saved != null && saved.e164.isNotEmpty) {
      final det = _detectCountry(saved.e164);
      _country = det?.country ?? _countryByIso(saved.iso);
      _centerNumber = TextEditingController(text: det?.rest ?? saved.e164);
    } else {
      _centerNumber = TextEditingController();
    }
    _centerNumber.addListener(_onPhoneChanged);
    _phoneFocus.addListener(_refresh);
    for (final c in widget.recipients) {
      _results[c.id] = _validWa(_e164Of(c, _country.dial)) ? 'pending' : 'no_number';
    }
  }

  void _onPhoneChanged() {
    _autoDetect();
    _refresh();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _autoDetect() {
    final det = _detectCountry(_centerNumber.text);
    if (det != null && det.country.iso != _country.iso) {
      setState(() => _country = det.country);
    }
  }

  @override
  void dispose() {
    _centerNumber
      ..removeListener(_onPhoneChanged)
      ..dispose();
    _phoneFocus
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  String get _centerE164 => _normalizePhone('${_country.dial}${_centerNumber.text.trim()}', _country.dial);

  String _messageFor(AppCustomer c) {
    final filled = _fill(widget.body, c, widget.center);
    final t = widget.title.trim();
    return t.isEmpty ? filled : '$t\n\n$filled';
  }

  String _messageForSample() {
    final filled = _fill(widget.body, null, widget.center);
    final t = widget.title.trim();
    return t.isEmpty ? filled : '$t\n\n$filled';
  }

  Uri _waUri(AppCustomer c) {
    final e164 = _e164Of(c, _country.dial);
    return Uri.parse('https://wa.me/$e164?text=${Uri.encodeQueryComponent(_messageFor(c))}');
  }

  List<AppCustomer> get _withNumber => widget.recipients.where((c) => _validWa(_e164Of(c, _country.dial))).toList();

  Future<void> _openChat(AppCustomer c) async {
    html.window.open(_waUri(c).toString(), '_blank');
    setState(() => _results[c.id] = 'opened');
    _syncCampaign();
  }

  Future<void> _openAll() async {
    setState(() => _openingAll = true);
    for (final c in _withNumber) {
      html.window.open(_waUri(c).toString(), '_blank');
      setState(() => _results[c.id] = 'opened');
      _syncCampaign();
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    setState(() => _openingAll = false);
  }

  Future<void> _ensureCampaign() async {
    if (_campaignId != null) return;
    final actions = ref.read(notificationActionsProvider);
    final cid = await actions.createCampaign(<String, Object?>{
      'title': widget.title,
      'body': widget.body,
      'channel': 'whatsapp',
      'audience': widget.audience,
      'status': 'sending',
      'transport': 'wa.me',
      'recipients': widget.recipients.length,
      'reachable': _withNumber.length,
      'sent': 0,
      'failed': 0,
      'invalid': 0,
      'noToken': 0,
      'delivered': 0,
      'opened': 0,
      'inbox': false,
      'results': _results,
    });
    _campaignId = cid;
  }

  void _syncCampaign() {
    final cid = _campaignId;
    if (cid == null) return;
    ref.read(notificationActionsProvider).updateCampaign(cid, <String, Object?>{
      'opened': _results.values.where((v) => v == 'opened').length,
      'results': _results,
    });
  }

  Future<void> _finish() async {
    final actions = ref.read(notificationActionsProvider);
    final opened = _results.values.where((v) => v == 'opened').length;
    await actions.updateCampaign(_campaignId!, <String, Object?>{
      'status': opened > 0 ? 'sent' : 'failed',
      'sent': opened,
      'failed': _results.values.where((v) => v == 'failed').length,
      'noToken': 0,
      'opened': opened,
      'results': _results,
    }, finished: true);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final titles = ['Your WhatsApp number', 'Message & recipients', 'Open chats'];
    return _SheetShell(
      icon: LucideIcons.messageCircle,
      iconColor: _up,
      title: titles[_step],
      subtitle: 'Step ${_step + 1} of 3 · ${widget.recipients.length} recipient${widget.recipients.length == 1 ? '' : 's'}',
      actions: _stepActions(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0)
                  Expanded(
                    child: AnimatedContainer(
                      duration: _med,
                      curve: _ease,
                      height: 1.5,
                      color: i <= _step ? _up.withValues(alpha: 0.7) : Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                AnimatedContainer(
                  duration: _med,
                  curve: _ease,
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i <= _step ? _up : Colors.white.withValues(alpha: 0.08),
                    border: Border.all(color: i <= _step ? _up.withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.12)),
                    boxShadow: i == _step ? [BoxShadow(color: _up.withValues(alpha: 0.45), blurRadius: 12)] : const [],
                  ),
                  child: i < _step
                      ? const Icon(LucideIcons.check, size: 12, color: Color(0xFF06251B))
                      : Text(
                    '${i + 1}',
                    style: _mono(10.5, c: i <= _step ? const Color(0xFF06251B) : Colors.white.withValues(alpha: 0.65), w: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
          AnimatedSwitcher(
            duration: _med,
            switchInCurve: _ease,
            switchOutCurve: Curves.easeIn,
            child: _step == 0 ? _stepNumber() : _step == 1 ? _stepMessage() : _stepSend(),
          ),
        ],
      ),
    );
  }

  List<Widget>? _stepActions() {
    switch (_step) {
      case 0:
        return [
          _ActionPill(label: 'Cancel', height: 38, onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 10),
          _ActionPill(
            label: _saving ? 'Saving…' : 'Save & continue',
            icon: LucideIcons.arrowRight,
            primary: true,
            height: 38,
            spin: _saving,
            disabled: _saving,
            onTap: _saveAndNext,
          ),
        ];
      case 1:
        return [
          _ActionPill(label: 'Back', icon: LucideIcons.chevronLeft, height: 38, onTap: () => setState(() => _step = 0)),
          const SizedBox(width: 10),
          _ActionPill(label: 'Continue', icon: LucideIcons.arrowRight, primary: true, height: 38, onTap: () => setState(() => _step = 2)),
        ];
      default:
        final opened = _results.values.where((v) => v == 'opened').length;
        return [
          _ActionPill(label: 'Back', icon: LucideIcons.chevronLeft, height: 38, onTap: () => setState(() => _step = 1)),
          const SizedBox(width: 10),
          _ActionPill(
            label: opened > 0 ? 'Finish ($opened sent)' : 'Finish',
            icon: LucideIcons.check,
            primary: true,
            height: 38,
            onTap: _finish,
          ),
        ];
    }
  }

  Widget _stepNumber() {
    final valid = _validWa(_centerE164);
    final focused = _phoneFocus.hasFocus;

    return _FadeSlide(
      key: const ValueKey('wa-step0'),
      dy: 8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Customers will chat with this number. It opens in WhatsApp Web / App via wa.me — no API needed.',
            style: _pj(11.5, c: Colors.white.withValues(alpha: 0.58), h: 1.5),
          ),
          const SizedBox(height: 14),
          Text('COUNTRY CODE (AUTO-DETECTED)', style: _mono(9.5, c: Colors.white.withValues(alpha: 0.45), ls: 1.4)),
          const SizedBox(height: 7),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: _pickCountry,
              child: Container(
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 13),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.03),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.globe, size: 14, color: _up),
                    const SizedBox(width: 9),
                    Text('+${_country.dial}', style: _mono(12, c: Colors.white, w: FontWeight.w600)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _country.name,
                        style: _pj(12, c: Colors.white.withValues(alpha: 0.78)),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(LucideIcons.chevronDown, size: 13, color: Colors.white.withValues(alpha: 0.5)),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'CENTER WHATSAPP NUMBER',
            style: _mono(9.5, c: focused ? _up : Colors.white.withValues(alpha: 0.45), ls: 1.4),
          ),
          const SizedBox(height: 7),
          MouseRegion(
            onEnter: (_) => setState(() => _phoneHover = true),
            onExit: (_) => setState(() => _phoneHover = false),
            child: AnimatedContainer(
              duration: _fast,
              curve: _ease,
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 13),
              decoration: BoxDecoration(
                color: focused
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.white.withValues(alpha: _phoneHover ? 0.035 : 0.02),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: focused
                      ? _up.withValues(alpha: 0.55)
                      : (valid ? _up.withValues(alpha: 0.35) : Colors.white.withValues(alpha: _phoneHover ? 0.14 : 0.08)),
                ),
                boxShadow: focused
                    ? [BoxShadow(color: _up.withValues(alpha: 0.15), blurRadius: 16, spreadRadius: -4)]
                    : const [],
              ),
              child: Row(
                children: [
                  Text('+${_country.dial} ', style: _mono(12, c: _up, w: FontWeight.w600)),
                  Expanded(
                    child: Theme(
                      data: _transparentFieldTheme(context),
                      child: TextField(
                        controller: _centerNumber,
                        focusNode: _phoneFocus,
                        cursorColor: _up,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9\s\-]'))],
                        style: _pj(12.5, c: Colors.white),
                        decoration: InputDecoration(
                          filled: false,
                          fillColor: Colors.transparent,
                          hintText: '10 1234 5678',
                          hintStyle: _pj(12.5, c: Colors.white.withValues(alpha: 0.32)),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ),
                  if (_centerNumber.text.trim().isNotEmpty)
                    Icon(valid ? LucideIcons.checkCircle2 : LucideIcons.xCircle, size: 14, color: valid ? _up : _down),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          AnimatedSwitcher(
            duration: _fast,
            child: _centerNumber.text.trim().isEmpty
                ? const SizedBox(height: 16)
                : Padding(
              key: ValueKey('hint-$valid'),
              padding: const EdgeInsets.only(left: 2),
              child: Text(
                valid ? 'Detected: +$_centerE164 (${_country.name})' : 'Enter a valid WhatsApp number.',
                style: _pj(10.5, c: valid ? _up : _down, w: FontWeight.w500),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCountry() async {
    final picked = await _showSheet<_Country>(context, (ctx) {
      return _SheetShell(
        icon: LucideIcons.globe,
        iconColor: _up,
        title: 'Choose country',
        subtitle: 'Dial code used for numbers without a country code.',
        actions: [_ActionPill(label: 'Close', height: 38, onTap: () => Navigator.of(ctx).pop())],
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 320),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final c in _countries)
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    onTap: () => Navigator.of(ctx).pop(c),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                      margin: const EdgeInsets.only(bottom: 2),
                      decoration: BoxDecoration(
                        color: c.iso == _country.iso ? _up.withValues(alpha: 0.12) : Colors.transparent,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Row(
                        children: [
                          Text('+${c.dial}', style: _mono(11, c: c.iso == _country.iso ? _up : Colors.white.withValues(alpha: 0.65))),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              c.name,
                              style: _pj(12, c: c.iso == _country.iso ? Colors.white : Colors.white.withValues(alpha: 0.72), w: c.iso == _country.iso ? FontWeight.w600 : FontWeight.w400),
                            ),
                          ),
                          if (c.iso == _country.iso) const Icon(LucideIcons.check, size: 13, color: _up),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    });
    if (picked != null) setState(() => _country = picked);
  }

  Future<void> _saveAndNext() async {
    if (!_validWa(_centerE164)) {
      Toast.show(context, title: 'Invalid number', message: 'Enter the center WhatsApp number with a valid country code.', tone: StatusTone.warning);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref.read(notificationActionsProvider).saveWhatsApp(_centerE164, _country.iso);
      await _ensureCampaign();
      if (mounted) setState(() => _step = 1);
    } catch (e) {
      if (mounted) {
        Toast.show(context, title: 'Could not save', message: '$e', tone: StatusTone.warning);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _stepMessage() {
    final first = _withNumber.isNotEmpty ? _withNumber.first : null;
    return _FadeSlide(
      key: const ValueKey('wa-step1'),
      dy: 8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.messageCircle, size: 13, color: _up),
                    const SizedBox(width: 7),
                    Text('Message preview (${first?.name ?? 'sample'})', style: _mono(9.5, c: Colors.white.withValues(alpha: 0.5), ls: 1.3)),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _up.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _up.withValues(alpha: 0.2)),
                  ),
                  child: Text(
                    first == null ? _messageForSample() : _messageFor(first),
                    style: _pj(11.5, c: Colors.white.withValues(alpha: 0.9), h: 1.5),
                    maxLines: 5,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text('${_withNumber.length} of ${widget.recipients.length} have a WhatsApp number', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.72), w: FontWeight.w500)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in widget.recipients)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(
                          _validWa(_e164Of(c, _country.dial)) ? LucideIcons.messageCircle : LucideIcons.phoneOff,
                          size: 12.5,
                          color: _validWa(_e164Of(c, _country.dial)) ? _up : _down,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            c.name,
                            style: _pj(11.5, c: Colors.white.withValues(alpha: 0.8), w: FontWeight.w500),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          _validWa(_e164Of(c, _country.dial)) ? _pretty(_e164Of(c, _country.dial)) : 'no valid number',
                          style: _mono(9.5, c: _validWa(_e164Of(c, _country.dial)) ? Colors.white.withValues(alpha: 0.48) : _down),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (_withNumber.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text('No recipient has a valid WhatsApp number — fix the numbers first.', style: _pj(11, c: _down)),
            ),
        ],
      ),
    );
  }

  Widget _stepSend() {
    final opened = _results.values.where((v) => v == 'opened').length;
    return _FadeSlide(
      key: const ValueKey('wa-step2'),
      dy: 8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _up.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _up.withValues(alpha: 0.28)),
            ),
            child: Row(
              children: [
                const Icon(LucideIcons.info, size: 14, color: _up),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'Each button opens WhatsApp (Web/App) with the message pre-filled for that customer. Allow pop-ups to open many chats at once.',
                    style: _pj(11, c: _up, h: 1.5),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (_withNumber.isNotEmpty)
            SizedBox(
              width: double.infinity,
              child: _ActionPill(
                label: _openingAll ? 'Opening chats…' : 'Open all chats ($opened/${_withNumber.length})',
                icon: LucideIcons.externalLink,
                primary: true,
                height: 40,
                spin: _openingAll,
                disabled: _openingAll,
                onTap: _openAll,
              ),
            ),
          const SizedBox(height: 10),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 260),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in _withNumber)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4.5),
                    child: Row(
                      children: [
                        Icon(_resTone(_results[c.id] ?? 'pending').icon, size: 13, color: _resTone(_results[c.id] ?? 'pending').color),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c.name, style: _pj(11.5, c: Colors.white, w: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                              Text(_pretty(_e164Of(c, _country.dial)), style: _mono(9.5, c: Colors.white.withValues(alpha: 0.48))),
                            ],
                          ),
                        ),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: () => _openChat(c),
                            child: AnimatedContainer(
                              duration: _fast,
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                              decoration: BoxDecoration(
                                color: _results[c.id] == 'opened' ? _up.withValues(alpha: 0.16) : Colors.white.withValues(alpha: 0.06),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: _results[c.id] == 'opened' ? _up.withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.12)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.externalLink, size: 11, color: _results[c.id] == 'opened' ? _up : Colors.white.withValues(alpha: 0.78)),
                                  const SizedBox(width: 5),
                                  Text(
                                    _results[c.id] == 'opened' ? 'Reopen' : 'Open chat',
                                    style: _pj(10.5, c: _results[c.id] == 'opened' ? _up : Colors.white.withValues(alpha: 0.85), w: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

ThemeData _transparentFieldTheme(BuildContext context) {
  final base = Theme.of(context);
  return base.copyWith(
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: false,
      fillColor: Colors.transparent,
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      disabledBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
    ),
  );
}

// ───────────────────────── Ortak Glass Sheet Kabuğu ─────────────────────────
class _SheetShell extends StatelessWidget {
  const _SheetShell({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.child,
    this.actions,
  });
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Widget child;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
          child: Material(
            color: Colors.transparent,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF1D0D14), _wine],
                  ),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                  boxShadow: [BoxShadow(color: iconColor.withValues(alpha: 0.16), blurRadius: 60, spreadRadius: -10)],
                ),
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(99)),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: iconColor.withValues(alpha: 0.15),
                                border: Border.all(color: iconColor.withValues(alpha: 0.35)),
                              ),
                              child: Icon(icon, size: 17, color: iconColor),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(title, style: _pj(16, c: Colors.white, w: FontWeight.w700)),
                                  const SizedBox(height: 2),
                                  Text(subtitle, style: _pj(11, c: Colors.white.withValues(alpha: 0.52)), maxLines: 1, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        child,
                        if (actions != null) ...[
                          const SizedBox(height: 18),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              for (var i = 0; i < actions!.length; i++) ...[
                                if (i > 0) const SizedBox(width: 10),
                                actions![i],
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
