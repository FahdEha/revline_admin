// lib/features/staff/staff_page.dart
//
// Staff (الموظفين) — personel dizini ve yönetimi. Profil: merchants/{mid}/staff/{id};
// ücret hareketleri: merchants/{mid}/staffTransactions; aktivite: merchants/{mid}/staffLog.

import 'dart:math' as math;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/finance_models.dart';
import '../../data/models/model1.dart';
import '../../providers/finance_providers.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/rv_kit.dart';
import '../../shared/widgets/toast.dart';
import '../expenses/expenses_page.dart' show rvMoney, expensePresets, expensePresetLabels, paymentMethodLabel;
import '../shell/app_shell.dart';
import 'staff_dialogs.dart';

class StaffPage extends ConsumerStatefulWidget {
  const StaffPage({super.key, this.openId});

  /// /app/staff?open={id} — Expenses detayından personel profiline geçiş.
  final String? openId;
  @override
  ConsumerState<StaffPage> createState() => _StaffPageState();
}

class _StaffPageState extends ConsumerState<StaffPage> {
  String _query = '';
  String _status = 'active';
  String _preset = 'this_month';
  DateTimeRange? _custom;
  bool _thisBranchOnly = false;
  bool _openedIntent = false;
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
      helpText: tr('Payroll period'),
    );
    if (r != null && mounted) {
      setState(() {
        _custom = r;
        _preset = 'custom';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = ref.watch(accessScopeProvider);
    final staffA = ref.watch(staffListProvider);
    final txA = ref.watch(staffTxProvider);
    final staff = staffA.asData?.value;
    final txs = txA.asData?.value ?? const <StaffTx>[];

    if (!_openedIntent && staff != null && widget.openId != null) {
      _openedIntent = true;
      final id = widget.openId!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && staff.any((s) => s.id == id)) showStaffDetail(context, id);
      });
    }

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: RvBackdrop()),
        PageBody(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 8),
            RvHero(
              eyebrow: 'TEAM',
              title: 'Staff',
              subtitle: 'Profiles, payroll, rewards and sign-in access for your team',
              actions: [
                RvBarButton(icon: LucideIcons.repeat, label: 'Switch user', onTap: () => ref.read(staffSignInOpenProvider.notifier).state = true),
                if (scope.can(Perms.staffCreate)) RvPrimaryButton(icon: LucideIcons.userPlus, label: 'Add staff', onTap: () => showStaffEditor(context)),
              ],
            ),
            const SizedBox(height: 26),
            if (staff == null)
              (staffA.hasError ? RvErrorBox(title: tr('Could not load staff.'), message: '${staffA.error}') : const RvSkeleton())
            else
              ..._content(staff, txs, scope),
          ]),
        ),
      ],
    );
  }

  List<Widget> _content(List<AppStaff> staff, List<StaffTx> txs, AccessScope scope) {
    final span = _span;
    final now = DateTime.now().millisecondsSinceEpoch;
    final asOf = math.min(span.toMs, now);
    final branchKey = branchKeyFor(ref.watch(activeBranchIdProvider));
    final branches = (ref.watch(branchesProvider).asData?.value ?? const <AppBranch>[]).where((b) => !b.isCenter).toList();
    final showMoney = scope.can(Perms.financeSensitive) || scope.can(Perms.staffCompensation);

    bool branchOk(AppStaff s) => !_thisBranchOnly || s.worksAt(branchKey);
    final scoped = staff.where(branchOk).toList();
    final team = teamPayroll(scoped, txs, fromMs: span.fromMs, toMs: span.toMs, asOfMs: asOf, include: (s) => true);
    final active = scoped.where((s) => s.status == StaffStatus.active).length;
    final onLeave = scoped.where((s) => s.status == StaffStatus.onLeave).length;

    final list = scoped.where((s) {
      if (!staffMatches(s, _query)) return false;
      if (_status == 'all') return true;
      return s.status == _status;
    }).toList();
    int count(String st) => scoped.where((s) => staffMatches(s, _query) && (st == 'all' || s.status == st)).length;

    return [
      Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (var i = 0; i < expensePresets.length; i++)
          if (expensePresets[i] != 'all')
            RvGlassChip(
              label: expensePresets[i] == 'custom' && _custom != null && _preset == 'custom' ? '${rvDate(_custom!.start)} – ${rvDate(_custom!.end)}' : expensePresetLabels[expensePresets[i]]!,
              selected: _preset == expensePresets[i],
              icon: LucideIcons.calendar,
              delay: Duration(milliseconds: 120 + i * 35),
              onTap: () => expensePresets[i] == 'custom' ? _pickCustom() : setState(() => _preset = expensePresets[i]),
            ),
      ]),
      const SizedBox(height: 18),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 1250 ? 5 : (c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1));
        final w = (c.maxWidth - (cols - 1) * 12) / cols;
        final cards = [
          RvKpiCard(icon: LucideIcons.users, label: tr('Active staff'), valueText: '$active', tint: RvC.red, accent: RvC.redHi, sub: '$onLeave ${tr('on leave')} · ${scoped.length} ${tr('total')}', delay: const Duration(milliseconds: 80)),
          RvKpiCard(icon: LucideIcons.calendarClock, label: tr('Salary obligations'), valueText: rvMoney(fromCents(team.dueCents)), tint: RvC.sky, accent: RvC.sky, sub: tr('Due in selected period'), hidden: !showMoney, delay: const Duration(milliseconds: 140)),
          RvKpiCard(icon: LucideIcons.checkCircle2, label: tr('Salaries paid'), valueText: rvMoney(fromCents(team.salaryPaidCents)), tint: RvC.up, accent: RvC.mint, sub: '${tr('Advances')} ${rvMoney(fromCents(team.advancesCents))}', hidden: !showMoney, delay: const Duration(milliseconds: 200)),
          RvKpiCard(icon: LucideIcons.hourglass, label: tr('Outstanding payroll'), valueText: rvMoney(fromCents(team.outstandingCents)), tint: RvC.amber, accent: RvC.amber, sub: tr('Salary owed as of period end'), hidden: !showMoney, delay: const Duration(milliseconds: 260)),
          RvKpiCard(icon: LucideIcons.award, label: tr('Bonuses & rewards'), valueText: rvMoney(fromCents(team.rewardsCents)), tint: RvC.gold, accent: RvC.gold, sub: team.rewardsUnpaidCents > 0 ? '${rvMoney(fromCents(team.rewardsUnpaidCents))} ${tr('unpaid')}' : tr('In selected period'), hidden: !showMoney, delay: const Duration(milliseconds: 320)),
        ];
        return Wrap(spacing: 12, runSpacing: 12, children: [for (final k in cards) SizedBox(width: w, child: k)]);
      }),
      const SizedBox(height: 22),
      LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 980;
        final search = RvSearchBox(controller: _searchCtl, hint: 'Name, title, department, phone or email', onChanged: (v) => setState(() => _query = v));
        const st = ['active', 'on_leave', 'inactive', 'all'];
        final tabs = RvGlassTabs(
          items: st,
          labels: const {'active': 'Active', 'on_leave': 'On leave', 'inactive': 'Inactive', 'all': 'All'},
          counts: {for (final s in st) s: count(s)},
          value: _status,
          expand: true,
          minItem: 96,
          delay: const Duration(milliseconds: 200),
          onChanged: (v) => setState(() => _status = v),
        );
        final branchChip = RvGlassChip(
          label: _thisBranchOnly ? tr('This branch only') : tr('All branches'),
          selected: _thisBranchOnly,
          icon: LucideIcons.mapPin,
          onTap: () => setState(() => _thisBranchOnly = !_thisBranchOnly),
        );
        if (wide) {
          return Row(children: [
            Expanded(flex: 34, child: search),
            const SizedBox(width: 14),
            const RvVDivider(),
            const SizedBox(width: 14),
            Expanded(flex: 50, child: tabs),
            const SizedBox(width: 10),
            branchChip,
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [search, const SizedBox(height: 10), tabs, const SizedBox(height: 10), Align(alignment: AlignmentDirectional.centerStart, child: branchChip)]);
      }),
      const SizedBox(height: 18),
      AnimatedSize(
        duration: const Duration(milliseconds: 420),
        curve: RvC.ease,
        alignment: Alignment.topCenter,
        child: list.isEmpty
            ? RvEmpty(
                icon: LucideIcons.users,
                title: staff.isEmpty ? 'No staff yet' : 'No staff match those filters',
                message: staff.isEmpty ? 'Add your team to manage payroll, rewards and sign-in access in one place.' : 'Try another status or clear the search.',
                action: staff.isEmpty && scope.can(Perms.staffCreate) ? RvPrimaryButton(icon: LucideIcons.userPlus, label: 'Add staff', onTap: () => showStaffEditor(context)) : null,
              )
            : LayoutBuilder(builder: (context, c) {
                final cols = c.maxWidth >= 1200 ? 3 : (c.maxWidth >= 760 ? 2 : 1);
                final w = (c.maxWidth - (cols - 1) * 12) / cols;
                return Wrap(spacing: 12, runSpacing: 12, children: [
                  for (var i = 0; i < list.length; i++)
                    SizedBox(
                      width: w,
                      child: _StaffCard(
                        key: ValueKey('${list[i].id}|$_status|$_preset'),
                        s: list[i],
                        index: i,
                        payroll: staffPayroll(list[i], txs, fromMs: span.fromMs, toMs: span.toMs, asOfMs: asOf),
                        showMoney: showMoney,
                        branches: branches,
                      ),
                    ),
                ]);
              }),
      ),
      const SizedBox(height: 16),
    ];
  }
}

