import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/animations.dart';
import '../../core/scroll.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../shared/animations/gradient_blobs.dart';
import '../../shared/three/car_stage.dart';
import 'widgets/landing_chapters.dart';
import 'widgets/landing_sections.dart';
import '../../core/i18n/i18n.dart';

/// The opening experience.
///
/// Layout contract
/// ---------------
/// The 3D stage is a DOM canvas (`HtmlElementView`) which sits *above* Flutter's
/// canvas in the browser's stacking order. So the composition is built in two
/// columns that never overlap: story copy on the left, showroom on the right.
/// Flutter never has to paint over the canvas — which is exactly why this stays
/// smooth at 60fps instead of fighting compositing.
///
/// Scrolling does three things at once:
///   * feeds a 0..1 progress value to the car (orbit → explode → dive → rebuild)
///   * cross-fades the story chapter on the left
///   * slides the stage away once the marketing sections begin
class LandingPage extends ConsumerStatefulWidget {
  const LandingPage({super.key});

  @override
  ConsumerState<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends ConsumerState<LandingPage> {
  static const _navHeight = 76.0;

  final _scroll = ScrollController();

  /// Scroll progress 0..1.
  ///
  /// Kept out of `setState` on purpose: the wheel smoother drives the offset
  /// every frame, and rebuilding the whole page (nav, footer, marketing
  /// sections) at 60fps is what turned scrolling into a slideshow. Only the
  /// stage and the story overlay listen to this.
  final _progress = ValueNotifier<double>(0);

  int _chapter = 0;
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _progress.dispose();
    super.dispose();
  }

  void _onScroll() {
    final size = MediaQuery.sizeOf(context);
    final h = size.height;
    final wide = size.width >= 1000;
    // The range matches the spacer exactly, so the story finishes on the frame
    // where the marketing sections reach the top of the viewport — no dead band
    // of empty black between the two.
    final range = wide ? _storyScreens * h : (h * 1.35);
    final p = (_scroll.offset / range).clamp(0.0, 1.0);
    _progress.value = p;

    // The last chapter lands at 0.52, comfortably before the story starts to
    // leave at 0.60, so it is read at full opacity rather than mid-fade.
    final chapter = p < 0.19 ? 0 : (p < 0.38 ? 1 : (p < 0.52 ? 2 : 3));
    final scrolled = _scroll.offset > 24;
    if (chapter != _chapter || scrolled != _scrolled) {
      setState(() {
        _chapter = chapter;
        _scrolled = scrolled;
      });
    }
  }


  /// Scroll position of each chapter, in progress space: chapter 4 sits at
  /// 0.52 (just before the story starts to leave at 0.60) rather than at the
  /// end of the spacer, which is where the marketing sections begin.
  static const _chapterProgress = [0.0, 0.22, 0.40, 0.52];

  /// Height of the scrollable story, in screens.
  static const _storyScreens = 2.4;

  void _goToChapter(int index) {
    final h = MediaQuery.sizeOf(context).height;
    final range = h * _storyScreens;
    _scroll.animateTo(
      range * _chapterProgress[index.clamp(0, 3)],
      duration: const Duration(milliseconds: 1000),
      curve: Motion.inOut,
    );
  }


  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    final w = MediaQuery.sizeOf(context).width;
    final wide = w >= 1000;

    final stageH = h * _storyScreens;

    return Scaffold(
      backgroundColor: AppColors.voidBlack,
      body: Stack(
        children: [
          // ---- ambient background -------------------------------------------
          const Positioned.fill(child: IgnorePointer(child: GradientBlobs(opacity: 0.10, blur: 120))),

          // ---- scrollable narrative -----------------------------------------
          SmoothWheelScroll(
            controller: _scroll,              child: ListView(
              controller: _scroll,
              physics: const ClampingScrollPhysics(),
              padding: EdgeInsets.zero,
              children: [
                if (wide)
                  // the stage occupies this spacer; nothing is painted inside it
                  SizedBox(height: stageH)
                else ...[
                  // Narrow layout: the story is the page, not an overlay, so the
                  // first screen carries the headline and the showroom below it.
                  const SizedBox(height: _navHeight + 22),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: LandingChapter(index: 0, width: w),
                  ),
                  const SizedBox(height: 24),
                  _MobileStage(progress: _progress),
                  const SizedBox(height: 30),
                ],
                // The marketing sections fade in exactly as the story fades
                // The marketing sections are never faded: fading them in while
                // the story faded out left a beat of near-black between the
                // two, and a ghost of the story headline over the incoming
                // section type. They simply scroll up under the story, and the
                // story is already gone by the time their headline arrives.
                ...const [
                  LandingFeatures(),
                  _Divider(),
                  LandingPlans(),
                  _Divider(),
                  LandingMetrics(),
                  LandingCta(),
                  LandingFooter(),
                ],
              ],
            ),
          ),

          // ---- the showroom -------------------------------------------------
          if (wide)
            Positioned(
              left: w * 0.415,
              right: 18,
              top: _navHeight + 14,
              height: h - _navHeight - 28,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _progress,
                  builder: (context, _) {
                    // Story clears from 60% to 84% of the scroll — before the
                    // marketing headline (which enters the frame at ~86%) is
                    // readable, so no ghost headline sits behind it.
                    final exit = ((_progress.value - 0.60) / 0.24).clamp(0.0, 1.0);
                    // Squared fade: the tail of the story has to be gone before
                    // the marketing sections are legible, not merely dimmed.
                    final fade = (1 - exit) * (1 - exit);
                    return Transform.translate(
                      offset: Offset(0, -exit * h * 1.25),
                      child: Opacity(
                        opacity: fade,
                        child: _StageFrame(progress: _progress),
                      ),
                    );
                  },
                ),
              ),
            ),

