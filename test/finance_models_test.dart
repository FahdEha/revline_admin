// Gider, bordro ve izin modelinin saf hesaplama testleri (VM üzerinde çalışır).
//   flutter test test/finance_models_test.dart

import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/data/models/finance_models.dart';

int ms(int y, int m, int d) => DateTime(y, m, d).millisecondsSinceEpoch;

AppExpense exp(String id, double amount, double paid, int date, {String cat = 'rent', bool isVoid = false, bool approved = true}) =>
    AppExpense(id: id, title: id, category: cat, amount: amount, paidAmount: paid, date: date, isVoid: isVoid, approved: approved);

AppStaff staff({
  String id = 's1',
  double salary = 3000,
  String freq = SalaryFrequency.monthly,
  int payDay = 0,
  int start = 0,
  int payrollFrom = 0,
  String status = StaffStatus.active,
  List<SalaryChange> salaryHistory = const [],
  List<StatusChange> statusHistory = const [],
  Set<String> perms = const {},
  StaffAccount account = const StaffAccount(uid: 'u1', status: 'active'),
  bool allBranches = true,
  Set<String> branches = const {},
}) =>
    AppStaff(
      id: id,
      name: 'Staff $id',
      salary: salary,
      frequency: freq,
      payDay: payDay,
      startDate: start,
      payrollFrom: payrollFrom,
      createdAt: start,
      status: status,
      salaryHistory: salaryHistory,
      statusHistory: statusHistory,
      permissions: perms,
      account: account,
      allBranches: allBranches,
      branches: branches,
    );

StaffTx tx(String id, String type, double amount, int date, {String staffId = 's1', bool paid = true, bool isVoid = false}) =>
    StaffTx(id: id, staffId: staffId, staffName: 'Staff $staffId', type: type, amount: amount, date: date, paid: paid, isVoid: isVoid);

