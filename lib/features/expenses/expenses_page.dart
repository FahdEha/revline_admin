// lib/features/expenses/expenses_page.dart
//
// Expenses — merkezin tüm işletme giderleri. Veri: {dataRoot}/expenses (aktif şube).
// Personel maaş / prim / avans giderleri Staff modülünden deterministik kimlikle gelir ve burada
// salt okunur gösterilir (çift kayıt ve elle bozulma engellenir).

import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/file_download.dart';
import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/finance_models.dart';
import '../../providers/finance_providers.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/rv_kit.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';

// ───────────────────────── Shared helpers (Staff + Reports da kullanır) ─────────────────────────

String rvMoney(double v) {
  final cents = toCents(v);
  return Fmt.egp(v, decimals: cents % 100 == 0 ? 0 : 2);
}

IconData expenseCategoryIcon(String key) => switch (key) {
      ExpenseCategories.salaries => LucideIcons.wallet,
      ExpenseCategories.staffBonuses => LucideIcons.award,
      ExpenseCategories.staffAdvances => LucideIcons.banknote,
      ExpenseCategories.staffAdjustments => LucideIcons.slidersHorizontal,
      'rent' => LucideIcons.building,
      'electricity' => LucideIcons.zap,
      'water' => LucideIcons.droplets,
      'internet' => LucideIcons.wifi,
      'equipment' => LucideIcons.wrench,
      'maintenance' => LucideIcons.hammer,
      'cleaning' => LucideIcons.sparkles,
      'office' => LucideIcons.paperclip,
      'fuel' => LucideIcons.fuel,
      'marketing' => LucideIcons.megaphone,
      'software' => LucideIcons.monitor,
      'taxes' => LucideIcons.landmark,
      'bank_fees' => LucideIcons.creditCard,
      'suppliers' => LucideIcons.truck,
      ExpenseCategories.stockPurchases => LucideIcons.package,
      _ => LucideIcons.receipt,
    };

Color expenseCategoryColor(String key) {
  final i = ExpenseCategories.all.indexWhere((c) => c.key == key);
  return RvC.chart[(i < 0 ? 0 : i) % RvC.chart.length];
}

