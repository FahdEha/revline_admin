import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/stage_push.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/toast.dart';
import '../invoices/job_invoice_flow.dart';
import '../scanner/barcode_scanner.dart';
import '../scanner/product_action_wizard.dart' show handleScannedBarcode, ScanContext;
import '../../core/i18n/i18n.dart';

// ───────────────────────── Visual Palette & Tokens ─────────────────────────
const _bgAsset = 'assets/images/admin_bg.png';
const _pageSize = 10;
const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 280);

const _obsidian = Color(0xFF060204);
const _surface = Color(0xFF12070B);
const _ink = Color(0xFF090406);

const _crimsonBright = Color(0xFFFF1E56);
const _burgundyTone = Color(0xFFC21442);
const _violetStage = Color(0xFF8B5CF6);
const _cyanStage = Color(0xFF22D3EE);
const _amberStage = Color(0xFFF59E0B);
const _jadeStage = Color(0xFF10B981);

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

TextStyle _display(double s, {Color? c, FontWeight w = FontWeight.w700, double? ls, List<Shadow>? shadows}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: s,
      color: c ?? Colors.white,
      fontWeight: w,
      letterSpacing: ls ?? -0.4,
      shadows: shadows,
    );

TextStyle _ui(double s, {Color? c, FontWeight w = FontWeight.w400, double? ls, double? h}) =>
    GoogleFonts.inter(
      fontSize: s,
      color: c ?? const Color(0xFFE6DCE0),
      fontWeight: w,
      letterSpacing: ls,
      height: h,
    );

TextStyle _numStyle(double s, {Color? c, FontWeight w = FontWeight.w600, double? ls}) =>
    GoogleFonts.inter(
      fontSize: s,
      color: c ?? Colors.white,
      fontWeight: w,
      letterSpacing: ls ?? -0.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

// ───────────────────────── Stages ─────────────────────────
class _Stage {
  const _Stage(this.key, this.label, this.color, this.icon);
  final String key;
  final String label;
  final Color color;
  final IconData icon;
}

const _closedKey = 'delivered';

const _stages = <_Stage>[
  _Stage('received', 'Received', _cyanStage, CupertinoIcons.doc_text),
  _Stage('diagnosis', 'Diagnosis', _violetStage, CupertinoIcons.search),
  _Stage('repairing', 'Repairing', _crimsonBright, CupertinoIcons.wrench_fill),
  _Stage('washing', 'Washing', _cyanStage, CupertinoIcons.drop_fill),
  _Stage('ready', 'Ready', _jadeStage, CupertinoIcons.checkmark_seal_fill),
  _Stage('delivered', 'Delivered', Color(0xFF9E8E95), CupertinoIcons.flag_fill),
];

_Stage _stageOf(String? k) {
  final key = (k ?? '').trim().toLowerCase();
  for (final s in _stages) {
    if (s.key == key) return s;
  }
  final label = key.isEmpty ? 'Unknown' : key[0].toUpperCase() + key.substring(1);
  return _Stage(key, label, const Color(0xFFB8A6AE), CupertinoIcons.circle);
}

int _stageIndex(String? k) {
  final key = (k ?? '').trim().toLowerCase();
  return _stages.indexWhere((s) => s.key == key);
}

bool _isClosed(AppJobOrder j) => j.stage.trim().toLowerCase() == _closedKey;

// ───────────────────────── Presets ─────────────────────────
const _services = [
  'Periodic Service',
  'Oil & Filter Change',
  'Brake Service',
  'Engine Diagnostics',
  'AC Service',
  'Suspension & Steering',
  'Electrical Repair',
  'Body & Paint',
  'Tire & Alignment',
  'Detailing',
];
const _taskPresets = [
  'Vehicle inspection',
  'Diagnostic scan',
  'Oil & filter change',
  'Brake check',
  'Fluid levels',
  'Tire pressure & rotation',
  'Battery test',
  'AC check',
  'Test drive',
  'Wash & detail',
  'Final quality check',
];
const _defaultTasks = ['Vehicle inspection', 'Diagnostic scan', 'Final quality check'];
const _estimates = [0.5, 1.0, 2.0, 3.0, 4.0, 6.0, 8.0];
const _fuelLevels = [0, 25, 50, 75, 100];

String _fuelLabel(int v) => const {0: 'E', 25: '¼', 50: '½', 75: '¾', 100: 'F'}[v] ?? '$v%';
String _hLabel(double h) => h == h.roundToDouble() ? '${h.toInt()}h' : '${h}h';
String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
double _parseD(String s) => double.tryParse(s.trim().replaceAll(',', '.')) ?? 0.0;

// ───────────────────────── Helpers ─────────────────────────
bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

String _dayLabel(DateTime d) {
  final n = DateTime.now();
  final diff = DateTime(d.year, d.month, d.day).difference(DateTime(n.year, n.month, n.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  final wIdx = (d.weekday - 1).clamp(0, 6);
  return '${_wd[wIdx]} · ${Fmt.dayMonth(d)}';
}

String _initials(String n) {
  final p = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  if (p.length == 1) return p[0][0].toUpperCase();
  return (p[0][0] + p[1][0]).toUpperCase();
}

String _dur(int? rawMin) {
  final m = math.max(0, rawMin ?? 0);
  if (m < 60) return '${m}m';
  if (m < 1440) {
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0 ? '${h}h' : '${h}h ${r}m';
  }
  final d = m ~/ 1440;
  final h = (m % 1440) ~/ 60;
  return h == 0 ? '${d}d' : '${d}d ${h}h';
}

int _totalMin(AppJobOrder j) {
  if (j.createdAt <= 0) return 0;
  final end = (_isClosed(j) && j.closedAt > 0) ? j.closedAt : DateTime.now().millisecondsSinceEpoch;
  final d = end - j.createdAt;
  return d <= 0 ? 0 : d ~/ 60000;
}

int _codeNum(String c) => int.tryParse(RegExp(r'(\d+)\s*$').firstMatch(c)?.group(1) ?? '') ?? 0;

// ───────────────────────── Actions helpers ─────────────────────────
Future<void> _moveTo(BuildContext host, JobOrderActions actions, AppJobOrder j, _Stage s) async {
  if (s.key == _closedKey) {
    await showDeliveryWizard(host, j);
    return;
  }
  try {
    final container = StagePush.containerOf(host);
    await actions.setStage(j, s.key, closing: s.key == _closedKey);
    unawaited(StagePush.notify(container, j, s.key));
    if (!host.mounted) return;
    Toast.show(
      host,
      title: s.key == _closedKey ? 'Vehicle delivered' : 'Moved to ${s.label}',
      message: '${j.code} · ${j.plate.isEmpty ? j.vehicleLabel : j.plate}',
    );
  } catch (e) {
    if (!host.mounted) return;
    Toast.show(host, title: 'Could not update', message: '$e', tone: StatusTone.warning);
  }
}

Future<T?> _showSheetDialog<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.42),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut);
      final slide = CurvedAnimation(parent: anim, curve: _ease);
      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 7 * fade.value, sigmaY: 7 * fade.value),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.03), end: Offset.zero).animate(slide),
              child: child,
            ),
          ),
        ],
      );
    },
  );
}

Future<void> showCreateJobOrder(BuildContext context) =>
    _showSheetDialog<void>(context, (_) => const _CreateDialog());

void _showDetail(BuildContext context, String id) =>
    _showSheetDialog<void>(context, (_) => _DetailDialog(id: id, host: context));

// ───────────────────────── Smooth Glass & Staggered Entry ─────────────────────────
class _SmoothGlass extends StatelessWidget {
  const _SmoothGlass({
    required this.child,
    this.radius = 16,
    this.blur = 14,
    this.tint,
    this.gradient,
    this.padding,
    this.shadows,
  });

  final Widget child;
  final double radius;
  final double blur;
  final Color? tint;
  final Gradient? gradient;
  final EdgeInsetsGeometry? padding;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadows ??
            [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.32),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              color: gradient == null ? (tint ?? const Color(0xFF14070C).withValues(alpha: 0.56)) : null,
              gradient: gradient,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _SmoothEntry extends StatelessWidget {
  const _SmoothEntry({required this.child, this.index = 0, this.dy = 8});
  final Widget child;
  final int index;
  final double dy;

  @override
  Widget build(BuildContext context) {
    final delayMs = math.min(index * 28, 220);
    final totalMs = 260 + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: totalMs),
      curve: Interval(delayMs / totalMs, 1.0, curve: _ease),
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1.0 - t) * dy), child: c),
      ),
      child: child,
    );
  }
}

// ───────────────────────── Page ─────────────────────────
class JobOrdersPage extends ConsumerStatefulWidget {
  const JobOrdersPage({super.key});

  @override
  ConsumerState<JobOrdersPage> createState() => _JobOrdersPageState();
}

class _JobOrdersPageState extends ConsumerState<JobOrdersPage> {
  String _filter = 'active';
  String _query = '';
  bool _priorityOnly = false;
  bool _waitingOnly = false;
  bool _unbilledOnly = false;
  bool _filterMenuOpen = false;
  int _page = 1;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(liveJobsProvider);
    final all = async.asData?.value;

    final invoicedIds = <String>{
      for (final i in ref.watch(invoicesProvider).asData?.value ?? const <AppInvoice>[])
        if (i.jobOrderId.isNotEmpty && i.status != 'void') i.jobOrderId,
    };

    final q = _query.trim().toLowerCase();
    final filtered = all == null
        ? const <AppJobOrder>[]
        : (all.where((j) {
      if (_unbilledOnly) {
        if (!_isClosed(j) || invoicedIds.contains(j.id)) return false;
      } else if (_filter == 'active') {
        if (_isClosed(j)) return false;
      } else if (_stageOf(j.stage).key != _filter) {
        return false;
      }
      if (_priorityOnly && !j.priority) return false;
      if (_waitingOnly && !j.waitingParts) return false;
      if (q.isEmpty) return true;
      return j.code.toLowerCase().contains(q) ||
          j.plate.toLowerCase().contains(q) ||
          j.customerName.toLowerCase().contains(q) ||
          j.vehicleLabel.toLowerCase().contains(q) ||
          j.technician.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) {
        if (_filter == 'delivered') return b.closedAt.compareTo(a.closedAt);
        if (a.priority != b.priority) return a.priority ? -1 : 1;
        return a.createdAt.compareTo(b.createdAt);
      }));

    final totalPages = math.max(1, (filtered.length / _pageSize).ceil());
    final currentPage = _page.clamp(1, totalPages);
    final startIdx = (currentPage - 1) * _pageSize;
    final endIdx = math.min(startIdx + _pageSize, filtered.length);
    final pageItems = startIdx < filtered.length ? filtered.sublist(startIdx, endIdx) : const <AppJobOrder>[];

