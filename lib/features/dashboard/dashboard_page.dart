import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/animations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/admin_calcs.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../../core/i18n/i18n.dart';

/* ========================================================================== */
/* Tokens & Helpers                                                           */
/* ========================================================================== */

const _kBgAsset = 'assets/images/admin_bg_revline.png';

const _ease = Curves.easeOutCubic;
const _med = Duration(milliseconds: 320);

const _red = Color(0xFFE0123F);
const _redHi = Color(0xFFFF2E5F);
const _wine = Color(0xFF0A0508);
const _fillRedTop = Color(0xD0731030);
const _fillRedBot = Color(0xE03A0A1B);
const _up = Color(0xFF34D17A);
const _down = Color(0xFFFF3B62);
const _gold = Color(0xFFF2C46C);
const _sky = Color(0xFF56C8FF);
const _violet = Color(0xFFC06BFF);

TextStyle _pj(
    double s, {
      Color? c,
      FontWeight w = FontWeight.w500,
      double? ls,
      double? h,
    }) =>
    GoogleFonts.plusJakartaSans(
      fontSize: s,
      color: c ?? Colors.white,
      fontWeight: w,
      letterSpacing: ls,
      height: h,
    );

TextStyle _mono(
    double s, {
      Color? c,
      FontWeight w = FontWeight.w500,
      double? ls,
    }) =>
    GoogleFonts.jetBrainsMono(
      fontSize: s,
      color: c ?? Colors.white,
      fontWeight: w,
      letterSpacing: ls,
    );

Color _fade(Color c, double k) =>
    c.withValues(alpha: math.min(1.0, math.max(0.0, c.a * k)));

double _pctDelta(num current, num previous) {
  if (previous == 0) return current == 0 ? 0 : 100;
  return ((current - previous) / previous) * 100;
}

bool _isSameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime _fromEpochSmart(int raw) {
  if (raw <= 0) return DateTime.now();
  final ms = raw < 100000000000 ? raw * 1000 : raw;
  return DateTime.fromMillisecondsSinceEpoch(ms);
}

String _greetingNow(DateTime now) {
  final h = now.hour;
  if (h < 12) return 'Good morning';
  if (h < 18) return 'Good afternoon';
  return 'Good evening';
}

/* ========================================================================== */
/* Dynamic Dashboard Snapshot (Built from provider1.dart & model1.dart)         */
/* ========================================================================== */

class _RevenuePoint {
  const _RevenuePoint({
    required this.label,
    required this.revenue,
    required this.jobs,
  });

  final String label;
  final double revenue;
  final int jobs;
}

class _ServiceSlice {
  const _ServiceSlice({required this.name, required this.count});
  final String name;
  final double count;
}

class _BranchPerf {
  const _BranchPerf({
    required this.id,
    required this.name,
    required this.revenue,
  });

  final String id;
  final String name;
  final double revenue;
}

class _StageRowData {
  const _StageRowData({required this.label, required this.count});
  final String label;
  final int count;
}

class _ActivityEntry {
  const _ActivityEntry({
    required this.title,
    required this.subtitle,
    required this.at,
    required this.tone,
  });

  final String title;
  final String subtitle;
  final DateTime at;
  final String tone;
}

class _DashboardSnapshot {
  const _DashboardSnapshot({
    required this.now,
    required this.merchant,
    required this.todays,
    required this.activeJobs,
    required this.readyVehicles,
    required this.monthlyRevenue,
    required this.lastMonthRevenue,
    required this.weeklyRevenueDeltaPct,
    required this.newCustomers,
    required this.prevNewCustomers,
    required this.yesterdayBookings,
    required this.sparkAppt,
    required this.sparkActive,
    required this.sparkCustomers,
    required this.sparkRevenue,
    required this.revenueSeries,
    required this.serviceMix,
    required this.stageCounts,
    required this.branchPerf,
    required this.activities,
  });

  final DateTime now;
  final AppMerchant? merchant;
  final List<AppAppointment> todays;
  final List<AppJobOrder> activeJobs;
  final List<AppVehicle> readyVehicles;
  final double monthlyRevenue;
  final double lastMonthRevenue;
  final double weeklyRevenueDeltaPct;
  final int newCustomers;
  final int prevNewCustomers;
  final int yesterdayBookings;
  final List<double> sparkAppt;
  final List<double> sparkActive;
  final List<double> sparkCustomers;
  final List<double> sparkRevenue;
  final List<_RevenuePoint> revenueSeries;
  final List<_ServiceSlice> serviceMix;
  final List<_StageRowData> stageCounts;
  final List<_BranchPerf> branchPerf;
  final List<_ActivityEntry> activities;

  factory _DashboardSnapshot.compute({
    required DateTime now,
    required AppMerchant? merchant,
    required List<AppAppointment> appointments,
    required List<AppJobOrder> jobs,
    required List<AppInvoice> invoices,
    required List<AppCustomer> customers,
    required List<AppVehicle> vehicles,
    required List<AppBranch> branches,
  }) {
    final todayStart = DateTime(now.year, now.month, now.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final thisMonthStart = DateTime(now.year, now.month, 1);
    final lastMonthStart = DateTime(now.year, now.month - 1, 1);

    // Today's appointments
    final todays = appointments
        .where((a) => _isSameDay(a.start, todayStart) && a.status != 'cancelled')
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));

    final yesterdayBookings = appointments
        .where((a) => _isSameDay(a.start, yesterdayStart) && a.status != 'cancelled')
        .length;

    // Active jobs & ready vehicles
    final activeJobs = jobs
        .where((j) =>
    j.stage != 'delivered' &&
        j.stage != 'completed' &&
        j.stage != 'cancelled')
        .toList();

    final readyVehicles = vehicles
        .where((v) => v.status.trim().toLowerCase() == 'ready')
        .toList();

    // Revenue = collections dated by payment date (shared with Reports, M-01).
    final collections = collectionsOf(invoices);
    final hasInvoiceRevenue = collections.isNotEmpty;
    double monthlyRevenue = collectedBetween(
        collections, thisMonthStart.millisecondsSinceEpoch, 8640000000000000);
    double lastMonthRevenue = collectedBetween(collections,
        lastMonthStart.millisecondsSinceEpoch, thisMonthStart.millisecondsSinceEpoch);

    if (!hasInvoiceRevenue) {
      for (final j in jobs) {
        final isClosed = j.stage == 'delivered' || j.stage == 'completed';
        if (!isClosed) continue;
        final amt = j.price > 0 ? j.price : (j.laborCost + j.partsTotal);
        if (amt <= 0) continue;
        final dt = _fromEpochSmart(j.closedAt > 0 ? j.closedAt : j.createdAt);
        if (!dt.isBefore(thisMonthStart)) {
          monthlyRevenue += amt;
        } else if (!dt.isBefore(lastMonthStart) && dt.isBefore(thisMonthStart)) {
          lastMonthRevenue += amt;
        }
      }
    }

    // Customers count this month vs previous month
    final newCustomers = customers
        .where((c) => !c.joinedAt.isBefore(thisMonthStart))
        .length;
    final prevNewCustomers = customers
        .where((c) =>
    !c.joinedAt.isBefore(lastMonthStart) &&
        c.joinedAt.isBefore(thisMonthStart))
        .length;

    // 7-day revenue, jobs & sparklines
    const weekdayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final revenueSeries = <_RevenuePoint>[];
    final sparkAppt = <double>[];
    final sparkActive = <double>[];
    final sparkCustomers = <double>[];
    final sparkRevenue = <double>[];

    for (var offset = 6; offset >= 0; offset--) {
      final day = todayStart.subtract(Duration(days: offset));
      final nextDay = day.add(const Duration(days: 1));

      double dayRev = 0.0;
      var dayJobs = 0;

      if (hasInvoiceRevenue) {
        final dayInvoices = <String>{};
        for (final e in collections) {
          if (e.atMs >= day.millisecondsSinceEpoch && e.atMs < nextDay.millisecondsSinceEpoch) {
            dayRev += e.amount;
            dayInvoices.add(e.invoice.id);
          }
        }
        dayJobs += dayInvoices.length;
      }

      for (final j in jobs) {
        final created = _fromEpochSmart(j.createdAt);
        final closed = _fromEpochSmart(j.closedAt > 0 ? j.closedAt : j.createdAt);
        if (!hasInvoiceRevenue &&
            (j.stage == 'delivered' || j.stage == 'completed') &&
            !closed.isBefore(day) &&
            closed.isBefore(nextDay)) {
          dayRev += j.price > 0 ? j.price : (j.laborCost + j.partsTotal);
        }
        if (!created.isBefore(day) && created.isBefore(nextDay)) {
          if (!hasInvoiceRevenue) dayJobs += 1;
        }
      }

      final dayAppts = appointments
          .where((a) => _isSameDay(a.start, day) && a.status != 'cancelled')
          .length
          .toDouble();

      final dayActiveJobs = jobs.where((j) {
        final created = _fromEpochSmart(j.createdAt);
        final closed = j.closedAt > 0 ? _fromEpochSmart(j.closedAt) : null;
        final startedByDay = !created.isAfter(nextDay);
        final notClosedYet = closed == null || closed.isAfter(day);
        return startedByDay && notClosedYet && j.stage != 'cancelled';
      }).length.toDouble();

      final dayCust = customers
          .where((c) => _isSameDay(c.joinedAt, day))
          .length
          .toDouble();

      revenueSeries.add(
        _RevenuePoint(
          label: weekdayLabels[day.weekday - 1],
          revenue: dayRev,
          jobs: dayJobs,
        ),
      );
      sparkAppt.add(dayAppts);
      sparkActive.add(dayActiveJobs);
      sparkCustomers.add(dayCust);
      sparkRevenue.add(dayRev);
    }

