import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/admin_calcs.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/premium_button.dart';
import '../../shared/widgets/premium_card.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';

// ───────────────────────── Tokens ─────────────────────────
const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 300);

const _burgundy = Color(0xFFB51D48);
const _burgundyDeep = Color(0xFF7D1130);
const _burgundySoft = Color(0x26B51D48);
const _burgundyBorder = Color(0x55D92B5C);

const _glassLight = Color(0x14FFFFFF);
const _glassMid = Color(0x1CFFFFFF);
const _glassCard = Color(0x12FFFFFF);
const _glassHover = Color(0x1EFFFFFF);
const _glassContainerDark = Color(0x660D080B);
const _dialogSurface = Color(0xE6140E13);
const _ink = Color(0xFF0A0709);

const _wd = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];
const _defaultServices = [
  'Oil & Filter Change',
  'Full Inspection',
  'Brake Service',
  'AC Service',
  'Tire Rotation',
  'Diagnostics',
  'Detailing',
];
const _durations = [30, 60, 90, 120, 180];

TextStyle _outfit(double s, {Color? c, FontWeight w = FontWeight.w600, double? ls, double? h}) =>
    GoogleFonts.outfit(
      fontSize: s,
      color: c ?? AppColors.textPrimary,
      fontWeight: w,
      letterSpacing: ls,
      height: h,
    );

TextStyle _inter(double s, {Color? c, FontWeight w = FontWeight.w400, double? ls, double? h}) =>
    GoogleFonts.inter(
      fontSize: s,
      color: c ?? AppColors.textSecondary,
      fontWeight: w,
      letterSpacing: ls,
      height: h,
    );

TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500}) =>
    GoogleFonts.jetBrainsMono(
      fontSize: s,
      color: c ?? AppColors.textPrimary,
      fontWeight: w,
    );

class _St {
  const _St(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

_St _statusOf(String s) {
  switch (s) {
    case 'confirmed':
      return const _St('Confirmed', Color(0xFF28C77B), CupertinoIcons.checkmark_alt_circle);
    case 'completed':
      return const _St('Completed', Color(0xFF28C77B), CupertinoIcons.checkmark_seal);
    case 'cancelled':
      return const _St('Cancelled', Color(0xFFE04862), CupertinoIcons.xmark_circle);
    default:
      return const _St('Pending', Color(0xFFE5A93C), CupertinoIcons.clock);
  }
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

String _dayLabel(DateTime d) {
  final n = DateTime.now();
  final diff = DateTime(d.year, d.month, d.day).difference(DateTime(n.year, n.month, n.day)).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Tomorrow';
  if (diff == -1) return 'Yesterday';
  return '${_wd[d.weekday - 1]} · ${d.day} ${_months[d.month - 1]}';
}

String _initials(String n) {
  final p = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  if (p.length == 1) return p[0][0].toUpperCase();
  return (p[0][0] + p[1][0]).toUpperCase();
}

// ───────────────────────── Sections ─────────────────────────
class _Section {
  _Section(this.title, this.items, {this.accent = false, int? total}) : total = total ?? items.length;
  final String title;
  final List<AppAppointment> items;
  final bool accent;
  final int total;
}

List<_Section> _buildSections(List<AppAppointment> list, {required bool pinPending}) {
  final sections = <_Section>[];
  var rest = list;
  if (pinPending) {
    final pend = list.where((a) => a.isPending).toList()..sort((a, b) => a.start.compareTo(b.start));
    if (pend.isNotEmpty) sections.add(_Section('Awaiting approval', pend, accent: true));
    rest = list.where((a) => !a.isPending).toList();
  }
  final n = DateTime.now();
  final todayStart = DateTime(n.year, n.month, n.day);
  final upcoming = rest.where((a) => !a.start.isBefore(todayStart)).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final past = rest.where((a) => a.start.isBefore(todayStart)).toList()
    ..sort((a, b) => b.start.compareTo(a.start));

  void group(List<AppAppointment> items) {
    DateTime? cur;
    var bucket = <AppAppointment>[];
    for (final a in items) {
      if (cur == null || !_sameDay(cur, a.start)) {
        if (bucket.isNotEmpty) sections.add(_Section(_dayLabel(cur!), bucket));
        cur = a.start;
        bucket = [];
      }
      bucket.add(a);
    }
    if (bucket.isNotEmpty) sections.add(_Section(_dayLabel(cur!), bucket));
  }

  group(upcoming);
  group(past);
  return sections;
}

List<_Section> _limitSections(List<_Section> src, int limit) {
  final out = <_Section>[];
  var left = limit;
  for (final s in src) {
    if (left <= 0) break;
    final take = s.items.length <= left ? s.items : s.items.sublist(0, left);
    out.add(_Section(s.title, take, accent: s.accent, total: s.items.length));
    left -= take.length;
  }
  return out;
}

// ───────────────────────── Actions helpers ─────────────────────────
Future<void> _applyStatus(BuildContext host, AppointmentActions actions, AppAppointment a, String status) async {
  try {
    await actions.setStatus(a.id, status, root: a.rootPath);
    if (!host.mounted) return;
    switch (status) {
      case 'confirmed':
        Toast.show(host, title: 'Appointment confirmed', message: '${a.customerName} · ${Fmt.dateTime(a.start)}');
        break;
      case 'completed':
        Toast.show(host, title: 'Marked as completed', message: '${a.customerName} · ${a.service}');
        break;
      case 'cancelled':
        Toast.show(host, title: 'Appointment cancelled', message: 'The slot is free again.', tone: StatusTone.warning);
        break;
      default:
        Toast.show(host, title: 'Moved back to pending', message: a.customerName);
    }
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
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 340),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: _ease, reverseCurve: Curves.easeInCubic);
      final pop = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10 * fade.value, sigmaY: 10 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.04), end: Offset.zero).animate(move),
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.95, end: 1).animate(pop),
                child: child,
              ),
            ),
          ),
        ],
      );
    },
  );
}

Future<void> showCreateAppointment(BuildContext context) =>
    _showSheetDialog<void>(context, (_) => const _CreateDialog());

void _showDetail(BuildContext context, String id) =>
    _showSheetDialog<void>(context, (_) => _DetailDialog(id: id, host: context));

// ───────────────────────── Smooth Glass Helper ─────────────────────────
class _SmoothBlurBox extends StatelessWidget {
  const _SmoothBlurBox({
    required this.child,
    this.radius = 16,
    this.blur = 14,
    this.fill = _glassLight,
    this.border,
    this.padding,
  });

  final Widget child;
  final double radius;
  final double blur;
  final Color fill;
  final BorderSide? border;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(radius),
            border: border != null ? Border.fromBorderSide(border!) : null,
          ),
          child: child,
        ),
      ),
    );
  }
}

