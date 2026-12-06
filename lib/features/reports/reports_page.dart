import 'dart:math' as math;
import 'dart:ui' show FontFeature, ImageFilter;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/theme/app_colors.dart' show StatusTone;
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../data/models/admin_calcs.dart' show InvoiceCollection, collectionsOf, invoiceOutstanding;
import '../../providers/provider1.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';
import '../../data/models/finance_models.dart';
import '../../providers/access_guard.dart';
import '../../providers/finance_providers.dart';

// ───────────────────────── Switches ─────────────────────────
/// Teknisyen/staff path'i hazır olunca true yap. Rapor kodu hazır; iş emirlerindeki
/// `technician` alanından otomatik çalışır.
const _technicianEnabled = false;

// ───────────────────────── Crimson Glass Tokens ─────────────────────────
const _kBgAsset = 'assets/images/admin_bg_revline.png';

const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 320);

const _wine = Color(0xFF0A0508);
const _red = Color(0xFFE0123F);
const _redHi = Color(0xFFFF2E5F);
const _fillRedTop = Color(0xD0731030);
const _fillRedBot = Color(0xE03A0A1B);
const _emerald = Color(0xFF34D17A);
const _rose = Color(0xFFFF3B62);
const _gold = Color(0xFFF2C46C);
const _sky = Color(0xFF56C8FF);
const _violet = Color(0xFFC06BFF);

/// iOS tarzı geometrik + tabular tipografi
TextStyle _ios(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: s,
      color: c ?? Colors.white,
      fontWeight: w,
      letterSpacing: ls ?? (s >= 20 ? -0.5 : -0.15),
      height: h,
    );

TextStyle _iosNum(double s, {Color? c, FontWeight w = FontWeight.w600, double? ls}) =>
    GoogleFonts.plusJakartaSans(
      fontSize: s,
      color: c ?? Colors.white,
      fontWeight: w,
      letterSpacing: ls ?? -0.2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

Color _fade(Color c, double k) => c.withValues(alpha: math.min(1.0, math.max(0.0, c.a * k)));

final _palette = <Color>[_redHi, _sky, _emerald, _violet, _gold, _rose];
Color _pal(int i) => _palette[i % _palette.length];

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

// ───────────────────────── Ranges & buckets ─────────────────────────
enum _Unit { hour, day, week, month }

class _Range {
  const _Range(this.start, this.end);
  final DateTime start; // dahil
  final DateTime end; // hariç

  int get days => DateTime.utc(end.year, end.month, end.day)
      .difference(DateTime.utc(start.year, start.month, start.day))
      .inDays;
  bool has(DateTime d) => !d.isBefore(start) && d.isBefore(end);

  _Range get previous {
    final n = days;
    return _Range(DateTime(start.year, start.month, start.day - n), start);
  }
}

const _presets = ['today', '7d', '30d', '90d', 'month', 'lastmonth', 'ytd', '12m', 'custom'];
const _presetLabels = {
  'today': 'Today',
  '7d': '7D',
  '30d': '30D',
  '90d': '90D',
  'month': 'This month',
  'lastmonth': 'Last month',
  'ytd': 'YTD',
  '12m': '12M',
  'custom': 'Custom',
};

_Range _rangeFor(String p, DateTimeRange? custom) {
  final n = DateTime.now();
  final tomorrow = DateTime(n.year, n.month, n.day + 1);
  switch (p) {
    case 'today':
      return _Range(DateTime(n.year, n.month, n.day), tomorrow);
    case '7d':
      return _Range(DateTime(n.year, n.month, n.day - 6), tomorrow);
    case '90d':
      return _Range(DateTime(n.year, n.month, n.day - 89), tomorrow);
    case 'month':
      return _Range(DateTime(n.year, n.month, 1), tomorrow);
    case 'lastmonth':
      return _Range(DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 1));
    case 'ytd':
      return _Range(DateTime(n.year, 1, 1), tomorrow);
    case '12m':
      return _Range(DateTime(n.year, n.month, n.day - 364), tomorrow);
    case 'custom':
      if (custom != null) {
        return _Range(
          DateTime(custom.start.year, custom.start.month, custom.start.day),
          DateTime(custom.end.year, custom.end.month, custom.end.day + 1),
        );
      }
      return _Range(DateTime(n.year, n.month, n.day - 29), tomorrow);
    default:
      return _Range(DateTime(n.year, n.month, n.day - 29), tomorrow);
  }
}

String _rangeText(_Range r) {
  final f = DateFormat('d MMM yyyy');
  final last = DateTime(r.end.year, r.end.month, r.end.day - 1);
  if (r.days <= 1) return f.format(r.start);
  return '${f.format(r.start)} – ${f.format(last)}';
}

_Unit _unitFor(_Range r, String g) {
  switch (g) {
    case 'day':
      return _Unit.day;
    case 'week':
      return _Unit.week;
    case 'month':
      return _Unit.month;
  }
  final d = r.days;
  if (d <= 2) return _Unit.hour;
  if (d <= 31) return _Unit.day;
  if (d <= 140) return _Unit.week;
  return _Unit.month;
}

DateTime _floor(DateTime d, _Unit u) {
  switch (u) {
    case _Unit.hour:
      return DateTime(d.year, d.month, d.day, d.hour);
    case _Unit.day:
      return DateTime(d.year, d.month, d.day);
    case _Unit.week:
      return DateTime(d.year, d.month, d.day - (d.weekday - 1));
    case _Unit.month:
      return DateTime(d.year, d.month, 1);
  }
}

DateTime _next(DateTime d, _Unit u) {
  switch (u) {
    case _Unit.hour:
      return DateTime(d.year, d.month, d.day, d.hour + 1);
    case _Unit.day:
      return DateTime(d.year, d.month, d.day + 1);
    case _Unit.week:
      return DateTime(d.year, d.month, d.day + 7);
    case _Unit.month:
      return DateTime(d.year, d.month + 1, 1);
  }
}

class _B {
  const _B(this.start, this.end, this.label);
  final DateTime start;
  final DateTime end;
  final String label;
}

String _labelOf(DateTime d, _Unit u, bool long) {
  switch (u) {
    case _Unit.hour:
      return DateFormat('HH').format(d);
    case _Unit.day:
    case _Unit.week:
      return DateFormat('d MMM').format(d);
    case _Unit.month:
      return DateFormat(long ? 'MMM yy' : 'MMM').format(d);
  }
}

List<_B> _makeBuckets(_Range r, _Unit u) {
  final raw = <DateTime>[];
  var cur = _floor(r.start, u);
  var guard = 0;
  while (cur.isBefore(r.end) && guard++ < 800) {
    raw.add(cur);
    cur = _next(cur, u);
  }
  final long = u == _Unit.month && raw.length > 12;
  return [for (final d in raw) _B(d, _next(d, u), _labelOf(d, u, long))];
}

List<double> _bin<T>(Iterable<T> items, DateTime Function(T) at, double Function(T) v, List<_B> bs) {
  final out = List<double>.filled(bs.length, 0);
  if (bs.isEmpty) return out;
  for (final it in items) {
    final d = at(it);
    for (var i = 0; i < bs.length; i++) {
      if (!d.isBefore(bs[i].start) && d.isBefore(bs[i].end)) {
        out[i] += v(it);
        break;
      }
    }
  }
  return out;
}

List<double> _distinctBin(Iterable<AppInvoice> items, List<_B> bs) {
  final sets = List.generate(bs.length, (_) => <String>{});
  for (final i in items) {
    for (var k = 0; k < bs.length; k++) {
      if (!i.issuedAt.isBefore(bs[k].start) && i.issuedAt.isBefore(bs[k].end)) {
        sets[k].add(_custKey(i));
        break;
      }
    }
  }
  return [for (final s in sets) s.length.toDouble()];
}

// ───────────────────────── Domain helpers ─────────────────────────
DateTime _ms(int v) => DateTime.fromMillisecondsSinceEpoch(v);

String _invState(AppInvoice i) {
  final s = i.status.trim().toLowerCase();
  if (s == 'paid' || s == 'completed' || s == 'settled') return 'paid';
  if (s == 'overdue' || s == 'late') return 'overdue';
  if (s == 'void' || s == 'cancelled' || s == 'canceled' || s == 'refunded' || s == 'draft') return 'void';
  return 'pending';
}

String _custKey(AppInvoice i) => i.customerId.isNotEmpty ? i.customerId : i.customerName;
String _custLabel(AppInvoice i) =>
    i.customerName.trim().isNotEmpty ? i.customerName.trim() : (i.customerId.isNotEmpty ? i.customerId : 'Walk-in');

bool _isDelivered(AppJobOrder j) => j.stage.trim().toLowerCase() == 'delivered';
int _deliveredAt(AppJobOrder j) => j.closedAt > 0 ? j.closedAt : (j.stageChangedAt > 0 ? j.stageChangedAt : j.createdAt);
String _svc(String s) => s.trim().isEmpty ? 'Unspecified' : s.trim();

String _srcLabel(String s) {
  final t = s.trim().toLowerCase();
  if (t.isEmpty) return 'Customer app';
  if (t == 'admin') return 'Admin panel';
  return t[0].toUpperCase() + t.substring(1);
}

double _avgTurnMin(Iterable<AppJobOrder> delivered) {
  var sum = 0.0;
  var n = 0;
  for (final j in delivered) {
    final d = _deliveredAt(j) - j.createdAt;
    if (j.createdAt > 0 && d > 0) {
      sum += d / 60000;
      n++;
    }
  }
  return n == 0 ? 0 : sum / n;
}