          // ---- story copy ----------------------------------------------------
          if (wide)
            Positioned(
              left: 40,
              top: _navHeight + 10,
              width: w * 0.38,
              bottom: 30,
              child: IgnorePointer(
                ignoring: false,
                child: AnimatedBuilder(
                  animation: _progress,
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 460),
                    switchInCurve: Motion.out,
                    switchOutCurve: Motion.inCurve,
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, 0.03), end: Offset.zero).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: LandingChapter(key: ValueKey(_chapter), index: _chapter, width: w),
                    ),
                  ),
                  builder: (context, child) {
                    final exit = ((_progress.value - 0.60) / 0.24).clamp(0.0, 1.0);
                    // Drift up while fading: a pure fade leaves the last
                    // chapter's headline sitting exactly where the marketing
                    // headline is about to arrive, which reads as a glitch.
                    return Transform.translate(
                      offset: Offset(0, -exit * h * 0.32),
                      child: Opacity(opacity: (1 - exit) * (1 - exit), child: child),
                    );
                  },
                ),
              ),
            ),

          // ---- nav ------------------------------------------------------------
          PositionedDirectional(
            top: 0,
            start: 0,
            end: 0,
            child: LandingNav(
              scrolled: _scrolled,
              onPricing: () => _scroll.animateTo(
                stageH + 420,
                duration: const Duration(milliseconds: 1100),
                curve: Motion.inOut,
              ),
            ),
          ),

          // ---- chapter rail ----------------------------------------------------
          if (wide)
            Positioned(
              right: 22,
              top: h * 0.44,
              child: AnimatedBuilder(
                animation: _progress,
                child: _ChapterRail(active: _chapter, onSelect: _goToChapter),
                builder: (context, child) {
                  // Matches the story copy's exit window so the rail clears with it.
                  final exit = ((_progress.value - 0.60) / 0.24).clamp(0.0, 1.0);
                  return Opacity(opacity: (1 - exit) * (1 - exit), child: child);
                },
              ),
            ),

          // ---- scroll hint ------------------------------------------------------
          if (wide)
            PositionedDirectional(
              start: 40,
              bottom: 18,
              child: IgnorePointer(
                child: ValueListenableBuilder<double>(
                  valueListenable: _progress,
                  builder: (context, p, child) => AnimatedOpacity(
                    duration: Motion.normal,
                    opacity: p < 0.04 ? 1 : 0,
                    child: child,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 26,
                        height: 1,
                        color: AppColors.textTertiary.withValues(alpha: 0.5),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'SCROLL TO DISASSEMBLE',
                        style: AppTextStyles.monoSmall.copyWith(fontSize: 8.5, letterSpacing: 1.6, color: AppColors.textTertiary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Chrome around the canvas: hairline frame, corner ticks and a live readout.
class _StageFrame extends StatelessWidget {
  const _StageFrame({required this.progress});

  final ValueListenable<double> progress;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: CarStage(progress: progress.value),
          ),
        ),
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(painter: _FramePainter()),
          ),
        ),
      ],
    );
  }
}

class _FramePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final tick = Paint()
      ..color = AppColors.aurum.withValues(alpha: 0.35)
      ..strokeWidth = 1;

    const len = 14.0;
    const pad = 10.0;
    void corner(Offset o, double dx, double dy) {
      canvas.drawLine(o, o.translate(dx * len, 0), tick);
      canvas.drawLine(o, o.translate(0, dy * len), tick);
    }

    corner(const Offset(pad, pad), 1, 1);
    corner(Offset(size.width - pad, pad), -1, 1);
    corner(Offset(pad, size.height - pad), 1, -1);
    corner(Offset(size.width - pad, size.height - pad), -1, -1);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ChapterRail extends StatelessWidget {
  const _ChapterRail({required this.active, required this.onSelect});

  final int active;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < chapterCount; i++)
          GestureDetector(
            onTap: () => onSelect(i),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                child: AnimatedContainer(
                  duration: Motion.normal,
                  width: 5,
                  height: i == active ? 18 : 5,
                  decoration: BoxDecoration(
                    color: i == active ? AppColors.aurum : AppColors.textDisabled,
                    borderRadius: BorderRadius.circular(3),
                    boxShadow: i == active
                        ? [BoxShadow(color: AppColors.aurum.withValues(alpha: 0.5), blurRadius: 8)]
                        : null,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MobileStage extends StatelessWidget {
  const _MobileStage({required this.progress});

  final ValueListenable<double> progress;

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: SizedBox(
        height: (h * 0.5).clamp(300.0, 620.0),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ValueListenableBuilder<double>(
            valueListenable: progress,
            builder: (context, p, _) => CarStage(progress: p),
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 34),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1240),
          child: Container(height: 1, color: AppColors.hairline),
        ),
      ),
    );
  }
}