// ───────────────────────── Fixed Background Layer ─────────────────────────
class _FixedBackground extends StatelessWidget {
  const _FixedBackground();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: SizedBox.expand(
          child: RtlMirror(child: Image.asset(
            'assets/images/admin_bg.png',
            fit: BoxFit.cover,
            alignment: Alignment.center,
            errorBuilder: (_, __, ___) => Image.asset(
              'admin_bg',
              fit: BoxFit.cover,
              alignment: Alignment.center,
              errorBuilder: (_, __, ___) => const ColoredBox(color: Color(0xFF090608)),
            ),
          )),
        ),
      ),
    );
  }
}

// ───────────────────────── Page ─────────────────────────
class AppointmentsPage extends ConsumerStatefulWidget {
  const AppointmentsPage({super.key});

  @override
  ConsumerState<AppointmentsPage> createState() => _AppointmentsPageState();
}

class _AppointmentsPageState extends ConsumerState<AppointmentsPage> {
  static const _filters = ['All', 'Pending', 'Confirmed', 'Completed', 'Cancelled'];
  String _filter = 'All';
  String _query = '';
  int _limit = 30;
  bool _calendarMode = false;
  late DateTime _selectedMonth;
  late DateTime _selectedDay;
  bool _markingSeen = false;
  int _markedUpTo = 0;
  String _markedRoot = '';

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month, 1);
    _selectedDay = DateTime(now.year, now.month, now.day);
    // Sayfa açıkken görülmemiş randevular "görüldü" sayılır: kenar çubuğu rozeti temizlenir.
    // Sayfa açıkken gelen yeni randevular da (ekranda göründükleri için) aynı şekilde işaretlenir.
    // Okunmamış randevu yoksa veritabanına hiçbir şey yazılmaz.
    ref.listenManual<int>(unseenAppointmentsCountProvider, (_, n) => _markSeen(n), fireImmediately: true);
  }

  Future<void> _markSeen(int unseen) async {
    if (unseen <= 0 || _markingSeen) return;
    final list = ref.read(appointmentsProvider).asData?.value;
    if (list == null) return;
    final root = ref.read(dataRootProvider);
    if (root != _markedRoot) {
      _markedRoot = root; // şube değişti: filigran o şubeye ait
      _markedUpTo = 0;
    }
    var upTo = latestAppointmentArrivalMs(list);
    if (upTo <= 0) upTo = DateTime.now().millisecondsSinceEpoch;
    if (upTo <= _markedUpTo) return; // aynı filigran zaten yazıldı (kural reddi vb.): tekrar deneme döngüsü yok
    _markingSeen = true;
    try {
      await ref.read(appointmentSeenActionsProvider).markSeenUpTo(upTo);
      _markedUpTo = upTo;
    } catch (_) {
      _markedUpTo = upTo; // Rozet bir sonraki açılışta yeniden denenir; sayfa işlevi etkilenmez.
    } finally {
      _markingSeen = false;
    }
    // Yazma sürerken yeni randevu geldiyse sayı değişmemiş olabilir: bir kez daha kontrol et.
    if (mounted) await _markSeen(ref.read(unseenAppointmentsCountProvider));
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(appointmentsProvider);
    final all = async.asData?.value;

    return Scaffold(
      backgroundColor: const Color(0xFF090608),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const _FixedBackground(),
          SafeArea(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _HeroBanner(onCreate: () => showCreateAppointment(context)),
                  const SizedBox(height: 18),
                  if (all == null)
                    (async.hasError ? _ErrorBox(message: '${async.error}') : const _Skeleton())
                  else
                    ..._content(context, all),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context, List<AppAppointment> all) {
    final q = _query.trim().toLowerCase();
    final counts = {
      for (final f in _filters)
        f: f == 'All'
            ? all.length
            : all.where((a) => a.status == f.toLowerCase()).length,
    };

    final filtered = all.where((a) {
      if (_filter != 'All' && a.status != _filter.toLowerCase()) return false;
      if (q.isEmpty) return true;
      return a.customerName.toLowerCase().contains(q) ||
          a.plate.toLowerCase().contains(q) ||
          a.service.toLowerCase().contains(q) ||
          a.vehicleLabel.toLowerCase().contains(q) ||
          a.customerPhone.contains(q);
    }).toList();

    final monthFiltered = filtered
        .where((a) => a.start.year == _selectedMonth.year && a.start.month == _selectedMonth.month)
        .toList();

    final sections = _limitSections(
      _buildSections(monthFiltered, pinPending: _filter == 'All'),
      _limit,
    );
    final shown = sections.fold<int>(0, (s, e) => s + e.items.length);

    var idx = 0;
    final listChildren = <Widget>[];
    for (final s in sections) {
      listChildren.add(Padding(
        padding: const EdgeInsets.only(bottom: 6, top: 4),
        child: Row(
          children: [
            Container(
              width: 5,
              height: 5,
              margin: const EdgeInsets.only(right: 7),
              decoration: BoxDecoration(
                color: s.accent ? const Color(0xFFE5A93C) : _burgundy,
                shape: BoxShape.circle,
              ),
            ),
            Text(
              s.title,
              style: _inter(
                11,
                w: FontWeight.w600,
                c: s.accent ? const Color(0xFFE5A93C) : AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 6),
            Text('${s.total}', style: _mono(9.5, c: AppColors.textTertiary)),
          ],
        ),
      ));
      for (final a in s.items) {
        listChildren.add(Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: _AppointmentCard(key: ValueKey(a.id), a: a, index: idx++),
        ));
      }
      listChildren.add(const SizedBox(height: 8));
    }

    return [
      _FadeSlide(child: _StatStrip(all: all)),
      const SizedBox(height: 14),
      _FadeSlide(
        delay: const Duration(milliseconds: 50),
        child: _SmoothBlurBox(
          radius: 20,
          blur: 18,
          fill: _glassContainerDark,
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ToolbarCard(
                filters: _filters,
                activeFilter: _filter,
                counts: counts,
                selectedMonth: _selectedMonth,
                calendarMode: _calendarMode,
                onFilterChanged: (f) => setState(() {
                  _filter = f;
                  _limit = 30;
                }),
                onMonthChanged: (m) => setState(() {
                  _selectedMonth = DateTime(m.year, m.month, 1);
                  final maxD = DateUtils.getDaysInMonth(_selectedMonth.year, _selectedMonth.month);
                  _selectedDay = DateTime(
                    _selectedMonth.year,
                    _selectedMonth.month,
                    math.min(_selectedDay.day, maxD),
                  );
                  _limit = 30;
                }),
                onModeChanged: (isCal) => setState(() => _calendarMode = isCal),
              ),
              const SizedBox(height: 12),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                switchInCurve: _ease,
                switchOutCurve: Curves.easeIn,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topCenter,
                  children: [...previous, if (current != null) current],
                ),
                transitionBuilder: (c, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.015), end: Offset.zero).animate(anim),
                    child: c,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey('$_filter|$_calendarMode|${_selectedMonth.year}-${_selectedMonth.month}|$q'),
                  child: _calendarMode
                      ? _CalendarAgendaView(
                    month: _selectedMonth,
                    selectedDay: _selectedDay,
                    appointments: filtered,
                    onSelectDay: (d) => setState(() => _selectedDay = d),
                    onChangeMonth: (m) => setState(() {
                      _selectedMonth = DateTime(m.year, m.month, 1);
                      final maxD = DateUtils.getDaysInMonth(_selectedMonth.year, _selectedMonth.month);
                      _selectedDay = DateTime(
                        _selectedMonth.year,
                        _selectedMonth.month,
                        math.min(_selectedDay.day, maxD),
                      );
                    }),
                  )
                      : (monthFiltered.isEmpty
                      ? _Empty(hasAny: all.isNotEmpty)
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: listChildren)),
                ),
              ),
              if (!_calendarMode && monthFiltered.length > shown) ...[
                const SizedBox(height: 4),
                Center(
                  child: _Btn(
                    label: 'Show more (${monthFiltered.length - shown})',
                    icon: CupertinoIcons.chevron_down,
                    onTap: () async => setState(() => _limit += 30),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      const SizedBox(height: 10),
    ];
  }
}

// ───────────────────────── Hero & Beveled CTA ─────────────────────────
class _HeroBanner extends StatelessWidget {
  const _HeroBanner({required this.onCreate});
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final compact = c.maxWidth < 680;
        final title = RichText(
          text: TextSpan(
            style: _outfit(34, w: FontWeight.w700, c: Colors.white, ls: -0.6, h: 1.06),
            children: const [
              TextSpan(text: 'Manage Your\n'),
              TextSpan(text: 'Appointments', style: TextStyle(color: _burgundy)),
            ],
          ),
        );

        final cta = _BeveledNewButton(onTap: onCreate);

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _EyebrowPill(),
              const SizedBox(height: 8),
              title,
              const SizedBox(height: 5),
              Text('Stay organized and never miss a booking again.', style: _inter(11, c: AppColors.textTertiary)),
              const SizedBox(height: 12),
              cta,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _EyebrowPill(),
                  const SizedBox(height: 8),
                  title,
                  const SizedBox(height: 5),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 14,
                        height: 1,
                        margin: const EdgeInsets.only(right: 6),
                        color: _burgundy.withValues(alpha: 0.7),
                      ),
                      Flexible(
                        child: Text(
                          'Stay organized and never miss a booking again.',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _inter(11, c: AppColors.textTertiary),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            cta,
          ],
        );
      },
    );
  }
}