String _dur(double min) {
  final m = min.round();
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

Map<String, double> _group<T>(Iterable<T> items, String Function(T) key, double Function(T) v) {
  final m = <String, double>{};
  for (final it in items) {
    final k = key(it);
    m[k] = (m[k] ?? 0) + v(it);
  }
  return m;
}

List<MapEntry<String, double>> _topN(Map<String, double> m, int n) {
  final list = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  if (list.length <= n) return list;
  final head = list.take(n - 1).toList();
  final rest = list.skip(n - 1).fold<double>(0, (a, e) => a + e.value);
  return [...head, MapEntry('Other', rest)];
}

double? _pct(double cur, double prev) {
  if (prev == 0) return cur == 0 ? 0.0 : null;
  return (cur - prev) / prev * 100;
}

String _money(double v) => Fmt.egp(v);
String _count(double v) => Fmt.number(v.round());
String _pctText(double v) => '${v.toStringAsFixed(1)}%';

// ───────────────────────── Data slices ─────────────────────────
class _Src {
  const _Src({
    required this.invoices,
    required this.appts,
    required this.jobs,
    required this.members,
    required this.suppliers,
    required this.log,
    required this.cfg,
  });
  final List<AppInvoice> invoices;
  final List<AppAppointment> appts;
  final List<AppJobOrder> jobs;
  final List<AppLoyaltyMember> members;
  final List<AppSupplier> suppliers;
  final List<AppLoyaltyLog> log;
  final AppLoyaltyConfig cfg;
}

class _PO {
  const _PO(this.s, this.o);
  final AppSupplier s;
  final AppSupplierOrder o;
}

class _Slice {
  _Slice({
    required this.invoices,
    required this.paid,
    required this.appts,
    required this.opened,
    required this.delivered,
    required this.joined,
    required this.pos,
    required this.log,
    required this.collections,
  });
  final List<AppInvoice> invoices;
  final List<AppInvoice> paid;
  final List<AppAppointment> appts;
  final List<AppJobOrder> opened;
  final List<AppJobOrder> delivered;
  final List<AppLoyaltyMember> joined;
  final List<_PO> pos;
  final List<AppLoyaltyLog> log;

  /// Dönem içinde ödeme tarihine göre tahsilatlar (Dashboard ile aynı tanım, M-01).
  final List<InvoiceCollection> collections;

  double get collected => collections.fold<double>(0, (a, e) => a + e.amount);
  double get billed => invoices.fold<double>(0, (a, i) => a + i.total);
  double get avgTicket => paid.isEmpty ? 0 : paid.fold<double>(0, (a, i) => a + i.total) / paid.length;
  Iterable<AppInvoice> get unpaid => invoices.where((i) => _invState(i) != 'paid' && invoiceOutstanding(i) > 0);
  double get outstanding => unpaid.fold<double>(0, (a, i) => a + invoiceOutstanding(i));
  List<AppAppointment> get bookings => appts.where((a) => a.status != 'cancelled').toList();
  int get active => invoices.map(_custKey).where((k) => k.isNotEmpty).toSet().length;
  double get issued => log.where((l) => l.delta > 0).fold<double>(0, (a, l) => a + l.delta);
  double get spent => log.where((l) => l.delta < 0).fold<double>(0, (a, l) => a + l.delta.abs());
  double get poSpend => pos.fold<double>(0, (a, p) => a + p.o.total);
  double get cancelRate => appts.isEmpty ? 0 : appts.where((a) => a.status == 'cancelled').length / appts.length * 100;
  double get returningRate {
    final counts = <String, int>{};
    for (final i in invoices) {
      final k = _custKey(i);
      if (k.isEmpty) continue;
      counts[k] = (counts[k] ?? 0) + 1;
    }
    if (counts.isEmpty) return 0;
    return counts.values.where((c) => c >= 2).length / counts.length * 100;
  }
}

_Slice _slice(_Src s, _Range r) {
  final inv = s.invoices.where((i) => _invState(i) != 'void' && r.has(i.issuedAt)).toList();
  return _Slice(
    invoices: inv,
    paid: inv.where((i) => _invState(i) == 'paid').toList(),
    appts: s.appts.where((a) => r.has(a.start)).toList(),
    opened: s.jobs.where((j) => j.createdAt > 0 && r.has(_ms(j.createdAt))).toList(),
    delivered: s.jobs.where((j) => _isDelivered(j) && _deliveredAt(j) > 0 && r.has(_ms(_deliveredAt(j)))).toList(),
    joined: s.members.where((m) => r.has(m.joinedAt)).toList(),
    pos: [
      for (final sp in s.suppliers)
        for (final o in sp.orders)
          if (o.status != 'cancelled' && o.createdAt > 0 && r.has(_ms(o.createdAt))) _PO(sp, o),
    ],
    log: s.log.where((l) => l.at > 0 && r.has(_ms(l.at))).toList(),
    collections: collectionsOf(s.invoices).where((e) => r.has(e.at)).toList(),
  );
}

class _Ctx {
  _Ctx({
    required this.src,
    required this.cur,
    required this.prev,
    required this.bs,
    required this.pbs,
    required this.compare,
    required this.unit,
    required this.range,
  });
  final _Src src;
  final _Slice cur;
  final _Slice prev;
  final List<_B> bs;
  final List<_B> pbs;
  final bool compare;
  final _Unit unit;
  final _Range range;

  List<String> get labels => [for (final b in bs) b.label];

  List<double> series<T>(Iterable<T> items, DateTime Function(T) at, double Function(T) v) => _bin(items, at, v, bs);

  List<double> prevSeries<T>(Iterable<T> items, DateTime Function(T) at, double Function(T) v) {
    final raw = _bin(items, at, v, pbs);
    return [for (var i = 0; i < bs.length; i++) i < raw.length ? raw[i] : 0.0];
  }

  List<double?> prevLine<T>(Iterable<T> items, DateTime Function(T) at, double Function(T) v) {
    final raw = _bin(items, at, v, pbs);
    return [for (var i = 0; i < bs.length; i++) i < raw.length ? raw[i] : null];
  }
}

// ───────────────────────── KPI model ─────────────────────────
class _Kpi {
  const _Kpi({
    required this.label,
    required this.icon,
    required this.color,
    required this.cur,
    required this.prev,
    required this.fmt,
    this.spark = const [],
    this.lower = false,
    this.hint,
    this.snapshot = false,
  });
  final String label;
  final IconData icon;
  final Color color;
  final double cur;
  final double prev;
  final String Function(double) fmt;
  final List<double> spark;
  final bool lower;
  final String? hint;
  final bool snapshot;
}

List<double> _div(List<double> a, List<double> b) => [for (var i = 0; i < a.length; i++) b[i] == 0 ? 0.0 : a[i] / b[i]];

Color _tierColor(String t) {
  switch (t) {
    case 'Platinum':
      return _sky;
    case 'Gold':
      return _gold;
    case 'Silver':
      return const Color(0xFFB4BCC8);
    default:
      return const Color(0xFFCD7F32);
  }
}

// ───────────────────────── Page ─────────────────────────
class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  String _tab = 'overview';
  String _preset = '30d';
  DateTimeRange? _custom;
  bool _compare = true;
  String _gran = 'auto';
  String _basis = 'collected';

  // Gider & bordro sekmesi verisi (build'de güncellenir; diğer sekmeleri bekletmez).
  List<AppExpense> _exp = const [];
  List<AppStaff> _staff = const [];
  List<StaffTx> _tx = const [];
  Map<String, List<AppExpense>>? _branchExp;
  Map<String, String> _branchNames = const {};
  String _branchKey = kMainBranchKey;
  bool _finOk = false;
  bool _compOk = false;

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final res = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year, now.month, now.day + 1),
      initialDateRange: _custom ?? DateTimeRange(start: DateTime(now.year, now.month, now.day - 29), end: DateTime(now.year, now.month, now.day)),
      helpText: tr('Report period'),
    );
    if (res != null && mounted) {
      setState(() {
        _custom = res;
        _preset = 'custom';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final invA = ref.watch(invoicesProvider);
    final apA = ref.watch(appointmentsProvider);
    final jobA = ref.watch(liveJobsProvider);
    final memA = ref.watch(loyaltyMembersProvider);
    final supA = ref.watch(suppliersProvider);
    final logA = ref.watch(loyaltyLogProvider);
    final cfg = ref.watch(loyaltyConfigProvider).asData?.value ?? const AppLoyaltyConfig();

    final loaded = invA.asData != null && apA.asData != null && jobA.asData != null && memA.asData != null;
    final error = invA.hasError ? invA.error : (apA.hasError ? apA.error : (jobA.hasError ? jobA.error : (memA.hasError ? memA.error : null)));

    // Gider & bordro: yalnızca expenses.view izni olanlar görür; tutarlar aktif şube kapsamında.
    final scope = ref.watch(accessScopeProvider);
    _finOk = scope.can(Perms.expensesView);
    _compOk = scope.can(Perms.staffCompensation) || scope.can(Perms.financeSensitive);
    if (!_finOk && _tab == 'expenses') _tab = 'overview';
    var finLoaded = true;
    if (_finOk) {
      final expA = ref.watch(expensesProvider);
      final stA = ref.watch(staffListProvider);
      final txA = ref.watch(staffTxProvider);
      _exp = expA.asData?.value ?? const [];
      _staff = stA.asData?.value ?? const [];
      _tx = txA.asData?.value ?? const [];
      finLoaded = expA.asData != null || expA.hasError;
      _branchKey = branchKeyFor(ref.watch(activeBranchIdProvider));
      final brs = ref.watch(branchesProvider).asData?.value ?? const <AppBranch>[];
      _branchNames = {kMainBranchKey: tr('Main branch'), for (final b in brs) if (!b.isCenter) b.id: b.name};
      // Şube kırılımı yalnızca ana şube görünümünde ve bu sekmede dinlenir.
      _branchExp = (_tab == 'expenses' && _branchKey == kMainBranchKey) ? ref.watch(allBranchExpensesProvider).asData?.value : null;
    }

    final range = _rangeFor(_preset, _custom);
    final unit = _unitFor(range, _gran);

    _Ctx? ctx;
    if (loaded) {
      final src = _Src(
        invoices: invA.asData!.value,
        appts: apA.asData!.value,
        jobs: jobA.asData!.value,
        members: memA.asData!.value,
        suppliers: supA.asData?.value ?? const <AppSupplier>[],
        log: logA.asData?.value ?? const <AppLoyaltyLog>[],
        cfg: cfg,
      );
      final prevR = range.previous;
      ctx = _Ctx(
        src: src,
        cur: _slice(src, range),
        prev: _slice(src, prevR),
        bs: _makeBuckets(range, unit),
        pbs: _makeBuckets(prevR, unit),
        compare: _compare,
        unit: unit,
        range: range,
      );
    }

    Widget contentBody;
    if (!loaded || (_tab == 'expenses' && !finLoaded)) {
      contentBody = error != null ? _ErrorBox(message: '$error') : const _Skeleton();
    } else {
      final c = ctx!;
      contentBody = AnimatedSwitcher(
        duration: const Duration(milliseconds: 320),
        switchInCurve: _ease,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, if (current != null) current],
        ),
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero).animate(anim),
            child: child,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey('$_tab|$_preset|${_custom?.start}|${_custom?.end}|$_gran|$_compare|$_basis'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ..._topStrip(c),
              const SizedBox(height: 16),
              _StageAndRailLayout(
                stageSections: _stageSections(c),
                railSections: _railSections(c),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: _PageBackdrop()),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              _TitleHeader(
                rangeText: _rangeText(range),
                compare: _compare,
                enabled: ctx != null,
                onExport: ctx == null ? () {} : () => _export(ctx!),
              ),
              const SizedBox(height: 22),
              _ControlDock(
                tab: _tab,
                showExpenses: _finOk,
                preset: _preset,
                gran: _gran,
                compare: _compare,
                rangeText: _rangeText(range),
                onTabChanged: (v) => setState(() => _tab = v),
                onPresetChanged: (v) {
                  if (v == 'custom') {
                    _pickCustom();
                  } else {
                    setState(() => _preset = v);
                  }
                },
                onPickCustom: _pickCustom,
                onToggleCompare: () => setState(() => _compare = !_compare),
                onGranChanged: (v) => setState(() => _gran = v),
              ),
              const SizedBox(height: 18),
              contentBody,
              const SizedBox(height: 18),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _export(_Ctx c) async {
    if (!AccessGuard.can(Perms.reportsExport)) {
      Toast.show(context, title: 'Access restricted', message: 'You do not have permission to perform this action.', tone: StatusTone.danger);
      return;
    }
    String cell(String s) => (s.contains(',') || s.contains('"') || s.contains('\n')) ? '"${s.replaceAll('"', '""')}"' : s;
    final kpis = [..._overviewKpis(c), ..._revenueKpis(c)];
    final billed = c.series(c.cur.invoices, (i) => i.issuedAt, (i) => i.total);
    final coll = c.series(c.cur.collections, (e) => e.at, (e) => e.amount);
    final opened = c.series(c.cur.opened, (j) => _ms(j.createdAt), (_) => 1.0);
    final deliv = c.series(c.cur.delivered, (j) => _ms(_deliveredAt(j)), (_) => 1.0);
    final books = c.series(c.cur.bookings, (a) => a.start, (_) => 1.0);
    final joined = c.series(c.cur.joined, (m) => m.joinedAt, (_) => 1.0);
    final issued = c.series(c.cur.log.where((l) => l.delta > 0), (l) => _ms(l.at), (l) => l.delta.toDouble());
    final spent = c.series(c.cur.log.where((l) => l.delta < 0), (l) => _ms(l.at), (l) => l.delta.abs().toDouble());
    final pos = c.series(c.cur.pos, (p) => _ms(p.o.createdAt), (p) => p.o.total);

    final rows = <List<String>>[
      ['Revline report', _rangeText(c.range)],
      ['Previous period', _rangeText(c.range.previous)],
      [],
      ['Metric', 'Current', 'Previous', 'Change %'],
      for (final k in kpis.where((k) => !k.snapshot))
        [k.label, k.cur.toStringAsFixed(2), k.prev.toStringAsFixed(2), _pct(k.cur, k.prev)?.toStringAsFixed(1) ?? 'new'],
      [],
      ['Period', 'Billed', 'Collected', 'Jobs opened', 'Jobs delivered', 'Bookings', 'New customers', 'Points issued', 'Points spent', 'Purchases'],
      for (var i = 0; i < c.bs.length; i++)
        [
          c.bs[i].label,
          billed[i].toStringAsFixed(2),
          coll[i].toStringAsFixed(2),
          '${opened[i].round()}',
          '${deliv[i].round()}',
          '${books[i].round()}',
          '${joined[i].round()}',
          '${issued[i].round()}',
          '${spent[i].round()}',
          pos[i].toStringAsFixed(2),
        ],
      if (_finOk) ..._expenseExportRows(c),
    ];
    final csv = rows.map((r) => r.map(cell).join(',')).join('\n');
    await Clipboard.setData(ClipboardData(text: csv));
    if (!mounted) return;
    Toast.show(context, title: 'CSV copied', message: '${c.bs.length} periods · paste into Excel or Google Sheets.');
  }

  List<Widget> _topStrip(_Ctx c) {
    switch (_tab) {
      case 'revenue':
        return [_KpiGrid(items: _revenueKpis(c), compare: c.compare)];
      case 'customers':
        return [_KpiGrid(items: _customerKpis(c), compare: c.compare)];
      case 'services':
        return [_KpiGrid(items: _serviceKpis(c), compare: c.compare)];
      case 'operations':
        return [_KpiGrid(items: _operationsKpis(c), compare: c.compare)];
      case 'purchasing':
        return [_KpiGrid(items: _purchasingKpis(c), compare: c.compare)];
      case 'expenses':
        return [_KpiGrid(items: _expenseKpis(c), compare: c.compare)];
      case 'loyalty':
        return [_KpiGrid(items: _loyaltyKpis(c), compare: c.compare)];
      case 'technicians':
        return const [];
      default:
        return [_KpiGrid(items: _overviewKpis(c), compare: c.compare)];
    }
  }

  List<Widget> _stageSections(_Ctx c) {
    switch (_tab) {
      case 'revenue':
        return _revenueStage(c);
      case 'customers':
        return _customersStage(c);
      case 'services':
        return _servicesStage(c);
      case 'operations':
        return _operationsStage(c);
      case 'purchasing':
        return _purchasingStage(c);
      case 'expenses':
        return _expenseStage(c);
      case 'loyalty':
        return _loyaltyStage(c);
      case 'technicians':
        return _techniciansStage(c);
      default:
        return _overviewStage(c);
    }
  }

  List<Widget> _railSections(_Ctx c) {
    switch (_tab) {
      case 'revenue':
        return _revenueRail(c);
      case 'customers':
        return _customersRail(c);
      case 'services':
        return _servicesRail(c);
      case 'operations':
        return _operationsRail(c);
      case 'purchasing':
        return _purchasingRail(c);
      case 'expenses':
        return _expenseRail(c);
      case 'loyalty':
        return _loyaltyRail(c);
      case 'technicians':
        return _techniciansRail(c);
      default:
        return _overviewRail(c);
    }
  }

  Widget _legend(List<(String, Color)> items) => Wrap(
    spacing: 12,
    runSpacing: 6,
    children: [
      for (final e in items)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: e.$2, shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Text(e.$1, style: _ios(11, c: Colors.white.withValues(alpha: 0.65))),
          ],
        ),
    ],
  );

  // ═════════════════════════ Overview ═════════════════════════
  List<_Kpi> _overviewKpis(_Ctx c) {
    final cur = c.cur;
    final prev = c.prev;
    final collSeries = c.series(cur.collections, (e) => e.at, (e) => e.amount);
    final paidCount = c.series(cur.paid, (i) => i.issuedAt, (_) => 1.0);
    return [
      _Kpi(label: 'Collected', icon: LucideIcons.trendingUp, color: _emerald, cur: cur.collected, prev: prev.collected, fmt: _money, spark: collSeries),
      _Kpi(label: 'Billed', icon: LucideIcons.fileText, color: _sky, cur: cur.billed, prev: prev.billed, fmt: _money, spark: c.series(cur.invoices, (i) => i.issuedAt, (i) => i.total)),
      _Kpi(label: 'Avg ticket', icon: LucideIcons.creditCard, color: _violet, cur: cur.avgTicket, prev: prev.avgTicket, fmt: _money, spark: _div(c.series(cur.paid, (i) => i.issuedAt, (i) => i.total), paidCount)),
      _Kpi(label: 'Unpaid in period', icon: LucideIcons.alertTriangle, color: _rose, cur: cur.outstanding, prev: prev.outstanding, fmt: _money, lower: true, spark: c.series(cur.unpaid, (i) => i.issuedAt, (i) => invoiceOutstanding(i))),
      _Kpi(label: 'Jobs delivered', icon: LucideIcons.flag, color: _emerald, cur: cur.delivered.length.toDouble(), prev: prev.delivered.length.toDouble(), fmt: _count, spark: c.series(cur.delivered, (j) => _ms(_deliveredAt(j)), (_) => 1.0)),
      _Kpi(label: 'Bookings', icon: LucideIcons.calendarClock, color: _redHi, cur: cur.bookings.length.toDouble(), prev: prev.bookings.length.toDouble(), fmt: _count, spark: c.series(cur.bookings, (a) => a.start, (_) => 1.0)),
      _Kpi(label: 'New customers', icon: LucideIcons.users, color: _sky, cur: cur.joined.length.toDouble(), prev: prev.joined.length.toDouble(), fmt: _count, spark: c.series(cur.joined, (m) => m.joinedAt, (_) => 1.0)),
      _Kpi(label: 'Active customers', icon: LucideIcons.user, color: _redHi, cur: cur.active.toDouble(), prev: prev.active.toDouble(), fmt: _count, spark: _distinctBin(cur.invoices, c.bs)),
    ];
  }

  List<MapEntry<String, double>> _serviceCounts(_Ctx c) {
    final fromJobs = _group(c.cur.opened, (j) => _svc(j.service), (_) => 1.0);
    if (fromJobs.isNotEmpty) return _topN(fromJobs, 6);
    return _topN(_group(c.cur.bookings, (a) => _svc(a.service), (_) => 1.0), 6);
  }

  List<Widget> _overviewStage(_Ctx c) {
    return [
      _ChartCard(
        title: 'Revenue trajectory',
        subtitle: 'Collected invoices per ${c.unit.name}',
        accent: _redHi,
        trailing: _legend([('Collected', _redHi), if (c.compare) ('Previous', Colors.white.withValues(alpha: 0.45))]),
        child: _LineW(
          labels: c.labels,
          fmtY: (v) => Fmt.compact(v),
          fmtTip: _money,
          series: [
            _LS('Collected', c.series(c.cur.collections, (e) => e.at, (e) => e.amount), _redHi, area: true),
            if (c.compare) _LS('Previous', c.prevLine(c.prev.collections, (e) => e.at, (e) => e.amount), Colors.white.withValues(alpha: 0.45), dashed: true),
          ],
        ),
      ),
      _ChartCard(
        title: 'Workshop activity',
        subtitle: 'Job orders opened vs delivered',
        accent: _sky,
        trailing: _legend([('Opened', _sky), ('Delivered', _emerald)]),
        child: _BarW(
          labels: c.labels,
          fmtY: _count,
          series: [
            _BS('Opened', c.series(c.cur.opened, (j) => _ms(j.createdAt), (_) => 1.0), _sky),
            _BS('Delivered', c.series(c.cur.delivered, (j) => _ms(_deliveredAt(j)), (_) => 1.0), _emerald),
          ],
        ),
      ),
    ];
  }

  List<Widget> _overviewRail(_Ctx c) {
    final svc = _serviceCounts(c);
    final top = _topN(_group(c.cur.paid, _custLabel, (i) => i.total), 6);
    final openJobs = c.src.jobs.where((j) => !_isDelivered(j)).length;
    final collectionRate = c.cur.billed == 0 ? 0.0 : (c.cur.collected / c.cur.billed * 100).clamp(0.0, 100.0);
    return [
      _SignalCard(
        title: 'Collection pulse',
        badge: '${collectionRate.toStringAsFixed(1)}%',
        color: _emerald,
        progress: collectionRate / 100,
        subtitle: '${_money(c.cur.collected)} collected of ${_money(c.cur.billed)} billed',
        stats: [
          ('Repeat rate', _pctText(c.cur.returningRate)),
          ('Open bay', '$openJobs jobs'),
        ],
      ),
      _ChartCard(
        title: 'Service mix',
        subtitle: c.cur.opened.isNotEmpty ? 'Share of job orders' : 'Share of bookings',
        accent: _violet,
        child: _Donut(
          items: [for (var i = 0; i < svc.length; i++) _DonutItem(svc[i].key, svc[i].value, _pal(i))],
          fmt: _count,
          centerLabel: 'Jobs',
        ),
      ),
      // Top customers dikey düzende ve Service mix kartının hemen altında
      _ChartCard(
        title: 'Top customers',
        subtitle: 'By collected revenue',
        accent: _redHi,
        child: _TopCustomersColumn(
          items: [for (var i = 0; i < top.length; i++) _HItem(top[i].key, top[i].value, _pal(i))],
          fmt: _money,
        ),
      ),
    ];
  }

  // ═════════════════════════ Revenue ═════════════════════════
  List<_Kpi> _revenueKpis(_Ctx c) {
    final cur = c.cur;
    final prev = c.prev;
    double rate(_Slice s) => s.billed == 0 ? 0 : s.collected / s.billed * 100;
    final collSeries = c.series(cur.collections, (e) => e.at, (e) => e.amount);
    final billSeries = c.series(cur.invoices, (i) => i.issuedAt, (i) => i.total);
    return [
      _Kpi(label: 'Collected', icon: LucideIcons.trendingUp, color: _emerald, cur: cur.collected, prev: prev.collected, fmt: _money, spark: collSeries),
      _Kpi(label: 'Billed', icon: LucideIcons.fileText, color: _sky, cur: cur.billed, prev: prev.billed, fmt: _money, spark: billSeries),
      _Kpi(label: 'Collection rate', icon: LucideIcons.checkCircle2, color: _redHi, cur: rate(cur), prev: rate(prev), fmt: _pctText, spark: _div(collSeries, billSeries).map((e) => e * 100).toList()),
      _Kpi(label: 'Invoices', icon: LucideIcons.creditCard, color: _violet, cur: cur.invoices.length.toDouble(), prev: prev.invoices.length.toDouble(), fmt: _count, spark: c.series(cur.invoices, (i) => i.issuedAt, (_) => 1.0)),
    ];
  }

  List<Widget> _revenueStage(_Ctx c) {
    final byCollected = _basis == 'collected';
    final curItems = byCollected ? c.cur.paid : c.cur.invoices;
    final prevItems = byCollected ? c.prev.paid : c.prev.invoices;

    List<double> stateSeries(String s) =>
        c.series(c.cur.invoices.where((i) => _invState(i) == s), (i) => i.issuedAt, (i) => i.total);

    final byCust = <String, List<double>>{};
    for (final i in c.cur.invoices) {
      final e = byCust.putIfAbsent(_custLabel(i), () => [0, 0, 0]);
      e[0] += 1;
      e[1] += i.total;
      if (_invState(i) == 'paid') e[2] += i.total;
    }
    final custRows = byCust.entries.toList()..sort((a, b) => b.value[1].compareTo(a.value[1]));

    return [
      _ChartCard(
        title: byCollected ? 'Collected revenue' : 'Billed revenue',
        subtitle: 'Per ${c.unit.name} · ${_rangeText(c.range)}',
        accent: _redHi,
        trailing: Wrap(
          spacing: 12,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _legend([('Current', _redHi), if (c.compare) ('Previous', Colors.white.withValues(alpha: 0.45))]),
            _Segmented(
              items: const ['collected', 'billed'],
              labels: const {'collected': 'Collected', 'billed': 'Billed'},
              value: _basis,
              itemWidth: 92,
              onChanged: (v) => setState(() => _basis = v),
            ),
          ],
        ),
        child: _LineW(
          labels: c.labels,
          fmtY: (v) => Fmt.compact(v),
          fmtTip: _money,
          series: [
            _LS('Current', c.series(curItems, (i) => i.issuedAt, (i) => i.total), _redHi, area: true),
            if (c.compare) _LS('Previous', c.prevLine(prevItems, (i) => i.issuedAt, (i) => i.total), Colors.white.withValues(alpha: 0.45), dashed: true),
          ],
        ),
      ),
      _ChartCard(
        title: 'Invoice status',
        subtitle: 'Billed amount by payment status',
        accent: _sky,
        trailing: _legend([('Paid', _emerald), ('Pending', _gold), ('Overdue', _rose)]),
        child: _BarW(
          labels: c.labels,
          fmtY: (v) => Fmt.compact(v),
          fmtTip: _money,
          stacked: true,
          series: [
            _BS('Paid', stateSeries('paid'), _emerald),
            _BS('Pending', stateSeries('pending'), _gold),
            _BS('Overdue', stateSeries('overdue'), _rose),
          ],
        ),
      ),
      _ChartCard(
        title: 'Customer ledger',
        subtitle: 'Top 8 by billed amount',
        accent: _violet,
        child: _Tbl(
          cols: const [
            _Col('Customer', flex: 4),
            _Col('Invoices', right: true, mono: true),
            _Col('Billed', flex: 2, right: true, mono: true),
            _Col('Collected', flex: 2, right: true, mono: true),
            _Col('Outstanding', flex: 2, right: true, mono: true),
          ],
          rows: [
            for (final e in custRows.take(8)) [e.key, '${e.value[0].round()}', _money(e.value[1]), _money(e.value[2]), _money(e.value[1] - e.value[2])],
          ],
        ),
      ),
    ];
  }

  List<Widget> _revenueRail(_Ctx c) {
    final now = DateTime.now();
    final aging = <double>[0, 0, 0, 0];
    for (final i in c.src.invoices) {
      final st = _invState(i);
      if (st != 'pending' && st != 'overdue') continue;
      final open = invoiceOutstanding(i);
      if (open <= 0) continue;
      final age = now.difference(i.issuedAt).inDays;
      aging[age <= 30 ? 0 : (age <= 60 ? 1 : (age <= 90 ? 2 : 3))] += open;
    }
    final agingTotal = aging.fold<double>(0, (a, b) => a + b);

    final wd = List<double>.filled(7, 0);
    for (final i in c.cur.paid) {
      wd[i.issuedAt.weekday - 1] += i.total;
    }

    return [
      _ChartCard(
        title: 'Receivables aging',
        subtitle: '${_money(agingTotal)} unpaid, all time',
        accent: _rose,
        child: _HBars(
          items: [
            _HItem('0–30 days', aging[0], _emerald),
            _HItem('31–60 days', aging[1], _sky),
            _HItem('61–90 days', aging[2], _violet),
            _HItem('90+ days', aging[3], _rose),
          ],
          fmt: _money,
        ),
      ),
      _ChartCard(
        title: 'Best weekdays',
        subtitle: 'Collected revenue by day of week',
        accent: _redHi,
        child: _BarW(
          labels: _weekdays,
          fmtY: (v) => Fmt.compact(v),
          fmtTip: _money,
          height: 190,
          series: [_BS('Collected', wd, _redHi)],
        ),
      ),
    ];
  }

  // ═════════════════════════ Customers ═════════════════════════
  List<_Kpi> _customerKpis(_Ctx c) {
    final cur = c.cur;
    final prev = c.prev;
    final avgSpend = cur.active == 0 ? 0.0 : cur.collected / cur.active;
    final avgSpendPrev = prev.active == 0 ? 0.0 : prev.collected / prev.active;
    return [
      _Kpi(label: 'New customers', icon: LucideIcons.users, color: _redHi, cur: cur.joined.length.toDouble(), prev: prev.joined.length.toDouble(), fmt: _count, spark: c.series(cur.joined, (m) => m.joinedAt, (_) => 1.0)),
      _Kpi(label: 'Active customers', icon: LucideIcons.user, color: _emerald, cur: cur.active.toDouble(), prev: prev.active.toDouble(), fmt: _count, spark: _distinctBin(cur.invoices, c.bs)),
      _Kpi(label: 'Returning rate', icon: LucideIcons.rotateCcw, color: _sky, cur: cur.returningRate, prev: prev.returningRate, fmt: _pctText),
      _Kpi(label: 'Avg spend / customer', icon: LucideIcons.creditCard, color: _violet, cur: avgSpend, prev: avgSpendPrev, fmt: _money),
    ];
  }

  List<Widget> _customersStage(_Ctx c) {
    final cur = c.cur;
    final prev = c.prev;
    final top = _topN(_group(cur.paid, _custLabel, (i) => i.total), 8);

    return [
      _ChartCard(
        title: 'New customers',
        subtitle: 'Joined per ${c.unit.name}',
        accent: _redHi,
        trailing: _legend([('Current', _redHi), if (c.compare) ('Previous', Colors.white.withValues(alpha: 0.35))]),
        child: _BarW(
          labels: c.labels,
          fmtY: _count,
          series: [
            _BS('Current', c.series(cur.joined, (m) => m.joinedAt, (_) => 1.0), _redHi),
            if (c.compare) _BS('Previous', c.prevSeries(prev.joined, (m) => m.joinedAt, (_) => 1.0), Colors.white.withValues(alpha: 0.35)),
          ],
        ),
      ),
      _ChartCard(
        title: 'Top spenders',
        subtitle: 'Collected revenue in period',
        accent: _sky,
        child: _TopCustomersColumn(
          items: [for (var i = 0; i < top.length; i++) _HItem(top[i].key, top[i].value, _pal(i))],
          fmt: _money,
        ),
      ),
    ];
  }

  List<Widget> _customersRail(_Ctx c) {
    final cur = c.cur;
    final now = DateTime.now();
    final tiers = {for (final t in AppLoyaltyConfig.tierNames) t: c.src.members.where((m) => m.tier == t).length.toDouble()};
    final counts = <String, int>{};
    for (final i in cur.invoices) {
      final k = _custKey(i);
      if (k.isNotEmpty) counts[k] = (counts[k] ?? 0) + 1;
    }
    final returning = counts.values.where((v) => v >= 2).length.toDouble();
    final oneTime = counts.length - returning;

    final cut = now.subtract(const Duration(days: 60));
    final atRisk = c.src.members.where((m) => m.lastVisit.isBefore(cut) && (m.totalSpend > 0 || m.visits > 0)).toList()
      ..sort((a, b) => b.totalSpend.compareTo(a.totalSpend));

    return [
      _ChartCard(
        title: 'Tier distribution',
        subtitle: 'All members today',
        accent: _sky,
        child: _Donut(
          items: [for (final t in AppLoyaltyConfig.tierNames) _DonutItem(t, tiers[t] ?? 0, _tierColor(t))],
          fmt: _count,
          centerLabel: 'Members',
        ),
      ),
      _ChartCard(
        title: 'Repeat vs one-time',
        subtitle: 'Customers invoiced in this period',
        accent: _emerald,
        child: _Donut(
          items: [
            _DonutItem('Returning (2+ invoices)', returning, _emerald),
            _DonutItem('One-time', oneTime, _sky),
          ],
          fmt: _count,
          centerLabel: 'Customers',
        ),
      ),
      _ChartCard(
        title: 'Win-back list',
        subtitle: 'No visit in 60+ days, by lifetime spend',
        accent: _rose,
        child: _Tbl(
          cols: const [
            _Col('Customer', flex: 3),
            _Col('Last visit', flex: 2, right: true),
            _Col('Spend', flex: 2, right: true, mono: true),
          ],
          rows: [for (final m in atRisk.take(6)) [m.name, Fmt.ago(m.lastVisit), _money(m.totalSpend)]],
          emptyText: 'Nobody has gone quiet. Nice.',
        ),
      ),
    ];
  }

  // ═════════════════════════ Services ═════════════════════════
  List<_Kpi> _serviceKpis(_Ctx c) {
    final cur = c.cur;
    final prev = c.prev;
    double jobRev(_Slice s) => s.opened.fold<double>(0, (a, j) => a + j.price);
    double avgJob(_Slice s) => s.opened.isEmpty ? 0 : jobRev(s) / s.opened.length;
    int distinct(_Slice s) => s.opened.map((j) => _svc(j.service)).toSet().length;
    return [
      _Kpi(label: 'Jobs opened', icon: LucideIcons.clipboardList, color: _sky, cur: cur.opened.length.toDouble(), prev: prev.opened.length.toDouble(), fmt: _count, spark: c.series(cur.opened, (j) => _ms(j.createdAt), (_) => 1.0)),
      _Kpi(label: 'Job value', icon: LucideIcons.trendingUp, color: _redHi, cur: jobRev(cur), prev: jobRev(prev), fmt: _money, spark: c.series(cur.opened, (j) => _ms(j.createdAt), (j) => j.price)),
      _Kpi(label: 'Avg job value', icon: LucideIcons.creditCard, color: _emerald, cur: avgJob(cur), prev: avgJob(prev), fmt: _money),
      _Kpi(label: 'Services in use', icon: LucideIcons.wrench, color: _violet, cur: distinct(cur).toDouble(), prev: distinct(prev).toDouble(), fmt: _count),
    ];
  }

  List<Widget> _servicesStage(_Ctx c) {
    final cur = c.cur;
    final count = <String, double>{};
    final rev = <String, double>{};
    final turn = <String, List<double>>{};
    for (final j in cur.opened) {
      final k = _svc(j.service);
      count[k] = (count[k] ?? 0) + 1;
      rev[k] = (rev[k] ?? 0) + j.price;
      if (_isDelivered(j) && j.createdAt > 0) {
        final d = (_deliveredAt(j) - j.createdAt) / 60000;
        if (d > 0) (turn[k] ??= <double>[]).add(d);
      }
    }
    final rows = count.keys.toList()..sort((a, b) => (rev[b] ?? 0).compareTo(rev[a] ?? 0));
    final topRev = _topN(rev, 6);
    final demand = _topN(_group(cur.bookings, (a) => _svc(a.service), (_) => 1.0), 6);

    return [
      _ChartCard(
        title: 'Revenue by service',
        subtitle: 'Job order value',
        accent: _redHi,
        child: _HBars(items: [for (var i = 0; i < topRev.length; i++) _HItem(topRev[i].key, topRev[i].value, _pal(i))], fmt: _money),
      ),
      _ChartCard(
        title: 'Service performance',
        subtitle: 'Sorted by revenue',
        accent: _sky,
        child: _Tbl(
          cols: const [
            _Col('Service', flex: 4),
            _Col('Jobs', right: true, mono: true),
            _Col('Revenue', flex: 2, right: true, mono: true),
            _Col('Avg ticket', flex: 2, right: true, mono: true),
            _Col('Turnaround', flex: 2, right: true, mono: true),
          ],
          rows: [
            for (final k in rows.take(12))
              [
                k,
                '${(count[k] ?? 0).round()}',
                _money(rev[k] ?? 0),
                _money((count[k] ?? 0) == 0 ? 0 : (rev[k] ?? 0) / count[k]!),
                (turn[k] == null || turn[k]!.isEmpty) ? '—' : _dur(turn[k]!.reduce((a, b) => a + b) / turn[k]!.length),
              ],
          ],
        ),
      ),
      _ChartCard(
        title: 'Booking demand',
        subtitle: 'Most requested services in bookings',
        accent: _emerald,
        child: _HBars(items: [for (var i = 0; i < demand.length; i++) _HItem(demand[i].key, demand[i].value, _pal(i))], fmt: _count),
      ),
    ];
  }

  List<Widget> _servicesRail(_Ctx c) {
    final cur = c.cur;
    final count = <String, double>{};
    for (final j in cur.opened) {
      final k = _svc(j.service);
      count[k] = (count[k] ?? 0) + 1;
    }
    final topCount = _topN(count, 6);
    final sources = _topN(_group(cur.appts, (a) => _srcLabel(a.source), (_) => 1.0), 5);
    return [
      _ChartCard(
        title: 'Jobs by service',
        subtitle: 'Share of job orders opened',
        accent: _violet,
        child: _Donut(items: [for (var i = 0; i < topCount.length; i++) _DonutItem(topCount[i].key, topCount[i].value, _pal(i))], fmt: _count, centerLabel: 'Jobs'),
      ),
      _ChartCard(
        title: 'Booking sources',
        subtitle: 'Where bookings come from',
        accent: _sky,
        child: _Donut(items: [for (var i = 0; i < sources.length; i++) _DonutItem(sources[i].key, sources[i].value, _pal(i + 2))], fmt: _count, centerLabel: 'Bookings'),
      ),
    ];
  }

  // ═════════════════════════ Operations ═════════════════════════
  List<_Kpi> _operationsKpis(_Ctx c) {
    final cur = c.cur;
    final prev = c.prev;
    return [
      _Kpi(label: 'Jobs opened', icon: LucideIcons.clipboardList, color: _sky, cur: cur.opened.length.toDouble(), prev: prev.opened.length.toDouble(), fmt: _count, spark: c.series(cur.opened, (j) => _ms(j.createdAt), (_) => 1.0)),
      _Kpi(label: 'Jobs delivered', icon: LucideIcons.flag, color: _emerald, cur: cur.delivered.length.toDouble(), prev: prev.delivered.length.toDouble(), fmt: _count, spark: c.series(cur.delivered, (j) => _ms(_deliveredAt(j)), (_) => 1.0)),
      _Kpi(label: 'Avg turnaround', icon: LucideIcons.clock, color: _violet, cur: _avgTurnMin(cur.delivered), prev: _avgTurnMin(prev.delivered), fmt: _dur, lower: true),
      _Kpi(label: 'Cancellation rate', icon: LucideIcons.xCircle, color: _rose, cur: cur.cancelRate, prev: prev.cancelRate, fmt: _pctText, lower: true),
    ];
  }

  List<Widget> _operationsStage(_Ctx c) {
    final cur = c.cur;
    const hours = [8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20];
    final grid = List.generate(7, (_) => List<int>.filled(hours.length, 0));
    for (final a in cur.bookings) {
      final h = a.start.hour.clamp(hours.first, hours.last);
      grid[a.start.weekday - 1][h - hours.first] += 1;
    }

    return [
      _ChartCard(
        title: 'Throughput',
        subtitle: 'Opened vs delivered per ${c.unit.name}',
        accent: _sky,
        trailing: _legend([('Opened', _sky), ('Delivered', _emerald)]),
        child: _BarW(
          labels: c.labels,
          fmtY: _count,
          series: [
            _BS('Opened', c.series(cur.opened, (j) => _ms(j.createdAt), (_) => 1.0), _sky),
            _BS('Delivered', c.series(cur.delivered, (j) => _ms(_deliveredAt(j)), (_) => 1.0), _emerald),
          ],
        ),
      ),
      _ChartCard(
        title: 'Busiest times',
        subtitle: 'Bookings by weekday and hour',
        accent: _redHi,
        child: _Heat(grid: grid, hours: hours),
      ),
    ];
  }

  List<Widget> _operationsRail(_Ctx c) {
    final cur = c.cur;
    final stageOrder = const ['received', 'diagnosis', 'repairing', 'washing', 'ready'];
    final stageColor = <String, Color>{
      'received': _sky,
      'diagnosis': _violet,
      'repairing': _gold,
      'washing': _redHi,
      'ready': _emerald,
    };
    final open = c.src.jobs.where((j) => !_isDelivered(j)).toList();
    final stageCounts = _group(open, (j) => j.stage.trim().toLowerCase(), (_) => 1.0);
    final keys = [...stageOrder.where(stageCounts.containsKey), ...stageCounts.keys.where((k) => !stageOrder.contains(k))];
    final waiting = open.where((j) => j.waitingParts).length;
    final priority = open.where((j) => j.priority).length;

    final statusCounts = {
      'Completed': cur.appts.where((a) => a.status == 'completed').length.toDouble(),
      'Confirmed': cur.appts.where((a) => a.status == 'confirmed').length.toDouble(),
      'Pending': cur.appts.where((a) => a.status == 'pending').length.toDouble(),
      'Cancelled': cur.appts.where((a) => a.status == 'cancelled').length.toDouble(),
    };
    final statusColors = [_emerald, _sky, _violet, _rose];

    return [
      _ChartCard(
        title: 'Workshop pipeline now',
        subtitle: '${open.length} vehicle${open.length == 1 ? '' : 's'} in the building',
        accent: _redHi,
        trailing: Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _Badge(label: '$waiting waiting parts', color: _sky, icon: LucideIcons.package),
            _Badge(label: '$priority priority', color: _rose, icon: LucideIcons.flag),
          ],
        ),
        child: _HBars(
          items: [for (final k in keys) _HItem(k[0].toUpperCase() + k.substring(1), stageCounts[k] ?? 0, stageColor[k] ?? Colors.white70)],
          fmt: _count,
          emptyText: 'The bay is empty.',
        ),
      ),
      _ChartCard(
        title: 'Booking outcomes',
        subtitle: 'Status of bookings in period',
        accent: _emerald,
        child: _Donut(
          items: [for (var i = 0; i < statusCounts.length; i++) _DonutItem(statusCounts.keys.elementAt(i), statusCounts.values.elementAt(i), statusColors[i])],
          fmt: _count,
          centerLabel: 'Bookings',
        ),
      ),
    ];
  }

  // ═════════════════════════ Purchasing & parts ═════════════════════════
  List<_Kpi> _purchasingKpis(_Ctx c) {
    final cur = c.cur;
    final prev = c.prev;
    final payables = c.src.suppliers.fold<double>(0, (a, s) => a + s.outstanding);
    double partsQtyOf(_Slice s) => s.opened.fold<double>(0, (a, j) => a + j.parts.fold<double>(0, (b, p) => b + p.qty));
    return [
      _Kpi(label: 'Purchase spend', icon: LucideIcons.package, color: _redHi, cur: cur.poSpend, prev: prev.poSpend, fmt: _money, lower: true, spark: c.series(cur.pos, (p) => _ms(p.o.createdAt), (p) => p.o.total)),
      _Kpi(label: 'Purchase orders', icon: LucideIcons.fileText, color: _sky, cur: cur.pos.length.toDouble(), prev: prev.pos.length.toDouble(), fmt: _count, spark: c.series(cur.pos, (p) => _ms(p.o.createdAt), (_) => 1.0)),
      _Kpi(label: 'Parts used', icon: LucideIcons.wrench, color: _emerald, cur: partsQtyOf(cur), prev: partsQtyOf(prev), fmt: _count),
      _Kpi(label: 'Payables now', icon: LucideIcons.creditCard, color: _rose, cur: payables, prev: payables, fmt: _money, snapshot: true, hint: '${c.src.suppliers.where((s) => s.outstanding > 0).length} suppliers owed'),
    ];
  }

  List<Widget> _purchasingStage(_Ctx c) {
    final cur = c.cur;
    final prev = c.prev;
    final partQty = <String, double>{};
    final partRev = <String, double>{};
    for (final j in cur.opened) {
      for (final p in j.parts) {
        final k = p.name.trim().isEmpty ? 'Unnamed part' : p.name.trim();
        partQty[k] = (partQty[k] ?? 0) + p.qty;
        partRev[k] = (partRev[k] ?? 0) + p.total;
      }
    }
    final partRows = partQty.keys.toList()..sort((a, b) => (partRev[b] ?? 0).compareTo(partRev[a] ?? 0));

    return [
      _ChartCard(
        title: 'Purchase spend',
        subtitle: 'Supplier orders per ${c.unit.name}',
        accent: _redHi,
        trailing: _legend([('Current', _redHi), if (c.compare) ('Previous', Colors.white.withValues(alpha: 0.35))]),
        child: _BarW(
          labels: c.labels,
          fmtY: (v) => Fmt.compact(v),
          fmtTip: _money,
          series: [
            _BS('Current', c.series(cur.pos, (p) => _ms(p.o.createdAt), (p) => p.o.total), _redHi),
            if (c.compare) _BS('Previous', c.prevSeries(prev.pos, (p) => _ms(p.o.createdAt), (p) => p.o.total), Colors.white.withValues(alpha: 0.35)),
          ],
        ),
      ),
      _ChartCard(
        title: 'Parts consumption',
        subtitle: 'Used on job orders opened in period',
        accent: _emerald,
        child: _Tbl(
          cols: const [
            _Col('Part', flex: 4),
            _Col('Qty', right: true, mono: true),
            _Col('Value', flex: 2, right: true, mono: true),
          ],
          rows: [for (final k in partRows.take(10)) [k, '${(partQty[k] ?? 0).round()}', _money(partRev[k] ?? 0)]],
          emptyText: 'No parts were logged on job orders in this period.',
        ),
      ),
    ];
  }

  List<Widget> _purchasingRail(_Ctx c) {
    final cur = c.cur;
    final partsRevenue = cur.opened.fold<double>(0, (a, j) => a + j.partsTotal);
    final laborRevenue = cur.opened.fold<double>(0, (a, j) => a + j.laborCost);
    final topSuppliers = _topN(_group(cur.pos, (p) => p.s.name, (p) => p.o.total), 6);
    return [
      _ChartCard(
        title: 'Top suppliers',
        subtitle: 'By order value in period',
        accent: _redHi,
        child: _HBars(
          items: [for (var i = 0; i < topSuppliers.length; i++) _HItem(topSuppliers[i].key, topSuppliers[i].value, _pal(i))],
          fmt: _money,
          emptyText: 'No purchase orders in this period.',
        ),
      ),
      _ChartCard(
        title: 'Parts vs labor',
        subtitle: 'Composition of job order value',
        accent: _sky,
        child: _Donut(
          items: [_DonutItem('Parts', partsRevenue, _sky), _DonutItem('Labor', laborRevenue, _redHi)],
          fmt: _money,
          centerLabel: 'Job value',
        ),
      ),
    ];
  }

  // ═════════════════════════ Expenses & payroll ═════════════════════════
  // Gider kayıtları aktif şubenin kökünden (dataRoot/expenses) okunur. Personel ödemeleri
  // Staff modülünde gider kaydı olarak yazıldığından burada ayrıca eklenmez (çift sayım yok).
  // Bordro tabloları personelin bordro şubesine (homeBranch) göre süzülür.

  int _ms0(DateTime d) => d.millisecondsSinceEpoch;

  ExpenseSummary _expSum(_Range r) => summarizeExpenses(_exp, fromMs: _ms0(r.start), toMs: _ms0(r.end));

  List<StaffTx> _txIn(_Range r) => [
        for (final t in _tx)
          if (!t.isVoid && t.branchKey == _branchKey && t.date >= _ms0(r.start) && t.date < _ms0(r.end)) t,
      ];

  List<AppStaff> get _branchStaff => [for (final s in _staff) if (s.homeBranch == _branchKey) s];

  StaffPayroll _payroll(_Range r) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final asOf = math.min(_ms0(r.end), now);
    return teamPayroll(_branchStaff, _tx, fromMs: _ms0(r.start), toMs: math.min(_ms0(r.end), now + 1), asOfMs: asOf);
  }

  double _txSum(Iterable<StaffTx> l, bool Function(StaffTx) f) => fromCents(l.where(f).fold<int>(0, (a, t) => a + toCents(t.amount)));

  List<_Kpi> _expenseKpis(_Ctx c) {
    final cur = _expSum(c.range);
    final prev = _expSum(c.range.previous);
    final curTx = _txIn(c.range);
    final prevTx = _txIn(c.range.previous);
    final live = _exp.where((e) => !e.isVoid && c.range.has(DateTime.fromMillisecondsSinceEpoch(e.date)));
    return [
      _Kpi(
        label: 'Expenses incurred',
        icon: LucideIcons.wallet,
        color: _redHi,
        cur: cur.total,
        prev: prev.total,
        fmt: _money,
        lower: true,
        spark: c.series(live, (e) => DateTime.fromMillisecondsSinceEpoch(e.date), (e) => e.amount),
      ),
      _Kpi(label: 'Expenses paid', icon: LucideIcons.checkCircle2, color: _emerald, cur: cur.paid, prev: prev.paid, fmt: _money, lower: true),
      _Kpi(
        label: 'Outstanding expenses',
        icon: LucideIcons.alertCircle,
        color: _gold,
        cur: cur.outstanding,
        prev: prev.outstanding,
        fmt: _money,
        lower: true,
        hint: '${cur.count} ${tr('records')}',
      ),
      _Kpi(
        label: 'Salary payments',
        icon: LucideIcons.banknote,
        color: _sky,
        cur: _txSum(curTx, (t) => t.type == StaffTxType.salary),
        prev: _txSum(prevTx, (t) => t.type == StaffTxType.salary),
        fmt: _money,
        lower: true,
      ),
    ];
  }

  List<Widget> _expenseStage(_Ctx c) {
    final live = _exp.where((e) => !e.isVoid && c.range.has(DateTime.fromMillisecondsSinceEpoch(e.date))).toList();
    final prevLive = _exp.where((e) => !e.isVoid && c.range.previous.has(DateTime.fromMillisecondsSinceEpoch(e.date))).toList();
    DateTime at(AppExpense e) => DateTime.fromMillisecondsSinceEpoch(e.date);
    final sum = _expSum(c.range);
    final cats = sum.byCategoryCents.keys.toList()..sort((a, b) => (sum.byCategoryCents[b] ?? 0).compareTo(sum.byCategoryCents[a] ?? 0));
    final catRows = <List<String>>[];
    for (final k in cats) {
      final items = live.where((e) => e.category == k);
      final paid = items.fold<int>(0, (a, e) => a + toCents(e.paidAmount).clamp(0, toCents(e.amount)));
      final total = sum.byCategoryCents[k] ?? 0;
      catRows.add([tr(ExpenseCategories.of(k).label), '${items.length}', _money(fromCents(total)), _money(fromCents(paid)), _money(fromCents(total - paid))]);
    }

    final out = <Widget>[
      _ChartCard(
        title: 'Expenses over time',
        subtitle: 'Incurred vs paid per ${c.unit.name}',
        accent: _redHi,
        trailing: _legend([('Incurred', _redHi), ('Paid', _emerald), if (c.compare) ('Previous', Colors.white.withValues(alpha: 0.35))]),
        child: _BarW(
          labels: c.labels,
          fmtY: (v) => Fmt.compact(v),
          fmtTip: _money,
          series: [
            _BS('Incurred', c.series(live, at, (e) => e.amount), _redHi),
            _BS('Paid', c.series(live, at, (e) => math.min(e.paidAmount, e.amount)), _emerald),
            if (c.compare) _BS('Previous', c.prevSeries(prevLive, at, (e) => e.amount), Colors.white.withValues(alpha: 0.35)),
          ],
        ),
      ),
      _ChartCard(
        title: 'Expenses by category',
        subtitle: 'Incurred in period · paid and outstanding kept separate',
        accent: _gold,
        child: _Tbl(
          cols: const [
            _Col('Category', flex: 3),
            _Col('Count', right: true, mono: true),
            _Col('Incurred', flex: 2, right: true, mono: true),
            _Col('Paid', flex: 2, right: true, mono: true),
            _Col('Outstanding', flex: 2, right: true, mono: true),
          ],
          rows: catRows,
          emptyText: 'No expenses recorded in this period.',
        ),
      ),
    ];

    if (_compOk) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final from = _ms0(c.range.start);
      final to = math.min(_ms0(c.range.end), now + 1);
      final asOf = math.min(_ms0(c.range.end), now);
      final rows = <List<String>>[];
      final staff = _branchStaff..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      for (final s in staff) {
        final p = staffPayroll(s, _tx, fromMs: from, toMs: to, asOfMs: asOf);
        if (p.dueCents == 0 && p.paidOutCents == 0 && p.deductionsCents == 0 && p.outstandingCents == 0) continue;
        rows.add([
          s.name,
          _money(fromCents(p.salaryPaidCents)),
          _money(fromCents(p.rewardsCents)),
          _money(fromCents(p.advancesCents)),
          _money(fromCents(p.deductionsCents)),
          _money(fromCents(p.outstandingCents)),
        ]);
      }
      out.add(_ChartCard(
        title: 'Employee compensation',
        subtitle: 'Payroll branch · outstanding salary as of period end',
        accent: _sky,
        child: _Tbl(
          cols: const [
            _Col('Employee', flex: 3),
            _Col('Salary paid', flex: 2, right: true, mono: true),
            _Col('Bonuses & rewards', flex: 2, right: true, mono: true),
            _Col('Advances', flex: 2, right: true, mono: true),
            _Col('Deductions', flex: 2, right: true, mono: true),
            _Col('Outstanding', flex: 2, right: true, mono: true),
          ],
          rows: rows,
          emptyText: 'No payroll activity for this branch in this period.',
        ),
      ));
    }
    return out;
  }

  List<Widget> _expenseRail(_Ctx c) {
    final sum = _expSum(c.range);
    final cats = sum.byCategoryCents.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    const railPal = [_redHi, _sky, _emerald, _gold, _rose];
    final out = <Widget>[
      _ChartCard(
        title: 'Top categories',
        subtitle: 'By amount incurred',
        accent: _redHi,
        child: _HBars(
          items: [
            for (var i = 0; i < math.min(6, cats.length); i++)
              _HItem(tr(ExpenseCategories.of(cats[i].key).label), fromCents(cats[i].value), railPal[i % railPal.length]),
          ],
          fmt: _money,
          emptyText: 'No expenses recorded in this period.',
        ),
      ),
    ];

    if (_compOk) {
      final tx = _txIn(c.range);
      final p = _payroll(c.range);
      out.add(_ChartCard(
        title: 'Compensation mix',
        subtitle: 'Staff payments recorded in period',
        accent: _sky,
        child: _Donut(
          items: [
            _DonutItem('Salaries', _txSum(tx, (t) => t.type == StaffTxType.salary), _sky),
            _DonutItem('Bonuses & rewards', _txSum(tx, (t) => StaffTxType.isReward(t.type) && t.paid), _emerald),
            _DonutItem('Advances', _txSum(tx, (t) => t.type == StaffTxType.advance), _gold),
            _DonutItem('Adjustments', _txSum(tx, (t) => t.type == StaffTxType.adjustment), _rose),
          ],
          fmt: _money,
          centerLabel: 'Paid to staff',
        ),
      ));
      final active = _branchStaff.where((s) => s.status == StaffStatus.active).length;
      out.add(_ChartCard(
        title: 'Payroll summary',
        subtitle: 'Payroll branch',
        accent: _emerald,
        child: _Tbl(
          cols: const [_Col('Metric', flex: 3), _Col('Value', flex: 2, right: true, mono: true)],
          rows: [
            [tr('Active staff'), '$active'],
            [tr('Salary obligations'), _money(fromCents(p.dueCents))],
            [tr('Salary paid'), _money(fromCents(p.salaryPaidCents))],
            [tr('Deductions'), _money(fromCents(p.deductionsCents))],
            [tr('Outstanding payroll'), _money(fromCents(p.outstandingCents))],
          ],
        ),
      ));
    }

    final br = _branchExp;
    if (br != null && br.length > 1) {
      final items = <_HItem>[];
      var i = 0;
      for (final e in br.entries) {
        final s = summarizeExpenses(e.value, fromMs: _ms0(c.range.start), toMs: _ms0(c.range.end));
        items.add(_HItem(_branchNames[e.key] ?? e.key, s.total, railPal[i++ % railPal.length]));
      }
      items.sort((a, b) => b.value.compareTo(a.value));
      out.add(_ChartCard(
        title: 'Expenses by branch',
        subtitle: 'All branches · incurred in period',
        accent: _gold,
        child: _HBars(items: items, fmt: _money, emptyText: 'No expenses recorded in this period.'),
      ));
    }
    return out;
  }

  List<List<String>> _expenseExportRows(_Ctx c) {
    final sum = _expSum(c.range);
    final live = _exp.where((e) => !e.isVoid && c.range.has(DateTime.fromMillisecondsSinceEpoch(e.date)));
    final incurred = c.series(live, (e) => DateTime.fromMillisecondsSinceEpoch(e.date), (e) => e.amount);
    final paid = c.series(live, (e) => DateTime.fromMillisecondsSinceEpoch(e.date), (e) => math.min(e.paidAmount, e.amount));
    final tx = _txIn(c.range);
    return [
      [],
      ['Expenses & payroll', _branchNames[_branchKey] ?? _branchKey],
      ['Expenses incurred', sum.total.toStringAsFixed(2)],
      ['Expenses paid', sum.paid.toStringAsFixed(2)],
      ['Outstanding expenses', sum.outstanding.toStringAsFixed(2)],
      ['Staff-related expenses', sum.staff.toStringAsFixed(2)],
      if (_compOk) ...[
        ['Salary payments', _txSum(tx, (t) => t.type == StaffTxType.salary).toStringAsFixed(2)],
        ['Bonuses & rewards', _txSum(tx, (t) => StaffTxType.isReward(t.type)).toStringAsFixed(2)],
        ['Advances', _txSum(tx, (t) => t.type == StaffTxType.advance).toStringAsFixed(2)],
        ['Deductions', _txSum(tx, (t) => t.type == StaffTxType.deduction).toStringAsFixed(2)],
        ['Outstanding payroll', fromCents(_payroll(c.range).outstandingCents).toStringAsFixed(2)],
      ],
      [],
      ['Category', 'Incurred'],
      for (final e in sum.byCategoryCents.entries) [ExpenseCategories.of(e.key).label, fromCents(e.value).toStringAsFixed(2)],
      [],
      ['Period', 'Expenses incurred', 'Expenses paid'],
      for (var i = 0; i < c.bs.length; i++) [c.bs[i].label, incurred[i].toStringAsFixed(2), paid[i].toStringAsFixed(2)],
    ];
  }

  // ═════════════════════════ Loyalty ═════════════════════════
  List<_Kpi> _loyaltyKpis(_Ctx c) {
    final cur = c.cur;
    final prev = c.prev;
    final totalPoints = c.src.members.fold<int>(0, (a, m) => a + m.points);
    double rate(_Slice s) => s.issued == 0 ? 0 : s.spent / s.issued * 100;
    return [
      _Kpi(label: 'Points issued', icon: LucideIcons.plus, color: _emerald, cur: cur.issued, prev: prev.issued, fmt: _count, spark: c.series(cur.log.where((l) => l.delta > 0), (l) => _ms(l.at), (l) => l.delta.toDouble())),
      _Kpi(label: 'Points spent', icon: LucideIcons.gift, color: _violet, cur: cur.spent, prev: prev.spent, fmt: _count, spark: c.series(cur.log.where((l) => l.delta < 0), (l) => _ms(l.at), (l) => l.delta.abs().toDouble())),
      _Kpi(label: 'Redemption rate', icon: LucideIcons.rotateCcw, color: _sky, cur: rate(cur), prev: rate(prev), fmt: _pctText),
      _Kpi(label: 'Liability now', icon: LucideIcons.creditCard, color: _redHi, cur: c.src.cfg.valueOf(totalPoints), prev: c.src.cfg.valueOf(totalPoints), fmt: _money, snapshot: true, hint: '${Fmt.number(totalPoints)} pts outstanding'),
    ];
  }

  List<Widget> _loyaltyStage(_Ctx c) {
    final cur = c.cur;
    final earners = _group(cur.log.where((l) => l.delta > 0), (l) => l.customerName.isEmpty ? l.customerId : l.customerName, (l) => l.delta.toDouble());
    final earnerRows = earners.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    return [
      _ChartCard(
        title: 'Points flow',
        subtitle: 'Issued vs spent per ${c.unit.name}',
        accent: _emerald,
        trailing: _legend([('Issued', _emerald), ('Spent', _violet)]),
        child: _BarW(
          labels: c.labels,
          fmtY: _count,
          series: [
            _BS('Issued', c.series(cur.log.where((l) => l.delta > 0), (l) => _ms(l.at), (l) => l.delta.toDouble()), _emerald),
            _BS('Spent', c.series(cur.log.where((l) => l.delta < 0), (l) => _ms(l.at), (l) => l.delta.abs().toDouble()), _violet),
          ],
        ),
      ),
      _ChartCard(
        title: 'Top point earners',
        subtitle: 'Points received in period',
        accent: _sky,
        child: _Tbl(
          cols: const [_Col('Customer', flex: 4), _Col('Points', flex: 2, right: true, mono: true)],
          rows: [for (final e in earnerRows.take(8)) [e.key, Fmt.number(e.value.round())]],
          emptyText: 'No points were issued in this period.',
        ),
      ),
    ];
  }

  List<Widget> _loyaltyRail(_Ctx c) {
    final cur = c.cur;
    final tiers = {for (final t in AppLoyaltyConfig.tierNames) t: c.src.members.where((m) => m.tier == t).length.toDouble()};
    final rewards = _topN(_group(cur.log.where((l) => l.type == 'redeem'), (l) => l.reason.isEmpty ? 'Reward' : l.reason, (_) => 1.0), 6);
    return [
      _ChartCard(
        title: 'Tier distribution',
        subtitle: 'Members today',
        accent: _sky,
        child: _Donut(items: [for (final t in AppLoyaltyConfig.tierNames) _DonutItem(t, tiers[t] ?? 0, _tierColor(t))], fmt: _count, centerLabel: 'Members'),
      ),
      _ChartCard(
        title: 'Most redeemed rewards',
        subtitle: 'Redemptions in period',
        accent: _violet,
        child: _HBars(items: [for (var i = 0; i < rewards.length; i++) _HItem(rewards[i].key, rewards[i].value, _pal(i))], fmt: _count, emptyText: 'No rewards redeemed in this period.'),
      ),
    ];
  }

  // ═════════════════════════ Technicians ═════════════════════════
  List<Widget> _techniciansStage(_Ctx c) {
    if (!_technicianEnabled) return [const _LockedCard()];

    final cur = c.cur;
    final by = <String, List<AppJobOrder>>{};
    for (final j in cur.delivered) {
      final t = j.technician.trim();
      if (t.isEmpty) continue;
      (by[t] ??= <AppJobOrder>[]).add(j);
    }
    final rows = by.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));
    final maxJobs = rows.isEmpty ? 1 : rows.first.value.length;
    final openByTech = _group(c.src.jobs.where((j) => !_isDelivered(j) && j.technician.trim().isNotEmpty), (j) => j.technician.trim(), (_) => 1.0);

    return [
      _ChartCard(
        title: 'Jobs delivered by technician',
        subtitle: _rangeText(c.range),
        accent: _redHi,
        child: _HBars(items: [for (var i = 0; i < rows.length; i++) _HItem(rows[i].key, rows[i].value.length.toDouble(), _pal(i))], fmt: _count, emptyText: 'No delivered jobs with an assigned technician.'),
      ),
      _ChartCard(
        title: 'Technician scorecard',
        subtitle: 'Delivered jobs, revenue and speed',
        accent: _sky,
        child: _Tbl(
          cols: const [
            _Col('Technician', flex: 3),
            _Col('Delivered', right: true, mono: true),
            _Col('Revenue', flex: 2, right: true, mono: true),
            _Col('Avg turnaround', flex: 2, right: true, mono: true),
            _Col('Open now', right: true, mono: true),
            _Col('Load', right: true, mono: true),
          ],
          rows: [
            for (final e in rows)
              [
                e.key,
                '${e.value.length}',
                _money(e.value.fold<double>(0, (a, j) => a + j.price)),
                _dur(_avgTurnMin(e.value)),
                '${(openByTech[e.key] ?? 0).round()}',
                '${(e.value.length / maxJobs * 100).round()}%',
              ],
          ],
        ),
      ),
    ];
  }

  List<Widget> _techniciansRail(_Ctx c) {
    final openTotal = c.src.jobs.where((j) => !_isDelivered(j)).length;
    return [
      _SignalCard(
        title: 'Staff telemetry',
        badge: _technicianEnabled ? 'ACTIVE' : 'STANDBY',
        color: _technicianEnabled ? _emerald : _sky,
        progress: _technicianEnabled ? 1.0 : 0.35,
        subtitle: _technicianEnabled ? 'Live technician attribution enabled' : 'Activates automatically with staff directory',
        stats: [
          ('Delivered', '${c.cur.delivered.length}'),
          ('Open bay', '$openTotal'),
        ],
      ),
    ];
  }
}

