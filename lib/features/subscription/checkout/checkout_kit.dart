// lib/features/subscription/checkout/checkout_kit.dart
//
// Visual primitives for the REVLINE checkout & payment-result pages. They are
// thin adapters over the subscription design kit (ui/sub_kit.dart), so the
// XPay checkout and the result screen share the exact surfaces, buttons,
// steppers and motion of the Subscription page and the Service Code page.

import 'package:flutter/material.dart' hide Text;
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/utils.dart';
import '../ui/sub_kit.dart';

export '../ui/sub_kit.dart';

const kCkBgAsset = kSkBgAsset;
const ckRed = skRed;
const ckRedHi = skRedHi;
const ckWine = skWine;
const ckBurgundy = Color(0xFF5E0C26);
const ckCream = skSnow;
const ckGold = skGold;
const ckUp = skUp;
const ckDown = skDown;
const ckCyan = skCyan;
const ckEase = skEase;

TextStyle ckText(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) => skText(s, c: c ?? ckCream, w: w, ls: ls, h: h);

TextStyle ckMono(double s, {Color? c, FontWeight w = FontWeight.w500}) => skMono(s, c: c ?? ckCream, w: w);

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
  Widget build(BuildContext context) => SkBackdrop(glow: glow, imageOpacity: 0.6);
}

// ───────────────────────── Glass card ─────────────────────────
class CkGlass extends StatelessWidget {
  const CkGlass({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(22),
    this.radius = 16,
    this.tint,
    this.strong = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final double radius;
  final Color? tint;

  /// Red "active" fill (hero surfaces).
  final bool strong;

  @override
  Widget build(BuildContext context) {
    // Entrance is driven by the surrounding CkReveal.
    return SkGlass(radius: radius, padding: padding, tint: tint, active: strong, enter: false, child: child);
  }
}

// ───────────────────────── Entrance ─────────────────────────
class CkReveal extends StatelessWidget {
  const CkReveal({super.key, required this.child, this.delay = Duration.zero, this.dy = 14});
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  Widget build(BuildContext context) => SkFadeSlide(delay: delay, dy: dy, child: child);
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

/// Numbered section label: "01  ORDER SUMMARY".
class CkSectionLabel extends StatelessWidget {
  const CkSectionLabel({super.key, required this.index, required this.text, this.trailing});
  final String index;
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(index, style: skMono(10.5, c: ckRedHi, w: FontWeight.w600)),
        const SizedBox(width: 10),
        Expanded(child: Text(text.toUpperCase(), style: ckText(10, c: ckDim(0.62), w: FontWeight.w700, ls: 1.5))),
        ?trailing,
      ],
    );
  }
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
          Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: ckText(10.5, c: color, w: FontWeight.w600))),
        ],
      ),
    );
  }
}

/// Primary / secondary action button.
class CkButton extends StatelessWidget {
  const CkButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.trailingIcon,
    this.primary = true,
    this.busy = false,
    this.height = 48,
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
  Widget build(BuildContext context) {
    final b = SkPill(
      label: label,
      onTap: onTap,
      icon: icon,
      trailingIcon: trailingIcon,
      primary: primary,
      busy: busy,
      height: height,
      expand: expand,
    );
    return expand ? SizedBox(width: double.infinity, child: b) : b;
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
  Widget build(BuildContext context) => SkKv(label: label, value: value, valueColor: valueColor ?? (muted ? ckDim(0.6) : null), icon: icon);
}

class CkHairline extends StatelessWidget {
  const CkHairline({super.key});
  @override
  Widget build(BuildContext context) => const SkHairline(margin: EdgeInsets.symmetric(vertical: 12));
}

/// Inline notice (error / info / success).
class CkNotice extends StatelessWidget {
  const CkNotice({super.key, required this.text, this.color = ckDown, this.icon = LucideIcons.alertTriangle, this.action});
  final String text;
  final Color color;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => SkNotice(text: text, color: color, icon: icon, action: action);
}

/// The three-stage checkout journey shared by the wizard, the XPay page and
/// the confirmation page: Plan → Payment → Confirmation.
class CkJourney extends StatelessWidget {
  const CkJourney({super.key, required this.current});

  /// 0 = plan, 1 = payment, 2 = confirmation, 3 = all done.
  final int current;

  static const steps = [SkStep('Plan'), SkStep('Payment'), SkStep('Confirmation')];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      return ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SkStepper(steps: steps, current: current, compact: c.maxWidth < 420),
      );
    });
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
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (skReduced(context)) {
      _c.value = 0.5;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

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
