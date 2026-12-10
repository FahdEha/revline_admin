// lib/features/live_status/live_status_page.dart

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/stage_push.dart';
import '../../data/models/finance_models.dart' show Perms;
import '../../providers/access_guard.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/premium_button.dart';
import '../../shared/widgets/toast.dart';
import '../invoices/job_invoice_flow.dart';
import '../../core/i18n/i18n.dart';

/* ========================================================================== */
/* Config                                                                     */
/* ========================================================================== */

/// Delivered jobs stay visible on the board for this long.
const _kDeliveredWindowMs = 24 * 60 * 60 * 1000;

const _kBurgundy = Color(0xFFA81C36);
const _kBezierEase = Cubic(0.16, 1, 0.3, 1);

/// Cards that already played their entrance animation (id:stageChangedAt).
/// Prevents the fade from replaying when a list item is rebuilt on scroll/filter.
final Set<String> _seenCards = <String>{};

/// Drawer content starts animating a little after the drawer begins to slide.
const int _kDrawerBaseMs = 110;
Duration _dd(int ms) => Duration(milliseconds: _kDrawerBaseMs + ms);

const _taskPresets = [
  'Oil & filter change',
  'Brake service',
  'Full diagnostics',
  'AC service',
  'Tire rotation',
  'Battery check',
  'Wash & detail',
];

class _Stage {
  const _Stage(this.key, this.title, this.subtitle, this.icon, this.color);

  final String key;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
}

const _stages = <_Stage>[
  _Stage('received', 'Received', 'New jobs in queue', CupertinoIcons.tray_arrow_down_fill, Color(0xFFE91E63)),
  _Stage('diagnosis', 'Diagnosis', 'Analyzing issues', CupertinoIcons.waveform_path_ecg, Color(0xFFEC407A)),
  _Stage('repairing', 'Repairing', 'In progress', CupertinoIcons.wrench_fill, Color(0xFFFF9800)),
  _Stage('washing', 'Washing', 'Cleaning vehicles', CupertinoIcons.drop_fill, Color(0xFF29B6F6)),
  _Stage('ready', 'Ready', 'Ready for pickup', CupertinoIcons.checkmark_seal_fill, Color(0xFF00E676)),
  _Stage('delivered', 'Delivered', 'Completed jobs', CupertinoIcons.flag_fill, Color(0xFF9E9E9E)),
];

_Stage _stageOf(String key) {
  for (final s in _stages) {
    if (s.key == key) return s;
  }
  return _stages.first;
}

String? _nextStageKey(String key) {
  final i = _stages.indexWhere((s) => s.key == key);
  if (i < 0 || i >= _stages.length - 1) return null;
  return _stages[i + 1].key;
}

/* ========================================================================== */
/* Helpers                                                                    */
/* ========================================================================== */

int _nowMs() => DateTime.now().millisecondsSinceEpoch;

String _two(int n) => n.toString().padLeft(2, '0');