/* ========================================================================== */
/* Backdrop (Static, RepaintBoundary + IgnorePointer)                         */
/* ========================================================================== */

class _PageBackdrop extends StatelessWidget {
  const _PageBackdrop();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth.isFinite ? c.maxWidth : 1200.0;
          final imgH = math.min(860.0, math.max(400.0, w * 0.58));
          return Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: _wine),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: ClipRect(
                  child: RtlMirror(child: Image.asset(
                    _kBgAsset,
                    fit: BoxFit.cover,
                    alignment: Alignment.topCenter,
                    filterQuality: FilterQuality.medium,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  )),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [_wine.withValues(alpha: 0.0), _wine.withValues(alpha: 0.22), _wine.withValues(alpha: 0.82), _wine],
                      stops: const [0, 0.40, 0.84, 1],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [_wine.withValues(alpha: 0.76), _wine.withValues(alpha: 0.30), _wine.withValues(alpha: 0.0)],
                      stops: const [0, 0.36, 0.70],
                    ),
                  ),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0.95, 1.0),
                      radius: 0.95,
                      colors: [Color(0x40B10E36), Color(0x00B10E36)],
                    ),
                  ),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(-1.0, 0.15),
                      radius: 0.6,
                      colors: [Color(0x1CE0123F), Color(0x00E0123F)],
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

