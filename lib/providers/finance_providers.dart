// lib/providers/finance_providers.dart
//
// Expenses + Staff canlı veri katmanı (provider1.dart ile aynı desen: RTDB onValue → model listesi).
//
//   {dataRoot}/expenses/{id}                   giderler (aktif şube kapsamı: dataRootProvider)
//   {dataRoot}/expenseLog/{push}               gider denetim kaydı
//   merchants/{mid}/staff/{staffId}            personel profilleri (merkez kapsamı)
//   merchants/{mid}/staffTransactions/{txId}   maaş / prim / avans / kesinti hareketleri
//   merchants/{mid}/staffLog/{push}            personel aktivite / denetim kaydı
//
// Personel hareketinin gideri, personelin "homeBranch" köküne deterministik kimlikle
// (stx_{txId}) yazılır → çift tıklama / yeniden deneme ikinci gider üretmez.

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/models/finance_models.dart';
import 'access_guard.dart';
import 'provider1.dart';

Map<dynamic, dynamic>? _m(dynamic v) => v is Map ? Map<dynamic, dynamic>.from(v) : null;
int _now() => DateTime.now().millisecondsSinceEpoch;

// ───────────────────────────── Staff directory ─────────────────────────────

final staffListProvider = StreamProvider<List<AppStaff>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const <AppStaff>[]);
  return FirebaseDatabase.instance.ref('merchants/$mid/staff').onValue.map((e) {
    final out = <AppStaff>[];
    _m(e.snapshot.value)?.forEach((k, v) {
      final mm = _m(v);
      if (mm != null) {
        try {
          out.add(AppStaff.fromMap(k.toString(), mm));
        } catch (_) {}
      }
    });
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  });
});

final staffTxProvider = StreamProvider<List<StaffTx>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const <StaffTx>[]);
  return FirebaseDatabase.instance.ref('merchants/$mid/staffTransactions').onValue.map((e) {
    final out = <StaffTx>[];
    _m(e.snapshot.value)?.forEach((k, v) {
      final mm = _m(v);
      if (mm != null) {
        try {
          out.add(StaffTx.fromMap(k.toString(), mm));
        } catch (_) {}
      }
    });
    out.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
    });
    return out;
  });
});

class StaffLogEntry {
  const StaffLogEntry({required this.id, required this.staffId, required this.action, required this.detail, required this.by, required this.at});
  final String id;
  final String staffId;
  final String action;
  final String detail;
  final String by;
  final int at;
}

final staffLogProvider = StreamProvider<List<StaffLogEntry>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const <StaffLogEntry>[]);
  return FirebaseDatabase.instance.ref('merchants/$mid/staffLog').limitToLast(400).onValue.map((e) {
    final out = <StaffLogEntry>[];
    _m(e.snapshot.value)?.forEach((k, v) {
      final mm = _m(v);
      if (mm == null) return;
      out.add(StaffLogEntry(
        id: k.toString(),
        staffId: '${mm['staffId'] ?? ''}',
        action: '${mm['action'] ?? ''}',
        detail: '${mm['detail'] ?? ''}',
        by: '${mm['by'] ?? ''}',
        at: normMs(mm['at']),
      ));
    });
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  });
});

// ───────────────────────────── Staff session (switch user) ─────────────────────────────

class StaffSessionState {
  const StaffSessionState({required this.loaded, this.staffId});
  final bool loaded;

  /// null → sahip modu; dolu → bu personelin izinleriyle çalışılır.
  final String? staffId;
}

/// Sahip oturumu içinde "kullanıcı değiştir" durumu. Sayfa yenilense de personel modu korunur
/// (aksi halde yenileme ile sahip yetkisine dönülürdü). Anahtar merkez uid'sine bağlıdır.
class StaffSessionNotifier extends Notifier<StaffSessionState> {
  String _mid = '';
  static String _key(String mid) => 'revline_staff_session_$mid';

  @override
  StaffSessionState build() {
    _mid = ref.watch(currentMerchantIdProvider);
    if (_mid.isEmpty) return const StaffSessionState(loaded: true);
    final mid = _mid;
    SharedPreferences.getInstance().then((p) {
      if (!ref.mounted || _mid != mid) return;
      final id = p.getString(_key(mid));
      state = StaffSessionState(loaded: true, staffId: (id == null || id.isEmpty) ? null : id);
    }).catchError((Object _) {
      if (ref.mounted && _mid == mid) state = const StaffSessionState(loaded: true);
    });
    return const StaffSessionState(loaded: false);
  }

  Future<void> enterStaff(String staffId) async {
    state = StaffSessionState(loaded: true, staffId: staffId);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key(_mid), staffId);
    } catch (_) {}
  }

  Future<void> enterOwner() async {
    state = const StaffSessionState(loaded: true);
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_key(_mid));
    } catch (_) {}
  }
}

final staffSessionProvider = NotifierProvider<StaffSessionNotifier, StaffSessionState>(StaffSessionNotifier.new);