class StatusLook {
  const StatusLook(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

StatusLook expenseStatusLook(AppExpense e) {
  if (e.isVoid) return const StatusLook('Voided', Color(0xFF8E8B95), LucideIcons.ban);
  switch (e.status) {
    case ExpenseStatus.paid:
      return const StatusLook('Paid', RvC.mint, LucideIcons.checkCircle2);
    case ExpenseStatus.partial:
      return const StatusLook('Partially paid', RvC.sky, LucideIcons.pieChart);
    default:
      return e.isOverdue ? const StatusLook('Overdue', RvC.down, LucideIcons.alertCircle) : const StatusLook('Unpaid', RvC.amber, LucideIcons.clock);
  }
}

String paymentMethodLabel(String m) => switch (m) {
      'cash' => 'Cash',
      'bank' => 'Bank transfer',
      'instapay' => 'InstaPay',
      'card' => 'Card',
      'cheque' => 'Cheque',
      'wallet' => 'Mobile wallet',
      '' => 'Not specified',
      _ => m,
    };

const expensePresets = ['this_week', 'this_month', 'last_month', 'last_30', 'this_year', 'all', 'custom'];
const expensePresetLabels = {
  'this_week': 'This week',
  'this_month': 'This month',
  'last_month': 'Last month',
  'last_30': 'Last 30 days',
  'this_year': 'This year',
  'all': 'All time',
  'custom': 'Custom',
};

/// Dönemi gün / hafta / ay kovalarına böler.
List<({String label, int from, int to})> bucketsFor(DateSpan span, List<int> dataDates) {
  var from = span.fromMs;
  var to = span.toMs;
  if (from == 0) {
    if (dataDates.isEmpty) return const [];
    from = dataDates.reduce(math.min);
    final n = DateTime.now();
    to = DateTime(n.year, n.month, n.day + 1).millisecondsSinceEpoch;
  }
  final a = DateTime.fromMillisecondsSinceEpoch(from);
  final b = DateTime.fromMillisecondsSinceEpoch(to);
  final days = b.difference(a).inDays;
  final out = <({String label, int from, int to})>[];
  const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  if (days <= 31) {
    for (var d = DateTime(a.year, a.month, a.day); d.isBefore(b); d = DateTime(d.year, d.month, d.day + 1)) {
      final e = DateTime(d.year, d.month, d.day + 1);
      out.add((label: '${d.day}', from: d.millisecondsSinceEpoch, to: e.millisecondsSinceEpoch));
    }
  } else if (days <= 120) {
    for (var d = DateTime(a.year, a.month, a.day); d.isBefore(b); d = DateTime(d.year, d.month, d.day + 7)) {
      final e = DateTime(d.year, d.month, d.day + 7);
      out.add((label: '${d.day} ${mo[d.month - 1]}', from: d.millisecondsSinceEpoch, to: math.min(e.millisecondsSinceEpoch, to)));
    }
  } else {
    var d = DateTime(a.year, a.month, 1);
    while (d.isBefore(b)) {
      final e = DateTime(d.year, d.month + 1, 1);
      out.add((label: mo[d.month - 1], from: math.max(d.millisecondsSinceEpoch, from), to: math.min(e.millisecondsSinceEpoch, to)));
      d = e;
    }
    if (out.length > 24) return out.sublist(out.length - 24);
  }
  return out;
}

// ───────────────────────── Page ─────────────────────────

class ExpensesPage extends ConsumerStatefulWidget {
  const ExpensesPage({super.key});
  @override
  ConsumerState<ExpensesPage> createState() => _ExpensesPageState();
}

class _ExpensesPageState extends ConsumerState<ExpensesPage> {
  String _query = '';
  String _status = 'all';
  String _category = 'all';
  String _sort = 'new';
  String _preset = 'this_month';
  DateTimeRange? _custom;
  int _limit = 30;
  final _searchCtl = TextEditingController();

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  DateSpan get _span => spanForPreset(_preset, DateTime.now(), customFrom: _custom?.start, customTo: _custom?.end);

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 6),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _custom ?? DateTimeRange(start: DateTime(now.year, now.month, 1), end: now),
      helpText: tr('Expense period'),
    );
    if (r != null && mounted) {
      setState(() {
        _custom = r;
        _preset = 'custom';
        _limit = 30;
      });
    }
  }

  void _export(List<AppExpense> list) {
    if (list.isEmpty) {
      Toast.show(context, title: 'Nothing to export', message: tr('There are no expenses in this view.'), tone: StatusTone.warning);
      return;
    }
    String cell(Object? v) {
      var s = v?.toString() ?? '';
      if (s.startsWith('=') || s.startsWith('@') || s.startsWith('+') || s.startsWith('-')) s = "'$s";
      return '"${s.replaceAll('"', '""')}"';
    }

    final rows = <List<Object?>>[
      ['Date', 'Title', 'Category', 'Payee', 'Amount', 'Paid', 'Outstanding', 'Status', 'Currency', 'Method', 'Due date', 'Reference', 'Approved', 'Source', 'Created by', 'Notes'],
      for (final e in list)
        [
          rvDateMs(e.date),
          e.title,
          ExpenseCategories.of(e.category).label,
          e.payee,
          e.amount.toStringAsFixed(2),
          e.paidAmount.toStringAsFixed(2),
          e.outstanding.toStringAsFixed(2),
          e.isVoid ? 'void' : e.status,
          e.currency,
          e.method,
          e.dueDate > 0 ? rvDateMs(e.dueDate) : '',
          e.reference,
          e.approved ? 'yes' : 'pending',
          e.source,
          e.createdByName,
          e.notes,
        ],
    ];
    final csv = rows.map((r) => r.map(cell).join(',')).join('\r\n');
    final n = DateTime.now();
    try {
      downloadTextFile(fileName: 'expenses_${n.year}${n.month.toString().padLeft(2, '0')}${n.day.toString().padLeft(2, '0')}.csv', content: csv);
      Toast.show(context, title: 'Export ready', message: '${list.length} ${tr('expenses exported.')}');
    } catch (e) {
      Toast.show(context, title: 'Export failed', message: '$e', tone: StatusTone.warning);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = ref.watch(accessScopeProvider);
    final async = ref.watch(expensesProvider);
    final all = async.asData?.value;
    final sensitive = scope.can(Perms.financeSensitive);

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: RvBackdrop()),
        PageBody(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 8),
            RvHero(
              eyebrow: 'OPERATING COSTS',
              title: 'Expenses',
              subtitle: 'Every cost of running the center — paid, partially paid and outstanding',
              actions: [
                if (scope.can(Perms.expensesExport))
                  RvBarButton(icon: LucideIcons.download, label: 'Export CSV', soft: true, onTap: () => _export(_filtered(all ?? const []))),
                if (scope.can(Perms.expensesCreate)) RvPrimaryButton(icon: LucideIcons.plus, label: 'New expense', onTap: () => showExpenseEditor(context)),
              ],
            ),
            const SizedBox(height: 26),
            if (all == null)
              (async.hasError ? RvErrorBox(title: tr('Could not load expenses.'), message: '${async.error}') : const RvSkeleton())
            else
              ..._content(all, sensitive, scope),
          ]),
        ),
      ],
    );
  }

  List<AppExpense> _inPeriod(List<AppExpense> all) {
    final span = _span;
    return all.where((e) => span.has(e.date)).toList();
  }

  List<AppExpense> _filtered(List<AppExpense> all) {
    final list = _inPeriod(all).where((e) {
      if (!expenseMatches(e, _query)) return false;
      if (_category != 'all' && e.category != _category) return false;
      switch (_status) {
        case 'paid':
          return !e.isVoid && e.status == ExpenseStatus.paid;
        case 'partial':
          return !e.isVoid && e.status == ExpenseStatus.partial;
        case 'unpaid':
          return !e.isVoid && e.status == ExpenseStatus.unpaid;
        case 'pending':
          return !e.isVoid && !e.approved;
        case 'void':
          return e.isVoid;
        default:
          return !e.isVoid;
      }
    }).toList();
    list.sort((a, b) {
      switch (_sort) {
        case 'amount':
          return b.amount.compareTo(a.amount);
        case 'due':
          final ad = a.dueDate == 0 ? 1 << 50 : a.dueDate;
          final bd = b.dueDate == 0 ? 1 << 50 : b.dueDate;
          return ad.compareTo(bd);
        case 'outstanding':
          return b.outstanding.compareTo(a.outstanding);
        default:
          final c = b.date.compareTo(a.date);
          return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
      }
    });
    return list;
  }

  List<Widget> _content(List<AppExpense> all, bool sensitive, AccessScope scope) {
    final span = _span;
    final periodList = _inPeriod(all);
    final sum = summarizeExpenses(periodList);
    final filtered = _filtered(all);
    final shown = filtered.take(_limit).toList();
    final buckets = bucketsFor(span, [for (final e in all) if (!e.isVoid) e.date]);
    final trend = [
      for (final b in buckets)
        () {
          final s = summarizeExpenses(periodList, fromMs: b.from, toMs: b.to);
          return RvBarDatum(b.label, s.total, s.paid);
        }(),
    ];
    final totalSeries = [for (final d in trend) d.a];
    final paidSeries = [for (final d in trend) d.b];

    int count(String s) {
      final base = periodList.where((e) => expenseMatches(e, _query) && (_category == 'all' || e.category == _category));
      switch (s) {
        case 'paid':
          return base.where((e) => !e.isVoid && e.status == ExpenseStatus.paid).length;
        case 'partial':
          return base.where((e) => !e.isVoid && e.status == ExpenseStatus.partial).length;
        case 'unpaid':
          return base.where((e) => !e.isVoid && e.status == ExpenseStatus.unpaid).length;
        case 'pending':
          return base.where((e) => !e.isVoid && !e.approved).length;
        case 'void':
          return base.where((e) => e.isVoid).length;
        default:
          return base.where((e) => !e.isVoid).length;
      }
    }

    const statuses = ['all', 'paid', 'partial', 'unpaid', 'pending', 'void'];

    return [
      // ── Period presets
      Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (var i = 0; i < expensePresets.length; i++)
          RvGlassChip(
            label: expensePresets[i] == 'custom' && _custom != null && _preset == 'custom'
                ? '${rvDate(_custom!.start)} – ${rvDate(_custom!.end)}'
                : expensePresetLabels[expensePresets[i]]!,
            selected: _preset == expensePresets[i],
            icon: LucideIcons.calendar,
            delay: Duration(milliseconds: 120 + i * 35),
            onTap: () {
              if (expensePresets[i] == 'custom') {
                _pickCustom();
              } else {
                setState(() {
                  _preset = expensePresets[i];
                  _limit = 30;
                });
              }
            },
          ),
      ]),
      const SizedBox(height: 18),
      // ── KPI cards
      if (sensitive)
        LayoutBuilder(builder: (context, c) {
          final cols = c.maxWidth >= 1250 ? 5 : (c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1));
          final w = (c.maxWidth - (cols - 1) * 12) / cols;
          final cards = [
            RvKpiCard(icon: LucideIcons.receipt, label: tr('Total expenses'), valueText: rvMoney(sum.total), tint: RvC.red, accent: RvC.redHi, sub: '${sum.count} ${tr('records in period')}', series: totalSeries, delay: const Duration(milliseconds: 80)),
            RvKpiCard(icon: LucideIcons.checkCircle2, label: tr('Total paid'), valueText: rvMoney(sum.paid), tint: RvC.up, accent: RvC.mint, sub: sum.total <= 0 ? tr('No expenses yet') : '${(sum.paid / sum.total * 100).toStringAsFixed(0)}% ${tr('of incurred')}', series: paidSeries, delay: const Duration(milliseconds: 140)),
            RvKpiCard(icon: LucideIcons.hourglass, label: tr('Outstanding'), valueText: rvMoney(sum.outstanding), tint: RvC.amber, accent: RvC.amber, sub: sum.overdueCents > 0 ? '${rvMoney(fromCents(sum.overdueCents))} ${tr('overdue')}' : tr('Unpaid payables in period'), delay: const Duration(milliseconds: 200)),
            RvKpiCard(icon: LucideIcons.users, label: tr('Salaries & staff'), valueText: rvMoney(sum.staff), tint: RvC.sky, accent: RvC.sky, sub: tr('Salaries, bonuses, advances'), delay: const Duration(milliseconds: 260)),
            RvKpiCard(icon: LucideIcons.building2, label: tr('Other operating'), valueText: rvMoney(sum.other), tint: RvC.gold, accent: RvC.gold, sub: tr('Rent, utilities, supplies and more'), delay: const Duration(milliseconds: 320)),
          ];
          return Wrap(spacing: 12, runSpacing: 12, children: [for (final k in cards) SizedBox(width: w, child: k)]);
        })
      else
        const RvMiniNote(icon: LucideIcons.eyeOff, text: 'Financial summaries are hidden for your account. You can still work with the expense records you have access to.'),
      const SizedBox(height: 16),
      // ── Charts
      if (sensitive)
        LayoutBuilder(builder: (context, c) {
          final wide = c.maxWidth >= 980;
          final trendCard = RvGlass(
            radius: 24,
            delay: const Duration(milliseconds: 220),
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Expense trend', style: rvPj(14, c: Colors.white, w: FontWeight.w600))),
                _legendDot('Incurred', RvC.redHi),
                const SizedBox(width: 12),
                _legendDot('Paid', RvC.mint),
              ]),
              const SizedBox(height: 4),
              Text('Incurred vs paid for expenses dated in the period', style: rvInter(11.5, c: AppColors.textTertiary)),
              const SizedBox(height: 14),
              RvBars(data: trend, aColor: RvC.redHi, bColor: RvC.mint, fmt: rvMoney, emptyText: tr('No expenses in this period.')),
            ]),
          );
          final catCard = RvGlass(
            radius: 24,
            delay: const Duration(milliseconds: 280),
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('By category', style: rvPj(14, c: Colors.white, w: FontWeight.w600)),
              const SizedBox(height: 4),
              Text('Share of incurred expenses', style: rvInter(11.5, c: AppColors.textTertiary)),
              const SizedBox(height: 14),
              RvShareBars(
                items: [
                  for (final e in sum.byCategoryCents.entries) RvShare(tr(ExpenseCategories.of(e.key).label), fromCents(e.value), expenseCategoryColor(e.key)),
                ],
                fmt: rvMoney,
                emptyText: tr('No expenses in this period.'),
              ),
            ]),
          );
          if (wide) {
            return IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(flex: 62, child: trendCard), const SizedBox(width: 14), Expanded(flex: 38, child: catCard)]),
            );
          }
          return Column(children: [trendCard, const SizedBox(height: 14), catCard]);
        }),
      if (sensitive) const SizedBox(height: 22),
      // ── Filters
      LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 980;
        final search = RvSearchBox(controller: _searchCtl, hint: 'Title, payee, reference or category', onChanged: (v) => setState(() {
              _query = v;
              _limit = 30;
            }));
        final tabs = RvGlassTabs(
          items: statuses,
          labels: const {'all': 'All', 'paid': 'Paid', 'partial': 'Partial', 'unpaid': 'Unpaid', 'pending': 'Pending approval', 'void': 'Voided'},
          counts: {for (final s in statuses) s: count(s)},
          value: _status,
          expand: true,
          minItem: 92,
          delay: const Duration(milliseconds: 200),
          onChanged: (v) => setState(() {
            _status = v;
            _limit = 30;
          }),
        );
        if (wide) {
          return Row(children: [Expanded(flex: 32, child: search), const SizedBox(width: 14), const RvVDivider(), const SizedBox(width: 14), Expanded(flex: 68, child: tabs)]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [search, const SizedBox(height: 10), tabs]);
      }),
      const SizedBox(height: 12),
      Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 260,
          child: RvSelect<String>(
            value: _category,
            items: ['all', for (final c in ExpenseCategories.all) c.key],
            labelOf: (k) => k == 'all' ? tr('All categories') : tr(ExpenseCategories.of(k).label),
            icon: LucideIcons.layers,
            onChanged: (v) => setState(() {
              _category = v;
              _limit = 30;
            }),
          ),
        ),
        RvGlassTabs(
          items: const ['new', 'amount', 'outstanding', 'due'],
          labels: const {'new': 'Newest', 'amount': 'Amount', 'outstanding': 'Outstanding', 'due': 'Due date'},
          value: _sort,
          minItem: 100,
          selectedIcon: LucideIcons.arrowDownUp,
          delay: const Duration(milliseconds: 300),
          onChanged: (v) => setState(() => _sort = v),
        ),
      ]),
      const SizedBox(height: 18),
      AnimatedSize(
        duration: const Duration(milliseconds: 420),
        curve: RvC.ease,
        alignment: Alignment.topCenter,
        child: filtered.isEmpty
            ? RvEmpty(
                icon: LucideIcons.receipt,
                title: all.isEmpty ? 'No expenses yet' : 'No expenses match those filters',
                message: all.isEmpty ? 'Record rent, utilities, supplies and every other cost to see where the money goes.' : 'Try another period, status or category, or clear the search.',
                action: all.isEmpty && scope.can(Perms.expensesCreate) ? RvPrimaryButton(icon: LucideIcons.plus, label: 'New expense', onTap: () => showExpenseEditor(context)) : null,
              )
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var i = 0; i < shown.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _ExpenseRow(key: ValueKey('${shown[i].id}|$_status|$_preset|$_category|$_sort'), e: shown[i], index: i),
                  ),
                if (filtered.length > shown.length)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: RvBarButton(
                        icon: LucideIcons.chevronsDown,
                        label: '${tr('Show more')} (${filtered.length - shown.length})',
                        soft: true,
                        onTap: () => setState(() => _limit += 30),
                      ),
                    ),
                  ),
              ]),
      ),
      const SizedBox(height: 16),
    ];
  }

  Widget _legendDot(String label, Color c) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
        const SizedBox(width: 5),
        Text(label, style: rvInter(11, c: Colors.white.withValues(alpha: 0.65))),
      ]);
}

