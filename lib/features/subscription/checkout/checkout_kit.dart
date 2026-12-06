// lib/features/subscription/checkout/checkout_kit.dart
//
// Visual primitives for the REVLINE checkout & payment-result pages. Same
// tokens as the Invoices / Subscription pages: wine-black base, REVLINE red,
// cream type, gold accents, Plus Jakarta Sans, frosted glass.

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/utils.dart';

const kCkBgAsset = 'assets/images/admin_bg_revline.png';
const ckRed = Color(0xFFE0123F);
const ckRedHi = Color(0xFFFF2E5F);
const ckWine = Color(0xFF0A0508);
const ckBurgundy = Color(0xFF5E0C26);
const ckCream = Color(0xFFF4EBDD);
const ckGold = Color(0xFFF2C46C);
const ckUp = Color(0xFF34D17A);
const ckDown = Color(0xFFFF3B62);
const ckCyan = Color(0xFF56C8FF);
const ckEase = Curves.easeOutCubic;

TextStyle ckText(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) =>
    GoogleFonts.plusJakartaSans(fontSize: s, color: c ?? ckCream, fontWeight: w, letterSpacing: ls, height: h);

TextStyle ckMono(double s, {Color? c, FontWeight w = FontWeight.w500}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? ckCream, fontWeight: w);

Color ckDim(double a) => ckCream.withValues(alpha: a);

/// "EGP 3,500" (decimals only when the amount has piasters). Localized by the dictionary.
String ckMoney(int minor, [String currency = 'EGP']) {
  final v = minor / 100;
  final decimals = minor % 100 == 0 ? 0 : 2;
  if (currency == 'EGP') return Fmt.egp(v, decimals: decimals);
  return '$currency ${Fmt.egp(v, symbol: false, decimals: decimals)}';
}

String ckDate(int ms) => ms <= 0 ? '—' : Fmt.date(DateTime.fromMillisecondsSinceEpoch(ms));

// ───────────────────────── Backdrop ─────────────────────────
class CkBackdrop extends StatelessWidget {
  const CkBackdrop({super.key, this.glow = ckRed});
  final Color glow;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth.isFinite ? c.maxWidth : 1200.0;
          final imgH = math.min(760.0, math.max(380.0, w * 0.52));
          return Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: ckWine),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: ClipRect(
                  child: Opacity(
                    opacity: 0.55,
                    child: RtlMirror(
                      child: Image.asset(
                        kCkBgAsset,
                        fit: BoxFit.cover,
                        alignment: Alignment.topCenter,
                        filterQuality: FilterQuality.medium,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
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
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [ckWine.withValues(alpha: 0.15), ckWine.withValues(alpha: 0.55), ckWine],
                      stops: const [0, 0.55, 1],
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: const Alignment(0.85, -0.6),
                      radius: 1.1,
                      colors: [glow.withValues(alpha: 0.20), glow.withValues(alpha: 0.0)],
                    ),
                  ),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(-1.0, 0.9),
                      radius: 0.8,
                      colors: [Color(0x225E0C26), Color(0x005E0C26)],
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

// ───────────────────────── Glass card ─────────────────────────
class CkGlass extends StatelessWidget {
  const CkGlass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
    this.radius = 24,
    this.tint,
    this.strong = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color? tint;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final t = tint ?? ckRed;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.45), blurRadius: 40, offset: const Offset(0, 18)),
          BoxShadow(color: t.withValues(alpha: strong ? 0.16 : 0.08), blurRadius: 60, spreadRadius: -10),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: Color.lerp(Colors.white, t, 0.35)!.withValues(alpha: strong ? 0.20 : 0.11)),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: strong
                    ? [const Color(0xD85E0C26), const Color(0xEB2A0613)]
                    : [const Color(0xC412080D), const Color(0xD80A0508)],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Entrance ─────────────────────────
class CkReveal extends StatelessWidget {
  const CkReveal({super.key, required this.child, this.delay = Duration.zero, this.dy = 14});
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  Widget build(BuildContext context) {
    final total = const Duration(milliseconds: 520) + delay;
    final start = delay.inMilliseconds / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      curve: Interval(start, 1, curve: ckEase),
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, dy * (1 - t)), child: child),
      ),
      child: child,
    );
  }
}

// ───────────────────────── Brand mark ─────────────────────────
class CkBrand extends StatelessWidget {
  const CkBrand({super.key, this.caption = 'Secure checkout'});
  final String caption;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            gradient: const LinearGradient(colors: [ckRedHi, ckRed, ckBurgundy], begin: Alignment.topLeft, end: Alignment.bottomRight),
            boxShadow: [BoxShadow(color: ckRed.withValues(alpha: 0.45), blurRadius: 18)],
          ),
          alignment: Alignment.center,
          child: Text('R', style: ckText(17, c: Colors.white, w: FontWeight.w800)),
        ),
        const SizedBox(width: 11),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('REVLINE', style: ckText(14, c: ckCream, w: FontWeight.w800, ls: 2.4)),
            Text(caption, style: ckText(10.5, c: ckDim(0.55), ls: 0.4)),
          ],
        ),
      ],
    );
  }
}