String _hm(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

String _fmtMinutes(int m) {
  if (m < 1) return '<1m';
  if (m < 60) return '${m}m';
  final h = m ~/ 60;
  final r = m % 60;
  if (h < 24) return r == 0 ? '${h}h' : '${h}h ${r}m';
  final d = h ~/ 24;
  final hh = h % 24;
  return hh == 0 ? '${d}d' : '${d}d ${hh}h';
}

Color _elapsedColor(AppJobOrder j) {
  if (j.stage == 'delivered') return AppColors.textDisabled;
  final m = j.stageMinutes;
  if (m >= 240) return AppColors.crimson;
  if (m >= 120) return AppColors.amber;
  return AppColors.textTertiary;
}

String _priceText(double p) => p == p.roundToDouble() ? p.round().toString() : p.toString();

String _vehicleStatusFor(String stage, bool waiting) {
  if (stage == 'ready' || stage == 'delivered') return 'Ready';
  return waiting ? 'Awaiting Parts' : 'In Service';
}

DatabaseReference _jobRef(String mid, String id) =>
    FirebaseDatabase.instance.ref('$mid/jobOrders/$id');

/// Stack layout used by AnimatedSwitchers so children always fill the slot.
Widget _expandLayout(Widget? current, List<Widget> previous) {
  return Stack(
    fit: StackFit.expand,
    alignment: Alignment.center,
    children: <Widget>[...previous, if (current != null) current],
  );
}

Widget _scaleFadeTransition(Widget child, Animation<double> a) {
  return FadeTransition(
    opacity: a,
    child: ScaleTransition(
      scale: Tween<double>(begin: 0.85, end: 1.0).animate(a),
      child: child,
    ),
  );
}

/* ========================================================================== */
/* Navigation to Job Order Page (Smooth Transition)                           */
/* ========================================================================== */

void _openJobOrderPage(BuildContext context, {String? initialStage}) {
  context.push(
    '/app/job-orders',
    extra: <String, dynamic>{
      'openNew': true,
      if (initialStage != null) 'initialStage': initialStage,
      'transition': 'smooth_bezier',
    },
  );
}

/* ========================================================================== */
/* Actions                                                                    */
/* ========================================================================== */

Future<void> _syncVehicle(
  WidgetRef ref, {
  required String ownerId,
  required String vehicleId,
  required String status,
  bool closing = false,
}) async {
  if (ownerId.isEmpty || vehicleId.isEmpty) return;
  final list = ref.read(vehiclesProvider).asData?.value ?? <AppVehicle>[];
  final exists = list.any((v) => v.id == vehicleId && v.ownerId == ownerId);
  if (!exists) return;
  try {
    final data = <String, Object?>{
      'status': status,
      'updatedAt': ServerValue.timestamp,
    };
    if (closing) data['lastService'] = _nowMs();
    final ownerLinked = (ref.read(allCustomersProvider).asData?.value ?? const <AppCustomer>[])
        .any((c) => c.id == ownerId && c.linked);
    final isBranch = ref.read(activeBranchIdProvider) != null && !ownerLinked;
    final customerPath = isBranch
        ? '${ref.read(dataRootProvider)}/customers/$ownerId/vehicles/$vehicleId'
        : 'customers/$ownerId/vehicles/$vehicleId';
    await FirebaseDatabase.instance.ref(customerPath).update(data);
  } catch (_) {}
}

Future<bool> _moveJob(BuildContext context, WidgetRef ref, AppJobOrder job, String to) async {
  if (job.stage == to) return false;
  final mid = ref.read(dataRootProvider);
  if (mid.isEmpty) {
    Toast.show(context, title: 'Authentication Error', message: 'No active merchant session found.');
    return false;
  }

  final closing = to == 'delivered';
  if (closing) {
    await showDeliveryWizard(context, job);
    return false;
  }

  // M-02: Canlı pano da İş Emirleri sayfasıyla aynı personel yetkisini ister (eskiden doğrudan
  // yazıyordu; "aşama güncelleme" yetkisi olmayan personel işleri taşıyabiliyordu).
  if (!AccessGuard.can(Perms.liveUpdate) && !AccessGuard.can(Perms.jobsStages)) {
    Toast.show(context, title: 'Access restricted', message: 'You do not have permission to perform this action.', tone: StatusTone.danger);
    return false;
  }

  // Container'ı await'lerden ÖNCE al: kart/çekmece await sırasında dispose olsa bile
  // (context.mounted == false) müşteri bildirimi yine gider.
  final pushContainer = StagePush.containerOf(context);

  final now = _nowMs();
  final jr = _jobRef(mid, job.id);
  final evKey = jr.child('history').push().key;

  try {
    final data = <String, Object?>{
      'stage': to,
      'stageChangedAt': now,
      'updatedAt': now,
      'closedAt': closing ? now : null,
      if (evKey != null) 'history/$evKey': {'stage': to, 'at': now},
    };
    await jr.update(data);

    // Aşama yazıldı → müşteriye bildirim (uygulama içi + push). Araç senkronu
    // hata verse bile bildirim kaybolmasın diye hemen burada tetiklenir.
    if (!closing) {
      unawaited(StagePush.notify(pushContainer, job, to));
    }

    await _syncVehicle(
      ref,
      ownerId: job.ownerId,
      vehicleId: job.vehicleId,
      status: _vehicleStatusFor(to, job.waitingParts),
      closing: closing,
    );

    if (context.mounted) {
      Toast.show(
        context,
        title: 'Moved to ${_stageOf(to).title}',
        message: '${job.plate.isEmpty ? job.vehicleLabel : job.plate} · stage updated for the whole team.',
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      Toast.show(context, title: 'Move failed', message: e.toString());
    }
    return false;
  }
}

bool _canEditJobs(BuildContext context) {
  // M-02: öncelik / parça bekleme de İş Emirleri sayfasıyla aynı yetkiyi ister.
  if (AccessGuard.can(Perms.liveUpdate) || AccessGuard.can(Perms.jobsEdit)) return true;
  Toast.show(context, title: 'Access restricted', message: 'You do not have permission to perform this action.', tone: StatusTone.danger);
  return false;
}

Future<void> _setPriority(BuildContext context, WidgetRef ref, AppJobOrder j, bool v) async {
  if (!_canEditJobs(context)) return;
  final mid = ref.read(dataRootProvider);
  if (mid.isEmpty) return;
  await _jobRef(mid, j.id).update({'priority': v, 'updatedAt': _nowMs()});
}

Future<void> _setWaiting(BuildContext context, WidgetRef ref, AppJobOrder j, bool v) async {
  if (!_canEditJobs(context)) return;
  final mid = ref.read(dataRootProvider);
  if (mid.isEmpty) return;
  await _jobRef(mid, j.id).update({'waitingParts': v, 'updatedAt': _nowMs()});
  await _syncVehicle(
    ref,
    ownerId: j.ownerId,
    vehicleId: j.vehicleId,
    status: _vehicleStatusFor(j.stage, v),
  );
}

Future<void> _toggleTask(WidgetRef ref, AppJobOrder j, AppJobTask t) async {
  if (!AccessGuard.can(Perms.liveUpdate) && !AccessGuard.can(Perms.jobsEdit)) return; // M-02
  final mid = ref.read(dataRootProvider);
  if (mid.isEmpty) return;
  await _jobRef(mid, j.id).child('tasks/${t.id}').update({'done': !t.done});
}

Future<void> _addTask(WidgetRef ref, AppJobOrder j, String title) async {
  if (!AccessGuard.can(Perms.liveUpdate) && !AccessGuard.can(Perms.jobsEdit)) return; // M-02
  final mid = ref.read(dataRootProvider);
  final text = title.trim();
  if (mid.isEmpty || text.isEmpty) return;
  final tasksRef = _jobRef(mid, j.id).child('tasks');
  final key = tasksRef.push().key;
  if (key == null) return;
  await tasksRef.child(key).set({'title': text, 'done': false, 'order': _nowMs()});
}

Future<void> _removeTask(WidgetRef ref, AppJobOrder j, AppJobTask t) async {
  if (!AccessGuard.can(Perms.liveUpdate) && !AccessGuard.can(Perms.jobsEdit)) return; // M-02
  final mid = ref.read(dataRootProvider);
  if (mid.isEmpty) return;
  await _jobRef(mid, j.id).child('tasks/${t.id}').remove();
}

Future<bool> _deleteJob(BuildContext context, WidgetRef ref, AppJobOrder job) async {
  final ok = await _confirmDialog(
    context,
    title: 'Delete this job card?',
    message:
        '${job.plate.isEmpty ? job.vehicleLabel : job.plate} will be removed from the board permanently. This action cannot be undone.',
    confirmLabel: 'Delete job',
    icon: CupertinoIcons.trash_fill,
    danger: true,
  );
  if (!ok) return false;

  final mid = ref.read(dataRootProvider);
  if (mid.isEmpty) return false;

  try {
    // M-02 / M-05: İş Emirleri sayfasıyla aynı silme (yetki + fatura kontrolü + stok iadesi +
    // randevu bağının temizlenmesi).
    await ref.read(jobOrderActionsProvider).delete(job.id);
    if (job.stage != 'delivered') {
      await _syncVehicle(ref, ownerId: job.ownerId, vehicleId: job.vehicleId, status: 'Ready');
    }
    if (context.mounted) {
      Toast.show(
        context,
        title: 'Job deleted',
        message: '${job.code.isEmpty ? 'The job card' : job.code} was removed.',
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      Toast.show(context, title: 'Delete failed', message: e.toString());
    }
    return false;
  }
}

Future<bool> _confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required IconData icon,
  bool danger = false,
}) async {
  final color = danger ? AppColors.crimson : AppColors.aurum;
  final res = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.6),
    transitionDuration: const Duration(milliseconds: 380),
    pageBuilder: (ctx, _, __) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: Container(
        width: 440,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xFF0F141C),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.hairlineStrong),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 30,
              spreadRadius: 4,
            ),
          ],
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                  border: Border.all(color: color.withValues(alpha: 0.3)),
                ),
                child: Icon(icon, size: 18, color: color),
              ),
              const SizedBox(height: 18),
              Text(
                title,
                style: GoogleFonts.outfit(
                  color: AppColors.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                style: GoogleFonts.inter(
                  color: AppColors.textSecondary,
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  PremiumButton(
                    label: 'Cancel',
                    kind: ButtonKind.ghost,
                    dense: true,
                    onTap: () => Navigator.of(ctx).pop(false),
                  ),
                  const SizedBox(width: 10),
                  PremiumButton(
                    label: confirmLabel,
                    dense: true,
                    icon: icon,
                    onTap: () => Navigator.of(ctx).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, animation, secondary, child) {
      final reversing = animation.status == AnimationStatus.reverse;
      final t = reversing
          ? Curves.easeInOutCubic.transform(animation.value)
          : _kBezierEase.transform(animation.value);
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6 * t, sigmaY: 6 * t),
        child: Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - t) * 14),
            child: Transform.scale(scale: 0.94 + 0.06 * t, child: child),
          ),
        ),
      );
    },
  );
  return res == true;
}

/* ========================================================================== */
/* Smooth Animations & Blur Surfaces                                          */
/* ========================================================================== */

class _FadeSlide extends StatefulWidget {
  const _FadeSlide({
    required this.child,
    this.delay = Duration.zero,
    this.dy = 14,
    this.dx = 0,
    this.duration = const Duration(milliseconds: 520),
    this.enabled = true,
  });

  final Widget child;
  final Duration delay;
  final double dy;
  final double dx;
  final Duration duration;
  final bool enabled;

  @override
  State<_FadeSlide> createState() => _FadeSlideState();
}

class _FadeSlideState extends State<_FadeSlide> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: widget.enabled ? 0.0 : 1.0,
  );
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: _kBezierEase);
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) return;
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      builder: (context, child) {
        final v = _a.value;
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset((1 - v) * widget.dx, (1 - v) * widget.dy),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// Scale + fade in once, when first inserted into the tree.
class _PopIn extends StatelessWidget {
  const _PopIn({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 420),
      curve: _kBezierEase,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.scale(scale: 0.8 + 0.2 * t, child: child),
      ),
      child: child,
    );
  }
}

/// Press / hover visual feedback only (does not handle taps itself).
class _PressScale extends StatefulWidget {
  const _PressScale({
    required this.child,
    this.pressedScale = 0.97,
    this.hoverScale = 1.0,
  });

  final Widget child;
  final double pressedScale;
  final double hoverScale;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final scale = _down ? widget.pressedScale : (_hover ? widget.hoverScale : 1.0);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => setState(() => _down = true),
        onPointerUp: (_) => setState(() => _down = false),
        onPointerCancel: (_) => setState(() => _down = false),
        child: AnimatedScale(
          scale: scale,
          duration: Duration(milliseconds: _down ? 110 : 260),
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}

class _Tappable extends StatelessWidget {
  const _Tappable({
    required this.child,
    required this.onTap,
    this.pressedScale = 0.96,
    this.hoverScale = 1.0,
  });