class _StaffCard extends StatelessWidget {
  const _StaffCard({super.key, required this.s, required this.index, required this.payroll, required this.showMoney, required this.branches});
  final AppStaff s;
  final int index;
  final StaffPayroll payroll;
  final bool showMoney;
  final List<AppBranch> branches;

  @override
  Widget build(BuildContext context) {
    final sc = staffStatusColor(s.status);
    return RvGlass(
      radius: 22,
      delay: Duration(milliseconds: math.min(index, 12) * 30),
      dy: 10,
      onTap: () => showStaffDetail(context, s.id),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          StaffAvatar(staff: s, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: rvPj(14.5, c: Colors.white, w: FontWeight.w700)),
              const SizedBox(height: 2),
              Text([if (s.title.isNotEmpty) s.title, if (s.department.isNotEmpty) s.department].join(' · ').isEmpty ? tr('No title set') : [if (s.title.isNotEmpty) s.title, if (s.department.isNotEmpty) s.department].join(' · '),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: rvInter(11.5, c: AppColors.textTertiary)),
            ]),
          ),
          RvBadge(label: staffStatusLabel(s.status), color: sc),
        ]),
        const SizedBox(height: 14),
        Wrap(spacing: 6, runSpacing: 6, children: [
          RvBadge(
            label: s.allBranches ? 'Center-wide' : (s.branches.length == 1 ? branchLabel(s.branches.first, branches) : '${s.branches.length} ${tr('branches')}'),
            color: RvC.sky,
            icon: LucideIcons.mapPin,
          ),
          RvBadge(
            label: s.account.isActive ? 'Sign-in active' : (s.account.exists ? 'Sign-in disabled' : 'No sign-in'),
            color: s.account.isActive ? RvC.mint : (s.account.exists ? RvC.down : const Color(0xFF8E8B95)),
            icon: s.account.isActive ? LucideIcons.keyRound : LucideIcons.lock,
          ),
        ]),
        if (showMoney) ...[
          const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _mini('Salary', s.salary > 0 ? rvMoney(s.salary) : '—', Colors.white, sub: tr(frequencyLabel(s.frequency)))),
            Expanded(child: _mini('Paid', rvMoney(fromCents(payroll.salaryPaidCents)), RvC.mint)),
            Expanded(child: _mini('Outstanding', rvMoney(fromCents(payroll.outstandingCents)), payroll.outstandingCents > 0 ? RvC.amber : AppColors.textTertiary)),
          ]),
        ],
      ]),
    );
  }

  Widget _mini(String label, String value, Color c, {String? sub}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(label).toUpperCase(), style: rvInter(9, c: AppColors.textTertiary, ls: I18n.isArabic ? 0 : 1)),
        const SizedBox(height: 3),
        FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(value, style: rvMono(13, c: c, w: FontWeight.w600))),
        if (sub != null) Text(sub, style: rvInter(10, c: AppColors.textTertiary)),
      ]);
}