class CkEyebrow extends StatelessWidget {
  const CkEyebrow(this.text, {super.key, this.color = ckGold});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), style: ckText(10, c: color.withValues(alpha: 0.85), w: FontWeight.w700, ls: 1.6));
}

class CkChip extends StatelessWidget {
  const CkChip({super.key, required this.label, required this.icon, this.color = ckGold});
  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 6),
          Text(label, style: ckText(10.5, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

/// Primary / secondary action button.
class CkButton extends StatefulWidget {
  const CkButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.trailingIcon,
    this.primary = true,
    this.busy = false,
    this.height = 52,
    this.expand = false,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool primary;
  final bool busy;
  final double height;
  final bool expand;

  @override
  State<CkButton> createState() => _CkButtonState();
}

class _CkButtonState extends State<CkButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null && !widget.busy;
    final rtl = isRtl(context);
    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.busy)
          const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
        else if (widget.icon != null)
          Icon(widget.icon, size: 16, color: widget.primary ? Colors.white : ckCream),
        if (widget.busy || widget.icon != null) const SizedBox(width: 10),
        Flexible(
          child: Text(
            widget.label,
            overflow: TextOverflow.ellipsis,
            style: ckText(14, c: widget.primary ? Colors.white : ckCream, w: FontWeight.w700, ls: 0.2),
          ),
        ),
        if (widget.trailingIcon != null && !widget.busy) ...[
          const SizedBox(width: 10),
          Transform.flip(
            flipX: rtl,
            child: Icon(widget.trailingIcon, size: 16, color: widget.primary ? Colors.white : ckCream),
          ),
        ],
      ],
    );
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: enabled ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: ckEase,
          height: widget.height,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          transform: Matrix4.translationValues(0, _hover && enabled ? -1.5 : 0, 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.height / 2),
            gradient: widget.primary
                ? LinearGradient(
                    colors: enabled ? const [ckRedHi, ckRed, Color(0xFFA30C30)] : [ckRed.withValues(alpha: 0.35), ckRed.withValues(alpha: 0.25)],
                  )
                : null,
            color: widget.primary ? null : Colors.white.withValues(alpha: _hover ? 0.08 : 0.04),
            border: Border.all(color: widget.primary ? ckRedHi.withValues(alpha: 0.6) : ckCream.withValues(alpha: 0.16)),
            boxShadow: widget.primary && enabled
                ? [BoxShadow(color: ckRed.withValues(alpha: _hover ? 0.55 : 0.35), blurRadius: _hover ? 28 : 18, offset: const Offset(0, 8))]
                : null,
          ),
          child: content,
        ),
      ),
    );
  }
}

/// Label/value row used in totals.
class CkLine extends StatelessWidget {
  const CkLine({super.key, required this.label, required this.value, this.valueColor, this.muted = false, this.icon});
  final String label;
  final String value;
  final Color? valueColor;
  final bool muted;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: valueColor ?? ckDim(0.5)), const SizedBox(width: 8)],
          Expanded(child: Text(label, style: ckText(13, c: ckDim(muted ? 0.5 : 0.72)))),
          Text(value, style: ckText(13.5, c: valueColor ?? ckDim(muted ? 0.6 : 0.92), w: FontWeight.w600)),
        ],
      ),
    );
  }
}

class CkHairline extends StatelessWidget {
  const CkHairline({super.key});
  @override
  Widget build(BuildContext context) => Container(
        height: 1,
        margin: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [ckCream.withValues(alpha: 0.0), ckCream.withValues(alpha: 0.14), ckCream.withValues(alpha: 0.0)]),
        ),
      );
}

/// Inline notice (error / info / success).
class CkNotice extends StatelessWidget {
  const CkNotice({super.key, required this.text, this.color = ckDown, this.icon = LucideIcons.alertTriangle, this.action});
  final String text;
  final Color color;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.30)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: ckText(12.5, c: color, h: 1.45))),
          if (action != null) ...[const SizedBox(width: 10), action!],
        ],
      ),
    );
  }
}

/// Soft shimmering placeholder block.
class CkSkeleton extends StatefulWidget {
  const CkSkeleton({super.key, this.height = 16, this.width, this.radius = 8});
  final double height;
  final double? width;
  final double radius;

  @override
  State<CkSkeleton> createState() => _CkSkeletonState();
}

class _CkSkeletonState extends State<CkSkeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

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
        return Container(
          height: widget.height,
          width: widget.width,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(
              begin: Alignment(-1.5 + 3 * t, 0),
              end: Alignment(-0.5 + 3 * t, 0),
              colors: [ckCream.withValues(alpha: 0.05), ckCream.withValues(alpha: 0.12), ckCream.withValues(alpha: 0.05)],
            ),
          ),
        );
      },
    );
  }
}