/// Kilit / kullanıcı değiştir ekranını açar (Staff sayfası, komut paleti, personel şeridi).
final staffSignInOpenProvider = StateProvider<bool>((ref) {
  ref.watch(currentMerchantIdProvider);
  return false;
});

/// Etkin erişim kapsamı. Personel izinleri canlı kayıttan okunur: sahip bir izni geri aldığında
/// veya hesabı kapattığında anında uygulanır.
final accessScopeProvider = Provider<AccessScope>((ref) {
  final session = ref.watch(staffSessionProvider);
  AccessScope scope;
  if (!session.loaded) {
    scope = const AccessScope.locked();
  } else if (session.staffId == null) {
    scope = const AccessScope.owner();
  } else {
    final staff = ref.watch(staffListProvider);
    final list = staff.asData?.value;
    if (list == null) {
      scope = const AccessScope.locked();
    } else {
      AppStaff? me;
      for (final s in list) {
        if (s.id == session.staffId) me = s;
      }
      scope = me == null ? const AccessScope.locked() : AccessScope.staff(me);
    }
  }
  AccessGuard.update(scope);
  return scope;
});

/// Kayıtlara yazılan "kim yaptı" bilgisi.
class Actor {
  const Actor(this.id, this.name, {this.isOwner = true});
  final String id;
  final String name;
  final bool isOwner;
}

final actorProvider = Provider<Actor>((ref) {
  final scope = ref.watch(accessScopeProvider);
  final mid = ref.watch(currentMerchantIdProvider);
  if (scope.isStaff && scope.staffId.isNotEmpty) return Actor('staff:${scope.staffId}', scope.staffName, isOwner: false);
  final m = ref.watch(merchantProvider).asData?.value;
  final email = FirebaseAuth.instance.currentUser?.email ?? '';
  final name = (m?.ownerName.trim().isNotEmpty ?? false) ? m!.ownerName.trim() : (email.isNotEmpty ? email : 'Owner');
  return Actor(mid, name);
});

// ───────────────────────────── Expenses ─────────────────────────────

List<AppExpense> _parseExpenses(dynamic raw, String branchKey) {
  final out = <AppExpense>[];
  _m(raw)?.forEach((k, v) {
    final mm = _m(v);
    if (mm == null) return;
    try {
      out.add(AppExpense.fromMap(k.toString(), mm, branchKey: branchKey));
    } catch (_) {}
  });
  out.sort((a, b) {
    final c = b.date.compareTo(a.date);
    return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
  });
  return out;
}

/// Aktif şubenin giderleri.
final expensesProvider = StreamProvider<List<AppExpense>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const <AppExpense>[]);
  final root = ref.watch(dataRootProvider);
  final key = branchKeyFor(ref.watch(activeBranchIdProvider));
  return FirebaseDatabase.instance.ref('$root/expenses').onValue.map((e) => _parseExpenses(e.snapshot.value, key));
});

/// Tüm şubelerin giderleri (yalnızca şube kırılımı raporu için; ana görünümden okunur).
final allBranchExpensesProvider = StreamProvider.autoDispose<Map<String, List<AppExpense>>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const <String, List<AppExpense>>{});
  final branches = ref.watch(branchesProvider).asData?.value ?? const [];
  final keys = <String>[kMainBranchKey, for (final b in branches) if (!b.isCenter) b.id];
  final ctrl = StreamController<Map<String, List<AppExpense>>>();
  final data = <String, List<AppExpense>>{};
  final subs = <StreamSubscription<DatabaseEvent>>[];
  for (final k in keys) {
    subs.add(FirebaseDatabase.instance.ref('${branchRootFor(mid, k)}/expenses').onValue.listen((e) {
      data[k] = _parseExpenses(e.snapshot.value, k);
      if (!ctrl.isClosed && data.length == keys.length) ctrl.add(Map.of(data));
    }, onError: (Object _) {
      data[k] = const <AppExpense>[];
      if (!ctrl.isClosed && data.length == keys.length) ctrl.add(Map.of(data));
    }));
  }
  ref.onDispose(() {
    for (final s in subs) {
      s.cancel();
    }
    ctrl.close();
  });
  return ctrl.stream;
});

final expenseActionsProvider = Provider<ExpenseActions>((ref) {
  return ExpenseActions(
    mid: ref.watch(currentMerchantIdProvider),
    root: ref.watch(dataRootProvider),
    actor: ref.watch(actorProvider),
  );
});

class ExpenseActions {
  ExpenseActions({required this.mid, required this.root, required this.actor});
  final String mid;
  final String root;
  final Actor actor;

  DatabaseReference get _db => FirebaseDatabase.instance.ref();

  void _session() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  /// Başka modülden gelen giderler yalnızca o modülden değişir.
  void _assertManual(AppExpense e) {
    if (e.isStaffLinked) throw PermissionDeniedException('This expense is managed from the Staff module.');
    if (e.isOrderLinked) throw PermissionDeniedException('This expense is managed from the Suppliers module.');
  }