void main() {
  group('money', () {
    test('cents round-trip avoids float drift', () {
      expect(toCents(0.1 + 0.2), 30);
      expect(fromCents(toCents(19.999)), 20.0);
      expect(money2(10.005), closeTo(10.01, 0.0001));
      expect(toCents(double.nan), 0);
      expect(toCents(null), 0);
    });

    test('parseAmount accepts only positive finite amounts', () {
      expect(parseAmount('1,250.50'), 1250.5);
      expect(parseAmount(' 99 '), 99);
      expect(parseAmount('0'), isNull);
      expect(parseAmount('-5'), isNull);
      expect(parseAmount('abc'), isNull);
      expect(parseAmount(''), isNull);
      expect(parseAmount('2000000000'), isNull);
    });

    test('expense status derives from amount and paid', () {
      expect(ExpenseStatus.derive(100, 0), ExpenseStatus.unpaid);
      expect(ExpenseStatus.derive(100, 40), ExpenseStatus.partial);
      expect(ExpenseStatus.derive(100, 100), ExpenseStatus.paid);
      expect(ExpenseStatus.derive(100, 120), ExpenseStatus.paid);
    });
  });

  group('categories', () {
    test('at least 19 categories with unique keys', () {
      final keys = ExpenseCategories.all.map((c) => c.key).toList();
      expect(keys.length, greaterThanOrEqualTo(19));
      expect(keys.toSet().length, keys.length);
      expect(ExpenseCategories.isStaff(ExpenseCategories.salaries), isTrue);
      expect(ExpenseCategories.isStaff('rent'), isFalse);
      expect(ExpenseCategories.of('does_not_exist').key, ExpenseCategories.other);
    });
  });

  group('summarizeExpenses', () {
    test('paid + outstanding = incurred; void excluded; range applied', () {
      final list = [
        exp('a', 100, 100, ms(2026, 3, 5)),
        exp('b', 200, 50, ms(2026, 3, 10), cat: 'water'),
        exp('c', 80, 0, ms(2026, 3, 12), approved: false),
        exp('d', 999, 0, ms(2026, 3, 15), isVoid: true),
        exp('e', 500, 500, ms(2026, 4, 2)),
      ];
      final s = summarizeExpenses(list, fromMs: ms(2026, 3, 1), toMs: ms(2026, 4, 1), nowMs: ms(2026, 3, 20));
      expect(s.total, 380);
      expect(s.paid, 150);
      expect(s.outstanding, 230);
      expect(s.paidCents + s.outstandingCents, s.totalCents);
      expect(s.count, 3);
      expect(s.pendingApproval, 1);
      expect(s.byCategoryCents['rent'], 18000);
      expect(s.byCategoryCents['water'], 20000);
    });

    test('overpayment never makes outstanding negative', () {
      final s = summarizeExpenses([exp('a', 100, 150, ms(2026, 1, 1))]);
      expect(s.paid, 100);
      expect(s.outstanding, 0);
    });
  });

  group('staff transactions → expenses', () {
    test('deterministic expense id and category per type', () {
      final t = tx('T1', StaffTxType.salary, 3000, ms(2026, 3, 31));
      final e = t.toExpense(createdByName: 'Owner', createdById: 'owner')!;
      expect(e.id, 'stx_T1');
      expect(e.id, expenseIdForStaffTx('T1'));
      expect(e.category, ExpenseCategories.salaries);
      expect(e.source, 'staff');
      expect(e.staffTxId, 'T1');
      expect(e.paidAmount, 3000);
      expect(tx('T2', StaffTxType.bonus, 100, 0).toExpense(createdByName: 'Owner', createdById: 'owner')!.category, ExpenseCategories.staffBonuses);
      expect(tx('T3', StaffTxType.reward, 100, 0).toExpense(createdByName: 'Owner', createdById: 'owner')!.category, ExpenseCategories.staffBonuses);
      expect(tx('T4', StaffTxType.advance, 100, 0).toExpense(createdByName: 'Owner', createdById: 'owner')!.category, ExpenseCategories.staffAdvances);
      expect(tx('T5', StaffTxType.adjustment, 100, 0).toExpense(createdByName: 'Owner', createdById: 'owner')!.category, ExpenseCategories.staffAdjustments);
    });

    test('deduction creates no expense', () {
      expect(tx('T6', StaffTxType.deduction, 100, 0).toExpense(createdByName: 'Owner', createdById: 'owner'), isNull);
      expect(tx('T6', StaffTxType.deduction, 100, 0).createsExpense, isFalse);
    });

    test('unpaid reward is an outstanding payable; salary is always paid', () {
      final r = tx('T7', StaffTxType.bonus, 250, ms(2026, 3, 1), paid: false).toExpense(createdByName: 'Owner', createdById: 'owner')!;
      expect(r.paidAmount, 0);
      expect(r.outstanding, 250);
      final s = tx('T8', StaffTxType.salary, 250, ms(2026, 3, 1), paid: false).toExpense(createdByName: 'Owner', createdById: 'owner')!;
      expect(s.paidAmount, 250);
    });

    test('reversed transaction produces a void expense', () {
      expect(tx('T9', StaffTxType.salary, 100, 0, isVoid: true).toExpense(createdByName: 'Owner', createdById: 'owner')!.isVoid, isTrue);
    });
  });

  group('salaryDues', () {
    test('monthly, last day of month, from accrual start', () {
      final s = staff(start: ms(2026, 1, 15));
      final dues = salaryDues(s, ms(2026, 1, 1), ms(2026, 4, 1));
      expect(dues.map((d) => DateTime.fromMillisecondsSinceEpoch(d.atMs).day).toList(), [31, 28, 31]);
      expect(dues.every((d) => d.amount == 3000), isTrue);
    });

    test('monthly pay day clamps to short months', () {
      final s = staff(payDay: 31, start: ms(2026, 1, 1));
      final dues = salaryDues(s, ms(2026, 2, 1), ms(2026, 3, 1));
      expect(dues.length, 1);
      expect(DateTime.fromMillisecondsSinceEpoch(dues.single.atMs).day, 28);
    });

    test('nothing accrues before payroll tracking starts', () {
      final s = staff(start: ms(2025, 1, 1), payrollFrom: ms(2026, 3, 1));
      expect(salaryDues(s, ms(2025, 1, 1), ms(2026, 3, 1)), isEmpty);
      expect(salaryDues(s, ms(2025, 1, 1), ms(2026, 4, 1)).length, 1);
    });

    test('weekly defaults to Thursday', () {
      final s = staff(freq: SalaryFrequency.weekly, salary: 700, start: ms(2026, 3, 1));
      final dues = salaryDues(s, ms(2026, 3, 1), ms(2026, 4, 1));
      expect(dues.length, 4);
      expect(dues.every((d) => DateTime.fromMillisecondsSinceEpoch(d.atMs).weekday == DateTime.thursday), isTrue);
    });

    test('inactive staff accrue nothing; history decides per pay date', () {
      expect(salaryDues(staff(status: StaffStatus.inactive, start: ms(2026, 1, 1)), ms(2026, 1, 1), ms(2026, 6, 1)), isEmpty);
      final s = staff(start: ms(2026, 1, 1), statusHistory: [
        StatusChange(status: StaffStatus.active, at: ms(2026, 1, 1)),
        StatusChange(status: StaffStatus.inactive, at: ms(2026, 3, 1)),
      ]);
      expect(salaryDues(s, ms(2026, 1, 1), ms(2026, 6, 1)).length, 2);
    });

    test('salary history: old periods keep the old amount', () {
      final s = staff(start: ms(2026, 1, 1), salary: 4000, salaryHistory: [
        SalaryChange(amount: 3000, frequency: SalaryFrequency.monthly, effectiveFrom: ms(2026, 1, 1), at: ms(2026, 1, 1)),
        SalaryChange(amount: 4000, frequency: SalaryFrequency.monthly, effectiveFrom: ms(2026, 3, 1), at: ms(2026, 3, 1)),
      ]);
      final dues = salaryDues(s, ms(2026, 1, 1), ms(2026, 5, 1));
      expect(dues.map((d) => d.amount).toList(), [3000, 3000, 4000, 4000]);
    });
  });

  group('staffPayroll', () {
    test('outstanding = dues − (salary + advances + deductions); voided ignored', () {
      final s = staff(start: ms(2026, 1, 1));
      final txs = [
        tx('a', StaffTxType.salary, 3000, ms(2026, 1, 31)),
        tx('b', StaffTxType.advance, 500, ms(2026, 2, 10)),
        tx('c', StaffTxType.deduction, 200, ms(2026, 2, 20)),
        tx('d', StaffTxType.salary, 9999, ms(2026, 2, 21), isVoid: true),
        tx('e', StaffTxType.bonus, 300, ms(2026, 2, 22), paid: false),
        tx('f', StaffTxType.salary, 1000, ms(2026, 2, 1), staffId: 'other'),
      ];
      final p = staffPayroll(s, txs, fromMs: ms(2026, 2, 1), toMs: ms(2026, 3, 1), asOfMs: ms(2026, 3, 1));
      // Ocak + Şubat = 6000 doğdu; 3000 + 500 + 200 kapandı.
      expect(fromCents(p.outstandingCents), 2300);
      expect(fromCents(p.dueCents), 3000);
      expect(fromCents(p.advancesCents), 500);
      expect(fromCents(p.deductionsCents), 200);
      expect(fromCents(p.rewardsCents), 300);
      expect(fromCents(p.rewardsUnpaidCents), 300);
      expect(fromCents(p.paidOutCents), 500);
    });

    test('team totals never offset one person\'s overpayment against another\'s debt', () {
      final a = staff(id: 'a', start: ms(2026, 1, 1));
      final b = staff(id: 'b', start: ms(2026, 1, 1));
      final txs = [tx('x', StaffTxType.salary, 9000, ms(2026, 1, 31), staffId: 'a')];
      final t = teamPayroll([a, b], txs, fromMs: ms(2026, 1, 1), toMs: ms(2026, 2, 1), asOfMs: ms(2026, 2, 1));
      expect(fromCents(t.outstandingCents), 3000);
    });
  });

  group('permissions', () {
    test('owner can do everything; locked can do nothing', () {
      const o = AccessScope.owner();
      expect(o.can(Perms.expensesDelete), isTrue);
      expect(o.canRoute('/app/subscription'), isTrue);
      const l = AccessScope.locked();
      expect(l.can(Perms.dashboardView), isFalse);
      expect(l.canRoute('/app/dashboard'), isFalse);
      expect(l.firstAllowedRoute(), isNull);
    });

    test('staff see only granted routes; owner-only routes stay closed', () {
      final sc = AccessScope.staff(staff(perms: {Perms.invoicesView, Perms.expensesView}));
      expect(sc.canRoute('/app/invoices'), isTrue);
      expect(sc.canRoute('/app/expenses?x=1'), isTrue);
      expect(sc.canRoute('/app/staff'), isFalse);
      expect(sc.canRoute('/app/subscription'), isFalse);
      expect(sc.canRoute('/app/code'), isFalse);
      expect(sc.canRoute('/app/unknown'), isFalse);
      expect(sc.firstAllowedRoute(), '/app/invoices');
    });

    test('disabled account or inactive staff locks the scope', () {
      expect(AccessScope.staff(staff(perms: {Perms.dashboardView}, account: const StaffAccount(uid: 'u', status: 'disabled'))).locked, isTrue);
      expect(AccessScope.staff(staff(perms: {Perms.dashboardView}, status: StaffStatus.inactive)).locked, isTrue);
    });

    test('branch scoping', () {
      final sc = AccessScope.staff(staff(perms: {Perms.dashboardView}, allBranches: false, branches: {'b1'}));
      expect(sc.canBranch('b1'), isTrue);
      expect(sc.canBranch(kMainBranchKey), isFalse);
      expect(AccessScope.staff(staff(perms: {Perms.dashboardView})).canBranch('anything'), isTrue);
    });

    test('no self-escalation and no granting beyond own permissions', () {
      final mgr = AccessScope.staff(staff(id: 'm', perms: {Perms.staffPermissions, Perms.staffView, Perms.invoicesView}));
      expect(mgr.canAssignPermissions(targetStaffId: 'm', current: const {}, requested: {Perms.invoicesView}).allowed, isFalse);
      expect(mgr.canAssignPermissions(targetStaffId: 'x', current: const {}, requested: {Perms.invoicesView}).allowed, isTrue);
      expect(mgr.canAssignPermissions(targetStaffId: 'x', current: const {}, requested: {Perms.expensesDelete}).allowed, isFalse);
      // Sahip olmadığı bir izni geri almak da yasak.
      expect(mgr.canAssignPermissions(targetStaffId: 'x', current: {Perms.expensesDelete}, requested: const {}).allowed, isFalse);
      final plain = AccessScope.staff(staff(id: 'p', perms: {Perms.staffView}));
      expect(plain.canAssignPermissions(targetStaffId: 'x', current: const {}, requested: const {}).allowed, isFalse);
      expect(const AccessScope.owner().canAssignPermissions(targetStaffId: 'x', current: const {}, requested: {Perms.financeSensitive}).allowed, isTrue);
    });

    test('sanitize drops unknown keys; every route permission exists', () {
      expect(Perms.sanitize({'invoices.view', 'root.everything'}), {'invoices.view'});
      for (final p in Perms.routeView.values) {
        expect(Perms.all.contains(p), isTrue, reason: p);
      }
      expect(permKeyToDb('invoices.view'), 'invoices_view');
    });

    test('permissions round-trip through RTDB keys', () {
      final s = AppStaff.fromMap('s', {
        'name': 'A',
        'permissions': {'invoices_view': true, 'expenses_create': true, 'bogus_key': true, 'staff_view': false},
      });
      expect(Perms.sanitize(s.permissions), {Perms.invoicesView, Perms.expensesCreate});
    });
  });

  group('branches & presets', () {
    test('branch roots', () {
      expect(branchRootFor('M', kMainBranchKey), 'merchants/M');
      expect(branchRootFor('M', ''), 'merchants/M');
      expect(branchRootFor('M', 'b1'), 'merchants/M/branchData/b1');
      expect(branchKeyFor(null), kMainBranchKey);
      expect(branchKeyFor('b1'), 'b1');
    });

    test('date presets are half-open and ordered', () {
      final now = DateTime(2026, 3, 18, 15);
      final m = spanForPreset('this_month', now);
      expect(m.fromMs, ms(2026, 3, 1));
      expect(m.has(ms(2026, 3, 18)), isTrue);
      final lm = spanForPreset('last_month', now);
      expect(lm.fromMs, ms(2026, 2, 1));
      expect(lm.toMs, ms(2026, 3, 1));
      final w = spanForPreset('this_week', now);
      expect(DateTime.fromMillisecondsSinceEpoch(w.fromMs).weekday, DateTime.monday);
      expect(w.fromMs <= ms(2026, 3, 18), isTrue);
    });
  });

  test('weekly email contract keeps paid and outstanding separate', () {
    final sum = summarizeExpenses([exp('a', 100, 40, ms(2026, 3, 1))]);
    final c = weeklyFinanceContract(expenses: sum, payroll: StaffPayroll.zero, activeStaff: 2);
    expect(c['expensesTotal'], 100);
    expect(c['expensesPaid'], 40);
    expect(c['expensesOutstanding'], 60);
    expect(c['activeStaff'], 2);
  });
}