// ───────────────────────── Detail drawer ─────────────────────────

void showStaffDetail(BuildContext context, String id) => showRvDrawer<void>(context, (_) => _StaffDrawer(id: id));

final _drawerTabProvider = StateProvider.autoDispose<String>((ref) => 'overview');

class _StaffDrawer extends ConsumerWidget {
  const _StaffDrawer({required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(staffListProvider).asData?.value;
    final scope = ref.watch(accessScopeProvider);
    AppStaff? s;
    for (final x in list ?? const <AppStaff>[]) {
      if (x.id == id) s = x;
    }
    if (s == null) {
      return RvDrawerShell(
        maxWidth: 780,
        child: list == null ? const Center(child: CircularProgressIndicator(strokeWidth: 2)) : const Center(child: Text('This staff member no longer exists.')),
      );
    }
    final st = s;
    final tab = ref.watch(_drawerTabProvider);
    final showMoney = scope.can(Perms.financeSensitive) || scope.can(Perms.staffCompensation);
    final tabs = ['overview', if (showMoney) 'pay', 'access', 'activity'];
    final current = tabs.contains(tab) ? tab : 'overview';

    return RvDrawerShell(
      maxWidth: 780,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(22, 20, 14, 8),
          child: Row(children: [
            StaffAvatar(staff: st, size: 54),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(st.name, style: rvPj(19, c: Colors.white, w: FontWeight.w700, ls: -0.3)),
                const SizedBox(height: 3),
                Text([if (st.title.isNotEmpty) st.title, if (st.department.isNotEmpty) st.department].join(' · '), style: rvInter(12, c: AppColors.textTertiary)),
                const SizedBox(height: 6),
                Row(children: [
                  RvBadge(label: staffStatusLabel(st.status), color: staffStatusColor(st.status)),
                  if (scope.isStaff && scope.staffId == st.id) ...[const SizedBox(width: 6), const RvBadge(label: 'You', color: RvC.gold)],
                ]),
              ]),
            ),
            if (scope.can(Perms.staffEdit)) RvIconAction(icon: LucideIcons.pencil, tooltip: 'Edit profile', onTap: () => showStaffEditor(context, edit: st)),
            const SizedBox(width: 6),
            const RvCloseX(),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
          child: RvGlassTabs(
            items: tabs,
            labels: const {'overview': 'Overview', 'pay': 'Compensation', 'access': 'Access', 'activity': 'Activity'},
            value: current,
            expand: true,
            minItem: 100,
            onChanged: (v) => ref.read(_drawerTabProvider.notifier).state = v,
          ),
        ),
        Expanded(
          child: AnimatedSwitcher(
            duration: RvC.med,
            switchInCurve: RvC.ease,
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.015), end: Offset.zero).animate(a), child: c)),
            child: KeyedSubtree(
              key: ValueKey(current),
              child: switch (current) {
                'pay' => _PayTab(s: st),
                'access' => _AccessTab(s: st),
                'activity' => _ActivityTab(s: st),
                _ => _OverviewTab(s: st),
              },
            ),
          ),
        ),
      ]),
    );
  }
}