    final last7Rev = revenueSeries.fold<double>(0, (s, p) => s + p.revenue);
    final prev7Start = todayStart.subtract(const Duration(days: 13));
    final prev7End = todayStart.subtract(const Duration(days: 6));
    double prev7Rev = 0.0;
    if (hasInvoiceRevenue) {
      prev7Rev = collectedBetween(collections, prev7Start.millisecondsSinceEpoch,
          prev7End.millisecondsSinceEpoch);
    } else {
      for (final j in jobs) {
        if (j.stage != 'delivered' && j.stage != 'completed') continue;
        final dt = _fromEpochSmart(j.closedAt > 0 ? j.closedAt : j.createdAt);
        if (!dt.isBefore(prev7Start) && dt.isBefore(prev7End)) {
          prev7Rev += j.price > 0 ? j.price : (j.laborCost + j.partsTotal);
        }
      }
    }
    final weeklyDelta = _pctDelta(last7Rev, prev7Rev);

    // Service mix this month
    final mixMap = <String, double>{};
    for (final a in appointments) {
      if (!a.start.isBefore(thisMonthStart) && a.status != 'cancelled') {
        final key = a.service.trim().isEmpty ? 'Service Maintenance' : a.service.trim();
        mixMap[key] = (mixMap[key] ?? 0) + 1;
      }
    }
    if (mixMap.isEmpty) {
      for (final j in jobs) {
        final key = j.service.trim().isEmpty
            ? (j.vehicleLabel.trim().isEmpty ? 'Workshop Job' : j.vehicleLabel.trim())
            : j.service.trim();
        mixMap[key] = (mixMap[key] ?? 0) + 1;
      }
    }
    final serviceMix = mixMap.entries
        .map((e) => _ServiceSlice(name: e.key, count: e.value))
        .toList()
      ..sort((a, b) => b.count.compareTo(a.count));

    // Floor stages
    int countStage(List<String> keys) => activeJobs
        .where((j) => keys.contains(j.stage.trim().toLowerCase()))
        .length;

    final stageCounts = <_StageRowData>[
      _StageRowData(
        label: 'Check-in & Inspection',
        count: countStage(['received', 'checkin', 'check_in', 'inspection', 'diagnosed']),
      ),
      _StageRowData(
        label: 'In Service Bay',
        count: countStage(['in_progress', 'service', 'repair', 'working']),
      ),
      _StageRowData(
        label: 'Waiting Parts',
        count: activeJobs
            .where((j) => j.waitingParts || j.stage.trim().toLowerCase() == 'waiting_parts')
            .length,
      ),
      _StageRowData(
        label: 'Quality & Ready',
        count: countStage(['quality', 'qc', 'ready', 'washing']),
      ),
      _StageRowData(
        label: 'Other Active',
        count: () {
          final accounted = countStage([
            'received',
            'checkin',
            'check_in',
            'inspection',
            'diagnosed',
            'in_progress',
            'service',
            'repair',
            'working',
            'waiting_parts',
            'quality',
            'qc',
            'ready',
            'washing',
          ]);
          final rem = activeJobs.length - accounted;
          return rem < 0 ? 0 : rem;
        }(),
      ),
    ];

    // Branch comparison (monthly)
    final branchRev = <String, double>{};
    for (final e in collections) {
      if (e.atMs < thisMonthStart.millisecondsSinceEpoch) continue;
      final bKey = e.invoice.branch.trim();
      if (bKey.isNotEmpty) branchRev[bKey] = (branchRev[bKey] ?? 0) + e.amount;
    }
    for (final j in jobs) {
      if (j.stage != 'delivered' && j.stage != 'completed') continue;
      final dt = _fromEpochSmart(j.closedAt > 0 ? j.closedAt : j.createdAt);
      if (dt.isBefore(thisMonthStart)) continue;
      final bKey = j.branch.trim();
      if (bKey.isNotEmpty && !hasInvoiceRevenue) {
        branchRev[bKey] =
            (branchRev[bKey] ?? 0) + (j.price > 0 ? j.price : (j.laborCost + j.partsTotal));
      }
    }

    final branchPerf = <_BranchPerf>[];
    if (branches.isNotEmpty) {
      for (final b in branches) {
        var rev = branchRev[b.id] ?? branchRev[b.name] ?? 0.0;
        if (rev == 0 && b.isCenter && branchRev.isEmpty && monthlyRevenue > 0) {
          rev = monthlyRevenue;
        }
        branchPerf.add(_BranchPerf(id: b.id, name: b.name, revenue: rev));
      }
      branchPerf.sort((a, b) => b.revenue.compareTo(a.revenue));
    } else if (branchRev.isNotEmpty) {
      branchRev.forEach((k, v) {
        branchPerf.add(_BranchPerf(id: k, name: k, revenue: v));
      });
      branchPerf.sort((a, b) => b.revenue.compareTo(a.revenue));
    }

    // Recent activity feed
    final activities = <_ActivityEntry>[];

    for (final j in jobs) {
      final at = _fromEpochSmart(
        j.stageChangedAt > 0 ? j.stageChangedAt : j.createdAt,
      );
      final who = j.customerName.trim().isEmpty ? 'Customer' : j.customerName.trim();
      final car = j.vehicleLabel.trim().isEmpty ? j.plate.trim() : j.vehicleLabel.trim();
      activities.add(
        _ActivityEntry(
          title: j.code.isNotEmpty ? '${j.code} · ${j.stage}' : 'Job · ${j.stage}',
          subtitle: car.isEmpty ? who : '$who · $car',
          at: at,
          tone: j.stage == 'delivered'
              ? 'jade'
              : (j.waitingParts ? 'aurum' : 'plasma'),
        ),
      );
    }

    for (final a in appointments) {
      final at = a.createdAt > 0 ? _fromEpochSmart(a.createdAt) : a.start;
      final who = a.customerName.trim().isEmpty ? 'Customer' : a.customerName.trim();
      activities.add(
        _ActivityEntry(
          title: 'Booking · ${a.status}',
          subtitle: '$who · ${a.service}',
          at: at,
          tone: a.status == 'confirmed'
              ? 'jade'
              : (a.status == 'cancelled' ? 'crimson' : 'cyan'),
        ),
      );
    }

    for (final inv in invoices) {
      final at = inv.createdAt > 0 ? _fromEpochSmart(inv.createdAt) : inv.issuedAt;
      final who = inv.customerName.trim().isEmpty ? 'Customer' : inv.customerName.trim();
      activities.add(
        _ActivityEntry(
          title: 'Invoice ${inv.number} · ${inv.state}',
          subtitle: '$who · ${Fmt.egp(inv.total)}',
          at: at,
          tone: inv.state == 'paid' ? 'jade' : 'aurum',
        ),
      );
    }

    activities.sort((a, b) => b.at.compareTo(a.at));

    return _DashboardSnapshot(
      now: now,
      merchant: merchant,
      todays: todays,
      activeJobs: activeJobs,
      readyVehicles: readyVehicles,
      monthlyRevenue: monthlyRevenue,
      lastMonthRevenue: lastMonthRevenue,
      weeklyRevenueDeltaPct: weeklyDelta,
      newCustomers: newCustomers,
      prevNewCustomers: prevNewCustomers,
      yesterdayBookings: yesterdayBookings,
      sparkAppt: sparkAppt,
      sparkActive: sparkActive,
      sparkCustomers: sparkCustomers,
      sparkRevenue: sparkRevenue,
      revenueSeries: revenueSeries,
      serviceMix: serviceMix,
      stageCounts: stageCounts,
      branchPerf: branchPerf,
      activities: activities.take(12).toList(),
    );
  }
}