    return ColoredBox(
      color: _obsidian,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: RtlMirror(child: Image.asset(
              _bgAsset,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => const SizedBox.shrink(),
            )),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    _obsidian.withValues(alpha: 0.22),
                    _obsidian.withValues(alpha: 0.68),
                    _obsidian.withValues(alpha: 0.92),
                  ],
                  stops: const [0.0, 0.42, 1.0],
                ),
              ),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              const verticalPad = 36.0;
              final minBodyHeight = math.max(0.0, constraints.maxHeight - verticalPad);

              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(26, 20, 26, 16),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minBodyHeight),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _TopHeader(onNew: () => showCreateJobOrder(context)),
                          const SizedBox(height: 18),
                          if (all == null)
                            (async.hasError ? _ErrorBox(message: '${async.error}') : const _Skeleton())
                          else
                            ..._buildMainSection(
                              context: context,
                              all: all,
                              invoicedIds: invoicedIds,
                              filteredCount: filtered.length,
                              pageItems: pageItems,
                              currentPage: currentPage,
                            ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: _BottomBar(
                          page: currentPage,
                          totalPages: totalPages,
                          totalItems: filtered.length,
                          onPrev: currentPage > 1 ? () => setState(() => _page = currentPage - 1) : null,
                          onNext: currentPage < totalPages ? () => setState(() => _page = currentPage + 1) : null,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  List<Widget> _buildMainSection({
    required BuildContext context,
    required List<AppJobOrder> all,
    required Set<String> invoicedIds,
    required int filteredCount,
    required List<AppJobOrder> pageItems,
    required int currentPage,
  }) {
    final unbilled = all.where((j) => _isClosed(j) && !invoicedIds.contains(j.id)).length;

    final counts = <String, int>{'active': all.where((j) => !_isClosed(j)).length};
    for (final s in _stages) {
      counts[s.key] = all.where((j) => _stageOf(j.stage).key == s.key).length;
    }
    final labels = <String, String>{'active': 'Active', for (final s in _stages) s.key: s.label};
    final activeExtraCount = (_priorityOnly ? 1 : 0) + (_waitingOnly ? 1 : 0) + (_unbilledOnly ? 1 : 0);

    return [
      _SmoothEntry(index: 0, child: _KpiRow(all: all)),
      const SizedBox(height: 14),
      _SmoothEntry(
        index: 1,
        child: LayoutBuilder(
          builder: (context, c) {
            final isWide = c.maxWidth >= 980;
            final filterBar = _StageFilterBar(
              items: ['active', ..._stages.map((s) => s.key)],
              labels: labels,
              counts: counts,
              value: _filter,
              onChanged: (f) => setState(() {
                _filter = f;
                _page = 1;
              }),
            );
            final searchBox = _SearchAndFilterBox(
              query: _query,
              activeFiltersCount: activeExtraCount,
              onQueryChanged: (v) => setState(() {
                _query = v;
                _page = 1;
              }),
              onToggleFilters: () => setState(() => _filterMenuOpen = !_filterMenuOpen),
            );

            if (isWide) {
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: filterBar),
                  const SizedBox(width: 14),
                  searchBox,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                filterBar,
                const SizedBox(height: 10),
                searchBox,
              ],
            );
          },
        ),
      ),
      AnimatedSize(
        duration: _fast,
        curve: _ease,
        child: !_filterMenuOpen
            ? const SizedBox.shrink()
            : Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _PickChip(
                label: 'Priority',
                icon: CupertinoIcons.flag_fill,
                selected: _priorityOnly,
                color: _crimsonBright,
                onTap: () => setState(() {
                  _priorityOnly = !_priorityOnly;
                  _page = 1;
                }),
              ),
              _PickChip(
                label: 'Waiting parts',
                icon: CupertinoIcons.cube_box,
                selected: _waitingOnly,
                color: _amberStage,
                onTap: () => setState(() {
                  _waitingOnly = !_waitingOnly;
                  _page = 1;
                }),
              ),
              _PickChip(
                label: 'Needs invoice${unbilled > 0 ? ' ($unbilled)' : ''}',
                icon: CupertinoIcons.doc_plaintext,
                selected: _unbilledOnly,
                color: _cyanStage,
                onTap: () => setState(() {
                  _unbilledOnly = !_unbilledOnly;
                  _page = 1;
                }),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      AnimatedSwitcher(
        duration: _med,
        switchInCurve: _ease,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.015), end: Offset.zero).animate(anim),
            child: child,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey('$_filter|$_query|$_priorityOnly|$_waitingOnly|$_unbilledOnly|$currentPage'),
          child: filteredCount == 0
              ? _Empty(hasAny: all.isNotEmpty)
              : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < pageItems.length; i++)
                Padding(
                  padding: EdgeInsets.only(bottom: i == pageItems.length - 1 ? 0 : 8),
                  child: _SmoothEntry(
                    index: i,
                    dy: 6,
                    child: _JobOrderRowCard(
                      key: ValueKey(pageItems[i].id),
                      job: pageItems[i],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }
}

// ───────────────────────── Header & Pure Burgundy "Orders" Title ─────────────────────────
class _TopHeader extends StatelessWidget {
  const _TopHeader({required this.onNew});
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(CupertinoIcons.house_fill, size: 11.5, color: Color(0xFFB39DA6)),
                  const SizedBox(width: 6),
                  Text('Operations', style: _ui(11, c: const Color(0xFFB39DA6), w: FontWeight.w500)),
                  const SizedBox(width: 6),
                  const Icon(CupertinoIcons.chevron_right, size: 10, color: Color(0xFF846F78)),
                  const SizedBox(width: 6),
                  Text('Job Orders', style: _ui(11, c: const Color(0xFFD6C4CC), w: FontWeight.w500)),
                ],
              ),
              const SizedBox(height: 6),
              const _BeveledTitle(),
              const SizedBox(height: 4),
              Text(
                'Manage your workshop operations with ease and efficiency.',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _ui(11.5, c: const Color(0xFFA9959E), w: FontWeight.w400),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        _NewOrderPillButton(onTap: onNew),
      ],
    );
  }
}

class _BeveledTitle extends StatelessWidget {
  const _BeveledTitle();

  @override
  Widget build(BuildContext context) {
    return RichText(
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      text: TextSpan(
        style: _display(30, w: FontWeight.w800, ls: -0.9),
        children: [
          const TextSpan(text: 'Job '),
          TextSpan(
            text: 'Orders',
            style: _display(
              30,
              w: FontWeight.w800,
              ls: -0.9,
              c: _burgundyTone,
              shadows: [
                Shadow(
                  color: const Color(0xFFFF6B93).withValues(alpha: 0.28),
                  offset: const Offset(0, -1),
                  blurRadius: 0,
                ),
                Shadow(
                  color: Colors.black.withValues(alpha: 0.78),
                  offset: const Offset(0, 2),
                  blurRadius: 2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NewOrderPillButton extends StatefulWidget {
  const _NewOrderPillButton({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_NewOrderPillButton> createState() => _NewOrderPillButtonState();
}

class _NewOrderPillButtonState extends State<_NewOrderPillButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedScale(
          duration: _fast,
          curve: _ease,
          scale: _hover ? 1.02 : 1.0,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFFFF2A60),
                  Color(0xFFC80E3E),
                  Color(0xFF820726),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: _crimsonBright.withValues(alpha: _hover ? 0.35 : 0.22),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(CupertinoIcons.add, size: 14, color: Colors.white),
                const SizedBox(width: 7),
                Text('New Job Order', style: _ui(11.5, c: Colors.white, w: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── 3D Beveled Glass KPI Cards ─────────────────────────
class _KpiRow extends StatelessWidget {
  const _KpiRow({required this.all});
  final List<AppJobOrder> all;

  @override
  Widget build(BuildContext context) {
    final active = all.where((j) => !_isClosed(j)).toList();
    final bay = active.where((j) => const ['diagnosis', 'repairing', 'washing'].contains(j.stage.trim().toLowerCase())).length;
    final ready = active.where((j) => j.stage.trim().toLowerCase() == 'ready').length;
    final laborTotal = all.fold<double>(0.0, (s, j) => s + (j.laborCost > 0 ? j.laborCost : j.price));

    final cards = [
      _3dKpiCard(
        icon: CupertinoIcons.list_bullet,
        iconColor: _crimsonBright,
        value: active.length.toDouble(),
        label: 'Open Orders',
        fmt: (v) => '${v.round()}',
        accentGlow: _crimsonBright,
      ),
      _3dKpiCard(
        icon: CupertinoIcons.clock,
        iconColor: _violetStage,
        value: bay.toDouble(),
        label: 'In the Bay',
        fmt: (v) => '${v.round()}',
        accentGlow: _violetStage,
      ),
      _3dKpiCard(
        icon: CupertinoIcons.check_mark_circled,
        iconColor: _jadeStage,
        value: ready.toDouble(),
        label: 'Ready for Pickup',
        fmt: (v) => '${v.round()}',
        accentGlow: _jadeStage,
      ),
      _3dKpiCard(
        icon: CupertinoIcons.chart_bar_fill,
        iconColor: _amberStage,
        value: laborTotal,
        label: 'Total Labor',
        fmt: (v) => Fmt.egp(v),
        accentGlow: _amberStage,
      ),
    ];

    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 820) {
          return Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                Expanded(child: cards[i]),
                if (i != cards.length - 1) const SizedBox(width: 12),
              ],
            ],
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [Expanded(child: cards[0]), const SizedBox(width: 10), Expanded(child: cards[1])]),
            const SizedBox(height: 10),
            Row(children: [Expanded(child: cards[2]), const SizedBox(width: 10), Expanded(child: cards[3])]),
          ],
        );
      },
    );
  }
}

class _3dKpiCard extends StatefulWidget {
  const _3dKpiCard({
    required this.icon,
    required this.iconColor,
    required this.value,
    required this.label,
    required this.fmt,
    required this.accentGlow,
  });

  final IconData icon;
  final Color iconColor;
  final double value;
  final String label;
  final String Function(double) fmt;
  final Color accentGlow;

  @override
  State<_3dKpiCard> createState() => _3dKpiCardState();
}

class _3dKpiCardState extends State<_3dKpiCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: _fast,
        curve: _ease,
        transform: Matrix4.translationValues(0.0, _hover ? -2.0 : 0.0, 0.0),
        child: _SmoothGlass(
          radius: 16,
          blur: 16,
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(widget.accentGlow.withValues(alpha: _hover ? 0.14 : 0.08), const Color(0xFF1A070E).withValues(alpha: 0.68)),
              const Color(0xFF0B0407).withValues(alpha: 0.78),
              Color.alphaBlend(widget.accentGlow.withValues(alpha: 0.06), const Color(0xFF13050A).withValues(alpha: 0.72)),
            ],
            stops: const [0.0, 0.55, 1.0],
          ),
          shadows: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.52),
              blurRadius: 18,
              offset: const Offset(0, 9),
            ),
            BoxShadow(
              color: widget.accentGlow.withValues(alpha: _hover ? 0.16 : 0.07),
              blurRadius: 20,
              offset: const Offset(0, 2),
            ),
          ],
          child: Stack(
            children: [
              PositionedDirectional(
                top: 0,
                start: 14,
                end: 14,
                height: 1.5,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.white.withValues(alpha: 0.02),
                        Colors.white.withValues(alpha: 0.22),
                        Colors.white.withValues(alpha: 0.02),
                      ],
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                bottom: 0,
                start: 16,
                end: 16,
                height: 2,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.black.withValues(alpha: 0.0),
                        Colors.black.withValues(alpha: 0.62),
                        Colors.black.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(11),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            widget.iconColor.withValues(alpha: 0.24),
                            widget.iconColor.withValues(alpha: 0.08),
                          ],
                        ),
                      ),
                      child: Icon(widget.icon, size: 16, color: widget.iconColor),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: 0.0, end: widget.value),
                            duration: const Duration(milliseconds: 520),
                            curve: _ease,
                            builder: (_, v, __) => Text(
                              widget.fmt(v),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _numStyle(18.5, c: Colors.white, w: FontWeight.w700),
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            widget.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _ui(10.5, c: const Color(0xFFB5A1AA), w: FontWeight.w400),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      CupertinoIcons.chevron_right,
                      size: 13,
                      color: _hover ? Colors.white.withValues(alpha: 0.72) : Colors.white.withValues(alpha: 0.28),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Stage Pills & Search Bar ─────────────────────────
class _StageFilterBar extends StatelessWidget {
  const _StageFilterBar({
    required this.items,
    required this.labels,
    required this.counts,
    required this.value,
    required this.onChanged,
  });

  final List<String> items;
  final Map<String, String> labels;
  final Map<String, int> counts;
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            _StagePill(
              itemKey: items[i],
              label: labels[items[i]] ?? items[i],
              count: counts[items[i]] ?? 0,
              selected: value == items[i],
              onTap: () => onChanged(items[i]),
            ),
            if (i != items.length - 1) const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }
}