Widget _kv(String k, String v, {IconData? icon}) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: AppColors.textTertiary), const SizedBox(width: 8)],
        SizedBox(width: 150, child: Text(k, style: rvInter(12, c: AppColors.textTertiary))),
        Expanded(child: Text(v.isEmpty ? '—' : v, style: rvInter(12.5, c: AppColors.textPrimary))),
      ]),
    );

class _OverviewTab extends ConsumerWidget {
  const _OverviewTab({required this.s});
  final AppStaff s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(accessScopeProvider);
    final branches = (ref.watch(branchesProvider).asData?.value ?? const <AppBranch>[]).where((b) => !b.isCenter).toList();
    final self = scope.isStaff && scope.staffId == s.id;

    Future<void> setStatus(String status) async {
      final ok = await rvConfirm(
        context,
        title: tr(status == StaffStatus.inactive ? 'Deactivate this staff member?' : 'Change employment status?'),
        message: status == StaffStatus.inactive
            ? tr('They will be marked inactive, no new salary will accrue and their sign-in access will be disabled. History and payments are kept.')
            : '${tr('New status')}: ${tr(staffStatusLabel(status))}',
        confirmLabel: status == StaffStatus.inactive ? 'Deactivate' : 'Confirm',
        danger: status == StaffStatus.inactive,
      );
      if (!ok) return;
      try {
        await ref.read(staffActionsProvider).setStatus(s, status);
        if (context.mounted) Toast.show(context, title: 'Status updated', tone: StatusTone.positive);
      } catch (e) {
        if (context.mounted) Toast.show(context, title: 'Action failed', message: tr('$e'), tone: StatusTone.warning);
      }
    }

    return ListView(padding: const EdgeInsets.fromLTRB(22, 6, 22, 24), children: [
      RvPanel(
        title: 'Profile',
        icon: LucideIcons.user,
        child: Column(children: [
          _kv(tr('Phone number'), s.phone, icon: LucideIcons.phone),
          _kv(tr('Email address'), s.email, icon: LucideIcons.mail),
          _kv(tr('Job title / position'), s.title, icon: LucideIcons.briefcase),
          _kv(tr('Department'), s.department, icon: LucideIcons.layers),
          _kv(tr('Employment start date'), s.startDate > 0 ? rvDateMs(s.startDate) : '', icon: LucideIcons.calendar),
        ]),
      ),
      const SizedBox(height: 12),
      RvPanel(
        title: 'Branch assignment',
        icon: LucideIcons.building2,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (s.allBranches)
              const RvBadge(label: 'Center-wide (all branches)', color: RvC.sky, icon: LucideIcons.globe)
            else
              for (final b in s.branches) RvBadge(label: branchLabel(b, branches), color: RvC.sky, icon: LucideIcons.mapPin),
          ]),
          const SizedBox(height: 10),
          _kv(tr('Payroll branch'), branchLabel(s.homeBranch, branches), icon: LucideIcons.receipt),
        ]),
      ),
      const SizedBox(height: 12),
      RvPanel(
        title: 'Emergency contact',
        icon: LucideIcons.heartPulse,
        child: Column(children: [_kv(tr('Contact name'), s.emergencyName), _kv(tr('Contact phone'), s.emergencyPhone)]),
      ),
      if (s.notes.isNotEmpty) ...[
        const SizedBox(height: 12),
        RvPanel(title: 'Notes', icon: LucideIcons.stickyNote, child: Text(s.notes, style: rvInter(12.5, c: AppColors.textPrimary, h: 1.5))),
      ],
      const SizedBox(height: 12),
      RvPanel(
        title: 'Employment & status history',
        icon: LucideIcons.history,
        child: Column(children: [
          if (s.statusHistory.isEmpty) Text('No status changes recorded yet.', style: rvInter(12, c: AppColors.textTertiary)),
          for (final h in s.statusHistory.reversed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: staffStatusColor(h.status), shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Expanded(child: Text('${tr(staffStatusLabel(h.status))}${h.note.isNotEmpty ? ' · ${tr(h.note)}' : ''}', style: rvInter(12.5, c: AppColors.textPrimary))),
                Text('${rvDateMs(h.at)}${h.by.isNotEmpty ? ' · ${h.by}' : ''}', style: rvInter(11, c: AppColors.textTertiary)),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 16),
      if (!self)
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (s.status != StaffStatus.active && scope.can(Perms.staffEdit)) RvBtn(label: 'Mark active', icon: LucideIcons.userCheck, color: RvC.up, onTap: () => setStatus(StaffStatus.active)),
          if (s.status != StaffStatus.onLeave && s.status != StaffStatus.inactive && scope.can(Perms.staffEdit))
            RvBtn(label: 'Mark on leave', icon: LucideIcons.plane, color: RvC.amber, onTap: () => setStatus(StaffStatus.onLeave)),
          if (s.status != StaffStatus.inactive && scope.can(Perms.staffDeactivate)) RvBtn(label: 'Deactivate', icon: LucideIcons.userX, color: RvC.down, onTap: () => setStatus(StaffStatus.inactive)),
        ]),
    ]);
  }
}

