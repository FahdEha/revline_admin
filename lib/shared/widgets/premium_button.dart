import 'package:flutter/material.dart' hide Text;

import '../../core/animations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../animations/custom_cursor.dart';
import '../animations/magnetic_button.dart';
import '../../core/i18n/i18n.dart';

enum ButtonKind { primary, outline, ghost, dark }

/// The product's button.
///
/// Primary uses a brushed-metal gradient that brightens under the pointer, and
/// a sheen band that sweeps across on hover — the same trick used by high-end
/// hardware sites to imply a physical, lit surface.
class PremiumButton extends StatefulWidget {
  const PremiumButton({
    super.key,
    required this.label,
    this.onTap,
    this.icon,
    this.trailingIcon,
    this.kind = ButtonKind.primary,
    this.dense = false,
    this.expand = false,
    this.magnetic = true,
    this.tone,
  });

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;
  final IconData? trailingIcon;
  final ButtonKind kind;
  final bool dense;
  final bool expand;
  final bool magnetic;

  /// Overrides the accent colour (used for destructive actions).
  final Color? tone;

  @override
  State<PremiumButton> createState() => _PremiumButtonState();
}

class _PremiumButtonState extends State<PremiumButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final accent = widget.tone ?? AppColors.aurum;
    final h = widget.dense ? 40.0 : 50.0;
    final px = widget.dense ? 16.0 : 22.0;

    final (Color bg, Color fg, Border? border) = switch (widget.kind) {
      ButtonKind.primary => (accent, const Color(0xFF0B0805), null),
      ButtonKind.outline => (
        Colors.transparent,
        AppColors.textPrimary,
        Border.all(
          color: _hover
              ? accent.withValues(alpha: 0.55)
              : AppColors.hairlineStrong,
        ),
      ),
      ButtonKind.ghost => (Colors.transparent, AppColors.textSecondary, null),
      ButtonKind.dark => (
        AppColors.slate,
        AppColors.textPrimary,
        Border.all(color: AppColors.hairline),
      ),
    };

    final button = MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: Motion.normal,
        curve: Motion.out,
        height: h,
        width: widget.expand ? double.infinity : null,
        decoration: BoxDecoration(
          color: widget.kind == ButtonKind.primary ? null : bg,
          gradient: widget.kind == ButtonKind.primary
              ? LinearGradient(
                  colors: _hover
                      ? [
                          accent,
                          Color.lerp(accent, Colors.white, 0.22)!,
                          accent,
                        ]
                      : [
                          Color.lerp(accent, Colors.white, 0.08)!,
                          accent,
                          Color.lerp(accent, Colors.black, 0.12)!,
                        ],
                )
              : null,
          borderRadius: BorderRadius.circular(widget.dense ? 8 : 10),
          border: border,
          boxShadow: widget.kind == ButtonKind.primary
              ? [
                  BoxShadow(
                    color: accent.withValues(alpha: _hover ? 0.34 : 0.16),
                    blurRadius: _hover ? 28 : 16,
                    offset: const Offset(0, 6),
                    spreadRadius: -4,
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.dense ? 8 : 10),
          child: Stack(
            children: [
              if (_hover && widget.kind == ButtonKind.primary)
                Positioned.fill(child: IgnorePointer(child: _Sheen())),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: widget.onTap,
                  hoverColor: Colors.transparent,
                  splashColor: widget.kind == ButtonKind.primary
                      ? Colors.black.withValues(alpha: 0.08)
                      : Colors.white.withValues(alpha: 0.04),
                  // The ink surface must cover the whole button, not just the
                  // label run — otherwise the padding is dead to the pointer.
                  child: SizedBox(
                    height: h,
                    width: widget.expand ? double.infinity : null,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: px),
                      child: Row(
                        mainAxisSize: widget.expand
                            ? MainAxisSize.max
                            : MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (widget.icon != null) ...[
                            Icon(
                              widget.icon,
                              size: widget.dense ? 14 : 16,
                              color: fg,
                            ),
                            SizedBox(width: widget.dense ? 7 : 9),
                          ],
                          Text(
                            widget.label,
                            style: AppTextStyles.bodyStrong.copyWith(
                              fontSize: widget.dense ? 12 : 13,
                              color: fg,
                              letterSpacing: -0.1,
                            ),
                          ),
                          if (widget.trailingIcon != null) ...[
                            SizedBox(width: widget.dense ? 7 : 9),
                            TweenAnimationBuilder<double>(
                              tween: Tween(end: _hover ? 3.0 : 0.0),
                              duration: Motion.normal,
                              curve: Motion.out,
                              builder: (_, dx, child) => Transform.translate(
                                offset: Offset(dx, 0),
                                child: child,
                              ),
                              child: Icon(
                                widget.trailingIcon,
                                size: widget.dense ? 14 : 16,
                                color: fg,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final wrapped = CursorZone(
      mode: widget.onTap == null ? CursorMode.idle : CursorMode.click,
      label: widget.onTap == null ? null : (widget.dense ? null : 'GO'),
      child: button,
    );

    return widget.magnetic
        ? Magnetic(strength: 5, cursorMode: CursorMode.click, child: wrapped)
        : wrapped;
  }
}

class _Sheen extends StatefulWidget {
  @override
  State<_Sheen> createState() => _SheenState();
}

class _SheenState extends State<_Sheen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) => FractionalTranslation(
        translation: Offset(-1.4 + _c.value * 2.8, 0),
        child: Transform(
          transform: Matrix4.skewX(-0.35),
          child: Container(
            width: 40,
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0x00FFFFFF),
                  Color(0x55FFFFFF),
                  Color(0x00FFFFFF),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Square icon button used in toolbars and table rows.
class GhostIconButton extends StatelessWidget {
  const GhostIconButton({
    super.key,
    required this.icon,
    this.onTap,
    this.tooltip,
    this.tone,
    this.size = 34,
    this.active = false,
  });

  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final Color? tone;
  final double size;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = tone ?? AppColors.textSecondary;
    final child = _HoverSurface(
      enabled: onTap != null,
      builder: (hover) => AnimatedContainer(
        duration: Motion.fast,
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: active || hover
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active ? AppColors.hairlineStrong : Colors.transparent,
          ),
        ),
        child: Icon(
          icon,
          size: size * 0.44,
          color: hover || active ? AppColors.textPrimary : c,
        ),
      ),
      onTap: onTap,
    );

    final wrapped = CursorZone(
      mode: onTap == null ? CursorMode.idle : CursorMode.click,
      child: child,
    );

    return tooltip == null
        ? wrapped
        : Tooltip(message: tr(tooltip), child: wrapped);
  }
}

class _HoverSurface extends StatefulWidget {
  const _HoverSurface({required this.builder, this.onTap, this.enabled = true});

  final Widget Function(bool hover) builder;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  State<_HoverSurface> createState() => _HoverSurfaceState();
}

class _HoverSurfaceState extends State<_HoverSurface> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: widget.builder(_hover && widget.enabled),
      ),
    );
  }
}
