import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/widgets.dart' as w show Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import 'i18n.dart';

const Color _kPink = Color(0xFFFF2D55);
const Color _kCrimson = Color(0xFFD9163B);

/// Blurred AR | EN pill used on the auth screens (login / register).
class LanguagePill extends ConsumerWidget {
  const LanguagePill({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    final isAr = locale.languageCode == 'ar';
    final seg = compact ? 34.0 : 40.0;
    final h = compact ? 30.0 : 34.0;

    Widget label(String text, bool active) {
      return SizedBox(
        width: seg,
        height: h - 6,
        child: Center(
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            style: GoogleFonts.inter(
              fontSize: compact ? 11 : 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: active ? Colors.white : const Color(0xFFD4C9CE),
            ),
            child: w.Text(text),
          ),
        ),
      );
    }

    return Directionality(
      // The pill always reads AR | EN regardless of the page direction.
      textDirection: TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.16),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              height: h,
              padding: const EdgeInsets.all(3),
              color: const Color(0x3B1D0E14),
              child: Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                    left: isAr ? 0 : seg,
                    top: 0,
                    bottom: 0,
                    width: seg,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [_kPink, _kCrimson],
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: _kCrimson.withValues(alpha: 0.35),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _Tap(
                        onTap: () => ref.read(localeProvider.notifier).setLanguage('ar'),
                        child: label('AR', isAr),
                      ),
                      _Tap(
                        onTap: () => ref.read(localeProvider.notifier).setLanguage('en'),
                        child: label('EN', !isAr),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact language toggle for the dashboard top bar.
class TopbarLanguageButton extends ConsumerStatefulWidget {
  const TopbarLanguageButton({super.key, this.compact = false});

  final bool compact;

  @override
  ConsumerState<TopbarLanguageButton> createState() => _TopbarLanguageButtonState();
}

class _TopbarLanguageButtonState extends ConsumerState<TopbarLanguageButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(localeProvider).languageCode == 'ar';
    // The button offers the language you are NOT currently using.
    final label = isAr ? 'EN' : 'AR';
    final tip = isAr ? 'Switch to English' : 'التبديل إلى العربية';

    return Tooltip(
      message: tip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _down = true),
          onTapCancel: () => setState(() => _down = false),
          onTapUp: (_) => setState(() => _down = false),
          onTap: () => ref.read(localeProvider.notifier).toggle(),
          child: AnimatedScale(
            scale: _down ? 0.93 : 1,
            duration: const Duration(milliseconds: 120),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: 30,
              padding: EdgeInsets.symmetric(horizontal: widget.compact ? 8 : 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: Colors.white.withValues(alpha: _hover ? 0.09 : 0.05),
                border: Border.all(color: Colors.white.withValues(alpha: _hover ? 0.16 : 0.09)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.language,
                    size: 14,
                    color: _hover ? Colors.white : const Color(0xFFC9CCD3),
                  ),
                  const SizedBox(width: 6),
                  w.Text(
                    label,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: _hover ? Colors.white : const Color(0xFFE6E8EC),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tap extends StatelessWidget {
  const _Tap({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child),
    );
  }
}