  /// Yeni gider için kimlik (diyalog açılırken bir kez alınır → çift kaydı engelleyen anahtar).
  String newId() => FirebaseDatabase.instance.ref('$root/expenses').push().key ?? 'e${_now()}';

  Future<void> _log(String action, String expenseId, AppExpense e) async {
    try {
      await FirebaseDatabase.instance.ref('$root/expenseLog').push().set({
        'action': action,
        'expenseId': expenseId,
        'title': e.title,
        'category': e.category,
        'amount': money2(e.amount),
        'paidAmount': money2(e.paidAmount),
        'by': actor.name,
        'byId': actor.id,
        'at': ServerValue.timestamp,
      });
    } catch (_) {}
  }

  /// Oluşturur; aynı kimlik zaten varsa hiçbir şey yazmaz (false döner).
  Future<bool> create(String id, AppExpense draft) async {
    _session();
    AccessGuard.require(Perms.expensesCreate);
    if (draft.amount <= 0) throw ArgumentError('Amount must be positive');
    final now = _now();
    final approved = AccessGuard.can(Perms.expensesApprove);
    final data = AppExpense(
      id: id,
      title: draft.title.trim(),
      category: draft.category,
      amount: money2(draft.amount),
      paidAmount: money2(draft.paidAmount.clamp(0, draft.amount)),
      currency: draft.currency,
      date: draft.date,
      method: draft.method,
      payee: draft.payee.trim(),
      payeeType: draft.payeeType,
      dueDate: draft.dueDate,
      paidAt: draft.paidAmount > 0 ? (draft.paidAt > 0 ? draft.paidAt : now) : 0,
      reference: draft.reference.trim(),
      notes: draft.notes.trim(),
      createdById: actor.id,
      createdByName: actor.name,
      createdAt: now,
      updatedAt: now,
      approved: approved,
      approvedByName: approved ? actor.name : '',
    ).toMap();
    final res = await FirebaseDatabase.instance.ref('$root/expenses/$id').runTransaction((cur) {
      if (cur != null) return Transaction.abort();
      return Transaction.success(data);
    }, applyLocally: false);
    if (res.committed) await _log('create', id, draft);
    return res.committed;
  }

  Future<void> update(AppExpense before, AppExpense after) async {
    _session();
    AccessGuard.require(Perms.expensesEdit);
    _assertManual(before);
    if (after.amount <= 0) throw ArgumentError('Amount must be positive');
    final paid = money2(after.paidAmount.clamp(0, after.amount));
    await FirebaseDatabase.instance.ref('$root/expenses/${before.id}').update({
      'title': after.title.trim(),
      'category': after.category,
      'amount': money2(after.amount),
      'paidAmount': paid,
      'status': ExpenseStatus.derive(after.amount, paid),
      'date': after.date,
      'method': after.method,
      'payee': after.payee.trim(),
      'payeeType': after.payeeType,
      'dueDate': after.dueDate,
      'paidAt': paid > 0 ? (before.paidAt > 0 && toCents(paid) == toCents(before.paidAmount) ? before.paidAt : _now()) : 0,
      'reference': after.reference.trim(),
      'notes': after.notes.trim(),
      'updatedAt': _now(),
      'updatedBy': {'uid': actor.id, 'name': actor.name},
    });
    await _log('update', before.id, after);
  }

  /// Ödeme kaydı: kalan tutarı (veya [amount] kadarını) öder. İşlem içinde → eşzamanlı çift ödeme yok.
  Future<bool> recordPayment(AppExpense e, {double? amount, String method = ''}) async {
    _session();
    AccessGuard.require(Perms.expensesEdit);
    _assertManual(e);
    final now = _now();
    var applied = 0;
    final res = await FirebaseDatabase.instance.ref('$root/expenses/${e.id}').runTransaction((cur) {
      applied = 0;
      final m = _m(cur);
      // Yerel önbellek boşsa null gelir: null yazmak sunucuda kayıt varsa reddedilir ve gerçek
      // değerle yeniden çalışır; kayıt gerçekten yoksa no-op'tur.
      if (m == null) return Transaction.success(null);
      final a = toCents((m['amount'] as num?) ?? 0);
      final p = toCents((m['paidAmount'] as num?) ?? 0);
      final remaining = a - p;
      if (remaining <= 0) return Transaction.abort();
      final add = amount == null ? remaining : toCents(amount).clamp(0, remaining);
      if (add <= 0) return Transaction.abort();
      applied = add;
      final np = p + add;
      m['paidAmount'] = fromCents(np);
      m['status'] = ExpenseStatus.derive(fromCents(a), fromCents(np));
      m['paidAt'] = now;
      if (method.isNotEmpty) m['method'] = method;
      m['updatedAt'] = now;
      return Transaction.success(m);
    }, applyLocally: false);
    if (!res.committed || applied <= 0) return false;
    if (res.committed) await _log('payment', e.id, AppExpense.fromMap(e.id, {'title': e.title, 'category': e.category, 'amount': e.amount, 'paidAmount': fromCents(applied)}));
    return res.committed;
  }