/* ========================================================================== */
/* Page Entry                                                                 */
/* ========================================================================== */

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  DateTime _now = DateTime.now();
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _clockTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final merchantAsync = ref.watch(merchantProvider);
    final appointmentsAsync = ref.watch(appointmentsProvider);
    final jobsAsync = ref.watch(liveJobsProvider);
    final invoicesAsync = ref.watch(invoicesProvider);
    final customersAsync = ref.watch(customersProvider);
    final vehiclesAsync = ref.watch(vehiclesProvider);
    final branchesAsync = ref.watch(branchViewProvider);

    final hasData = merchantAsync.asData != null ||
        appointmentsAsync.asData != null ||
        jobsAsync.asData != null ||
        invoicesAsync.asData != null ||
        customersAsync.asData != null;

    final isLoading = !hasData &&
        (merchantAsync.isLoading ||
            appointmentsAsync.isLoading ||
            jobsAsync.isLoading ||
            invoicesAsync.isLoading ||
            customersAsync.isLoading);

    final hasError = !hasData &&
        (merchantAsync.hasError ||
            appointmentsAsync.hasError ||
            jobsAsync.hasError ||
            invoicesAsync.hasError ||
            customersAsync.hasError);

    if (isLoading) return const _DashboardSkeleton();

    if (hasError) {
      final err = merchantAsync.error ??
          appointmentsAsync.error ??
          jobsAsync.error ??
          invoicesAsync.error ??
          customersAsync.error ??
          'Unknown error';
      return _DashboardError(error: err);
    }

    final snapshot = _DashboardSnapshot.compute(
      now: _now,
      merchant: merchantAsync.asData?.value,
      appointments: appointmentsAsync.asData?.value ?? const <AppAppointment>[],
      jobs: jobsAsync.asData?.value ?? const <AppJobOrder>[],
      invoices: invoicesAsync.asData?.value ?? const <AppInvoice>[],
      customers: customersAsync.asData?.value ?? const <AppCustomer>[],
      vehicles: vehiclesAsync.asData?.value ?? const <AppVehicle>[],
      branches: branchesAsync.asData?.value ?? const <AppBranch>[],
    );

    // Aylık ciro hedefi: {dataRoot}/settings/dashboard/monthlyRevenueGoal (şube kapsamlı)
    final goalAsync = ref.watch(monthlyRevenueGoalProvider);
    return _DashboardContent(
      snapshot: snapshot,
      goal: goalAsync.asData?.value,
      goalLoaded: goalAsync.hasValue || goalAsync.hasError,
    );
  }
}

/* ========================================================================== */
/* Main Content                                                               */
/* ========================================================================== */

class _DashboardContent extends StatelessWidget {
  const _DashboardContent({required this.snapshot, required this.goal, required this.goalLoaded});
  final _DashboardSnapshot snapshot;

  /// Kayıtlı aylık hedef (EGP). null: hedef belirlenmemiş / geçersiz.
  final double? goal;
  final bool goalLoaded;

  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    final wide = MediaQuery.sizeOf(context).width > 1140;
    final targetRatio = revenueGoalRatio(s.monthlyRevenue, goal);
    final pendingTodayCount = s.todays.where((b) => b.isPending).length;

    final kpiItems = <_KpiSpec>[
      _KpiSpec(
        label: "Today's appointments",
        value: s.todays.length,
        delta: _pctDelta(s.todays.length, s.yesterdayBookings),
        icon: LucideIcons.calendarClock,
        accent: _redHi,
        footer: '$pendingTodayCount waiting for approval',
        spark: s.sparkAppt,
        delay: const Duration(milliseconds: 140),
      ),
      _KpiSpec(
        label: 'Active vehicles',
        value: s.activeJobs.length,
        delta: 0,
        icon: LucideIcons.car,
        accent: _violet,
        footer: '${s.readyVehicles.length} ready for pickup',
        spark: s.sparkActive,
        delay: const Duration(milliseconds: 210),
      ),
      _KpiSpec(
        label: 'Monthly revenue',
        value: s.monthlyRevenue,
        unit: 'EGP',
        compactValue: true,
        delta: _pctDelta(s.monthlyRevenue, s.lastMonthRevenue),
        icon: LucideIcons.banknote,
        accent: _up,
        footer: goal == null
            ? (goalLoaded ? 'No monthly goal set' : 'Loading goal…')
            : 'Target ${Fmt.compact(goal!)} · ${(targetRatio * 100).toStringAsFixed(1)}% reached',
        spark: s.sparkRevenue,
        delay: const Duration(milliseconds: 280),
      ),
      _KpiSpec(
        label: 'New customers',
        value: s.newCustomers,
        delta: _pctDelta(s.newCustomers, s.prevNewCustomers),
        icon: LucideIcons.userPlus,
        accent: _sky,
        footer: s.merchant == null ? '—' : 'From code ${s.merchant!.serviceCode}',
        spark: s.sparkCustomers,
        delay: const Duration(milliseconds: 350),
      ),
    ];

    final kpiMatrix = LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 520 ? 2 : 1;
        final itemW = (c.maxWidth - 14 * (cols - 1)) / cols;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            for (final spec in kpiItems)
              SizedBox(
                width: itemW,
                child: _KpiTile(spec: spec),
              ),
          ],
        );
      },
    );

    final primaryStage = _RevenueStageCard(
      series: s.revenueSeries,
      weeklyDeltaPct: s.weeklyRevenueDeltaPct,
      monthlyRevenue: s.monthlyRevenue,
      target: goal,
      goalLoaded: goalLoaded,
      targetRatio: targetRatio,
    );

    final floorAndMix = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _FloorStageCard(stages: s.stageCounts),
        const SizedBox(height: 16),
        _ServiceMixCard(entries: s.serviceMix),
      ],
    );

    final branchesAndToday = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _BranchComparisonCard(data: s.branchPerf, now: s.now),
        const SizedBox(height: 16),
        _TodayScheduleCard(todays: s.todays),
      ],
    );

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: _PageBackdrop()),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              _CommandHeader(
                now: s.now,
                merchant: s.merchant,
                activeCount: s.activeJobs.length,
              ),
              const SizedBox(height: 24),

              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 56, child: primaryStage),
                    const SizedBox(width: 16),
                    Expanded(flex: 44, child: kpiMatrix),
                  ],
                )
              else
                Column(
                  children: [
                    primaryStage,
                    const SizedBox(height: 16),
                    kpiMatrix,
                  ],
                ),

              const SizedBox(height: 16),

              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 45, child: floorAndMix),
                    const SizedBox(width: 16),
                    Expanded(flex: 55, child: branchesAndToday),
                  ],
                )
              else
                Column(
                  children: [
                    floorAndMix,
                    const SizedBox(height: 16),
                    branchesAndToday,
                  ],
                ),

              const SizedBox(height: 16),
              _ActivityStreamCard(items: s.activities),
              const SizedBox(height: 14),
            ],
          ),
        ),
      ],
    );
  }
}

/* ========================================================================== */
/* Static Backdrop                                                            */
/* ========================================================================== */

class _PageBackdrop extends StatelessWidget {
  const _PageBackdrop();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, c) {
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
                        colors: [
                          _wine.withValues(alpha: 0.0),
                          _wine.withValues(alpha: 0.22),
                          _wine.withValues(alpha: 0.82),
                          _wine,
                        ],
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
                        colors: [
                          _wine.withValues(alpha: 0.74),
                          _wine.withValues(alpha: 0.30),
                          _wine.withValues(alpha: 0.0),
                        ],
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
          },
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Glass & Motion Primitives                                                  */
/* ========================================================================== */

class _Glass extends StatefulWidget {
  const _Glass({
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.blur = 26,
    this.shadow = true,
    this.useBlur = true,
    this.delay = Duration.zero,
    this.dy = 16,
    this.onTap,
    this.active = false,
    this.enter = true,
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
  final bool enter;

  @override
  State<_Glass> createState() => _GlassState();
}

class _GlassState extends State<_Glass> with TickerProviderStateMixin {
  late final AnimationController _in;
  late final Animation<double> _enterAnim;
  late final AnimationController _hv;
  late final AnimationController _pr;
  late final AnimationController _ac;

  @override
  void initState() {
    super.initState();
    final total = 700 + widget.delay.inMilliseconds;
    _in = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: total),
    );
    _enterAnim = CurvedAnimation(
      parent: _in,
      curve: Interval(widget.delay.inMilliseconds / total, 1, curve: _ease),
    );
    _hv = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _pr = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 120),
    );
    _ac = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
      value: widget.active ? 1 : 0,
    );
    if (widget.enter) {
      _in.forward();
    } else {
      _in.value = 1;
    }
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
      animation: Listenable.merge([_enterAnim, _hv, _pr, _ac]),
      builder: (context, _) {
        final t = math.min(1.0, math.max(0.0, _enterAnim.value));
        final h = Curves.easeOut.transform(_hv.value);
        final p = _pr.value;
        final ac = _ease.transform(_ac.value);
        final r = BorderRadius.circular(widget.radius);

        Color top;
        Color bottom;
        final tint = widget.tint;
        if (tint != null) {
          top = tint.withValues(alpha: 0.30 + 0.05 * h);
          bottom = tint.withValues(alpha: 0.05);
        } else {
          top = Colors.white.withValues(alpha: 0.085 + 0.035 * h);
          bottom = Colors.white.withValues(alpha: 0.03 + 0.015 * h);
        }
        top = Color.lerp(top, _fillRedTop, ac)!;
        bottom = Color.lerp(bottom, _fillRedBot, ac)!;
        top = _fade(top, t);
        bottom = _fade(bottom, t);

        final sigma = math.max(0.001, widget.blur * t);

        Widget body = DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [top, bottom],
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: const Alignment(0, -0.1),
                colors: [
                  Colors.white.withValues(alpha: 0.05 * t),
                  Colors.white.withValues(alpha: 0),
                ],
              ),
            ),
            child: Padding(
              padding: widget.padding,
              child: Opacity(opacity: t, child: widget.child),
            ),
          ),
        );
        if (widget.useBlur) {
          body = BackdropFilter(
            filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: body,
          );
        }
        body = ClipRRect(borderRadius: r, child: body);
        body = CustomPaint(
          painter: _ShadowPainter(
            radius: widget.radius,
            alpha: widget.shadow ? 0.26 * t * (1 + 0.25 * h) : 0,
            color: Color.lerp(Colors.black, _red, ac * 0.55)!,
          ),
          foregroundPainter: _BevelPainter(
            radius: widget.radius,
            alpha: t,
            tint: tint,
            mix: ac,
            boost: h,
          ),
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
  const _ShadowPainter({
    required this.radius,
    required this.alpha,
    required this.color,
  });

  final double radius;
  final double alpha;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003) return;
    final rr = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final clip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(-90, -90, size.width + 180, size.height + 180))
      ..addRRect(rr);
    canvas.save();
    canvas.clipPath(clip);
    canvas.drawRRect(
      rr.shift(const Offset(0, 12)),
      Paint()
        ..color = color.withValues(alpha: math.min(1.0, math.max(0.0, alpha)))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShadowPainter o) =>
      o.radius != radius || o.alpha != alpha || o.color != color;
}