/* ========================================================================== */
/* Glass primitives, bevel & ambient motion                                   */
/* ========================================================================== */

class _Glass extends StatefulWidget {
  const _Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.blur = 26,
    this.shadow = true,
    this.useBlur = true,
    this.delay = Duration.zero,
    this.dy = 14,
    this.onTap,
    this.active = false,
  });

  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final Color? tint;
  final double blur;
  final bool shadow;
  final bool useBlur;
  final Duration delay;
  final double dy;
  final VoidCallback? onTap;
  final bool active;

  @override
  State<_Glass> createState() => _GlassState();
}

class _GlassState extends State<_Glass> with TickerProviderStateMixin {
  late final AnimationController _in;
  late final Animation<double> _enter;
  late final AnimationController _hv;
  late final AnimationController _pr;
  late final AnimationController _ac;

  @override
  void initState() {
    super.initState();
    final total = 660 + widget.delay.inMilliseconds;
    _in = AnimationController(vsync: this, duration: Duration(milliseconds: total));
    _enter = CurvedAnimation(parent: _in, curve: Interval(widget.delay.inMilliseconds / total, 1, curve: _ease));
    _hv = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
    _pr = AnimationController(vsync: this, duration: const Duration(milliseconds: 120));
    _ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 400), value: widget.active ? 1 : 0);
    _in.forward();
  }

  @override
  void didUpdateWidget(covariant _Glass old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      widget.active ? _ac.forward() : _ac.reverse();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _hv.dispose();
    _pr.dispose();
    _ac.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tappable = widget.onTap != null;
    Widget out = AnimatedBuilder(
      animation: Listenable.merge([_enter, _hv, _pr, _ac]),
      builder: (context, _) {
        final t = _enter.value.clamp(0.0, 1.0);
        final h = Curves.easeOut.transform(_hv.value);
        final p = _pr.value;
        final ac = _ease.transform(_ac.value);
        final r = BorderRadius.circular(widget.radius);

        Color top;
        Color bottom;
        final tint = widget.tint;
        if (tint != null) {
          top = tint.withValues(alpha: 0.28 + 0.05 * h);
          bottom = tint.withValues(alpha: 0.05);
        } else {
          top = Colors.white.withValues(alpha: 0.08 + 0.035 * h);
          bottom = Colors.white.withValues(alpha: 0.028 + 0.015 * h);
        }
        top = Color.lerp(top, _fillRedTop, ac)!;
        bottom = Color.lerp(bottom, _fillRedBot, ac)!;
        top = _fade(top, t);
        bottom = _fade(bottom, t);

        final sigma = math.max(0.001, widget.blur * t);

        Widget body = DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom]),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: const Alignment(0, -0.1),
                colors: [Colors.white.withValues(alpha: 0.045 * t), Colors.white.withValues(alpha: 0)],
              ),
            ),
            child: Padding(
              padding: widget.padding,
              child: Opacity(opacity: t, child: widget.child),
            ),
          ),
        );
        if (widget.useBlur) {
          body = BackdropFilter(filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: body);
        }
        body = ClipRRect(borderRadius: r, child: body);
        body = CustomPaint(
          painter: _ShadowPainter(
            radius: widget.radius,
            alpha: widget.shadow ? 0.26 * t * (1 + 0.25 * h) : 0,
            color: Color.lerp(Colors.black, _red, ac * 0.55)!,
          ),
          foregroundPainter: _BevelPainter(radius: widget.radius, alpha: t, tint: tint, mix: ac, boost: h),
          child: body,
        );
        return Transform.translate(
          offset: Offset(0, (1 - t) * widget.dy - h * 1.5),
          child: Transform.scale(scale: 1 - p * 0.012, child: body),
        );
      },
    );

    if (tappable) {
      out = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _hv.forward(),
        onExit: (_) => _hv.reverse(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _pr.forward(),
          onTapUp: (_) => _pr.reverse(),
          onTapCancel: () => _pr.reverse(),
          onTap: widget.onTap,
          child: out,
        ),
      );
    }
    return out;
  }
}