  Future<void> approve(AppExpense e) async {
    _session();
    AccessGuard.require(Perms.expensesApprove);
    await FirebaseDatabase.instance.ref('$root/expenses/${e.id}').update({
      'approved': true,
      'approvedByName': actor.name,
      'approvedAt': _now(),
    });
    await _log('approve', e.id, e);
  }

  /// Kalıcı silme (yalnızca elle girilmiş giderler; personel giderleri Staff'tan iptal edilir).
  Future<void> delete(AppExpense e) async {
    _session();
    AccessGuard.require(Perms.expensesDelete);
    _assertManual(e);
    await _log('delete', e.id, e);
    await _db.child('$root/expenses/${e.id}').remove();
  }
}

// ───────────────────────────── Staff actions ─────────────────────────────

final staffActionsProvider = Provider<StaffActions>((ref) {
  return StaffActions(
    mid: ref.watch(currentMerchantIdProvider),
    actor: ref.watch(actorProvider),
    scope: ref.watch(accessScopeProvider),
  );
});

class StaffInput {
  const StaffInput({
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
  });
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
  final int payDay;
  final int payrollFrom;
  final String notes;
  final String emergencyName;
  final String emergencyPhone;
  final bool allBranches;
  final Set<String> branches;
  final String homeBranch;

  Map<String, Object?> profileFields() => {
        'name': name.trim(),
        'phone': phone.trim(),
        'email': email.trim(),
        'title': title.trim(),
        'department': department.trim(),
        'avatarUrl': avatarUrl,
        'startDate': startDate,
        'payDay': payDay,
        'payrollFrom': payrollFrom,
        'notes': notes.trim(),
        'emergencyName': emergencyName.trim(),
        'emergencyPhone': emergencyPhone.trim(),
        'allBranches': allBranches,
        'branches': allBranches || branches.isEmpty ? null : {for (final b in branches) b: true},
        'homeBranch': homeBranch.isEmpty ? kMainBranchKey : homeBranch,
      };
}

class StaffAccountResult {
  const StaffAccountResult({required this.email, required this.uid});
  final String email;
  final String uid;
}

class StaffActions {
  StaffActions({required this.mid, required this.actor, required this.scope});
  final String mid;
  final Actor actor;
  final AccessScope scope;

  String get _base => 'merchants/$mid';
  DatabaseReference get _root => FirebaseDatabase.instance.ref();

  void _session() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  String newStaffId() => FirebaseDatabase.instance.ref('$_base/staff').push().key ?? 's${_now()}';
  String newTxId() => FirebaseDatabase.instance.ref('$_base/staffTransactions').push().key ?? 't${_now()}';

  Map<String, Object?> _logEntry(String staffId, String action, String detail) => {
        'staffId': staffId,
        'action': action,
        'detail': detail,
        'by': actor.name,
        'byId': actor.id,
        'at': ServerValue.timestamp,
      };

  String _logPath() => '$_base/staffLog/${FirebaseDatabase.instance.ref('$_base/staffLog').push().key}';

  Future<bool> create(String id, StaffInput input) async {
    _session();
    AccessGuard.require(Perms.staffCreate);
    if (input.name.trim().isEmpty) throw ArgumentError('Name is required');
    if (input.salary < 0) throw ArgumentError('Salary cannot be negative');
    final now = _now();
    final data = <String, Object?>{
      ...input.profileFields(),
      'status': input.status,
      'salary': money2(input.salary),
      'frequency': input.frequency,
      'createdAt': now,
      'updatedAt': now,
      'createdBy': actor.name,
      'salaryHistory': {
        'h$now': {'amount': money2(input.salary), 'frequency': input.frequency, 'effectiveFrom': 0, 'at': now, 'by': actor.name},
      },
      'statusHistory': {
        'h$now': {'status': input.status, 'at': input.startDate > 0 ? input.startDate : now, 'by': actor.name, 'note': 'Profile created'},
      },
    };
    final res = await FirebaseDatabase.instance.ref('$_base/staff/$id').runTransaction((cur) {
      if (cur != null) return Transaction.abort();
      return Transaction.success(data);
    }, applyLocally: false);
    if (res.committed) {
      await _root.update({_logPath(): _logEntry(id, 'created', input.name.trim())});
    }
    return res.committed;
  }

