// lib/data/models/finance_models.dart
//
// Expenses + Staff (personel) modülleri için SAF Dart modeller ve hesaplamalar.
// Flutter / Firebase içermez → VM testlerinden doğrudan import edilebilir.
//
// RTDB yerleşimi (mevcut dataRootProvider kuralına uyar):
//   {dataRoot}/expenses/{expenseId}          gider kaydı (şube kapsamlı)
//   {dataRoot}/expenseLog/{pushId}           gider denetim kaydı
//   merchants/{mid}/staff/{staffId}          personel profili (merkez kapsamlı, şube ataması alanla)
//   merchants/{mid}/staffTransactions/{txId} maaş / prim / avans / kesinti hareketleri
//   merchants/{mid}/staffLog/{pushId}        personel denetim / aktivite kaydı
//
// Para: RTDB'de mevcut kurala uygun olarak EGP cinsinden double (2 ondalık) saklanır;
// toplamalar kuruş (int) üzerinden yapılır → kayan nokta hatası birikmez.

// ───────────────────────────── Money ─────────────────────────────

/// Kuruş (1/100) cinsinden tam sayı.
int toCents(num? v) {
  if (v == null) return 0;
  final d = v.toDouble();
  if (d.isNaN || d.isInfinite) return 0;
  return (d * 100).round();
}

double fromCents(int c) => c / 100.0;

/// 2 ondalığa yuvarlanmış para değeri (saklama biçimi).
double money2(num? v) => fromCents(toCents(v));

/// Formdan gelen tutar metni → pozitif, sonlu, makul tutar ya da null.
double? parseAmount(String raw, {double max = 1e9}) {
  final s = raw.trim().replaceAll(' ', '').replaceAll(',', '');
  if (s.isEmpty) return null;
  final v = double.tryParse(s);
  if (v == null || v.isNaN || v.isInfinite || v <= 0 || v > max) return null;
  final r = money2(v);
  return r <= 0 ? null : r;
}