class _ShadowPainter extends CustomPainter {
  const _ShadowPainter({required this.radius, required this.alpha, required this.color});
  final double radius;
  final double alpha;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003) return;
    final rr = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    final clip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(-90, -90, size.width + 180, size.height + 180))
      ..addRRect(rr);
    canvas.save();
    canvas.clipPath(clip);
    canvas.drawRRect(
      rr.shift(const Offset(0, 12)),
      Paint()
        ..color = color.withValues(alpha: alpha.clamp(0.0, 1.0))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShadowPainter o) => o.radius != radius || o.alpha != alpha || o.color != color;
}

class _BevelPainter extends CustomPainter {
  const _BevelPainter({required this.radius, required this.alpha, this.tint, this.mix = 0, this.boost = 0});
  final double radius;
  final double alpha;
  final Color? tint;
  final double mix;
  final double boost;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003 || size.isEmpty) return;
    final rect = Offset.zero & size;
    var base = Colors.white;
    if (tint != null) base = Color.lerp(base, tint!, 0.30)!;
    base = Color.lerp(base, _redHi, mix.clamp(0.0, 1.0))!;
    final strong = (0.26 + 0.22 * mix + 0.08 * boost) * alpha;

    final outer = RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(math.max(0, radius - 0.5)));
    canvas.drawRRect(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base.withValues(alpha: strong),
            base.withValues(alpha: 0.045 * alpha),
            base.withValues(alpha: 0.03 * alpha),
            base.withValues(alpha: strong * 0.5),
          ],
          stops: const [0, 0.38, 0.62, 1],
        ).createShader(rect),
    );

    final inner = RRect.fromRectAndRadius(rect.deflate(1.7), Radius.circular(math.max(0, radius - 1.7)));
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.085 * alpha),
            Colors.white.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0.09 * alpha),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _BevelPainter o) =>
      o.radius != radius || o.alpha != alpha || o.mix != mix || o.boost != boost || o.tint != tint;
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color, this.size = 6});
  final Color color;
  final double size;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s * 3,
      height: s * 3,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: s + (s * 2) * t,
                height: s + (s * 2) * t,
                decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color.withValues(alpha: 0.35 * (1 - t))),
              ),
              Container(width: s, height: s, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
            ],
          );
        },
      ),
    );
  }
}