  /// Profil güncellemesi. Maaş değişirse tarihçeye yeni kayıt eklenir ([salaryEffectiveFrom]'dan itibaren);
  /// geçmiş ödemeler ve geçmiş dönem yükümlülükleri değişmez.
  Future<void> update(AppStaff before, StaffInput input, {int? salaryEffectiveFrom}) async {
    _session();
    AccessGuard.require(Perms.staffEdit);
    if (input.name.trim().isEmpty) throw ArgumentError('Name is required');
    final now = _now();
    final updates = <String, Object?>{};
    input.profileFields().forEach((k, v) => updates['$_base/staff/${before.id}/$k'] = v);
    updates['$_base/staff/${before.id}/updatedAt'] = now;

    final salaryChanged = toCents(input.salary) != toCents(before.salary) || input.frequency != before.frequency;
    if (salaryChanged) {
      AccessGuard.require(Perms.staffCompensation);
      if (input.salary < 0) throw ArgumentError('Salary cannot be negative');
      final eff = salaryEffectiveFrom ?? now;
      updates['$_base/staff/${before.id}/salary'] = money2(input.salary);
      updates['$_base/staff/${before.id}/frequency'] = input.frequency;
      // Eski kayıtlarda tarihçe yoksa önceki maaş da tarihçeye taşınır (geçmiş dönemler korunur).
      if (before.salaryHistory.isEmpty) {
        updates['$_base/staff/${before.id}/salaryHistory/h0'] = {
          'amount': money2(before.salary),
          'frequency': before.frequency,
          'effectiveFrom': 0,
          'at': before.createdAt,
          'by': '',
        };
      }
      updates['$_base/staff/${before.id}/salaryHistory/h$now'] = {
        'amount': money2(input.salary),
        'frequency': input.frequency,
        'effectiveFrom': eff,
        'at': now,
        'by': actor.name,
      };
      updates[_logPath()] = _logEntry(before.id, 'salary_changed', '${money2(before.salary)} → ${money2(input.salary)}');
    }
    if (input.status != before.status) {
      AccessGuard.require(input.status == StaffStatus.inactive ? Perms.staffDeactivate : Perms.staffEdit);
      updates['$_base/staff/${before.id}/status'] = input.status;
      if (before.statusHistory.isEmpty) {
        updates['$_base/staff/${before.id}/statusHistory/h0'] = {'status': before.status, 'at': before.createdAt, 'by': '', 'note': ''};
      }
      updates['$_base/staff/${before.id}/statusHistory/h$now'] = {'status': input.status, 'at': now, 'by': actor.name, 'note': ''};
      updates['${_logPath()}x'] = _logEntry(before.id, 'status_changed', '${before.status} → ${input.status}');
    }
    updates['${_logPath()}u'] = _logEntry(before.id, 'profile_updated', input.name.trim());
    await _root.update(updates);
  }

  Future<void> setStatus(AppStaff s, String status, {String note = ''}) async {
    _session();
    AccessGuard.require(status == StaffStatus.inactive ? Perms.staffDeactivate : Perms.staffEdit);
    if (scope.isStaff && scope.staffId == s.id) throw PermissionDeniedException('You cannot change your own employment status.');
    if (s.status == status) return;
    final now = _now();
    final updates = <String, Object?>{
      '$_base/staff/${s.id}/status': status,
      '$_base/staff/${s.id}/updatedAt': now,
      '$_base/staff/${s.id}/statusHistory/h$now': {'status': status, 'at': now, 'by': actor.name, 'note': note},
      _logPath(): _logEntry(s.id, 'status_changed', '${s.status} → $status'),
    };
    if (s.statusHistory.isEmpty) {
      updates['$_base/staff/${s.id}/statusHistory/h0'] = {'status': s.status, 'at': s.createdAt, 'by': '', 'note': ''};
    }
    // Pasife alınan personelin giriş erişimi de kapanır.
    if (status == StaffStatus.inactive && s.account.isActive) {
      updates['$_base/staff/${s.id}/account/status'] = 'disabled';
      updates['$_base/staff/${s.id}/account/disabledAt'] = now;
    }
    await _root.update(updates);
  }

  Future<void> addNote(AppStaff s, String note) async {
    _session();
    AccessGuard.require(Perms.staffEdit);
    final t = note.trim();
    if (t.isEmpty) return;
    await _root.update({_logPath(): _logEntry(s.id, 'note', t)});
  }

  // ── Compensation ──