class _EyebrowPill extends StatelessWidget {
  const _EyebrowPill();

  @override
  Widget build(BuildContext context) {
    return _SmoothBlurBox(
      radius: 20,
      blur: 10,
      fill: _burgundySoft,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.calendar, size: 11, color: Color(0xFFE63968)),
          const SizedBox(width: 5),
          Text('Appointments', style: _inter(10, c: const Color(0xFFF05A83), w: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _BeveledNewButton extends StatefulWidget {
  const _BeveledNewButton({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_BeveledNewButton> createState() => _BeveledNewButtonState();
}

class _BeveledNewButtonState extends State<_BeveledNewButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedScale(
        scale: _hover ? 1.02 : 1.0,
        duration: _fast,
        curve: _ease,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: AnimatedContainer(
              duration: _fast,
              curve: _ease,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    _burgundy.withValues(alpha: _hover ? 0.58 : 0.44),
                    _burgundyDeep.withValues(alpha: _hover ? 0.50 : 0.36),
                  ],
                ),
                border: Border.all(color: _burgundyBorder, width: 1),
                boxShadow: [
                  BoxShadow(
                    color: _burgundy.withValues(alpha: _hover ? 0.34 : 0.18),
                    blurRadius: 18,
                    spreadRadius: 0,
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: widget.onTap,
                  splashColor: Colors.white.withValues(alpha: 0.12),
                  highlightColor: Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 7, 7, 7),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(CupertinoIcons.plus, size: 12, color: Colors.white),
                        const SizedBox(width: 7),
                        Text('New Appointment', style: _inter(11, c: Colors.white, w: FontWeight.w500)),
                        const SizedBox(width: 10),
                        Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.white.withValues(alpha: 0.08),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.22), width: 0.8),
                          ),
                          child: const Icon(CupertinoIcons.arrow_right, size: 11, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── KPI Strip (No Charts / No Graphics) ─────────────────────────
class _StatStrip extends StatelessWidget {
  const _StatStrip({required this.all});
  final List<AppAppointment> all;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekEnd = todayStart.add(const Duration(days: 7));
    final today = all.where((a) => a.status != 'cancelled' && _sameDay(a.start, now)).length;
    final pending = all.where((a) => a.isPending).length;
    final week = all.where((a) => a.isActive && !a.start.isBefore(todayStart) && a.start.isBefore(weekEnd)).length;
    final revenue = all
        .where((a) => a.status == 'completed' && a.start.year == now.year && a.start.month == now.month)
        .fold<double>(0, (s, a) => s + a.price);

    final tiles = [
      _StatTile(
        icon: CupertinoIcons.calendar_today,
        label: 'Today',
        value: today.toDouble(),
        color: _burgundy,
        fmt: (v) => '${v.round()}',
      ),
      _StatTile(
        icon: CupertinoIcons.clock,
        label: 'Awaiting Approval',
        value: pending.toDouble(),
        color: const Color(0xFFB8B8C2),
        fmt: (v) => '${v.round()}',
      ),
      _StatTile(
        icon: CupertinoIcons.calendar_badge_plus,
        label: 'Next 7 Days',
        value: week.toDouble(),
        color: const Color(0xFF28C77B),
        fmt: (v) => '${v.round()}',
      ),
      _StatTile(
        icon: CupertinoIcons.graph_square,
        label: 'Completed This Month',
        value: revenue,
        color: _burgundy,
        fmt: (v) => Fmt.egp(v),
      ),
    ];

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 820) {
        return Row(children: [
          for (var i = 0; i < tiles.length; i++) ...[
            Expanded(child: tiles[i]),
            if (i != tiles.length - 1) const SizedBox(width: 10),
          ],
        ]);
      }
      return Column(children: [
        Row(children: [Expanded(child: tiles[0]), const SizedBox(width: 10), Expanded(child: tiles[1])]),
        const SizedBox(height: 10),
        Row(children: [Expanded(child: tiles[2]), const SizedBox(width: 10), Expanded(child: tiles[3])]),
      ]);
    });
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.fmt,
  });
  final IconData icon;
  final String label;
  final double value;
  final Color color;
  final String Function(double) fmt;