class _PayTab extends ConsumerStatefulWidget {
  const _PayTab({required this.s});
  final AppStaff s;
  @override
  ConsumerState<_PayTab> createState() => _PayTabState();
}

class _PayTabState extends ConsumerState<_PayTab> {
  String _preset = 'this_month';

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final scope = ref.watch(accessScopeProvider);
    final txs = (ref.watch(staffTxProvider).asData?.value ?? const <StaffTx>[]).where((t) => t.staffId == s.id).toList();
    final span = spanForPreset(_preset, DateTime.now());
    final now = DateTime.now().millisecondsSinceEpoch;
    final p = staffPayroll(s, txs, fromMs: span.fromMs, toMs: span.toMs, asOfMs: math.min(span.toMs, now));
    final lifetime = staffPayroll(s, txs, fromMs: 0, toMs: now + kDayMsF, asOfMs: now);
    final canComp = scope.can(Perms.staffCompensation) && !(scope.isStaff && scope.staffId == s.id);
    final suggested = p.outstandingCents > 0 ? fromCents(p.outstandingCents) : s.salary;

    return ListView(padding: const EdgeInsets.fromLTRB(22, 6, 22, 24), children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final k in const ['this_month', 'last_month', 'this_year', 'all'])
          RvPickChip(label: tr(expensePresetLabels[k]!), selected: _preset == k, icon: LucideIcons.calendar, onTap: () => setState(() => _preset = k)),
      ]),
      const SizedBox(height: 12),
      LayoutBuilder(builder: (context, c) {
        final cols = c.maxWidth >= 600 ? 4 : 2;
        final w = (c.maxWidth - (cols - 1) * 8) / cols;
        final items = [
          RvMetric(label: 'Salary due', value: rvMoney(fromCents(p.dueCents)), color: Colors.white),
          RvMetric(label: 'Salary paid', value: rvMoney(fromCents(p.salaryPaidCents)), color: RvC.mint),
          RvMetric(label: 'Outstanding', value: rvMoney(fromCents(p.outstandingCents)), color: p.outstandingCents > 0 ? RvC.amber : AppColors.textTertiary),
          RvMetric(label: 'Bonuses & rewards', value: rvMoney(fromCents(p.rewardsCents)), color: RvC.gold),
          RvMetric(label: 'Advances', value: rvMoney(fromCents(p.advancesCents)), color: RvC.sky),
          RvMetric(label: 'Deductions', value: rvMoney(fromCents(p.deductionsCents)), color: RvC.down),
          RvMetric(label: 'Total paid out', value: rvMoney(fromCents(p.paidOutCents)), color: Colors.white),
          RvMetric(label: 'Lifetime rewards', value: rvMoney(fromCents(lifetime.rewardsCents)), color: RvC.gold),
        ];
        return Wrap(spacing: 8, runSpacing: 8, children: [for (final i in items) SizedBox(width: w, child: i)]);
      }),
      if (p.creditCents > 0) ...[
        const SizedBox(height: 8),
        RvMiniNote(icon: LucideIcons.info, color: RvC.sky, text: '${tr('Paid ahead')}: ${rvMoney(fromCents(p.creditCents))}. ${tr('It will be applied to upcoming salary.')}'),
      ],
      const SizedBox(height: 14),
      RvPanel(
        title: 'Base salary',
        icon: LucideIcons.wallet,
        child: Column(children: [
          _kv(tr('Salary amount'), s.salary > 0 ? rvMoney(s.salary) : '', icon: LucideIcons.wallet),
          _kv(tr('Payment frequency'), tr(frequencyLabel(s.frequency)), icon: LucideIcons.repeat),
          _kv(tr('Salary payment day'), payDayLabel(s), icon: LucideIcons.calendarClock),
          _kv(tr('Payroll tracked from'), rvDateMs(s.accrualStart), icon: LucideIcons.flag),
        ]),
      ),
      const SizedBox(height: 12),
      if (canComp)
        Wrap(spacing: 8, runSpacing: 8, children: [
          RvBtn(label: 'Record salary payment', icon: LucideIcons.wallet, color: RvC.up, filled: true, onTap: () => showTxEditor(context, staff: s, type: StaffTxType.salary, suggested: suggested)),
          RvBtn(label: 'Add bonus / reward', icon: LucideIcons.award, color: RvC.gold, onTap: () => showTxEditor(context, staff: s, type: StaffTxType.bonus)),
          RvBtn(label: 'Salary advance', icon: LucideIcons.banknote, color: RvC.sky, onTap: () => showTxEditor(context, staff: s, type: StaffTxType.advance)),
          RvBtn(label: 'Deduction', icon: LucideIcons.minusCircle, color: RvC.amber, onTap: () => showTxEditor(context, staff: s, type: StaffTxType.deduction)),
          RvBtn(label: 'Other adjustment', icon: LucideIcons.slidersHorizontal, color: AppColors.textSecondary, onTap: () => showTxEditor(context, staff: s, type: StaffTxType.adjustment)),
        ])
      else
        const RvMiniNote(icon: LucideIcons.lock, text: 'You can view compensation but not record or change it.'),
      const SizedBox(height: 14),
      RvPanel(
        title: 'Compensation & payment history',
        icon: LucideIcons.history,
        child: txs.isEmpty
            ? Text('No compensation recorded yet.', style: rvInter(12, c: AppColors.textTertiary))
            : Column(children: [for (final t in txs) _TxRow(t: t, staff: s, canEdit: canComp)]),
      ),
      const SizedBox(height: 12),
      RvPanel(
        title: 'Salary history',
        icon: LucideIcons.trendingUp,
        child: s.salaryHistory.isEmpty
            ? Text('No salary changes recorded.', style: rvInter(12, c: AppColors.textTertiary))
            : Column(children: [
                for (final h in s.salaryHistory.reversed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      Expanded(child: Text('${rvMoney(h.amount)} · ${tr(frequencyLabel(h.frequency))}', style: rvMono(12.5, c: Colors.white))),
                      Text(h.effectiveFrom > 0 ? '${tr('from')} ${rvDateMs(h.effectiveFrom)}' : tr('Initial salary'), style: rvInter(11, c: AppColors.textTertiary)),
                    ]),
                  ),
              ]),
      ),
    ]);
  }
}

