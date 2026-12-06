import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../../core/animations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils.dart';
import '../../../providers/dashboard_providers.dart';
import '../../../providers/provider1.dart' as branch_scope;
import '../../../shared/animations/animated_counter.dart';
import '../../../shared/widgets/glow_badge.dart';
import '../../../shared/widgets/kit.dart';
import '../../../shared/widgets/premium_card.dart';
import '../../../data/models/dashboard_models.dart';
import '../../../core/i18n/i18n.dart';

/* ========================================================================== */
/* KPI card                                                                   */
/* ========================================================================== */

class KpiCard extends StatefulWidget {
  const KpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.suffix,
    required this.delta,
    required this.icon,
    this.unit,
    this.compactValue = false,
    this.spark = const [],
    this.accent = AppColors.aurum,
    this.footer,
    this.inverse = false,
  });

  final String label;
  final num value;
  final String suffix;
  final double delta;
  final IconData icon;
  final String? unit;
  final bool compactValue;
  final List<double> spark;
  final Color accent;
  final String? footer;
  final bool inverse;

  @override
  State<KpiCard> createState() => _KpiCardState();
}

class _KpiCardState extends State<KpiCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: PremiumCard(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        glow: widget.accent,
        tilt: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: widget.accent.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: widget.accent.withValues(alpha: 0.2)),
                  ),
                  child: Icon(widget.icon, size: 14, color: widget.accent),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.label.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      textStyle: AppTextStyles.micro.copyWith(
                          fontSize: 9,
                          letterSpacing: 1.2,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textTertiary),
                    ),
                  ),
                ),
                DeltaChip(value: widget.delta, inverse: widget.inverse),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Flexible(
                  child: AnimatedCounter(
                    value: widget.value,
                    suffix: widget.suffix,
                    compact: widget.compactValue,
                    style: GoogleFonts.outfit(
                      textStyle: AppTextStyles.metric.copyWith(
                        fontSize: 30,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                ),
                if (widget.unit != null) ...[
                  const SizedBox(width: 6),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      widget.unit!,
                      style: GoogleFonts.jetBrainsMono(
                        textStyle: AppTextStyles.monoSmall.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                            color: AppColors.textTertiary),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            SizedBox(
              height: 30,
              child: widget.spark.isEmpty
                  ? const SizedBox.shrink()
                  : CustomPaint(
                painter: _SparkPainter(widget.spark, widget.accent, _hover),
                size: Size.infinite,
              ),
            ),
            if (widget.footer != null) ...[
              const SizedBox(height: 10),
              Text(
                widget.footer!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  textStyle: AppTextStyles.micro.copyWith(
                      fontSize: 9.5,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textDisabled),
                ),
              ),
            ],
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
    final range = (maxV - minV) == 0 ? 1 : (maxV - minV);

    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * (i / (values.length - 1));
      final y = size.height - ((values[i] - minV) / range) * (size.height - 4) - 2;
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
            color.withValues(alpha: hover ? 0.25 : 0.15),
            color.withValues(alpha: 0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: hover ? 0.95 : 0.7),
    );

    final lastX = size.width;
    final lastY = size.height - ((values.last - minV) / range) * (size.height - 4) - 2;
    canvas.drawCircle(Offset(lastX - 1.5, lastY), 2.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkPainter old) =>
      old.hover != hover || old.values != values;
}

/* ========================================================================== */
/* Revenue chart                                                              */
/* ========================================================================== */

class RevenueChart extends ConsumerStatefulWidget {
  const RevenueChart({super.key});

  @override
  ConsumerState<RevenueChart> createState() => _RevenueChartState();
}

class _RevenueChartState extends ConsumerState<RevenueChart> {
  int? _touched;

  @override
  Widget build(BuildContext context) {
    final series = ref.watch(dashboardRevenueChartProvider);
    final isEmpty = series.every((p) => p.revenue == 0 && p.jobs == 0);

    final spots = [
      for (var i = 0; i < series.length; i++)
        FlSpot(i.toDouble(), series[i].revenue / 1000),
    ];
    final maxRaw = series.map((e) => e.revenue).fold<double>(0, (a, b) => math.max(a, b));
    final maxY = (maxRaw / 1000) * 1.25 + 1;
    final maxJobs = series.map((e) => e.jobs).fold<int>(0, (a, b) => math.max(a, b));
    final jobsScale = maxJobs == 0 ? 0.0 : (maxY * 0.55) / maxJobs;
    final totalRevenue = series.fold<double>(0, (s, p) => s + p.revenue);

    return PremiumCard(
      padding: const EdgeInsets.fromLTRB(22, 20, 20, 16),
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
                  Text('REVENUE · 7 DAYS',
                      style: GoogleFonts.inter(
                        textStyle: AppTextStyles.eyebrow.copyWith(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                            color: AppColors.textTertiary),
                      )),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedCounter(
                        value: totalRevenue,
                        currency: 'EGP',
                        compact: true,
                        style: GoogleFonts.outfit(
                          textStyle: AppTextStyles.metric.copyWith(
                              fontSize: 26, fontWeight: FontWeight.w500),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Padding(
                        padding: EdgeInsets.only(bottom: 3),
                        child: DeltaChip(value: 11.1, label: 'vs last wk'),
                      ),
                    ],
                  ),
                ],
              ),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: const [
                  _LegendDot(color: AppColors.aurum, label: 'Revenue'),
                  _LegendDot(color: AppColors.plasma, label: 'Jobs'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: EmptyState(
                title: 'No completed jobs yet',
                message: 'Revenue appears here as soon as a job is closed.',
                compact: true,
              ),
            )
          else
            SizedBox(
              height: 210,
              child: LineChart(
                LineChartData(
                  minY: 0,
                  maxY: maxY,
                  clipData: const FlClipData(top: true, bottom: true, left: true, right: true),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: maxY / 4,
                    getDrawingHorizontalLine: (v) =>
                    const FlLine(color: AppColors.hairline, strokeWidth: 1),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 42,
                        interval: maxY / 4,
                        getTitlesWidget: (v, meta) => Text(
                          Fmt.compact(v * 1000),
                          style: GoogleFonts.jetBrainsMono(
                            textStyle: AppTextStyles.monoSmall.copyWith(
                                fontSize: 9, color: AppColors.textDisabled),
                          ),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 28,
                        interval: 1,
                        getTitlesWidget: (v, meta) {
                          final i = v.round();
                          if (i < 0 || i >= series.length) return const SizedBox.shrink();
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              series[i].label.toUpperCase(),
                              style: GoogleFonts.inter(
                                textStyle: AppTextStyles.monoSmall.copyWith(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w500,
                                  color: i == _touched ? AppColors.aurum : AppColors.textTertiary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  lineTouchData: LineTouchData(
                    enabled: true,
                    touchCallback: (event, response) {
                      setState(() => _touched = response?.lineBarSpots?.first.spotIndex);
                    },
                    getTouchedSpotIndicator: (bar, indexes) => [
                      for (final _ in indexes)
                        TouchedSpotIndicatorData(
                          FlLine(
                              color: AppColors.aurum.withValues(alpha: 0.4),
                              strokeWidth: 1.5,
                              dashArray: [4, 4]),
                          FlDotData(
                            getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
                              radius: 4,
                              color: AppColors.aurum,
                              strokeWidth: 2,
                              strokeColor: const Color(0xFF0A0C11),
                            ),
                          ),
                        ),
                    ],
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipColor: (_) => AppColors.slateLight,
                      getTooltipItems: (spots) => [
                        for (final s in spots)
                          LineTooltipItem(
                            Fmt.egp(s.y * 1000),
                            GoogleFonts.jetBrainsMono(
                              textStyle: AppTextStyles.mono.copyWith(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.aurumSoft),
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
                      color: AppColors.aurum,
                      barWidth: 2.5,
                      dotData: const FlDotData(show: false),
                      belowBarData: BarAreaData(
                        show: true,
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            AppColors.aurum.withValues(alpha: 0.25),
                            AppColors.aurum.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                    LineChartBarData(
                      spots: [
                        for (var i = 0; i < series.length; i++)
                          FlSpot(i.toDouble(), series[i].jobs * jobsScale),
                      ],
                      isCurved: true,
                      curveSmoothness: 0.35,
                      color: AppColors.plasma.withValues(alpha: 0.65),
                      barWidth: 1.5,
                      dashArray: [5, 5],
                      dotData: const FlDotData(show: false),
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
            decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 8),
        Text(label,
            style: GoogleFonts.inter(
              textStyle: AppTextStyles.micro.copyWith(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textSecondary),
            )),
      ],
    );
  }
}

/* ========================================================================== */
/* Service mix                                                                */
/* ========================================================================== */

class ServicePieChart extends ConsumerStatefulWidget {
  const ServicePieChart({super.key});

  @override
  ConsumerState<ServicePieChart> createState() => _ServicePieChartState();
}

class _ServicePieChartState extends ConsumerState<ServicePieChart> {
  int _touched = -1;

  static const _palette = [
    AppColors.aurum,
    AppColors.plasma,
    AppColors.jade,
    AppColors.cyan,
    AppColors.amber,
    Color(0xFF8E7A5E),
  ];

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(dashboardServiceMixProvider);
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
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                          color: _palette[i % _palette.length],
                          shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        entries[i].name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          textStyle: AppTextStyles.micro.copyWith(
                            fontSize: 10.5,
                            fontWeight: _touched == i ? FontWeight.w600 : FontWeight.w500,
                            color: _touched == i ? AppColors.textPrimary : AppColors.textTertiary,
                          ),
                        ),
                      ),
                    ),
                    Text(
                      total == 0 ? '0%' : '${((entries[i].count / total) * 100).round()}%',
                      style: GoogleFonts.jetBrainsMono(
                        textStyle: AppTextStyles.monoSmall.copyWith(
                            fontSize: 10, color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }

    return PremiumCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('SERVICE MIX',
              style: GoogleFonts.inter(
                textStyle: AppTextStyles.eyebrow.copyWith(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.2,
                    color: AppColors.textTertiary),
              )),
          const SizedBox(height: 8),
          Text('$jobCount jobs this month',
              style: GoogleFonts.outfit(
                textStyle: AppTextStyles.metric.copyWith(
                    fontSize: 22, fontWeight: FontWeight.w500),
              )),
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
                final isNarrow = constraints.maxWidth < 280;
                final chart = SizedBox(
                  width: 140,
                  height: 140,
                  child: PieChart(
                    PieChartData(
                      sectionsSpace: 3,
                      centerSpaceRadius: 36,
                      startDegreeOffset: -90,
                      pieTouchData: PieTouchData(
                        enabled: true,
                        touchCallback: (event, response) {
                          setState(() => _touched = response?.touchedSection?.touchedSectionIndex ?? -1);
                        },
                      ),
                      sections: [
                        for (var i = 0; i < entries.length; i++)
                          PieChartSectionData(
                            value: entries[i].count,
                            color: _palette[i % _palette.length],
                            radius: _touched == i ? 24 : 16,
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
                      const SizedBox(height: 20),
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
/* Branch comparison                                                          */
/* ========================================================================== */

class BranchBars extends ConsumerWidget {
  const BranchBars({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(dashboardBranchPerfProvider).asData?.value ?? const <BranchSlice>[];
    final max = data.isEmpty ? 0.0 : data.map((e) => e.revenue).reduce(math.max);

    return PremiumCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('BRANCH COMPARISON',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      textStyle: AppTextStyles.eyebrow.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                          color: AppColors.textTertiary),
                    )),
              ),
              const SizedBox(width: 8),
              Text(Fmt.monthShort(DateTime.now()),
                  style: GoogleFonts.inter(
                    textStyle: AppTextStyles.monoSmall.copyWith(
                        fontSize: 10, fontWeight: FontWeight.w600),
                  )),
            ],
          ),
          const SizedBox(height: 22),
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
            for (var i = 0; i < data.length; i++)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => ref.read(branch_scope.activeBranchIdProvider.notifier).state = data[i].id,
                child: Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(data[i].name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                textStyle: AppTextStyles.body.copyWith(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textSecondary),
                              )),
                        ),
                        const SizedBox(width: 8),
                        Text(Fmt.egp(data[i].revenue, symbol: false),
                            style: GoogleFonts.jetBrainsMono(
                              textStyle: AppTextStyles.monoSmall.copyWith(
                                  fontSize: 10, fontWeight: FontWeight.w600),
                            )),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: TweenAnimationBuilder<double>(
                        key: ValueKey('${data[i].name}_${data[i].revenue}'),
                        tween: Tween(begin: 0, end: max == 0 ? 0 : data[i].revenue / max),
                        duration: const Duration(milliseconds: 1100),
                        curve: Motion.out,
                        builder: (context, t, _) => LinearProgressIndicator(
                          value: t,
                          minHeight: 6,
                          backgroundColor: AppColors.hairline,
                          valueColor: AlwaysStoppedAnimation(
                            i == 0 ? AppColors.aurum : AppColors.aurum.withValues(alpha: 0.4),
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
    );
  }
}

/* ========================================================================== */
/* Activity timeline                                                          */
/* ========================================================================== */

class ActivityTimeline extends ConsumerWidget {
  const ActivityTimeline({super.key, this.limit = 7});
  final int limit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(dashboardActivityProvider).take(limit).toList();

    return PremiumCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('ACTIVITY',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      textStyle: AppTextStyles.eyebrow.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                          color: AppColors.textTertiary),
                    )),
              ),
              const SizedBox(width: 8),
              const PulsingDot(color: AppColors.jade, size: 6),
              const SizedBox(width: 6),
              Text('live',
                  style: GoogleFonts.jetBrainsMono(
                    textStyle: AppTextStyles.monoSmall.copyWith(
                        fontSize: 9, fontWeight: FontWeight.w600, color: AppColors.jade),
                  )),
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
            for (var i = 0; i < items.length; i++)
              Stack(
                children: [
                  if (i != items.length - 1)
                    PositionedDirectional(
                      start: 3.5,
                      top: 14,
                      bottom: 0,
                      child: Container(width: 1, color: AppColors.hairline),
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
                          color: _tone(items[i].tone),
                          boxShadow: [
                            BoxShadow(
                                color: _tone(items[i].tone).withValues(alpha: 0.5),
                                blurRadius: 8),
                          ],
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 18),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(items[i].title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.inter(
                                          textStyle: AppTextStyles.bodyStrong.copyWith(
                                              fontSize: 12, fontWeight: FontWeight.w600),
                                        )),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(Fmt.ago(items[i].at),
                                      style: GoogleFonts.jetBrainsMono(
                                        textStyle: AppTextStyles.monoSmall.copyWith(
                                            fontSize: 9, color: AppColors.textDisabled),
                                      )),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(items[i].subtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    textStyle: AppTextStyles.micro.copyWith(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w400,
                                        color: AppColors.textTertiary,
                                        height: 1.4),
                                  )),
                            ],
                          ),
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

  Color _tone(String key) => switch (key) {
    'jade' => AppColors.jade,
    'aurum' => AppColors.aurum,
    'plasma' => AppColors.plasma,
    'cyan' => AppColors.cyan,
    'crimson' => AppColors.crimson,
    _ => AppColors.textTertiary,
  };
}

/* ========================================================================== */
/* Live summary (On the floor)                                                */
/* ========================================================================== */

class LiveSummary extends ConsumerWidget {
  const LiveSummary({super.key});

  static const _colors = [
    AppColors.cyan,
    AppColors.plasma,
    AppColors.aurum,
    AppColors.jade,
    AppColors.textSecondary,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stages = ref.watch(dashboardStageCountsProvider);
    final total = stages.fold<int>(0, (s, e) => s + e.count);

    return PremiumCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('ON THE FLOOR',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      textStyle: AppTextStyles.eyebrow.copyWith(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                          color: AppColors.textTertiary),
                    )),
              ),
              const SizedBox(width: 8),
              Text('$total vehicles',
                  style: GoogleFonts.inter(
                    textStyle: AppTextStyles.monoSmall.copyWith(
                        fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                  )),
            ],
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < stages.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                        color: _colors[i], shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(stages[i].label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          textStyle: AppTextStyles.small.copyWith(
                              fontSize: 11.5, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
                        )),
                  ),
                  Text('${stages[i].count}',
                      style: GoogleFonts.jetBrainsMono(
                        textStyle: AppTextStyles.mono.copyWith(
                            fontSize: 11.5, fontWeight: FontWeight.w600),
                      )),
                  const SizedBox(width: 4),
                  Text('cars',
                      style: GoogleFonts.inter(
                        textStyle: AppTextStyles.micro.copyWith(
                            fontSize: 9.5, fontWeight: FontWeight.w500, color: AppColors.textDisabled),
                      )),
                ],
              ),
            ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: total == 0
                ? Container(height: 5, color: AppColors.hairline)
                : Row(
              children: [
                for (var i = 0; i < stages.length; i++)
                  if (stages[i].count > 0)
                    Expanded(
                      flex: stages[i].count,
                      child: Container(
                          height: 5,
                          color: _colors[i].withValues(alpha: 0.85)),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}