  @override
  Widget build(BuildContext context) {
    return _SmoothBlurBox(
      radius: 14,
      blur: 14,
      fill: _glassLight,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _inter(9.5, c: AppColors.textTertiary),
                ),
                const SizedBox(height: 2),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: value),
                  duration: const Duration(milliseconds: 650),
                  curve: _ease,
                  builder: (_, v, __) => Text(
                    fmt(v),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _outfit(15, w: FontWeight.w700, c: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Unified Blurred Filter & View Pill Bar ─────────────────────────
class _ToolbarCard extends StatelessWidget {
  const _ToolbarCard({
    required this.filters,
    required this.activeFilter,
    required this.counts,
    required this.selectedMonth,
    required this.calendarMode,
    required this.onFilterChanged,
    required this.onMonthChanged,
    required this.onModeChanged,
  });

  final List<String> filters;
  final String activeFilter;
  final Map<String, int> counts;
  final DateTime selectedMonth;
  final bool calendarMode;
  final ValueChanged<String> onFilterChanged;
  final ValueChanged<DateTime> onMonthChanged;
  final ValueChanged<bool> onModeChanged;

  @override
  Widget build(BuildContext context) {
    return _SmoothBlurBox(
      radius: 16,
      blur: 16,
      fill: _glassLight,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Filter Pills Container (Stroke-free blur wrapper + individual blurred pills)
          _SmoothBlurBox(
            radius: 12,
            blur: 12,
            fill: Colors.white.withValues(alpha: 0.04),
            padding: const EdgeInsets.all(4),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < filters.length; i++) ...[
                    _FilterPill(
                      label: filters[i],
                      count: counts[filters[i]] ?? 0,
                      selected: activeFilter == filters[i],
                      isFirst: i == 0,
                      onTap: () => onFilterChanged(filters[i]),
                    ),
                    if (i != filters.length - 1) const SizedBox(width: 4),
                  ],
                ],
              ),
            ),
          ),
          // Right Cluster: Month Picker + List + Calendar in ONE stroke-free blur pill with dividers
          _MonthAndViewCluster(
            selectedMonth: selectedMonth,
            calendarMode: calendarMode,
            onMonthChanged: onMonthChanged,
            onModeChanged: onModeChanged,
          ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.isFirst,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final bool isFirst;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      child: _SmoothBlurBox(
        radius: 9,
        blur: 10,
        fill: selected ? _burgundy.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.04),
        child: _Tap(
          radius: 9,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isFirst) ...[
                  Icon(
                    CupertinoIcons.calendar,
                    size: 11,
                    color: selected ? Colors.white : AppColors.textTertiary,
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: _inter(
                    10.5,
                    c: selected ? Colors.white : AppColors.textSecondary,
                    w: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  '$count',
                  style: _mono(
                    9.5,
                    c: selected ? Colors.white.withValues(alpha: 0.9) : AppColors.textTertiary,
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

class _MonthAndViewCluster extends StatelessWidget {
  const _MonthAndViewCluster({
    required this.selectedMonth,
    required this.calendarMode,
    required this.onMonthChanged,
    required this.onModeChanged,
  });

  final DateTime selectedMonth;
  final bool calendarMode;
  final ValueChanged<DateTime> onMonthChanged;
  final ValueChanged<bool> onModeChanged;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final monthOptions = <DateTime>[
      for (var offset = -6; offset <= 6; offset++)
        DateTime(now.year, now.month + offset, 1),
    ];
    final currentLabel = '${_months[selectedMonth.month - 1]} ${selectedMonth.year}';

    return _SmoothBlurBox(
      radius: 11,
      blur: 12,
      fill: Colors.white.withValues(alpha: 0.05),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PopupMenuButton<DateTime>(
            onSelected: onMonthChanged,
            color: _dialogSurface,
            elevation: 8,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            itemBuilder: (ctx) => [
              for (final m in monthOptions)
                PopupMenuItem<DateTime>(
                  value: m,
                  height: 32,
                  child: Row(
                    children: [
                      Text(
                        '${_months[m.month - 1]} ${m.year}',
                        style: _inter(
                          10.5,
                          c: (m.year == selectedMonth.year && m.month == selectedMonth.month)
                              ? const Color(0xFFF05A83)
                              : Colors.white,
                          w: (m.year == selectedMonth.year && m.month == selectedMonth.month)
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                      if (m.year == now.year && m.month == now.month) ...[
                        const SizedBox(width: 6),
                        Text('Now', style: _mono(8.5, c: AppColors.textTertiary)),
                      ],
                    ],
                  ),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(CupertinoIcons.calendar, size: 11, color: AppColors.textSecondary),
                  const SizedBox(width: 5),
                  Text(currentLabel, style: _inter(10.5, c: Colors.white, w: FontWeight.w500)),
                  const SizedBox(width: 4),
                  const Icon(CupertinoIcons.chevron_down, size: 10, color: AppColors.textTertiary),
                ],
              ),
            ),
          ),
          Container(width: 1, height: 18, color: Colors.white.withValues(alpha: 0.14)),
          _Tap(
            radius: 0,
            onTap: () => onModeChanged(false),
            child: AnimatedContainer(
              duration: _fast,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              color: !calendarMode ? _burgundy.withValues(alpha: 0.45) : Colors.transparent,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.list_bullet,
                    size: 11,
                    color: !calendarMode ? Colors.white : AppColors.textTertiary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'List',
                    style: _inter(
                      10.5,
                      c: !calendarMode ? Colors.white : AppColors.textTertiary,
                      w: !calendarMode ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Container(width: 1, height: 18, color: Colors.white.withValues(alpha: 0.14)),
          _Tap(
            radius: 0,
            onTap: () => onModeChanged(true),
            child: AnimatedContainer(
              duration: _fast,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              color: calendarMode ? _burgundy.withValues(alpha: 0.45) : Colors.transparent,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    CupertinoIcons.calendar_today,
                    size: 11,
                    color: calendarMode ? Colors.white : AppColors.textTertiary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Calendar',
                    style: _inter(
                      10.5,
                      c: calendarMode ? Colors.white : AppColors.textTertiary,
                      w: calendarMode ? FontWeight.w600 : FontWeight.w400,
                    ),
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

// ───────────────────────── Interactive Calendar & Day Agenda ─────────────────────────
class _CalendarAgendaView extends StatelessWidget {
  const _CalendarAgendaView({
    required this.month,
    required this.selectedDay,
    required this.appointments,
    required this.onSelectDay,
    required this.onChangeMonth,
  });

  final DateTime month;
  final DateTime selectedDay;
  final List<AppAppointment> appointments;
  final ValueChanged<DateTime> onSelectDay;
  final ValueChanged<DateTime> onChangeMonth;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final firstDay = DateTime(month.year, month.month, 1);
    final daysInMonth = DateUtils.getDaysInMonth(month.year, month.month);
    final leadingBlanks = firstDay.weekday - 1;
    final totalCells = ((leadingBlanks + daysInMonth) / 7).ceil() * 7;

    final dayAppointments = appointments
        .where((a) => _sameDay(a.start, selectedDay))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SmoothBlurBox(
          radius: 16,
          blur: 16,
          fill: _glassLight,
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  Text(
                    '${_months[month.month - 1]} ${month.year}',
                    style: _outfit(14, w: FontWeight.w600, c: Colors.white),
                  ),
                  const Spacer(),
                  _Tap(
                    radius: 8,
                    onTap: () => onChangeMonth(DateTime(month.year, month.month - 1, 1)),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(CupertinoIcons.chevron_left, size: 13, color: Colors.white),
                    ),
                  ),
                  const SizedBox(width: 4),
                  _Tap(
                    radius: 8,
                    onTap: () => onChangeMonth(DateTime(month.year, month.month + 1, 1)),
                    child: const Padding(
                      padding: EdgeInsets.all(6),
                      child: Icon(CupertinoIcons.chevron_right, size: 13, color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final d in _wd)
                    Expanded(
                      child: Center(
                        child: Text(d, style: _inter(9.5, c: AppColors.textTertiary, w: FontWeight.w500)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: 1.45,
                ),
                itemCount: totalCells,
                itemBuilder: (ctx, idx) {
                  final dayNum = idx - leadingBlanks + 1;
                  if (dayNum < 1 || dayNum > daysInMonth) {
                    return const SizedBox.shrink();
                  }
                  final cellDate = DateTime(month.year, month.month, dayNum);
                  final isSelected = _sameDay(cellDate, selectedDay);
                  final isToday = _sameDay(cellDate, now);
                  final count = appointments.where((a) => _sameDay(a.start, cellDate)).length;

                  return _SmoothBlurBox(
                    radius: 10,
                    blur: 10,
                    fill: isSelected
                        ? _burgundy.withValues(alpha: 0.52)
                        : (count > 0 ? Colors.white.withValues(alpha: 0.06) : Colors.white.withValues(alpha: 0.02)),
                    child: _Tap(
                      radius: 10,
                      onTap: () => onSelectDay(cellDate),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '$dayNum',
                                  style: _mono(
                                    10.5,
                                    w: isSelected || isToday ? FontWeight.w700 : FontWeight.w500,
                                    c: isSelected
                                        ? Colors.white
                                        : (isToday ? const Color(0xFFF05A83) : Colors.white),
                                  ),
                                ),
                                const Spacer(),
                                if (isToday)
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: const BoxDecoration(color: Color(0xFFF05A83), shape: BoxShape.circle),
                                  ),
                              ],
                            ),
                            if (count > 0)
                              Text(
                                '$count booking${count > 1 ? 's' : ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _inter(8.5, c: isSelected ? Colors.white : const Color(0xFFF05A83), w: FontWeight.w500),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Container(
              width: 5,
              height: 5,
              margin: const EdgeInsets.only(right: 7),
              decoration: const BoxDecoration(color: _burgundy, shape: BoxShape.circle),
            ),
            Text(
              '${_dayLabel(selectedDay)} · ${selectedDay.day} ${_months[selectedDay.month - 1]}',
              style: _inter(11, w: FontWeight.w600, c: Colors.white),
            ),
            const SizedBox(width: 6),
            Text('${dayAppointments.length}', style: _mono(9.5, c: AppColors.textTertiary)),
          ],
        ),
        const SizedBox(height: 8),
        if (dayAppointments.isEmpty)
          _SmoothBlurBox(
            radius: 12,
            blur: 12,
            fill: _glassCard,
            padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 16),
            child: Center(
              child: Text(
                'No appointments scheduled on this day.',
                style: _inter(11, c: AppColors.textTertiary),
              ),
            ),
          )
        else
          for (var i = 0; i < dayAppointments.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: _AppointmentCard(key: ValueKey(dayAppointments[i].id), a: dayAppointments[i], index: i),
            ),
      ],
    );
  }
}

// ───────────────────────── Appointment Row Card (Wide, Thin, Glassy) ─────────────────────────
class _AppointmentCard extends ConsumerStatefulWidget {
  const _AppointmentCard({super.key, required this.a, required this.index});
  final AppAppointment a;
  final int index;

  @override
  ConsumerState<_AppointmentCard> createState() => _AppointmentCardState();
}

class _AppointmentCardState extends ConsumerState<_AppointmentCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final st = _statusOf(a.status);

    return _FadeSlide(
      delay: Duration(milliseconds: math.min(widget.index * 20, 220)),
      dy: 8,
      child: Opacity(
        opacity: a.status == 'cancelled' ? 0.68 : 1,
        child: _SmoothBlurBox(
          radius: 12,
          blur: 12,
          fill: _hover ? _glassHover : _glassCard,
          child: _Tap(
            radius: 12,
            onTap: () => _showDetail(context, a.id),
            onHover: (h) => setState(() => _hover = h),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: LayoutBuilder(
                builder: (context, c) => c.maxWidth >= 780 ? _wide(a, st) : _narrow(a, st),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _wide(AppAppointment a, _St st) {
    return Row(
      children: [
        SizedBox(
          width: 66,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(Fmt.time(a.start), maxLines: 1, style: _mono(10.5, w: FontWeight.w600, c: Colors.white)),
              Text('${a.durationMinutes}m', maxLines: 1, style: _mono(9, c: AppColors.textTertiary)),
            ],
          ),
        ),
        Container(
          width: 1,
          height: 24,
          margin: const EdgeInsets.only(right: 12),
          color: Colors.white.withValues(alpha: 0.1),
        ),
        Expanded(
          flex: 5,
          child: Row(
            children: [
              _Avatar(a.customerName, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      a.customerName.isEmpty ? 'Unknown customer' : a.customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _inter(11, c: Colors.white, w: FontWeight.w600),
                    ),
                    if (a.customerPhone.isNotEmpty)
                      Row(
                        children: [
                          const Icon(CupertinoIcons.phone, size: 9, color: AppColors.textTertiary),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              a.customerPhone,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _mono(9, c: AppColors.textTertiary),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Container(
          width: 1,
          height: 24,
          margin: const EdgeInsets.symmetric(horizontal: 12),
          color: Colors.white.withValues(alpha: 0.1),
        ),
        Expanded(
          flex: 5,
          child: Row(
            children: [
              const Icon(CupertinoIcons.wrench, size: 11, color: AppColors.textTertiary),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      a.vehicleLabel.isEmpty ? a.service : a.vehicleLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _inter(10.5, c: Colors.white, w: FontWeight.w500),
                    ),
                    Text(
                      a.technician.isEmpty ? a.service : a.technician,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _inter(9.5, c: AppColors.textTertiary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        Text(Fmt.egp(a.price), maxLines: 1, style: _mono(10.5, w: FontWeight.w600, c: Colors.white)),
        const SizedBox(width: 12),
        _StatusChip(a.status),
        const SizedBox(width: 10),
        const Icon(CupertinoIcons.chevron_right, size: 12, color: AppColors.textTertiary),
      ],
    );
  }

  Widget _narrow(AppAppointment a, _St st) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('${Fmt.time(a.start)} · ${a.durationMinutes}m', style: _mono(9.5, c: AppColors.textTertiary)),
            const SizedBox(width: 8),
            _Avatar(a.customerName, size: 24),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                a.customerName.isEmpty ? 'Unknown customer' : a.customerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _inter(11, c: Colors.white, w: FontWeight.w600),
              ),
            ),
            _StatusChip(a.status),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                [a.service, if (a.vehicleLabel.isNotEmpty) a.vehicleLabel, if (a.plate.isNotEmpty) a.plate].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _inter(10, c: AppColors.textSecondary),
              ),
            ),
            const SizedBox(width: 8),
            Text(Fmt.egp(a.price), style: _mono(10, w: FontWeight.w600, c: Colors.white)),
          ],
        ),
      ],
    );
  }
}

// ───────────────────────── Detail dialog (Original Logic Preserved) ─────────────────────────
class _DetailDialog extends ConsumerStatefulWidget {
  const _DetailDialog({required this.id, required this.host});
  final String id;
  final BuildContext host;

  @override
  ConsumerState<_DetailDialog> createState() => _DetailDialogState();
}

class _DetailDialogState extends ConsumerState<_DetailDialog> {
  AppAppointment? _last;

  Future<void> _reschedule(AppAppointment a) async {
    final actions = ref.read(appointmentActionsProvider);
    final d = await showDatePicker(
      context: context,
      initialDate: a.start,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(a.start));
    if (t == null || !mounted) return;
    final ns = DateTime(d.year, d.month, d.day, t.hour, t.minute);
    try {
      await actions.reschedule(a.id, ns, root: a.rootPath);
      if (!mounted) return;
      Toast.show(context, title: 'Rescheduled', message: '${a.customerName} · ${Fmt.dateTime(ns)}');
    } catch (e) {
      if (!mounted) return;
      Toast.show(context, title: 'Could not reschedule', message: '$e', tone: StatusTone.warning);
    }
  }

  Future<void> _closeThen(AppAppointment a, String status) async {
    final actions = ref.read(appointmentActionsProvider);
    final host = widget.host;
    Navigator.of(context).pop();
    await _applyStatus(host, actions, a, status);
  }

  Future<void> _delete(AppAppointment a) async {
    final actions = ref.read(appointmentActionsProvider);
    final host = widget.host;
    Navigator.of(context).pop();
    try {
      await actions.delete(a.id, root: a.rootPath);
      if (host.mounted) Toast.show(host, title: 'Booking deleted', message: a.customerName, tone: StatusTone.warning);
    } catch (e) {
      if (host.mounted) Toast.show(host, title: 'Could not delete', message: '$e', tone: StatusTone.warning);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(appointmentsProvider).asData?.value ?? const <AppAppointment>[];
    for (final e in list) {
      if (e.id == widget.id) {
        _last = e;
        break;
      }
    }
    final a = _last;
    if (a == null) return const SizedBox.shrink();

    Widget actions;
    switch (a.status) {
      case 'pending':
        actions = Wrap(
          key: const ValueKey('pending'),
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            _Btn(label: 'Reject', icon: CupertinoIcons.xmark, color: const Color(0xFFE04862), onTap: () => _closeThen(a, 'cancelled')),
            _Btn(label: 'Approve', icon: CupertinoIcons.checkmark, color: const Color(0xFF28C77B), filled: true, onTap: () => _closeThen(a, 'confirmed')),
          ],
        );
        break;
      case 'confirmed':
        actions = Wrap(
          key: const ValueKey('confirmed'),
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            _Btn(label: 'Reschedule', icon: CupertinoIcons.calendar_badge_plus, onTap: () => _reschedule(a)),
            _Btn(label: 'Cancel booking', icon: CupertinoIcons.xmark_circle, color: const Color(0xFFE04862), onTap: () => _closeThen(a, 'cancelled')),
            _Btn(label: 'Complete', icon: CupertinoIcons.checkmark_seal, color: const Color(0xFF28C77B), filled: true, onTap: () => _closeThen(a, 'completed')),
          ],
        );
        break;
      case 'cancelled':
        actions = Wrap(
          key: const ValueKey('cancelled'),
          alignment: WrapAlignment.end,
          children: [
            _Btn(
              label: 'Restore as pending',
              icon: CupertinoIcons.arrow_counterclockwise,
              color: const Color(0xFFE5A93C),
              onTap: () => _applyStatus(widget.host, ref.read(appointmentActionsProvider), a, 'pending'),
            ),
          ],
        );
        break;
      default:
        actions = const SizedBox(key: ValueKey('done'), width: double.infinity);
    }

    return _DialogShell(
      maxWidth: 560,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 14, 0),
            child: Row(
              children: [
                _Avatar(a.customerName, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.customerName.isEmpty ? 'Unknown customer' : a.customerName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _outfit(16),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        a.customerPhone.isEmpty ? 'No phone on file' : a.customerPhone,
                        style: _mono(10, c: AppColors.textTertiary),
                      ),
                    ],
                  ),
                ),
                AnimatedSwitcher(duration: _fast, child: _StatusChip(a.status, key: ValueKey(a.status))),
                const SizedBox(width: 6),
                const _CloseX(),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _burgundy.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(CupertinoIcons.calendar_badge_plus, size: 17, color: Color(0xFFF05A83)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: _fast,
                      child: Column(
                        key: ValueKey(a.start.millisecondsSinceEpoch),
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(Fmt.dateTime(a.start), style: _outfit(13.5, w: FontWeight.w500)),
                          Text('${_dayLabel(a.start)} · ${a.durationMinutes} min', style: _inter(10.5, c: AppColors.textTertiary)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
            child: Wrap(
              spacing: 12,
              runSpacing: 14,
              children: [
                _Info('Vehicle', a.vehicleLabel.isEmpty ? '—' : a.vehicleLabel),
                _Info('Plate', a.plate.isEmpty ? '—' : a.plate, mono: true),
                _Info('Service', a.service),
                _Info('Technician', a.technician.isEmpty ? 'Unassigned' : a.technician),
                _Info('Price', Fmt.egp(a.price), mono: true),
                if (a.branch.isNotEmpty) _Info('Branch', a.branch),
              ],
            ),
          ),
          if (a.notes.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 22, 0),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(a.notes, style: _inter(11, h: 1.45)),
              ),
            ),
          const SizedBox(height: 18),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.08)),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedSize(
                  duration: _med,
                  curve: _ease,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(duration: _fast, child: actions),
                ),
                const SizedBox(height: 10),
                _DeleteInline(onConfirm: () => _delete(a)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info(this.label, this.value, {this.mono = false});
  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 248,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: _inter(9, c: AppColors.textTertiary, ls: 1)),
          const SizedBox(height: 3),
          Text(value, style: mono ? _mono(11.5) : _inter(11.5, c: AppColors.textPrimary)),
        ],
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
    return AnimatedSwitcher(
      duration: _fast,
      child: _ask
          ? Row(
        key: const ValueKey('ask'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Delete permanently?', style: _inter(11, c: const Color(0xFFE04862))),
          const SizedBox(width: 6),
          _MiniLink('Keep', () => setState(() => _ask = false)),
          _MiniLink('Delete', () => widget.onConfirm(), color: const Color(0xFFE04862)),
        ],
      )
          : _MiniLink(
        'Delete booking',
            () => setState(() => _ask = true),
        key: const ValueKey('del'),
        icon: CupertinoIcons.trash,
      ),
    );
  }
}

class _MiniLink extends StatelessWidget {
  const _MiniLink(this.label, this.onTap, {super.key, this.color, this.icon});
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.textTertiary;
    return _Tap(
      radius: 8,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 12, color: c), const SizedBox(width: 6)],
            Text(label, style: _inter(11, c: c, w: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Create dialog (Original Logic Preserved) ─────────────────────────
class _CreateDialog extends ConsumerStatefulWidget {
  const _CreateDialog();

  @override
  ConsumerState<_CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends ConsumerState<_CreateDialog> {
  final _customerQ = TextEditingController();
  final _service = TextEditingController();
  final _price = TextEditingController();
  final _tech = TextEditingController();
  final _notes = TextEditingController();

  AppCustomer? _customer;
  AppVehicle? _vehicle;
  late DateTime _date;
  late TimeOfDay _time;
  int _duration = 60;
  String? _error;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now().add(const Duration(hours: 1));
    _date = DateTime(n.year, n.month, n.day);
    _time = TimeOfDay(hour: n.hour, minute: 0);
  }

  @override
  void dispose() {
    _customerQ.dispose();
    _service.dispose();
    _price.dispose();
    _tech.dispose();
    _notes.dispose();
    super.dispose();
  }

  DateTime get _start => DateTime(_date.year, _date.month, _date.day, _time.hour, _time.minute);

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime.now().subtract(const Duration(days: 30)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (d != null && mounted) setState(() => _date = d);
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: _time);
    if (t != null && mounted) setState(() => _time = t);
  }

  void _pickCustomer(AppCustomer c, List<AppVehicle> vehicles) {
    final mine = vehicles.where((v) => v.ownerId == c.id).toList();
    setState(() {
      _customer = c;
      _customerQ.clear();
      _vehicle = mine.length == 1 ? mine.first : null;
      _error = null;
    });
  }

  Future<void> _submit() async {
    final c = _customer;
    final service = _service.text.trim();
    if (c == null) {
      setState(() => _error = 'Choose a customer first.');
      return;
    }
    if (service.isEmpty) {
      setState(() => _error = 'Enter or pick a service.');
      return;
    }
    final start = _start;
    try {
      await ref.read(appointmentActionsProvider).create(
        customer: c,
        vehicle: _vehicle,
        service: service,
        start: start,
        durationMinutes: _duration,
        price: double.tryParse(_price.text.trim().replaceAll(',', '.')) ?? 0,
        technician: _tech.text.trim(),
        notes: _notes.text.trim(),
      );
      if (!mounted) return;
      Toast.show(context, title: 'Appointment created', message: '${c.name} · ${Fmt.dateTime(start)}');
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

    final mine = vehicles.where((v) => v.ownerId == _customer?.id).toList();
    final services = <String>{..._defaultServices, ...appts.map((a) => a.service)}
        .where((s) => s.trim().isNotEmpty && s != 'Service Maintenance')
        .take(10)
        .toList();
    final techs = <String>{...jobs.map((j) => j.technician), ...appts.map((a) => a.technician)}
        .where((t) => t.trim().isNotEmpty)
        .take(6)
        .toList();

    final start = _start;
    final end = start.add(Duration(minutes: _duration));
    final overlaps = appts.where((a) => a.isActive && a.start.isBefore(end) && a.end.isAfter(start)).length;

    return _DialogShell(
      maxWidth: 580,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: _burgundy.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(CupertinoIcons.calendar_badge_plus, size: 17, color: Color(0xFFF05A83)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('New appointment', style: _outfit(16)),
                      Text('Created as confirmed and saved live to your bookings.', style: _inter(10.5, c: AppColors.textTertiary)),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 18),
            const _Label('Customer'),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(duration: _fast, child: _customerBlock(customers, vehicles)),
            ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _customer == null
                  ? const SizedBox(width: double.infinity)
                  : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 14),
                  const _Label('Vehicle'),
                  if (mine.isEmpty)
                    Text('No vehicles on file for this customer. You can still book.', style: _inter(11, c: AppColors.textTertiary))
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final v in mine)
                          _PickChip(
                            label: '${v.name} · ${v.plate}',
                            selected: _vehicle?.id == v.id,
                            onTap: () => setState(() => _vehicle = _vehicle?.id == v.id ? null : v),
                          ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const _Label('Service'),
            _Field(controller: _service, hint: 'e.g. Oil & Filter Change', icon: CupertinoIcons.wrench, onChanged: (_) => setState(() {})),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in services)
                  _PickChip(
                    label: s,
                    selected: _service.text.trim() == s,
                    onTap: () => setState(() => _service.text = s),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _PickTile(
                    label: 'Date',
                    value: '${_wd[_date.weekday - 1]} · ${_date.day} ${_months[_date.month - 1]}',
                    icon: CupertinoIcons.calendar,
                    onTap: _pickDate,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PickTile(
                    label: 'Time',
                    value: _time.format(context),
                    icon: CupertinoIcons.clock,
                    onTap: _pickTime,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const _Label('Duration'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final d in _durations)
                  _PickChip(
                    label: d < 60 ? '${d}m' : (d % 60 == 0 ? '${d ~/ 60}h' : '${d / 60}h'),
                    selected: _duration == d,
                    onTap: () => setState(() => _duration = d),
                  ),
              ],
            ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: overlaps == 0
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    const Icon(CupertinoIcons.exclamationmark_triangle, size: 13, color: Color(0xFFE5A93C)),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '$overlaps other booking${overlaps == 1 ? '' : 's'} overlap this slot. You can still save.',
                        style: _inter(11, c: const Color(0xFFE5A93C)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Technician (optional)'),
                      _Field(controller: _tech, hint: 'Assign later', icon: CupertinoIcons.person, onChanged: (_) => setState(() {})),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Price'),
                      _Field(
                        controller: _price,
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
            if (techs.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in techs)
                    _PickChip(label: t, selected: _tech.text.trim() == t, onTap: () => setState(() => _tech.text = t)),
                ],
              ),
            ],
            const SizedBox(height: 14),
            const _Label('Notes (optional)'),
            _Field(controller: _notes, hint: 'Anything the technician should know', maxLines: 2),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_error!, style: _inter(11, c: const Color(0xFFE04862))),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _Btn(label: 'Cancel', color: AppColors.textTertiary, onTap: () async => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _Btn(label: 'Create appointment', icon: CupertinoIcons.checkmark, filled: true, onTap: _submit),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _customerBlock(List<AppCustomer> customers, List<AppVehicle> vehicles) {
    final c = _customer;
    if (c != null) {
      return Container(
        key: const ValueKey('picked'),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            _Avatar(c.name, size: 32),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11.5, c: AppColors.textPrimary, w: FontWeight.w500)),
                  if (c.phone.isNotEmpty) Text(c.phone, style: _mono(9.5, c: AppColors.textTertiary)),
                ],
              ),
            ),
            _Tap(
              radius: 9,
              onTap: () => setState(() {
                _customer = null;
                _vehicle = null;
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Text('Change', style: _inter(11, c: const Color(0xFFF05A83), w: FontWeight.w500)),
              ),
            ),
          ],
        ),
      );
    }

    final q = _customerQ.text.trim().toLowerCase();
    final sorted = [...customers]..sort((a, b) => b.lastVisit.compareTo(a.lastVisit));
    final matches = (q.isEmpty
        ? sorted
        : sorted.where((m) => m.name.toLowerCase().contains(q) || m.phone.contains(q)))
        .take(q.isEmpty ? 4 : 5)
        .toList();

    return Column(
      key: const ValueKey('search'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Field(
          controller: _customerQ,
          hint: 'Search customer by name or phone',
          icon: CupertinoIcons.search,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 6),
        if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('No customer found. Add them first from the Customers page.', style: _inter(11, c: AppColors.textTertiary)),
          )
        else
          for (final m in matches)
            _Tap(
              radius: 10,
              onTap: () => _pickCustomer(m, vehicles),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    _Avatar(m.name, size: 26),
                    const SizedBox(width: 10),
                    Expanded(child: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11, c: AppColors.textPrimary))),
                    Text(m.phone, style: _mono(9.5, c: AppColors.textTertiary)),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

// ───────────────────────── Shared UI pieces ─────────────────────────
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
      padding: EdgeInsets.fromLTRB(16, 24, 16, 24 + insets.bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Material(
                color: _dialogSurface,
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
    return _Tap(
      radius: 10,
      onTap: () => Navigator.of(context).pop(),
      child: const SizedBox(width: 34, height: 34, child: Icon(CupertinoIcons.xmark, size: 15, color: AppColors.textTertiary)),
    );
  }
}

class _Tap extends StatelessWidget {
  const _Tap({required this.child, this.onTap, this.onHover, this.radius = 12});
  final Widget child;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onHover;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        hoverColor: Colors.white.withValues(alpha: 0.04),
        splashColor: Colors.white.withValues(alpha: 0.06),
        highlightColor: Colors.transparent,
        onTap: onTap,
        onHover: onHover,
        child: child,
      ),
    );
  }
}

class _FadeSlide extends StatelessWidget {
  const _FadeSlide({required this.child, this.delay = Duration.zero, this.dy = 12});
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  Widget build(BuildContext context) {
    final total = 420 + delay.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay.inMilliseconds / total, 1, curve: _ease),
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * dy), child: c),
      ),
      child: child,
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar(this.name, {this.size = 30});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = [_burgundy, const Color(0xFF28C77B), const Color(0xFF8E24AA), const Color(0xFF3949AB)];
    final c = palette[name.hashCode.abs() % palette.length];
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: c.withValues(alpha: 0.24),
      ),
      child: Text(_initials(name), style: _outfit(size * 0.36, c: Colors.white, w: FontWeight.w600)),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    final st = _statusOf(status);
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: st.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          status == 'pending' ? _PulseDot(color: st.color) : Icon(st.icon, size: 10, color: st.color),
          const SizedBox(width: 4),
          Text(st.label, style: _inter(9.5, c: st.color, w: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color});
  final Color color;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) => Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: widget.color.withValues(alpha: 0.45 * _c.value),
              blurRadius: 5,
              spreadRadius: 1 * _c.value,
            ),
          ],
        ),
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
    final c = widget.color ?? _burgundy;
    final fg = widget.filled ? _ink : c;
    final enabled = widget.onTap != null && !_busy;
    return AnimatedOpacity(
      duration: _fast,
      opacity: widget.onTap == null ? 0.4 : 1,
      child: Material(
        color: widget.filled ? c : c.withValues(alpha: 0.14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          hoverColor: Colors.white.withValues(alpha: widget.filled ? 0.12 : 0.05),
          splashColor: Colors.white.withValues(alpha: 0.12),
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
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: _fast,
                  child: _busy
                      ? SizedBox(key: const ValueKey('b'), width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                      : (widget.icon != null ? Icon(widget.icon, key: const ValueKey('i'), size: 13, color: fg) : const SizedBox.shrink(key: ValueKey('n'))),
                ),
                if (widget.icon != null || _busy) const SizedBox(width: 6),
                Text(widget.label, style: _inter(11, c: fg, w: FontWeight.w600)),
              ],
            ),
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
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(text.toUpperCase(), style: _inter(9, c: AppColors.textTertiary, ls: 1, w: FontWeight.w500)),
  );
}