class _BreathingGlow extends StatefulWidget {
  const _BreathingGlow({required this.color, required this.size});
  final Color color;
  final double size;

  @override
  State<_BreathingGlow> createState() => _BreathingGlowState();
}

class _BreathingGlowState extends State<_BreathingGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = Curves.easeInOut.transform(_c.value);
          return Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(colors: [widget.color.withValues(alpha: 0.13 + 0.10 * t), Colors.transparent]),
            ),
          );
        },
      ),
    );
  }
}

class _ShineText extends StatefulWidget {
  const _ShineText(this.text, this.style);
  final String text;
  final TextStyle style;

  @override
  State<_ShineText> createState() => _ShineTextState();
}

class _ShineTextState extends State<_ShineText> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200))..repeat();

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
        return ShaderMask(
          blendMode: BlendMode.srcIn,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: const [Color(0xFFC4153F), Color(0xFFFF4D78), Color(0xFFC4153F)],
            stops: [math.max(0.0, t - 0.35), t, math.min(1.0, t + 0.35)],
            tileMode: TileMode.clamp,
          ).createShader(r),
          child: Text(widget.text, style: widget.style.copyWith(color: Colors.white)),
        );
      },
    );
  }
}

class _ActionPill extends StatefulWidget {
  const _ActionPill({
    required this.label,
    required this.onTap,
    this.icon,
    this.primary = false,
    this.height = 42,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool primary;
  final double height;

  @override
  State<_ActionPill> createState() => _ActionPillState();
}

class _ActionPillState extends State<_ActionPill> with SingleTickerProviderStateMixin {
  late final AnimationController _sh = AnimationController(vsync: this, duration: const Duration(milliseconds: 3400));
  bool _hover = false;
  bool _down = false;

  @override
  void initState() {
    super.initState();
    if (widget.primary) _sh.repeat();
  }

  @override
  void dispose() {
    _sh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.height / 2;
    final primary = widget.primary;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.icon != null) ...[
          Icon(widget.icon, size: 15, color: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.86)),
          const SizedBox(width: 9),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _ios(12.5, c: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.9), w: FontWeight.w600),
          ),
        ),
      ],
    );

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: _ease,
          child: AnimatedContainer(
            duration: _med,
            curve: _ease,
            height: widget.height,
            transform: Matrix4.translationValues(0, _hover ? -1.5 : 0, 0),
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(r),
              color: primary ? null : Colors.white.withValues(alpha: _hover ? 0.12 : 0.065),
              gradient: primary
                  ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _hover ? const [Color(0xFFDD1A4D), Color(0xFF960F30)] : const [Color(0xFFC4153F), Color(0xFF7E0D29)],
              )
                  : null,
              boxShadow: primary
                  ? [BoxShadow(color: _red.withValues(alpha: _hover ? 0.45 : 0.30), blurRadius: _hover ? 26 : 18, offset: const Offset(0, 6), spreadRadius: -4)]
                  : const [],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(r),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (primary)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: const Alignment(0, 0.1),
                            colors: [Colors.white.withValues(alpha: 0.20), Colors.white.withValues(alpha: 0)],
                          ),
                        ),
                      ),
                    ),
                  if (primary)
                    Positioned.fill(
                      child: LayoutBuilder(builder: (context, c) {
                        return AnimatedBuilder(
                          animation: _sh,
                          builder: (context, _) {
                            final x = -90 + (c.maxWidth + 180) * Curves.easeInOut.transform(_sh.value);
                            return Transform.translate(
                              offset: Offset(x, 0),
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: Transform(
                                  transform: Matrix4.skewX(-0.35),
                                  child: Container(
                                    width: 44,
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0)],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                      }),
                    ),
                  content,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* CenterCodePage-style Title Header & Control Dock                           */
/* ========================================================================== */

class _TitleHeader extends StatelessWidget {
  const _TitleHeader({
    required this.rangeText,
    required this.compare,
    required this.enabled,
    required this.onExport,
  });

  final String rangeText;
  final bool compare;
  final bool enabled;
  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) {
    final style = _ios(40, c: const Color(0xFFF5F2F4), w: FontWeight.w700, ls: -1.4, h: 1.05);
    return LayoutBuilder(builder: (context, c) {
      final compact = c.maxWidth < 640;
      final titleBlock = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FadeSlide(
            delay: const Duration(milliseconds: 60),
            dy: 16,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('Reports ', style: style),
                _ShineText('analytics', style),
              ],
            ),
          ),
          const SizedBox(height: 8),
          _FadeSlide(
            delay: const Duration(milliseconds: 160),
            dy: 12,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Text(
                '$rangeText · ${compare ? 'Compared with the previous period.' : 'Comparison off.'}',
                style: _ios(13, c: Colors.white.withValues(alpha: 0.6), w: FontWeight.w400, h: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1100),
            curve: _ease,
            builder: (context, t, _) => Container(
              width: 8 + 38 * t,
              height: 3,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(3),
                gradient: const LinearGradient(colors: [_red, _redHi]),
                boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.5 * t), blurRadius: 10)],
              ),
            ),
          ),
        ],
      );

      final exportBtn = _FadeSlide(
        delay: const Duration(milliseconds: 120),
        dy: 10,
        child: _ActionPill(
          label: 'Export CSV',
          icon: LucideIcons.fileDown,
          primary: true,
          height: 42,
          onTap: enabled ? onExport : () {},
        ),
      );

      if (compact) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [titleBlock, const SizedBox(height: 16), exportBtn],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [Expanded(child: titleBlock), const SizedBox(width: 16), exportBtn],
      );
    });
  }
}

class _ControlDock extends StatelessWidget {
  const _ControlDock({
    required this.tab,
    this.showExpenses = false,
    required this.preset,
    required this.gran,
    required this.compare,
    required this.rangeText,
    required this.onTabChanged,
    required this.onPresetChanged,
    required this.onPickCustom,
    required this.onToggleCompare,
    required this.onGranChanged,
  });

  final String tab;
  final bool showExpenses;
  final String preset;
  final String gran;
  final bool compare;
  final String rangeText;
  final ValueChanged<String> onTabChanged;
  final ValueChanged<String> onPresetChanged;
  final VoidCallback onPickCustom;
  final VoidCallback onToggleCompare;
  final ValueChanged<String> onGranChanged;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 26,
      delay: const Duration(milliseconds: 120),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Segmented(
            items: ['overview', 'revenue', 'customers', 'services', 'operations', 'purchasing', if (showExpenses) 'expenses', 'loyalty', 'technicians'],
            labels: const {
              'expenses': 'Expenses & payroll',
              'overview': 'Overview',
              'revenue': 'Revenue',
              'customers': 'Customers',
              'services': 'Services',
              'operations': 'Operations',
              'purchasing': 'Purchasing',
              'loyalty': 'Loyalty',
              'technicians': 'Technicians',
            },
            value: tab,
            itemWidth: 112,
            onChanged: onTabChanged,
          ),
          const SizedBox(height: 12),
          LayoutBuilder(builder: (context, c) {
            final presetsBar = _Segmented(
              items: _presets,
              labels: _presetLabels,
              value: preset,
              itemWidth: 84,
              onChanged: onPresetChanged,
            );
            final secondaryRow = Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _PickChip(label: rangeText, icon: LucideIcons.calendar, selected: preset == 'custom', onTap: onPickCustom),
                _PickChip(label: 'Compare', icon: LucideIcons.rotateCcw, selected: compare, onTap: onToggleCompare),
                _Segmented(
                  items: const ['auto', 'day', 'week', 'month'],
                  labels: const {'auto': 'Auto', 'day': 'Day', 'week': 'Week', 'month': 'Month'},
                  value: gran,
                  itemWidth: 66,
                  onChanged: onGranChanged,
                ),
              ],
            );