// ───────────────────────── Row ─────────────────────────

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow({super.key, required this.e, required this.index});
  final AppExpense e;
  final int index;

  @override
  Widget build(BuildContext context) {
    final look = expenseStatusLook(e);
    final cat = ExpenseCategories.of(e.category);
    final color = expenseCategoryColor(e.category);
    return RvGlass(
      radius: 22,
      delay: Duration(milliseconds: math.min(index, 12) * 28),
      dy: 10,
      onTap: () => showExpenseDetail(context, e.id),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 720;
        final icon = Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [color.withValues(alpha: 0.30), color.withValues(alpha: 0.08)]),
          ),
          child: Icon(expenseCategoryIcon(e.category), size: 17, color: color),
        );
        final title = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            Flexible(child: Text(e.title.isEmpty ? cat.label : e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: rvPj(13.5, c: e.isVoid ? Colors.white54 : Colors.white, w: FontWeight.w600))),
            if (e.isStaffLinked) ...[const SizedBox(width: 8), const RvBadge(label: 'Payroll', color: RvC.sky, icon: LucideIcons.link)],
            if (e.isOrderLinked) ...[const SizedBox(width: 8), const RvBadge(label: 'Supplier order', color: RvC.sky, icon: LucideIcons.link)],
            if (!e.approved && !e.isVoid) ...[const SizedBox(width: 8), const RvBadge(label: 'Pending approval', color: RvC.gold, icon: LucideIcons.shieldQuestion)],
          ]),
          const SizedBox(height: 3),
          Text(
            [tr(cat.label), if (e.payee.isNotEmpty) e.payee, rvDate(DateTime.fromMillisecondsSinceEpoch(e.date))].join('  ·  '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: rvInter(11.5, c: AppColors.textTertiary),
          ),
        ]);
        final amount = Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
          Text(rvMoney(e.amount), style: rvPj(14.5, c: e.isVoid ? Colors.white38 : Colors.white, w: FontWeight.w700).copyWith(decoration: e.isVoid ? TextDecoration.lineThrough : null)),
          const SizedBox(height: 3),
          Text(
            e.isVoid ? tr('Excluded from totals') : (e.outstanding > 0 ? '${rvMoney(e.outstanding)} ${tr('due')}' : tr('Settled')),
            style: rvInter(11, c: e.outstanding > 0 && !e.isVoid ? RvC.amber : AppColors.textTertiary),
          ),
        ]);
        final badge = RvBadge(label: look.label, color: look.color, icon: look.icon);
        if (wide) {
          return Row(children: [
            icon,
            const SizedBox(width: 14),
            Expanded(child: title),
            const SizedBox(width: 12),
            SizedBox(width: 128, child: Align(alignment: AlignmentDirectional.centerStart, child: badge)),
            SizedBox(width: 150, child: amount),
            const SizedBox(width: 6),
            Icon(isRtl(context) ? LucideIcons.chevronLeft : LucideIcons.chevronRight, size: 16, color: AppColors.textTertiary),
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          icon,
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, const SizedBox(height: 8), badge])),
          const SizedBox(width: 8),
          amount,
        ]);
      }),
    );
  }
}