  /// Hareketi ve (varsa) bağlı gideri BİR KEZ oluşturur. Aynı [tx.id] ile tekrar çağrılırsa
  /// mevcut hareket korunur; yalnızca eksik gider (kesinti sonrası yarım kalmışsa) tamamlanır.
  Future<bool> recordTx(StaffTx draft, AppStaff staff) async {
    _session();
    AccessGuard.require(Perms.staffCompensation);
    if (scope.isStaff && scope.staffId == staff.id) throw PermissionDeniedException('You cannot record compensation for yourself.');
    if (draft.amount <= 0) throw ArgumentError('Amount must be positive');
    final now = _now();
    final branchKey = staff.homeBranch.isEmpty ? kMainBranchKey : staff.homeBranch;
    final expenseId = draft.createsExpense ? expenseIdForStaffTx(draft.id) : '';
    final paid = StaffTxType.alwaysPaid(draft.type) || draft.paid;
    final tx = StaffTx(
      id: draft.id,
      staffId: staff.id,
      staffName: staff.name,
      type: draft.type,
      amount: money2(draft.amount),
      date: draft.date,
      paid: paid,
      paidAt: paid ? (draft.paidAt > 0 ? draft.paidAt : now) : 0,
      branchKey: branchKey,
      expenseId: expenseId,
      method: draft.method,
      period: draft.period,
      reason: draft.reason.trim(),
      notes: draft.notes.trim(),
      createdByName: actor.name,
      createdById: actor.id,
      createdAt: now,
      updatedAt: now,
    );
    final txRef = FirebaseDatabase.instance.ref('$_base/staffTransactions/${tx.id}');
    final res = await txRef.runTransaction((cur) {
      if (cur != null) return Transaction.abort();
      return Transaction.success(tx.toMap());
    }, applyLocally: false);

    // Hareket bu çağrıda oluşmadıysa mevcut kaydı kullan (yeniden deneme / çift tıklama).
    StaffTx stored = tx;
    if (!res.committed) {
      final snap = await txRef.get();
      final mm = _m(snap.value);
      if (mm == null) return false;
      stored = StaffTx.fromMap(tx.id, mm);
    }
    if (stored.expenseId.isNotEmpty) {
      final exp = stored.toExpense(createdByName: stored.createdByName, createdById: stored.createdById);
      if (exp != null) {
        final expRef = FirebaseDatabase.instance.ref('${branchRootFor(mid, stored.branchKey)}/expenses/${stored.expenseId}');
        await expRef.runTransaction((cur) {
          if (cur != null) return Transaction.abort(); // gider zaten var → asla ikinci kez yazılmaz
          return Transaction.success(exp.toMap());
        }, applyLocally: false);
      }
    }
    if (res.committed) {
      await _root.update({_logPath(): _logEntry(staff.id, 'tx_${tx.type}', '${money2(tx.amount)}')});
    }
    return res.committed;
  }

  /// Hareket düzenleme: hareket ve bağlı gider tek atomik çok-yollu güncellemeyle değişir.
  Future<void> updateTx(StaffTx before, {required double amount, required int date, required String reason, required String notes, required String method}) async {
    _session();
    AccessGuard.require(Perms.staffCompensation);
    if (before.isVoid) throw StateError('This transaction was reversed.');
    if (scope.isStaff && scope.staffId == before.staffId) throw PermissionDeniedException('You cannot edit your own compensation.');
    if (amount <= 0) throw ArgumentError('Amount must be positive');
    final now = _now();
    final a = money2(amount);
    final updates = <String, Object?>{
      '$_base/staffTransactions/${before.id}/amount': a,
      '$_base/staffTransactions/${before.id}/date': date,
      '$_base/staffTransactions/${before.id}/reason': reason.trim(),
      '$_base/staffTransactions/${before.id}/notes': notes.trim(),
      '$_base/staffTransactions/${before.id}/method': method,
      '$_base/staffTransactions/${before.id}/updatedAt': now,
      _logPath(): _logEntry(before.staffId, 'tx_edited', '${StaffTxType.label(before.type)}: ${money2(before.amount)} → $a'),
    };
    if (before.expenseId.isNotEmpty) {
      final p = '${branchRootFor(mid, before.branchKey)}/expenses/${before.expenseId}';
      final paid = StaffTxType.alwaysPaid(before.type) || before.paid;
      updates['$p/amount'] = a;
      updates['$p/paidAmount'] = paid ? a : 0;
      updates['$p/status'] = paid ? ExpenseStatus.paid : ExpenseStatus.unpaid;
      updates['$p/date'] = date;
      updates['$p/method'] = method;
      updates['$p/notes'] = reason.trim().isEmpty ? notes.trim() : (notes.trim().isEmpty ? reason.trim() : '${reason.trim()}\n${notes.trim()}');
      updates['$p/updatedAt'] = now;
    }
    await _root.update(updates);
  }

  /// Ödenmemiş prim / ek ödemeyi ödendi olarak işaretler (hareket + gider birlikte).
  Future<void> markTxPaid(StaffTx t, {String method = ''}) async {
    _session();
    AccessGuard.require(Perms.staffCompensation);
    if (t.isVoid || t.paid) return;
    if (scope.isStaff && scope.staffId == t.staffId) throw PermissionDeniedException('You cannot edit your own compensation.');
    final now = _now();
    final updates = <String, Object?>{
      '$_base/staffTransactions/${t.id}/paid': true,
      '$_base/staffTransactions/${t.id}/paidAt': now,
      '$_base/staffTransactions/${t.id}/updatedAt': now,
      _logPath(): _logEntry(t.staffId, 'tx_paid', '${StaffTxType.label(t.type)} · ${money2(t.amount)}'),
    };
    if (method.isNotEmpty) updates['$_base/staffTransactions/${t.id}/method'] = method;
    if (t.expenseId.isNotEmpty) {
      final p = '${branchRootFor(mid, t.branchKey)}/expenses/${t.expenseId}';
      updates['$p/paidAmount'] = money2(t.amount);
      updates['$p/status'] = ExpenseStatus.paid;
      updates['$p/paidAt'] = now;
      updates['$p/updatedAt'] = now;
      if (method.isNotEmpty) updates['$p/method'] = method;
    }
    await _root.update(updates);
  }