            if (c.maxWidth >= 1180) {
              return Row(
                children: [
                  Expanded(child: presetsBar),
                  const SizedBox(width: 12),
                  secondaryRow,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [presetsBar, const SizedBox(height: 10), secondaryRow],
            );
          }),
        ],
      ),
    );
  }
}

class _StageAndRailLayout extends StatelessWidget {
  const _StageAndRailLayout({required this.stageSections, required this.railSections});
  final List<Widget> stageSections;
  final List<Widget> railSections;

  Widget _column(List<Widget> list) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < list.length; i++) ...[
        _FadeSlide(delay: Duration(milliseconds: 50 * i), dy: 12, child: list[i]),
        if (i != list.length - 1) const SizedBox(height: 16),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 980) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 64, child: _column(stageSections)),
            const SizedBox(width: 16),
            Expanded(flex: 36, child: _column(railSections)),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _column(stageSections),
          if (railSections.isNotEmpty) ...[const SizedBox(height: 16), _column(railSections)],
        ],
      );
    });
  }
}

/* ========================================================================== */
/* KPI Grid, Sparklines & Signal Card                                         */
/* ========================================================================== */

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.items, required this.compare});
  final List<_Kpi> items;
  final bool compare;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final cols = (c.maxWidth / 250).floor().clamp(1, 4);
      final w = (c.maxWidth - 12 * (cols - 1)) / cols;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (var i = 0; i < items.length; i++)
            SizedBox(
              width: w,
              child: _KpiTile(k: items[i], compare: compare, delay: Duration(milliseconds: 35 * i)),
            ),
        ],
      );
    });
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({required this.k, required this.compare, required this.delay});
  final _Kpi k;
  final bool compare;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    Widget delta;
    if (k.snapshot || !compare) {
      delta = Text(
        k.hint ?? (k.snapshot ? 'Right now' : ''),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: _ios(11, c: Colors.white.withValues(alpha: 0.52)),
      );
    } else {
      final p = _pct(k.cur, k.prev);
      if (p == null) {
        // Eski sarı renk yerine Crimson-Glass parlak yakut rozet
        delta = const _Badge(label: 'New', color: _redHi, icon: LucideIcons.sparkles);
      } else {
        final good = k.lower ? p <= 0 : p >= 0;
        final col = p == 0 ? Colors.white.withValues(alpha: 0.52) : (good ? _emerald : _rose);
        delta = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(p == 0 ? LucideIcons.minus : (p > 0 ? LucideIcons.trendingUp : LucideIcons.trendingDown), size: 12, color: col),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                '${p.abs().toStringAsFixed(1)}% vs prev',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _iosNum(11, c: col, w: FontWeight.w600),
              ),
            ),
          ],
        );
      }
    }

    return _Glass(
      radius: 22,
      delay: delay,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: k.color.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: k.color.withValues(alpha: 0.28)),
                ),
                child: Icon(k.icon, size: 14, color: k.color),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  k.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ios(12, c: Colors.white.withValues(alpha: 0.62), w: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: k.cur),
            duration: const Duration(milliseconds: 950),
            curve: _ease,
            builder: (_, v, __) => FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(k.fmt(v), style: _iosNum(24, c: Colors.white, w: FontWeight.w700, ls: -0.6)),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(child: delta),
              const SizedBox(width: 8),
              if (k.spark.isNotEmpty) _Spark(values: k.spark, color: k.color),
            ],
          ),
        ],
      ),
    );
  }
}

class _Spark extends StatelessWidget {
  const _Spark({required this.values, required this.color});
  final List<double> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (values.length < 2 || values.every((v) => v == 0)) {
      return SizedBox(
        width: 72,
        height: 30,
        child: Center(child: Container(height: 2, width: 54, color: Colors.white.withValues(alpha: 0.08))),
      );
    }
    final maxV = values.reduce(math.max);
    return SizedBox(
      width: 72,
      height: 30,
      child: LineChart(
        LineChartData(
          minY: 0,
          maxY: maxV <= 0 ? 1 : maxV * 1.15,
          gridData: const FlGridData(show: false),
          titlesData: const FlTitlesData(show: false),
          borderData: FlBorderData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
          lineBarsData: [
            LineChartBarData(
              spots: [for (var i = 0; i < values.length; i++) FlSpot(i.toDouble(), values[i])],
              isCurved: true,
              curveSmoothness: 0.3,
              barWidth: 1.8,
              color: color,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(
                show: true,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [color.withValues(alpha: 0.28), color.withValues(alpha: 0)],
                ),
              ),
            ),
          ],
        ),
        duration: const Duration(milliseconds: 450),
        curve: _ease,
      ),
    );
  }
}

class _SignalCard extends StatelessWidget {
  const _SignalCard({
    required this.title,
    required this.badge,
    required this.color,
    required this.progress,
    required this.subtitle,
    required this.stats,
  });

  final String title;
  final String badge;
  final Color color;
  final double progress;
  final String subtitle;
  final List<(String, String)> stats;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    return _Glass(
      radius: 24,
      tint: color == _redHi ? const Color(0xFF8A1030) : null,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _PulseDot(color: color, size: 5),
              const SizedBox(width: 6),
              Expanded(child: Text(title, style: _ios(15, c: Colors.white, w: FontWeight.w700))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: color.withValues(alpha: 0.35)),
                ),
                child: Text(badge, style: _iosNum(11, c: color, w: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(subtitle, style: _ios(12, c: Colors.white.withValues(alpha: 0.58))),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 8,
              child: Stack(
                children: [
                  Container(color: Colors.white.withValues(alpha: 0.07)),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: p),
                    duration: const Duration(milliseconds: 1200),
                    curve: _ease,
                    builder: (_, v, __) => FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: v.clamp(0.0, 1.0),
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(colors: [color.withValues(alpha: 0.65), color]),
                          boxShadow: [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 8)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (var i = 0; i < stats.length; i++) ...[
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(stats[i].$1, style: _ios(10.5, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w500)),
                        const SizedBox(height: 3),
                        Text(stats[i].$2, style: _iosNum(13, c: Colors.white, w: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
                if (i != stats.length - 1) const SizedBox(width: 8),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Charts (Unclipped Touch Tooltips + iOS Typography)                         */
/* ========================================================================== */

class _LS {
  const _LS(this.name, this.values, this.color, {this.dashed = false, this.area = false});
  final String name;
  final List<double?> values;
  final Color color;
  final bool dashed;
  final bool area;
}

class _LineW extends StatelessWidget {
  const _LineW({required this.labels, required this.series, required this.fmtY, this.fmtTip, this.height = 260});
  final List<String> labels;
  final List<_LS> series;
  final String Function(double) fmtY;
  final String Function(double)? fmtTip;
  final double height;

  @override
  Widget build(BuildContext context) {
    final n = labels.length;
    var maxV = 0.0;
    for (final s in series) {
      for (final v in s.values) {
        if (v != null && v > maxV) maxV = v;
      }
    }
    final maxY = maxV <= 0 ? 1.0 : maxV * 1.24;
    final step = math.max(1, (n / 7).ceil());
    final tip = fmtTip ?? fmtY;

    return _Reveal(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(top: 10, end: 6),
        child: SizedBox(
          height: height,
          child: LineChart(
            LineChartData(
              minY: 0,
              maxY: maxY,
              minX: 0,
              maxX: math.max(1, n - 1).toDouble(),
              clipData: const FlClipData.none(),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: maxY / 4,
                getDrawingHorizontalLine: (_) => FlLine(color: Colors.white.withValues(alpha: 0.07), strokeWidth: 1),
              ),
              titlesData: FlTitlesData(
                topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 50,
                    interval: maxY / 4,
                    getTitlesWidget: (v, meta) => Text(fmtY(v), style: _iosNum(10, c: Colors.white.withValues(alpha: 0.48), w: FontWeight.w500)),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    interval: 1,
                    getTitlesWidget: (v, meta) {
                      final i = v.round();
                      if (i < 0 || i >= n || i % step != 0 || (v - i).abs() > 0.01) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(labels[i], style: _iosNum(10, c: Colors.white.withValues(alpha: 0.48), w: FontWeight.w500)),
                      );
                    },
                  ),
                ),
              ),
              borderData: FlBorderData(show: false),
              lineTouchData: LineTouchData(
                handleBuiltInTouches: true,
                getTouchedSpotIndicator: (barData, spotIndexes) => [
                  for (final _ in spotIndexes)
                    TouchedSpotIndicatorData(
                      FlLine(color: _redHi.withValues(alpha: 0.45), strokeWidth: 1.2, dashArray: [4, 4]),
                      FlDotData(
                        show: true,
                        getDotPainter: (spot, pct, bar, i) => FlDotCirclePainter(
                          radius: 4.5,
                          color: _redHi,
                          strokeWidth: 2.5,
                          strokeColor: Colors.white,
                        ),
                      ),
                    ),
                ],
                touchTooltipData: LineTouchTooltipData(
                  fitInsideHorizontally: true,
                  fitInsideVertically: true,
                  tooltipPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  tooltipMargin: 10,
                  getTooltipColor: (_) => const Color(0xF01C0810),
                  tooltipBorder: BorderSide(color: _redHi.withValues(alpha: 0.45), width: 1.1),
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      LineTooltipItem(
                        '${s.barIndex == 0 ? '${labels[s.x.round().clamp(0, n - 1)]}\n' : ''}${series[s.barIndex].name}  ${tip(s.y)}',
                        _iosNum(11, c: s.barIndex == 0 ? Colors.white : Colors.white.withValues(alpha: 0.72), w: FontWeight.w600),
                      ),
                  ],
                ),
              ),
              lineBarsData: [
                for (final s in series)
                  LineChartBarData(
                    spots: [for (var i = 0; i < n; i++) s.values[i] == null ? FlSpot.nullSpot : FlSpot(i.toDouble(), s.values[i]!)],
                    isCurved: n > 2,
                    curveSmoothness: 0.25,
                    barWidth: s.dashed ? 1.6 : 2.5,
                    color: s.color,
                    dashArray: s.dashed ? [5, 5] : null,
                    dotData: FlDotData(
                      show: n <= 16 && !s.dashed,
                      getDotPainter: (spot, pct, bar, i) => FlDotCirclePainter(radius: 3.0, color: s.color, strokeWidth: 2, strokeColor: _wine),
                    ),
                    belowBarData: BarAreaData(
                      show: s.area,
                      gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [s.color.withValues(alpha: 0.26), s.color.withValues(alpha: 0)]),
                    ),
                  ),
              ],
            ),
            duration: const Duration(milliseconds: 450),
            curve: _ease,
          ),
        ),
      ),
    );
  }
}

class _BS {
  const _BS(this.name, this.values, this.color);
  final String name;
  final List<double> values;
  final Color color;
}

class _BarW extends StatelessWidget {
  const _BarW({required this.labels, required this.series, required this.fmtY, this.fmtTip, this.stacked = false, this.height = 240});
  final List<String> labels;
  final List<_BS> series;
  final String Function(double) fmtY;
  final String Function(double)? fmtTip;
  final bool stacked;
  final double height;

  @override
  Widget build(BuildContext context) {
    final n = labels.length;
    final tip = fmtTip ?? fmtY;
    var maxV = 0.0;
    for (var i = 0; i < n; i++) {
      if (stacked) {
        final t = series.fold<double>(0, (a, s) => a + (i < s.values.length ? s.values[i] : 0));
        if (t > maxV) maxV = t;
      } else {
        for (final s in series) {
          if (i < s.values.length && s.values[i] > maxV) maxV = s.values[i];
        }
      }
    }
    final maxY = maxV <= 0 ? 1.0 : maxV * 1.24;
    final step = math.max(1, (n / 8).ceil());

    return _Reveal(
      child: Padding(
        padding: const EdgeInsetsDirectional.only(top: 10, end: 6),
        child: SizedBox(
          height: height,
          child: LayoutBuilder(builder: (context, c) {
            final k = stacked ? 1 : series.length;
            final bw = ((c.maxWidth - 56) / math.max(1, n) / (k + 0.9)).clamp(3.0, 26.0);
            final radius = BorderRadius.vertical(top: Radius.circular(bw > 8 ? 6 : 3));
            return BarChart(
              BarChartData(
                minY: 0,
                maxY: maxY,
                alignment: BarChartAlignment.spaceAround,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  horizontalInterval: maxY / 4,
                  getDrawingHorizontalLine: (_) => FlLine(color: Colors.white.withValues(alpha: 0.07), strokeWidth: 1),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 50,
                      interval: maxY / 4,
                      getTitlesWidget: (v, meta) => Text(fmtY(v), style: _iosNum(10, c: Colors.white.withValues(alpha: 0.48), w: FontWeight.w500)),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 28,
                      getTitlesWidget: (v, meta) {
                        final i = v.round();
                        if (i < 0 || i >= n || i % step != 0) return const SizedBox.shrink();
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(labels[i], style: _iosNum(10, c: Colors.white.withValues(alpha: 0.48), w: FontWeight.w500)),
                        );
                      },
                    ),
                  ),
                ),
                barTouchData: BarTouchData(
                  handleBuiltInTouches: true,
                  touchTooltipData: BarTouchTooltipData(
                    fitInsideHorizontally: true,
                    fitInsideVertically: true,
                    tooltipPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    tooltipMargin: 10,
                    getTooltipColor: (_) => const Color(0xF01C0810),
                    tooltipBorder: BorderSide(color: _redHi.withValues(alpha: 0.45), width: 1.1),
                    getTooltipItem: (group, gi, rod, ri) {
                      final i = group.x;
                      if (i < 0 || i >= n) return null;
                      final lines = stacked
                          ? [for (final s in series) '${s.name}  ${tip(i < s.values.length ? s.values[i] : 0)}']
                          : ['${series[ri].name}  ${tip(rod.toY)}'];
                      return BarTooltipItem('${labels[i]}\n${lines.join('\n')}', _iosNum(11, c: Colors.white, w: FontWeight.w600));
                    },
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < n; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 3,
                      barRods: stacked
                          ? () {
                        var from = 0.0;
                        final items = <BarChartRodStackItem>[];
                        for (final s in series) {
                          final v = i < s.values.length ? s.values[i] : 0.0;
                          if (v > 0) items.add(BarChartRodStackItem(from, from + v, s.color));
                          from += v;
                        }
                        return [BarChartRodData(toY: from, width: bw, borderRadius: radius, rodStackItems: items, color: Colors.transparent)];
                      }()
                          : [
                        for (final s in series)
                          BarChartRodData(toY: i < s.values.length ? s.values[i] : 0, width: bw, color: s.color, borderRadius: radius),
                      ],
                    ),
                ],
              ),
              duration: const Duration(milliseconds: 450),
              curve: _ease,
            );
          }),
        ),
      ),
    );
  }
}

class _DonutItem {
  const _DonutItem(this.label, this.value, this.color);
  final String label;
  final double value;
  final Color color;
}

class _Donut extends StatefulWidget {
  const _Donut({required this.items, required this.fmt, this.centerLabel = 'Total'});
  final List<_DonutItem> items;
  final String Function(double) fmt;
  final String centerLabel;

  @override
  State<_Donut> createState() => _DonutState();
}