class _BevelPainter extends CustomPainter {
  const _BevelPainter({
    required this.radius,
    required this.alpha,
    this.tint,
    this.mix = 0,
    this.boost = 0,
  });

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
    base = Color.lerp(base, _redHi, math.min(1.0, math.max(0.0, mix)))!;
    final strong = (0.26 + 0.22 * mix + 0.08 * boost) * alpha;

    final outer = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(math.max(0, radius - 0.5)),
    );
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

    final inner = RRect.fromRectAndRadius(
      rect.deflate(1.7),
      Radius.circular(math.max(0, radius - 1.7)),
    );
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
      o.radius != radius ||
          o.alpha != alpha ||
          o.mix != mix ||
          o.boost != boost ||
          o.tint != tint;
}

class _FadeSlide extends StatefulWidget {
  const _FadeSlide({
    required this.child,
    this.delay = Duration.zero,
    this.dy = 16,
  });

  final Widget child;
  final Duration delay;
  final double dy;

  @override
  State<_FadeSlide> createState() => _FadeSlideState();
}

class _FadeSlideState extends State<_FadeSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 640),
  );
  late final Animation<double> _a =
  CurvedAnimation(parent: _c, curve: _ease);

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      builder: (context, child) => Opacity(
        opacity: _a.value,
        child: Transform.translate(
          offset: Offset(0, (1 - _a.value) * widget.dy),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

class _CountUp extends StatelessWidget {
  const _CountUp({
    required this.value,
    required this.format,
    required this.style,
  });

  final double value;
  final String Function(double) format;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: const Duration(milliseconds: 1050),
      curve: _ease,
      builder: (context, v, _) => Text(format(v), style: style),
    );
  }
}

class _PulseDot extends StatefulWidget {
  const _PulseDot({required this.color, this.size = 6});

  final Color color;
  final double size;

  @override
  State<_PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<_PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat();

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
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color.withValues(alpha: 0.35 * (1 - t)),
                ),
              ),
              Container(
                width: s,
                height: s,
                decoration:
                BoxDecoration(shape: BoxShape.circle, color: widget.color),
              ),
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

class _BreathingGlowState extends State<_BreathingGlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  )..repeat(reverse: true);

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
              gradient: RadialGradient(
                colors: [
                  widget.color.withValues(alpha: 0.13 + 0.10 * t),
                  Colors.transparent,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.color,
    this.pulse = false,
  });

  final String label;
  final Color color;
  final bool pulse;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(pulse ? 6 : 12, 3, 12, 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pulse) _PulseDot(color: color, size: 5),
          if (pulse) const SizedBox(width: 1),
          Text(label, style: _pj(11.5, c: color, w: FontWeight.w600)),
        ],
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

class _ShineTextState extends State<_ShineText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  )..repeat();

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
            colors: const [
              Color(0xFFC4153F),
              Color(0xFFFF4D78),
              Color(0xFFC4153F),
            ],
            stops: [
              math.max(0.0, t - 0.35),
              t,
              math.min(1.0, t + 0.35),
            ],
            tileMode: TileMode.clamp,
          ).createShader(r),
          child: Text(
            widget.text,
            style: widget.style.copyWith(color: Colors.white),
          ),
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
    this.height = 40,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool primary;
  final double height;

  @override
  State<_ActionPill> createState() => _ActionPillState();
}