double _d(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

int _i(dynamic v) {
  if (v == null) return 0;
  if (v is int) return v;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? 0;
}

String _s(dynamic v) => v == null ? '' : v.toString();

/// Saniye/ms karışık zaman damgalarını ms'ye çevirir.
int normMs(dynamic v) {
  final n = _i(v);
  if (n <= 0) return 0;
  return n < 100000000000 ? n * 1000 : n;
}

Map<String, dynamic> _map(dynamic v) {
  if (v is Map) return v.map((k, val) => MapEntry(k.toString(), val));
  return <String, dynamic>{};
}

const int kDayMsF = 86400000;

// ───────────────────────────── Categories ─────────────────────────────

class ExpenseCategory {
  const ExpenseCategory(this.key, this.label, {this.staff = false, this.group = 'operating'});
  final String key;

  /// İngilizce kaynak etiket (i18n sözlüğü ile çevrilir).
  final String label;

  /// Personel ücret / tazminat kategorisi mi?
  final bool staff;

  /// operating | staff | finance | supplier | other
  final String group;
}

/// Tek kaynak: kategori anahtarları RTDB'de saklanır, etiketler buradan gelir.
/// Yeni kategori eklemek = bu listeye bir satır + sözlükte Arapça karşılık.
abstract final class ExpenseCategories {
  static const salaries = 'salaries';
  static const staffBonuses = 'staff_bonuses';
  static const staffAdvances = 'staff_advances';
  static const staffAdjustments = 'staff_adjustments';
  static const other = 'other';

  /// Stok alımı: teslim alma / satın alma sırasında otomatik yazılır (elle seçilmez).
  static const stockPurchases = 'stock_purchases';

  static const List<ExpenseCategory> all = [
    ExpenseCategory(salaries, 'Salaries', staff: true, group: 'staff'),
    ExpenseCategory(staffBonuses, 'Staff Bonuses & Rewards', staff: true, group: 'staff'),
    ExpenseCategory(staffAdvances, 'Staff Advances', staff: true, group: 'staff'),
    ExpenseCategory(staffAdjustments, 'Staff Deductions / Adjustments', staff: true, group: 'staff'),
    ExpenseCategory('rent', 'Rent'),
    ExpenseCategory('electricity', 'Electricity'),
    ExpenseCategory('water', 'Water'),
    ExpenseCategory('internet', 'Internet & Telecommunications'),
    ExpenseCategory('equipment', 'Equipment & Tools'),
    ExpenseCategory('maintenance', 'Maintenance & Repairs'),
    ExpenseCategory('cleaning', 'Cleaning & Supplies'),
    ExpenseCategory('office', 'Office Expenses'),
    ExpenseCategory('fuel', 'Fuel & Transportation'),
    ExpenseCategory('marketing', 'Marketing & Advertising'),
    ExpenseCategory('software', 'Software & Subscriptions'),
    ExpenseCategory('taxes', 'Taxes & Government Fees', group: 'finance'),
    ExpenseCategory('bank_fees', 'Bank & Payment Fees', group: 'finance'),
    ExpenseCategory('suppliers', 'Supplier Payments', group: 'supplier'),
    ExpenseCategory(other, 'Other Expenses', group: 'other'),
    ExpenseCategory(stockPurchases, 'Stock Purchases', group: 'supplier'),
  ];

  static final Map<String, ExpenseCategory> _byKey = {for (final c in all) c.key: c};

  /// Bilinmeyen / eski anahtarlar "Other" kategorisine düşer (veri kaybolmaz, anahtar korunur).
  static ExpenseCategory of(String key) => _byKey[key] ?? _byKey[other]!;
  static bool isKnown(String key) => _byKey.containsKey(key);
  static bool isStaff(String key) => _byKey[key]?.staff ?? false;
  static List<ExpenseCategory> get manualChoices => [for (final c in all) if (c.key != stockPurchases) c];
}

// ───────────────────────────── Expense ─────────────────────────────

abstract final class ExpenseStatus {
  static const paid = 'paid';
  static const unpaid = 'unpaid';
  static const partial = 'partial';
  static const values = [paid, partial, unpaid];

  static String derive(double amountValue, double paidValue) {
    final a = toCents(amountValue), p = toCents(paidValue);
    if (p <= 0) return unpaid;
    if (p >= a) return paid;
    return partial;
  }
}

const expensePaymentMethods = ['cash', 'bank', 'instapay', 'card', 'cheque', 'wallet'];

class AppExpense {
  AppExpense({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    required this.paidAmount,
    this.currency = 'EGP',
    required this.date,
    this.method = '',
    this.payee = '',
    this.payeeType = '',
    this.dueDate = 0,
    this.paidAt = 0,
    this.reference = '',
    this.notes = '',
    this.createdById = '',
    this.createdByName = '',
    this.createdAt = 0,
    this.updatedAt = 0,
    this.approved = true,
    this.approvedByName = '',
    this.source = 'manual',
    this.staffId = '',
    this.staffTxId = '',
    this.supplierId = '',
    this.orderId = '',
    this.receiptId = '',
    this.productId = '',
    this.isVoid = false,
    this.branchKey = '',
  });

  final String id;
  final String title;
  final String category;
  final double amount;
  final double paidAmount;
  final String currency;

  /// Giderin tahakkuk tarihi (ms).
  final int date;
  final String method;
  final String payee;

  /// supplier | staff | other | ''
  final String payeeType;
  final int dueDate;
  final int paidAt;
  final String reference;
  final String notes;
  final String createdById;
  final String createdByName;
  final int createdAt;
  final int updatedAt;
  final bool approved;
  final String approvedByName;

  /// manual | staff (personel hareketine bağlı; yalnızca Staff modülünden değiştirilir)
  /// | purchase (stok alımı: teslim alma veya siparişsiz satın alma sırasında otomatik yazılır)
  final String source;
  final String staffId;
  final String staffTxId;

  /// Satın alma kaynağı: suppliers/{supplierId}/orders/{orderId}/receipts/{receiptId}.
  /// Siparişsiz alımda yalnızca [productId] doludur (inventory/{productId}/movements altında).
  final String supplierId;
  final String orderId;
  final String receiptId;
  final String productId;
  final bool isVoid;

  /// Hangi veri kökünden okunduğu (çoklu şube raporu için; RTDB'ye yazılmaz).
  final String branchKey;

  bool get isStaffLinked => source == 'staff' && staffTxId.isNotEmpty;

  /// Tedarikçi teslimatına bağlı: tutar teslimattan, ödenen kısım tedarikçi ödemelerinden gelir.
  bool get isOrderLinked => source == 'purchase' && orderId.isNotEmpty && supplierId.isNotEmpty;
  String get status => ExpenseStatus.derive(amount, paidAmount);
  double get outstanding => fromCents(math0(toCents(amount) - toCents(paidAmount)));
  bool get isOverdue => !isVoid && status != ExpenseStatus.paid && dueDate > 0 && dueDate < DateTime.now().millisecondsSinceEpoch;

  factory AppExpense.fromMap(String id, Map<dynamic, dynamic> raw, {String branchKey = ''}) {
    final m = _map(raw);
    final amount = money2(_d(m['amount']));
    var paid = money2(_d(m['paidAmount']));
    // Eski / elle girilmiş kayıtlarda yalnızca status alanı olabilir.
    if (!m.containsKey('paidAmount')) {
      final st = _s(m['status']).toLowerCase();
      paid = st == ExpenseStatus.paid ? amount : 0;
    }
    if (paid > amount) paid = amount;
    if (paid < 0) paid = 0;
    final cb = _map(m['createdBy']);
    return AppExpense(
      id: id,
      title: _s(m['title']),
      category: _s(m['category']).isEmpty ? ExpenseCategories.other : _s(m['category']),
      amount: amount,
      paidAmount: paid,
      currency: _s(m['currency']).isEmpty ? 'EGP' : _s(m['currency']),
      date: normMs(m['date']) > 0 ? normMs(m['date']) : normMs(m['createdAt']),
      method: _s(m['method']),
      payee: _s(m['payee']),
      payeeType: _s(m['payeeType']),
      dueDate: normMs(m['dueDate']),
      paidAt: normMs(m['paidAt']),
      reference: _s(m['reference']),
      notes: _s(m['notes']),
      createdById: _s(cb['uid']),
      createdByName: _s(cb['name']),
      createdAt: normMs(m['createdAt']),
      updatedAt: normMs(m['updatedAt']),
      approved: m['approved'] != false,
      approvedByName: _s(m['approvedByName']),
      source: _s(m['source']).isEmpty ? 'manual' : _s(m['source']),
      staffId: _s(m['staffId']),
      staffTxId: _s(m['staffTxId']),
      supplierId: _s(m['supplierId']),
      orderId: _s(m['orderId']),
      receiptId: _s(m['receiptId']),
      productId: _s(m['productId']),
      isVoid: m['void'] == true,
      branchKey: branchKey,
    );
  }

  /// RTDB'ye yazılan alanlar (createdBy / createdAt çağıran tarafından korunur).
  Map<String, Object?> toMap() => <String, Object?>{
        'title': title,
        'category': category,
        'amount': money2(amount),
        'paidAmount': money2(paidAmount),
        'status': status,
        'currency': currency,
        'date': date,
        'method': method,
        'payee': payee,
        'payeeType': payeeType,
        'dueDate': dueDate,
        'paidAt': paidAt,
        'reference': reference,
        'notes': notes,
        'createdBy': {'uid': createdById, 'name': createdByName},
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'approved': approved,
        'approvedByName': approvedByName,
        'source': source,
        'staffId': staffId,
        'staffTxId': staffTxId,
        if (supplierId.isNotEmpty) 'supplierId': supplierId,
        if (orderId.isNotEmpty) 'orderId': orderId,
        if (receiptId.isNotEmpty) 'receiptId': receiptId,
        if (productId.isNotEmpty) 'productId': productId,
        'void': isVoid,
      };
}

int math0(int v) => v < 0 ? 0 : v;

/// Gider listesi özeti. Tahakkuk = paid + outstanding (aynı kayıt kümesi, ayrık parçalar).
class ExpenseSummary {
  const ExpenseSummary({
    required this.totalCents,
    required this.paidCents,
    required this.outstandingCents,
    required this.staffCents,
    required this.otherCents,
    required this.byCategoryCents,
    required this.count,
    required this.pendingApproval,
    required this.overdueCents,
  });
  final int totalCents;
  final int paidCents;
  final int outstandingCents;
  final int staffCents;
  final int otherCents;
  final Map<String, int> byCategoryCents;
  final int count;
  final int pendingApproval;
  final int overdueCents;

  double get total => fromCents(totalCents);
  double get paid => fromCents(paidCents);
  double get outstanding => fromCents(outstandingCents);
  double get staff => fromCents(staffCents);
  double get other => fromCents(otherCents);
}

bool inRangeMs(int ms, int fromMs, int toMs) => ms >= fromMs && ms < toMs;

/// [from, to) aralığında tahakkuk eden, iptal edilmemiş giderlerin özeti.
ExpenseSummary summarizeExpenses(Iterable<AppExpense> list, {int? fromMs, int? toMs, int? nowMs}) {
  var total = 0, paid = 0, staff = 0, count = 0, pending = 0, overdue = 0;
  final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
  final byCat = <String, int>{};
  for (final e in list) {
    if (e.isVoid) continue;
    if (fromMs != null && toMs != null && !inRangeMs(e.date, fromMs, toMs)) continue;
    final a = toCents(e.amount);
    final p = toCents(e.paidAmount).clamp(0, a);
    total += a;
    paid += p;
    count++;
    if (!e.approved) pending++;
    if (p < a && e.dueDate > 0 && e.dueDate < now) overdue += a - p;
    if (ExpenseCategories.isStaff(e.category)) staff += a;
    byCat[e.category] = (byCat[e.category] ?? 0) + a;
  }
  return ExpenseSummary(
    totalCents: total,
    paidCents: paid,
    outstandingCents: total - paid,
    staffCents: staff,
    otherCents: total - staff,
    byCategoryCents: byCat,
    count: count,
    pendingApproval: pending,
    overdueCents: overdue,
  );
}

// ───────────────────────────── Staff ─────────────────────────────

abstract final class StaffStatus {
  static const active = 'active';
  static const onLeave = 'on_leave';
  static const inactive = 'inactive';
  static const values = [active, onLeave, inactive];
  static String label(String s) => s == onLeave ? 'On leave' : (s == inactive ? 'Inactive' : 'Active');

  /// Maaş yükümlülüğü doğar mı? (İzin = ücretli izin kabul edilir.)
  static bool accrues(String s) => s == active || s == onLeave;
}

abstract final class SalaryFrequency {
  static const monthly = 'monthly';
  static const biweekly = 'biweekly';
  static const weekly = 'weekly';
  static const values = [monthly, biweekly, weekly];
}

/// Ana şube anahtarı (dataRoot = merchants/{mid}).
const kMainBranchKey = 'main';

String branchRootFor(String mid, String branchKey) =>
    branchKey.isEmpty || branchKey == kMainBranchKey ? 'merchants/$mid' : 'merchants/$mid/branchData/$branchKey';

String branchKeyFor(String? activeBranchId) =>
    activeBranchId == null || activeBranchId.isEmpty ? kMainBranchKey : activeBranchId;

class SalaryChange {
  const SalaryChange({required this.amount, required this.frequency, required this.effectiveFrom, required this.at, this.by = ''});
  final double amount;
  final String frequency;
  final int effectiveFrom;
  final int at;
  final String by;
}

class StatusChange {
  const StatusChange({required this.status, required this.at, this.by = '', this.note = ''});
  final String status;
  final int at;
  final String by;
  final String note;
}

class StaffAccount {
  const StaffAccount({this.uid = '', this.email = '', this.status = '', this.createdAt = 0, this.createdBy = '', this.disabledAt = 0});
  final String uid;
  final String email;

  /// active | disabled | '' (hesap yok)
  final String status;
  final int createdAt;
  final String createdBy;
  final int disabledAt;
  bool get exists => uid.isNotEmpty;
  bool get isActive => exists && status == 'active';
}

class AppStaff {
  AppStaff({
    required this.id,
    required this.name,
    this.phone = '',
    this.email = '',
    this.title = '',
    this.department = '',
    this.avatarUrl = '',
    this.startDate = 0,
    this.status = StaffStatus.active,
    this.salary = 0,
    this.frequency = SalaryFrequency.monthly,
    this.payDay = 0,
    this.payrollFrom = 0,
    this.notes = '',
    this.emergencyName = '',
    this.emergencyPhone = '',
    this.allBranches = true,
    this.branches = const <String>{},
    this.homeBranch = kMainBranchKey,
    this.createdAt = 0,
    this.updatedAt = 0,
    this.salaryHistory = const <SalaryChange>[],
    this.statusHistory = const <StatusChange>[],
    this.account = const StaffAccount(),
    this.permissions = const <String>{},
  });

  final String id;
  final String name;
  final String phone;
  final String email;
  final String title;
  final String department;
  final String avatarUrl;
  final int startDate;
  final String status;
  final double salary;
  final String frequency;

  /// monthly: ayın günü (1..31, ay sonuna kısılır; 0 → ay sonu). weekly: 1=Pzt..7=Paz (0 → Perşembe).
  final int payDay;

  /// Bordro takibinin başladığı gün (bu tarihten önceki maaşlar borç sayılmaz).
  final int payrollFrom;
  final String notes;
  final String emergencyName;
  final String emergencyPhone;

  /// true → merkez genelinde (tüm şubeler). false → yalnızca [branches].
  final bool allBranches;
  final Set<String> branches;

  /// Maaş / prim giderlerinin yazıldığı şube (bordro bu şubeye aittir).
  final String homeBranch;
  final int createdAt;
  final int updatedAt;
  final List<SalaryChange> salaryHistory;
  final List<StatusChange> statusHistory;
  final StaffAccount account;
  final Set<String> permissions;

  bool get isActive => status == StaffStatus.active;
  bool get isInactive => status == StaffStatus.inactive;

  bool worksAt(String branchKey) => allBranches || branches.contains(branchKey);

  /// Bordro yükümlülüğünün başladığı an.
  int get accrualStart {
    final a = startDate > 0 ? startDate : createdAt;
    final b = payrollFrom > 0 ? payrollFrom : createdAt;
    return a > b ? a : b;
  }

  factory AppStaff.fromMap(String id, Map<dynamic, dynamic> raw) {
    final m = _map(raw);
    final sh = <SalaryChange>[];
    _map(m['salaryHistory']).forEach((_, v) {
      final x = _map(v);
      sh.add(SalaryChange(
        amount: money2(_d(x['amount'])),
        frequency: _s(x['frequency']).isEmpty ? SalaryFrequency.monthly : _s(x['frequency']),
        effectiveFrom: normMs(x['effectiveFrom']),
        at: normMs(x['at']),
        by: _s(x['by']),
      ));
    });
    sh.sort((a, b) {
      final c = a.effectiveFrom.compareTo(b.effectiveFrom);
      return c != 0 ? c : a.at.compareTo(b.at);
    });
    final st = <StatusChange>[];
    _map(m['statusHistory']).forEach((_, v) {
      final x = _map(v);
      st.add(StatusChange(status: _s(x['status']), at: normMs(x['at']), by: _s(x['by']), note: _s(x['note'])));
    });
    st.sort((a, b) => a.at.compareTo(b.at));
    final br = <String>{};
    final rawBr = m['branches'];
    if (rawBr is Map) {
      rawBr.forEach((k, v) {
        if (v == true) br.add(k.toString());
      });
    }
    final perms = <String>{};
    final rawP = m['permissions'];
    if (rawP is Map) {
      rawP.forEach((k, v) {
        if (v == true) perms.add(k.toString().replaceAll('_', '.'));
      });
    }
    final acc = _map(m['account']);
    final status = _s(m['status']);
    return AppStaff(
      id: id,
      name: _s(m['name']),
      phone: _s(m['phone']),
      email: _s(m['email']),
      title: _s(m['title']),
      department: _s(m['department']),
      avatarUrl: _s(m['avatarUrl']),
      startDate: normMs(m['startDate']),
      status: StaffStatus.values.contains(status) ? status : StaffStatus.active,
      salary: money2(_d(m['salary'])),
      frequency: SalaryFrequency.values.contains(_s(m['frequency'])) ? _s(m['frequency']) : SalaryFrequency.monthly,
      payDay: _i(m['payDay']),
      payrollFrom: normMs(m['payrollFrom']),
      notes: _s(m['notes']),
      emergencyName: _s(m['emergencyName']),
      emergencyPhone: _s(m['emergencyPhone']),
      allBranches: m['allBranches'] != false,
      branches: br,
      homeBranch: _s(m['homeBranch']).isEmpty ? kMainBranchKey : _s(m['homeBranch']),
      createdAt: normMs(m['createdAt']),
      updatedAt: normMs(m['updatedAt']),
      salaryHistory: sh,
      statusHistory: st,
      account: StaffAccount(
        uid: _s(acc['uid']),
        email: _s(acc['email']),
        status: _s(acc['status']),
        createdAt: normMs(acc['createdAt']),
        createdBy: _s(acc['createdBy']),
        disabledAt: normMs(acc['disabledAt']),
      ),
      permissions: perms,
    );
  }

  /// [atMs] anında geçerli maaş (tarihçeden). Tarihçe yoksa güncel maaş.
  SalaryChange salaryAt(int atMs) {
    SalaryChange? hit;
    for (final c in salaryHistory) {
      if (c.effectiveFrom <= atMs) hit = c;
    }
    if (hit != null) return hit;
    if (salaryHistory.isNotEmpty) return salaryHistory.first;
    return SalaryChange(amount: salary, frequency: frequency, effectiveFrom: 0, at: 0);
  }

  /// [atMs] anındaki istihdam durumu (tarihçeden). Tarihçe yoksa güncel durum.
  String statusAt(int atMs) {
    String? hit;
    for (final c in statusHistory) {
      if (c.at <= atMs) hit = c.status;
    }
    if (hit != null) return hit;
    if (statusHistory.isNotEmpty) return statusHistory.first.status;
    return status;
  }
}

/// RTDB anahtarında '.' kullanılamaz → izin anahtarları '_' ile saklanır.
String permKeyToDb(String perm) => perm.replaceAll('.', '_');

// ───────────────────────────── Staff transactions ─────────────────────────────

abstract final class StaffTxType {
  static const salary = 'salary';
  static const bonus = 'bonus';
  static const reward = 'reward';
  static const special = 'special';
  static const advance = 'advance';
  static const deduction = 'deduction';
  static const adjustment = 'adjustment';
  static const values = [salary, bonus, reward, special, advance, deduction, adjustment];

  static String label(String t) => switch (t) {
        salary => 'Salary payment',
        bonus => 'Bonus',
        reward => 'Performance reward',
        special => 'Special reward',
        advance => 'Salary advance',
        deduction => 'Deduction',
        adjustment => 'Other adjustment',
        _ => 'Adjustment',
      };

  /// Bağlı gider kategorisi. Kesinti nakit çıkışı değildir → gider oluşturmaz (null).
  static String? expenseCategory(String t) => switch (t) {
        salary => ExpenseCategories.salaries,
        bonus || reward || special => ExpenseCategories.staffBonuses,
        advance => ExpenseCategories.staffAdvances,
        adjustment => ExpenseCategories.staffAdjustments,
        _ => null,
      };

  static bool isReward(String t) => t == bonus || t == reward || t == special;

  /// Maaş ve avans her zaman ödenmiş olarak kaydedilir (gider = gerçek ödeme anı).
  static bool alwaysPaid(String t) => t == salary || t == advance;
}

/// Gider kaydının deterministik kimliği: aynı hareket asla iki gider üretmez.
String expenseIdForStaffTx(String txId) => 'stx_$txId';

class StaffTx {
  StaffTx({
    required this.id,
    required this.staffId,
    this.staffName = '',
    required this.type,
    required this.amount,
    required this.date,
    this.paid = true,
    this.paidAt = 0,
    this.branchKey = kMainBranchKey,
    this.expenseId = '',
    this.method = '',
    this.period = '',
    this.reason = '',
    this.notes = '',
    this.createdByName = '',
    this.createdById = '',
    this.createdAt = 0,
    this.updatedAt = 0,
    this.isVoid = false,
    this.voidReason = '',
    this.voidedAt = 0,
  });

  final String id;
  final String staffId;
  final String staffName;
  final String type;
  final double amount;
  final int date;
  final bool paid;
  final int paidAt;
  final String branchKey;
  final String expenseId;
  final String method;

  /// Maaş dönemi etiketi (ör. 2026-11) — bilgi amaçlı.
  final String period;
  final String reason;
  final String notes;
  final String createdByName;
  final String createdById;
  final int createdAt;
  final int updatedAt;
  final bool isVoid;
  final String voidReason;
  final int voidedAt;

  bool get createsExpense => StaffTxType.expenseCategory(type) != null;

  factory StaffTx.fromMap(String id, Map<dynamic, dynamic> raw) {
    final m = _map(raw);
    final type = _s(m['type']);
    return StaffTx(
      id: id,
      staffId: _s(m['staffId']),
      staffName: _s(m['staffName']),
      type: StaffTxType.values.contains(type) ? type : StaffTxType.adjustment,
      amount: money2(_d(m['amount']).abs()),
      date: normMs(m['date']) > 0 ? normMs(m['date']) : normMs(m['createdAt']),
      paid: m['paid'] != false,
      paidAt: normMs(m['paidAt']),
      branchKey: _s(m['branchKey']).isEmpty ? kMainBranchKey : _s(m['branchKey']),
      expenseId: _s(m['expenseId']),
      method: _s(m['method']),
      period: _s(m['period']),
      reason: _s(m['reason']),
      notes: _s(m['notes']),
      createdByName: _s(m['createdByName']),
      createdById: _s(m['createdById']),
      createdAt: normMs(m['createdAt']),
      updatedAt: normMs(m['updatedAt']),
      isVoid: m['void'] == true,
      voidReason: _s(m['voidReason']),
      voidedAt: normMs(m['voidedAt']),
    );
  }

  Map<String, Object?> toMap() => <String, Object?>{
        'staffId': staffId,
        'staffName': staffName,
        'type': type,
        'amount': money2(amount),
        'date': date,
        'paid': paid,
        'paidAt': paidAt,
        'branchKey': branchKey,
        'expenseId': expenseId,
        'method': method,
        'period': period,
        'reason': reason,
        'notes': notes,
        'createdByName': createdByName,
        'createdById': createdById,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
        'void': isVoid,
        'voidReason': voidReason,
        'voidedAt': voidedAt,
      };

  /// Bu harekete karşılık gelen gider kaydı (yoksa null). Tek kaynak: aynı alanlardan üretilir.
  AppExpense? toExpense({required String createdByName, required String createdById}) {
    final cat = StaffTxType.expenseCategory(type);
    if (cat == null) return null;
    final isPaid = StaffTxType.alwaysPaid(type) || paid;
    final label = StaffTxType.label(type);
    return AppExpense(
      id: expenseId.isEmpty ? expenseIdForStaffTx(id) : expenseId,
      title: staffName.isEmpty ? label : '$label · $staffName',
      category: cat,
      amount: amount,
      paidAmount: isPaid ? amount : 0,
      date: date,
      method: method,
      payee: staffName,
      payeeType: 'staff',
      paidAt: isPaid ? (paidAt > 0 ? paidAt : date) : 0,
      reference: period,
      notes: reason.isEmpty ? notes : (notes.isEmpty ? reason : '$reason\n$notes'),
      createdById: createdById,
      createdByName: createdByName,
      createdAt: createdAt,
      updatedAt: updatedAt,
      approved: true,
      source: 'staff',
      staffId: staffId,
      staffTxId: id,
      isVoid: isVoid,
    );
  }
}

// ───────────────────────────── Payroll ─────────────────────────────

class PayDue {
  const PayDue(this.atMs, this.amount);
  final int atMs;
  final double amount;
}

int _daysInMonth(int y, int m) => DateTime(y, m + 1, 0).day;

/// [fromMs, toMs) aralığında doğan maaş yükümlülükleri (ödeme günleri).
/// Kural: istihdam/bordro başlangıcından önceki ödeme günleri sayılmaz; o günkü durum
/// "inactive" ise yükümlülük doğmaz; tutar o günkü maaş tarihçesinden gelir (eski
/// ödemeler maaş değişikliğinden etkilenmez). Kısmi ilk dönem orantılanmaz.
List<PayDue> salaryDues(AppStaff s, int fromMs, int toMs) {
  final out = <PayDue>[];
  final start = s.accrualStart;
  if (toMs <= fromMs) return out;
  final lo = fromMs > start ? fromMs : start;
  if (lo >= toMs) return out;

  void consider(DateTime d) {
    final ms = d.millisecondsSinceEpoch;
    if (ms < lo || ms >= toMs) return;
    if (!StaffStatus.accrues(s.statusAt(ms))) return;
    final sal = s.salaryAt(ms);
    if (sal.amount <= 0) return;
    out.add(PayDue(ms, sal.amount));
  }

  final loD = DateTime.fromMillisecondsSinceEpoch(lo);
  final hiD = DateTime.fromMillisecondsSinceEpoch(toMs);
  // Frekans, ilgili tarihteki maaş kaydından gelir; basitlik için güncel frekans kullanılır,
  // tarihçede farklı frekans varsa o kayıt için yeniden değerlendirilir.
  final freq = s.frequency;
  if (freq == SalaryFrequency.weekly || freq == SalaryFrequency.biweekly) {
    final step = freq == SalaryFrequency.weekly ? 7 : 14;
    DateTime first;
    if (freq == SalaryFrequency.weekly) {
      final wd = s.payDay >= 1 && s.payDay <= 7 ? s.payDay : DateTime.thursday;
      first = DateTime(loD.year, loD.month, loD.day);
      while (first.weekday != wd) {
        first = DateTime(first.year, first.month, first.day + 1);
      }
    } else {
      final anchorMs = start > 0 ? start : lo;
      final a = DateTime.fromMillisecondsSinceEpoch(anchorMs);
      var d = DateTime(a.year, a.month, a.day + 14);
      while (d.isBefore(DateTime(loD.year, loD.month, loD.day))) {
        d = DateTime(d.year, d.month, d.day + 14);
      }
      first = d;
    }
    for (var d = first; d.isBefore(hiD); d = DateTime(d.year, d.month, d.day + step)) {
      consider(d);
    }
  } else {
    var y = loD.year, mo = loD.month;
    while (true) {
      final dim = _daysInMonth(y, mo);
      final day = s.payDay >= 1 ? (s.payDay > dim ? dim : s.payDay) : dim;
      final d = DateTime(y, mo, day);
      if (!d.isBefore(hiD)) break;
      consider(d);
      mo++;
      if (mo > 12) {
        mo = 1;
        y++;
      }
    }
  }
  return out;
}

class StaffPayroll {
  const StaffPayroll({
    required this.dueCents,
    required this.salaryPaidCents,
    required this.advancesCents,
    required this.deductionsCents,
    required this.rewardsCents,
    required this.rewardsUnpaidCents,
    required this.adjustmentsCents,
    required this.balanceCents,
  });

  /// Dönemde doğan maaş yükümlülüğü.
  final int dueCents;

  /// Dönemde yapılan maaş ödemeleri.
  final int salaryPaidCents;
  final int advancesCents;
  final int deductionsCents;

  /// Prim / ödül toplamı (dönem; ödenmiş + ödenmemiş).
  final int rewardsCents;
  final int rewardsUnpaidCents;
  final int adjustmentsCents;

  /// [asOf] anındaki kümülatif maaş bakiyesi: (+) ödenmemiş maaş, (−) fazla/peşin ödeme.
  final int balanceCents;

  int get outstandingCents => balanceCents > 0 ? balanceCents : 0;
  int get creditCents => balanceCents < 0 ? -balanceCents : 0;

  /// Personele dönemde yapılan toplam nakit ödeme (maaş + avans + ödenmiş prim + ek ödeme).
  int get paidOutCents => salaryPaidCents + advancesCents + (rewardsCents - rewardsUnpaidCents) + adjustmentsCents;

  static const zero = StaffPayroll(
    dueCents: 0,
    salaryPaidCents: 0,
    advancesCents: 0,
    deductionsCents: 0,
    rewardsCents: 0,
    rewardsUnpaidCents: 0,
    adjustmentsCents: 0,
    balanceCents: 0,
  );

  StaffPayroll operator +(StaffPayroll o) => StaffPayroll(
        dueCents: dueCents + o.dueCents,
        salaryPaidCents: salaryPaidCents + o.salaryPaidCents,
        advancesCents: advancesCents + o.advancesCents,
        deductionsCents: deductionsCents + o.deductionsCents,
        rewardsCents: rewardsCents + o.rewardsCents,
        rewardsUnpaidCents: rewardsUnpaidCents + o.rewardsUnpaidCents,
        adjustmentsCents: adjustmentsCents + o.adjustmentsCents,
        // Toplam bordroda yalnızca borçlar toplanır; bir personelin fazla ödemesi başkasının borcunu kapatmaz.
        balanceCents: outstandingCents + o.outstandingCents,
      );
}

/// Bir personelin dönem bordrosu. Bakiye: başlangıçtan [asOfMs]'e kadar doğan maaş −
/// (maaş ödemeleri + avanslar + kesintiler). Avans ve kesinti maaştan düşülür.
StaffPayroll staffPayroll(AppStaff s, Iterable<StaffTx> txs, {required int fromMs, required int toMs, required int asOfMs}) {
  var due = 0, salPaid = 0, adv = 0, ded = 0, rew = 0, rewUnpaid = 0, adj = 0;
  for (final d in salaryDues(s, fromMs, toMs)) {
    due += toCents(d.amount);
  }
  var cumDue = 0;
  for (final d in salaryDues(s, 0, asOfMs)) {
    cumDue += toCents(d.amount);
  }
  var cumSettled = 0;
  for (final t in txs) {
    if (t.isVoid || t.staffId != s.id) continue;
    final c = toCents(t.amount);
    final inP = inRangeMs(t.date, fromMs, toMs);
    switch (t.type) {
      case StaffTxType.salary:
        if (inP) salPaid += c;
        if (t.date < asOfMs) cumSettled += c;
      case StaffTxType.advance:
        if (inP) adv += c;
        if (t.date < asOfMs) cumSettled += c;
      case StaffTxType.deduction:
        if (inP) ded += c;
        if (t.date < asOfMs) cumSettled += c;
      case StaffTxType.adjustment:
        if (inP && t.paid) adj += c;
      default:
        if (StaffTxType.isReward(t.type) && inP) {
          rew += c;
          if (!t.paid) rewUnpaid += c;
        }
    }
  }
  return StaffPayroll(
    dueCents: due,
    salaryPaidCents: salPaid,
    advancesCents: adv,
    deductionsCents: ded,
    rewardsCents: rew,
    rewardsUnpaidCents: rewUnpaid,
    adjustmentsCents: adj,
    balanceCents: cumDue - cumSettled,
  );
}

/// Birden çok personelin toplam bordrosu (yalnızca [include] filtresine uyanlar).
StaffPayroll teamPayroll(Iterable<AppStaff> staff, Iterable<StaffTx> txs,
    {required int fromMs, required int toMs, required int asOfMs, bool Function(AppStaff)? include}) {
  final list = txs.toList(growable: false);
  var total = StaffPayroll.zero;
  for (final s in staff) {
    if (include != null && !include(s)) continue;
    total = total + staffPayroll(s, list, fromMs: fromMs, toMs: toMs, asOfMs: asOfMs);
  }
  return total;
}

// ───────────────────────────── Permissions ─────────────────────────────

class PermissionDef {
  const PermissionDef(this.key, this.label);
  final String key;
  final String label;
}

class PermissionGroup {
  const PermissionGroup(this.key, this.label, this.items);
  final String key;
  final String label;
  final List<PermissionDef> items;
}

/// Genişletilebilir izin kataloğu. Yeni izin = ilgili gruba bir satır.
abstract final class Perms {
  static const dashboardView = 'dashboard.view';
  static const reportsView = 'reports.view';
  static const reportsExport = 'reports.export';
  static const invoicesView = 'invoices.view';
  static const invoicesCreate = 'invoices.create';
  static const invoicesEdit = 'invoices.edit';
  static const invoicesDelete = 'invoices.delete';
  static const invoicesPayment = 'invoices.payment';
  static const expensesView = 'expenses.view';
  static const expensesCreate = 'expenses.create';
  static const expensesEdit = 'expenses.edit';
  static const expensesDelete = 'expenses.delete';
  static const expensesApprove = 'expenses.approve';
  static const expensesExport = 'expenses.export';
  static const staffView = 'staff.view';
  static const staffCreate = 'staff.create';
  static const staffEdit = 'staff.edit';
  static const staffDeactivate = 'staff.deactivate';
  static const staffCompensation = 'staff.compensation';
  static const staffAccounts = 'staff.accounts';
  static const staffPermissions = 'staff.permissions';
  static const customersView = 'customers.view';
  static const customersCreate = 'customers.create';
  static const customersEdit = 'customers.edit';
  static const customersDelete = 'customers.delete';
  static const vehiclesView = 'vehicles.view';
  static const vehiclesCreate = 'vehicles.create';
  static const vehiclesEdit = 'vehicles.edit';
  static const vehiclesDelete = 'vehicles.delete';
  static const jobsView = 'jobs.view';
  static const jobsCreate = 'jobs.create';
  static const jobsEdit = 'jobs.edit';
  static const jobsDelete = 'jobs.delete';
  static const jobsStages = 'jobs.stages';
  static const liveView = 'live.view';
  static const liveUpdate = 'live.update';
  static const appointmentsView = 'appointments.view';
  static const appointmentsCreate = 'appointments.create';
  static const appointmentsEdit = 'appointments.edit';
  static const appointmentsCancel = 'appointments.cancel';
  static const appointmentsDelete = 'appointments.delete';
  static const inventoryView = 'inventory.view';
  static const inventoryCreate = 'inventory.create';
  static const inventoryEdit = 'inventory.edit';
  static const inventoryDelete = 'inventory.delete';
  static const suppliersView = 'suppliers.view';
  static const suppliersCreate = 'suppliers.create';
  static const suppliersEdit = 'suppliers.edit';
  static const suppliersDelete = 'suppliers.delete';
  static const branchesView = 'branches.view';
  static const branchesCreate = 'branches.create';
  static const branchesEdit = 'branches.edit';
  static const branchesManage = 'branches.manage';
  static const loyaltyView = 'loyalty.view';
  static const loyaltyEdit = 'loyalty.edit';
  static const loyaltyRewards = 'loyalty.rewards';
  static const notificationsView = 'notifications.view';
  static const notificationsSend = 'notifications.send';
  static const notificationsManage = 'notifications.manage';
  static const settingsView = 'settings.view';
  static const settingsEdit = 'settings.edit';
  static const financeSensitive = 'finance.sensitive';

  static const List<PermissionGroup> groups = [
    PermissionGroup('dashboard', 'Dashboard', [PermissionDef(dashboardView, 'View')]),
    PermissionGroup('reports', 'Reports', [PermissionDef(reportsView, 'View'), PermissionDef(reportsExport, 'Export')]),
    PermissionGroup('invoices', 'Invoices', [
      PermissionDef(invoicesView, 'View'),
      PermissionDef(invoicesCreate, 'Create'),
      PermissionDef(invoicesEdit, 'Edit'),
      PermissionDef(invoicesDelete, 'Delete'),
      PermissionDef(invoicesPayment, 'Record payment'),
    ]),
    PermissionGroup('expenses', 'Expenses', [
      PermissionDef(expensesView, 'View'),
      PermissionDef(expensesCreate, 'Create'),
      PermissionDef(expensesEdit, 'Edit'),
      PermissionDef(expensesDelete, 'Delete'),
      PermissionDef(expensesApprove, 'Approve'),
      PermissionDef(expensesExport, 'Export'),
    ]),
    PermissionGroup('staff', 'Staff', [
      PermissionDef(staffView, 'View'),
      PermissionDef(staffCreate, 'Create'),
      PermissionDef(staffEdit, 'Edit'),
      PermissionDef(staffDeactivate, 'Deactivate'),
      PermissionDef(staffCompensation, 'Manage compensation'),
      PermissionDef(staffAccounts, 'Create accounts'),
      PermissionDef(staffPermissions, 'Manage permissions'),
    ]),
    PermissionGroup('customers', 'Customers', [
      PermissionDef(customersView, 'View'),
      PermissionDef(customersCreate, 'Create'),
      PermissionDef(customersEdit, 'Edit'),
      PermissionDef(customersDelete, 'Delete'),
    ]),
    PermissionGroup('vehicles', 'Vehicles', [
      PermissionDef(vehiclesView, 'View'),
      PermissionDef(vehiclesCreate, 'Create'),
      PermissionDef(vehiclesEdit, 'Edit'),
      PermissionDef(vehiclesDelete, 'Delete'),
    ]),
    PermissionGroup('jobs', 'Job orders', [
      PermissionDef(jobsView, 'View'),
      PermissionDef(jobsCreate, 'Create'),
      PermissionDef(jobsEdit, 'Edit'),
      PermissionDef(jobsDelete, 'Delete'),
      PermissionDef(jobsStages, 'Update stages'),
    ]),
    PermissionGroup('live', 'Live status', [PermissionDef(liveView, 'View'), PermissionDef(liveUpdate, 'Update')]),
    PermissionGroup('appointments', 'Appointments', [
      PermissionDef(appointmentsView, 'View'),
      PermissionDef(appointmentsCreate, 'Create'),
      PermissionDef(appointmentsEdit, 'Edit'),
      PermissionDef(appointmentsCancel, 'Cancel'),
      PermissionDef(appointmentsDelete, 'Delete'),
    ]),
    PermissionGroup('inventory', 'Inventory', [
      PermissionDef(inventoryView, 'View'),
      PermissionDef(inventoryCreate, 'Create'),
      PermissionDef(inventoryEdit, 'Edit'),
      PermissionDef(inventoryDelete, 'Delete'),
    ]),
    PermissionGroup('suppliers', 'Suppliers', [
      PermissionDef(suppliersView, 'View'),
      PermissionDef(suppliersCreate, 'Create'),
      PermissionDef(suppliersEdit, 'Edit'),
      PermissionDef(suppliersDelete, 'Delete'),
    ]),
    PermissionGroup('branches', 'Branches', [
      PermissionDef(branchesView, 'View'),
      PermissionDef(branchesCreate, 'Create'),
      PermissionDef(branchesEdit, 'Edit'),
      PermissionDef(branchesManage, 'Manage'),
    ]),
    PermissionGroup('loyalty', 'Loyalty', [
      PermissionDef(loyaltyView, 'View'),
      PermissionDef(loyaltyEdit, 'Edit'),
      PermissionDef(loyaltyRewards, 'Manage rewards'),
    ]),
    PermissionGroup('notifications', 'Notifications', [
      PermissionDef(notificationsView, 'View'),
      PermissionDef(notificationsSend, 'Send'),
      PermissionDef(notificationsManage, 'Manage'),
    ]),
    PermissionGroup('settings', 'Settings', [PermissionDef(settingsView, 'View'), PermissionDef(settingsEdit, 'Edit')]),
    PermissionGroup('finance', 'Financial data', [PermissionDef(financeSensitive, 'View sensitive financial summaries')]),
  ];

  static final Set<String> all = {for (final g in groups) for (final p in g.items) p.key};

  static bool isKnown(String p) => all.contains(p);

  /// Bilinmeyen izinler atılır (eski / elle yazılmış anahtarlar erişim açmaz).
  static Set<String> sanitize(Iterable<String> input) => {for (final p in input) if (all.contains(p)) p};

  /// Rota → görüntüleme izni. Listede olmayan /app rotası personele kapalıdır (varsayılan ret).
  static const Map<String, String> routeView = {
    '/app/dashboard': dashboardView,
    '/app/live': liveView,
    '/app/appointments': appointmentsView,
    '/app/customers': customersView,
    '/app/vehicles': vehiclesView,
    '/app/job-orders': jobsView,
    '/app/inventory': inventoryView,
    '/app/suppliers': suppliersView,
    '/app/invoices': invoicesView,
    '/app/expenses': expensesView,
    '/app/staff': staffView,
    '/app/loyalty': loyaltyView,
    '/app/notifications': notificationsView,
    '/app/reports': reportsView,
    '/app/branches': branchesView,
    '/app/settings': settingsView,
  };

  /// Yalnızca sahip: abonelik/ödeme ve servis kodu.
  static const Set<String> ownerOnlyRoutes = {'/app/subscription', '/app/code'};
}

/// Etkin erişim kapsamı. Sahip her şeye erişir; personel yalnızca açıkça verilen izinlere.
class AccessScope {
  const AccessScope._({
    required this.isOwner,
    required this.locked,
    required this.permissions,
    required this.allBranches,
    required this.branches,
    this.staffId = '',
    this.staffName = '',
  });

  const AccessScope.owner()
      : this._(isOwner: true, locked: false, permissions: const <String>{}, allBranches: true, branches: const <String>{});

  /// Oturum kilitli (personel kaydı silinmiş / hesabı kapatılmış): hiçbir şeye erişim yok.
  const AccessScope.locked()
      : this._(isOwner: false, locked: true, permissions: const <String>{}, allBranches: false, branches: const <String>{});

  factory AccessScope.staff(AppStaff s) {
    final ok = s.account.isActive && !s.isInactive;
    if (!ok) return const AccessScope.locked();
    return AccessScope._(
      isOwner: false,
      locked: false,
      permissions: Perms.sanitize(s.permissions),
      allBranches: s.allBranches,
      branches: s.branches,
      staffId: s.id,
      staffName: s.name,
    );
  }

  final bool isOwner;
  final bool locked;
  final Set<String> permissions;
  final bool allBranches;
  final Set<String> branches;
  final String staffId;
  final String staffName;

  bool get isStaff => !isOwner;

  bool can(String perm) => isOwner || (!locked && permissions.contains(perm));

  bool canBranch(String branchKey) => isOwner || (!locked && (allBranches || branches.contains(branchKey)));

  bool canRoute(String location) {
    if (isOwner) return true;
    if (locked) return false;
    final path = Uri.tryParse(location)?.path ?? location;
    for (final r in Perms.ownerOnlyRoutes) {
      if (path == r || path.startsWith('$r/')) return false;
    }
    for (final e in Perms.routeView.entries) {
      if (path == e.key || path.startsWith('${e.key}/')) return can(e.value);
    }
    return false;
  }

  /// Personelin açabileceği ilk sayfa (yoksa null).
  String? firstAllowedRoute() {
    if (isOwner) return '/app/dashboard';
    for (final e in Perms.routeView.entries) {
      if (can(e.value)) return e.key;
    }
    return null;
  }

  /// [actor] kapsamındaki biri [target] personeline [requested] izin setini atayabilir mi?
  /// - Sahip: her zaman.
  /// - Personel: staff.permissions izni olmalı, KENDİ izinlerini düzenleyemez ve sahip
  ///   olmadığı hiçbir izni veremez / geri alamaz (yükseltme engeli).
  PermissionCheck canAssignPermissions({required String targetStaffId, required Set<String> current, required Set<String> requested}) {
    if (isOwner) return const PermissionCheck.ok();
    if (!can(Perms.staffPermissions)) return const PermissionCheck.denied('You do not have permission to manage permissions.');
    if (targetStaffId == staffId) return const PermissionCheck.denied('You cannot change your own permissions.');
    final changed = <String>{...current.difference(requested), ...requested.difference(current)};
    final beyond = changed.where((p) => !permissions.contains(p)).toList();
    if (beyond.isNotEmpty) return const PermissionCheck.denied('You can only grant or remove permissions you hold yourself.');
    return const PermissionCheck.ok();
  }
}

class PermissionCheck {
  const PermissionCheck.ok()
      : allowed = true,
        reason = '';
  const PermissionCheck.denied(this.reason) : allowed = false;
  final bool allowed;
  final String reason;
}

class PermissionDeniedException implements Exception {
  PermissionDeniedException(this.message);
  final String message;
  @override
  String toString() => message;
}

// ───────────────────────────── Date presets ─────────────────────────────

class DateSpan {
  const DateSpan(this.fromMs, this.toMs);
  final int fromMs; // dahil
  final int toMs; // hariç
  bool has(int ms) => inRangeMs(ms, fromMs, toMs);
}

/// this_week (Pzt başlangıç) | this_month | last_month | last_30 | this_year | all
DateSpan spanForPreset(String preset, DateTime now, {DateTime? customFrom, DateTime? customTo}) {
  final today = DateTime(now.year, now.month, now.day);
  final tomorrow = DateTime(now.year, now.month, now.day + 1);
  int ms(DateTime d) => d.millisecondsSinceEpoch;
  switch (preset) {
    case 'this_week':
      final start = DateTime(today.year, today.month, today.day - (today.weekday - 1));
      return DateSpan(ms(start), ms(tomorrow));
    case 'last_month':
      return DateSpan(ms(DateTime(now.year, now.month - 1, 1)), ms(DateTime(now.year, now.month, 1)));
    case 'last_30':
      return DateSpan(ms(DateTime(today.year, today.month, today.day - 29)), ms(tomorrow));
    case 'this_year':
      return DateSpan(ms(DateTime(now.year, 1, 1)), ms(tomorrow));
    case 'all':
      return DateSpan(0, ms(DateTime(now.year + 50, 1, 1)));
    case 'custom':
      if (customFrom != null && customTo != null) {
        return DateSpan(
          ms(DateTime(customFrom.year, customFrom.month, customFrom.day)),
          ms(DateTime(customTo.year, customTo.month, customTo.day + 1)),
        );
      }
      return DateSpan(ms(DateTime(now.year, now.month, 1)), ms(tomorrow));
    case 'this_month':
    default:
      return DateSpan(ms(DateTime(now.year, now.month, 1)), ms(tomorrow));
  }
}

/// Personel listesi sayfa / bölüm içinde arama.
bool staffMatches(AppStaff s, String q) {
  final t = q.trim().toLowerCase();
  if (t.isEmpty) return true;
  return s.name.toLowerCase().contains(t) ||
      s.title.toLowerCase().contains(t) ||
      s.department.toLowerCase().contains(t) ||
      s.phone.contains(t) ||
      s.email.toLowerCase().contains(t);
}

bool expenseMatches(AppExpense e, String q) {
  final t = q.trim().toLowerCase();
  if (t.isEmpty) return true;
  return e.title.toLowerCase().contains(t) ||
      e.payee.toLowerCase().contains(t) ||
      e.reference.toLowerCase().contains(t) ||
      e.notes.toLowerCase().contains(t) ||
      ExpenseCategories.of(e.category).label.toLowerCase().contains(t);
}

/// Haftalık e-posta / rapor dışa aktarımı için sözleşme (Apps Script ile aynı alanlar).
Map<String, Object> weeklyFinanceContract({
  required ExpenseSummary expenses,
  required StaffPayroll payroll,
  required int activeStaff,
  Map<String, int> branchCents = const {},
}) =>
    {
      'expensesTotal': fromCents(expenses.totalCents),
      'expensesPaid': fromCents(expenses.paidCents),
      'expensesOutstanding': fromCents(expenses.outstandingCents),
      'salaryPayments': fromCents(payroll.salaryPaidCents),
      'staffRewards': fromCents(payroll.rewardsCents),
      'staffAdvances': fromCents(payroll.advancesCents),
      'staffDeductions': fromCents(payroll.deductionsCents),
      'payrollDue': fromCents(payroll.dueCents),
      'payrollOutstanding': fromCents(payroll.outstandingCents),
      'activeStaff': activeStaff,
      'byCategory': {for (final e in expenses.byCategoryCents.entries) e.key: fromCents(e.value)},
      'byBranch': {for (final e in branchCents.entries) e.key: fromCents(e.value)},
    };