// ───────────────────────── Detail drawer ─────────────────────────

void showExpenseDetail(BuildContext context, String id) => showRvDrawer<void>(context, (_) => _ExpenseDrawer(id: id, host: context));

class _ExpenseDrawer extends ConsumerWidget {
  const _ExpenseDrawer({required this.id, required this.host});
  final String id;
  final BuildContext host;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(expensesProvider).asData?.value;
    final scope = ref.watch(accessScopeProvider);
    AppExpense? e;
    for (final x in list ?? const <AppExpense>[]) {
      if (x.id == id) e = x;
    }
    if (list != null && e == null) {
      return const RvDrawerShell(
        child: Column(children: [
          RvSheetHeader(icon: LucideIcons.receipt, title: 'Expense'),
          Expanded(child: Center(child: Text('This expense no longer exists.'))),
        ]),
      );
    }
    if (e == null) return const RvDrawerShell(child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
    final x = e;
    final look = expenseStatusLook(x);
    final cat = ExpenseCategories.of(x.category);
    final color = expenseCategoryColor(x.category);
    final actions = ref.read(expenseActionsProvider);

    Future<void> run(Future<void> Function() f, String okTitle) async {
      try {
        await f();
        if (context.mounted) Toast.show(context, title: okTitle, tone: StatusTone.positive);
      } catch (err) {
        if (context.mounted) Toast.show(context, title: 'Action failed', message: tr('$err'), tone: StatusTone.warning);
      }
    }

    Widget kv(String k, String v, {IconData? icon}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (icon != null) ...[Icon(icon, size: 14, color: AppColors.textTertiary), const SizedBox(width: 8)],
            SizedBox(width: 130, child: Text(k, style: rvInter(12, c: AppColors.textTertiary))),
            Expanded(child: Text(v.isEmpty ? '—' : v, style: rvInter(12.5, c: AppColors.textPrimary))),
          ]),
        );

    return RvDrawerShell(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RvSheetHeader(icon: expenseCategoryIcon(x.category), title: x.title.isEmpty ? cat.label : x.title, subtitle: tr(cat.label), color: color),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(22, 8, 22, 22), children: [
            Row(children: [
              RvBadge(label: look.label, color: look.color, icon: look.icon),
              const SizedBox(width: 8),
              if (!x.approved && !x.isVoid) const RvBadge(label: 'Pending approval', color: RvC.gold, icon: LucideIcons.shieldQuestion),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: RvMetric(label: 'Amount', value: rvMoney(x.amount), color: Colors.white)),
              const SizedBox(width: 8),
              Expanded(child: RvMetric(label: 'Paid', value: rvMoney(x.paidAmount), color: RvC.mint)),
              const SizedBox(width: 8),
              Expanded(child: RvMetric(label: 'Outstanding', value: rvMoney(x.outstanding), color: x.outstanding > 0 ? RvC.amber : AppColors.textTertiary)),
            ]),
            const SizedBox(height: 16),
            if (x.isStaffLinked)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: RvMiniNote(
                  icon: LucideIcons.link,
                  color: RvC.sky,
                  text: tr('This expense was created from a staff compensation record. Edit or reverse it from the Staff page so both records stay in sync.'),
                ),
              ),
            if (x.isOrderLinked)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: RvMiniNote(
                  icon: LucideIcons.link,
                  color: RvC.sky,
                  text: tr('This expense was recorded when a supplier order was received. Payments are recorded on the supplier and update it automatically.'),
                ),
              ),
            if (x.isVoid)
              const Padding(
                padding: EdgeInsets.only(bottom: 14),
                child: RvMiniNote(icon: LucideIcons.ban, text: 'This expense was reversed. It is kept for the audit trail and excluded from every total.'),
              ),
            RvPanel(
              title: 'Details',
              icon: LucideIcons.fileText,
              child: Column(children: [
                kv(tr('Expense date'), rvDateMs(x.date), icon: LucideIcons.calendar),
                kv(tr('Due date'), x.dueDate > 0 ? rvDateMs(x.dueDate) : '', icon: LucideIcons.calendarClock),
                kv(tr('Payee'), x.payee, icon: LucideIcons.user),
                kv(tr('Payment method'), tr(paymentMethodLabel(x.method)), icon: LucideIcons.creditCard),
                kv(tr('Last payment'), x.paidAt > 0 ? rvDateMs(x.paidAt) : '', icon: LucideIcons.checkCircle2),
                kv(tr('Reference'), x.reference, icon: LucideIcons.hash),
                kv(tr('Currency'), x.currency, icon: LucideIcons.coins),
              ]),
            ),
            const SizedBox(height: 12),
            if (x.notes.isNotEmpty) ...[
              RvPanel(title: 'Notes', icon: LucideIcons.stickyNote, child: Text(x.notes, style: rvInter(12.5, c: AppColors.textPrimary, h: 1.5))),
              const SizedBox(height: 12),
            ],
            RvPanel(
              title: 'Audit',
              icon: LucideIcons.history,
              child: Column(children: [
                kv(tr('Created by'), x.createdByName),
                kv(tr('Created'), x.createdAt > 0 ? Fmt.dateTime(DateTime.fromMillisecondsSinceEpoch(x.createdAt)) : ''),
                kv(tr('Last updated'), x.updatedAt > 0 ? Fmt.dateTime(DateTime.fromMillisecondsSinceEpoch(x.updatedAt)) : ''),
                if (x.approved && x.approvedByName.isNotEmpty) kv(tr('Approved by'), x.approvedByName),
              ]),
            ),
          ]),
        ),
        if (!x.isVoid)
          Container(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.hairline))),
            child: x.isStaffLinked
                ? Row(children: [
                    Expanded(
                      child: RvBtn(
                        label: 'Open staff profile',
                        icon: LucideIcons.users,
                        color: RvC.sky,
                        onTap: scope.can(Perms.staffView)
                            ? () {
                                Navigator.of(context).pop();
                                GoRouter.of(host).go('/app/staff?open=${x.staffId}');
                              }
                            : null,
                      ),
                    ),
                  ])
                : Wrap(spacing: 8, runSpacing: 8, children: [
                    if (x.isOrderLinked)
                      RvBtn(
                        label: 'Open suppliers',
                        icon: LucideIcons.truck,
                        color: RvC.sky,
                        onTap: scope.can(Perms.suppliersView)
                            ? () {
                                Navigator.of(context).pop();
                                GoRouter.of(host).go('/app/suppliers');
                              }
                            : null,
                      ),
                    if (!x.isOrderLinked && x.outstanding > 0 && scope.can(Perms.expensesEdit))
                      RvBtn(
                        label: 'Record payment',
                        icon: LucideIcons.checkCircle2,
                        color: RvC.up,
                        filled: true,
                        onTap: () => showRvSheet<void>(context, (_) => _PaymentSheet(expense: x)),
                      ),
                    if (!x.approved && scope.can(Perms.expensesApprove))
                      RvBtn(label: 'Approve', icon: LucideIcons.shieldCheck, color: RvC.gold, onTap: () => run(() => actions.approve(x), 'Expense approved')),
                    if (!x.isOrderLinked && scope.can(Perms.expensesEdit))
                      RvBtn(label: 'Edit', icon: LucideIcons.pencil, color: AppColors.textSecondary, onTap: () => showExpenseEditor(context, edit: x)),
                    if (!x.isOrderLinked && scope.can(Perms.expensesDelete))
                      RvBtn(
                        label: 'Delete',
                        icon: LucideIcons.trash2,
                        color: RvC.down,
                        onTap: () async {
                          final ok = await rvConfirm(
                            context,
                            title: tr('Delete this expense?'),
                            message: tr('The record will be permanently removed and will no longer appear in Expenses or Reports. This cannot be undone.'),
                            confirmLabel: 'Delete',
                          );
                          if (!ok) return;
                          try {
                            await actions.delete(x);
                            if (context.mounted) {
                              Navigator.of(context).pop();
                              Toast.show(host, title: 'Expense deleted', tone: StatusTone.positive);
                            }
                          } catch (err) {
                            if (context.mounted) Toast.show(context, title: 'Action failed', message: tr('$err'), tone: StatusTone.warning);
                          }
                        },
                      ),
                  ]),
          ),
      ]),
    );
  }
}