OutlineInputBorder _ob(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: c));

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
  });
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final String? prefix;
  final int maxLines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboard,
      inputFormatters: formatters,
      onChanged: onChanged,
      cursorColor: _burgundy,
      style: _inter(11.5, c: AppColors.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        hintText: tr(hint),
        hintStyle: _inter(11, c: AppColors.textDisabled),
        prefixIcon: icon == null ? null : Icon(icon, size: 14, color: AppColors.textTertiary),
        prefixIconConstraints: const BoxConstraints(minWidth: 38),
        prefixText: tr(prefix),
        prefixStyle: _mono(11, c: AppColors.textTertiary),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.04),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        border: _ob(Colors.white.withValues(alpha: 0.08)),
        enabledBorder: _ob(Colors.white.withValues(alpha: 0.08)),
        focusedBorder: _ob(_burgundy.withValues(alpha: 0.7)),
      ),
    );
  }
}

class _PickChip extends StatelessWidget {
  const _PickChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      decoration: BoxDecoration(
        color: selected ? _burgundy.withValues(alpha: 0.24) : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(18),
      ),
      child: _Tap(
        radius: 18,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Text(
            label,
            style: _inter(10.5, c: selected ? Colors.white : AppColors.textSecondary, w: selected ? FontWeight.w500 : FontWeight.w400),
          ),
        ),
      ),
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({required this.label, required this.value, required this.icon, required this.onTap});
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(label),
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(11),
          ),
          child: _Tap(
            radius: 11,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: [
                  Icon(icon, size: 14, color: AppColors.textTertiary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11, c: AppColors.textPrimary))),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.hasAny});
  final bool hasAny;

  @override
  Widget build(BuildContext context) {
    return _SmoothBlurBox(
      radius: 16,
      blur: 14,
      fill: _glassCard,
      padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(CupertinoIcons.calendar_badge_plus, size: 28, color: AppColors.textTertiary),
            const SizedBox(height: 12),
            Text(hasAny ? 'Nothing matches those filters' : 'No appointments yet', style: _outfit(14)),
            const SizedBox(height: 5),
            Text(
              hasAny
                  ? 'Try another month, status, or search a plate number.'
                  : 'Bookings from the customer app appear here live. You can also add one yourself.',
              textAlign: TextAlign.center,
              style: _inter(10.5, c: AppColors.textTertiary),
            ),
            if (!hasAny) ...[
              const SizedBox(height: 14),
              _Btn(
                label: 'New appointment',
                icon: CupertinoIcons.plus,
                filled: true,
                onTap: () => showCreateAppointment(context),
              ),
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
    return _SmoothBlurBox(
      radius: 14,
      blur: 12,
      fill: const Color(0x26E04862),
      padding: const EdgeInsets.all(16),
      child: Text('Could not load appointments.\n$message', style: _inter(11, c: const Color(0xFFE04862))),
    );
  }
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final o = 0.04 + 0.04 * _c.value;
        return Column(
          children: [
            for (var i = 0; i < 6; i++)
              Container(
                height: 46,
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: o), borderRadius: BorderRadius.circular(12)),
              ),
          ],
        );
      },
    );
  }
}