  final Widget child;
  final VoidCallback onTap;
  final double pressedScale;
  final double hoverScale;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: _PressScale(
          pressedScale: pressedScale,
          hoverScale: hoverScale,
          child: child,
        ),
      ),
    );
  }
}

class _AnimatedPercent extends StatelessWidget {
  const _AnimatedPercent({required this.value, required this.style});

  final double value;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 680),
      curve: _kBezierEase,
      builder: (context, v, _) => Text('${(v * 100).round()}%', style: style),
    );
  }
}

class _PulsingRedDot extends StatefulWidget {
  const _PulsingRedDot({this.size = 7});

  final double size;

  @override
  State<_PulsingRedDot> createState() => _PulsingRedDotState();
}

class _PulsingRedDotState extends State<_PulsingRedDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1450),
  )..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const red = Color(0xFFFF2A55);
    final s = widget.size;
    return SizedBox(
      width: s * 2.5,
      height: s * 2.5,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: s + (s * 1.4) * t,
                height: s + (s * 1.4) * t,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: red.withValues(alpha: 0.45 * (1 - t)),
                ),
              ),
              Container(
                width: s,
                height: s,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: red,
                  boxShadow: [
                    BoxShadow(
                      color: red.withValues(alpha: 0.75),
                      blurRadius: 6,
                      spreadRadius: 1,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SmoothBlurBox extends StatelessWidget {
  const _SmoothBlurBox({
    required this.child,
    this.padding = const EdgeInsets.all(10),
    this.borderRadius = 14,
    this.color,
    this.borderColor,
    this.shadows,
    this.sigma = 12,
    this.duration = const Duration(milliseconds: 260),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Color? color;
  final Color? borderColor;
  final List<BoxShadow>? shadows;
  final double sigma;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: duration,
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: AnimatedContainer(
            duration: duration,
            curve: Curves.easeOutCubic,
            padding: padding,
            decoration: BoxDecoration(
              color: color ?? Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(borderRadius),
              border: borderColor != null
                  ? Border.all(color: borderColor!, width: 0.8)
                  : null,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _AnimatedProgressBar extends StatelessWidget {
  const _AnimatedProgressBar({
    required this.value,
    required this.color,
    this.height = 4,
  });

  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: Container(
        height: height,
        color: Colors.white.withValues(alpha: 0.08),
        alignment: AlignmentDirectional.centerStart,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 680),
          curve: _kBezierEase,
          builder: (context, v, _) => FractionallySizedBox(
            widthFactor: v.clamp(0.0, 1.0),
            child: Container(
              height: height,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(height),
                gradient: LinearGradient(
                  colors: [color.withValues(alpha: 0.65), color],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PlateChip extends StatelessWidget {
  const _PlateChip({required this.plate, this.large = false});

  final String plate;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 14 : 9, vertical: large ? 8 : 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0D12),
        borderRadius: BorderRadius.circular(large ? 9 : 6),
        border: Border.all(color: AppColors.hairlineStrong, width: large ? 1.4 : 1),
      ),
      child: Text(
        plate.isEmpty ? 'NO PLATE' : plate,
        style: GoogleFonts.jetBrainsMono(
          color: plate.isEmpty ? AppColors.textDisabled : AppColors.textPrimary,
          fontSize: large ? 13 : 10,
          fontWeight: FontWeight.w600,
          letterSpacing: large ? 1.6 : 0.8,
        ),
      ),
    );
  }
}

class _MiniBadge extends StatelessWidget {
  const _MiniBadge({super.key, required this.label, required this.color, this.icon});

  final String label;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 9, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: GoogleFonts.jetBrainsMono(
              color: color,
              fontSize: 8,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _IconBtn extends StatelessWidget {
  const _IconBtn({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.color,
    this.size = 28,
  });

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final btn = _PressScale(
      pressedScale: 0.88,
      hoverScale: 1.06,
      child: Material(
        color: Colors.white.withValues(alpha: 0.06),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          hoverColor: Colors.white.withValues(alpha: 0.12),
          onTap: onTap,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(icon, size: size * 0.5, color: color ?? AppColors.textSecondary),
          ),
        ),
      ),
    );
    if (tooltip == null || tooltip!.isEmpty) return btn;
    return Tooltip(message: tr(tooltip!), child: btn);
  }
}

class _ToggleChip extends StatelessWidget {
  const _ToggleChip({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.color = AppColors.aurum,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return _PressScale(
      pressedScale: 0.95,
      hoverScale: 1.02,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.white.withValues(alpha: 0.04),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 280),
            curve: _kBezierEase,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: selected ? color.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: selected ? color.withValues(alpha: 0.55) : AppColors.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: selected ? color : AppColors.textTertiary),
                  duration: const Duration(milliseconds: 260),
                  builder: (context, c, _) => Icon(icon, size: 13, color: c),
                ),
                const SizedBox(width: 7),
                AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 260),
                  curve: _kBezierEase,
                  style: GoogleFonts.inter(
                    color: selected ? AppColors.textPrimary : AppColors.textTertiary,
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                  child: Text(label),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StageChip extends StatelessWidget {
  const _StageChip({required this.stage, required this.selected, required this.onTap});

  final _Stage stage;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _ToggleChip(
      label: stage.title,
      icon: stage.icon,
      selected: selected,
      color: stage.color,
      onTap: onTap,
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: GoogleFonts.jetBrainsMono(
        color: AppColors.textTertiary,
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.8,
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.hint,
    required this.icon,
    this.controller,
    this.keyboardType = TextInputType.text,
    this.formatters,
    this.maxLines = 1,
    this.minLines,
    this.onChanged,
    this.onSubmitted,
    this.capitalize = false,
  });

  final String hint;
  final IconData icon;
  final TextEditingController? controller;
  final TextInputType keyboardType;
  final List<TextInputFormatter>? formatters;
  final int maxLines;
  final int? minLines;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool capitalize;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
      ),
      child: TextField(
        controller: controller,
        keyboardType: maxLines > 1 ? TextInputType.multiline : keyboardType,
        inputFormatters: formatters,
        maxLines: maxLines,
        minLines: minLines,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textCapitalization: capitalize ? TextCapitalization.words : TextCapitalization.none,
        style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 13),
        decoration: InputDecoration(
          prefixIcon: Icon(icon, size: 16, color: AppColors.textTertiary),
          hintText: tr(hint),
          hintStyle: GoogleFonts.inter(color: AppColors.textDisabled, fontSize: 12.5),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.count});

  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: GoogleFonts.outfit(
            color: AppColors.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(20),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              transitionBuilder: _scaleFadeTransition,
              child: Text(
                '$count',
                key: ValueKey<int>(count!),
                style: GoogleFonts.jetBrainsMono(
                  color: AppColors.textSecondary,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(width: 12),
        const Expanded(child: Divider(height: 1, color: AppColors.hairline)),
      ],
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.015),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        children: [
          Icon(icon, size: 22, color: AppColors.textDisabled),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(color: AppColors.textTertiary, fontSize: 12, height: 1.5),
          ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
    required this.color,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 320),
      curve: _kBezierEase,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: value ? color.withValues(alpha: 0.07) : Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: value ? color.withValues(alpha: 0.35) : AppColors.hairline),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 15, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.outfit(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(color: AppColors.textTertiary, fontSize: 11),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            thumbColor: const WidgetStatePropertyAll(Colors.white),
            trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
            trackColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? color
                  : Colors.white.withValues(alpha: 0.14),
            ),
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Top Action Buttons (Vehicles Blurred Strokeless & Shaped New Job Order)    */
/* ========================================================================== */

class _BlurredVehiclesBtn extends StatelessWidget {
  const _BlurredVehiclesBtn({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Tappable(
      onTap: onTap,
      pressedScale: 0.94,
      hoverScale: 1.04,
      child: _SmoothBlurBox(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        borderRadius: 12,
        sigma: 12,
        color: Colors.black.withValues(alpha: 0.35),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.car_detailed, size: 13, color: Colors.white70),
            const SizedBox(width: 6),
            Text(
              'Vehicles',
              style: GoogleFonts.inter(
                color: Colors.white.withValues(alpha: 0.9),
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShapedNewJobOrderBtn extends StatelessWidget {
  const _ShapedNewJobOrderBtn({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Tappable(
      onTap: onTap,
      pressedScale: 0.94,
      hoverScale: 1.05,
      child: ClipRRect(
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(14),
          topRight: Radius.circular(6),
          bottomLeft: Radius.circular(6),
          bottomRight: Radius.circular(14),
        ),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  _kBurgundy.withValues(alpha: 0.72),
                  const Color(0xFF630A1D).withValues(alpha: 0.65),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: _kBurgundy.withValues(alpha: 0.32),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 17,
                  height: 17,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(CupertinoIcons.add, size: 11, color: Colors.white),
                ),
                const SizedBox(width: 7),
                Text(
                  'New job order',
                  style: GoogleFonts.inter(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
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

/* ========================================================================== */
/* KPI Strip (Large, Side-by-Side, Strokeless, Smooth Blur)                  */
/* ========================================================================== */

String _fmtInt(double v) => v.round().toString();

class _KpiStrip extends StatelessWidget {
  const _KpiStrip({
    required this.active,
    required this.priority,
    required this.ready,
    required this.completedToday,
    required this.revenue,
  });

  final int active;
  final int priority;
  final int ready;
  final int completedToday;
  final double revenue;

  @override
  Widget build(BuildContext context) {
    final tiles = <Widget>[
      _KpiTile(
        width: 215,
        icon: CupertinoIcons.waveform_path_ecg,
        label: 'Active Jobs',
        number: active.toDouble(),
        format: _fmtInt,
        color: const Color(0xFFE91E63),
      ),
      _KpiTile(
        width: 215,
        icon: CupertinoIcons.time_solid,
        label: 'Priority',
        number: priority.toDouble(),
        format: _fmtInt,
        color: const Color(0xFFFF9800),
      ),
      _KpiTile(
        width: 215,
        icon: CupertinoIcons.checkmark_alt_circle,
        label: 'Ready for Pickup',
        number: ready.toDouble(),
        format: _fmtInt,
        color: const Color(0xFF00E676),
      ),
      _KpiTile(
        width: 215,
        icon: CupertinoIcons.car_detailed,
        label: 'Delivered Today',
        number: completedToday.toDouble(),
        format: _fmtInt,
        color: const Color(0xFF7C4DFF),
      ),
      _KpiTile(
        width: 255,
        icon: CupertinoIcons.creditcard_fill,
        label: 'Revenue in Flow',
        number: revenue,
        format: (v) => Fmt.egp(v),
        color: _kBurgundy,
      ),
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const SizedBox(width: 10),
            _FadeSlide(
              delay: Duration(milliseconds: 90 + i * 70),
              dx: 22,
              dy: 0,
              duration: const Duration(milliseconds: 620),
              child: tiles[i],
            ),
          ],
        ],
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.width,
    required this.icon,
    required this.label,
    required this.number,
    required this.format,
    required this.color,
  });

  final double width;
  final IconData icon;
  final String label;
  final double number;
  final String Function(double) format;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return _SmoothBlurBox(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      borderRadius: 14,
      sigma: 12,
      color: Colors.black.withValues(alpha: 0.35),
      child: SizedBox(
        width: width - 30,
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 16, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      color: Colors.white54,
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 3),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: number),
                    duration: const Duration(milliseconds: 900),
                    curve: _kBezierEase,
                    builder: (context, v, _) => Text(
                      format(v),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        color: Colors.white,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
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
}

/* ========================================================================== */
/* Main Page                                                                  */
/* ========================================================================== */

class LiveStatusPage extends ConsumerStatefulWidget {
  const LiveStatusPage({super.key});

  @override
  ConsumerState<LiveStatusPage> createState() => _LiveStatusPageState();
}

class _LiveStatusPageState extends ConsumerState<LiveStatusPage> {
  String _query = '';
  bool _priorityOnly = false;
  bool _showDelivered = true;
  final ScrollController _hScroll = ScrollController();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() {
      if (mounted) setState(() {});
    });
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _hScroll.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final jobsAsync = ref.watch(liveJobsProvider);
    final all = jobsAsync.asData?.value ?? <AppJobOrder>[];

    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final dayStart = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;

    final active = all.where((j) => j.stage != 'delivered').toList();
    final priorityCount = active.where((j) => j.priority).length;
    final readyCount = active.where((j) => j.stage == 'ready').length;
    final completedToday = all.where((j) => j.stage == 'delivered' && j.closedAt >= dayStart).length;
    final revenue = active.fold<double>(0.0, (a, j) => a + j.price);

    final q = _query.trim().toLowerCase();
    bool matches(AppJobOrder j) {
      if (_priorityOnly && !j.priority) return false;
      if (q.isEmpty) return true;
      return j.plate.toLowerCase().contains(q) ||
          j.vehicleLabel.toLowerCase().contains(q) ||
          j.customerName.toLowerCase().contains(q) ||
          j.technician.toLowerCase().contains(q) ||
          j.code.toLowerCase().contains(q);
    }

    bool inWindow(AppJobOrder j) {
      if (j.stage != 'delivered') return true;
      final ref0 = j.closedAt > 0 ? j.closedAt : j.createdAt;
      return nowMs - ref0 <= _kDeliveredWindowMs;
    }

    final visible = all.where((j) => inWindow(j) && matches(j)).toList();
    final stages = _stages.where((s) => _showDelivered || s.key != 'delivered').toList();

    List<AppJobOrder> jobsFor(String key) {
      final l = visible.where((j) => j.stage == key).toList();
      if (key == 'delivered') {
        l.sort((a, b) => b.closedAt.compareTo(a.closedAt));
      } else {
        l.sort((a, b) {
          if (a.priority != b.priority) return a.priority ? -1 : 1;
          return a.stageChangedAt.compareTo(b.stageChangedAt);
        });
      }
      return l;
    }

    final searchFocused = _searchFocus.hasFocus;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(
            child: RtlMirror(child: Image.asset(
              'assets/images/admin_bg.png',
              fit: BoxFit.cover,
              frameBuilder: (ctx, child, frame, wasSync) {
                if (wasSync) return child;
                return AnimatedOpacity(
                  opacity: frame == null ? 0 : 1,
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOut,
                  child: child,
                );
              },
              errorBuilder: (_, __, ___) => Container(
                decoration: const BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment(0.8, -0.6),
                    radius: 1.2,
                    colors: [Color(0xFF4A001E), Color(0xFF08080A)],
                  ),
                ),
              ),
            )),
          ),
          SafeArea(
            child: _FadeSlide(
              dy: 10,
              duration: const Duration(milliseconds: 560),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Header
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _FadeSlide(
                                dx: -14,
                                dy: 0,
                                delay: const Duration(milliseconds: 40),
                                child: _SmoothBlurBox(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  borderRadius: 20,
                                  sigma: 12,
                                  color: Colors.black.withValues(alpha: 0.35),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const _PulsingRedDot(size: 6),
                                      const SizedBox(width: 4),
                                      Text(
                                        'Live • Operations',
                                        style: GoogleFonts.inter(
                                          color: Colors.white.withValues(alpha: 0.88),
                                          fontSize: 10,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 5),
                              _FadeSlide(
                                dx: -18,
                                dy: 0,
                                delay: const Duration(milliseconds: 90),
                                child: RichText(
                                  text: TextSpan(
                                    style: GoogleFonts.inter(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.6,
                                    ),
                                    children: const [
                                      TextSpan(
                                        text: 'Live ',
                                        style: TextStyle(color: Colors.white),
                                      ),
                                      TextSpan(
                                        text: 'status',
                                        style: TextStyle(color: _kBurgundy),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              _FadeSlide(
                                dx: -18,
                                dy: 0,
                                delay: const Duration(milliseconds: 140),
                                child: Text(
                                  'Track your workshop operations in real-time',
                                  style: GoogleFonts.inter(
                                    color: Colors.white54,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        _FadeSlide(
                          dx: 18,
                          dy: 0,
                          delay: const Duration(milliseconds: 120),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _BlurredVehiclesBtn(
                                onTap: () => context.go('/app/vehicles'),
                              ),
                              const SizedBox(width: 8),
                              _ShapedNewJobOrderBtn(
                                onTap: () => _openJobOrderPage(context),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 11),

                    // 2. KPI Cards Strip
                    _FadeSlide(
                      delay: const Duration(milliseconds: 60),
                      dy: 12,
                      duration: const Duration(milliseconds: 560),
                      child: _KpiStrip(
                        active: active.length,
                        priority: priorityCount,
                        ready: readyCount,
                        completedToday: completedToday,
                        revenue: revenue,
                      ),
                    ),
                    const SizedBox(height: 11),

                    // 3. Search Bar + Filter Pill + Right-aligned Drag Pill
                    _FadeSlide(
                      delay: const Duration(milliseconds: 110),
                      dy: 12,
                      duration: const Duration(milliseconds: 520),
                      child: Row(
                        children: [
                          _SmoothBlurBox(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                            borderRadius: 14,
                            sigma: 12,
                            color: Colors.black.withValues(alpha: searchFocused ? 0.48 : 0.35),
                            borderColor: searchFocused
                                ? _kBurgundy.withValues(alpha: 0.75)
                                : Colors.transparent,
                            shadows: searchFocused
                                ? [
                                    BoxShadow(
                                      color: _kBurgundy.withValues(alpha: 0.22),
                                      blurRadius: 16,
                                      spreadRadius: 0.5,
                                    ),
                                  ]
                                : const [],
                            child: SizedBox(
                              width: 310,
                              height: 34,
                              child: Row(
                                children: [
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 220),
                                    child: Icon(
                                      CupertinoIcons.search,
                                      key: ValueKey<bool>(searchFocused),
                                      size: 14,
                                      color: searchFocused ? Colors.white70 : Colors.white38,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      controller: _searchCtrl,
                                      focusNode: _searchFocus,
                                      onChanged: (v) => setState(() => _query = v),
                                      style: GoogleFonts.inter(color: Colors.white, fontSize: 11),
                                      decoration: InputDecoration(
                                        hintText: tr('Plate, vehicle, customer or technician...'),
                                        hintStyle: GoogleFonts.inter(
                                          color: Colors.white38,
                                          fontSize: 10.5,
                                        ),
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        disabledBorder: InputBorder.none,
                                        isDense: true,
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                    ),
                                  ),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 220),
                                    transitionBuilder: _scaleFadeTransition,
                                    child: _query.isNotEmpty
                                        ? GestureDetector(
                                            key: const ValueKey('clear'),
                                            onTap: () {
                                              _searchCtrl.clear();
                                              setState(() => _query = '');
                                            },
                                            child: const Icon(
                                              CupertinoIcons.xmark_circle_fill,
                                              size: 13,
                                              color: Colors.white38,
                                            ),
                                          )
                                        : const SizedBox.shrink(key: ValueKey('noclear')),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          _SmoothBlurBox(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                            borderRadius: 14,
                            sigma: 12,
                            color: Colors.black.withValues(alpha: 0.35),
                            child: SizedBox(
                              height: 28,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _PillSegmentBtn(
                                    label: 'All',
                                    active: !_priorityOnly,
                                    activeColor: _kBurgundy,
                                    onTap: () => setState(() => _priorityOnly = false),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 15,
                                    margin: const EdgeInsets.symmetric(horizontal: 4),
                                    color: Colors.white.withValues(alpha: 0.18),
                                  ),
                                  _PillSegmentBtn(
                                    label: 'Priority only',
                                    icon: CupertinoIcons.bolt_fill,
                                    active: _priorityOnly,
                                    activeColor: const Color(0xFFFF5252),
                                    onTap: () => setState(() => _priorityOnly = !_priorityOnly),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 15,
                                    margin: const EdgeInsets.symmetric(horizontal: 4),
                                    color: Colors.white.withValues(alpha: 0.18),
                                  ),
                                  _PillSegmentBtn(
                                    label: 'Show delivered',
                                    icon: _showDelivered
                                        ? CupertinoIcons.checkmark_alt
                                        : CupertinoIcons.eye_slash,
                                    active: _showDelivered,
                                    activeColor: Colors.white.withValues(alpha: 0.16),
                                    onTap: () => setState(() => _showDelivered = !_showDelivered),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const Spacer(),
                          _SmoothBlurBox(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                            borderRadius: 14,
                            sigma: 12,
                            color: _kBurgundy.withValues(alpha: 0.22),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  CupertinoIcons.rectangle_grid_1x2_fill,
                                  size: 11,
                                  color: Color(0xFFFF6B88),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'Drag a card to move it →',
                                  style: GoogleFonts.inter(
                                    color: const Color(0xFFFF8CA3),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 11),

                    // 4. Kanban Columns Board
                    Expanded(
                      child: _FadeSlide(
                        delay: const Duration(milliseconds: 160),
                        dy: 14,
                        duration: const Duration(milliseconds: 620),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 420),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: _expandLayout,
                          child: jobsAsync.isLoading && all.isEmpty
                              ? const Center(
                                  key: ValueKey('loading'),
                                  child: CircularProgressIndicator(color: _kBurgundy),
                                )
                              : KeyedSubtree(
                                  key: const ValueKey('board'),
                                  child: LayoutBuilder(
                                    builder: (context, c) {
                                      const gap = 10.0;
                                      final n = stages.length;
                                      final targetW =
                                          math.max(225.0, (c.maxWidth - gap * (n - 1)) / n);
                                      return TweenAnimationBuilder<double>(
                                        tween: Tween<double>(end: targetW),
                                        duration: const Duration(milliseconds: 420),
                                        curve: _kBezierEase,
                                        builder: (context, colW, _) {
                                          final totalW = colW * n + gap * (n - 1);
                                          return Scrollbar(
                                            controller: _hScroll,
                                            child: SingleChildScrollView(
                                              controller: _hScroll,
                                              scrollDirection: Axis.horizontal,
                                              physics: const BouncingScrollPhysics(),
                                              child: SizedBox(
                                                width: totalW,
                                                height: c.maxHeight,
                                                child: Row(
                                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                                  children: [
                                                    for (var i = 0; i < n; i++) ...[
                                                      SizedBox(
                                                        key: ValueKey('col-${stages[i].key}'),
                                                        width: colW,
                                                        child: _FadeSlide(
                                                          delay: Duration(milliseconds: 80 + i * 70),
                                                          dx: 26,
                                                          dy: 0,
                                                          duration: const Duration(milliseconds: 640),
                                                          child: _StageColumn(
                                                            stage: stages[i],
                                                            jobs: jobsFor(stages[i].key),
                                                          ),
                                                        ),
                                                      ),
                                                      if (i != n - 1)
                                                        SizedBox(
                                                          key: ValueKey('gap-$i'),
                                                          width: gap,
                                                        ),
                                                    ],
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      );
                                    },
                                  ),
                                ),
                        ),
                      ),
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

class _PillSegmentBtn extends StatelessWidget {
  const _PillSegmentBtn({
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return _Tappable(
      onTap: onTap,
      pressedScale: 0.94,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: _kBezierEase,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                transitionBuilder: _scaleFadeTransition,
                child: Icon(
                  icon,
                  key: ValueKey<String>('${icon!.codePoint}-$active'),
                  size: 10,
                  color: active ? Colors.white : Colors.white54,
                ),
              ),
              const SizedBox(width: 4),
            ],
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 240),
              curve: _kBezierEase,
              style: GoogleFonts.inter(
                color: active ? Colors.white : Colors.white60,
                fontSize: 10,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
              ),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Stage Kanban Column (Strokeless Smooth Blur + Working Add Button)           */
/* ========================================================================== */

class _StageColumn extends ConsumerStatefulWidget {
  const _StageColumn({required this.stage, required this.jobs});

  final _Stage stage;
  final List<AppJobOrder> jobs;

  @override
  ConsumerState<_StageColumn> createState() => _StageColumnState();
}

class _StageColumnState extends ConsumerState<_StageColumn> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final stage = widget.stage;
    final jobs = widget.jobs;

    return DragTarget<AppJobOrder>(
      onWillAcceptWithDetails: (d) => d.data.stage != stage.key,
      onAcceptWithDetails: (d) {
        if (_hover) setState(() => _hover = false);
        _moveJob(context, ref, d.data, stage.key);
      },
      onMove: (_) {
        if (!_hover) setState(() => _hover = true);
      },
      onLeave: (_) {
        if (_hover) setState(() => _hover = false);
      },
      builder: (context, candidate, rejected) {
        final hot = _hover && candidate.isNotEmpty;
        return AnimatedScale(
          scale: hot ? 1.012 : 1.0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          child: _SmoothBlurBox(
            padding: const EdgeInsets.all(10),
            borderRadius: 16,
            sigma: 12,
            color: hot
                ? stage.color.withValues(alpha: 0.16)
                : Colors.black.withValues(alpha: 0.28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 25,
                      height: 25,
                      decoration: BoxDecoration(
                        color: stage.color.withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(stage.icon, size: 12.5, color: stage.color),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            stage.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            stage.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: Colors.white38,
                              fontSize: 8.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2),
                      decoration: BoxDecoration(
                        color: stage.color.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        transitionBuilder: _scaleFadeTransition,
                        child: Text(
                          '${jobs.length}',
                          key: ValueKey<int>(jobs.length),
                          style: GoogleFonts.jetBrainsMono(
                            color: stage.color,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (stage.key != 'delivered') ...[
                      const SizedBox(width: 6),
                      _IconBtn(
                        icon: CupertinoIcons.add,
                        size: 22,
                        color: Colors.white70,
                        tooltip: tr('Add vehicle to ${stage.title}'),
                        onTap: () => _openJobOrderPage(context, initialStage: stage.key),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 320),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    layoutBuilder: _expandLayout,
                    child: jobs.isEmpty
                        ? Center(
                            key: ValueKey<String>(hot ? 'empty-hot' : 'empty'),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  hot ? CupertinoIcons.arrow_down_to_line : CupertinoIcons.search,
                                  size: 20,
                                  color: hot ? stage.color : Colors.white24,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  hot ? 'Release to move here' : 'Nothing here yet',
                                  style: GoogleFonts.inter(
                                    color: hot ? stage.color : Colors.white38,
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                if (!hot)
                                  Text(
                                    'No jobs in ${stage.title.toLowerCase()}',
                                    style: GoogleFonts.inter(
                                      color: Colors.white24,
                                      fontSize: 9,
                                    ),
                                  ),
                              ],
                            ),
                          )
                        : ListView.builder(
                            key: const ValueKey('list'),
                            physics: const BouncingScrollPhysics(
                              parent: AlwaysScrollableScrollPhysics(),
                            ),
                            itemCount: jobs.length,
                            itemBuilder: (context, i) => Padding(
                              padding: const EdgeInsets.only(bottom: 9),
                              child: _JobCard(
                                key: ValueKey(jobs[i].id),
                                job: jobs[i],
                                stage: stage,
                                index: i,
                              ),
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/* ========================================================================== */
/* Job Card (Taller Like Original, Subtle Blur Stroke ONLY on Job Cards)      */
/* ========================================================================== */

class _JobCard extends StatefulWidget {
  const _JobCard({super.key, required this.job, required this.stage, this.index = 0});

  final AppJobOrder job;
  final _Stage stage;
  final int index;

  @override
  State<_JobCard> createState() => _JobCardState();
}

class _JobCardState extends State<_JobCard> {
  late final bool _animate;

  @override
  void initState() {
    super.initState();
    _animate = _seenCards.add('${widget.job.id}:${widget.job.stageChangedAt}');
  }

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final stage = widget.stage;
    return _FadeSlide(
      enabled: _animate,
      delay: Duration(milliseconds: math.min(widget.index, 8) * 45),
      dy: 12,
      duration: const Duration(milliseconds: 480),
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth.isFinite ? c.maxWidth : 230.0;
          return Draggable<AppJobOrder>(
            data: job,
            feedback: Material(
              color: Colors.transparent,
              child: SizedBox(
                width: w,
                child: Transform.rotate(
                  angle: 0.015,
                  child: _JobCardBody(job: job, stage: stage, dragging: true),
                ),
              ),
            ),
            childWhenDragging: Opacity(
              opacity: 0.28,
              child: _JobCardBody(job: job, stage: stage),
            ),
            child: _Tappable(
              onTap: () => _showJobDrawer(context, job),
              pressedScale: 0.975,
              hoverScale: 1.015,
              child: RepaintBoundary(
                child: _JobCardBody(job: job, stage: stage),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _JobCardBody extends StatelessWidget {
  const _JobCardBody({
    required this.job,
    required this.stage,
    this.dragging = false,
  });

  final AppJobOrder job;
  final _Stage stage;
  final bool dragging;

  @override
  Widget build(BuildContext context) {
    final tasks = job.tasks;
    final progress = job.taskProgress;
    final delivered = job.stage == 'delivered';
    final elapsedText = delivered
        ? (job.closedAt > 0
            ? Fmt.ago(DateTime.fromMillisecondsSinceEpoch(job.closedAt))
            : 'closed')
        : _fmtMinutes(job.stageMinutes);
    final elapsedColor = _elapsedColor(job);

    return _SmoothBlurBox(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      borderRadius: 13,
      sigma: 12,
      color: Colors.black.withValues(alpha: dragging ? 0.52 : 0.36),
      borderColor: dragging
          ? stage.color.withValues(alpha: 0.45)
          : Colors.white.withValues(alpha: 0.075),
      shadows: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dragging ? 0.55 : 0.32),
          blurRadius: dragging ? 22 : 12,
          offset: Offset(0, dragging ? 10 : 4),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(child: _PlateChip(plate: job.plate)),
              const Spacer(),
              if (job.waitingParts) ...[
                const _PopIn(
                  child: _MiniBadge(
                    label: 'PARTS',
                    color: Color(0xFFFFB74D),
                    icon: CupertinoIcons.cube_box_fill,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              if (job.priority)
                const _PopIn(
                  child: _MiniBadge(
                    label: 'PRIORITY',
                    color: Color(0xFFFF5252),
                    icon: CupertinoIcons.bolt_fill,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 9),
          Text(
            job.vehicleLabel.isEmpty ? 'Unnamed vehicle' : job.vehicleLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(CupertinoIcons.person, size: 10, color: Colors.white38),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  job.customerName.isEmpty ? 'Walk-in customer' : job.customerName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(color: Colors.white54, fontSize: 9.5),
                ),
              ),
            ],
          ),
          if (tasks.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${job.doneTasks}/${tasks.length} tasks',
                  style: GoogleFonts.jetBrainsMono(color: Colors.white38, fontSize: 8.5),
                ),
                _AnimatedPercent(
                  value: progress,
                  style: GoogleFonts.jetBrainsMono(
                    color: progress >= 1 ? const Color(0xFF00E676) : stage.color,
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _AnimatedProgressBar(
              value: progress,
              color: progress >= 1 ? const Color(0xFF00E676) : stage.color,
              height: 3.5,
            ),
          ],
          const SizedBox(height: 11),
          Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  job.technician.trim().isEmpty
                      ? '?'
                      : job.technician
                          .trim()
                          .substring(0, math.min(2, job.technician.trim().length))
                          .toUpperCase(),
                  style: GoogleFonts.inter(
                    color: Colors.white70,
                    fontSize: 7.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  job.technician.trim().isEmpty
                      ? 'Unassigned'
                      : job.technician.trim().split(' ').first,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(color: Colors.white70, fontSize: 9.5),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.time, size: 9, color: elapsedColor),
                  const SizedBox(width: 3),
                  Text(
                    elapsedText,
                    style: GoogleFonts.jetBrainsMono(
                      color: elapsedColor,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Job Drawer (Original Design + Bezier Slide & Blur Animation)               */
/* ========================================================================== */

Future<void> _showJobDrawer(BuildContext context, AppJobOrder job) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 560),
    // Built once; the transition only wraps it (state is preserved, less rebuild work).
    pageBuilder: (context, _, __) => _JobDrawer(initial: job),
    transitionBuilder: (context, animation, secondary, child) {
      final reversing = animation.status == AnimationStatus.reverse;
      final t = reversing
          ? Curves.easeInOutCubic.transform(animation.value)
          : _kBezierEase.transform(animation.value);
      final fade = (t * 1.8).clamp(0.0, 1.0);
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 9 * t, sigmaY: 9 * t),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FractionalTranslation(
            translation: Offset(1 - t, 0),
            child: Opacity(opacity: fade, child: child),
          ),
        ),
      );
    },
  );
}

class _JobDrawer extends ConsumerStatefulWidget {
  const _JobDrawer({required this.initial});

  final AppJobOrder initial;

  @override
  ConsumerState<_JobDrawer> createState() => _JobDrawerState();
}

class _JobDrawerState extends ConsumerState<_JobDrawer> {
  static const _bg = Color(0xFF0C1016);

  late final TextEditingController _tech = TextEditingController(text: widget.initial.technician);
  late final TextEditingController _price = TextEditingController(
    text: widget.initial.price > 0 ? _priceText(widget.initial.price) : '',
  );
  late final TextEditingController _notes = TextEditingController(text: widget.initial.notes);
  final TextEditingController _task = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _tech.dispose();
    _price.dispose();
    _notes.dispose();
    _task.dispose();
    super.dispose();
  }

  Future<void> _save(AppJobOrder job) async {
    if (_saving) return;
    final mid = ref.read(dataRootProvider);
    if (mid.isEmpty) return;
    setState(() => _saving = true);
    try {
      await _jobRef(mid, job.id).update({
        'technician': _tech.text.trim(),
        'price': double.tryParse(_price.text.trim().replaceAll(',', '')) ?? 0.0,
        'notes': _notes.text.trim(),
        'updatedAt': _nowMs(),
      });
      if (!mounted) return;
      Toast.show(context, title: 'Job updated', message: 'Changes were saved for the whole team.');
    } catch (e) {
      if (!mounted) return;
      Toast.show(context, title: 'Save failed', message: e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _submitTask(AppJobOrder job) async {
    final text = _task.text.trim();
    if (text.isEmpty) return;
    _task.clear();
    await _addTask(ref, job, text);
  }

  @override
  Widget build(BuildContext context) {
    final jobs = ref.watch(liveJobsProvider).asData?.value ?? <AppJobOrder>[];
    var job = widget.initial;
    for (final j in jobs) {
      if (j.id == job.id) {
        job = j;
        break;
      }
    }

    final stage = _stageOf(job.stage);
    final techs = <String>{
      for (final j in jobs)
        if (j.technician.trim().isNotEmpty) j.technician.trim(),
    }.take(6).toList();

    final events = job.history.isEmpty
        ? [AppJobEvent(stage: job.stage, at: job.createdAt)]
        : [...job.history];

    final screenW = MediaQuery.sizeOf(context).width;
    final drawerW = screenW < 540 ? screenW : 520.0;
    final delivered = job.stage == 'delivered';
    final progressColor = job.taskProgress >= 1 ? AppColors.jade : stage.color;

    return Material(
      color: Colors.transparent,
      child: Container(
        width: drawerW,
        height: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: _bg,
          borderRadius: const BorderRadius.horizontal(left: Radius.circular(24)),
          border: Border.all(color: AppColors.hairlineStrong),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.6),
              blurRadius: 50,
              offset: const Offset(-12, 0),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 420),
              curve: _kBezierEase,
              padding: const EdgeInsets.fromLTRB(24, 20, 18, 22),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [stage.color.withValues(alpha: 0.16), Colors.transparent],
                ),
                border: const Border(bottom: BorderSide(color: AppColors.hairline)),
              ),
              child: _FadeSlide(
                dy: 10,
                delay: _dd(0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'JOB CARD · ${job.code.isEmpty ? '—' : job.code}',
                          style: GoogleFonts.jetBrainsMono(
                            color: AppColors.textTertiary,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.6,
                          ),
                        ),
                        const Spacer(),
                        _IconBtn(
                          icon: CupertinoIcons.xmark,
                          size: 34,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _PlateChip(plate: job.plate, large: true),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 320),
                          transitionBuilder: _scaleFadeTransition,
                          child: _MiniBadge(
                            key: ValueKey<String>(job.stage),
                            label: stage.title.toUpperCase(),
                            color: stage.color,
                            icon: stage.icon,
                          ),
                        ),
                        if (job.priority)
                          const _PopIn(
                            child: _MiniBadge(
                              label: 'PRIORITY',
                              color: AppColors.crimson,
                              icon: CupertinoIcons.bolt_fill,
                            ),
                          ),
                        if (job.waitingParts)
                          const _PopIn(
                            child: _MiniBadge(
                              label: 'WAITING PARTS',
                              color: AppColors.amber,
                              icon: CupertinoIcons.cube_box_fill,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      job.vehicleLabel.isEmpty ? 'Unnamed vehicle' : job.vehicleLabel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.outfit(
                        color: AppColors.textPrimary,
                        fontSize: 26,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        job.customerName.isEmpty ? 'Walk-in customer' : job.customerName,
                        delivered
                            ? 'Delivered'
                            : 'In ${stage.title.toLowerCase()} for ${_fmtMinutes(job.stageMinutes)}',
                      ].join(' · '),
                      style: GoogleFonts.inter(color: AppColors.textTertiary, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _FadeSlide(
                      delay: _dd(70),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _SectionTitle(title: 'Stage'),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final s in _stages)
                                _StageChip(
                                  stage: s,
                                  selected: s.key == job.stage,
                                  onTap: () => _moveJob(context, ref, job, s.key),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    _FadeSlide(
                      delay: _dd(130),
                      child: Column(
                        children: [
                          _SwitchRow(
                            icon: CupertinoIcons.bolt_fill,
                            title: 'Priority job',
                            subtitle: 'Pinned to the top of its column',
                            value: job.priority,
                            color: AppColors.crimson,
                            onChanged: (v) => _setPriority(context, ref, job, v),
                          ),
                          const SizedBox(height: 10),
                          _SwitchRow(
                            icon: CupertinoIcons.cube_box_fill,
                            title: 'Waiting for parts',
                            subtitle: 'Vehicle shows as "Awaiting Parts"',
                            value: job.waitingParts,
                            color: AppColors.amber,
                            onChanged: (v) => _setWaiting(context, ref, job, v),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 26),
                    _FadeSlide(
                      delay: _dd(190),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SectionTitle(title: 'Checklist', count: job.tasks.length),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.025),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.hairline),
                            ),
                            child: AnimatedSize(
                              duration: const Duration(milliseconds: 340),
                              curve: _kBezierEase,
                              alignment: Alignment.topCenter,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        job.tasks.isEmpty
                                            ? 'No tasks yet'
                                            : '${job.doneTasks} of ${job.tasks.length} completed',
                                        style: GoogleFonts.inter(
                                          color: AppColors.textSecondary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                      const Spacer(),
                                      _AnimatedPercent(
                                        value: job.taskProgress,
                                        style: GoogleFonts.jetBrainsMono(
                                          color: progressColor,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  _AnimatedProgressBar(
                                    value: job.taskProgress,
                                    color: progressColor,
                                    height: 6,
                                  ),
                                  if (job.tasks.isNotEmpty) const SizedBox(height: 8),
                                  for (final t in job.tasks)
                                    _TaskRow(
                                      key: ValueKey(t.id),
                                      task: t,
                                      color: stage.color,
                                      onToggle: () => _toggleTask(ref, job, t),
                                      onDelete: () => _removeTask(ref, job, t),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: _Field(
                                  controller: _task,
                                  hint: 'Add a task and press Enter',
                                  icon: CupertinoIcons.list_bullet_below_rectangle,
                                  capitalize: true,
                                  onSubmitted: (_) => _submitTask(job),
                                ),
                              ),
                              const SizedBox(width: 10),
                              _IconBtn(
                                icon: CupertinoIcons.add,
                                size: 42,
                                color: AppColors.aurum,
                                tooltip: tr('Add task'),
                                onTap: () => _submitTask(job),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 26),
                    _FadeSlide(
                      delay: _dd(250),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _SectionTitle(title: 'Details'),
                          const SizedBox(height: 14),
                          const _FieldLabel('TECHNICIAN'),
                          const SizedBox(height: 6),
                          _Field(
                            controller: _tech,
                            hint: 'e.g. Ahmed Hassan',
                            icon: CupertinoIcons.wrench_fill,
                            capitalize: true,
                          ),
                          if (techs.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final t in techs)
                                  _ToggleChip(
                                    label: t,
                                    icon: CupertinoIcons.person_fill,
                                    selected: _tech.text.trim() == t,
                                    onTap: () => setState(() => _tech.text = t),
                                  ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 16),
                          const _FieldLabel('ESTIMATE (EGP)'),
                          const SizedBox(height: 6),
                          _Field(
                            controller: _price,
                            hint: '0',
                            icon: CupertinoIcons.creditcard_fill,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                          ),
                          const SizedBox(height: 16),
                          const _FieldLabel('NOTES'),
                          const SizedBox(height: 6),
                          _Field(
                            controller: _notes,
                            hint: 'Customer requests, findings, reminders…',
                            icon: CupertinoIcons.doc_text,
                            maxLines: 4,
                            minLines: 3,
                          ),
                          const SizedBox(height: 14),
                          PremiumButton(
                            label: _saving ? 'Saving...' : 'Save changes',
                            dense: true,
                            magnetic: false,
                            icon: CupertinoIcons.checkmark_alt,
                            onTap: _saving ? () {} : () => _save(job),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 26),
                    _FadeSlide(
                      delay: _dd(310),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SectionTitle(title: 'Stage history', count: events.length),
                          const SizedBox(height: 14),
                          for (var i = 0; i < events.length; i++)
                            _timelineRow(
                              events[i],
                              i == 0 ? null : events[i - 1],
                              last: i == events.length - 1,
                              index: i,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            _FadeSlide(
              delay: _dd(200),
              dy: 12,
              child: Container(
                padding: const EdgeInsets.fromLTRB(24, 14, 24, 18),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: AppColors.hairline)),
                ),
                child: Row(
                  children: [
                    if (!delivered)
                      PremiumButton(
                        label: 'Mark delivered',
                        dense: true,
                        magnetic: false,
                        icon: CupertinoIcons.flag_fill,
                        onTap: () => _moveJob(context, ref, job, 'delivered'),
                      )
                    else
                      PremiumButton(
                        label: 'Reopen job',
                        dense: true,
                        magnetic: false,
                        icon: CupertinoIcons.arrow_counterclockwise,
                        onTap: () => _moveJob(context, ref, job, 'ready'),
                      ),
                    const SizedBox(width: 10),
                    PremiumButton(
                      label: 'Delete',
                      kind: ButtonKind.outline,
                      dense: true,
                      magnetic: false,
                      icon: CupertinoIcons.trash,
                      onTap: () async {
                        final ok = await _deleteJob(context, ref, job);
                        if (ok && context.mounted) Navigator.of(context).pop();
                      },
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timelineRow(AppJobEvent e, AppJobEvent? prev, {required bool last, int index = 0}) {
    final s = _stageOf(e.stage);
    final dt = DateTime.fromMillisecondsSinceEpoch(e.at > 0 ? e.at : _nowMs());
    final title = prev == null ? 'Job created · ${s.title}' : 'Moved to ${s.title}';
    final after = (prev == null || e.at <= 0 || prev.at <= 0)
        ? ''
        : ' · after ${_fmtMinutes(((e.at - prev.at) / 60000).floor())}';

    return _FadeSlide(
      delay: _dd(380 + math.min(index, 8) * 60),
      dx: -12,
      dy: 0,
      duration: const Duration(milliseconds: 520),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 34,
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: s.color.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                      border: Border.all(color: s.color.withValues(alpha: 0.3)),
                    ),
                    child: Icon(s.icon, size: 13, color: s.color),
                  ),
                  if (!last)
                    Expanded(
                      child: Container(
                        width: 1,
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        color: AppColors.hairline,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: last ? 0 : 18, top: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        color: AppColors.textPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${Fmt.date(dt)} · ${_hm(dt)}$after',
                      style: GoogleFonts.jetBrainsMono(
                        color: AppColors.textTertiary,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskRow extends StatelessWidget {
  const _TaskRow({
    super.key,
    required this.task,
    required this.color,
    required this.onToggle,
    required this.onDelete,
  });

  final AppJobTask task;
  final Color color;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return _FadeSlide(
      dy: 6,
      duration: const Duration(milliseconds: 340),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.white.withValues(alpha: 0.03),
          onTap: onToggle,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Row(
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 260),
                  curve: _kBezierEase,
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: task.done ? color : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: task.done ? color : AppColors.hairlineStrong,
                      width: 1.4,
                    ),
                  ),
                  child: AnimatedScale(
                    scale: task.done ? 1 : 0.4,
                    duration: const Duration(milliseconds: 260),
                    curve: _kBezierEase,
                    child: AnimatedOpacity(
                      duration: const Duration(milliseconds: 200),
                      opacity: task.done ? 1 : 0,
                      child: const Icon(
                        CupertinoIcons.checkmark_alt,
                        size: 12,
                        color: Color(0xFF0B0E12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 260),
                    curve: _kBezierEase,
                    style: GoogleFonts.inter(
                      color: task.done ? AppColors.textDisabled : AppColors.textPrimary,
                      fontSize: 12.5,
                      decoration: task.done ? TextDecoration.lineThrough : TextDecoration.none,
                      decorationColor: AppColors.textDisabled,
                    ),
                    child: Text(task.title),
                  ),
                ),
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onDelete,
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: Icon(CupertinoIcons.xmark, size: 13, color: AppColors.textDisabled),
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

/* ========================================================================== */
/* Archived Wizard Dialog (Kept Intact & Disabled for job_order_page Route)  */
/* ========================================================================== */
/*
void _showJobWizard(BuildContext context, {String initialStage = 'received'}) {
  showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'New Job Card',
    barrierColor: Colors.black.withValues(alpha: 0.6),
    transitionDuration: const Duration(milliseconds: 480),
    pageBuilder: (context, _, __) => const SizedBox.shrink(),
    transitionBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: _kBezierEase,
        reverseCurve: Curves.easeInCubic,
      );
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8 * curved.value, sigmaY: 8 * curved.value),
        child: FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
            child: _JobWizardDialog(hostContext: context, initialStage: initialStage),
          ),
        ),
      );
    },
  );
}
*/