  /// Ters kayıt (iptal): hareket ve gider silinmez, "void" olarak işaretlenir → toplamlardan düşer,
  /// denetim izi kalır.
  Future<void> voidTx(StaffTx t, String reason) async {
    _session();
    AccessGuard.require(Perms.staffCompensation);
    if (t.isVoid) return;
    if (scope.isStaff && scope.staffId == t.staffId) throw PermissionDeniedException('You cannot edit your own compensation.');
    final now = _now();
    final updates = <String, Object?>{
      '$_base/staffTransactions/${t.id}/void': true,
      '$_base/staffTransactions/${t.id}/voidReason': reason.trim(),
      '$_base/staffTransactions/${t.id}/voidedAt': now,
      '$_base/staffTransactions/${t.id}/updatedAt': now,
      _logPath(): _logEntry(t.staffId, 'tx_reversed', '${StaffTxType.label(t.type)} · ${money2(t.amount)}'),
    };
    if (t.expenseId.isNotEmpty) {
      final p = '${branchRootFor(mid, t.branchKey)}/expenses/${t.expenseId}';
      updates['$p/void'] = true;
      updates['$p/voidReason'] = reason.trim();
      updates['$p/updatedAt'] = now;
    }
    await _root.update(updates);
  }

  // ── Permissions & accounts ──

  Future<void> setPermissions(AppStaff s, Set<String> requested) async {
    _session();
    final clean = Perms.sanitize(requested);
    final check = scope.canAssignPermissions(targetStaffId: s.id, current: s.permissions, requested: clean);
    if (!check.allowed) throw PermissionDeniedException(check.reason);
    final now = _now();
    await _root.update({
      '$_base/staff/${s.id}/permissions': {for (final p in clean) permKeyToDb(p): true},
      '$_base/staff/${s.id}/permissionsUpdatedAt': now,
      '$_base/staff/${s.id}/permissionsUpdatedBy': actor.name,
      _logPath(): _logEntry(s.id, 'permissions_changed', '${clean.length} permissions'),
    });
  }

  /// Personel girişi oluşturur. İkincil Firebase uygulaması kullanılır: sahibin oturumu
  /// (FirebaseAuth.instance) hiç değişmez. Şifre veritabanına / loglara YAZILMAZ.
  Future<StaffAccountResult> createAccount(AppStaff s, {required String email, required String password, required Set<String> permissions}) async {
    _session();
    AccessGuard.require(Perms.staffAccounts);
    if (scope.isStaff && scope.staffId == s.id) throw PermissionDeniedException('You cannot create an account for yourself.');
    if (s.account.exists) throw StateError('This staff member already has a sign-in.');
    if (s.isInactive) throw StateError('Reactivate this staff member before creating a sign-in.');
    final clean = Perms.sanitize(permissions);
    final check = scope.canAssignPermissions(targetStaffId: s.id, current: const <String>{}, requested: clean);
    if (!check.allowed) throw PermissionDeniedException(check.reason);
    final mail = email.trim().toLowerCase();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(mail)) throw ArgumentError('Enter a valid email address.');
    if (password.length < 8) throw ArgumentError('Password must be at least 8 characters.');

    FirebaseApp? secondary;
    String uid;
    try {
      secondary = await Firebase.initializeApp(
        name: 'revline_staff_${DateTime.now().microsecondsSinceEpoch}',
        options: Firebase.app().options,
      );
      final auth = FirebaseAuth.instanceFor(app: secondary);
      try {
        final cred = await auth.createUserWithEmailAndPassword(email: mail, password: password);
        uid = cred.user?.uid ?? '';
      } on FirebaseAuthException catch (e) {
        throw StateError(_authMessage(e));
      }
      try {
        await auth.signOut();
      } catch (_) {}
    } finally {
      try {
        await secondary?.delete();
      } catch (_) {}
    }
    if (uid.isEmpty) throw StateError('The account could not be created.');

    final now = _now();
    await _root.update({
      '$_base/staff/${s.id}/account': {
        'uid': uid,
        'email': mail,
        'status': 'active',
        'createdAt': now,
        'createdBy': actor.name,
      },
      '$_base/staff/${s.id}/permissions': {for (final p in clean) permKeyToDb(p): true},
      '$_base/staff/${s.id}/permissionsUpdatedAt': now,
      '$_base/staff/${s.id}/permissionsUpdatedBy': actor.name,
      '$_base/staff/${s.id}/updatedAt': now,
      _logPath(): _logEntry(s.id, 'account_created', mail),
    });
    return StaffAccountResult(email: mail, uid: uid);
  }

  Future<void> setAccountStatus(AppStaff s, bool active) async {
    _session();
    AccessGuard.require(Perms.staffAccounts);
    if (scope.isStaff && scope.staffId == s.id) throw PermissionDeniedException('You cannot change your own sign-in access.');
    if (!s.account.exists) return;
    if (active && s.isInactive) throw StateError('Reactivate this staff member before enabling sign-in.');
    final now = _now();
    await _root.update({
      '$_base/staff/${s.id}/account/status': active ? 'active' : 'disabled',
      '$_base/staff/${s.id}/account/disabledAt': active ? null : now,
      '$_base/staff/${s.id}/updatedAt': now,
      _logPath(): _logEntry(s.id, active ? 'account_enabled' : 'account_disabled', s.account.email),
    });
  }
}

