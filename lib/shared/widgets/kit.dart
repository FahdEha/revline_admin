import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:shimmer/shimmer.dart';

import '../../core/animations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils.dart';
import '../animations/custom_cursor.dart';
import '../../core/i18n/i18n.dart';

/// Page masthead used by every admin page.
///
/// The title uses the scramble effect, but only on first paint of the route so
/// navigation never feels sluggish when moving quickly.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.eyebrow,
    this.actions = const [],
    this.badge,
  });

  final String title;
  final String? subtitle;
  final String? eyebrow;
  final List<Widget> actions;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (eyebrow != null) ...[
                    Text(eyebrow!.toUpperCase(), style: AppTextStyles.eyebrow),
                    const SizedBox(width: 10),
                    Container(width: 22, height: 1, color: AppColors.hairlineStrong),
                    const SizedBox(width: 10),
                  ],
                  ?badge,
                ],
              ),
              const SizedBox(height: 10),
              Text(title, style: AppTextStyles.h1.copyWith(fontSize: 28)),
              if (subtitle != null) ...[
                const SizedBox(height: 7),
                Text(subtitle!, style: AppTextStyles.small.copyWith(color: AppColors.textTertiary, fontSize: 12.5)),
              ],
            ],
          ),
        ),
        if (actions.isNotEmpty)
          Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
      ],
    );
  }
}

/// Small caps label with an optional trailing rule — used inside cards.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(text.toUpperCase(), style: AppTextStyles.eyebrow.copyWith(color: AppColors.textTertiary, fontSize: 9.5)),
        const SizedBox(width: 12),
        const Expanded(child: Divider(height: 1)),
        if (trailing != null) ...[const SizedBox(width: 12), trailing!],
      ],
    );
  }
}

/// Labelled input with the product's field chrome.
class AppField extends StatelessWidget {
  const AppField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.initialValue,
    this.keyboardType,
    this.obscure = false,
    this.icon,
    this.suffix,
    this.onChanged,
    this.onSubmitted,
    this.maxLines = 1,
    this.enabled = true,
    this.autofocus = false,
    this.inputFormatters,
    this.style,
    this.mono = false,
    this.textCapitalization = TextCapitalization.none,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final String? initialValue;
  final TextInputType? keyboardType;
  final bool obscure;
  final IconData? icon;
  final Widget? suffix;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final int maxLines;
  final bool enabled;
  final bool autofocus;
  final List<TextInputFormatter>? inputFormatters;
  final TextStyle? style;
  final bool mono;
  final TextCapitalization textCapitalization;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null) ...[
          Text(label!.toUpperCase(), style: AppTextStyles.micro.copyWith(fontSize: 9.5, letterSpacing: 1.2, color: AppColors.textTertiary)),
          const SizedBox(height: 7),
        ],
        TextFormField(
          controller: controller,
          initialValue: controller == null ? initialValue : null,
          keyboardType: keyboardType,
          obscureText: obscure,
          onChanged: onChanged,
          onFieldSubmitted: onSubmitted,
          maxLines: maxLines,
          enabled: enabled,
          autofocus: autofocus,
          inputFormatters: inputFormatters,
          textCapitalization: textCapitalization,
          cursorColor: AppColors.aurum,
          cursorWidth: 1.4,
          style: style ?? (mono ? AppTextStyles.mono.copyWith(fontSize: 12.5) : AppTextStyles.body.copyWith(color: AppColors.textPrimary)),
          decoration: InputDecoration(
            hintText: tr(hint),
            prefixIcon: icon == null ? null : Icon(icon, size: 15, color: AppColors.textTertiary),
            prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 20),
            suffixIcon: suffix,
          ),
        ),
      ],
    );
  }
}

/// Search input with the command-palette affordance baked in.
class SearchField extends StatelessWidget {
  const SearchField({
    super.key,
    this.controller,
    this.hint = 'Search',
    this.onChanged,
    this.width = 260,
    this.shortcut,
  });

  final TextEditingController? controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final double width;
  final String? shortcut;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        cursorColor: AppColors.aurum,
        cursorWidth: 1.4,
        style: AppTextStyles.body.copyWith(color: AppColors.textPrimary, fontSize: 12.5),
        decoration: InputDecoration(
          hintText: tr(hint),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          prefixIcon: const Icon(Icons.search_rounded, size: 15, color: AppColors.textTertiary),
          prefixIconConstraints: const BoxConstraints(minWidth: 36),
          suffixIcon: shortcut == null
              ? null
              : Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        border: Border.all(color: AppColors.hairlineStrong),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(shortcut!, style: AppTextStyles.monoSmall.copyWith(fontSize: 9)),
                    ),
                  ),
                ),
        ),
      ),
    );
  }
}