class _ActionPillState extends State<_ActionPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _sh = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3400),
  );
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
          Icon(
            widget.icon,
            size: 15,
            color: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.86),
          ),
          const SizedBox(width: 8),
        ],
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _pj(
              12.5,
              c: Colors.white.withValues(alpha: primary || _hover ? 1 : 0.9),
              w: FontWeight.w600,
            ),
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
            padding: const EdgeInsets.symmetric(horizontal: 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(r),
              color: primary
                  ? null
                  : Colors.white.withValues(alpha: _hover ? 0.12 : 0.065),
              gradient: primary
                  ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _hover
                    ? const [Color(0xFFDD1A4D), Color(0xFF960F30)]
                    : const [Color(0xFFC4153F), Color(0xFF7E0D29)],
              )
                  : null,
              boxShadow: primary
                  ? [
                BoxShadow(
                  color: _red.withValues(alpha: _hover ? 0.45 : 0.30),
                  blurRadius: _hover ? 26 : 18,
                  offset: const Offset(0, 6),
                  spreadRadius: -4,
                ),
              ]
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
                            colors: [
                              Colors.white.withValues(alpha: 0.20),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (primary)
                    Positioned.fill(
                      child: LayoutBuilder(
                        builder: (context, c) {
                          return AnimatedBuilder(
                            animation: _sh,
                            builder: (context, _) {
                              final x = -90 +
                                  (c.maxWidth + 180) *
                                      Curves.easeInOut.transform(_sh.value);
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
                                          colors: [
                                            Colors.white.withValues(alpha: 0),
                                            Colors.white.withValues(alpha: 0.22),
                                            Colors.white.withValues(alpha: 0),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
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

class _RevealClipper extends CustomClipper<Rect> {
  _RevealClipper(this.t);
  final double t;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * t, size.height);

  @override
  bool shouldReclip(covariant _RevealClipper old) => old.t != t;
}

/* ========================================================================== */
/* Command Header                                                             */
/* ========================================================================== */

class _CommandHeader extends StatelessWidget {
  const _CommandHeader({
    required this.now,
    required this.merchant,
    required this.activeCount,
  });

  final DateTime now;
  final AppMerchant? merchant;
  final int activeCount;

  @override
  Widget build(BuildContext context) {
    final rawName = merchant?.ownerName ?? '';
    final firstName = rawName.trim().isEmpty ? 'Fahd' : rawName.trim().split(' ').first;
    final centerName =
    (merchant?.name.trim().isEmpty ?? true) ? 'Revline Center' : merchant!.name.trim();
    final code =
    (merchant?.serviceCode.trim().isEmpty ?? true) ? '—' : merchant!.serviceCode.trim();
    final planLower = (merchant?.plan ?? 'trial').trim().toLowerCase();
    final isTrial = planLower.isEmpty || planLower == 'trial';
    final trialEndMs = merchant == null
        ? 0
        : (merchant!.trialEndsAt < 100000000000
        ? merchant!.trialEndsAt * 1000
        : merchant!.trialEndsAt);
    final trialDays = trialEndMs > 0
        ? math.max(0, ((trialEndMs - now.millisecondsSinceEpoch) / 86400000).ceil())
        : 0;

    final titleStyle = _pj(
      34,
      c: const Color(0xFFF5F2F4),
      w: FontWeight.w700,
      ls: -1.1,
      h: 1.08,
    );

    return _FadeSlide(
      dy: 12,
      child: LayoutBuilder(
        builder: (context, c) {
          final compact = c.maxWidth < 760;

          final leftBlock = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
                  Text(
                    '${_greetingNow(now)}, $firstName'.toUpperCase(),
                    style: _pj(
                      10,
                      c: Colors.white.withValues(alpha: 0.62),
                      w: FontWeight.w700,
                      ls: 1.3,
                    ),
                  ),
                  Container(
                    width: 22,
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.16),
                  ),
                  Text(
                    Fmt.dateTime(now),
                    style: _mono(
                      10.5,
                      c: Colors.white.withValues(alpha: 0.48),
                      w: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  _ShineText(centerName, titleStyle),
                  _StatusPill(
                    label: isTrial ? 'Trial · ${trialDays}d' : 'Active',
                    color: isTrial ? _gold : _up,
                    pulse: !isTrial,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Code $code · $activeCount vehicles on the floor',
                style: _pj(
                  12,
                  c: Colors.white.withValues(alpha: 0.56),
                  w: FontWeight.w500,
                ),
              ),
            ],
          );

          final rightBlock = Column(
            crossAxisAlignment:
            compact ? CrossAxisAlignment.start : CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: compact ? WrapAlignment.start : WrapAlignment.end,
                children: [
                  _ActionPill(
                    label: 'New appointment',
                    icon: LucideIcons.plus,
                    primary: true,
                    onTap: () => context.go('/app/appointments'),
                  ),
                  _ActionPill(
                    label: 'Live board',
                    icon: LucideIcons.activity,
                    onTap: () => context.go('/app/live'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _PulseDot(color: _up, size: 4.5),
                  const SizedBox(width: 4),
                  Text(
                    'Updated just now',
                    style: _pj(
                      10.5,
                      c: Colors.white.withValues(alpha: 0.45),
                      w: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          );

          if (compact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                leftBlock,
                const SizedBox(height: 16),
                rightBlock,
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: leftBlock),
              const SizedBox(width: 20),
              rightBlock,
            ],
          );
        },
      ),
    );
  }
}

/* ========================================================================== */
/* Primary Stage: Revenue & 7-Day Telemetry                                   */
/* ========================================================================== */

class _RevenueStageCard extends StatefulWidget {
  const _RevenueStageCard({
    required this.series,
    required this.weeklyDeltaPct,
    required this.monthlyRevenue,
    required this.target,
    required this.goalLoaded,
    required this.targetRatio,
  });

  final List<_RevenuePoint> series;
  final double weeklyDeltaPct;
  final double monthlyRevenue;

  /// null: hedef belirlenmemiş
  final double? target;
  final bool goalLoaded;
  final double targetRatio;

  @override
  State<_RevenueStageCard> createState() => _RevenueStageCardState();
}

class _RevenueStageCardState extends State<_RevenueStageCard> {
  int? _touched;

  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    final isEmpty = series.every((p) => p.revenue == 0 && p.jobs == 0);

    final spots = [
      for (var i = 0; i < series.length; i++)
        FlSpot(i.toDouble(), series[i].revenue / 1000),
    ];
    final maxRaw = series
        .map((e) => e.revenue)
        .fold<double>(0, (a, b) => math.max(a, b));
    final maxY = (maxRaw / 1000) * 1.25 + 1;
    final maxJobs =
    series.map((e) => e.jobs).fold<int>(0, (a, b) => math.max(a, b));
    final jobsScale = maxJobs == 0 ? 0.0 : (maxY * 0.55) / maxJobs;
    final totalRevenue = series.fold<double>(0, (s, p) => s + p.revenue);

    return _Glass(
      radius: 26,
      tint: const Color(0xFF8A1030),
      delay: const Duration(milliseconds: 100),
      child: Stack(
        children: [
          PositionedDirectional(
            top: -85,
            end: -65,
            child: _BreathingGlow(color: _redHi, size: 300),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 20, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'REVENUE · 7 DAYS',
                          style: _pj(
                            10,
                            c: Colors.white.withValues(alpha: 0.56),
                            w: FontWeight.w700,
                            ls: 1.3,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _CountUp(
                              value: totalRevenue,
                              format: (v) => Fmt.compact(v),
                              style: _pj(
                                28,
                                c: Colors.white,
                                w: FontWeight.w700,
                                ls: -0.6,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                'EGP',
                                style: _mono(
                                  10.5,
                                  c: Colors.white.withValues(alpha: 0.52),
                                  w: FontWeight.w600,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 2),
                              child: DeltaChip(
                                value: widget.weeklyDeltaPct,
                                label: 'vs last wk',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 14,
                      runSpacing: 8,
                      children: const [
                        _LegendDot(color: _redHi, label: 'Revenue'),
                        _LegendDot(color: _violet, label: 'Jobs'),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            'Monthly goal',
                            style: _pj(
                              11,
                              c: Colors.white.withValues(alpha: 0.65),
                              w: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: Text(
                                widget.target == null
                                    ? (widget.goalLoaded
                                        ? '${Fmt.compact(widget.monthlyRevenue)} EGP this month · no goal set'
                                        : 'Loading goal…')
                                    : '${Fmt.compact(widget.monthlyRevenue)} / ${Fmt.compact(widget.target!)} EGP (${(widget.targetRatio * 100).toStringAsFixed(1)}%)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _mono(
                                  10,
                                  c: widget.target == null ? Colors.white.withValues(alpha: 0.5) : _redHi,
                                  w: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          _GoalButton(
                            hasGoal: widget.target != null,
                            enabled: widget.goalLoaded,
                            onTap: () => _openGoalEditor(context, current: widget.target, monthlyRevenue: widget.monthlyRevenue),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey(widget.targetRatio.toStringAsFixed(3)),
                          tween: Tween<double>(begin: 0, end: widget.targetRatio),
                          duration: const Duration(milliseconds: 1200),
                          curve: _ease,
                          builder: (context, t, _) => LinearProgressIndicator(
                            value: math.min(1.0, math.max(0.0, t)),
                            minHeight: 6,
                            backgroundColor: Colors.white.withValues(alpha: 0.08),
                            valueColor: const AlwaysStoppedAnimation(_redHi),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                if (isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 42),
                    child: EmptyState(
                      title: 'No completed jobs yet',
                      message:
                      'Revenue appears here as soon as a job is closed.',
                      compact: true,
                    ),
                  )
                else
                  SizedBox(
                    height: 210,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 1350),
                      curve: _ease,
                      builder: (context, reveal, child) => ClipRect(
                        clipper: _RevealClipper(reveal),
                        child: child,
                      ),
                      child: LineChart(
                        LineChartData(
                          minY: 0,
                          maxY: maxY,
                          clipData: const FlClipData(
                            top: true,
                            bottom: true,
                            left: true,
                            right: true,
                          ),
                          gridData: FlGridData(
                            show: true,
                            drawVerticalLine: false,
                            horizontalInterval: maxY / 4,
                            getDrawingHorizontalLine: (_) => FlLine(
                              color: Colors.white.withValues(alpha: 0.07),
                              strokeWidth: 1,
                            ),
                          ),
                          borderData: FlBorderData(show: false),
                          titlesData: FlTitlesData(
                            topTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false),
                            ),
                            rightTitles: const AxisTitles(
                              sideTitles: SideTitles(showTitles: false),
                            ),
                            leftTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 42,
                                interval: maxY / 4,
                                getTitlesWidget: (v, _) => Text(
                                  Fmt.compact(v * 1000),
                                  style: _mono(
                                    9.5,
                                    c: Colors.white.withValues(alpha: 0.45),
                                  ),
                                ),
                              ),
                            ),
                            bottomTitles: AxisTitles(
                              sideTitles: SideTitles(
                                showTitles: true,
                                reservedSize: 28,
                                interval: 1,
                                getTitlesWidget: (v, _) {
                                  final i = v.round();
                                  if (i < 0 || i >= series.length) {
                                    return const SizedBox.shrink();
                                  }
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Text(
                                      series[i].label.toUpperCase(),
                                      style: _mono(
                                        9.5,
                                        c: i == _touched
                                            ? _redHi
                                            : Colors.white.withValues(alpha: 0.5),
                                        w: i == _touched
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                          lineTouchData: LineTouchData(
                            enabled: true,
                            touchCallback: (_, response) {
                              setState(
                                    () => _touched =
                                    response?.lineBarSpots?.first.spotIndex,
                              );
                            },
                            getTouchedSpotIndicator: (_, indexes) => [
                              for (final _ in indexes)
                                TouchedSpotIndicatorData(
                                  FlLine(
                                    color: _redHi.withValues(alpha: 0.45),
                                    strokeWidth: 1.5,
                                    dashArray: [4, 4],
                                  ),
                                  FlDotData(
                                    getDotPainter: (_, __, ___, ____) =>
                                        FlDotCirclePainter(
                                          radius: 4.5,
                                          color: _redHi,
                                          strokeWidth: 2,
                                          strokeColor: _wine,
                                        ),
                                  ),
                                ),
                            ],
                            touchTooltipData: LineTouchTooltipData(
                              getTooltipColor: (_) => const Color(0xFF2B0A15),
                              getTooltipItems: (spots) => [
                                for (final s in spots)
                                  LineTooltipItem(
                                    Fmt.egp(s.y * 1000),
                                    _mono(
                                      11,
                                      c: Colors.white,
                                      w: FontWeight.w700,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          lineBarsData: [
                            LineChartBarData(
                              spots: spots,
                              isCurved: true,
                              curveSmoothness: 0.35,
                              gradient: const LinearGradient(
                                colors: [_red, _redHi],
                              ),
                              barWidth: 2.5,
                              dotData: const FlDotData(show: false),
                              belowBarData: BarAreaData(
                                show: true,
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    _redHi.withValues(alpha: 0.28),
                                    _red.withValues(alpha: 0.0),
                                  ],
                                ),
                              ),
                            ),
                            LineChartBarData(
                              spots: [
                                for (var i = 0; i < series.length; i++)
                                  FlSpot(
                                    i.toDouble(),
                                    series[i].jobs * jobsScale,
                                  ),
                              ],
                              isCurved: true,
                              curveSmoothness: 0.35,
                              color: _violet.withValues(alpha: 0.72),
                              barWidth: 1.6,
                              dashArray: [5, 5],
                              dotData: const FlDotData(show: false),
                            ),
                          ],
                        ),
                      ),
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

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Text(
          label,
          style: _pj(
            10.5,
            c: Colors.white.withValues(alpha: 0.72),
            w: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

/* ========================================================================== */
/* KPI Telemetry Tiles                                                        */
/* ========================================================================== */

class _KpiSpec {
  const _KpiSpec({
    required this.label,
    required this.value,
    required this.delta,
    required this.icon,
    required this.accent,
    required this.spark,
    required this.delay,
    this.unit,
    this.compactValue = false,
    this.footer,
  });

  final String label;
  final num value;
  final double delta;
  final IconData icon;
  final Color accent;
  final List<double> spark;
  final Duration delay;
  final String? unit;
  final bool compactValue;
  final String? footer;
}

class _KpiTile extends StatefulWidget {
  const _KpiTile({required this.spec});
  final _KpiSpec spec;

  @override
  State<_KpiTile> createState() => _KpiTileState();
}

class _KpiTileState extends State<_KpiTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.spec;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: _Glass(
        radius: 22,
        delay: s.delay,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Stack(
          children: [
            PositionedDirectional(
              top: -40,
              end: -35,
              child: _BreathingGlow(color: s.accent, size: 130),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: s.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: s.accent.withValues(alpha: 0.24),
                        ),
                      ),
                      child: Icon(s.icon, size: 15, color: s.accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        s.label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _pj(
                          9.5,
                          c: Colors.white.withValues(alpha: 0.56),
                          w: FontWeight.w700,
                          ls: 1.1,
                        ),
                      ),
                    ),
                    DeltaChip(value: s.delta),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Flexible(
                      child: _CountUp(
                        value: s.value.toDouble(),
                        format: (v) => s.compactValue
                            ? Fmt.compact(v)
                            : Fmt.number(v.round()),
                        style: _pj(
                          28,
                          c: Colors.white,
                          w: FontWeight.w700,
                          ls: -0.6,
                        ),
                      ),
                    ),
                    if (s.unit != null) ...[
                      const SizedBox(width: 6),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Text(
                          s.unit!,
                          style: _mono(
                            10,
                            c: Colors.white.withValues(alpha: 0.52),
                            w: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 30,
                  child: s.spark.isEmpty
                      ? const SizedBox.shrink()
                      : CustomPaint(
                    painter: _SparkPainter(s.spark, s.accent, _hover),
                    size: Size.infinite,
                  ),
                ),
                if (s.footer != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    s.footer!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _pj(
                      10,
                      c: Colors.white.withValues(alpha: 0.48),
                      w: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color, this.hover);
  final List<double> values;
  final Color color;
  final bool hover;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final maxV = values.reduce(math.max);
    final minV = values.reduce(math.min);
    final range = (maxV - minV) == 0 ? 1.0 : (maxV - minV);

    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * (i / (values.length - 1));
      final y = size.height -
          ((values[i] - minV) / range) * (size.height - 4) -
          2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: hover ? 0.28 : 0.16),
            color.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: hover ? 0.98 : 0.76),
    );

    final lastY = size.height -
        ((values.last - minV) / range) * (size.height - 4) -
        2;
    canvas.drawCircle(
      Offset(size.width - 1.5, lastY),
      2.6,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.hover != hover || old.values != values || old.color != color;
}

/* ========================================================================== */
/* On The Floor & Service Mix                                                 */
/* ========================================================================== */

class _FloorStageCard extends StatelessWidget {
  const _FloorStageCard({required this.stages});
  final List<_StageRowData> stages;

  static const _stageColors = [
    _sky,
    _violet,
    _redHi,
    _up,
    Color(0xFFBDBAC4),
  ];

  @override
  Widget build(BuildContext context) {
    final total = stages.fold<int>(0, (s, e) => s + e.count);

    return _Glass(
      radius: 24,
      delay: const Duration(milliseconds: 220),
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.layers, size: 17, color: _redHi),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'ON THE FLOOR',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _pj(
                    10.5,
                    c: Colors.white.withValues(alpha: 0.62),
                    w: FontWeight.w700,
                    ls: 1.2,
                  ),
                ),
              ),
              Text(
                '$total vehicles',
                style: _mono(
                  10.5,
                  c: Colors.white.withValues(alpha: 0.68),
                  w: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < stages.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 11),
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: _stageColors[i % _stageColors.length],
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      stages[i].label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _pj(
                        12,
                        c: Colors.white.withValues(alpha: 0.78),
                        w: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    '${stages[i].count}',
                    style: _mono(12, c: Colors.white, w: FontWeight.w700),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'cars',
                    style: _pj(
                      10,
                      c: Colors.white.withValues(alpha: 0.44),
                      w: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: total == 0
                ? Container(
              height: 6,
              color: Colors.white.withValues(alpha: 0.08),
            )
                : SizedBox(
              height: 6,
              child: Row(
                children: [
                  for (var i = 0; i < stages.length; i++)
                    if (stages[i].count > 0)
                      Expanded(
                        flex: stages[i].count,
                        child: Container(
                          color: _stageColors[i % _stageColors.length]
                              .withValues(alpha: 0.9),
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

class _ServiceMixCard extends StatefulWidget {
  const _ServiceMixCard({required this.entries});
  final List<_ServiceSlice> entries;

  @override
  State<_ServiceMixCard> createState() => _ServiceMixCardState();
}

class _ServiceMixCardState extends State<_ServiceMixCard> {
  int _touched = -1;

  static const _palette = [
    _redHi,
    _violet,
    _up,
    _sky,
    _gold,
    Color(0xFFB37A8A),
  ];

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final total = entries.fold<double>(0, (a, e) => a + e.count);
    final jobCount = total.round();

    Widget buildLegend() {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < entries.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: MouseRegion(
                onEnter: (_) => setState(() => _touched = i),
                onExit: (_) => setState(() => _touched = -1),
                child: Row(
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: _palette[i % _palette.length],
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        entries[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _pj(
                          11,
                          c: _touched == i
                              ? Colors.white
                              : Colors.white.withValues(alpha: 0.64),
                          w: _touched == i ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      total == 0
                          ? '0%'
                          : '${((entries[i].count / total) * 100).round()}%',
                      style: _mono(
                        10.5,
                        c: Colors.white.withValues(alpha: 0.76),
                        w: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    return _Glass(
      radius: 24,
      delay: const Duration(milliseconds: 300),
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.pieChart, size: 17, color: _redHi),
              const SizedBox(width: 9),
              Text(
                'SERVICE MIX',
                style: _pj(
                  10.5,
                  c: Colors.white.withValues(alpha: 0.62),
                  w: FontWeight.w700,
                  ls: 1.2,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '$jobCount jobs this month',
            style: _pj(22, c: Colors.white, w: FontWeight.w700, ls: -0.4),
          ),
          const SizedBox(height: 18),
          if (entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: EmptyState(
                title: 'No services yet',
                message: 'Distribution appears after the first booking.',
                compact: true,
              ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 290;
                final chart = SizedBox(
                  width: 136,
                  height: 136,
                  child: PieChart(
                    PieChartData(
                      sectionsSpace: 3,
                      centerSpaceRadius: 35,
                      startDegreeOffset: -90,
                      pieTouchData: PieTouchData(
                        enabled: true,
                        touchCallback: (_, response) {
                          setState(
                                () => _touched =
                                response?.touchedSection?.touchedSectionIndex ??
                                    -1,
                          );
                        },
                      ),
                      sections: [
                        for (var i = 0; i < entries.length; i++)
                          PieChartSectionData(
                            value: entries[i].count,
                            color: _palette[i % _palette.length],
                            radius: _touched == i ? 24 : 17,
                            showTitle: false,
                          ),
                      ],
                    ),
                  ),
                );

                if (isNarrow) {
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      chart,
                      const SizedBox(height: 18),
                      buildLegend(),
                    ],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    chart,
                    const SizedBox(width: 20),
                    Expanded(child: buildLegend()),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Branch Comparison & Today's Bookings                                       */
/* ========================================================================== */

class _BranchComparisonCard extends ConsumerWidget {
  const _BranchComparisonCard({required this.data, required this.now});
  final List<_BranchPerf> data;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedBranchId = ref.watch(activeBranchIdProvider);
    final maxVal =
    data.isEmpty ? 0.0 : data.map((e) => e.revenue).reduce(math.max);

    return _Glass(
      radius: 24,
      delay: const Duration(milliseconds: 260),
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.gitBranch, size: 17, color: _redHi),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'BRANCH COMPARISON',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _pj(
                    10.5,
                    c: Colors.white.withValues(alpha: 0.62),
                    w: FontWeight.w700,
                    ls: 1.2,
                  ),
                ),
              ),
              Text(
                Fmt.monthShort(now),
                style: _mono(
                  10.5,
                  c: Colors.white.withValues(alpha: 0.65),
                  w: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (data.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: EmptyState(
                title: 'No branch revenue yet',
                message: 'Revenue appears when a booking is completed.',
                compact: true,
              ),
            )
          else
            for (var i = 0; i < data.length; i++) ...[
              Builder(
                builder: (context) {
                  final item = data[i];
                  final isSelected = selectedBranchId == item.id;
                  final ratio = maxVal == 0
                      ? 0.0
                      : (item.revenue / maxVal).clamp(0.0, 1.0);

                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => ref
                        .read(activeBranchIdProvider.notifier)
                        .state = isSelected ? null : item.id,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 240),
                      curve: _ease,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        color: isSelected
                            ? _red.withValues(alpha: 0.16)
                            : Colors.white.withValues(alpha: 0.025),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _pj(
                                    12,
                                    c: isSelected
                                        ? Colors.white
                                        : Colors.white.withValues(alpha: 0.78),
                                    w: isSelected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                Fmt.egp(item.revenue, symbol: false),
                                style: _mono(
                                  10.5,
                                  c: i == 0 || isSelected
                                      ? _redHi
                                      : Colors.white.withValues(alpha: 0.7),
                                  w: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: TweenAnimationBuilder<double>(
                              key: ValueKey('${item.id}_${item.revenue}'),
                              tween: Tween<double>(begin: 0, end: ratio),
                              duration: const Duration(milliseconds: 1100),
                              curve: Motion.out,
                              builder: (context, t, _) => LinearProgressIndicator(
                                value: math.min(1.0, math.max(0.0, t)),
                                minHeight: 6,
                                backgroundColor:
                                Colors.white.withValues(alpha: 0.08),
                                valueColor: AlwaysStoppedAnimation(
                                  i == 0 || isSelected
                                      ? _redHi
                                      : _red.withValues(alpha: 0.45),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              if (i != data.length - 1) const SizedBox(height: 8),
            ],
        ],
      ),
    );
  }
}

class _TodayScheduleCard extends StatelessWidget {
  const _TodayScheduleCard({required this.todays});
  final List<AppAppointment> todays;

  StatusTone _toneForStatus(String st) => switch (st) {
    'confirmed' => StatusTone.positive,
    'completed' => StatusTone.info,
    'cancelled' => StatusTone.danger,
    _ => StatusTone.warning,
  };

  String _labelForStatus(String st) => switch (st) {
    'confirmed' => 'Confirmed',
    'completed' => 'Done',
    'cancelled' => 'Cancelled',
    _ => 'Pending',
  };

  @override
  Widget build(BuildContext context) {
    final items = todays.take(6).toList();

    return _Glass(
      radius: 24,
      delay: const Duration(milliseconds: 340),
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.calendarCheck2, size: 17, color: _redHi),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'TODAY',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _pj(
                    10.5,
                    c: Colors.white.withValues(alpha: 0.62),
                    w: FontWeight.w700,
                    ls: 1.2,
                  ),
                ),
              ),
              Text(
                '${todays.length} bookings',
                style: _mono(
                  10.5,
                  c: Colors.white.withValues(alpha: 0.68),
                  w: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: EmptyState(
                title: 'No bookings today',
                message: 'The floor is quiet — a good day for training.',
                compact: true,
              ),
            )
          else
            for (var i = 0; i < items.length; i++) ...[
              Row(
                children: [
                  SizedBox(
                    width: 54,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          Fmt.time(items[i].start),
                          style: _mono(11.5, c: Colors.white, w: FontWeight.w700),
                        ),
                        Text(
                          '${items[i].durationMinutes}m',
                          style: _pj(
                            9.5,
                            c: Colors.white.withValues(alpha: 0.45),
                            w: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          items[i].customerName.isEmpty
                              ? 'Customer'
                              : items[i].customerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _pj(
                            12.5,
                            c: Colors.white,
                            w: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          items[i].service,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _pj(
                            10.5,
                            c: Colors.white.withValues(alpha: 0.5),
                            w: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  GlowBadge(
                    label: _labelForStatus(items[i].status),
                    tone: _toneForStatus(items[i].status),
                    dense: true,
                  ),
                ],
              ),
              if (i != items.length - 1)
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(vertical: 11),
                  color: Colors.white.withValues(alpha: 0.06),
                ),
            ],
          const SizedBox(height: 16),
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => context.go('/app/appointments'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Open schedule',
                    style: _pj(12, c: _redHi, w: FontWeight.w700),
                  ),
                  const SizedBox(width: 6),
                  const Icon(LucideIcons.arrowRight, size: 13, color: _redHi),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Live Activity Stream                                                       */
/* ========================================================================== */

class _ActivityStreamCard extends StatelessWidget {
  const _ActivityStreamCard({required this.items});
  final List<_ActivityEntry> items;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 24,
      delay: const Duration(milliseconds: 380),
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.activity, size: 17, color: _redHi),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'ACTIVITY',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _pj(
                    10.5,
                    c: Colors.white.withValues(alpha: 0.62),
                    w: FontWeight.w700,
                    ls: 1.2,
                  ),
                ),
              ),
              const _PulseDot(color: _up, size: 5.5),
              const SizedBox(width: 4),
              Text(
                'live',
                style: _mono(10, c: _up, w: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: EmptyState(
                title: 'No activity yet',
                message: 'Booking events will appear here.',
                compact: true,
              ),
            )
          else
            LayoutBuilder(
              builder: (context, c) {
                final useGrid = c.maxWidth >= 820 && items.length >= 4;
                if (!useGrid) {
                  return Column(
                    children: [
                      for (var i = 0; i < items.length; i++)
                        _ActivityRow(
                          item: items[i],
                          isLast: i == items.length - 1,
                        ),
                    ],
                  );
                }

                final colW = (c.maxWidth - 16) / 2;
                return Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    for (var i = 0; i < items.length; i++)
                      SizedBox(
                        width: colW,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.035),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: _ActivityRow(
                            item: items[i],
                            isLast: true,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.item, required this.isLast});
  final _ActivityEntry item;
  final bool isLast;

  Color _toneColor(String key) => switch (key) {
    'jade' => _up,
    'aurum' => _gold,
    'plasma' => _violet,
    'cyan' => _sky,
    'crimson' => _down,
    _ => Colors.white.withValues(alpha: 0.55),
  };

  @override
  Widget build(BuildContext context) {
    final tone = _toneColor(item.tone);
    return Stack(
      children: [
        if (!isLast)
          PositionedDirectional(
            start: 3.5,
            top: 14,
            bottom: 0,
            child: Container(
              width: 1,
              color: Colors.white.withValues(alpha: 0.08),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: tone,
                boxShadow: [
                  BoxShadow(
                    color: tone.withValues(alpha: 0.55),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: isLast ? 0 : 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _pj(
                              12,
                              c: Colors.white,
                              w: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          Fmt.ago(item.at),
                          style: _mono(
                            9.5,
                            c: Colors.white.withValues(alpha: 0.44),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _pj(
                        11,
                        c: Colors.white.withValues(alpha: 0.52),
                        w: FontWeight.w400,
                        h: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/* ========================================================================== */
/* Skeleton & Error States                                                    */
/* ========================================================================== */

class _DashboardSkeleton extends StatelessWidget {
  const _DashboardSkeleton();

  @override
  Widget build(BuildContext context) {
    Widget bar({double h = 12, double w = double.infinity}) => Container(
      height: h,
      width: w,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
    );

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: _PageBackdrop()),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              bar(w: 190, h: 12),
              const SizedBox(height: 14),
              bar(w: 290, h: 34),
              const SizedBox(height: 10),
              bar(w: 360, h: 12),
              const SizedBox(height: 26),
              _Glass(
                radius: 26,
                padding: const EdgeInsets.all(22),
                child: bar(h: 240),
              ),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, c) {
                  final cols = c.maxWidth >= 520 ? 2 : 1;
                  final itemW = (c.maxWidth - 14 * (cols - 1)) / cols;
                  return Wrap(
                    spacing: 14,
                    runSpacing: 14,
                    children: List.generate(
                      4,
                          (_) => SizedBox(
                        width: itemW,
                        child: _Glass(
                          radius: 22,
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              bar(w: 120, h: 12),
                              const SizedBox(height: 18),
                              bar(w: 95, h: 26),
                              const SizedBox(height: 16),
                              bar(h: 24),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DashboardError extends StatelessWidget {
  const _DashboardError({required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: _PageBackdrop()),
        PageBody(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: _Glass(
                radius: 26,
                tint: const Color(0xFF3A0F1E),
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _down.withValues(alpha: 0.16),
                      ),
                      child: const Icon(
                        LucideIcons.alertCircle,
                        color: _down,
                        size: 22,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Could not load dashboard',
                      style: _pj(18, c: Colors.white, w: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '$error',
                      textAlign: TextAlign.center,
                      style: _pj(
                        12,
                        c: Colors.white.withValues(alpha: 0.6),
                        h: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/* ========================================================================== */
/* Monthly revenue goal editor                                                */
/* ========================================================================== */

/// Ciro kartındaki "Set monthly goal" / "Edit goal" düğmesi.
class _GoalButton extends StatefulWidget {
  const _GoalButton({required this.hasGoal, required this.enabled, required this.onTap});

  final bool hasGoal;
  final bool enabled;
  final VoidCallback onTap;

  @override
  State<_GoalButton> createState() => _GoalButtonState();
}

class _GoalButtonState extends State<_GoalButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final on = widget.enabled;
    final strong = !widget.hasGoal; // hedef yokken dikkat çeksin
    return MouseRegion(
      cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: on ? widget.onTap : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: _ease,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: strong
                ? LinearGradient(colors: [_red.withValues(alpha: _hover ? 0.55 : 0.40), _redHi.withValues(alpha: _hover ? 0.35 : 0.22)])
                : null,
            color: strong ? null : Colors.white.withValues(alpha: _hover ? 0.12 : 0.06),
            border: Border.all(color: (strong ? _redHi : Colors.white).withValues(alpha: _hover ? 0.55 : 0.22)),
            boxShadow: strong && _hover ? [BoxShadow(color: _red.withValues(alpha: 0.35), blurRadius: 14)] : null,
          ),
          child: Opacity(
            opacity: on ? 1 : 0.45,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.hasGoal ? LucideIcons.pencil : LucideIcons.target, size: 11.5, color: Colors.white),
                const SizedBox(width: 5),
                Text(
                  widget.hasGoal ? 'Edit goal' : 'Set monthly goal',
                  style: _pj(10.5, c: Colors.white, w: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> _openGoalEditor(BuildContext context, {required double? current, required double monthlyRevenue}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (ctx, a1, a2) => _RevenueGoalDialog(current: current, monthlyRevenue: monthlyRevenue),
    transitionBuilder: (ctx, a, _, child) {
      final c = CurvedAnimation(parent: a, curve: _ease);
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8 * c.value, sigmaY: 8 * c.value),
        child: FadeTransition(
          opacity: c,
          child: ScaleTransition(scale: Tween<double>(begin: 0.96, end: 1).animate(c), child: child),
        ),
      );
    },
  );
}

class _RevenueGoalDialog extends ConsumerStatefulWidget {
  const _RevenueGoalDialog({required this.current, required this.monthlyRevenue});

  final double? current;
  final double monthlyRevenue;

  @override
  ConsumerState<_RevenueGoalDialog> createState() => _RevenueGoalDialogState();
}

class _RevenueGoalDialogState extends ConsumerState<_RevenueGoalDialog> {
  late double _max;
  late double _step;
  late double _value;
  final _amount = TextEditingController();
  final _focus = FocusNode();
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _max = revenueGoalSliderMax(widget.current, widget.monthlyRevenue);
    _step = revenueGoalStep(_max);
    // Hedef yoksa bu ayın cirosunun bir adım üstünden başla (en az bir adım)
    final start = widget.current ?? math.max(_step, ((widget.monthlyRevenue * 1.2) / _step).ceil() * _step);
    _value = start.clamp(_step, _max).toDouble();
    if (widget.current != null) _value = widget.current!;
    _amount.text = _value.round().toString();
    _focus.addListener(() {
      if (!_focus.hasFocus) _syncFromText(commit: true);
    });
  }

  @override
  void dispose() {
    _amount.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Elle yazılan tutar kaydırıcı aralığını aşarsa aralık genişler (en çok kRevenueGoalMax).
  void _syncFromText({bool commit = false}) {
    final v = sanitizeRevenueGoal(_amount.text);
    setState(() {
      if (v == null) {
        _error = _amount.text.trim().isEmpty ? 'Enter an amount.' : 'Enter an amount greater than zero.';
        return;
      }
      _error = null;
      _value = v;
      if (v > _max) {
        _max = revenueGoalSliderMax(v, widget.monthlyRevenue);
        _step = revenueGoalStep(_max);
      }
      if (commit) _amount.text = v.round().toString();
    });
  }

  void _setValue(double v) {
    final clamped = v.clamp(_step, _max).toDouble();
    setState(() {
      _value = (clamped / _step).round() * _step;
      if (_value < _step) _value = _step;
      _error = null;
      _amount.text = _value.round().toString();
      _amount.selection = TextSelection.collapsed(offset: _amount.text.length);
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final v = sanitizeRevenueGoal(_amount.text);
    if (v == null) {
      setState(() => _error = 'Enter an amount greater than zero.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref.read(dashboardGoalActionsProvider).saveMonthlyRevenueGoal(v);
      if (!mounted) return;
      final host = Navigator.of(context);
      Toast.show(context, title: 'Monthly goal saved', message: 'Target set to ${Fmt.egp(saved)}.', tone: StatusTone.positive, icon: LucideIcons.target);
      host.pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save: ${e.toString().replaceFirst('Bad state: ', '')}';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final revenue = widget.monthlyRevenue;
    final ratio = revenueGoalRatio(revenue, _error == null ? _value : null);
    final remaining = math.max(0.0, _value - revenue);
    final branchScoped = ref.watch(activeBranchIdProvider) != null;

    return Center(
      child: Material(
        type: MaterialType.transparency,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [const Color(0xFF8A1030).withValues(alpha: 0.42), const Color(0xF0120A0E)],
                    ),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                    boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.25), blurRadius: 40, offset: const Offset(0, 16))],
                  ),
                  padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: _redHi.withValues(alpha: 0.18)),
                            child: const Icon(LucideIcons.target, size: 16, color: _redHi),
                          ),
                          const SizedBox(width: 11),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Set monthly goal', style: _pj(15, c: Colors.white, w: FontWeight.w700)),
                                const SizedBox(height: 2),
                                Text(
                                  branchScoped ? 'Revenue target for the selected branch' : 'Revenue target for the main branch',
                                  style: _pj(10.5, c: Colors.white.withValues(alpha: 0.55)),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: _saving ? null : () => Navigator.of(context).pop(),
                            icon: Icon(LucideIcons.x, size: 16, color: Colors.white.withValues(alpha: 0.6)),
                            tooltip: tr('Close'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      // Düzenlenebilir tutar
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: (_error != null ? _down : _redHi).withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _amount,
                                focusNode: _focus,
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                                cursorColor: _redHi,
                                style: _pj(26, c: Colors.white, w: FontWeight.w700, ls: -0.6),
                                decoration: const InputDecoration(isDense: true, border: InputBorder.none),
                                onChanged: (_) => _syncFromText(),
                                onSubmitted: (_) => _save(),
                              ),
                            ),
                            Text('EGP', style: _mono(12, c: Colors.white.withValues(alpha: 0.55), w: FontWeight.w600)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: Text(
                          _error ?? Fmt.egp(_value),
                          style: _pj(10.5, c: _error != null ? _down : Colors.white.withValues(alpha: 0.45)),
                        ),
                      ),
                      const SizedBox(height: 14),
                      // Kaydırıcı: sol / sağ göstergeler (adım azalt / artır) ve aralık uçları
                      Row(
                        children: [
                          _StepArrow(
                            icon: LucideIcons.chevronLeft,
                            tooltip: '- ${Fmt.compact(_step)}',
                            onTap: _saving || _value <= _step ? null : () => _setValue(_value - _step),
                          ),
                          Expanded(
                            child: SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                trackHeight: 5,
                                activeTrackColor: _redHi,
                                inactiveTrackColor: Colors.white.withValues(alpha: 0.10),
                                thumbColor: Colors.white,
                                overlayColor: _redHi.withValues(alpha: 0.18),
                                valueIndicatorColor: const Color(0xFF2A0C16),
                                valueIndicatorTextStyle: _mono(11, c: Colors.white, w: FontWeight.w600),
                                showValueIndicator: ShowValueIndicator.onDrag,
                              ),
                              child: Slider(
                                min: 0,
                                max: _max,
                                value: _value.clamp(0, _max).toDouble(),
                                label: Fmt.compact(_value),
                                onChanged: _saving ? null : _setValue,
                              ),
                            ),
                          ),
                          _StepArrow(
                            icon: LucideIcons.chevronRight,
                            tooltip: '+ ${Fmt.compact(_step)}',
                            onTap: _saving || _value >= kRevenueGoalMax ? null : () {
                              if (_value + _step > _max) {
                                setState(() {
                                  _max = revenueGoalSliderMax(_value + _step, widget.monthlyRevenue);
                                  _step = revenueGoalStep(_max);
                                });
                              }
                              _setValue(_value + _step);
                            },
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 36),
                        child: Row(
                          children: [
                            Text('0', style: _mono(9.5, c: Colors.white.withValues(alpha: 0.42))),
                            const Spacer(),
                            Text('${Fmt.compact(_max)} EGP', style: _mono(9.5, c: Colors.white.withValues(alpha: 0.42))),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Bu ayın gerçek cirosu ile önizleme
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text('This month so far', style: _pj(10.5, c: Colors.white.withValues(alpha: 0.6), w: FontWeight.w600)),
                                const Spacer(),
                                Text(
                                  '${Fmt.compact(revenue)} EGP · ${(ratio * 100).toStringAsFixed(1)}%',
                                  style: _mono(10, c: _redHi, w: FontWeight.w600),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: ratio,
                                minHeight: 5,
                                backgroundColor: Colors.white.withValues(alpha: 0.08),
                                valueColor: const AlwaysStoppedAnimation(_redHi),
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              _error != null
                                  ? '—'
                                  : (remaining <= 0 ? 'Goal already reached this month' : '${Fmt.egp(remaining)} left to reach the goal'),
                              style: _pj(10, c: Colors.white.withValues(alpha: 0.5)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: _saving ? null : () => Navigator.of(context).pop(),
                            child: Text('Cancel', style: _pj(12, c: Colors.white.withValues(alpha: 0.7), w: FontWeight.w600)),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: _red,
                              disabledBackgroundColor: _red.withValues(alpha: 0.35),
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: _saving || _error != null ? null : _save,
                            icon: _saving
                                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : const Icon(LucideIcons.check, size: 14, color: Colors.white),
                            label: Text(_saving ? 'Saving…' : 'Save goal', style: _pj(12, c: Colors.white, w: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ],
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

class _StepArrow extends StatelessWidget {
  const _StepArrow({required this.icon, required this.tooltip, required this.onTap});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: Colors.white.withValues(alpha: on ? 0.07 : 0.03),
            border: Border.all(color: Colors.white.withValues(alpha: on ? 0.12 : 0.05)),
          ),
          child: Icon(icon, size: 15, color: Colors.white.withValues(alpha: on ? 0.9 : 0.3)),
        ),
      ),
    );
  }
}
