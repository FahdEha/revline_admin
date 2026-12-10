// lib/features/customers/customers_page.dart

import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/file_download.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/admin_calcs.dart' show phoneMatchKey;
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../providers/access_guard.dart';
import '../../providers/finance_providers.dart' show accessScopeProvider;
import '../../data/models/finance_models.dart' show Perms;
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/premium_button.dart';
import '../../shared/widgets/premium_card.dart';
import '../../shared/widgets/rv_kit.dart' show RvBtn, RvC, RvDialogShell, RvField, RvLabel, RvMiniNote, RvSheetHeader, rvConfirm, showRvSheet;
import '../../shared/widgets/toast.dart';
import '../../core/i18n/i18n.dart';

class CustomersPage extends ConsumerStatefulWidget {
  const CustomersPage({super.key});

  @override
  ConsumerState<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends ConsumerState<CustomersPage> {
  bool _grid = true;
  bool _archived = false;
  String _query = '';
  String _tier = 'All';
  bool _exportHovered = false;
  bool _addHovered = false;
  bool _viewGridHovered = false;
  bool _viewListHovered = false;

  static const String _bgAssetPath = 'assets/images/admin_bg.png';

  @override
  Widget build(BuildContext context) {
    final customersAsync = ref.watch(customersProvider);
    final allCustomers = customersAsync.asData?.value ?? [];
    final archived = (ref.watch(allCustomersProvider).asData?.value ?? const <AppCustomer>[]).where((c) => c.archived).toList();

    final filtered = (_archived ? archived : allCustomers).where((c) {
      final q = _query.trim().toLowerCase();
      final matches = q.isEmpty ||
          c.name.toLowerCase().contains(q) ||
          c.phone.toLowerCase().contains(q) ||
          c.email.toLowerCase().contains(q);
      return matches && (_tier == 'All' || c.tier.toLowerCase() == _tier.toLowerCase());
    }).toList();

    final totalSpend = allCustomers.fold<double>(0.0, (a, c) => a + c.totalSpend);
    final avgSpend = allCustomers.isEmpty ? 0.0 : totalSpend / allCustomers.length;

    // Geçen aya göre dinamik ortalama harcama serisi
    final now = DateTime.now();
    final currentMonthStart = DateTime(now.year, now.month, 1);
    final prevMonthStart = DateTime(now.year, now.month - 1, 1);

    final prevMonthCustomers =
    allCustomers.where((c) => c.joinedAt.isBefore(currentMonthStart)).toList();
    final prevMonthTotalSpend =
    prevMonthCustomers.fold<double>(0.0, (a, c) => a + c.totalSpend);
    final prevMonthAvgSpend =
    prevMonthCustomers.isEmpty ? avgSpend * 0.86 : prevMonthTotalSpend / prevMonthCustomers.length;

    final twoMonthsCustomers =
    allCustomers.where((c) => c.joinedAt.isBefore(prevMonthStart)).toList();
    final twoMonthsAvgSpend = twoMonthsCustomers.isEmpty
        ? prevMonthAvgSpend * 0.78
        : twoMonthsCustomers.fold<double>(0.0, (a, c) => a + c.totalSpend) /
        twoMonthsCustomers.length;

    final trendPoints = _buildMonthlyAvgTrend(
      allCustomers: allCustomers,
      twoMonthsAvg: twoMonthsAvgSpend,
      prevMonthAvg: prevMonthAvgSpend,
      currentAvg: avgSpend,
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Arka plan görseli (üzerine renk veya gradient eklenmeden)
          Positioned.fill(
            child: IgnorePointer(
              child: RtlMirror(child: Image.asset(
                _bgAssetPath,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                errorBuilder: (_, _, _) => const ColoredBox(color: Colors.black),
              )),
            ),
          ),
          // Ana içerik
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildTopHeader(
                        totalCustomers: allCustomers.length,
                        totalSpend: totalSpend,
                        avgSpend: avgSpend,
                        filtered: filtered,
                      ),
                      const SizedBox(height: 18),
                      _buildSummaryBanner(
                        totalCustomers: allCustomers.length,
                        totalSpend: totalSpend,
                        avgSpend: avgSpend,
                        trendPoints: trendPoints,
                      ),
                      const SizedBox(height: 16),
                      _buildFilterBar(archived.length),
                      const SizedBox(height: 18),
                      if (customersAsync.isLoading && allCustomers.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 64),
                          child: Center(
                            child: CupertinoActivityIndicator(radius: 13, color: Color(0xFFE11D5C)),
                          ),
                        )
                      else if (customersAsync.hasError && allCustomers.isEmpty)
                        _buildErrorState(customersAsync.error)
                      else if (filtered.isEmpty)
                          _buildEmptyState()
                        else if (_grid)
                            _buildCustomerGrid(filtered)
                          else
                            _buildCustomerList(filtered),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<double> _buildMonthlyAvgTrend({
    required List<AppCustomer> allCustomers,
    required double twoMonthsAvg,
    required double prevMonthAvg,
    required double currentAvg,
  }) {
    if (allCustomers.isEmpty) {
      return const [0.18, 0.24, 0.21, 0.34, 0.42, 0.38, 0.56, 0.52, 0.74, 0.86];
    }

    final maxVal = math.max(
      1.0,
      [twoMonthsAvg, prevMonthAvg, currentAvg].reduce((a, b) => a > b ? a : b),
    );

    final nTwo = (twoMonthsAvg / maxVal).clamp(0.14, 0.92);
    final nPrev = (prevMonthAvg / maxVal).clamp(0.18, 0.95);
    final nCurr = (currentAvg / maxVal).clamp(0.22, 1.0);

    final mid1 = (nTwo * 0.65 + nPrev * 0.35).clamp(0.15, 0.96);
    final dip1 = (nTwo * 0.85 + nPrev * 0.15).clamp(0.14, 0.94);
    final mid2 = (nPrev * 0.55 + nCurr * 0.45).clamp(0.18, 0.98);
    final dip2 = (nPrev * 0.78 + nCurr * 0.22).clamp(0.16, 0.96);
    final rise1 = (nPrev * 0.35 + nCurr * 0.65).clamp(0.20, 0.99);
    final rise2 = (nPrev * 0.15 + nCurr * 0.85).clamp(0.22, 0.99);

    return [
      nTwo,
      dip1,
      mid1,
      nPrev,
      dip2,
      mid2,
      rise1,
      rise2,
      (nCurr * 0.96).clamp(0.22, 1.0),
      nCurr,
    ];
  }

  Widget _buildTopHeader({
    required int totalCustomers,
    required double totalSpend,
    required double avgSpend,
    required List<AppCustomer> filtered,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 760;
        final actions = Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _exportHovered = true),
              onExit: (_) => setState(() => _exportHovered = false),
              child: GestureDetector(
                onTap: () => _exportCsv(filtered),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9.5),
                      decoration: BoxDecoration(
                        color: _exportHovered
                            ? Colors.white.withValues(alpha: 0.14)
                            : Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            CupertinoIcons.cloud_download,
                            size: 14,
                            color: Color(0xFFF2ECF3),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            'Export CSV',
                            style: GoogleFonts.inter(
                              color: const Color(0xFFF6F2F7),
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) => setState(() => _addHovered = true),
              onExit: (_) => setState(() => _addHovered = false),
              child: GestureDetector(
                onTap: () => _showAddCustomerWizard(context, ref),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 9.5),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: _addHovered
                          ? const [Color(0xFFC81E5A), Color(0xFF7D1137)]
                          : const [Color(0xFFA8174B), Color(0xFF640D2C)],
                    ),
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFFB51851).withValues(alpha: _addHovered ? 0.45 : 0.28),
                        blurRadius: 18,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        CupertinoIcons.plus,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Add Customer',
                        style: GoogleFonts.inter(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );

        final leftSide = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF4A1329).withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        CupertinoIcons.group_solid,
                        size: 12,
                        color: Color(0xFFEF75A0),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Operations',
                        style: GoogleFonts.inter(
                          color: const Color(0xFFF6A8C3),
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Customers',
              style: GoogleFonts.outfit(
                color: const Color(0xFFF8F5F9),
                fontSize: 32,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
                height: 1.08,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '$totalCustomers customers · ${Fmt.egp(totalSpend)} lifetime · ${Fmt.egp(avgSpend)} average',
              style: GoogleFonts.inter(
                color: const Color(0xFFB8AEB9),
                fontSize: 12.5,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        );

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              leftSide,
              const SizedBox(height: 14),
              actions,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: leftSide),
            const SizedBox(width: 16),
            actions,
          ],
        );
      },
    );
  }

  /// Total Customers, Lifetime ve Average özet kartı — açık ve belirgin blur
  Widget _buildSummaryBanner({
    required int totalCustomers,
    required double totalSpend,
    required double avgSpend,
    required List<double> trendPoints,
  }) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: CustomPaint(
          painter: const _SummaryGlassStreakPainter(),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0x660D080B).withValues(alpha: 0.025),
              borderRadius: BorderRadius.circular(18),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 780;
                final items = [
                  _SummaryMetric(
                    icon: CupertinoIcons.group_solid,
                    valueText: '$totalCustomers',
                    label: 'Total Customers',
                    showTrendChart: false,
                    trendPoints: trendPoints,
                  ),
                  _SummaryMetric(
                    icon: CupertinoIcons.money_pound,
                    valueText: Fmt.compact(totalSpend),
                    label: 'Lifetime',
                    showTrendChart: false,
                    trendPoints: trendPoints,
                  ),
                  _SummaryMetric(
                    icon: CupertinoIcons.scribble,
                    valueText: Fmt.compact(avgSpend),
                    label: 'Average',
                    showTrendChart: true,
                    trendPoints: trendPoints,
                  ),
                ];

                if (isNarrow) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                    child: Column(
                      children: [
                        for (var i = 0; i < items.length; i++) ...[
                          items[i],
                          if (i != items.length - 1) const SizedBox(height: 14),
                        ],
                      ],
                    ),
                  );
                }

                return SizedBox(
                  height: 82,
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 20, end: 12),
                          child: items[0],
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: items[1],
                        ),
                      ),
                      Expanded(
                        flex: 5,
                        child: items[2],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterBar(int archivedCount) {
    const tiers = ['All', 'Platinum', 'Gold', 'Silver', 'Bronze'];

    return Theme(
      data: Theme.of(context).copyWith(
        inputDecorationTheme: const InputDecorationTheme(
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
        ),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          // Stroksuz Search input
          SizedBox(
            width: 340,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        CupertinoIcons.search,
                        size: 14,
                        color: Color(0xFFA79DA9),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          onChanged: (v) => setState(() => _query = v),
                          style: GoogleFonts.inter(
                            color: const Color(0xFFF6F2F7),
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            disabledBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(vertical: 9.5),
                            hintText: tr('Search by name, phone, email...'),
                            hintStyle: GoogleFonts.inter(
                              color: const Color(0xFF968C98),
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // Tier filter pills
          ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final t in tiers) _buildTierPill(t),
                  ],
                ),
              ),
            ),
          ),
          // Aktif listeden kaldırılan müşteriler
          if (archivedCount > 0 || _archived)
            _PillAction(
              icon: _archived ? LucideIcons.users : LucideIcons.archive,
              label: _archived ? 'Show active customers' : 'Removed ($archivedCount)',
              onTap: () => setState(() => _archived = !_archived),
            ),
          // Grid / List segmented switch
          ClipRRect(
            borderRadius: BorderRadius.circular(13),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => setState(() => _viewGridHovered = true),
                      onExit: (_) => setState(() => _viewGridHovered = false),
                      child: GestureDetector(
                        onTap: () => setState(() => _grid = true),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          width: 34,
                          height: 28,
                          decoration: BoxDecoration(
                            color: _grid
                                ? const Color(0xFF9C1647).withValues(alpha: 0.88)
                                : (_viewGridHovered
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.transparent),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(
                            CupertinoIcons.square_grid_2x2,
                            size: 13,
                            color: _grid ? Colors.white : const Color(0xFFB5ABB7),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 3),
                    MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => setState(() => _viewListHovered = true),
                      onExit: (_) => setState(() => _viewListHovered = false),
                      child: GestureDetector(
                        onTap: () => setState(() => _grid = false),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          curve: Curves.easeOutCubic,
                          width: 34,
                          height: 28,
                          decoration: BoxDecoration(
                            color: !_grid
                                ? const Color(0xFF9C1647).withValues(alpha: 0.88)
                                : (_viewListHovered
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.transparent),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(
                            CupertinoIcons.list_bullet,
                            size: 14,
                            color: !_grid ? Colors.white : const Color(0xFFB5ABB7),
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

  Widget _buildTierPill(String tier) {
    final active = _tier.toLowerCase() == tier.toLowerCase();
    final label = tier == 'All' ? 'All Tiers' : tier;
    return GestureDetector(
      onTap: () => setState(() => _tier = tier),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6.5),
          decoration: BoxDecoration(
            color: active
                ? const Color(0xFF9C1647).withValues(alpha: 0.9)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            style: GoogleFonts.inter(
              color: active ? Colors.white : const Color(0xFFB5ABB7),
              fontSize: 11.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomerGrid(List<AppCustomer> filtered) {
    return LayoutBuilder(
      builder: (context, c) {
        final columns = c.maxWidth > 1360 ? 3 : (c.maxWidth > 860 ? 2 : 1);
        const spacing = 14.0;
        final width = (c.maxWidth - spacing * (columns - 1)) / columns;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < filtered.length; i++)
              SizedBox(
                width: width,
                child: _CustomerCard(
                  customer: filtered[i],
                  onTap: () => showCustomerDrawer(context, filtered[i]),
                  index: i,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildCustomerList(List<AppCustomer> filtered) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              for (var i = 0; i < filtered.length; i++)
                InkWell(
                  onTap: () => showCustomerDrawer(context, filtered[i]),
                  hoverColor: Colors.white.withValues(alpha: 0.05),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    decoration: BoxDecoration(
                      border: i == filtered.length - 1
                          ? null
                          : Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
                    ),
                    child: Row(
                      children: [
                        _CustomerInitialBadge(
                          name: filtered[i].name,
                          accentColor: _tierAccentColor(filtered[i].tier),
                          size: 32,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 3,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                filtered[i].name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  color: const Color(0xFFF6F2F7),
                                  fontWeight: FontWeight.w600,
                                  fontSize: 12.5,
                                ),
                              ),
                              Text(
                                filtered[i].email.isEmpty ? 'No email registered' : filtered[i].email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  color: const Color(0xFFA79DA9),
                                  fontSize: 10.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: Text(
                            prettyPhone(filtered[i].phone),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: const Color(0xFFB5ABB7),
                              fontSize: 11,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 1,
                          child: Text(
                            '${filtered[i].visits} visits',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: const Color(0xFFA79DA9),
                              fontSize: 11,
                            ),
                          ),
                        ),
                        SizedBox(
                          width: 110,
                          child: Text(
                            Fmt.egp(filtered[i].totalSpend),
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: const Color(0xFFF2ECF3),
                              fontWeight: FontWeight.w600,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        if (filtered[i].accountDeleted) ...[
                          const SizedBox(width: 8),
                          const GlowBadge(label: 'Deleted account', tone: StatusTone.danger, dense: true),
                        ],
                        const SizedBox(width: 12),
                        _TierPillTag(tier: filtered[i].tier),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              const Icon(CupertinoIcons.group, size: 38, color: Color(0xFFB5ABB7)),
              const SizedBox(height: 12),
              Text(
                'No Customers Found',
                style: GoogleFonts.outfit(
                  color: const Color(0xFFF6F2F7),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                _query.isNotEmpty || _tier != 'All' || _archived
                    ? 'No matching customer records found for your filter.'
                    : 'Click "Add Customer" to add your first customer to Revline.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(color: const Color(0xFFA79DA9), fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(Object? error) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            children: [
              const Icon(CupertinoIcons.exclamationmark_triangle, size: 34, color: Color(0xFFEF75A0)),
              const SizedBox(height: 12),
              Text(
                'Could not load customers',
                style: GoogleFonts.outfit(
                  color: const Color(0xFFF6F2F7),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '$error',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(color: const Color(0xFFA79DA9), fontSize: 11.5),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // CSV EXPORT — gerçek dosya indirir (filtrelenmiş liste)
  // ---------------------------------------------------------------------------
  String _csvCell(Object? value) {
    var s = value?.toString() ?? '';
    if (s.startsWith('=') || s.startsWith('@')) s = "'$s";
    s = s.replaceAll('"', '""');
    return '"$s"';
  }

  String _csvDate(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  void _exportCsv(List<AppCustomer> customers) {
    if (customers.isEmpty) {
      Toast.show(context, title: 'Export Empty', message: 'No customer data available.');
      return;
    }

    try {
      final rows = <List<Object?>>[
        ['ID', 'Name', 'Phone', 'Email', 'Tier', 'Points', 'TotalSpend', 'Visits', 'JoinedAt', 'LastVisit', 'Notes'],
        for (final c in customers)
          [
            c.id,
            c.name,
            c.phone,
            c.email,
            c.tier,
            c.points,
            c.totalSpend.toStringAsFixed(2),
            c.visits,
            _csvDate(c.joinedAt),
            _csvDate(c.lastVisit),
            c.notes,
          ],
      ];

      final csv = rows.map((r) => r.map(_csvCell).join(',')).join('\r\n');

      final now = DateTime.now();
      String two(int n) => n.toString().padLeft(2, '0');
      final stamp = '${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}';
      final fileName = 'revline_customers_$stamp.csv';

      downloadTextFile(fileName: fileName, content: csv);

      Toast.show(
        context,
        title: 'Export Ready',
        message: '${customers.length} customers exported to $fileName',
      );
    } catch (e) {
      Toast.show(context, title: 'Export Failed', message: e.toString());
    }
  }
}

/* ========================================================================== */
/* Shared Visual Helpers (Açık Blur + Blura Karışmış Parlayan Işık Çizgileri) */
/* ========================================================================== */

Color _tierAccentColor(String tier) => switch (tier.toLowerCase()) {
  'platinum' => const Color(0xFF19B59B),
  'gold' => const Color(0xFFD8A438),
  'silver' => const Color(0xFF7FA6DC),
  _ => const Color(0xFFCE7C3A),
};

Color _tierBadgeBg(String tier) => switch (tier.toLowerCase()) {
  'platinum' => const Color(0xFF0E2B2A).withValues(alpha: 0.78),
  'gold' => const Color(0xFF2B2210).withValues(alpha: 0.78),
  'silver' => const Color(0xFF162235).withValues(alpha: 0.78),
  _ => const Color(0xFF2B1A0E).withValues(alpha: 0.78),
};

IconData _tierBadgeIcon(String tier) => switch (tier.toLowerCase()) {
  'platinum' => CupertinoIcons.rhombus,
  'gold' => CupertinoIcons.rosette,
  'silver' => CupertinoIcons.shield_lefthalf_fill,
  _ => CupertinoIcons.sparkles,
};

StatusTone _tierTone(String tier) => switch (tier.toLowerCase()) {
  'platinum' => StatusTone.info,
  'gold' => StatusTone.accent,
  'silver' => StatusTone.neutral,
  _ => StatusTone.warning,
};

/// Özet kartı içindeki hafif, açık blur'lu ışık çizgileri
class _SummaryGlassStreakPainter extends CustomPainter {
  const _SummaryGlassStreakPainter();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    // Açık cam parıltısı
    final wash = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.08),
          Colors.white.withValues(alpha: 0.02),
          const Color(0xFFE11D5C).withValues(alpha: 0.07),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), wash);

    final wave = Path()
      ..moveTo(size.width * 0.08, size.height * 0.78)
      ..cubicTo(
        size.width * 0.34,
        size.height * 0.16,
        size.width * 0.66,
        size.height * 0.88,
        size.width * 0.96,
        size.height * 0.28,
      );

    canvas.drawPath(
      wave,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7)
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            Colors.white.withValues(alpha: 0.22),
            const Color(0xFFF25C8E).withValues(alpha: 0.26),
            Colors.transparent,
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
  }

  @override
  bool shouldRepaint(covariant _SummaryGlassStreakPainter oldDelegate) => false;
}

/// Müşteri kartının içine blura karışmış, rastgele parlayan kavisli ışık çizgileri
class _CardAmbientStreaksPainter extends CustomPainter {
  const _CardAmbientStreaksPainter({
    required this.seed,
    required this.tierColor,
  });

  final int seed;
  final Color tierColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final rng = math.Random(seed * 9973 + 17);

    // Açık cam parıltısı (blurun görünmesini sağlayan yarı saydam tabaka)
    final glassTint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.07),
          Colors.white.withValues(alpha: 0.025),
          tierColor.withValues(alpha: 0.06),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), glassTint);

    // 4 adet rastgele konumlu, blura karışmış parlayan ışık çizgisi
    for (var i = 0; i < 4; i++) {
      final startX = size.width * (rng.nextDouble() * 0.35 - 0.08);
      final startY = size.height * (0.12 + rng.nextDouble() * 0.76);
      final endX = size.width * (0.72 + rng.nextDouble() * 0.36);
      final endY = size.height * (0.10 + rng.nextDouble() * 0.80);

      final ctrl1X = size.width * (0.22 + rng.nextDouble() * 0.25);
      final ctrl1Y = size.height * (rng.nextDouble() * 1.1 - 0.05);
      final ctrl2X = size.width * (0.52 + rng.nextDouble() * 0.25);
      final ctrl2Y = size.height * (rng.nextDouble() * 1.1 - 0.05);

      final path = Path()
        ..moveTo(startX, startY)
        ..cubicTo(ctrl1X, ctrl1Y, ctrl2X, ctrl2Y, endX, endY);

      final strokeW = 1.0 + rng.nextDouble() * 1.3;
      final blurSigma = 5.5 + rng.nextDouble() * 5.5;
      final isTierTone = i.isEven;
      final primaryColor = isTierTone
          ? Color.lerp(tierColor, Colors.white, 0.35)!
          : Colors.white;

      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, blurSigma)
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Colors.transparent,
              primaryColor.withValues(alpha: 0.26 + rng.nextDouble() * 0.14),
              Colors.white.withValues(alpha: 0.18),
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CardAmbientStreaksPainter oldDelegate) {
    return oldDelegate.seed != seed || oldDelegate.tierColor != tierColor;
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.icon,
    required this.valueText,
    required this.label,
    required this.showTrendChart,
    required this.trendPoints,
  });

  final IconData icon;
  final String valueText;
  final String label;
  final bool showTrendChart;
  final List<double> trendPoints;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: const Color(0xFF6B1939).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(
            icon,
            size: 15,
            color: const Color(0xFFF578A3),
          ),
        ),
        const SizedBox(width: 12),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              valueText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.outfit(
                color: const Color(0xFFF8F5F9),
                fontSize: 18,
                fontWeight: FontWeight.w700,
                height: 1.12,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                color: const Color(0xFFC2B7C4),
                fontSize: 10.5,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        if (showTrendChart) ...[
          const SizedBox(width: 10),
          Expanded(
            child: _DynamicAvgTrendChart(points: trendPoints),
          ),
        ],
      ],
    );
  }
}

/// Average kartına karışmış, geçen aya göre dinamik ve smooth animasyonlu trend grafiği
class _DynamicAvgTrendChart extends StatefulWidget {
  const _DynamicAvgTrendChart({required this.points});

  final List<double> points;

  @override
  State<_DynamicAvgTrendChart> createState() => _DynamicAvgTrendChartState();
}

class _DynamicAvgTrendChartState extends State<_DynamicAvgTrendChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 950),
  )..forward();

  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );

  List<double> _prevPoints = const [];

  @override
  void initState() {
    super.initState();
    _prevPoints = List<double>.from(widget.points);
  }

  @override
  void didUpdateWidget(covariant _DynamicAvgTrendChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_listEquals(oldWidget.points, widget.points)) {
      _prevPoints = List<double>.from(oldWidget.points);
      _controller.forward(from: 0);
    }
  }

  bool _listEquals(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if ((a[i] - b[i]).abs() > 0.0001) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 76,
      child: AnimatedBuilder(
        animation: _progress,
        builder: (context, _) {
          final t = _progress.value;
          final len = math.max(_prevPoints.length, widget.points.length);
          final interpolated = List<double>.generate(len, (i) {
            final fromV = i < _prevPoints.length ? _prevPoints[i] : widget.points.last;
            final toV = i < widget.points.length ? widget.points[i] : widget.points.last;
            return lerpDouble(fromV, toV, t) ?? toV;
          });

          return CustomPaint(
            painter: _AvgTrendPainter(
              points: interpolated,
              drawProgress: t,
            ),
          );
        },
      ),
    );
  }
}

class _AvgTrendPainter extends CustomPainter {
  const _AvgTrendPainter({
    required this.points,
    required this.drawProgress,
  });

  final List<double> points;
  final double drawProgress;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width <= 0 || size.height <= 0) return;

    const topPad = 12.0;
    const bottomPad = 6.0;
    final usableH = math.max(8.0, size.height - topPad - bottomPad);

    final offsets = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final fracX = i / (points.length - 1);
      final x = size.width * (0.04 + fracX * 0.90);
      final y = topPad + usableH * (1.0 - points[i].clamp(0.05, 1.0));
      offsets.add(Offset(x, y));
    }

    final linePath = Path()..moveTo(offsets.first.dx, offsets.first.dy);
    for (var i = 0; i < offsets.length - 1; i++) {
      final p0 = offsets[i];
      final p1 = offsets[i + 1];
      final midX = (p0.dx + p1.dx) * 0.5;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    final areaPath = Path.from(linePath)
      ..lineTo(offsets.last.dx, size.height)
      ..lineTo(offsets.first.dx, size.height)
      ..close();

    final areaPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          const Color(0xFFE0356B).withValues(alpha: 0.24 * drawProgress.clamp(0.35, 1.0)),
          const Color(0xFF9C1647).withValues(alpha: 0.06),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    canvas.drawPath(areaPath, areaPaint);

    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          Color(0xFF8C1B42),
          Color(0xFFD62B65),
          Color(0xFFFF6E9E),
        ],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));

    canvas.drawPath(linePath, linePaint);

    final last = offsets.last;
    canvas.drawCircle(
      last,
      7.0,
      Paint()
        ..color = const Color(0xFFFF88B2).withValues(alpha: 0.38)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawCircle(last, 2.8, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(covariant _AvgTrendPainter oldDelegate) {
    return oldDelegate.drawProgress != drawProgress || oldDelegate.points != points;
  }
}

class _CustomerInitialBadge extends StatelessWidget {
  const _CustomerInitialBadge({
    required this.name,
    required this.accentColor,
    this.size = 38,
  });

  final String name;
  final Color accentColor;
  final double size;

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first.substring(0, math.min(2, parts.first.length)).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: accentColor.withValues(alpha: 0.28),
      ),
      child: Text(
        _initials,
        style: GoogleFonts.inter(
          color: Color.lerp(accentColor, Colors.white, 0.58) ?? Colors.white,
          fontSize: size * 0.33,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
    );
  }
}

class _TierPillTag extends StatelessWidget {
  const _TierPillTag({required this.tier});

  final String tier;

  @override
  Widget build(BuildContext context) {
    final accent = _tierAccentColor(tier);
    final bg = _tierBadgeBg(tier);
    final icon = _tierBadgeIcon(tier);
    final upper = tier.isEmpty ? 'BRONZE' : tier.toUpperCase();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.5, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: accent),
          const SizedBox(width: 4.5),
          Text(
            upper,
            style: GoogleFonts.inter(
              color: Color.lerp(accent, Colors.white, 0.35) ?? accent,
              fontSize: 9,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Customer Card Widget (Açık Smooth Blur + Parlayan Rastgele Işık Çizgileri) */
/* ========================================================================== */

class _CustomerCard extends StatefulWidget {
  const _CustomerCard({
    required this.customer,
    required this.onTap,
    required this.index,
  });

  final AppCustomer customer;
  final VoidCallback onTap;
  final int index;

  @override
  State<_CustomerCard> createState() => _CustomerCardState();
}

class _CustomerCardState extends State<_CustomerCard> with SingleTickerProviderStateMixin {
  bool _hovered = false;
  late final AnimationController _entryController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _entryCurve = CurvedAnimation(
    parent: _entryController,
    curve: Curves.easeOutCubic,
  );

  @override
  void initState() {
    super.initState();
    final delayMs = (widget.index % 9) * 35;
    Future.delayed(Duration(milliseconds: delayMs), () {
      if (mounted) _entryController.forward();
    });
  }

  @override
  void dispose() {
    _entryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.customer;
    final tierColor = _tierAccentColor(c.tier);
    final cardSeed = c.id.hashCode ^ widget.index;

    return AnimatedBuilder(
      animation: _entryCurve,
      builder: (context, child) {
        return Opacity(
          opacity: _entryCurve.value,
          child: Transform.translate(
            offset: Offset(0, (1.0 - _entryCurve.value) * 10),
            child: child,
          ),
        );
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            transform: Matrix4.identity()..translateByDouble(0.0, _hovered ? -1.5 : 0.0, 0.0, 1.0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                child: CustomPaint(
                  painter: _CardAmbientStreaksPainter(
                    seed: cardSeed,
                    tierColor: tierColor,
                  ),
                  child: Container(
                    decoration: BoxDecoration(
                      color: _hovered
                          ? const Color(0x660D080B).withValues(alpha: 0.13)
                          : const Color(0x660D080B).withValues(alpha: 0.085),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Stack(
                      children: [
                        // Soldaki yapışan hafif glow'lu loyalty renk çizgisi
                        PositionedDirectional(
                          start: 0,
                          top: 8,
                          bottom: 8,
                          child: IgnorePointer(
                            child: Container(
                              width: 3.5,
                              decoration: BoxDecoration(
                                borderRadius: const BorderRadius.horizontal(
                                  right: Radius.circular(6),
                                ),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    tierColor.withValues(alpha: 0.35),
                                    tierColor,
                                    tierColor.withValues(alpha: 0.35),
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: tierColor.withValues(alpha: _hovered ? 0.8 : 0.56),
                                    blurRadius: 12,
                                    spreadRadius: 1.5,
                                    offset: const Offset(2, 0),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Yatay ve ince kart içeriği
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 11),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  _CustomerInitialBadge(
                                    name: c.name,
                                    accentColor: tierColor,
                                    size: 36,
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          c.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: GoogleFonts.inter(
                                            color: const Color(0xFFF8F5F9),
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            height: 1.15,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Row(
                                          children: [
                                            const Icon(
                                              CupertinoIcons.phone,
                                              size: 10.5,
                                              color: Color(0xFFB5ABB7),
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                prettyPhone(c.phone),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.inter(
                                                  color: const Color(0xFFC2B7C4),
                                                  fontSize: 10.5,
                                                  height: 1.15,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _TierPillTag(tier: c.tier),
                                ],
                              ),
                              const SizedBox(height: 11),
                              Row(
                                children: [
                                  Expanded(
                                    child: _cardMetricCol(
                                      value: '${c.visits}',
                                      icon: CupertinoIcons.eye,
                                      label: 'Visits',
                                    ),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 24,
                                    color: Colors.white.withValues(alpha: 0.08),
                                  ),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                      child: _cardMetricCol(
                                        value: '${c.points}',
                                        icon: CupertinoIcons.star,
                                        label: 'Points',
                                      ),
                                    ),
                                  ),
                                  Container(
                                    width: 1,
                                    height: 24,
                                    color: Colors.white.withValues(alpha: 0.08),
                                  ),
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsetsDirectional.only(start: 8),
                                      child: _cardMetricCol(
                                        value: Fmt.compact(c.totalSpend),
                                        icon: CupertinoIcons.creditcard,
                                        label: 'EGP Spent',
                                        alignRight: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 9),
                              Row(
                                children: [
                                  const Icon(
                                    CupertinoIcons.rosette,
                                    size: 11.5,
                                    color: Color(0xFFE7B844),
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      '${c.points} pts',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        fontSize: 10,
                                        color: const Color(0xFFE7B844),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  const Icon(
                                    CupertinoIcons.clock,
                                    size: 10.5,
                                    color: Color(0xFFA79DA9),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    'Joined ${Fmt.ago(c.joinedAt)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 9.5,
                                      color: const Color(0xFFB5ABB7),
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
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cardMetricCol({
    required String value,
    required IconData icon,
    required String label,
    bool alignRight = false,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: alignRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(
            color: const Color(0xFFF8F5F9),
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            height: 1.15,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 10, color: const Color(0xFFB5ABB7)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 9.5,
                  color: const Color(0xFFB5ABB7),
                  height: 1.1,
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
/* Detail Drawer (Orijinal tasarım ve animasyonlar birebir korundu)           */
/* ========================================================================== */

Future<void> showCustomerDrawer(BuildContext context, AppCustomer customer) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.55),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (context, _, _) => const SizedBox.shrink(),
    transitionBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10 * curved.value, sigmaY: 10 * curved.value),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FractionalTranslation(
            translation: Offset(1 - curved.value, 0),
            child: _CustomerDrawer(initial: customer),
          ),
        ),
      );
    },
  );
}

/// Fade + slide-up giriş animasyonu (gecikmeli)
class _FadeSlide extends StatefulWidget {
  const _FadeSlide({required this.child, this.delay = Duration.zero, this.dy = 18});

  final Widget child;
  final Duration delay;
  final double dy;

  @override
  State<_FadeSlide> createState() => _FadeSlideState();
}

class _FadeSlideState extends State<_FadeSlide> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
  AnimationController(vsync: this, duration: const Duration(milliseconds: 560));
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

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

/// Sayarak açılan değer
class _CountUp extends StatelessWidget {
  const _CountUp({required this.value, required this.format, required this.style});

  final double value;
  final String Function(double) format;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v), style: style),
    );
  }
}

class _ActivityItem {
  const _ActivityItem({
    required this.icon,
    required this.title,
    required this.date,
    required this.amount,
    required this.status,
    required this.isInvoice,
  });

  final IconData icon;
  final String title;
  final DateTime date;
  final double amount;
  final String status;
  final bool isInvoice;
}

class _CustomerDrawer extends ConsumerWidget {
  const _CustomerDrawer({required this.initial});

  /// Açılış anındaki kayıt; içerik canlı listeden güncellenir.
  final AppCustomer initial;

  static const _bg = Color(0xFF0C1016);

  String _cap(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}';

  StatusTone _statusTone(String s) {
    switch (s.toLowerCase()) {
      case 'paid':
      case 'completed':
      case 'confirmed':
      case 'done':
        return StatusTone.info;
      case 'pending':
        return StatusTone.warning;
      default:
        return StatusTone.neutral;
    }
  }

  void _copy(BuildContext context, String label, String value) {
    if (value.trim().isEmpty) return;
    Clipboard.setData(ClipboardData(text: value));
    Toast.show(context, title: 'Copied', message: '$label copied to clipboard.');
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, AppCustomer customer) async {
    final ok = await rvConfirm(
      context,
      title: 'Remove this customer?',
      message: '${customer.name} will leave your active customer list and can no longer be picked for new work. '
          'Invoices, job orders, appointments, vehicles and loyalty history are kept, and you can restore the customer at any time.',
      confirmLabel: 'Remove customer',
      icon: LucideIcons.archive,
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(customerActionsProvider).archive(customer);
      if (!context.mounted) return;
      Toast.show(context, title: 'Customer removed', message: '${customer.name} is now under Removed.', tone: StatusTone.positive);
      Navigator.of(context).pop();
    } catch (e) {
      if (context.mounted) Toast.show(context, title: 'Action failed', message: '$e', tone: StatusTone.danger);
    }
  }

  Future<void> _restore(BuildContext context, WidgetRef ref, AppCustomer customer) async {
    try {
      await ref.read(customerActionsProvider).restore(customer.id);
      if (context.mounted) Toast.show(context, title: 'Customer restored', message: '${customer.name} is back in your active list.', tone: StatusTone.positive);
    } catch (e) {
      if (context.mounted) Toast.show(context, title: 'Action failed', message: '$e', tone: StatusTone.danger);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customer = (ref.watch(allCustomersProvider).asData?.value ?? const <AppCustomer>[])
        .firstWhere((c) => c.id == initial.id, orElse: () => initial);
    final scope = ref.watch(accessScopeProvider);
    final canEdit = scope.can(Perms.customersEdit);
    final canRemove = scope.can(Perms.customersDelete);
    final vehicles = (ref.watch(vehiclesProvider).asData?.value ?? [])
        .where((v) => v.ownerId == customer.id)
        .toList();

    final appointments = (ref.watch(appointmentsProvider).asData?.value ?? [])
        .where((a) => a.customerId == customer.id)
        .toList();

    final invoices = (ref.watch(invoicesProvider).asData?.value ?? [])
        .where((i) => i.customerId == customer.id)
        .toList();

    final activity = <_ActivityItem>[
      for (final a in appointments)
        _ActivityItem(
          icon: LucideIcons.calendarClock,
          title: a.service,
          date: a.start,
          amount: a.price,
          status: a.status,
          isInvoice: false,
        ),
      for (final i in invoices)
        _ActivityItem(
          icon: LucideIcons.receipt,
          title: 'Invoice #${i.number}',
          date: i.issuedAt,
          amount: i.total,
          status: i.status,
          isInvoice: true,
        ),
    ]..sort((a, b) => b.date.compareTo(a.date));
    final recent = activity.take(6).toList();

    final accent = _tierTone(customer.tier).color;
    final screenW = MediaQuery.sizeOf(context).width;
    final drawerW = screenW < 480 ? screenW : 480.0;
    final pointsInLevel = customer.points % 1000;
    final phoneText = customer.phone.isEmpty ? '—' : prettyPhone(customer.phone);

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
            // ------------------------------------------------------------ HEADER
            Container(
              padding: const EdgeInsets.fromLTRB(24, 20, 18, 22),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [accent.withValues(alpha: 0.16), Colors.transparent],
                ),
                border: const Border(bottom: BorderSide(color: AppColors.hairline)),
              ),
              child: _FadeSlide(
                dy: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'CUSTOMER PROFILE',
                          style: GoogleFonts.jetBrainsMono(
                            color: AppColors.textTertiary,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.6,
                          ),
                        ),
                        const Spacer(),
                        Material(
                          color: Colors.white.withValues(alpha: 0.05),
                          shape: const CircleBorder(),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => Navigator.of(context).pop(),
                            child: const Padding(
                              padding: EdgeInsets.all(9),
                              child: Icon(LucideIcons.x, size: 16, color: AppColors.textSecondary),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0.8, end: 1),
                          duration: const Duration(milliseconds: 700),
                          curve: Curves.easeOutBack,
                          builder: (context, s, child) => Transform.scale(scale: s, child: child),
                          child: Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [accent, accent.withValues(alpha: 0.15)],
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(3),
                              decoration: const BoxDecoration(shape: BoxShape.circle, color: _bg),
                              child: Avatar(name: customer.name, size: 60),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                customer.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.outfit(
                                  color: AppColors.textPrimary,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  GlowBadge(label: customer.tier, tone: _tierTone(customer.tier), dense: true),
                                  if (customer.accountDeleted) ...[
                                    const SizedBox(width: 8),
                                    const GlowBadge(label: 'Deleted account', tone: StatusTone.danger, dense: true),
                                  ],
                                  if (customer.archived) ...[
                                    const SizedBox(width: 8),
                                    const GlowBadge(label: 'Removed', tone: StatusTone.warning, dense: true),
                                  ],
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      'Joined ${Fmt.ago(customer.joinedAt)}',
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.inter(
                                        color: AppColors.textTertiary,
                                        fontSize: 11.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        _PillAction(
                          icon: LucideIcons.phone,
                          label: 'Copy phone',
                          enabled: customer.phone.isNotEmpty,
                          onTap: () => _copy(context, 'Phone number', customer.phone),
                        ),
                        const SizedBox(width: 10),
                        _PillAction(
                          icon: LucideIcons.mail,
                          label: 'Copy email',
                          enabled: customer.email.isNotEmpty,
                          onTap: () => _copy(context, 'Email address', customer.email),
                        ),
                      ],
                    ),
                    if (canEdit || canRemove) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        children: [
                          if (canEdit)
                            _PillAction(
                              icon: LucideIcons.pencil,
                              label: 'Edit customer',
                              onTap: () => showRvSheet<void>(context, (_) => _EditCustomerDialog(customer: customer)),
                            ),
                          if (canRemove)
                            customer.archived
                                ? _PillAction(icon: LucideIcons.archiveRestore, label: 'Restore customer', onTap: () => _restore(context, ref, customer))
                                : _PillAction(icon: LucideIcons.archive, label: 'Remove customer', onTap: () => _remove(context, ref, customer)),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // ------------------------------------------------------------- BODY
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 22, 24, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ---- Stats grid
                    _FadeSlide(
                      delay: const Duration(milliseconds: 90),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _StatTile(
                                  icon: LucideIcons.wallet,
                                  label: 'TOTAL SPEND',
                                  accent: accent,
                                  value: _CountUp(
                                    value: customer.totalSpend,
                                    format: (v) => Fmt.egp(v),
                                    style: GoogleFonts.outfit(
                                      color: AppColors.textPrimary,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _StatTile(
                                  icon: LucideIcons.award,
                                  label: 'LOYALTY POINTS',
                                  accent: accent,
                                  value: _CountUp(
                                    value: customer.points.toDouble(),
                                    format: (v) => '${v.round()} pts',
                                    style: GoogleFonts.outfit(
                                      color: AppColors.textPrimary,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _StatTile(
                                  icon: LucideIcons.repeat,
                                  label: 'TOTAL VISITS',
                                  accent: accent,
                                  value: _CountUp(
                                    value: customer.visits.toDouble(),
                                    format: (v) => '${v.round()}',
                                    style: GoogleFonts.outfit(
                                      color: AppColors.textPrimary,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _StatTile(
                                  icon: LucideIcons.clock,
                                  label: 'LAST VISIT',
                                  accent: accent,
                                  value: Text(
                                    Fmt.date(customer.lastVisit),
                                    style: GoogleFonts.outfit(
                                      color: AppColors.textPrimary,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // ---- Loyalty progress
                    _FadeSlide(
                      delay: const Duration(milliseconds: 170),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: _cardDecoration(),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  'Loyalty progress',
                                  style: GoogleFonts.outfit(
                                    color: AppColors.textPrimary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '$pointsInLevel / 1000',
                                  style: GoogleFonts.jetBrainsMono(
                                    color: accent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                height: 7,
                                color: Colors.white.withValues(alpha: 0.06),
                                alignment: AlignmentDirectional.centerStart,
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween<double>(begin: 0, end: pointsInLevel / 1000),
                                  duration: const Duration(milliseconds: 1200),
                                  curve: Curves.easeOutCubic,
                                  builder: (context, v, _) => FractionallySizedBox(
                                    widthFactor: v.clamp(0.0, 1.0),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(6),
                                        gradient: LinearGradient(
                                          colors: [accent.withValues(alpha: 0.55), accent],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '${1000 - pointsInLevel} points to the next 1,000 milestone',
                              style: GoogleFonts.inter(color: AppColors.textTertiary, fontSize: 11),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 26),

                    // ---- Contact details
                    _FadeSlide(
                      delay: const Duration(milliseconds: 250),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _SectionTitle(title: 'Contact details'),
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            decoration: _cardDecoration(),
                            child: Column(
                              children: [
                                _InfoRow(
                                  icon: LucideIcons.phone,
                                  label: 'Phone',
                                  value: phoneText,
                                  mono: true,
                                  onCopy: customer.phone.isEmpty
                                      ? null
                                      : () => _copy(context, 'Phone number', customer.phone),
                                ),
                                _InfoRow(
                                  icon: LucideIcons.mail,
                                  label: 'Email',
                                  value: customer.email.isEmpty ? '—' : customer.email,
                                  onCopy: customer.email.isEmpty
                                      ? null
                                      : () => _copy(context, 'Email address', customer.email),
                                ),
                                _InfoRow(
                                  icon: LucideIcons.calendarCheck,
                                  label: 'Member since',
                                  value: Fmt.date(customer.joinedAt),
                                ),
                                _InfoRow(
                                  icon: LucideIcons.fingerprint,
                                  label: 'Customer ID',
                                  value: customer.id.length > 14
                                      ? '${customer.id.substring(0, 14)}…'
                                      : customer.id,
                                  mono: true,
                                  last: true,
                                  onCopy: () => _copy(context, 'Customer ID', customer.id),
                                ),
                              ],
                            ),
                          ),
                          if (customer.notes.trim().isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(14),
                              decoration: _cardDecoration(),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'NOTES',
                                    style: GoogleFonts.jetBrainsMono(
                                      color: AppColors.textDisabled,
                                      fontSize: 9,
                                      letterSpacing: 1.2,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    customer.notes,
                                    style: GoogleFonts.inter(
                                      color: AppColors.textSecondary,
                                      fontSize: 12.5,
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 26),

                    // ---- Vehicles
                    _FadeSlide(
                      delay: const Duration(milliseconds: 330),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SectionTitle(title: 'Vehicles', count: vehicles.length),
                          const SizedBox(height: 12),
                          if (vehicles.isEmpty)
                            const _EmptyHint(
                              icon: LucideIcons.car,
                              text: 'No vehicles linked to this customer profile.',
                            )
                          else
                            for (final v in vehicles)
                              Container(
                                margin: const EdgeInsets.only(bottom: 10),
                                padding: const EdgeInsets.all(14),
                                decoration: _cardDecoration(),
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: accent.withValues(alpha: 0.10),
                                        borderRadius: BorderRadius.circular(11),
                                        border: Border.all(color: accent.withValues(alpha: 0.25)),
                                      ),
                                      child: Icon(LucideIcons.car, size: 17, color: accent),
                                    ),
                                    const SizedBox(width: 14),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            v.title,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.outfit(
                                              color: AppColors.textPrimary,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                                decoration: BoxDecoration(
                                                  color: Colors.white.withValues(alpha: 0.05),
                                                  borderRadius: BorderRadius.circular(5),
                                                  border: Border.all(color: AppColors.hairlineStrong),
                                                ),
                                                child: Text(
                                                  v.plate.isEmpty ? 'NO PLATE' : v.plate,
                                                  style: GoogleFonts.jetBrainsMono(
                                                    color: AppColors.textSecondary,
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w600,
                                                    letterSpacing: 0.8,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Text(
                                                '${v.mileage} km',
                                                style: GoogleFonts.jetBrainsMono(
                                                  color: AppColors.textTertiary,
                                                  fontSize: 10,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    GlowBadge(
                                      label: v.status.isEmpty ? 'Active' : v.status,
                                      tone: StatusTone.info,
                                      dense: true,
                                    ),
                                  ],
                                ),
                              ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // ---- Activity timeline
                    _FadeSlide(
                      delay: const Duration(milliseconds: 410),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _SectionTitle(title: 'Recent activity', count: activity.length),
                          const SizedBox(height: 14),
                          if (recent.isEmpty)
                            const _EmptyHint(
                              icon: LucideIcons.activity,
                              text: 'No activity recorded for this customer.',
                            )
                          else
                            for (var i = 0; i < recent.length; i++)
                              _timelineRow(recent[i], last: i == recent.length - 1),
                        ],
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

  BoxDecoration _cardDecoration() => BoxDecoration(
    color: Colors.white.withValues(alpha: 0.025),
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: AppColors.hairline),
  );

  Widget _timelineRow(_ActivityItem it, {required bool last}) {
    final tone = it.isInvoice ? StatusTone.accent : StatusTone.info;
    return IntrinsicHeight(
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
                    color: tone.color.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                    border: Border.all(color: tone.color.withValues(alpha: 0.3)),
                  ),
                  child: Icon(it.icon, size: 13, color: tone.color),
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
              padding: EdgeInsets.only(bottom: last ? 0 : 18),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          it.title,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: AppColors.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          Fmt.date(it.date),
                          style: GoogleFonts.jetBrainsMono(
                            color: AppColors.textTertiary,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        Fmt.egp(it.amount),
                        style: GoogleFonts.jetBrainsMono(
                          color: AppColors.textPrimary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 5),
                      GlowBadge(
                        label: _cap(it.status),
                        tone: _statusTone(it.status),
                        dense: true,
                      ),
                    ],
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
            child: Text(
              '$count',
              style: GoogleFonts.jetBrainsMono(
                color: AppColors.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w600,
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

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Widget value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: accent),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(
                    color: AppColors.textDisabled,
                    fontSize: 8.5,
                    letterSpacing: 1.1,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: value,
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.mono = false,
    this.last = false,
    this.onCopy,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool mono;
  final bool last;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        border: last ? null : const Border(bottom: BorderSide(color: AppColors.hairline)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 14, color: AppColors.textTertiary),
          const SizedBox(width: 12),
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: GoogleFonts.inter(color: AppColors.textTertiary, fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              overflow: TextOverflow.ellipsis,
              style: mono
                  ? GoogleFonts.jetBrainsMono(
                color: AppColors.textPrimary,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              )
                  : GoogleFonts.inter(
                color: AppColors.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (onCopy != null)
            Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onCopy,
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(LucideIcons.copy, size: 13, color: AppColors.textTertiary),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Müşteri bilgisi düzenleme. Değişiklik yalnızca bu merkezin kayıtlarına yazılır; müşterinin kendi
/// uygulama hesabı (giriş numarası dahil) değişmez.
class _EditCustomerDialog extends ConsumerStatefulWidget {
  const _EditCustomerDialog({required this.customer});
  final AppCustomer customer;

  @override
  ConsumerState<_EditCustomerDialog> createState() => _EditCustomerDialogState();
}

class _EditCustomerDialogState extends ConsumerState<_EditCustomerDialog> {
  late final _name = TextEditingController(text: widget.customer.name);
  late final _phone = TextEditingController(text: widget.customer.phone);
  late final _email = TextEditingController(text: widget.customer.email);
  late final _notes = TextEditingController(text: widget.customer.notes);
  Map<String, String> _errors = const {};

  @override
  void dispose() {
    for (final c in [_name, _phone, _email, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final email = _email.text.trim();
    final key = phoneMatchKey(_phone.text);
    final errors = <String, String>{
      if (_name.text.trim().isEmpty) 'name': 'Enter the customer name.',
      if (RegExp(r'\d').allMatches(_phone.text).length < 7) 'phone': 'Enter a valid phone number.',
      if (email.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) 'email': 'Enter a valid email address.',
    };
    if (key.isNotEmpty && key != phoneMatchKey(widget.customer.phone)) {
      for (final c in ref.read(allCustomersProvider).asData?.value ?? const <AppCustomer>[]) {
        if (c.id != widget.customer.id && phoneMatchKey(c.phone) == key) errors['phone'] = 'This number already belongs to ${c.name}.';
      }
    }
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    try {
      await ref.read(customerActionsProvider).edit(widget.customer, name: _name.text, phone: _phone.text, email: email, notes: _notes.text);
      if (!mounted) return;
      Navigator.of(context).pop();
      Toast.show(context, title: 'Customer updated', message: _name.text.trim(), tone: StatusTone.positive);
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not save', message: '$e', tone: StatusTone.danger);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RvDialogShell(
      maxWidth: 460,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const RvSheetHeader(icon: LucideIcons.pencil, title: 'Edit customer'),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const RvLabel('Full name', required: true),
            RvField(controller: _name, hint: 'Full name', icon: LucideIcons.user, error: _errors['name']),
            const SizedBox(height: 14),
            const RvLabel('Phone number', required: true),
            RvField(controller: _phone, hint: '+201000000000', icon: LucideIcons.phone, keyboard: TextInputType.phone, error: _errors['phone']),
            const SizedBox(height: 14),
            const RvLabel('Email address'),
            RvField(controller: _email, hint: 'name@example.com', icon: LucideIcons.mail, keyboard: TextInputType.emailAddress, error: _errors['email']),
            const SizedBox(height: 14),
            const RvLabel('Notes'),
            RvField(controller: _notes, hint: 'Visible to your center only', maxLines: 3),
            const SizedBox(height: 14),
            const RvMiniNote(icon: LucideIcons.info, text: "Changes apply to your center's records. The customer's own app profile and sign-in number stay the same."),
            const SizedBox(height: 18),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              RvBtn(label: 'Cancel', color: AppColors.textSecondary, onTap: () => Navigator.of(context).pop()),
              const SizedBox(width: 10),
              RvBtn(label: 'Save changes', icon: LucideIcons.check, color: RvC.up, filled: true, onTap: _save),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _PillAction extends StatelessWidget {
  const _PillAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? AppColors.textSecondary : AppColors.textDisabled;
    return Material(
      color: Colors.white.withValues(alpha: enabled ? 0.05 : 0.02),
      borderRadius: BorderRadius.circular(30),
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: enabled ? onTap : null,
        hoverColor: Colors.white.withValues(alpha: 0.05),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: AppColors.hairlineStrong),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 8),
              Text(
                label,
                style: GoogleFonts.inter(
                  color: color,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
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
            style: GoogleFonts.inter(color: AppColors.textTertiary, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Dynamic 3-Step Add Customer Wizard Dialog (Orijinal yapı korundu)           */
/* ========================================================================== */

void _showAddCustomerWizard(BuildContext context, WidgetRef ref) {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) => _AddCustomerWizardDialog(ref: ref),
  );
}

class _AddCustomerWizardDialog extends StatefulWidget {
  const _AddCustomerWizardDialog({required this.ref});

  final WidgetRef ref;

  @override
  State<_AddCustomerWizardDialog> createState() => _AddCustomerWizardDialogState();
}

class _AddCustomerWizardDialogState extends State<_AddCustomerWizardDialog> {
  int _step = 1;
  bool _isLoading = false;

  // Step 1: Customer Info
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _emailController = TextEditingController();
  String _selectedTier = 'Bronze';
  final _pointsController = TextEditingController(text: '0');

  // Step 2: Vehicle Info
  final _brandController = TextEditingController();
  final _modelController = TextEditingController();
  final _yearController = TextEditingController(text: DateTime.now().year.toString());
  final _plateController = TextEditingController();

  // Step 3: Password / Mobile Auth
  final _passwordController = TextEditingController(text: 'Revline123!');
  bool _obscurePassword = false;

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    _emailController.dispose();
    _pointsController.dispose();
    _brandController.dispose();
    _modelController.dispose();
    _yearController.dispose();
    _plateController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _nextStep() {
    if (_step == 1) {
      if (_nameController.text.trim().isEmpty || _phoneController.text.trim().isEmpty) {
        Toast.show(context, title: 'Validation Error', message: 'Name and Phone number are required.');
        return;
      }
    } else if (_step == 2) {
      if (_brandController.text.trim().isEmpty || _modelController.text.trim().isEmpty) {
        Toast.show(context, title: 'Validation Error', message: 'Vehicle Brand and Model are required.');
        return;
      }
    }
    setState(() => _step++);
  }

  void _prevStep() {
    if (_step > 1) setState(() => _step--);
  }

  /// Müşteri uid'sini çözer: hesap bu işlemde oluşturulur ya da girilen şifreyle doğrulanır.
  /// Telefon numarası kayıtlı ama şifre yanlışsa işlem durur — başka bir müşterinin hesabına
  /// şifre doğrulanmadan bağlanılmaz / profili üzerine yazılmaz.
  Future<String> _resolveCustomerUid({
    required String email,
    required String password,
  }) async {
    FirebaseApp? secondary;
    try {
      secondary = await Firebase.initializeApp(
        name: 'revline_customer_${DateTime.now().microsecondsSinceEpoch}',
        options: Firebase.app().options,
      );
      final auth = FirebaseAuth.instanceFor(app: secondary);

      try {
        final cred = await auth.createUserWithEmailAndPassword(email: email, password: password);
        final uid = cred.user?.uid;
        await auth.signOut();
        if (uid != null) return uid;
        throw Exception('Customer account could not be created.');
      } on FirebaseAuthException catch (e) {
        if (e.code != 'email-already-in-use') {
          throw Exception(e.message ?? e.code);
        }
      }

      try {
        final cred = await auth.signInWithEmailAndPassword(email: email, password: password);
        final uid = cred.user?.uid;
        await auth.signOut();
        if (uid != null) return uid;
      } catch (_) {}

      throw Exception('This phone number is already registered with a different password.');
    } finally {
      try {
        await secondary?.delete();
      } catch (_) {}
    }
  }

  Future<void> _submitCustomer() async {
    if (_isLoading) return;

    final password = _passwordController.text.trim();
    if (password.length < 6) {
      Toast.show(context, title: 'Validation Error', message: 'Password must be at least 6 characters.');
      return;
    }

    setState(() => _isLoading = true);
    final mid = widget.ref.read(currentMerchantIdProvider);

    if (mid.isEmpty) {
      Toast.show(context, title: 'Authentication Error', message: 'No active merchant session found.');
      setState(() => _isLoading = false);
      return;
    }
    if (!AccessGuard.can(Perms.customersCreate)) {
      Toast.show(context, title: 'Access restricted', message: 'You do not have permission to perform this action.', tone: StatusTone.danger);
      setState(() => _isLoading = false);
      return;
    }

    try {
      final phoneRaw = _phoneController.text.trim().replaceAll(RegExp(r'\s+'), '');
      // S-01: müşteri uygulamasının giriş adresiyle (sign_in_screen._fakeEmail) BİREBİR aynı
      // kural: '+', boşluk ve parantez atılır. Önceden parantez atılmadığı için "(010) …" biçiminde
      // girilen numara müşteri uygulamasındaki hesapla eşleşmiyordu.
      final authEmail = '${phoneRaw.replaceAll('+', '').replaceAll(RegExp(r'[\s()]'), '')}@revline.app';

      final customerId = await _resolveCustomerUid(
        email: authEmail,
        password: password,
      );
      final now = DateTime.now().millisecondsSinceEpoch;

      final rootPath = widget.ref.read(dataRootProvider);
      final selectedBranchId = widget.ref.read(activeBranchIdProvider);
      final isSecondaryBranch = selectedBranchId != null && selectedBranchId.isNotEmpty;
      final customerRef = FirebaseDatabase.instance.ref('customers/$customerId');
      final branchCustomerRef = isSecondaryBranch
          ? FirebaseDatabase.instance.ref('$rootPath/customers/$customerId')
          : customerRef;

      final existingBranchRecord = isSecondaryBranch ? await branchCustomerRef.get() : null;
      // Şubede admin'in daha önce eklediği YEREL (bağlantısız) bir kayıt varsa eski yol aynen korunur
      // (veri taşınmaz). Yeni şube müşterileri, şube koduyla bağlanan müşterilerle aynı "bağlantı"
      // modeliyle oluşturulur: profil, araç ve sadakat customers/{uid} altında; şube düğümünde yalnızca
      // linked: true kaydı. Böylece müşteri uygulaması bu müşteriyi tanır, aracı ve şube işlerini görür.
      final legacyLocal = isSecondaryBranch &&
          existingBranchRecord?.exists == true &&
          existingBranchRecord?.child('linked').value != true;
      final linkedBranch = isSecondaryBranch && !legacyLocal;

      final profileData = {
        'name': _nameController.text.trim(),
        'phone': phoneRaw,
        'email': _emailController.text.trim(),
      };

      // M-03: customers/{uid}/profile TÜM merkezlerle (ve müşteri uygulamasıyla) paylaşılır. Mevcut
      // bir hesabın profili artık üzerine yazılmaz; yalnızca boş alanlar doldurulur.
      final existingProfile = await customerRef.child('profile').get();
      final ep = existingProfile.value is Map ? existingProfile.value as Map : const <dynamic, dynamic>{};
      final profilePatch = <String, Object?>{
        for (final e in profileData.entries)
          if ((ep[e.key]?.toString().trim() ?? '').isEmpty && e.value.isNotEmpty) e.key: e.value,
      };
      if (profilePatch.isNotEmpty) await customerRef.child('profile').update(profilePatch);
      final openingPoints = int.tryParse(_pointsController.text.trim()) ?? 0;
      var openingPointsWritten = false;

      if (linkedBranch) {
        final prevMerchant = await customerRef.child('merchants/$mid').get();
        final prevConn = await customerRef.child('connectedMerchants/$mid').get();
        final merchantExists = prevMerchant.exists && prevMerchant.value is Map;
        final hadMain = merchantExists
            ? prevMerchant.child('branchOnly').value != true
            : prevConn.value == true;
        openingPointsWritten = !merchantExists && openingPoints > 0;
        await FirebaseDatabase.instance.ref().update(<String, Object?>{
          'customers/$customerId/connectedMerchants/$mid': true,
          if (!merchantExists)
            'customers/$customerId/merchants/$mid': <String, Object?>{
              'joinedAt': now,
              'loyaltyPoints': openingPoints,
              'tier': _selectedTier,
              'totalSpend': 0.0,
              'visits': 0,
              // Yalnızca şubeye eklenen müşteri merkez listesine karışmaz (isMainBranchMember).
              if (!hadMain) 'branchOnly': true,
            },
          'customers/$customerId/branchMemberships/$mid/$selectedBranchId': true,
          if (existingBranchRecord?.exists != true)
            '$rootPath/customers/$customerId': <String, Object?>{
              'id': customerId,
              'ownerId': customerId,
              'linked': true,
              'source': 'admin',
              'name': _nameController.text.trim(),
              'phone': phoneRaw,
              'email': _emailController.text.trim(),
              'createdAt': ServerValue.timestamp,
              'joinedAt': now,
            },
        });
      } else {
        if (isSecondaryBranch) {
          await branchCustomerRef.child('profile').update(profileData);
        }
        await branchCustomerRef.update({
          'id': customerId,
          'name': _nameController.text.trim(),
          'phone': phoneRaw,
          'email': _emailController.text.trim(),
          'ownerId': customerId,
          'createdAt': ServerValue.timestamp,
        });

        if (isSecondaryBranch) {
          final mainMembership = await customerRef.child('connectedMerchants/$mid').get();
          final legacyMembership = await customerRef.child('merchants/$mid').get();
          if (!mainMembership.exists && !legacyMembership.exists) {
            await customerRef.child('connectedMerchants/$mid').set(false);
          }
          await customerRef.child('branchMemberships/$mid/$selectedBranchId').set(true);
        } else {
          await customerRef.child('connectedMerchants/$mid').set(true);
        }

        if (!isSecondaryBranch) {
          final existingMerchantData = await customerRef.child('merchants/$mid').get();
          if (!existingMerchantData.exists) {
            openingPointsWritten = openingPoints > 0;
            await customerRef.child('merchants/$mid').set({
              'joinedAt': now,
              'loyaltyPoints': openingPoints,
              'tier': _selectedTier,
              'totalSpend': 0.0,
              'visits': 0,
            });
          }
        }
      }

      // Bağlantı modelindeki (veya müşteri uygulamasından şubeye bağlanmış) müşterinin araçları
      // customers/{uid} altında; yalnızca eski yerel şube kayıtlarınınki şube düğümünde.
      final vehiclesRoot = legacyLocal ? branchCustomerRef : customerRef;

      // M-03: Açılış puanı da bir puan hareketi olarak kaydedilir (Loyalty geçmişi ile bakiye tutarlı).
      if (openingPointsWritten) {
        try {
          final logRef = FirebaseDatabase.instance.ref('$rootPath/loyaltyLog').push();
          await logRef.set(<String, Object?>{
            'customerId': customerId,
            'customerName': _nameController.text.trim(),
            'delta': openingPoints,
            'reason': 'Opening balance',
            'type': 'adjust',
            'balanceAfter': openingPoints,
            'at': ServerValue.timestamp,
          });
        } catch (_) {}
      }

      // C-01: merkezin üye indeksi (müşteri listesi bu indeksten okunur).
      await addToMemberIndex(mid, customerId);
      // Daha önce listeden kaldırılmışsa yeniden ekleme onu aktif listeye döndürür.
      await widget.ref.read(customerActionsProvider).reactivateOnAdd(customerId);

      // M-03: Aynı plakalı araç zaten kayıtlıysa ikinci kopya oluşturulmaz.
      String normPlate(String v) => v.toUpperCase().replaceAll(RegExp(r'[\s\-_.·]'), '');
      final plateKey = normPlate(_plateController.text.trim());
      var duplicateVehicle = false;
      if (plateKey.isNotEmpty) {
        try {
          final vs = await vehiclesRoot.child('vehicles').get();
          final vv = vs.value;
          if (vv is Map) {
            duplicateVehicle = vv.values.any((x) => x is Map && normPlate(x['plate']?.toString() ?? '') == plateKey);
          }
        } catch (_) {}
      }
      if (duplicateVehicle) {
        if (!mounted) return;
        final addedName = _nameController.text.trim();
        Navigator.of(context).pop();
        Toast.show(context, title: 'Customer Created', message: '$addedName added. The vehicle with this plate was already registered.');
        return;
      }
      final vehicleId = vehiclesRoot.child('vehicles').push().key!;
      final vehicleData = {
        'id': vehicleId,
        'ownerId': customerId,
        'ownerName': _nameController.text.trim(),
        'brand': _brandController.text.trim(),
        'make': _brandController.text.trim(),
        'model': _modelController.text.trim(),
        'year': int.tryParse(_yearController.text.trim()) ?? DateTime.now().year,
        'plate': _plateController.text.trim(),
        'mileage': 0,
        'status': 'Ready',
      };

      await vehiclesRoot.child('vehicles/$vehicleId').set(vehicleData);

      if (!mounted) return;
      final addedName = _nameController.text.trim();
      Navigator.of(context).pop();
      Toast.show(context, title: 'Customer Created', message: '$addedName added successfully!');
    } catch (e) {
      if (!mounted) return;
      Toast.show(
        context,
        title: 'Creation Failed',
        message: e.toString().replaceFirst('Exception: ', ''),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stepTitle = _stepTitle();
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: Container(
        width: 520,
        decoration: BoxDecoration(
          color: const Color(0xFF0F141C),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.hairlineStrong),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 30,
              spreadRadius: 5,
            )
          ],
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Add New Customer',
                          style: GoogleFonts.outfit(
                            color: AppColors.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Step $_step of 3 · $stepTitle',
                          style: GoogleFonts.inter(
                            color: AppColors.aurum,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, color: AppColors.textTertiary, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    for (int i = 1; i <= 3; i++)
                      Expanded(
                        child: Container(
                          height: 4,
                          margin: EdgeInsets.only(right: i == 3 ? 0 : 8),
                          decoration: BoxDecoration(
                            color: i <= _step ? AppColors.aurum : AppColors.hairline,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                if (_step == 1) _buildStep1(),
                if (_step == 2) _buildStep2(),
                if (_step == 3) _buildStep3(),
                const SizedBox(height: 28),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (_step > 1)
                      PremiumButton(
                        label: 'Back',
                        kind: ButtonKind.outline,
                        dense: true,
                        onTap: _prevStep,
                      )
                    else
                      const SizedBox.shrink(),
                    Row(
                      children: [
                        PremiumButton(
                          label: 'Cancel',
                          kind: ButtonKind.ghost,
                          dense: true,
                          onTap: () => Navigator.of(context).pop(),
                        ),
                        const SizedBox(width: 10),
                        if (_step < 3)
                          PremiumButton(
                            label: 'Next Step',
                            dense: true,
                            onTap: _nextStep,
                          )
                        else
                          PremiumButton(
                            label: _isLoading ? 'Saving...' : 'Create Customer',
                            dense: true,
                            onTap: _isLoading ? () {} : _submitCustomer,
                          ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _stepTitle() => switch (_step) {
    1 => 'Personal Information',
    2 => 'Vehicle Details',
    _ => 'Mobile Password & Credentials',
  };

  Widget _buildStep1() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel('FULL NAME *'),
        const SizedBox(height: 6),
        _inputField(_nameController, 'e.g. Fahd Ehab', LucideIcons.user),
        const SizedBox(height: 16),
        _fieldLabel('PHONE NUMBER *'),
        const SizedBox(height: 6),
        _inputField(_phoneController, 'e.g. +201000000000', LucideIcons.phone, keyboardType: TextInputType.phone),
        const SizedBox(height: 16),
        _fieldLabel('EMAIL ADDRESS (OPTIONAL)'),
        const SizedBox(height: 6),
        _inputField(_emailController, 'e.g. fahd@revline.app', LucideIcons.mail, keyboardType: TextInputType.emailAddress),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('CUSTOMER TIER'),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _selectedTier,
                        isExpanded: true,
                        dropdownColor: const Color(0xFF141923),
                        style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 13),
                        items: ['Bronze', 'Silver', 'Gold', 'Platinum'].map((t) {
                          return DropdownMenuItem(value: t, child: Text(t));
                        }).toList(),
                        onChanged: (v) => setState(() => _selectedTier = v ?? 'Bronze'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('INITIAL POINTS'),
                  const SizedBox(height: 6),
                  _inputField(_pointsController, '0', LucideIcons.award, keyboardType: TextInputType.number),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStep2() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('BRAND *'),
                  const SizedBox(height: 6),
                  _inputField(_brandController, 'e.g. Audi', LucideIcons.car),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('MODEL *'),
                  const SizedBox(height: 6),
                  _inputField(_modelController, 'e.g. A5', LucideIcons.tag),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('MANUFACTURING YEAR'),
                  const SizedBox(height: 6),
                  _inputField(_yearController, '2025', LucideIcons.calendar, keyboardType: TextInputType.number),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _fieldLabel('PLATE NUMBER'),
                  const SizedBox(height: 6),
                  _inputField(_plateController, 'e.g. EGY 9999', LucideIcons.shieldCheck),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStep3() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel('CUSTOMER MOBILE PASSWORD'),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.hairline),
          ),
          child: TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            style: GoogleFonts.jetBrainsMono(color: AppColors.aurum, fontSize: 14, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              prefixIcon: const Icon(LucideIcons.key, size: 16, color: AppColors.aurum),
              suffixIcon: IconButton(
                icon: Icon(_obscurePassword ? LucideIcons.eyeOff : LucideIcons.eye, size: 16, color: AppColors.textTertiary),
                onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
              ),
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
          ),
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.aurum.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.aurlineSafe),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.info, size: 16, color: AppColors.aurum),
                  const SizedBox(width: 8),
                  Text(
                    'Mobile Application Access',
                    style: GoogleFonts.outfit(color: AppColors.aurum, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Provide this temporary password to the customer. They can log in to the Revline mobile application using their phone number.',
                style: GoogleFonts.inter(color: AppColors.textSecondary, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _fieldLabel(String label) {
    return Text(
      label,
      style: GoogleFonts.jetBrainsMono(
        color: AppColors.textTertiary,
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.8,
      ),
    );
  }

  Widget _inputField(
      TextEditingController controller,
      String hint,
      IconData icon, {
        TextInputType keyboardType = TextInputType.text,
      }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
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

extension _AurumBorderExt on AppColors {
  static Color get aurlineSafe => AppColors.aurum.withValues(alpha: 0.2);
}
