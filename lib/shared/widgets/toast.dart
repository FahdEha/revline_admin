import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart' hide Text;

import '../../core/animations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/i18n/i18n.dart';

/// Overlay-based, iOS-style notifications.
///
/// Each toast owns an [OverlayEntry] so it can float above dialogs and the
/// command palette. Entries re-stack from the bottom-right with a smooth
/// animated reflow whenever one leaves.
abstract final class Toast {
  static const double _baseRight = 26;
  static const double _baseBottom = 26;
  static const double _stackStep = 88; // card height + gap
  static const Duration _reflowDuration = Duration(milliseconds: 340);

  static final List<_ToastEntry> _entries = [];

  static void show(
      BuildContext context, {
        required String title,
        String? message,
        StatusTone tone = StatusTone.accent,
        IconData? icon,
        Duration duration = const Duration(seconds: 4),
      }) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;

    final data = _ToastEntry(
      title: title,
      message: message,
      tone: tone,
      icon: icon,
      duration: duration,
    );
    final entry = OverlayEntry(builder: (_) => _ToastLayer(data: data));
    data._overlayEntry = entry;
    _entries.add(data);
    overlay.insert(entry);
    _reflow();
  }

  static void _reflow() {
    for (final e in _entries) {
      e._overlayEntry?.markNeedsBuild();
    }
  }

  static void _remove(_ToastEntry e) {
    if (!_entries.remove(e)) return;
    e._overlayEntry?.remove();
    e._overlayEntry = null;
    _reflow();
  }
}

class _ToastEntry {
  _ToastEntry({
    required this.title,
    this.message,
    required this.tone,
    this.icon,
    required this.duration,
  });

  final String title;
  final String? message;
  final StatusTone tone;
  final IconData? icon;
  final Duration duration;
  OverlayEntry? _overlayEntry;
}

class _ToastLayer extends StatelessWidget {
  const _ToastLayer({required this.data});

  final _ToastEntry data;

  @override
  Widget build(BuildContext context) {
    final index = Toast._entries.indexOf(data);
    if (index == -1) return const SizedBox.shrink();

    return Stack(
      children: [
        AnimatedPositioned(
          duration: Toast._reflowDuration,
          curve: Curves.easeOutCubic,
          right: Toast._baseRight,
          bottom: Toast._baseBottom + index * Toast._stackStep,
          child: _ToastCard(
            data: data,
            onClose: () => Toast._remove(data),
          ),
        ),
      ],
    );
  }
}

class _ToastCard extends StatefulWidget {
  const _ToastCard({required this.data, required this.onClose});

  final _ToastEntry data;
  final VoidCallback onClose;

  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard> with TickerProviderStateMixin {
  late final AnimationController _enter;
  late final AnimationController _pulse;
  Timer? _timer;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _enter = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    )..forward();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    )..repeat(reverse: true);
    _timer = Timer(widget.data.duration, _dismiss);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _enter.dispose();
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _dismiss() async {
    if (_leaving) return;
    _leaving = true;
    _timer?.cancel();
    await _enter.reverse();
    if (mounted) widget.onClose();
  }

  void _pauseTimer() => _timer?.cancel();

  void _resumeTimer() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 1400), _dismiss);
  }

  @override
  Widget build(BuildContext context) {
    final tone = widget.data.tone.color;

    final slide = Tween<Offset>(
      begin: const Offset(0.35, 0.28),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _enter,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    ));

    final scale = Tween<double>(begin: 0.92, end: 1.0).animate(CurvedAnimation(
      parent: _enter,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    ));

    final fade = Tween<double>(begin: 0.0, end: 1.0).animate(CurvedAnimation(
      parent: _enter,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
      reverseCurve: Curves.easeInCubic,
    ));

    return SlideTransition(
      position: slide,
      child: FadeTransition(
        opacity: fade,
        child: ScaleTransition(
          scale: scale,
          alignment: Alignment.bottomRight,
          child: MouseRegion(
            onEnter: (_) => _pauseTimer(),
            onExit: (_) => _resumeTimer(),
            child: GestureDetector(
              onTap: _dismiss,
              behavior: HitTestBehavior.opaque,
              child: _buildCard(tone),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCard(Color tone) {
    return SizedBox(
      width: 360,
      child: AnimatedBuilder(
        animation: Listenable.merge([_enter, _pulse]),
        builder: (context, child) {
          final enter = _enter.value;
          final pulse = _pulse.value;
          final glow = (0.16 + pulse * 0.14) * enter;
          final blur = 22.0 + pulse * 10.0;

          return DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              boxShadow: [
                BoxShadow(
                  color: tone.withValues(alpha: glow),
                  blurRadius: blur,
                  spreadRadius: -3,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.42 * enter),
                  blurRadius: 26,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: child,
          );
        },
        child: _cardBody(tone),
      ),
    );
  }

  Widget _cardBody(Color tone) {
    return Material(
      type: MaterialType.transparency,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: 30,
            sigmaY: 30,
            tileMode: TileMode.mirror,
          ),
          child: Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xF21C1D23),
                  Color(0xF5101116),
                ],
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.08),
                width: 0.8,
              ),
            ),
            child: Stack(
              children: [
                // Top edge light highlight (iOS frosted feel)
                PositionedDirectional(
                  top: 0,
                  start: 22,
                  end: 22,
                  height: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.white.withValues(alpha: 0),
                          Colors.white.withValues(alpha: 0.22),
                          Colors.white.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
                // Content
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 13, 12, 13),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _IconBadge(
                        icon: widget.data.icon ?? Icons.check_rounded,
                        tone: tone,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.data.title,
                              style: AppTextStyles.bodyStrong.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                                letterSpacing: -0.1,
                                height: 1.2,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (widget.data.message != null) ...[
                              const SizedBox(height: 3),
                              Text(
                                widget.data.message!,
                                style: AppTextStyles.small.copyWith(
                                  fontSize: 11.5,
                                  color: Colors.white.withValues(alpha: 0.6),
                                  height: 1.35,
                                  letterSpacing: -0.05,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      _CloseButton(onTap: _dismiss),
                    ],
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

class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.tone});

  final IconData icon;
  final Color tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            tone.withValues(alpha: 0.3),
            tone.withValues(alpha: 0.12),
          ],
        ),
        border: Border.all(
          color: tone.withValues(alpha: 0.42),
          width: 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: tone.withValues(alpha: 0.35),
            blurRadius: 14,
            spreadRadius: -2,
          ),
        ],
      ),
      child: Icon(icon, size: 15, color: tone),
    );
  }
}

class _CloseButton extends StatefulWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  State<_CloseButton> createState() => _CloseButtonState();
}

class _CloseButtonState extends State<_CloseButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: _hover ? 0.14 : 0.06),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.close_rounded,
            size: 13,
            color: Colors.white.withValues(alpha: _hover ? 0.9 : 0.55),
          ),
        ),
      ),
    );
  }
}