class _TxRow extends ConsumerWidget {
  const _TxRow({required this.t, required this.staff, required this.canEdit});
  final StaffTx t;
  final AppStaff staff;
  final bool canEdit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ded = t.type == StaffTxType.deduction;
    final color = t.isVoid ? const Color(0xFF8E8B95) : (ded ? RvC.amber : (StaffTxType.isReward(t.type) ? RvC.gold : RvC.mint));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.025), borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.hairline)),
      child: Row(children: [
        Icon(ded ? LucideIcons.minusCircle : (StaffTxType.isReward(t.type) ? LucideIcons.award : LucideIcons.wallet), size: 16, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(StaffTxType.label(t.type), style: rvInter(12.5, c: t.isVoid ? AppColors.textTertiary : AppColors.textPrimary, w: FontWeight.w500))),
              if (t.isVoid) ...[const SizedBox(width: 6), const RvBadge(label: 'Reversed', color: Color(0xFF8E8B95))],
              if (!t.isVoid && !t.paid) ...[const SizedBox(width: 6), const RvBadge(label: 'Unpaid', color: RvC.amber)],
              if (t.expenseId.isNotEmpty) ...[const SizedBox(width: 6), Tooltip(message: tr('Linked expense'), child: const Icon(LucideIcons.link, size: 12, color: RvC.sky))],
            ]),
            const SizedBox(height: 2),
            Text(
              [rvDateMs(t.date), if (t.reason.isNotEmpty) t.reason, if (t.method.isNotEmpty) tr(paymentMethodLabel(t.method)), if (t.createdByName.isNotEmpty) t.createdByName].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: rvInter(11, c: AppColors.textTertiary),
            ),
            if (t.isVoid && t.voidReason.isNotEmpty) Text('${tr('Reversal reason')}: ${t.voidReason}', style: rvInter(11, c: AppColors.textTertiary)),
          ]),
        ),
        const SizedBox(width: 8),
        Text('${ded ? '−' : ''}${rvMoney(t.amount)}', style: rvMono(13, c: color, w: FontWeight.w600).copyWith(decoration: t.isVoid ? TextDecoration.lineThrough : null)),
        if (canEdit && !t.isVoid) ...[
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            tooltip: tr('Actions'),
            color: const Color(0xFF1A0F14),
            icon: const Icon(LucideIcons.moreVertical, size: 15, color: AppColors.textTertiary),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: Colors.white.withValues(alpha: 0.09))),
            onSelected: (v) async {
              switch (v) {
                case 'edit':
                  showTxEditor(context, staff: staff, edit: t);
                case 'paid':
                  try {
                    await ref.read(staffActionsProvider).markTxPaid(t);
                    if (context.mounted) Toast.show(context, title: 'Marked as paid', tone: StatusTone.positive);
                  } catch (e) {
                    if (context.mounted) Toast.show(context, title: 'Action failed', message: tr('$e'), tone: StatusTone.warning);
                  }
                case 'void':
                  await confirmVoidTx(context, ref, t);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text('Edit', style: rvInter(12.5, c: Colors.white))),
              if (!t.paid) PopupMenuItem(value: 'paid', child: Text('Mark as paid', style: rvInter(12.5, c: RvC.mint))),
              PopupMenuItem(value: 'void', child: Text('Reverse', style: rvInter(12.5, c: RvC.down))),
            ],
          ),
        ],
      ]),
    );
  }
}