class _StagePill extends StatefulWidget {
  const _StagePill({
    required this.itemKey,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String itemKey;
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_StagePill> createState() => _StagePillState();
}

class _StagePillState extends State<_StagePill> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final isActiveTab = widget.itemKey == 'active';
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _fast,
          curve: _ease,
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            gradient: widget.selected
                ? const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFE11D48), Color(0xFF880D2C)],
            )
                : null,
            color: widget.selected
                ? null
                : (_hover ? Colors.white.withValues(alpha: 0.06) : const Color(0xFF14070C).withValues(alpha: 0.55)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.label,
                style: _ui(
                  11,
                  c: widget.selected ? Colors.white : const Color(0xFFCEC0C6),
                  w: widget.selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              const SizedBox(width: 5),
              if (widget.selected && isActiveTab)
                Container(
                  width: 5,
                  height: 5,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.white),
                ),
              Text(
                '${widget.count}',
                style: _numStyle(
                  10,
                  c: widget.selected ? Colors.white.withValues(alpha: 0.92) : const Color(0xFF8E7A83),
                  w: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchAndFilterBox extends StatelessWidget {
  const _SearchAndFilterBox({
    required this.query,
    required this.activeFiltersCount,
    required this.onQueryChanged,
    required this.onToggleFilters,
  });

  final String query;
  final int activeFiltersCount;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onToggleFilters;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SmoothGlass(
          radius: 15,
          blur: 14,
          tint: const Color(0xFF14070C).withValues(alpha: 0.62),
          child: SizedBox(
            width: 230,
            height: 32,
            child: TextField(
              onChanged: onQueryChanged,
              cursorColor: _crimsonBright,
              style: _ui(11, c: Colors.white),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: tr('Search code, plate, customer...'),
                hintStyle: _ui(10.5, c: const Color(0xFF8E7A83)),
                prefixIcon: const Icon(CupertinoIcons.search, size: 13, color: Color(0xFF9C8891)),
                prefixIconConstraints: const BoxConstraints(minWidth: 32),
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
        ),
        const SizedBox(width: 7),
        GestureDetector(
          onTap: onToggleFilters,
          child: _SmoothGlass(
            radius: 10,
            blur: 14,
            tint: activeFiltersCount > 0
                ? _crimsonBright.withValues(alpha: 0.24)
                : const Color(0xFF14070C).withValues(alpha: 0.62),
            child: SizedBox(
              width: 32,
              height: 32,
              child: Icon(
                CupertinoIcons.slider_horizontal_3,
                size: 14,
                color: activeFiltersCount > 0 ? Colors.white : const Color(0xFFCBBBC2),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ───────────────────────── Wide Slim Horizontal Job Order Row Card ─────────────────────────
class _JobOrderRowCard extends StatefulWidget {
  const _JobOrderRowCard({super.key, required this.job});
  final AppJobOrder job;

  @override
  State<_JobOrderRowCard> createState() => _JobOrderRowCardState();
}

class _JobOrderRowCardState extends State<_JobOrderRowCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final j = widget.job;
    final st = _stageOf(j.stage);
    final closed = _isClosed(j);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: () => _showDetail(context, j.id),
        child: AnimatedContainer(
          duration: _fast,
          curve: _ease,
          transform: Matrix4.translationValues(0.0, _hover ? -1.0 : 0.0, 0.0),
          child: _SmoothGlass(
            radius: 14,
            blur: 14,
            tint: _hover
                ? const Color(0xFF210A12).withValues(alpha: 0.72)
                : const Color(0xFF13060B).withValues(alpha: 0.64),
            child: Stack(
              children: [
                PositionedDirectional(
                  start: 0,
                  top: 9,
                  bottom: 9,
                  child: AnimatedContainer(
                    duration: _med,
                    curve: _ease,
                    width: 3,
                    decoration: BoxDecoration(
                      color: st.color,
                      borderRadius: const BorderRadius.horizontal(right: Radius.circular(3)),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8.5),
                  child: LayoutBuilder(
                    builder: (context, c) => c.maxWidth >= 860 ? _wideRow(j, st, closed) : _compactRow(j, st, closed),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _wideRow(AppJobOrder j, _Stage st, bool closed) {
    return Row(
      children: [
        AnimatedContainer(
          duration: _med,
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: st.color.withValues(alpha: 0.14),
          ),
          child: Icon(st.icon, size: 13.5, color: st.color),
        ),
        const SizedBox(width: 11),
        SizedBox(
          width: 96,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      j.code.isEmpty ? '—' : j.code,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _numStyle(11, c: const Color(0xFFFF4D79), w: FontWeight.w700),
                    ),
                  ),
                  if (j.priority) ...[
                    const SizedBox(width: 4),
                    const Icon(CupertinoIcons.flag_fill, size: 10, color: _crimsonBright),
                  ],
                ],
              ),
              const SizedBox(height: 1),
              Text(
                closed ? 'took ${_dur(_totalMin(j))}' : 'open ${_dur(_totalMin(j))}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _numStyle(9.5, c: const Color(0xFF9C8891), w: FontWeight.w400),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      j.vehicleLabel.isEmpty ? 'Vehicle' : j.vehicleLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _ui(11.5, c: Colors.white, w: FontWeight.w600),
                    ),
                  ),
                  if (j.waitingParts) ...[
                    const SizedBox(width: 6),
                    const _Badge(label: 'Parts', color: _amberStage, icon: CupertinoIcons.cube_box),
                  ],
                  if (closed) ...[
                    const SizedBox(width: 6),
                    JobInvoiceBadge(job: j),
                  ],
                ],
              ),
              const SizedBox(height: 1),
              Text(
                [
                  if (j.plate.isNotEmpty) j.plate,
                  if (j.customerName.isNotEmpty) j.customerName,
                ].join('  ·  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _ui(10, c: const Color(0xFF9E8A93), w: FontWeight.w400),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 3,
          child: j.technician.isEmpty
              ? Text('Unassigned', maxLines: 1, overflow: TextOverflow.ellipsis, style: _ui(10.5, c: const Color(0xFF7D6B73)))
              : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Avatar(j.technician, size: 22),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  j.technician,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ui(10.5, c: const Color(0xFFD9C9D0), w: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 142,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _SegmentedTaskBar(
                total: math.max(1, j.tasks.length),
                done: j.doneTasks,
                hasTasks: j.tasks.isNotEmpty,
                color: st.color,
              ),
              const SizedBox(height: 4),
              Text(
                j.tasks.isEmpty ? 'No checklist' : '${j.doneTasks} / ${j.tasks.length} tasks',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _numStyle(9.5, c: const Color(0xFF9E8A93), w: FontWeight.w400),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 74,
          child: closed ? const SizedBox.shrink() : _StageTime(j),
        ),
        SizedBox(
          width: 96,
          child: Text(
            Fmt.egp(j.price),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: _numStyle(11, c: Colors.white, w: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 98,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: AnimatedSwitcher(
              duration: _fast,
              child: _StagePillBadge(key: ValueKey(st.key), stage: st),
            ),
          ),
        ),
        const SizedBox(width: 6),
        const SizedBox(
          width: 22,
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Icon(CupertinoIcons.chevron_right, size: 13, color: Color(0xFF9A868F)),
          ),
        ),
      ],
    );
  }

  Widget _compactRow(AppJobOrder j, _Stage st, bool closed) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                color: st.color.withValues(alpha: 0.14),
              ),
              child: Icon(st.icon, size: 12, color: st.color),
            ),
            const SizedBox(width: 8),
            Text(j.code.isEmpty ? '—' : j.code, style: _numStyle(11, c: const Color(0xFFFF4D79), w: FontWeight.w700)),
            if (j.priority) ...[const SizedBox(width: 4), const Icon(CupertinoIcons.flag_fill, size: 10, color: _crimsonBright)],
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                j.vehicleLabel.isEmpty ? 'Vehicle' : j.vehicleLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _ui(11.5, c: Colors.white, w: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            _StagePillBadge(stage: st),
            const SizedBox(width: 4),
            const Icon(CupertinoIcons.chevron_right, size: 12, color: Color(0xFF9A868F)),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                [
                  if (j.plate.isNotEmpty) j.plate,
                  if (j.customerName.isNotEmpty) j.customerName,
                ].join('  ·  '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _ui(10, c: const Color(0xFF9E8A93)),
              ),
            ),
            if (j.technician.isNotEmpty) ...[
              const SizedBox(width: 8),
              _Avatar(j.technician, size: 18),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  j.technician,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ui(10, c: const Color(0xFFD2C2C9)),
                ),
              ),
            ],
            const SizedBox(width: 10),
            Text(Fmt.egp(j.price), style: _numStyle(10.5, c: Colors.white, w: FontWeight.w600)),
          ],
        ),
      ],
    );
  }
}

class _SegmentedTaskBar extends StatelessWidget {
  const _SegmentedTaskBar({
    required this.total,
    required this.done,
    required this.hasTasks,
    required this.color,
  });

  final int total;
  final int done;
  final bool hasTasks;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final safeTotal = math.max(1, total);
    final safeDone = done.clamp(0, safeTotal);
    final segments = hasTasks ? safeTotal.clamp(1, 5) : 5;
    final activeCount = hasTasks ? ((safeDone / safeTotal) * segments).round().clamp(0, segments) : 0;

    return Row(
      children: [
        for (var i = 0; i < segments; i++)
          Expanded(
            child: AnimatedContainer(
              duration: _med,
              curve: _ease,
              height: 3.5,
              margin: EdgeInsets.only(right: i == segments - 1 ? 0 : 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(2),
                color: i < activeCount ? color : Colors.white.withValues(alpha: 0.14),
              ),
            ),
          ),
      ],
    );
  }
}

class _StageTime extends StatelessWidget {
  const _StageTime(this.j);
  final AppJobOrder j;

  @override
  Widget build(BuildContext context) {
    final m = math.max(0, j.stageMinutes);
    final c = m > 480 ? const Color(0xFFFF4D79) : (m > 240 ? _amberStage : const Color(0xFFA9959E));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(CupertinoIcons.clock, size: 10.5, color: c),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            _dur(m),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _numStyle(10, c: c, w: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}

class _StagePillBadge extends StatelessWidget {
  const _StagePillBadge({super.key, required this.stage});
  final _Stage stage;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: 9),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: stage.color.withValues(alpha: 0.18),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(stage.icon, size: 10.5, color: stage.color),
          const SizedBox(width: 5),
          Text(
            stage.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _ui(10, c: stage.color, w: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Dynamic Pagination Bottom Bar ─────────────────────────
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.page,
    required this.totalPages,
    required this.totalItems,
    this.onPrev,
    this.onNext,
  });

  final int page;
  final int totalPages;
  final int totalItems;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final nowTime = Fmt.time(DateTime.now());
    return Row(
      children: [
        Expanded(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 5.5,
                height: 5.5,
                decoration: const BoxDecoration(shape: BoxShape.circle, color: _crimsonBright),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  'Last updated: Today, $nowTime',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ui(10, c: const Color(0xFF9C8891), w: FontWeight.w400),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (totalItems > 0) ...[
              Text(
                '$page / $totalPages',
                style: _numStyle(10, c: const Color(0xFF8E7A83), w: FontWeight.w500),
              ),
              const SizedBox(width: 8),
            ],
            _PageNavButton(icon: CupertinoIcons.chevron_left, onTap: onPrev),
            const SizedBox(width: 6),
            AnimatedSwitcher(
              duration: _fast,
              child: Container(
                key: ValueKey(page),
                width: 24,
                height: 24,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFE11D48), Color(0xFF880D2C)],
                  ),
                ),
                child: Text('$page', style: _numStyle(10.5, c: Colors.white, w: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 6),
            _PageNavButton(icon: CupertinoIcons.chevron_right, onTap: onNext),
          ],
        ),
      ],
    );
  }
}