String _authMessage(FirebaseAuthException e) {
  switch (e.code) {
    case 'email-already-in-use':
      return 'This email is already registered. Use a different email for the staff sign-in.';
    case 'invalid-email':
      return 'Enter a valid email address.';
    case 'weak-password':
      return 'Password is too weak. Use at least 8 characters.';
    case 'operation-not-allowed':
      return 'Email/password sign-in is disabled for this Firebase project.';
    case 'too-many-requests':
      return 'Too many attempts. Try again in a few minutes.';
    case 'network-request-failed':
      return 'Network error. Check your connection and try again.';
    case 'wrong-password':
    case 'invalid-credential':
    case 'user-not-found':
    case 'INVALID_LOGIN_CREDENTIALS':
      return 'Incorrect email or password.';
    case 'user-disabled':
      return 'This sign-in has been disabled.';
    default:
      return e.message ?? e.code;
  }
}

// ───────────────────────────── Sign-in verification ─────────────────────────────

final staffAuthProvider = Provider<StaffAuth>((ref) => StaffAuth(ref));

/// Kimlik doğrulaması her zaman Firebase Auth'a karşı, ikincil uygulama örneğinde yapılır
/// (sahibin birincil oturumu etkilenmez). Veritabanında şifre karşılaştırması YOKTUR.
class StaffAuth {
  StaffAuth(this.ref);
  final Ref ref;

  Future<String> _verify(String email, String password) async {
    FirebaseApp? secondary;
    try {
      secondary = await Firebase.initializeApp(
        name: 'revline_verify_${DateTime.now().microsecondsSinceEpoch}',
        options: Firebase.app().options,
      );
      final auth = FirebaseAuth.instanceFor(app: secondary);
      try {
        final cred = await auth.signInWithEmailAndPassword(email: email.trim(), password: password);
        final uid = cred.user?.uid ?? '';
        try {
          await auth.signOut();
        } catch (_) {}
        return uid;
      } on FirebaseAuthException catch (e) {
        throw StateError(_authMessage(e));
      }
    } finally {
      try {
        await secondary?.delete();
      } catch (_) {}
    }
  }

  /// Personel girişi: e-posta + şifre doğrulanır, uid bu merkezin aktif bir personel hesabına
  /// bağlı olmalıdır. Başarılı → personel modu.
  Future<AppStaff> signInStaff(String email, String password) async {
    final mid = ref.read(currentMerchantIdProvider);
    if (mid.isEmpty) throw StateError('No merchant session');
    final uid = await _verify(email, password);
    if (uid.isEmpty) throw StateError('Incorrect email or password.');
    final snap = await FirebaseDatabase.instance.ref('merchants/$mid/staff').get();
    AppStaff? match;
    _m(snap.value)?.forEach((k, v) {
      final mm = _m(v);
      if (mm == null) return;
      final s = AppStaff.fromMap(k.toString(), mm);
      if (s.account.uid == uid) match = s;
    });
    final s = match;
    if (s == null) throw StateError('This sign-in is not linked to a staff profile at this center.');
    if (!s.account.isActive) throw StateError('This sign-in has been disabled by the owner.');
    if (s.isInactive) throw StateError('This staff member is inactive.');
    await ref.read(staffSessionProvider.notifier).enterStaff(s.id);
    try {
      await FirebaseDatabase.instance.ref().update({
        'merchants/$mid/staff/${s.id}/account/lastSignInAt': ServerValue.timestamp,
        'merchants/$mid/staffLog/${FirebaseDatabase.instance.ref('merchants/$mid/staffLog').push().key}': {
          'staffId': s.id,
          'action': 'signed_in',
          'detail': s.account.email,
          'by': s.name,
          'byId': 'staff:${s.id}',
          'at': ServerValue.timestamp,
        },
      });
    } catch (_) {}
    return s;
  }

  /// Sahip: yalnızca şifre — oturumdaki sahip hesabının e-postasıyla Firebase Auth'ta doğrulanır
  /// ve dönen uid'nin oturumdaki merkezle aynı olması şarttır.
  Future<void> signInOwner(String password) async {
    final user = FirebaseAuth.instance.currentUser;
    final mid = ref.read(currentMerchantIdProvider);
    final email = user?.email ?? '';
    if (user == null || mid.isEmpty) throw StateError('No merchant session');
    if (email.isEmpty) throw StateError('The owner account has no email/password sign-in.');
    final uid = await _verify(email, password);
    if (uid != user.uid || uid != mid) throw StateError('Incorrect password.');
    await ref.read(staffSessionProvider.notifier).enterOwner();
  }
}