class _DonutState extends State<_Donut> {
  int _t = -1;

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final total = items.fold<double>(0, (a, e) => a + e.value);
    if (total <= 0) return const _NoData();
    final hov = (_t >= 0 && _t < items.length) ? items[_t] : null;

    return Column(
      children: [
        _Reveal(
          wipe: false,
          child: SizedBox(
            height: 196,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    sectionsSpace: 3,
                    centerSpaceRadius: 56,
                    startDegreeOffset: -90,
                    pieTouchData: PieTouchData(
                      touchCallback: (event, resp) {
                        final i = resp?.touchedSection?.touchedSectionIndex ?? -1;
                        if (i != _t) setState(() => _t = i);
                      },
                    ),
                    sections: [
                      for (var i = 0; i < items.length; i++)
                        PieChartSectionData(value: items[i].value, color: items[i].color, radius: _t == i ? 28 : 21, showTitle: false),
                    ],
                  ),
                  duration: const Duration(milliseconds: 350),
                  curve: _ease,
                ),
                IgnorePointer(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text((hov?.label ?? widget.centerLabel).toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _ios(9.5, c: Colors.white.withValues(alpha: 0.55), w: FontWeight.w600, ls: 0.8)),
                      const SizedBox(height: 3),
                      AnimatedSwitcher(
                        duration: _fast,
                        child: Text(widget.fmt(hov?.value ?? total), key: ValueKey(_t), style: _iosNum(20, c: Colors.white, w: FontWeight.w700)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < items.length; i++)
          MouseRegion(
            onEnter: (_) => setState(() => _t = i),
            onExit: (_) => setState(() => _t = -1),
            child: AnimatedContainer(
              duration: _fast,
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(color: _t == i ? Colors.white.withValues(alpha: 0.06) : Colors.transparent, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Container(width: 9, height: 9, decoration: BoxDecoration(color: items[i].color, shape: BoxShape.circle)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(items[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ios(12.5, c: Colors.white, w: FontWeight.w500))),
                  Text(_pctText(items[i].value / total * 100), style: _iosNum(11, c: Colors.white.withValues(alpha: 0.52), w: FontWeight.w500)),
                  const SizedBox(width: 12),
                  Text(widget.fmt(items[i].value), style: _iosNum(12, w: FontWeight.w600)),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _HItem {
  const _HItem(this.label, this.value, this.color);
  final String label;
  final double value;
  final Color color;
}

class _TopCustomersColumn extends StatelessWidget {
  const _TopCustomersColumn({required this.items, required this.fmt});
  final List<_HItem> items;
  final String Function(double) fmt;

  @override
  Widget build(BuildContext context) {
    final maxV = items.isEmpty ? 0.0 : items.map((e) => e.value).reduce(math.max);
    final total = items.fold<double>(0, (a, e) => a + e.value);
    if (items.isEmpty || maxV <= 0) return const _NoData(text: 'No customer revenue in this period.');

    return Column(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: i == 0 ? 0.065 : 0.035),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: i == 0 ? _redHi.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.06),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 24,
                      height: 24,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: i == 0
                              ? const [Color(0xFFFF2E5F), Color(0xFFB4123A)]
                              : [items[i].color.withValues(alpha: 0.32), items[i].color.withValues(alpha: 0.12)],
                        ),
                      ),
                      child: Text('${i + 1}', style: _iosNum(11, c: Colors.white, w: FontWeight.w700)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        items[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ios(12.5, c: Colors.white, w: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(fmt(items[i].value), style: _iosNum(12.5, c: Colors.white, w: FontWeight.w700)),
                        if (total > 0)
                          Text(
                            _pctText(items[i].value / total * 100),
                            style: _iosNum(10, c: Colors.white.withValues(alpha: 0.48), w: FontWeight.w500),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 6,
                    child: Stack(
                      children: [
                        Container(color: Colors.white.withValues(alpha: 0.06)),
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0, end: items[i].value / maxV),
                          duration: Duration(milliseconds: 680 + i * 70),
                          curve: _ease,
                          builder: (_, t, __) => FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: t.clamp(0.0, 1.0),
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: i == 0 ? const [_red, _redHi] : [items[i].color.withValues(alpha: 0.7), items[i].color],
                                ),
                                boxShadow: [BoxShadow(color: (i == 0 ? _redHi : items[i].color).withValues(alpha: 0.4), blurRadius: 8)],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (i != items.length - 1) const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _HBars extends StatelessWidget {
  const _HBars({required this.items, required this.fmt, this.emptyText = 'No data in this period.'});
  final List<_HItem> items;
  final String Function(double) fmt;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    final maxV = items.isEmpty ? 0.0 : items.map((e) => e.value).reduce(math.max);
    if (items.isEmpty || maxV <= 0) return _NoData(text: emptyText);
    return Column(
      children: [
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(items[i].label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _ios(12.5, c: Colors.white, w: FontWeight.w500))),
                    Text(fmt(items[i].value), style: _iosNum(12, w: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 8,
                    child: Stack(
                      children: [
                        Container(color: Colors.white.withValues(alpha: 0.07)),
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0, end: items[i].value / maxV),
                          duration: Duration(milliseconds: 700 + i * 80),
                          curve: _ease,
                          builder: (_, t, __) => FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: t.clamp(0.0, 1.0),
                            child: Container(
                              decoration: BoxDecoration(
                                color: items[i].color,
                                boxShadow: [BoxShadow(color: items[i].color.withValues(alpha: 0.45), blurRadius: 8)],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Heat extends StatelessWidget {
  const _Heat({required this.grid, required this.hours});
  final List<List<int>> grid;
  final List<int> hours;

  @override
  Widget build(BuildContext context) {
    var maxV = 0;
    for (final r in grid) {
      for (final v in r) {
        if (v > maxV) maxV = v;
      }
    }
    if (maxV == 0) return const _NoData(text: 'No bookings in this period.');
    return LayoutBuilder(builder: (context, c) {
      final cellW = ((c.maxWidth - 42) / hours.length);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(width: 42),
              for (final h in hours) SizedBox(width: cellW, child: Center(child: Text('$h', style: _iosNum(9.5, c: Colors.white.withValues(alpha: 0.48), w: FontWeight.w500)))),
            ],
          ),
          const SizedBox(height: 6),
          for (var r = 0; r < grid.length; r++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  SizedBox(width: 42, child: Text(_weekdays[r], style: _ios(11, c: Colors.white.withValues(alpha: 0.62), w: FontWeight.w500))),
                  for (var h = 0; h < hours.length; h++)
                    SizedBox(
                      width: cellW,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Tooltip(
                          message: tr('${_weekdays[r]} ${hours[h]}:00 · ${grid[r][h]} booking${grid[r][h] == 1 ? '' : 's'}'),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: 0, end: grid[r][h] / maxV),
                            duration: Duration(milliseconds: 500 + (r * hours.length + h) * 6),
                            curve: _ease,
                            builder: (_, t, __) => Container(
                              height: 26,
                              decoration: BoxDecoration(
                                color: Color.lerp(Colors.white.withValues(alpha: 0.05), _redHi.withValues(alpha: 0.92), t.clamp(0.0, 1.0)),
                                borderRadius: BorderRadius.circular(7),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    });
  }
}

class _Col {
  const _Col(this.label, {this.flex = 1, this.right = false, this.mono = false});
  final String label;
  final int flex;
  final bool right;
  final bool mono;
}

class _Tbl extends StatelessWidget {
  const _Tbl({required this.cols, required this.rows, this.emptyText = 'No data in this period.'});
  final List<_Col> cols;
  final List<List<String>> rows;
  final String emptyText;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return _NoData(text: emptyText);
    return LayoutBuilder(builder: (context, c) {
      final w = math.max(c.maxWidth, 460.0);
      Widget row(List<Widget> cells) => Row(
        children: [
          for (var i = 0; i < cols.length; i++)
            Expanded(flex: cols[i].flex, child: Align(alignment: cols[i].right ? Alignment.centerRight : Alignment.centerLeft, child: cells[i])),
        ],
      );
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: w,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: row([for (final col in cols) Text(col.label, style: _ios(10.5, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w600))]),
              ),
              for (var r = 0; r < rows.length; r++) ...[
                Container(height: 1, color: Colors.white.withValues(alpha: 0.07)),
                _FadeSlide(
                  delay: Duration(milliseconds: math.min(r * 30, 240)),
                  dy: 6,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: row([
                      for (var i = 0; i < cols.length; i++)
                        Text(
                          rows[r][i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: i == 0
                              ? _ios(12.5, c: Colors.white, w: FontWeight.w600)
                              : (cols[i].mono ? _iosNum(12, c: Colors.white.withValues(alpha: 0.9), w: FontWeight.w600) : _ios(12, c: Colors.white.withValues(alpha: 0.65))),
                        ),
                    ]),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    });
  }
}

class _LockedCard extends StatelessWidget {
  const _LockedCard();

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 24,
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: _sky.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14)),
                child: const Icon(LucideIcons.clock, size: 19, color: _sky),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('Technician performance', style: _ios(17, c: Colors.white, w: FontWeight.w700)),
                        const _Badge(label: 'Coming soon', color: _sky, icon: LucideIcons.clock),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text('Switches on once the staff directory is connected.', style: _ios(12, c: Colors.white.withValues(alpha: 0.55))),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Text(
            'The report is built: jobs delivered, revenue, turnaround, open workload and load per technician, all following the date range above. It reads the technician name already stored on each job order, so it needs no extra setup beyond enabling it.',
            style: _ios(12.5, c: Colors.white.withValues(alpha: 0.72), h: 1.55),
          ),
          const SizedBox(height: 18),
          IgnorePointer(
            child: Opacity(
              opacity: 0.35,
              child: Column(
                children: [
                  for (var i = 0; i < 4; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Row(
                        children: [
                          Container(width: 30, height: 30, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.08), shape: BoxShape.circle)),
                          const SizedBox(width: 12),
                          Container(width: 110, height: 9, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(5))),
                          const SizedBox(width: 18),
                          Expanded(child: Container(height: 8, decoration: BoxDecoration(color: _pal(i).withValues(alpha: 0.55), borderRadius: BorderRadius.circular(5)))),
                          const SizedBox(width: 18),
                          Container(width: 40, height: 9, decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(5))),
                        ],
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

class _Reveal extends StatelessWidget {
  const _Reveal({required this.child, this.wipe = true});
  final Widget child;
  final bool wipe;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 800),
      curve: _ease,
      builder: (_, t, c) {
        final v = t.clamp(0.0, 1.0);
        if (!wipe) return Opacity(opacity: v, child: Transform.scale(scale: 0.9 + 0.1 * v, child: c));
        if (v >= 0.999) return c!;
        return Opacity(
          opacity: v,
          child: ClipRect(child: Align(alignment: AlignmentDirectional.centerStart, widthFactor: math.max(0.001, v), child: c)),
        );
      },
      child: child,
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({required this.title, required this.child, this.subtitle, this.trailing, this.accent = _redHi});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          PositionedDirectional(top: -70, end: -60, child: _BreathingGlow(color: accent, size: 190)),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 8,
                spacing: 12,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: _ios(16, c: Colors.white, w: FontWeight.w700)),
                      if (subtitle != null) ...[
                        const SizedBox(height: 2),
                        Text(subtitle!, style: _ios(11.5, c: Colors.white.withValues(alpha: 0.54))),
                      ],
                    ],
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
              const SizedBox(height: 18),
              child,
            ],
          ),
        ],
      ),
    );
  }
}

class _NoData extends StatelessWidget {
  const _NoData({this.text = 'No data in this period.'});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 34),
      child: Column(
        children: [
          Icon(LucideIcons.search, size: 22, color: Colors.white.withValues(alpha: 0.35)),
          const SizedBox(height: 10),
          Text(text, textAlign: TextAlign.center, style: _ios(12, c: Colors.white.withValues(alpha: 0.54))),
        ],
      ),
    );
  }
}

class _Tap extends StatefulWidget {
  const _Tap({required this.child, this.onTap, this.radius = 12});
  final Widget child;
  final VoidCallback? onTap;
  final double radius;

  @override
  State<_Tap> createState() => _TapState();
}

class _TapState extends State<_Tap> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: (_down && widget.onTap != null) ? 0.97 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(widget.radius),
          hoverColor: Colors.white.withValues(alpha: 0.04),
          splashColor: _red.withValues(alpha: 0.14),
          highlightColor: Colors.transparent,
          onTap: widget.onTap,
          onHighlightChanged: (v) => setState(() => _down = v),
          child: widget.child,
        ),
      ),
    );
  }
}

class _FadeSlide extends StatelessWidget {
  const _FadeSlide({required this.child, this.delay = Duration.zero, this.dy = 14});
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  Widget build(BuildContext context) {
    final total = 520 + delay.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay.inMilliseconds / total, 1, curve: _ease),
      builder: (_, t, c) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - t.clamp(0.0, 1.0)) * dy), child: c),
      ),
      child: child,
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.items, required this.labels, required this.value, required this.onChanged, this.itemWidth = 112});
  final List<String> items;
  final Map<String, String> labels;
  final String value;
  final ValueChanged<String> onChanged;
  final double itemWidth;

  @override
  Widget build(BuildContext context) {
    final idx = math.max(0, items.indexOf(value));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.045),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: SizedBox(
          width: itemWidth * items.length,
          height: 34,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: _med,
                curve: Curves.easeOutBack,
                left: idx * itemWidth,
                top: 0,
                bottom: 0,
                width: itemWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [Color(0xFFC4153F), Color(0xFF7E0D29)]),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: _redHi.withValues(alpha: 0.45)),
                    boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 2))],
                  ),
                ),
              ),
              Row(
                children: [
                  for (final it in items)
                    SizedBox(
                      width: itemWidth,
                      height: 34,
                      child: _Tap(
                        radius: 11,
                        onTap: () => onChanged(it),
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: _fast,
                            style: _ios(
                              12,
                              c: it == value ? Colors.white : Colors.white.withValues(alpha: 0.58),
                              w: it == value ? FontWeight.w600 : FontWeight.w500,
                            ),
                            child: Text(labels[it] ?? it),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickChip extends StatelessWidget {
  const _PickChip({required this.label, required this.selected, required this.onTap, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      decoration: BoxDecoration(
        color: selected ? _red.withValues(alpha: 0.22) : Colors.white.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? _redHi.withValues(alpha: 0.65) : Colors.white.withValues(alpha: 0.09)),
      ),
      child: _Tap(
        radius: 20,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 12, color: selected ? _redHi : Colors.white.withValues(alpha: 0.62)),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: _ios(
                  11.5,
                  c: selected ? Colors.white : Colors.white.withValues(alpha: 0.78),
                  w: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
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
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.38)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: color),
          const SizedBox(width: 4),
          Text(label, style: _ios(10.5, c: color, w: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 20,
      tint: _rose,
      padding: const EdgeInsets.all(18),
      child: Text('Could not load report data.\n$message', style: _ios(12, c: _rose)),
    );
  }
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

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
        final o = 0.03 + 0.045 * _c.value;
        Widget block(double h) => Container(
          height: h,
          margin: const EdgeInsets.only(bottom: 14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: o),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
          ),
        );
        return Column(children: [block(112), block(112), block(290), block(220)]);
      },
    );
  }
}