class _PageNavButton extends StatelessWidget {
  const _PageNavButton({required this.icon, this.onTap});
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: onTap != null ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          duration: _fast,
          opacity: onTap == null ? 0.32 : 1.0,
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(7),
              color: Colors.white.withValues(alpha: 0.06),
            ),
            child: Icon(icon, size: 11, color: const Color(0xFFD6C4CC)),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Detail Dialog ─────────────────────────
class _DetailDialog extends ConsumerStatefulWidget {
  const _DetailDialog({required this.id, required this.host});
  final String id;
  final BuildContext host;

  @override
  ConsumerState<_DetailDialog> createState() => _DetailDialogState();
}

class _DetailDialogState extends ConsumerState<_DetailDialog> {
  AppJobOrder? _last;
  bool _seeded = false;
  bool _showAllTimeline = false;

  final _taskC = TextEditingController();
  final _partName = TextEditingController();
  final _partQty = TextEditingController(text: '1');
  final _partPrice = TextEditingController();
  final _apName = TextEditingController();
  final _apPrice = TextEditingController();
  final _apDisc = TextEditingController();
  final _laborC = TextEditingController();
  final _techC = TextEditingController();
  final _notesC = TextEditingController();
  final _partSearchC = TextEditingController();

  AppProduct? _selectedInventoryProduct;

  @override
  void dispose() {
    _taskC.dispose();
    _partName.dispose();
    _partQty.dispose();
    _partPrice.dispose();
    _apName.dispose();
    _apPrice.dispose();
    _apDisc.dispose();
    _laborC.dispose();
    _techC.dispose();
    _notesC.dispose();
    _partSearchC.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f, {String? title, String message = ''}) async {
    try {
      await f();
      if (!mounted) return;
      if (title != null) Toast.show(context, title: title, message: message);
    } catch (e) {
      if (!mounted) return;
      Toast.show(context, title: 'Could not update', message: '$e', tone: StatusTone.warning);
    }
  }

  JobOrderActions get _actions => ref.read(jobOrderActionsProvider);

  Future<void> _addTask(AppJobOrder j) async {
    final t = _taskC.text.trim();
    if (t.isEmpty) return;
    _taskC.clear();
    await _run(() => _actions.addTask(j, t));
  }

  Future<void> _addPart(AppJobOrder j) async {
    final name = _partName.text.trim();
    if (name.isEmpty) return;
    final qty = math.max(1, int.tryParse(_partQty.text.trim()) ?? 1);
    final price = _parseD(_partPrice.text);

    final selectedProd = _selectedInventoryProduct;
    if (selectedProd != null && selectedProd.stock < qty) {
      Toast.show(
        context,
        title: 'Insufficient stock',
        message: 'Only ${_num(selectedProd.stock)} ${selectedProd.unit} available in inventory.',
        tone: StatusTone.warning,
      );
      return;
    }

    _partName.clear();
    _partPrice.clear();
    _partQty.text = '1';
    _partSearchC.clear();
    setState(() => _selectedInventoryProduct = null);

    await _run(() async {
      // Parça + stok düşümü + stok hareketi tek atomik işlemde
      await _actions.addPartWithStock(j, name: name, qty: qty, unitPrice: price, product: selectedProd);
    }, title: 'Part added', message: '${j.code} · $name ×$qty');
  }

  /// Barkod okutuldu: Product Action Wizard bu iş emri bağlamında açılır.
  void _onScan(String code) {
    final j = _last;
    if (j == null) return;
    handleScannedBarcode(context, ref, code, ScanContext.jobOrderDetail(job: j, onAddToJob: _addScannedPart));
  }

  /// Sihirbazdan onaylanan ürün: MEVCUT "Add Part from Inventory" alanları doldurulur ve MEVCUT
  /// [_addPart] çağrılır (aynı stok kontrolü, aynı tek atomik addPartWithStock — ikinci bir stok
  /// düşüm yolu yoktur).
  Future<void> _addScannedPart(AppProduct p, int qty, double unitPrice) async {
    final j = _last;
    if (j == null || !mounted) return;
    setState(() {
      _selectedInventoryProduct = p;
      _partSearchC.text = p.name;
      _partName.text = p.name;
      _partQty.text = '$qty';
      _partPrice.text = unitPrice > 0 ? _num(unitPrice) : '';
    });
    await _addPart(j);
  }

  Future<void> _requestApproval(AppJobOrder j) async {
    final name = _apName.text.trim();
    final price = _parseD(_apPrice.text);
    final disc = int.tryParse(_apDisc.text.trim()) ?? 0;
    if (name.isEmpty || price <= 0) {
      Toast.show(
        context,
        title: 'Missing details',
        message: 'Enter the extra service name and a price.',
        tone: StatusTone.warning,
      );
      return;
    }
    _apName.clear();
    _apPrice.clear();
    _apDisc.clear();
    await _run(
      () => _actions.requestApproval(j, serviceName: name, basePrice: price, discountPercent: disc),
      title: 'Approval requested',
      message: '${j.code} · $name',
    );
  }

  Future<void> _removePart(AppJobOrder j, AppJobPart part) async {
    final products = ref.read(inventoryProvider).asData?.value ?? const <AppProduct>[];
    AppProduct? matchingProduct;
    // Önce parçaya kayıtlı ürün kimliği, yoksa (eski kayıtlar) isim eşleşmesi
    if (part.productId.isNotEmpty) {
      for (final p in products) {
        if (p.id == part.productId) {
          matchingProduct = p;
          break;
        }
      }
    }
    if (matchingProduct == null) {
      for (final p in products) {
        if (p.name.trim().toLowerCase() == part.name.trim().toLowerCase()) {
          matchingProduct = p;
          break;
        }
      }
    }

    await _run(() async {
      // Parça silme + stok iadesi: tekrar çağrılsa bile ikinci kez iade yapılmaz
      await _actions.removePartWithStock(j, part, productId: matchingProduct?.id ?? '');
    }, title: 'Part removed', message: '${j.code} · ${part.name}');
  }

  Future<void> _saveLabor(AppJobOrder j) =>
      _run(() => _actions.setLabor(j, _parseD(_laborC.text)), title: 'Labor updated', message: j.code);

  Future<void> _saveTech(AppJobOrder j) async {
    final t = _techC.text.trim();
    await _run(() => _actions.setTechnician(j.id, t),
        title: t.isEmpty ? 'Technician removed' : 'Assigned', message: '${j.code}${t.isEmpty ? '' : ' · $t'}');
  }

  Future<void> _saveNotes(AppJobOrder j) =>
      _run(() => _actions.setNotes(j.id, _notesC.text.trim()), title: 'Notes saved', message: j.code);