class _AccessTab extends ConsumerStatefulWidget {
  const _AccessTab({required this.s});
  final AppStaff s;
  @override
  ConsumerState<_AccessTab> createState() => _AccessTabState();
}

class _AccessTabState extends ConsumerState<_AccessTab> {
  Set<String>? _draft;
  bool _saving = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final scope = ref.watch(accessScopeProvider);
    final self = scope.isStaff && scope.staffId == s.id;
    final canPerms = scope.can(Perms.staffPermissions) && !self;
    final canAccounts = scope.can(Perms.staffAccounts) && !self;
    final grantable = scope.isOwner ? Perms.all : scope.permissions;
    final value = _draft ?? s.permissions;
    final dirty = _draft != null && (_draft!.length != s.permissions.length || !_draft!.containsAll(s.permissions));
    final acc = s.account;

    Future<void> toggleAccount(bool active) async {
      final ok = await rvConfirm(
        context,
        title: tr(active ? 'Enable sign-in?' : 'Disable sign-in?'),
        message: tr(active
            ? 'This staff member will be able to use “Switch user” again with their email and password.'
            : 'This staff member will no longer be able to switch into the console. If they are signed in now, the console locks immediately.'),
        confirmLabel: active ? 'Enable' : 'Disable',
        danger: !active,
      );
      if (!ok) return;
      try {
        await ref.read(staffActionsProvider).setAccountStatus(s, active);
        if (mounted) Toast.show(context, title: active ? 'Sign-in enabled' : 'Sign-in disabled', tone: StatusTone.positive);
      } catch (e) {
        if (mounted) Toast.show(context, title: 'Action failed', message: tr('$e'), tone: StatusTone.warning);
      }
    }

    Future<void> savePerms() async {
      if (_saving || _draft == null) return;
      setState(() => _saving = true);
      try {
        await ref.read(staffActionsProvider).setPermissions(s, _draft!);
        if (!mounted) return;
        setState(() => _draft = null);
        Toast.show(context, title: 'Permissions saved', tone: StatusTone.positive);
      } catch (e) {
        if (mounted) Toast.show(context, title: 'Could not save', message: tr('$e'), tone: StatusTone.warning);
      } finally {
        if (mounted) setState(() => _saving = false);
      }
    }

    return ListView(padding: const EdgeInsets.fromLTRB(22, 6, 22, 24), children: [
      RvPanel(
        title: 'Sign-in account',
        icon: LucideIcons.keyRound,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!acc.exists) ...[
            Text('This staff member has no sign-in yet.', style: rvInter(12.5, c: AppColors.textPrimary)),
            const SizedBox(height: 4),
            Text('Create one to let them use the console with only the permissions you choose.', style: rvInter(11.5, c: AppColors.textTertiary)),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: RvBtn(
                label: 'Create Sign In',
                icon: LucideIcons.keyRound,
                filled: true,
                onTap: canAccounts && !s.isInactive ? () => showCreateSignIn(context, s) : null,
              ),
            ),
            if (s.isInactive) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Reactivate this staff member before creating a sign-in.', style: rvInter(11, c: AppColors.textTertiary))),
            if (!canAccounts && !self) Padding(padding: const EdgeInsets.only(top: 8), child: Text('You need the “Create accounts” permission.', style: rvInter(11, c: AppColors.textTertiary))),
          ] else ...[
            _kv(tr('Email'), acc.email, icon: LucideIcons.mail),
            _kv(tr('Status'), tr(acc.isActive ? 'Active' : 'Disabled'), icon: acc.isActive ? LucideIcons.checkCircle2 : LucideIcons.ban),
            _kv(tr('Created'), '${rvDateMs(acc.createdAt)}${acc.createdBy.isNotEmpty ? ' · ${acc.createdBy}' : ''}', icon: LucideIcons.calendar),
            const SizedBox(height: 4),
            if (canAccounts)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: acc.isActive
                    ? RvBtn(label: 'Disable sign-in', icon: LucideIcons.lock, color: RvC.down, onTap: () => toggleAccount(false))
                    : RvBtn(label: 'Enable sign-in', icon: LucideIcons.unlock, color: RvC.up, onTap: s.isInactive ? null : () => toggleAccount(true)),
              ),
            const SizedBox(height: 8),
            const RvMiniNote(
              icon: LucideIcons.info,
              text: 'Disabling blocks this sign-in inside Revline immediately. To delete the login itself or reset its password, use Firebase Console → Authentication (not possible from the browser without a backend).',
            ),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      RvPanel(
        title: 'Permissions',
        icon: LucideIcons.shieldCheck,
        trailing: dirty
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                RvTap(radius: 8, onTap: () => setState(() => _draft = null), child: Padding(padding: const EdgeInsets.all(6), child: Text('Discard', style: rvInter(11.5, c: AppColors.textTertiary)))),
                const SizedBox(width: 4),
                RvBtn(label: _saving ? 'Saving…' : 'Save', icon: LucideIcons.check, filled: true, onTap: _saving ? null : savePerms),
              ])
            : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (self) const Padding(padding: EdgeInsets.only(bottom: 10), child: RvMiniNote(icon: LucideIcons.lock, text: 'You cannot change your own permissions.')),
          if (!canPerms && !self) const Padding(padding: EdgeInsets.only(bottom: 10), child: RvMiniNote(icon: LucideIcons.lock, text: 'You can view these permissions but not change them.')),
          PermissionEditor(value: value, grantable: grantable, readOnly: !canPerms, onChanged: (v) => setState(() => _draft = v)),
        ]),
      ),
    ]);
  }
}

