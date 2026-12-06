// lib/features/migration/ui/migration_kit.dart
//
// Veri Taşıma ekranının küçük görsel yapı taşları. Ayarlar sayfasının koyu cam görünümünü ve
// paletini izler (yeniden tasarım yok).

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text;
import 'package:google_fonts/google_fonts.dart';

import '../../../core/i18n/i18n.dart';
import '../../../core/theme/app_colors.dart';

const mAccent = Color(0xFFEF233C);
const mRose = Color(0xFFFF4D6D);
const mMuted = Color(0x99FFFFFF);
const mFaint = Color(0x66FFFFFF);
const mMenu = Color(0xFF1A1014);

TextStyle mOutfit(double s, {Color? c, FontWeight w = FontWeight.w600}) =>
    GoogleFonts.outfit(fontSize: s, color: c ?? AppColors.textPrimary, fontWeight: w, letterSpacing: -0.1);
TextStyle mInter(double s, {Color? c, FontWeight w = FontWeight.w400, double? h}) =>
    GoogleFonts.inter(fontSize: s, color: c ?? AppColors.textSecondary, fontWeight: w, height: h);
TextStyle mMono(double s, {Color? c}) => GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? AppColors.textSecondary);

class MPanel extends StatelessWidget {
  const MPanel({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.tint});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final base = tint ?? Colors.white;
    return SizedBox(
      width: double.infinity,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [base.withValues(alpha: 0.17), Colors.black.withValues(alpha: 0.36)],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class MTitle extends StatelessWidget {
  const MTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Container(
            width: 14,
            height: 2.5,
            decoration: BoxDecoration(color: mRose, borderRadius: BorderRadius.circular(2), boxShadow: [BoxShadow(color: mAccent.withValues(alpha: 0.7), blurRadius: 8)]),
          ),
          const SizedBox(width: 9),
          Expanded(child: Text(text, style: mOutfit(13.5))),
          ?trailing,
        ]),
      );
}

class MBtn extends StatefulWidget {
  const MBtn({super.key, required this.label, required this.onTap, this.icon, this.color, this.filled = false, this.dense = false});
  final String label;
  final Future<void> Function()? onTap;
  final IconData? icon;
  final Color? color;
  final bool filled;
  final bool dense;

  @override
  State<MBtn> createState() => _MBtnState();
}

class _MBtnState extends State<MBtn> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? mAccent;
    final fg = widget.filled ? Colors.white : c;
    final enabled = widget.onTap != null && !_busy;
    return Opacity(
      opacity: widget.onTap == null ? 0.4 : 1,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: enabled
              ? () async {
                  setState(() => _busy = true);
                  try {
                    await widget.onTap!();
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                }
              : null,
          child: Ink(
            decoration: BoxDecoration(
              gradient: widget.filled ? LinearGradient(colors: [c, Color.lerp(c, Colors.black, 0.38)!]) : null,
              color: widget.filled ? null : c.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            padding: EdgeInsets.symmetric(horizontal: widget.dense ? 10 : 14, vertical: widget.dense ? 7 : 10),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (_busy)
                SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 1.8, color: fg))
              else if (widget.icon != null)
                Icon(widget.icon, size: 14, color: fg),
              if (_busy || widget.icon != null) const SizedBox(width: 7),
              Text(widget.label, style: mInter(widget.dense ? 11.5 : 12.5, c: fg, w: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }
}

class MChip extends StatelessWidget {
  const MChip(this.label, {super.key, this.color = AppColors.textSecondary, this.icon});
  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 11, color: color), const SizedBox(width: 4)],
          Text(label, style: mInter(10.5, c: color, w: FontWeight.w600)),
        ]),
      );
}

class MNote extends StatelessWidget {
  const MNote(this.text, {super.key, this.color = AppColors.cyan, this.icon = Icons.info_outline});
  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(14)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: mInter(11.5, c: AppColors.textSecondary, h: 1.45))),
        ]),
      );
}

/// Koyu açılır liste.
class MDropdown<T> extends StatelessWidget {
  const MDropdown({super.key, required this.value, required this.items, required this.onChanged, this.width, this.hint = 'Choose'});
  final T? value;
  final List<(T, String)> items;
  final ValueChanged<T?>? onChanged;
  final double? width;
  final String hint;

  @override
  Widget build(BuildContext context) {
    final dd = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(10)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: items.any((i) => i.$1 == value) ? value : null,
          isExpanded: true,
          isDense: true,
          dropdownColor: mMenu,
          iconEnabledColor: mMuted,
          padding: const EdgeInsets.symmetric(vertical: 8),
          hint: Text(hint, style: mInter(12, c: mFaint)),
          style: mInter(12, c: AppColors.textPrimary),
          items: [for (final i in items) DropdownMenuItem<T>(value: i.$1, child: Text(i.$2, overflow: TextOverflow.ellipsis, style: mInter(12, c: AppColors.textPrimary)))],
          onChanged: onChanged,
        ),
      ),
    );
    return width == null ? dd : SizedBox(width: width, child: dd);
  }
}

class MCheck extends StatelessWidget {
  const MCheck({super.key, required this.value, required this.onChanged, required this.label});
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String label;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onChanged == null ? null : () => onChanged!(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(value ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, size: 18, color: value ? mRose : mMuted),
            const SizedBox(width: 9),
            Expanded(child: Text(label, style: mInter(12, c: AppColors.textPrimary, h: 1.4))),
          ]),
        ),
      );
}

class MStat extends StatelessWidget {
  const MStat(this.label, this.value, {super.key, this.color = AppColors.textPrimary});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(value, style: mOutfit(16, c: color)),
          Text(label, style: mInter(10.5, c: mMuted)),
        ]),
      );
}

/// Sözlükteki "{0}" yer tutuculu kalıbı etkin dile çevirip değerleri yerleştirir (mevcut i18n sözlüğü).
String tl(String template, [List<Object?> args = const []]) {
  var out = tr(template);
  for (var i = 0; i < args.length; i++) {
    out = out.replaceAll('{$i}', '${args[i]}');
  }
  return out;
}

/// Motorun ürettiği İngilizce iletiyi (ör. "Phone: not a valid phone number — left empty; …") parça parça çevirir.
/// Arapça kapalıysa dokunmaz. Bilinmeyen parçalar (kullanıcı verisi) olduğu gibi kalır.
String mt(String s) {
  if (!I18n.isArabic || s.isEmpty) return s;
  final t = I18n.translate(s);
  if (t != s) return t;
  final crumb = s.lastIndexOf(' › ');
  if (crumb > 0) return '${s.substring(0, crumb)} › ${mt(s.substring(crumb + 3))}';
  final dash = s.indexOf(' — ');
  if (dash > 0) return '${mt(s.substring(0, dash))} — ${mt(s.substring(dash + 3))}';
  final colon = s.indexOf(': ');
  if (colon > 0 && colon < 60) return '${I18n.translate(s.substring(0, colon))}: ${mt(s.substring(colon + 2))}';
  final dot = s.indexOf('. ');
  if (dot > 0 && dot < s.length - 2) return '${mt(s.substring(0, dot + 1))} ${mt(s.substring(dot + 2))}';
  return s;
}

String mErr(Object e) {
  final s = e.toString();
  return mt(s.replaceFirst(RegExp(r'^(Exception|StateError|Bad state|SourceParseException|PermissionDeniedException):\s*'), ''));
}