  Future<void> _delete(AppJobOrder j) async {
    final actions = _actions;
    final host = widget.host;
    Navigator.of(context).pop();
    try {
      await actions.delete(j.id);
      if (host.mounted) Toast.show(host, title: 'Job order deleted', message: j.code, tone: StatusTone.warning);
    } catch (e) {
      if (host.mounted) Toast.show(host, title: 'Could not delete', message: '$e', tone: StatusTone.warning);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];
    for (final e in list) {
      if (e.id == widget.id) {
        _last = e;
        break;
      }
    }
    final j = _last;
    if (j == null) return const SizedBox.shrink();

    if (!_seeded) {
      _seeded = true;
      _laborC.text = j.laborCost > 0 ? _num(j.laborCost) : '';
      _techC.text = j.technician;
      _notesC.text = j.notes;
    }

    final idx = _stageIndex(j.stage);
    final st = _stageOf(j.stage);
    final closed = _isClosed(j);
    final techs = <String>{...list.map((e) => e.technician)}.where((t) => t.trim().isNotEmpty).take(8).toList();

    return BarcodeScanScope(
      captureWhileTyping: true,
      onScan: _onScan,
      child: _DialogShell(
      maxWidth: 920,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 14, 0),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: st.color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)),
                  child: Icon(CupertinoIcons.car_detailed, size: 18, color: st.color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(j.code.isEmpty ? '—' : j.code, style: _numStyle(11, c: const Color(0xFFFF4D79), w: FontWeight.w700)),
                          if (j.priority) const _Badge(label: 'Priority', color: _crimsonBright, icon: CupertinoIcons.flag_fill),
                          if (j.waitingParts) const _Badge(label: 'Waiting parts', color: _amberStage, icon: CupertinoIcons.cube_box),
                          if (j.bookingId.isNotEmpty) const _Badge(label: 'From booking', color: _cyanStage, icon: CupertinoIcons.calendar),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(j.vehicleLabel.isEmpty ? 'Vehicle' : j.vehicleLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: _display(16, w: FontWeight.w700)),
                      Text(
                        [
                          if (j.plate.isNotEmpty) j.plate,
                          if (j.customerName.isNotEmpty) j.customerName,
                          if (j.customerPhone.isNotEmpty) j.customerPhone,
                        ].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ui(10.5, c: const Color(0xFF9E8A93)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _StagePillBadge(stage: st),
                const SizedBox(width: 6),
                const _CloseX(),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: _StageStepper(
              index: idx,
              onSelect: (s) {
                if (s.key == j.stage.trim().toLowerCase()) return;
                _moveTo(context, _actions, j, s);
              },
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
            child: LayoutBuilder(builder: (context, c) {
              final wide = c.maxWidth >= 720;
              final metrics = [
                _Metric(label: closed ? 'Duration' : 'In stage', value: closed ? _dur(_totalMin(j)) : _dur(j.stageMinutes), color: st.color),
                _Metric(label: 'Open for', value: _dur(_totalMin(j)), color: Colors.white),
                _Metric(label: 'Tasks', value: j.tasks.isEmpty ? '—' : '${j.doneTasks}/${j.tasks.length}', color: _jadeStage),
                _Metric(label: 'Total', value: Fmt.egp(j.price), color: _amberStage, mono: true),
              ];
              final metricsRow = wide
                  ? Row(children: [
                for (var i = 0; i < metrics.length; i++) ...[
                  Expanded(child: metrics[i]),
                  if (i != metrics.length - 1) const SizedBox(width: 10),
                ],
              ])
                  : Wrap(spacing: 10, runSpacing: 10, children: [
                for (final m in metrics) SizedBox(width: math.max(0.0, (c.maxWidth - 10) / 2), child: m),
              ]);

              final intake = _intakePanel(j);
              final workshop = _workshopPanel(j, techs);
              final checklist = _checklistPanel(j, st);
              final parts = _partsPanel(j);
              // Walk-in jobs (no customer account) can't receive approval requests.
              final Widget? approvals = j.ownerId.isEmpty ? null : _approvalsPanel(j);
              final timeline = _timelinePanel(j);
              final notes = _notesPanel(j);

              final cols = wide
                  ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 6, child: _stack([checklist, if (approvals != null) approvals, parts, notes])),
                  const SizedBox(width: 12),
                  Expanded(flex: 5, child: _stack([intake, workshop, JobBillingPanel(job: j), timeline])),
                ],
              )
                  : _stack([intake, workshop, JobBillingPanel(job: j), checklist, if (approvals != null) approvals, parts, timeline, notes]);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [metricsRow, const SizedBox(height: 12), cols],
              );
            }),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 10,
              children: [
                _DeleteInline(onConfirm: () => _delete(j)),
                _footerActions(j, idx, closed),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _footerActions(AppJobOrder j, int idx, bool closed) {
    if (idx < 0 || idx >= _stages.length) return const SizedBox.shrink();
    final btns = <Widget>[];
    if (closed) {
      if (idx > 0) {
        btns.add(_Btn(
          label: 'Reopen',
          icon: CupertinoIcons.arrow_counterclockwise,
          color: _amberStage,
          onTap: () => _moveTo(context, _actions, j, _stages[idx - 1]),
        ));
      }
    } else {
      if (idx > 0) {
        btns.add(_Btn(
          label: 'Back to ${_stages[idx - 1].label}',
          icon: CupertinoIcons.arrow_counterclockwise,
          color: const Color(0xFF9E8A93),
          onTap: () => _moveTo(context, _actions, j, _stages[idx - 1]),
        ));
      }
      if (idx + 1 < _stages.length) {
        final next = _stages[idx + 1];
        final deliver = next.key == _closedKey;
        btns.add(_Btn(
          label: deliver ? 'Deliver vehicle' : 'Move to ${next.label}',
          icon: CupertinoIcons.arrow_right,
          color: deliver ? _jadeStage : next.color,
          filled: true,
          onTap: () => _moveTo(context, _actions, j, next),
        ));
      }
    }
    return Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: btns);
  }