class _ActivityTab extends ConsumerStatefulWidget {
  const _ActivityTab({required this.s});
  final AppStaff s;
  @override
  ConsumerState<_ActivityTab> createState() => _ActivityTabState();
}

class _ActivityTabState extends ConsumerState<_ActivityTab> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  static String _label(String a) => switch (a) {
        'created' => 'Profile created',
        'profile_updated' => 'Profile updated',
        'salary_changed' => 'Salary changed',
        'status_changed' => 'Status changed',
        'note' => 'Note',
        'tx_salary' => 'Salary payment recorded',
        'tx_bonus' => 'Bonus recorded',
        'tx_reward' => 'Performance reward recorded',
        'tx_special' => 'Special reward recorded',
        'tx_advance' => 'Salary advance recorded',
        'tx_deduction' => 'Deduction recorded',
        'tx_adjustment' => 'Adjustment recorded',
        'tx_edited' => 'Compensation edited',
        'tx_paid' => 'Marked as paid',
        'tx_reversed' => 'Compensation reversed',
        'permissions_changed' => 'Permissions changed',
        'account_created' => 'Sign-in created',
        'account_enabled' => 'Sign-in enabled',
        'account_disabled' => 'Sign-in disabled',
        'signed_in' => 'Signed in',
        _ => a,
      };

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final scope = ref.watch(accessScopeProvider);
    final logs = (ref.watch(staffLogProvider).asData?.value ?? const <StaffLogEntry>[]).where((l) => l.staffId == s.id).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(22, 6, 22, 24), children: [
      if (scope.can(Perms.staffEdit)) ...[
        Row(children: [
          Expanded(child: RvField(controller: _note, hint: 'Add an internal note…', icon: LucideIcons.stickyNote)),
          const SizedBox(width: 8),
          RvBtn(
            label: 'Add',
            icon: LucideIcons.plus,
            onTap: () async {
              final t = _note.text.trim();
              if (t.isEmpty) return;
              try {
                await ref.read(staffActionsProvider).addNote(s, t);
                _note.clear();
              } catch (e) {
                if (context.mounted) Toast.show(context, title: 'Could not save', message: tr('$e'), tone: StatusTone.warning);
              }
            },
          ),
        ]),
        const SizedBox(height: 14),
      ],
      if (logs.isEmpty) Text('No activity yet.', style: rvInter(12, c: AppColors.textTertiary)),
      for (final l in logs)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(margin: const EdgeInsets.only(top: 5), width: 7, height: 7, decoration: BoxDecoration(color: l.action == 'note' ? RvC.gold : RvC.redHi, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_label(l.action), style: rvInter(12.5, c: AppColors.textPrimary, w: FontWeight.w500)),
                if (l.detail.isNotEmpty) Text(l.detail, style: rvInter(11.5, c: AppColors.textSecondary, h: 1.4)),
                Text('${l.at > 0 ? Fmt.dateTime(DateTime.fromMillisecondsSinceEpoch(l.at)) : ''}${l.by.isNotEmpty ? ' · ${l.by}' : ''}', style: rvInter(10.5, c: AppColors.textTertiary)),
              ]),
            ),
          ]),
        ),
    ]);
  }
}

/// Router için: query parametresinden açılacak personel.
Widget buildStaffPage(GoRouterState s) => StaffPage(openId: s.uri.queryParameters['open']);