/// Segmented pill switch (grid/list, month/year, filters).
class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.dense = false,
  });

  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppColors.voidBlack.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(dense ? 7 : 9),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in options.entries)
            CursorZone(
              mode: CursorMode.click,
              child: GestureDetector(
                onTap: () => onChanged(entry.key),
                child: AnimatedContainer(
                  duration: Motion.fast,
                  padding: EdgeInsets.symmetric(horizontal: dense ? 10 : 13, vertical: dense ? 5 : 7),
                  decoration: BoxDecoration(
                    color: entry.key == value ? AppColors.slateLight : Colors.transparent,
                    borderRadius: BorderRadius.circular(dense ? 5 : 7),
                    border: Border.all(color: entry.key == value ? AppColors.hairlineStrong : Colors.transparent),
                  ),
                  child: Text(
                    entry.value,
                    style: AppTextStyles.micro.copyWith(
                      fontSize: dense ? 10 : 11,
                      color: entry.key == value ? AppColors.textPrimary : AppColors.textTertiary,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Monogram avatar with a stable hue per name.
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.size = 36, this.badge, this.imageUrl});

  final String name;
  final double size;
  final Widget? badge;
  final String? imageUrl;

  @override
  Widget build(BuildContext context) {
    final hue = hueFor(name);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [hue.withValues(alpha: 0.35), hue.withValues(alpha: 0.10)],
              ),
              border: Border.all(color: hue.withValues(alpha: 0.35)),
            ),
            alignment: Alignment.center,
            child: Text(
              initialsOf(name),
              style: AppTextStyles.bodyStrong.copyWith(
                fontSize: size * 0.31,
                letterSpacing: 0.2,
                color: Colors.white.withValues(alpha: 0.92),
              ),
            ),
          ),
          if (badge != null) PositionedDirectional(end: -2, bottom: -2, child: badge!),
        ],
      ),
    );
  }
}

/// Label/value stack used in drawers and detail panels.
class KV extends StatelessWidget {
  const KV({super.key, required this.label, required this.value, this.valueStyle, this.mono = false});

  final String label;
  final String value;
  final TextStyle? valueStyle;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: AppTextStyles.micro.copyWith(fontSize: 9, letterSpacing: 1.1, color: AppColors.textTertiary)),
        const SizedBox(height: 5),
        Text(
          value,
          style: valueStyle ?? (mono ? AppTextStyles.mono.copyWith(fontSize: 12) : AppTextStyles.bodyStrong.copyWith(fontSize: 12.5)),
        ),
      ],
    );
  }
}

/// Shimmering placeholder block.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height = 14, this.radius = 6});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: AppColors.slate,
      highlightColor: AppColors.slateLight,
      period: const Duration(milliseconds: 1600),
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: AppColors.slate,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    this.message,
    this.icon = Icons.inbox_rounded,
    this.action,
    this.compact = false,
  });

  final String title;
  final String? message;
  final IconData icon;
  final Widget? action;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: compact ? 28 : 64, horizontal: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: compact ? 42 : 54,
              height: compact ? 42 : 54,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.aurum.withValues(alpha: 0.05),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Icon(icon, size: compact ? 18 : 22, color: AppColors.textTertiary),
            ),
            SizedBox(height: compact ? 12 : 18),
            Text(title, style: AppTextStyles.bodyStrong.copyWith(fontSize: 13.5), textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: AppTextStyles.small.copyWith(color: AppColors.textTertiary, fontSize: 11.5),
                ),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

/// Delta chip: ▲ 12.4% in jade / ▼ 3.1% in crimson.
class DeltaChip extends StatelessWidget {
  const DeltaChip({super.key, required this.value, this.label, this.inverse = false});

  final double value;
  final String? label;
  final bool inverse;

  @override
  Widget build(BuildContext context) {
    final positive = inverse ? value < 0 : value >= 0;
    final c = positive ? AppColors.jade : AppColors.crimson;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: c.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(value >= 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 9, color: c),
              const SizedBox(width: 2),
              Text(
                '${value.abs().toStringAsFixed(1)}%',
                style: AppTextStyles.monoSmall.copyWith(fontSize: 9, color: c, fontWeight: FontWeight.w500),
              ),
            ],
          ),
        ),
        if (label != null) ...[
          const SizedBox(width: 6),
          Text(label!, style: AppTextStyles.micro.copyWith(fontSize: 10, color: AppColors.textTertiary)),
        ],
      ],
    );
  }
}

/// Tiny caps tag with an optional leading dot.
class Tag extends StatelessWidget {
  const Tag({super.key, required this.text, this.color = AppColors.textSecondary, this.dot = false});

  final String text;
  final Color color;
  final bool dot;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (dot) ...[
          Container(width: 4, height: 4, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 5),
        ],
        Text(text.toUpperCase(), style: AppTextStyles.monoSmall.copyWith(fontSize: 9, color: color, letterSpacing: 0.8)),
      ],
    );
  }
}

/// Horizontal scroll helper for dense tables on narrow windows.
class TableScroll extends StatelessWidget {
  const TableScroll({super.key, required this.child, required this.minWidth});

  final Widget child;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= minWidth) return child;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: minWidth, child: child),
        );
      },
    );
  }
}