  Widget _stack(List<Widget> items) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          items[i],
          if (i != items.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _intakePanel(AppJobOrder j) {
    return _Panel(
      title: 'Vehicle intake',
      icon: CupertinoIcons.car_detailed,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 10,
            children: [
              _KV('Plate', j.plate.isEmpty ? '—' : j.plate, mono: true),
              _KV('Mileage in', j.mileageIn > 0 ? '${j.mileageIn} km' : '—', mono: true),
              _KV('Service', j.service.isEmpty ? '—' : j.service),
              _KV('Estimate', j.estimateHours > 0 ? _hLabel(j.estimateHours) : '—', mono: true),
              _KV('Opened', j.createdAt > 0 ? Fmt.dateTime(DateTime.fromMillisecondsSinceEpoch(j.createdAt)) : '—'),
              if (j.branch.isNotEmpty) _KV('Branch', j.branch),
            ],
          ),
          const SizedBox(height: 12),
          _FuelBar(level: j.fuel),
          if (j.complaint.isNotEmpty) ...[
            const SizedBox(height: 12),
            const _Label('Customer complaint'),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _amberStage.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(j.complaint, style: _ui(11, h: 1.4)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _workshopPanel(AppJobOrder j, List<String> techs) {
    return _Panel(
      title: 'Workshop',
      icon: CupertinoIcons.wrench_fill,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Label('Technician'),
          Row(
            children: [
              Expanded(
                child: _Field(
                  controller: _techC,
                  hint: 'Assign technician',
                  icon: CupertinoIcons.person,
                  onSubmitted: (_) => BarcodeScanner.suppressSubmit ? null : _saveTech(j),
                ),
              ),
              const SizedBox(width: 8),
              _Btn(label: 'Assign', onTap: () => _saveTech(j)),
            ],
          ),
          if (techs.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in techs)
                  _PickChip(
                    label: t,
                    selected: j.technician == t,
                    onTap: () {
                      _techC.text = t;
                      _saveTech(j);
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          _SwitchRow(
            icon: CupertinoIcons.flag_fill,
            title: 'Priority',
            subtitle: 'Pinned to the top of the queue',
            color: _crimsonBright,
            value: j.priority,
            onChanged: (v) => _run(() => _actions.setPriority(j.id, v)),
          ),
          const SizedBox(height: 8),
          _SwitchRow(
            icon: CupertinoIcons.cube_box,
            title: 'Waiting for parts',
            subtitle: 'Flags the vehicle as blocked',
            color: _amberStage,
            value: j.waitingParts,
            onChanged: (v) => _run(() => _actions.setWaitingParts(j.id, v)),
          ),
        ],
      ),
    );
  }

  Widget _checklistPanel(AppJobOrder j, _Stage st) {
    return _Panel(
      title: 'Checklist',
      icon: CupertinoIcons.list_bullet,
      trailing: Text(j.tasks.isEmpty ? '' : '${j.doneTasks}/${j.tasks.length}', style: _numStyle(10.5, c: const Color(0xFF9E8A93))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ProgressBar(value: j.taskProgress, color: j.taskProgress >= 1 ? _jadeStage : st.color),
          const SizedBox(height: 8),
          if (j.tasks.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text('No tasks yet. Add the first step below.', style: _ui(11, c: const Color(0xFF9E8A93))),
            )
          else
            Column(
              children: [
                for (final t in j.tasks)
                  _TaskTile(
                    key: ValueKey(t.id),
                    task: t,
                    onToggle: () => _run(() => _actions.toggleTask(j.id, t.id, !t.done)),
                    onDelete: () => _run(() => _actions.removeTask(j.id, t.id)),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _Field(controller: _taskC, hint: 'Add a task', icon: CupertinoIcons.add, onSubmitted: (_) => BarcodeScanner.suppressSubmit ? null : _addTask(j)),
              ),
              const SizedBox(width: 8),
              _Btn(label: 'Add', onTap: () => _addTask(j)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _approvalsPanel(AppJobOrder j) {
    final pendingCount = j.approvals.where((a) => a.isPending && !a.isExpired).length;
    return _Panel(
      title: 'Customer approvals',
      icon: CupertinoIcons.check_mark_circled,
      trailing: pendingCount == 0
          ? null
          : Text('$pendingCount waiting', style: _numStyle(10.5, c: _amberStage)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (j.approvals.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Found extra work? Ask the customer to approve it from the app.',
                style: _ui(11, c: const Color(0xFF9E8A93)),
              ),
            )
          else
            for (final a in j.approvals)
              Padding(
                key: ValueKey('ap_${a.id}'),
                padding: const EdgeInsets.only(bottom: 6),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        a.isApproved
                            ? CupertinoIcons.checkmark_circle_fill
                            : (a.isRejected
                                ? CupertinoIcons.xmark_circle_fill
                                : CupertinoIcons.clock),
                        size: 13,
                        color: a.isApproved
                            ? _jadeStage
                            : (a.isRejected ? _crimsonBright : _amberStage),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(a.serviceName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _ui(11, c: Colors.white)),
                            Text(
                              a.isApproved
                                  ? (a.applied ? 'Approved · added to job' : 'Approved by customer')
                                  : a.isRejected
                                      ? 'Rejected by customer'
                                      : (a.isExpired ? 'Expired · no response' : 'Waiting for customer'),
                              style: _ui(9.5, c: const Color(0xFF9E8A93)),
                            ),
                          ],
                        ),
                      ),
                      Text(Fmt.egp(a.finalPrice), style: _numStyle(10.5)),
                      const SizedBox(width: 4),
                      if (a.isApproved && !a.applied)
                        GestureDetector(
                          onTap: () => _run(
                            () => _actions.applyApproval(j, a),
                            title: 'Added to job',
                            message: '${j.code} · ${a.serviceName}',
                          ),
                          child: const SizedBox(
                            width: 24,
                            height: 24,
                            child: Icon(CupertinoIcons.add_circled, size: 14, color: _jadeStage),
                          ),
                        )
                      else if (!a.isApproved || a.applied)
                        GestureDetector(
                          onTap: () => _run(() => _actions.cancelApproval(j, a.id)),
                          child: const SizedBox(
                            width: 24,
                            height: 24,
                            child: Icon(CupertinoIcons.xmark, size: 11, color: Color(0xFF9E8A93)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          const SizedBox(height: 6),
          const _Label('Request approval for extra work'),
          Row(
            children: [
              Expanded(flex: 5, child: _Field(controller: _apName, hint: 'Extra service')),
              const SizedBox(width: 6),
              SizedBox(
                width: 84,
                child: _Field(
                  controller: _apPrice,
                  hint: 'Price',
                  keyboard: const TextInputType.numberWithOptions(decimal: true),
                  formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 56,
                child: _Field(
                  controller: _apDisc,
                  hint: '% off',
                  keyboard: TextInputType.number,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                  onSubmitted: (_) => BarcodeScanner.suppressSubmit ? null : _requestApproval(j),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => _requestApproval(j),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: _crimsonBright.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(CupertinoIcons.paperplane, size: 14, color: _crimsonBright),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _partsPanel(AppJobOrder j) {
    final inventoryProducts = ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[];
    final activeProducts = inventoryProducts.where((p) => p.active).toList();

    final query = _partSearchC.text.trim().toLowerCase();
    final matchingProducts = query.isEmpty
        ? const <AppProduct>[]
        : activeProducts
        .where((p) => p.name.toLowerCase().contains(query) || p.sku.toLowerCase().contains(query) || p.brand.toLowerCase().contains(query))
        .take(5)
        .toList();

    return _Panel(
      title: 'Parts & labor',
      icon: CupertinoIcons.cube_box,
      trailing: Text(Fmt.egp(j.partsTotal), style: _numStyle(10.5, c: const Color(0xFF9E8A93))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (j.parts.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('No parts on this order yet.', style: _ui(11, c: const Color(0xFF9E8A93))),
            )
          else
            Column(
              children: [
                for (final p in j.parts)
                  Padding(
                    key: ValueKey(p.id),
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 7, 6, 7),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          const Icon(CupertinoIcons.cube_box, size: 12, color: Color(0xFF9E8A93)),
                          const SizedBox(width: 8),
                          Expanded(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ui(11, c: Colors.white))),
                          Text('×${p.qty}', style: _numStyle(10, c: const Color(0xFF9E8A93))),
                          const SizedBox(width: 10),
                          Text(Fmt.egp(p.total), style: _numStyle(10.5)),
                          const SizedBox(width: 2),
                          GestureDetector(
                            onTap: () => _removePart(j, p),
                            child: const SizedBox(width: 24, height: 24, child: Icon(CupertinoIcons.xmark, size: 11, color: Color(0xFF9E8A93))),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 6),
          const _Label('Add Part from Inventory'),
          _Field(
            controller: _partSearchC,
            hint: 'Search part by name, SKU or brand…',
            icon: CupertinoIcons.search,
            onChanged: (v) {
              setState(() {
                if (_selectedInventoryProduct != null && _selectedInventoryProduct!.name != v) {
                  _selectedInventoryProduct = null;
                }
                _partName.text = v;
              });
            },
          ),
          if (matchingProducts.isNotEmpty && _selectedInventoryProduct == null) ...[
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(
                color: const Color(0xFF1A0910),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                children: [
                  for (final prod in matchingProducts)
                    GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedInventoryProduct = prod;
                          _partName.text = prod.name;
                          _partPrice.text = prod.sellPrice > 0 ? _num(prod.sellPrice) : '';
                          _partSearchC.text = prod.name;
                        });
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(prod.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ui(11, c: Colors.white, w: FontWeight.w500)),
                                  Text(
                                    [if (prod.sku.isNotEmpty) prod.sku, if (prod.brand.isNotEmpty) prod.brand].join('  ·  '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: _ui(9.5, c: const Color(0xFF9E8A93)),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(Fmt.egp(prod.sellPrice), style: _numStyle(10.5, c: _amberStage)),
                                Text(
                                  prod.outOfStock ? 'Out of stock' : '${_num(prod.stock)} ${prod.unit} in stock',
                                  style: _ui(9.5, c: prod.outOfStock ? _crimsonBright : _jadeStage),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (_selectedInventoryProduct != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _jadeStage.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(CupertinoIcons.checkmark_circle_fill, size: 12, color: _jadeStage),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Linked: ${_selectedInventoryProduct!.name} (${_num(_selectedInventoryProduct!.stock)} ${_selectedInventoryProduct!.unit})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _ui(10.5, c: _jadeStage, w: FontWeight.w500),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setState(() {
                      _selectedInventoryProduct = null;
                      _partSearchC.clear();
                      _partName.clear();
                      _partPrice.clear();
                    }),
                    child: const Icon(CupertinoIcons.xmark, size: 11, color: Color(0xFF9E8A93)),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(flex: 5, child: _Field(controller: _partName, hint: 'Part name', onSubmitted: (_) => BarcodeScanner.suppressSubmit ? null : _addPart(j))),
              const SizedBox(width: 6),
              SizedBox(
                width: 50,
                child: _Field(
                  controller: _partQty,
                  hint: 'Qty',
                  keyboard: TextInputType.number,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                ),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 84,
                child: _Field(
                  controller: _partPrice,
                  hint: 'Price',
                  keyboard: const TextInputType.numberWithOptions(decimal: true),
                  formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  onSubmitted: (_) => BarcodeScanner.suppressSubmit ? null : _addPart(j),
                ),
              ),
              const SizedBox(width: 6),
              GestureDetector(
                onTap: () => _addPart(j),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: _crimsonBright.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(CupertinoIcons.add, size: 14, color: _crimsonBright),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const _Label('Labor'),
          Row(
            children: [
              Expanded(
                child: _Field(
                  controller: _laborC,
                  hint: '0',
                  prefix: 'EGP  ',
                  keyboard: const TextInputType.numberWithOptions(decimal: true),
                  formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  onSubmitted: (_) => BarcodeScanner.suppressSubmit ? null : _saveLabor(j),
                ),
              ),
              const SizedBox(width: 8),
              _Btn(label: 'Set', onTap: () => _saveLabor(j)),
            ],
          ),
          const SizedBox(height: 12),
          _TotalRow('Parts', j.partsTotal),
          const SizedBox(height: 4),
          _TotalRow('Labor', j.laborCost),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('TOTAL', style: _ui(9.5, c: const Color(0xFF9E8A93), ls: 1.0, w: FontWeight.w600)),
              const Spacer(),
              Text(Fmt.egp(j.price), style: _numStyle(15, c: _amberStage, w: FontWeight.w700)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _timelinePanel(AppJobOrder j) {
    var events = [...j.history];
    if (events.isEmpty && j.createdAt > 0) events = [AppJobEvent(stage: 'received', at: j.createdAt)];
    final rev = events.reversed.toList();
    final hasMore = rev.length > 3;
    final displayEvents = (_showAllTimeline || !hasMore) ? rev : rev.take(3).toList();

    return _Panel(
      title: 'Timeline',
      icon: CupertinoIcons.time,
      child: rev.isEmpty
          ? Text('No activity recorded yet.', style: _ui(11, c: const Color(0xFF9E8A93)))
          : Column(
        children: [
          for (var i = 0; i < displayEvents.length; i++)
            _TimelineRow(
              event: displayEvents[i],
              last: i == displayEvents.length - 1 && (!hasMore || _showAllTimeline),
              index: i,
              since: (i == displayEvents.length - 1 && (!hasMore || _showAllTimeline))
                  ? null
                  : (i < rev.length - 1 ? rev[i].at - rev[i + 1].at : null),
            ),
          if (hasMore) ...[
            const SizedBox(height: 6),
            Center(
              child: _MiniLink(
                _showAllTimeline ? 'Show less' : 'Show all (${rev.length} total)',
                    () => setState(() => _showAllTimeline = !_showAllTimeline),
                icon: _showAllTimeline ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down,
                color: _crimsonBright,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _notesPanel(AppJobOrder j) {
    final dirty = _notesC.text.trim() != j.notes.trim();
    return _Panel(
      title: 'Internal notes',
      icon: CupertinoIcons.doc_text,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Field(
            controller: _notesC,
            hint: 'Findings, customer approvals, hand-over remarks…',
            maxLines: 3,
            onChanged: (_) => setState(() {}),
          ),
          if (dirty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _Btn(label: 'Save notes', icon: CupertinoIcons.checkmark, filled: true, onTap: () => _saveNotes(j)),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Detail Stage Stepper & Sub-pieces ──
class _StageStepper extends StatelessWidget {
  const _StageStepper({required this.index, required this.onSelect});
  final int index;
  final ValueChanged<_Stage> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (var i = 0; i < _stages.length; i++) _cell(i)],
    );
  }

  Widget _cell(int i) {
    final s = _stages[i];
    final reached = i <= index;
    final done = i < index;
    final cur = i == index;
    final last = i == _stages.length - 1;
    return Expanded(
      child: GestureDetector(
        onTap: () => onSelect(s),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 30,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Row(
                      children: [
                        Expanded(child: i == 0 ? const SizedBox() : _Line(on: reached, color: s.color)),
                        Expanded(child: last ? const SizedBox() : _Line(on: done, color: s.color)),
                      ],
                    ),
                    AnimatedContainer(
                      duration: _med,
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: reached ? s.color.withValues(alpha: cur ? 0.25 : 0.16) : Colors.white.withValues(alpha: 0.05),
                      ),
                      child: Icon(
                        done ? CupertinoIcons.checkmark : s.icon,
                        size: 13,
                        color: reached ? s.color : const Color(0xFF7D6B73),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              Text(
                s.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _ui(10, c: cur ? Colors.white : (reached ? const Color(0xFFD6C4CC) : const Color(0xFF7D6B73)), w: cur ? FontWeight.w600 : FontWeight.w400),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.on, required this.color});
  final bool on;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 2.5,
      color: on ? color : Colors.white.withValues(alpha: 0.08),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.icon, required this.child, this.trailing});
  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.035),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 12.5, color: const Color(0xFF9E8A93)),
              const SizedBox(width: 7),
              Text(title.toUpperCase(), style: _ui(9.5, c: const Color(0xFF9E8A93), ls: 1.0, w: FontWeight.w600)),
              const Spacer(),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.color, this.mono = false});
  final String label;
  final String value;
  final Color color;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: _ui(9, c: const Color(0xFF9E8A93), ls: 0.9)),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mono ? _numStyle(14, c: color, w: FontWeight.w700) : _display(15, c: color, w: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _KV extends StatelessWidget {
  const _KV(this.label, this.value, {this.mono = false});
  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 128,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: _ui(9, c: const Color(0xFF9E8A93), ls: 0.9)),
          const SizedBox(height: 3),
          Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: mono ? _numStyle(11.5) : _ui(11.5, c: Colors.white)),
        ],
      ),
    );
  }
}

class _FuelBar extends StatelessWidget {
  const _FuelBar({required this.level});
  final int level;

  @override
  Widget build(BuildContext context) {
    final safeLevel = level.clamp(0, 100);
    final v = safeLevel / 100.0;
    final color = safeLevel <= 25 ? _crimsonBright : (safeLevel <= 50 ? _amberStage : _jadeStage);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('FUEL LEVEL', style: _ui(9, c: const Color(0xFF9E8A93), ls: 0.9)),
            const Spacer(),
            Text('$safeLevel%', style: _numStyle(10, c: color)),
          ],
        ),
        const SizedBox(height: 5),
        _ProgressBar(value: v, color: color),
      ],
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final safeVal = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 5,
        child: Stack(
          children: [
            Container(color: Colors.white.withValues(alpha: 0.08)),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(end: safeVal),
              duration: _med,
              curve: _ease,
              builder: (_, t, __) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: t,
                child: Container(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({super.key, required this.task, required this.onToggle, required this.onDelete});
  final AppJobTask task;
  final VoidCallback onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final done = task.done;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: GestureDetector(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: [
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: done ? _jadeStage : Colors.white.withValues(alpha: 0.06),
                ),
                child: done ? const Icon(CupertinoIcons.checkmark, size: 11, color: _ink) : null,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  task.title,
                  style: _ui(11.5, c: done ? const Color(0xFF7D6B73) : Colors.white).copyWith(
                    decoration: done ? TextDecoration.lineThrough : TextDecoration.none,
                  ),
                ),
              ),
              GestureDetector(
                onTap: onDelete,
                child: const SizedBox(width: 24, height: 24, child: Icon(CupertinoIcons.xmark, size: 11, color: Color(0xFF7D6B73))),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow(this.label, this.value);
  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(label, style: _ui(11, c: const Color(0xFF9E8A93))),
        const Spacer(),
        Text(Fmt.egp(value), style: _numStyle(11)),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.event, required this.last, required this.index, this.since});
  final AppJobEvent event;
  final bool last;
  final int index;
  final int? since;

  @override
  Widget build(BuildContext context) {
    final s = _stageOf(event.stage);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 16,
            child: Column(
              children: [
                const SizedBox(height: 4),
                Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: s.color)),
                if (!last) Expanded(child: Container(width: 1.5, color: Colors.white.withValues(alpha: 0.09))),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.label, style: _ui(11.5, c: Colors.white, w: FontWeight.w500)),
                  const SizedBox(height: 1),
                  Text(
                    [
                      if (event.at > 0) Fmt.dateTime(DateTime.fromMillisecondsSinceEpoch(event.at)),
                      if (since != null && since! > 0) 'after ${_dur(since! ~/ 60000)}',
                    ].join('  ·  '),
                    style: _numStyle(9.5, c: const Color(0xFF9E8A93)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.icon, required this.title, required this.subtitle, required this.color, required this.value, required this.onChanged});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: value ? color.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            Icon(icon, size: 13.5, color: value ? color : const Color(0xFF9E8A93)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _ui(11.5, c: Colors.white, w: FontWeight.w500)),
                  Text(subtitle, style: _ui(10, c: const Color(0xFF9E8A93))),
                ],
              ),
            ),
            CupertinoSwitch(value: value, activeTrackColor: color, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

class _DeleteInline extends StatefulWidget {
  const _DeleteInline({required this.onConfirm});
  final Future<void> Function() onConfirm;

  @override
  State<_DeleteInline> createState() => _DeleteInlineState();
}

class _DeleteInlineState extends State<_DeleteInline> {
  bool _ask = false;

  @override
  Widget build(BuildContext context) {
    return _ask
        ? Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Delete permanently?', style: _ui(11, c: _crimsonBright)),
        const SizedBox(width: 6),
        _MiniLink('Keep', () => setState(() => _ask = false)),
        _MiniLink('Delete', () => widget.onConfirm(), color: _crimsonBright),
      ],
    )
        : _MiniLink('Delete job order', () => setState(() => _ask = true), icon: CupertinoIcons.trash);
  }
}

class _MiniLink extends StatelessWidget {
  const _MiniLink(this.label, this.onTap, {this.color, this.icon});
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? const Color(0xFF9E8A93);
    return GestureDetector(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 12, color: c), const SizedBox(width: 5)],
            Text(label, style: _ui(11, c: c, w: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Create Dialog ─────────────────────────
class _CreateDialog extends ConsumerStatefulWidget {
  const _CreateDialog();

  @override
  ConsumerState<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends ConsumerState<_CreateDialog> {
  final _customerQ = TextEditingController();
  final _service = TextEditingController();
  final _complaint = TextEditingController();
  final _tech = TextEditingController();
  final _labor = TextEditingController();
  final _mileage = TextEditingController();
  final _notes = TextEditingController();
  final _taskC = TextEditingController();

  int? _mode;
  int _curMode = 1;
  AppAppointment? _appt;
  AppCustomer? _customer;
  AppVehicle? _vehicle;
  double _hours = 2.0;
  int _fuel = 50;
  bool _priority = false;
  final List<String> _tasks = [..._defaultTasks];
  String? _error;

  @override
  void dispose() {
    _customerQ.dispose();
    _service.dispose();
    _complaint.dispose();
    _tech.dispose();
    _labor.dispose();
    _mileage.dispose();
    _notes.dispose();
    _taskC.dispose();
    super.dispose();
  }

  void _pickAppt(AppAppointment a) {
    setState(() {
      if (_appt?.id == a.id) {
        _appt = null;
      } else {
        _appt = a;
        if (_service.text.trim().isEmpty) _service.text = a.service;
        if (_tech.text.trim().isEmpty) _tech.text = a.technician;
        if (_labor.text.trim().isEmpty && a.price > 0) _labor.text = _num(a.price);
        if (_complaint.text.trim().isEmpty) _complaint.text = a.notes;
        _error = null;
      }
    });
  }

  void _pickCustomer(AppCustomer c, List<AppVehicle> vehicles) {
    final mine = vehicles.where((v) => v.ownerId == c.id).toList();
    setState(() {
      _customer = c;
      _customerQ.clear();
      _vehicle = mine.length == 1 ? mine.first : null;
      if (_vehicle != null && _vehicle!.mileage > 0) _mileage.text = '${_vehicle!.mileage}';
      _error = null;
    });
  }

  void _addCustomTask() {
    final t = _taskC.text.trim();
    if (t.isEmpty) return;
    setState(() {
      if (!_tasks.contains(t)) _tasks.add(t);
      _taskC.clear();
    });
  }

  Future<void> _submit() async {
    final service = _service.text.trim();
    String customerId;
    String customerName;
    String customerPhone;
    var vehicleId = '';
    var vehicleLabel = '';
    var plate = '';
    var bookingId = '';
    var branch = '';

    if (_curMode == 0) {
      final a = _appt;
      if (a == null) {
        setState(() => _error = 'Pick a confirmed booking, or switch to Walk-in.');
        return;
      }
      customerId = a.customerId;
      customerName = a.customerName;
      customerPhone = a.customerPhone;
      vehicleId = a.vehicleId;
      vehicleLabel = a.vehicleLabel;
      plate = a.plate;
      bookingId = a.id;
      branch = a.branch;
    } else {
      final c = _customer;
      final v = _vehicle;
      if (c == null) {
        setState(() => _error = 'Choose a customer first.');
        return;
      }
      if (v == null) {
        setState(() => _error = 'Pick the vehicle being checked in. Add one from Customers if none exist.');
        return;
      }
      customerId = c.id;
      customerName = c.name;
      customerPhone = c.phone;
      vehicleId = v.id;
      vehicleLabel = v.name;
      plate = v.plate;
    }

    if (service.isEmpty) {
      setState(() => _error = 'Enter or pick the requested service.');
      return;
    }

    final jobs = ref.read(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];
    final existingMax = jobs.fold<int>(0, (m, j) => math.max(m, _codeNum(j.code)));

    try {
      final code = await ref.read(jobOrderActionsProvider).create(
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        vehicleId: vehicleId,
        vehicleLabel: vehicleLabel,
        plate: plate,
        bookingId: bookingId,
        service: service,
        complaint: _complaint.text.trim(),
        technician: _tech.text.trim(),
        priority: _priority,
        estimateHours: _hours,
        laborCost: _parseD(_labor.text),
        mileage: int.tryParse(_mileage.text.trim()) ?? 0,
        fuel: _fuel,
        branch: branch,
        notes: _notes.text.trim(),
        tasks: _tasks,
        existingMax: existingMax,
      );
      if (!mounted) return;
      Toast.show(context, title: 'Job order opened', message: '$code · ${plate.isEmpty ? vehicleLabel : plate}');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final customers = ref.watch(customersProvider).asData?.value ?? const <AppCustomer>[];
    final vehicles = ref.watch(vehiclesProvider).asData?.value ?? const <AppVehicle>[];
    final appts = ref.watch(appointmentsProvider).asData?.value ?? const <AppAppointment>[];
    final jobs = ref.watch(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final taken = jobs.map((j) => j.bookingId).where((e) => e.isNotEmpty).toSet();
    final candidates = appts
        .where((a) =>
    a.status == 'confirmed' &&
        !taken.contains(a.id) &&
        !DateTime(a.start.year, a.start.month, a.start.day).isAfter(today))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    final mode = _mode ?? (candidates.isNotEmpty ? 0 : 1);
    _curMode = mode;

    final techs = <String>{...jobs.map((j) => j.technician), ...appts.map((a) => a.technician)}
        .where((t) => t.trim().isNotEmpty)
        .take(6)
        .toList();
    final services = <String>{..._services, ...jobs.map((j) => j.service)}
        .where((s) => s.trim().isNotEmpty)
        .take(12)
        .toList();
    final mine = vehicles.where((v) => v.ownerId == _customer?.id).toList();
    final taskChips = <String>{..._taskPresets, ..._tasks}.toList();

    return _DialogShell(
      maxWidth: 680,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: _crimsonBright.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
                  child: const Icon(CupertinoIcons.doc_text, size: 16, color: _crimsonBright),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('New job order', style: _display(16, w: FontWeight.w700)),
                      Text('Check a vehicle in and open its work card. Saved live to your workshop.', style: _ui(10.5, c: const Color(0xFF9E8A93))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 16),
            const _Step(1, 'Source'),
            Row(
              children: [
                _PickChip(
                  label: 'From booking (${candidates.length})',
                  selected: mode == 0,
                  onTap: () => setState(() {
                    _mode = 0;
                    _error = null;
                  }),
                ),
                const SizedBox(width: 8),
                _PickChip(
                  label: 'Walk-in',
                  selected: mode == 1,
                  onTap: () => setState(() {
                    _mode = 1;
                    _error = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 12),
            mode == 0 ? _bookingBlock(candidates) : _walkInBlock(customers, vehicles, mine),
            const SizedBox(height: 16),
            const _Step(2, 'Work requested'),
            _Field(controller: _service, hint: 'e.g. Periodic Service', icon: CupertinoIcons.wrench_fill, onChanged: (_) => setState(() {})),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in services)
                  _PickChip(label: s, selected: _service.text.trim() == s, onTap: () => setState(() => _service.text = s)),
              ],
            ),
            const SizedBox(height: 10),
            const _Label('Customer complaint / request'),
            _Field(controller: _complaint, hint: 'What did the customer report? Noises, warning lights, symptoms…', maxLines: 2),
            const SizedBox(height: 16),
            const _Step(3, 'Intake'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Mileage in'),
                      _Field(
                        controller: _mileage,
                        hint: '0',
                        prefix: 'KM  ',
                        keyboard: TextInputType.number,
                        formatters: [FilteringTextInputFormatter.digitsOnly],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Labor estimate'),
                      _Field(
                        controller: _labor,
                        hint: '0',
                        prefix: 'EGP  ',
                        keyboard: const TextInputType.numberWithOptions(decimal: true),
                        formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            const _Label('Fuel level'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in _fuelLevels) _PickChip(label: _fuelLabel(f), selected: _fuel == f, onTap: () => setState(() => _fuel = f)),
              ],
            ),
            const SizedBox(height: 10),
            const _Label('Estimated time'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final h in _estimates) _PickChip(label: _hLabel(h), selected: _hours == h, onTap: () => setState(() => _hours = h)),
              ],
            ),
            const SizedBox(height: 16),
            const _Step(4, 'Assignment'),
            const _Label('Technician (optional)'),
            _Field(controller: _tech, hint: 'Assign later', icon: CupertinoIcons.person, onChanged: (_) => setState(() {})),
            if (techs.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in techs) _PickChip(label: t, selected: _tech.text.trim() == t, onTap: () => setState(() => _tech.text = t)),
                ],
              ),
            ],
            const SizedBox(height: 10),
            _SwitchRow(
              icon: CupertinoIcons.flag_fill,
              title: 'Priority job',
              subtitle: 'Pinned to the top of the queue',
              color: _crimsonBright,
              value: _priority,
              onChanged: (v) => setState(() => _priority = v),
            ),
            const SizedBox(height: 16),
            _Step(5, 'Checklist · ${_tasks.length} selected'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in taskChips)
                  _PickChip(
                    label: t,
                    icon: _tasks.contains(t) ? CupertinoIcons.checkmark : null,
                    selected: _tasks.contains(t),
                    onTap: () => setState(() => _tasks.contains(t) ? _tasks.remove(t) : _tasks.add(t)),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: _Field(controller: _taskC, hint: 'Add a custom task', icon: CupertinoIcons.add, onSubmitted: (_) => _addCustomTask())),
                const SizedBox(width: 8),
                _Btn(label: 'Add', onTap: () async => _addCustomTask()),
              ],
            ),
            const SizedBox(height: 16),
            const _Step(6, 'Internal notes'),
            _Field(controller: _notes, hint: 'Visible to the workshop team only', maxLines: 2),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 12, color: _crimsonBright),
                  const SizedBox(width: 6),
                  Expanded(child: Text(_error!, style: _ui(11, c: _crimsonBright))),
                ],
              ),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _Btn(label: 'Cancel', color: const Color(0xFF9E8A93), onTap: () async => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _Btn(label: 'Open job order', icon: CupertinoIcons.checkmark, filled: true, onTap: _submit),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bookingBlock(List<AppAppointment> candidates) {
    if (candidates.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            const Icon(CupertinoIcons.calendar, size: 16, color: Color(0xFF9E8A93)),
            const SizedBox(width: 10),
            Expanded(
              child: Text('No confirmed bookings are due today. Switch to Walk-in to check a vehicle in directly.',
                  style: _ui(11, c: const Color(0xFF9E8A93), h: 1.35)),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Label('Confirmed bookings due'),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240),
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (final a in candidates)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: _ApptPick(a: a, selected: _appt?.id == a.id, onTap: () => _pickAppt(a)),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _walkInBlock(List<AppCustomer> customers, List<AppVehicle> vehicles, List<AppVehicle> mine) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Label('Customer'),
        _customerBlock(customers, vehicles),
        if (_customer != null) ...[
          const SizedBox(height: 12),
          const _Label('Vehicle'),
          if (mine.isEmpty)
            Text('No vehicles on file for this customer. Add one from the Customers page first.', style: _ui(11, c: const Color(0xFF9E8A93)))
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final v in mine)
                  _PickChip(
                    label: '${v.name} · ${v.plate}',
                    icon: CupertinoIcons.car_detailed,
                    selected: _vehicle?.id == v.id,
                    onTap: () => setState(() {
                      _vehicle = _vehicle?.id == v.id ? null : v;
                      if (_vehicle != null && _vehicle!.mileage > 0) _mileage.text = '${_vehicle!.mileage}';
                    }),
                  ),
              ],
            ),
        ],
      ],
    );
  }

  Widget _customerBlock(List<AppCustomer> customers, List<AppVehicle> vehicles) {
    final c = _customer;
    if (c != null) {
      return Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: _crimsonBright.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            _Avatar(c.name, size: 30),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ui(12, c: Colors.white, w: FontWeight.w600)),
                  if (c.phone.isNotEmpty) Text(c.phone, style: _numStyle(9.5, c: const Color(0xFF9E8A93))),
                ],
              ),
            ),
            GestureDetector(
              onTap: () => setState(() {
                _customer = null;
                _vehicle = null;
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                child: Text('Change', style: _ui(11, c: const Color(0xFFFF4D79), w: FontWeight.w600)),
              ),
            ),
          ],
        ),
      );
    }

    final q = _customerQ.text.trim().toLowerCase();
    final sorted = [...customers]..sort((a, b) => b.lastVisit.compareTo(a.lastVisit));
    final matches = (q.isEmpty ? sorted : sorted.where((m) => m.name.toLowerCase().contains(q) || m.phone.contains(q)))
        .take(q.isEmpty ? 4 : 5)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Field(controller: _customerQ, hint: 'Search customer by name or phone', icon: CupertinoIcons.search, onChanged: (_) => setState(() {})),
        const SizedBox(height: 6),
        if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('No customer found. Add them first from the Customers page.', style: _ui(11, c: const Color(0xFF9E8A93))),
          )
        else
          for (final m in matches)
            GestureDetector(
              onTap: () => _pickCustomer(m, vehicles),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Row(
                  children: [
                    _Avatar(m.name, size: 24),
                    const SizedBox(width: 9),
                    Expanded(child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ui(11.5, c: Colors.white))),
                    Text(m.phone, style: _numStyle(9.5, c: const Color(0xFF9E8A93))),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _ApptPick extends StatelessWidget {
  const _ApptPick({required this.a, required this.selected, required this.onTap});
  final AppAppointment a;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final missed = !_sameDay(a.start, DateTime.now());
    final c = missed ? _amberStage : _crimsonBright;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? _crimsonBright.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 54,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(Fmt.time(a.start), style: _numStyle(11.5, w: FontWeight.w700)),
                  Text(_dayLabel(a.start), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ui(9, c: c)),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(a.customerName.isEmpty ? 'Unknown customer' : a.customerName,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: _ui(11.5, c: Colors.white, w: FontWeight.w600)),
                  Text(
                    [a.service, if (a.vehicleLabel.isNotEmpty) a.vehicleLabel, if (a.plate.isNotEmpty) a.plate].join('  ·  '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _ui(10, c: const Color(0xFF9E8A93)),
                  ),
                ],
              ),
            ),
            Icon(
              selected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
              size: 16,
              color: selected ? _crimsonBright : const Color(0xFF7D6B73),
            ),
          ],
        ),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.n, this.title);
  final int n;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: _crimsonBright.withValues(alpha: 0.18)),
            child: Text('$n', style: _numStyle(9.5, c: const Color(0xFFFF4D79), w: FontWeight.w700)),
          ),
          const SizedBox(width: 8),
          Text(title, style: _display(12.5, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ───────────────────────── Shared Stroke-Free UI Pieces ─────────────────────────
class _DialogShell extends StatelessWidget {
  const _DialogShell({required this.child, required this.maxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.of(context).viewInsets;
    return AnimatedPadding(
      duration: _fast,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(16, 20, 16, 20 + insets.bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Material(
                color: _surface.withValues(alpha: 0.88),
                child: SingleChildScrollView(child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseX extends StatelessWidget {
  const _CloseX();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => Navigator.of(context).pop(),
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(9),
          color: Colors.white.withValues(alpha: 0.05),
        ),
        child: const Icon(CupertinoIcons.xmark, size: 13, color: Color(0xFFB5A1AA)),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {this.size = 24});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    const palette = [
      Color(0xFF1F3A3D),
      Color(0xFF2B233D),
      Color(0xFF3B212A),
      Color(0xFF1E2F3B),
    ];
    const fgPalette = [
      Color(0xFF5EEAD4),
      Color(0xFFC4B5FD),
      Color(0xFFFDA4AF),
      Color(0xFF7DD3FC),
    ];
    final idx = name.hashCode.abs() % palette.length;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: palette[idx],
      ),
      child: Text(_initials(name), style: _numStyle(size * 0.38, c: fgPalette[idx], w: FontWeight.w700)),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color, required this.icon});
  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 9, color: color),
          const SizedBox(width: 3),
          Text(label, style: _ui(9.5, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _Btn extends StatefulWidget {
  const _Btn({required this.label, required this.onTap, this.icon, this.color, this.filled = false});
  final String label;
  final Future<void> Function()? onTap;
  final IconData? icon;
  final Color? color;
  final bool filled;

  @override
  State<_Btn> createState() => _BtnState();
}

class _BtnState extends State<_Btn> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? _crimsonBright;
    final fg = widget.filled ? Colors.white : c;
    final enabled = widget.onTap != null && !_busy;
    return GestureDetector(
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
      child: Opacity(
        opacity: widget.onTap == null ? 0.4 : 1.0,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            gradient: widget.filled
                ? const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFFFF2A60), Color(0xFF990B2F)],
            )
                : null,
            color: widget.filled ? null : c.withValues(alpha: 0.14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_busy)
                SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.8, color: fg))
              else if (widget.icon != null)
                Icon(widget.icon, size: 12.5, color: fg),
              if (widget.icon != null || _busy) const SizedBox(width: 6),
              Text(widget.label, style: _ui(11, c: fg, w: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Text(text.toUpperCase(), style: _ui(9, c: const Color(0xFF9E8A93), ls: 0.9, w: FontWeight.w600)),
  );
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    this.icon,
    this.prefix,
    this.maxLines = 1,
    this.keyboard,
    this.formatters,
    this.onChanged,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final String? prefix;
  final int maxLines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboard,
      inputFormatters: formatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      cursorColor: _crimsonBright,
      style: _ui(11.5, c: Colors.white),
      decoration: InputDecoration(
        isDense: true,
        border: InputBorder.none,
        hintText: tr(hint),
        hintStyle: _ui(11.5, c: const Color(0xFF7D6B73)),
        prefixIcon: icon == null ? null : Icon(icon, size: 14, color: const Color(0xFF9E8A93)),
        prefixIconConstraints: const BoxConstraints(minWidth: 36),
        prefixText: tr(prefix),
        prefixStyle: _numStyle(11, c: const Color(0xFF9E8A93)),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.045),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: _crimsonBright.withValues(alpha: 0.5), width: 1),
        ),
      ),
    );
  }
}

class _PickChip extends StatelessWidget {
  const _PickChip({required this.label, required this.selected, required this.onTap, this.icon, this.color});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? _crimsonBright;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? c.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 11, color: selected ? c : const Color(0xFF9E8A93)), const SizedBox(width: 5)],
            Text(
              label,
              style: _ui(10.5, c: selected ? Colors.white : const Color(0xFFCBBBC2), w: selected ? FontWeight.w600 : FontWeight.w400),
            ),
          ],
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.hasAny});
  final bool hasAny;

  @override
  Widget build(BuildContext context) {
    return _SmoothGlass(
      radius: 16,
      blur: 14,
      tint: const Color(0xFF14070C).withValues(alpha: 0.62),
      padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.doc_text, size: 26, color: Color(0xFF9E8A93)),
            const SizedBox(height: 10),
            Text(hasAny ? 'No job orders in this view' : 'No job orders yet', style: _display(14, w: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              hasAny
                  ? 'Try another stage or clear the filters.'
                  : 'Open one from a confirmed booking or check a walk-in vehicle in.',
              textAlign: TextAlign.center,
              style: _ui(11, c: const Color(0xFF9E8A93)),
            ),
            if (!hasAny) ...[
              const SizedBox(height: 14),
              _Btn(label: 'New job order', icon: CupertinoIcons.add, filled: true, onTap: () => showCreateJobOrder(context)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _crimsonBright.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text('Could not load job orders.\n$message', style: _ui(11, c: _crimsonBright)),
    );
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            for (var i = 0; i < 4; i++) ...[
              Expanded(
                child: Container(
                  height: 66,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              if (i != 3) const SizedBox(width: 12),
            ],
          ],
        ),
        const SizedBox(height: 16),
        for (var i = 0; i < 5; i++)
          Container(
            height: 46,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.035),
              borderRadius: BorderRadius.circular(14),
            ),
          ),
      ],
    );
  }
}