class _PaymentSheet extends ConsumerStatefulWidget {
  const _PaymentSheet({required this.expense});
  final AppExpense expense;
  @override
  ConsumerState<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends ConsumerState<_PaymentSheet> {
  late final TextEditingController _amount = TextEditingController(text: widget.expense.outstanding.toStringAsFixed(2));
  String _method = 'cash';
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final v = parseAmount(_amount.text);
    if (v == null) {
      setState(() => _error = 'Enter an amount greater than zero.');
      return;
    }
    if (toCents(v) > toCents(widget.expense.outstanding)) {
      setState(() => _error = 'Amount cannot exceed the outstanding balance.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ok = await ref.read(expenseActionsProvider).recordPayment(widget.expense, amount: v, method: _method);
      if (!mounted) return;
      Navigator.of(context).pop();
      Toast.show(context, title: ok ? 'Payment recorded' : 'Already settled', tone: ok ? StatusTone.positive : StatusTone.info);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RvDialogShell(
      maxWidth: 440,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RvSheetHeader(icon: LucideIcons.checkCircle2, title: 'Record payment', subtitle: '${tr('Outstanding')}: ${rvMoney(widget.expense.outstanding)}', color: RvC.up),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const RvLabel('Amount paid', required: true),
            RvField(controller: _amount, hint: '0.00', prefix: 'EGP ', keyboard: const TextInputType.numberWithOptions(decimal: true), formatters: moneyInputFormatters, error: _error),
            const SizedBox(height: 14),
            const RvLabel('Payment method'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final m in expensePaymentMethods) RvPickChip(label: tr(paymentMethodLabel(m)), selected: _method == m, onTap: () => setState(() => _method = m), color: RvC.up),
            ]),
            const SizedBox(height: 20),
            Row(children: [
              Expanded(child: RvBtn(label: 'Cancel', color: AppColors.textSecondary, onTap: () => Navigator.of(context).pop())),
              const SizedBox(width: 10),
              Expanded(child: RvBtn(label: _busy ? 'Saving…' : 'Record payment', filled: true, color: RvC.up, onTap: _busy ? null : _save)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// ───────────────────────── Editor ─────────────────────────

Future<void> showExpenseEditor(BuildContext context, {AppExpense? edit}) =>
    showRvSheet<void>(context, (_) => _ExpenseEditor(edit: edit), dismissible: false);

class _ExpenseEditor extends ConsumerStatefulWidget {
  const _ExpenseEditor({this.edit});
  final AppExpense? edit;
  @override
  ConsumerState<_ExpenseEditor> createState() => _ExpenseEditorState();
}

class _ExpenseEditorState extends ConsumerState<_ExpenseEditor> {
  late final AppExpense? _e = widget.edit;
  late final TextEditingController _title = TextEditingController(text: _e?.title ?? '');
  late final TextEditingController _amount = TextEditingController(text: _e == null ? '' : _e.amount.toStringAsFixed(2));
  late final TextEditingController _paid = TextEditingController(text: _e == null || _e.paidAmount <= 0 ? '' : _e.paidAmount.toStringAsFixed(2));
  late final TextEditingController _payee = TextEditingController(text: _e?.payee ?? '');
  late final TextEditingController _ref = TextEditingController(text: _e?.reference ?? '');
  late final TextEditingController _notes = TextEditingController(text: _e?.notes ?? '');
  late String _category = _e?.category ?? 'rent';
  late String _status = _e?.status ?? ExpenseStatus.paid;
  late String _method = _e?.method.isNotEmpty == true ? _e!.method : 'cash';
  late String _payeeType = _e?.payeeType ?? '';
  late int _date = _e?.date ?? DateTime.now().millisecondsSinceEpoch;
  late int _due = _e?.dueDate ?? 0;

  /// Diyalog açılırken alınan kimlik = idempotency anahtarı (çift tıklama tek kayıt).
  String? _newId;
  bool _busy = false;
  final Map<String, String> _errors = {};

  @override
  void initState() {
    super.initState();
    if (_e == null) _newId = ref.read(expenseActionsProvider).newId();
  }

  @override
  void dispose() {
    for (final c in [_title, _amount, _paid, _payee, _ref, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  bool _validate() {
    _errors.clear();
    if (_title.text.trim().isEmpty) _errors['title'] = 'Enter a title or short description.';
    if (_title.text.trim().length > 120) _errors['title'] = 'Keep the title under 120 characters.';
    final amount = parseAmount(_amount.text);
    if (amount == null) _errors['amount'] = 'Enter an amount greater than zero.';
    if (_status == ExpenseStatus.partial) {
      final p = parseAmount(_paid.text);
      if (p == null) {
        _errors['paid'] = 'Enter the amount already paid.';
      } else if (amount != null && toCents(p) >= toCents(amount)) {
        _errors['paid'] = 'A partial payment must be less than the total amount.';
      }
    }
    if (_date <= 0) _errors['date'] = 'Select the expense date.';
    if (_due > 0 && _due < _date - kDayMsF) _errors['due'] = 'Due date cannot be before the expense date.';
    setState(() {});
    return _errors.isEmpty;
  }

  Future<void> _save() async {
    if (_busy || !_validate()) return;
    final amount = parseAmount(_amount.text)!;
    final paid = switch (_status) {
      ExpenseStatus.paid => amount,
      ExpenseStatus.partial => parseAmount(_paid.text) ?? 0,
      _ => 0.0,
    };
    final draft = AppExpense(
      id: _e?.id ?? _newId!,
      title: _title.text,
      category: _category,
      amount: amount,
      paidAmount: paid,
      date: _date,
      method: paid > 0 ? _method : '',
      payee: _payee.text,
      payeeType: _payeeType,
      dueDate: _due,
      reference: _ref.text,
      notes: _notes.text,
    );
    setState(() => _busy = true);
    final actions = ref.read(expenseActionsProvider);
    try {
      if (_e == null) {
        final created = await actions.create(draft.id, draft);
        if (!mounted) return;
        Navigator.of(context).pop();
        Toast.show(context, title: created ? 'Expense recorded' : 'Already saved', message: created ? '${draft.title} · ${rvMoney(amount)}' : null, tone: StatusTone.positive);
      } else {
        await actions.update(_e, draft);
        if (!mounted) return;
        Navigator.of(context).pop();
        Toast.show(context, title: 'Expense updated', tone: StatusTone.positive);
      }
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not save', message: tr('$e'), tone: StatusTone.warning);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final suppliers = ref.watch(suppliersProvider).asData?.value ?? const [];
    final staff = ref.watch(staffListProvider).asData?.value ?? const <AppStaff>[];
    final manualCats = [
      ...ExpenseCategories.manualChoices.where((c) => !c.staff || c.key == _category),
      // Siparişsiz alımın otomatik gideri düzenlenirken kendi kategorisi listede kalır.
      if (_category == ExpenseCategories.stockPurchases) ExpenseCategories.of(_category),
    ];

    Widget twoCol(Widget a, Widget b) => LayoutBuilder(builder: (context, c) {
          if (c.maxWidth < 520) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [a, const SizedBox(height: 14), b]);
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);
        });

    return RvDialogShell(
      maxWidth: 640,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        RvSheetHeader(
          icon: _e == null ? LucideIcons.plus : LucideIcons.pencil,
          title: _e == null ? 'New expense' : 'Edit expense',
          subtitle: 'Amounts are in EGP. Unpaid amounts are tracked as payables, not cash out.',
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const RvLabel('Title / description', required: true),
            RvField(controller: _title, hint: 'e.g. Workshop rent — December', icon: LucideIcons.type, error: _errors['title']),
            const SizedBox(height: 14),
            twoCol(
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const RvLabel('Category', required: true),
                RvSelect<String>(
                  value: _category,
                  items: [for (final c in manualCats) c.key],
                  labelOf: (k) => tr(ExpenseCategories.of(k).label),
                  icon: expenseCategoryIcon(_category),
                  onChanged: (v) => setState(() => _category = v),
                ),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const RvLabel('Amount', required: true),
                RvField(controller: _amount, hint: '0.00', prefix: 'EGP ', keyboard: const TextInputType.numberWithOptions(decimal: true), formatters: moneyInputFormatters, error: _errors['amount']),
              ]),
            ),
            const SizedBox(height: 14),
            twoCol(
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const RvLabel('Expense date', required: true),
                RvDateBox(ms: _date, onPick: (v) => setState(() => _date = v)),
                if (_errors['date'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_errors['date']!, style: rvInter(11, c: RvC.down))),
              ]),
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const RvLabel('Due date'),
                RvDateBox(ms: _due, placeholder: 'Optional', onPick: (v) => setState(() => _due = v), onClear: () => setState(() => _due = 0)),
                if (_errors['due'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_errors['due']!, style: rvInter(11, c: RvC.down))),
              ]),
            ),
            const SizedBox(height: 16),
            const RvLabel('Payment status', required: true),
            RvGlassTabs(
              items: ExpenseStatus.values,
              labels: const {ExpenseStatus.paid: 'Paid', ExpenseStatus.partial: 'Partially paid', ExpenseStatus.unpaid: 'Unpaid'},
              value: _status,
              expand: true,
              minItem: 110,
              onChanged: (v) => setState(() => _status = v),
            ),
            AnimatedSize(
              duration: RvC.med,
              curve: RvC.ease,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_status == ExpenseStatus.partial) ...[
                  const SizedBox(height: 14),
                  const RvLabel('Amount already paid', required: true),
                  RvField(controller: _paid, hint: '0.00', prefix: 'EGP ', keyboard: const TextInputType.numberWithOptions(decimal: true), formatters: moneyInputFormatters, error: _errors['paid']),
                ],
                if (_status != ExpenseStatus.unpaid) ...[
                  const SizedBox(height: 14),
                  const RvLabel('Payment method'),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final m in expensePaymentMethods) RvPickChip(label: tr(paymentMethodLabel(m)), selected: _method == m, onTap: () => setState(() => _method = m)),
                  ]),
                ],
              ]),
            ),
            const SizedBox(height: 16),
            const RvLabel('Recipient'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final t in const ['supplier', 'staff', 'other'])
                RvPickChip(
                  label: tr(t == 'supplier' ? 'Supplier' : (t == 'staff' ? 'Employee' : 'Other')),
                  icon: t == 'supplier' ? LucideIcons.truck : (t == 'staff' ? LucideIcons.user : LucideIcons.building),
                  selected: _payeeType == t,
                  onTap: () => setState(() => _payeeType = _payeeType == t ? '' : t),
                ),
            ]),
            const SizedBox(height: 10),
            twoCol(
              RvField(controller: _payee, hint: 'Recipient / supplier / employee', icon: LucideIcons.user),
              (_payeeType == 'supplier' && suppliers.isNotEmpty) || (_payeeType == 'staff' && staff.isNotEmpty)
                  ? RvSelect<String>(
                      value: '',
                      items: ['', if (_payeeType == 'supplier') ...suppliers.map((s) => s.name) else ...staff.map((s) => s.name)],
                      labelOf: (v) => v.isEmpty ? tr('Pick from list…') : v,
                      icon: LucideIcons.listChecks,
                      onChanged: (v) {
                        if (v.isNotEmpty) setState(() => _payee.text = v);
                      },
                    )
                  : RvField(controller: _ref, hint: 'Reference / receipt no.', icon: LucideIcons.hash),
            ),
            if ((_payeeType == 'supplier' && suppliers.isNotEmpty) || (_payeeType == 'staff' && staff.isNotEmpty)) ...[
              const SizedBox(height: 10),
              RvField(controller: _ref, hint: 'Reference / receipt no.', icon: LucideIcons.hash),
            ],
            if (_payeeType == 'staff')
              const Padding(
                padding: EdgeInsets.only(top: 10),
                child: RvMiniNote(icon: LucideIcons.info, text: 'Salaries, bonuses and advances should be recorded from the Staff page so payroll balances stay accurate.'),
              ),
            const SizedBox(height: 14),
            const RvLabel('Notes'),
            RvField(controller: _notes, hint: 'Optional internal notes', maxLines: 3),
            const SizedBox(height: 22),
            Row(children: [
              Expanded(child: RvBtn(label: 'Cancel', color: AppColors.textSecondary, onTap: _busy ? null : () => Navigator.of(context).pop())),
              const SizedBox(width: 10),
              Expanded(child: RvBtn(label: _busy ? 'Saving…' : (_e == null ? 'Save expense' : 'Save changes'), icon: LucideIcons.check, filled: true, onTap: _busy ? null : _save)),
            ]),
          ]),
        ),
      ]),
    );
  }
}
