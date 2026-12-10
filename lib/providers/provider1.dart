// lib/providers/provider1.dart

import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../data/models/admin_calcs.dart';
import '../data/models/model1.dart';
import '../data/models/finance_models.dart' show AppExpense, ExpenseCategories, ExpenseStatus, Perms, expensePaymentMethods, money2, toCents;
import 'access_guard.dart';
import 'finance_providers.dart' show Actor, actorProvider;
import '../core/code_registry.dart';

Map<dynamic, dynamic>? _asMap(dynamic v) => v is Map ? Map<dynamic, dynamic>.from(v) : null;

/// Müşteri ana şubeye (merkeze) mi ait? Yalnızca açıkça bağlı olanlar: connectedMerchants/{mid} == true
/// veya customers/{uid}/merchants/{mid} düğümü var. connectedMerchants alanı hiç olmayan kayıtlar
/// artık "herkese ait" sayılmaz. Yalnızca bir ŞUBE koduyla bağlanan müşteriler (branchOnly) merkez
/// listesine karışmaz; kendi şubelerinde görünür.
bool isMainBranchMember(Map<dynamic, dynamic> data, String mid) {
  final connected = _asMap(data['connectedMerchants']);
  final merchantsMap = _asMap(data['merchants']);
  final viaConnected = connected != null && connected[mid] == true;
  final viaMerchants = merchantsMap != null && merchantsMap.containsKey(mid);
  if (!viaConnected && !viaMerchants) return false;
  final node = merchantsMap == null ? null : _asMap(merchantsMap[mid]);
  if (node != null && node['branchOnly'] == true) return false;
  return true;
}

/// İkincil şube kökü altındaki müşteri kaydı müşteri uygulamasından gelen bir bağlantı mı?
/// (merchants/{mid}/branchData/{bid}/customers/{uid}/linked == true)
Future<bool> isLinkedBranchCustomer(String rootPath, String uid) async {
  if (uid.isEmpty || rootPath.split('/').length <= 3) return false;
  try {
    final s = await FirebaseDatabase.instance.ref('$rootPath/customers/$uid/linked').get();
    return s.value == true;
  } catch (_) {
    return false;
  }
}

/// Aktif ikincil şubenin müşterileri (ham haritalar, uid -> kayıt).
/// - Şubeye admin panelinden eklenen müşteriler: şube düğümündeki yerel kayıt aynen kullanılır.
/// - Müşteri uygulamasından şube koduyla bağlananlar (linked == true): profil, araç, FCM ve sadakat
///   verisi customers/{uid} altından canlı okunur ve şube bağlantısıyla birleştirilir.
Stream<Map<String, Map<dynamic, dynamic>>> branchCustomersStream(Ref ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  final bid = ref.watch(activeBranchIdProvider);
  if (mid.isEmpty || bid == null || bid.isEmpty) {
    return Stream.value(const <String, Map<dynamic, dynamic>>{});
  }
  final root = ref.watch(dataRootProvider);
  final ctrl = StreamController<Map<String, Map<dynamic, dynamic>>>();
  final local = <String, Map<dynamic, dynamic>>{};
  final globals = <String, Map<dynamic, dynamic>?>{};
  final subs = <String, StreamSubscription<DatabaseEvent>>{};
  Map<dynamic, dynamic>? meta;
  var branchReady = false;

  void emit() {
    if (ctrl.isClosed || meta == null || !branchReady) return;
    final out = <String, Map<dynamic, dynamic>>{};
    local.forEach((uid, rec) {
      if (rec['linked'] == true) {
        final g = globals[uid];
        out[uid] = applyCustomerMeta(g == null ? rec : <dynamic, dynamic>{...g, 'linked': true}, meta![uid], mid);
      } else {
        out[uid] = applyCustomerMeta(rec, meta![uid], mid);
      }
    });
    ctrl.add(out);
  }

  final metaSub = _listenCustomerMeta(root, (m) {
    meta = m;
    emit();
  });

  final branchSub = FirebaseDatabase.instance.ref('$root/customers').onValue.listen((e) {
    local.clear();
    final data = _asMap(e.snapshot.value);
    if (data != null) {
      data.forEach((k, v) {
        final m = _asMap(v);
        if (m != null) local[k.toString()] = m;
      });
    }
    final linkedIds = <String>{
      for (final en in local.entries)
        if (en.value['linked'] == true) en.key,
    };
    for (final id in subs.keys.where((k) => !linkedIds.contains(k)).toList()) {
      subs.remove(id)?.cancel();
      globals.remove(id);
    }
    for (final id in linkedIds) {
      if (subs.containsKey(id)) continue;
      subs[id] = FirebaseDatabase.instance.ref('customers/$id').onValue.listen((ge) {
        globals[id] = _asMap(ge.snapshot.value);
        emit();
      }, onError: (Object _) {});
    }
    branchReady = true;
    emit();
  }, onError: (Object err, StackTrace st) {
    if (!ctrl.isClosed) ctrl.addError(err, st);
  });

  ref.onDispose(() {
    metaSub.cancel();
    branchSub.cancel();
    for (final s in subs.values) {
      s.cancel();
    }
    subs.clear();
    ctrl.close();
  });
  return ctrl.stream;
}

/// Merkezin müşteri düzeltmeleri / arşiv işaretleri ({root}/customerMeta). Okunamazsa boş sayılır:
/// liste yine de gösterilir.
StreamSubscription<DatabaseEvent> _listenCustomerMeta(String root, void Function(Map<dynamic, dynamic>) onData) =>
    FirebaseDatabase.instance.ref('$root/customerMeta').onValue.listen(
          (e) => onData(_asMap(e.snapshot.value) ?? const {}),
          onError: (Object _) => onData(const {}),
        );

/// Müşteriyi merkezin üye indeksine ekler (merchants/{mid}/memberIndex/{uid}). Hata yutulur:
/// indeks yalnızca listeleme içindir, bağlantının kendisi customers/{uid} altındadır.
Future<void> addToMemberIndex(String mid, String uid) async {
  if (mid.isEmpty || uid.isEmpty) return;
  try {
    await FirebaseDatabase.instance.ref('merchants/$mid/memberIndex/$uid').set(true);
  } catch (_) {}
}

/// Tek seferlik göç: indeks hiç oluşturulmamış merkezlerde mevcut müşteri bağlantılarını indekse
/// yazar. TÜM `customers` düğümü yalnızca bu göçte ve yalnızca bir kez okunur (işaret:
/// merchants/{mid}/memberIndexMigratedAt). Mevcut veri silinmez veya değiştirilmez.
final Map<String, Future<void>> _memberIndexMigrations = {};
Future<void> ensureMemberIndexMigrated(String mid) {
  if (mid.isEmpty) return Future.value();
  return _memberIndexMigrations.putIfAbsent(mid, () async {
    final db = FirebaseDatabase.instance;
    try {
      // İndeks en fazla günde bir (oturum başına bir kez) yeniden taranır: müşteri uygulamasının
      // memberIndex yazısı veritabanı kurallarınca reddedilse bile yeni müşteri en geç ertesi
      // taramada listeye girer. Sürekli dinleme yerine günde tek okuma (C-01).
      final flag = await db.ref('merchants/$mid/memberIndexMigratedAt').get();
      final last = flag.value is num ? (flag.value as num).toInt() : 0;
      if (last > 0 && DateTime.now().millisecondsSinceEpoch - last < kDayMs) return;
      final all = await db.ref('customers').get();
      final entries = memberIndexFromCustomers(all.value, mid);
      await db.ref('merchants/$mid').update(<String, Object?>{
        for (final e in entries.entries) 'memberIndex/${e.key}': e.value,
        'memberIndexMigratedAt': ServerValue.timestamp,
      });
    } catch (_) {
      // Bir sonraki oturumda yeniden denenir.
      _memberIndexMigrations.remove(mid);
    }
  });
}

final Map<String, Future<CodeClaim>> _centerCodeChecks = {};

/// Kayıt defterinde merkez kodu kaydı olmayan ESKİ merkezler için oturum başına bir kez
/// platform/branchCodes/{KOD} = {mid, center:true} yazar (idempotent; başkasına ait kayda dokunmaz).
/// Böylece müşteri uygulaması kodu sorgu yerine doğrudan kayıttan çözer. Sonuç 'taken' ise kod
/// başka bir merkezle çakışıyordur: merkez Center code sayfasından yeni kod üretmelidir.
Future<CodeClaim> ensureCenterCodeRegistered(String mid, String code) {
  if (mid.isEmpty || CodeRegistry.isPlaceholder(code) || !CodeRegistry.validKey(code)) {
    return Future.value(CodeClaim.taken);
  }
  return _centerCodeChecks.putIfAbsent('$mid|$code', () async {
    final r = await CodeRegistry.claimCenter(mid, code);
    if (r == CodeClaim.unsupported) _centerCodeChecks.remove('$mid|$code');
    return r;
  });
}

/// C-01: Ana şube (merkez) müşterileri — ham kayıtlar (uid -> customers/{uid}).
/// Eskiden TÜM `customers` düğümü (platformdaki her merkezin her müşterisi) dinlenip istemcide
/// süzülüyordu. Artık yalnızca merchants/{mid}/memberIndex'teki müşteriler tek tek dinlenir ve
/// isMainBranchMember ile süzülür (şube görünümündeki branchCustomersStream ile aynı desen).
Stream<Map<String, Map<dynamic, dynamic>>> mainMembersStream(Ref ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const <String, Map<dynamic, dynamic>>{});
  final ctrl = StreamController<Map<String, Map<dynamic, dynamic>>>();
  final globals = <String, Map<dynamic, dynamic>?>{};
  final loaded = <String>{};
  final subs = <String, StreamSubscription<DatabaseEvent>>{};
  var ids = <String>{};
  var indexReady = false;
  StreamSubscription<DatabaseEvent>? indexSub;
  Map<dynamic, dynamic>? meta;

  void emit() {
    if (ctrl.isClosed || !indexReady || meta == null) return;
    // İlk yüklemede tüm üyeler gelene kadar bekle (liste parça parça "boş" görünmesin).
    if (!ids.every(loaded.contains)) return;
    final out = <String, Map<dynamic, dynamic>>{};
    for (final id in ids) {
      final g = globals[id];
      if (g != null && isMainBranchMember(g, mid)) out[id] = applyCustomerMeta(g, meta![id], mid);
    }
    ctrl.add(out);
  }

  final metaSub = _listenCustomerMeta('merchants/$mid', (m) {
    meta = m;
    emit();
  });

  void listenIndex() {
    indexSub = FirebaseDatabase.instance.ref('merchants/$mid/memberIndex').onValue.listen((e) {
      ids = memberIndexIds(e.snapshot.value);
      for (final id in subs.keys.where((k) => !ids.contains(k)).toList()) {
        subs.remove(id)?.cancel();
        globals.remove(id);
        loaded.remove(id);
      }
      for (final id in ids) {
        if (subs.containsKey(id)) continue;
        subs[id] = FirebaseDatabase.instance.ref('customers/$id').onValue.listen((ge) {
          globals[id] = _asMap(ge.snapshot.value);
          loaded.add(id);
          emit();
        }, onError: (Object _) {
          loaded.add(id);
          emit();
        });
      }
      indexReady = true;
      emit();
    }, onError: (Object err, StackTrace st) {
      if (!ctrl.isClosed) ctrl.addError(err, st);
    });
  }

  ensureMemberIndexMigrated(mid).whenComplete(() {
    if (!ctrl.isClosed) listenIndex();
  });

  ref.onDispose(() {
    metaSub.cancel();
    indexSub?.cancel();
    for (final s in subs.values) {
      s.cancel();
    }
    subs.clear();
    ctrl.close();
  });
  return ctrl.stream;
}

// 1. Firebase Auth Dinleyicisi (Giriş Yapmış Kullanıcı)
final authStateProvider = StreamProvider<User?>((ref) {
  return FirebaseAuth.instance.authStateChanges();
});

/// Tüm çıkış yolları (üst bar menüsü, kenar çubuğu, Ayarlar, komut paleti) için tek giriş noktası.
/// - Şube seçimi sıfırlanır, Firebase Auth oturumu kapatılır.
/// - Hesap kapsamlı tüm sağlayıcılar currentMerchantIdProvider → authStateProvider zincirine bağlıdır;
///   uid boşaldığında eski merkezin dinleyicileri kapanır ve sonraki girişte yalnızca yeni merkezin
///   verisi yüklenir (sayfa yenilemesi gerekmez). Statik uygulama ayarlarına (dil, tema, platform
///   faturalama/push ayarları) dokunulmaz.
Future<void> signOutAndReset(WidgetRef ref) async {
  ref.read(activeBranchIdProvider.notifier).state = null;
  await FirebaseAuth.instance.signOut();
}

// 2. O Anki Giriş Yapmış Merchant ID (UID)
final currentMerchantIdProvider = Provider<String>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  return user?.uid ?? FirebaseAuth.instance.currentUser?.uid ?? '';
});


// Branch isolation. Null means the existing main-branch data path.
// Oturum açan hesap (uid) değiştiğinde seçim otomatik olarak ana şubeye döner: önceki merkezin
// şube kimliği yeni hesabın veri köküne asla taşınmaz (çıkış hangi yoldan yapılırsa yapılsın).
final activeBranchIdProvider = StateProvider<String?>((ref) {
  ref.watch(currentMerchantIdProvider);
  return null;
});
final dataRootProvider = Provider<String>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  final bid = ref.watch(activeBranchIdProvider);
  if (mid.isEmpty) return 'merchants';
  return bid == null || bid.isEmpty ? 'merchants/$mid' : 'merchants/$mid/branchData/$bid';
});

// 3. Merchant (Merkez) Bilgisi - Canlı Stream
/// M-13: merchants/{mid} düğümünün TAMAMINI dinlemek yerine yalnızca verilen üst-düzey alanları
/// dinler (müşteriler, işler, faturalar, branchData gibi büyük alt ağaçlar indirilmez).
/// Tüm alanların ilk değeri geldikten sonra yayın yapar; hiçbir alan yoksa null (merkez yok).
Stream<Map<dynamic, dynamic>?> merchantFieldsStream(String mid, List<String> keys) {
  final ctrl = StreamController<Map<dynamic, dynamic>?>();
  final values = <String, Object?>{};
  final loaded = <String>{};
  final subs = <StreamSubscription<DatabaseEvent>>[];
  void emit() {
    if (ctrl.isClosed || loaded.length < keys.length) return;
    final out = <dynamic, dynamic>{};
    values.forEach((k, v) {
      if (v != null) out[k] = v;
    });
    ctrl.add(out.isEmpty ? null : out);
  }

  ctrl.onListen = () {
    final base = FirebaseDatabase.instance.ref('merchants').child(mid);
    for (final k in keys) {
      subs.add(base.child(k).onValue.listen((e) {
        values[k] = e.snapshot.value;
        loaded.add(k);
        emit();
      }, onError: (Object e, StackTrace st) {
        if (!ctrl.isClosed) ctrl.addError(e, st);
      }));
    }
  };
  ctrl.onCancel = () async {
    for (final s in subs) {
      await s.cancel();
    }
    subs.clear();
    await ctrl.close();
  };
  return ctrl.stream;
}

/// AppMerchant.fromMap'in okuduğu alanlar.
const List<String> kMerchantHeaderKeys = [
  'name', 'ownerName', 'serviceCode', 'logoUrl', 'primaryColor', 'subscription', 'codeActive', 'codeUpdatedAt',
];

/// AppCenterSettings.fromMap'in okuduğu alanlar.
const List<String> kCenterSettingsKeys = [
  'name', 'slogan', 'ownerName', 'phone', 'email', 'address', 'logoUrl', 'primaryColor',
  'secondaryColor', 'serviceCode', 'codeActive', 'subscription', 'settings', 'branches',
];

final merchantProvider = StreamProvider<AppMerchant?>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(null);

  return merchantFieldsStream(mid, kMerchantHeaderKeys).map((data) {
    if (data == null) return null;
    final m = AppMerchant.fromMap(mid, data);
    // Yalnızca merkez sahibi (oturum uid == mid) kayıt defterine yazar.
    if (FirebaseAuth.instance.currentUser?.uid == mid) {
      unawaited(ensureCenterCodeRegistered(mid, m.serviceCode));
    }
    return m;
  });
});

// 4. Customers. Ana şube yalnızca merkeze bağlı müşterileri gösterir; ikincil şubeler kendi
// branchData/{bid}/customers kayıtlarını (ve müşteri uygulamasından bağlananları) gösterir.
//
// [allCustomersProvider] arşivlenenleri de içerir (geçmiş kayıtlardan müşteri çözümlemek için);
// listeler ve müşteri seçiciler yalnızca aktif olanları veren [customersProvider]'ı kullanır.
final allCustomersProvider = StreamProvider<List<AppCustomer>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);
  final bid = ref.watch(activeBranchIdProvider);
  // Tier: müşteri uygulamasıyla aynı kural (AppLoyaltyConfig.effectiveTier); müşteri uygulaması
  // merkez yapılandırmasını (merchants/{mid}/loyalty/config) okur.
  final loyalty = ref.watch(merchantLoyaltyConfigProvider).asData?.value;
  if (bid != null && bid.isNotEmpty) {
    return branchCustomersStream(ref).map((root) {
      final list = <AppCustomer>[];
      root.forEach((key, data) {
        try {
          list.add(AppCustomer.fromMap(key, data, currentMid: mid, loyalty: loyalty));
        } catch (_) {}
      });
      return list;
    });
  }
  return mainMembersStream(ref).map((root) {
    final list = <AppCustomer>[];
    root.forEach((key, data) {
      try {
        list.add(AppCustomer.fromMap(key, data, currentMid: mid, loyalty: loyalty));
      } catch (_) {}
    });
    return list;
  });
});

final customersProvider = Provider<AsyncValue<List<AppCustomer>>>((ref) {
  return ref.watch(allCustomersProvider).whenData((l) => [for (final c in l) if (!c.archived) c]);
});

final customerActionsProvider = Provider<CustomerActions>((ref) {
  return CustomerActions(ref.watch(dataRootProvider), actor: ref.watch(actorProvider));
});

/// Müşteri bilgisi düzenleme ve aktif listeden kaldırma / geri alma. Yalnızca
/// {dataRoot}/customerMeta/{uid} yazılır (bkz. admin_calcs.applyCustomerMeta).
class CustomerActions {
  CustomerActions(this.rootPath, {this.actor = const Actor('', '')});
  final String rootPath;
  final Actor actor;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  DatabaseReference _meta(String uid) => FirebaseDatabase.instance.ref('$rootPath/customerMeta/$uid');

  void _guard(String uid) {
    if (mid.isEmpty) throw StateError('No merchant session');
    if (uid.isEmpty) throw ArgumentError('Customer not found.');
  }

  Future<void> edit(AppCustomer c, {required String name, required String phone, required String email, required String notes}) async {
    AccessGuard.require(Perms.customersEdit);
    _guard(c.id);
    final next = {'name': name.trim(), 'phone': phone.trim(), 'email': email.trim(), 'notes': notes.trim()};
    if (next['name']!.isEmpty) throw ArgumentError('Name is required.');
    if (next['phone']!.isEmpty) throw ArgumentError('Phone is required.');

    final db = FirebaseDatabase.instance;
    Map<dynamic, dynamic>? raw;
    if (rootPath.split('/').length > 3) raw = _asMap((await db.ref('$rootPath/customers/${c.id}').get()).value);
    if (raw == null || raw['linked'] == true) raw = _asMap((await db.ref('customers/${c.id}').get()).value) ?? raw;
    if (raw == null) throw StateError('Customer not found.');

    final edits = <String, Object?>{};
    for (final f in kCustomerEditFields) {
      final was = customerFieldValue(raw, f, mid);
      if (next[f] != was) edits[f] = {'value': next[f], 'was': was};
    }
    await _meta(c.id).update({
      'edits': edits.isEmpty ? null : edits,
      'editedAt': ServerValue.timestamp,
      'editedBy': actor.name,
    });
  }

  /// Aktif listeden kaldırır. Müşterinin hesabı ve tüm geçmiş kayıtları aynen durur.
  Future<void> archive(AppCustomer c) async {
    AccessGuard.require(Perms.customersDelete);
    _guard(c.id);
    await _meta(c.id).update({
      'archived': {'at': ServerValue.timestamp, 'by': actor.name, 'byId': actor.id},
    });
  }

  Future<void> restore(String uid) async {
    AccessGuard.require(Perms.customersDelete);
    _guard(uid);
    await _meta(uid).update({'archived': null});
  }

  /// Add Customer ile yeniden eklenen müşteri aktif listeye döner.
  Future<void> reactivateOnAdd(String uid) async {
    AccessGuard.require(Perms.customersCreate);
    _guard(uid);
    await _meta(uid).update({'archived': null});
  }
}

// 5. Vehicles follow the same ownership boundary as customers.
final vehiclesProvider = StreamProvider<List<AppVehicle>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);
  final bid = ref.watch(activeBranchIdProvider);
  final isBranch = bid != null && bid.isNotEmpty;

  List<AppVehicle> build(Map<dynamic, dynamic> root, {required bool filterMain}) {
    final list = <AppVehicle>[];
    root.forEach((uid, uVal) {
      final user = _asMap(uVal);
      if (user == null) return;
      if (filterMain && !isMainBranchMember(user, mid)) return;
      final profile = _asMap(user['profile']) ?? user;
      final ownerName = profile['name']?.toString() ?? user['name']?.toString() ?? '';
      final vehiclesMap = _asMap(user['vehicles']);
      if (vehiclesMap == null) return;
      vehiclesMap.forEach((vid, vVal) {
        final v = _asMap(vVal);
        if (v == null) return;
        try { list.add(AppVehicle.fromMap(vid.toString(), v, ownerIdFallback: uid.toString(), ownerNameFallback: ownerName)); } catch (_) {}
      });
    });
    return list;
  }

  if (isBranch) {
    return branchCustomersStream(ref).map((root) => build(root, filterMain: false));
  }
  return mainMembersStream(ref).map((root) => build(root, filterMain: false));
});

// 6. Appointments (Randevular) - {dataRoot}/bookings
// Şube seçiliyken: şubenin kendi kökü (merchants/{mid}/branchData/{bid}/bookings — panelin şubede
// oluşturduğu randevular) + ana kökte branchId == bid olan randevular (müşteri uygulaması tüm
// randevuları merchants/{mid}/bookings altına branchId ile yazar). Ana şube görünümü değişmedi.
final appointmentsProvider = StreamProvider<List<AppAppointment>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);
  final root = ref.watch(dataRootProvider);
  final bid = ref.watch(activeBranchIdProvider) ?? '';

  Stream<List<AppAppointment>> read(String path, bool Function(AppAppointment a) keep) {
    return FirebaseDatabase.instance.ref(path).child('bookings').onValue.map((e) {
      final list = <AppAppointment>[];
      final data = _asMap(e.snapshot.value);
      if (data == null) return list;
      data.forEach((key, value) {
        final m = _asMap(value);
        if (m == null) return;
        try {
          final a = AppAppointment.fromMap(key.toString(), m, rootPath: path);
          if (keep(a)) list.add(a);
        } catch (_) {}
      });
      return list;
    });
  }

  final own = read(root, (_) => true);
  if (bid.isEmpty) return own;
  final fromMain = read('merchants/$mid', (a) => mainRootBookingInBranchView(a.branchId, bid));
  return _combineLists(own, fromMain);
});

/// [_combineLists]'in diğer sağlayıcı dosyalarından kullanılabilen hali (M-14).
Stream<List<T>> combineListStreams<T>(Stream<List<T>> a, Stream<List<T>> b) => _combineLists(a, b);

/// İki liste akışını birleştirir (her ikisi de en az bir kez yayınladıktan sonra). Biri hata verirse
/// (ör. kurallar) o kaynak boş sayılır; diğeri gösterilmeye devam eder.
Stream<List<T>> _combineLists<T>(Stream<List<T>> a, Stream<List<T>> b) {
  late final StreamController<List<T>> ctrl;
  StreamSubscription<List<T>>? sa;
  StreamSubscription<List<T>>? sb;
  List<T>? la;
  List<T>? lb;
  void emit() {
    if (la == null || lb == null || ctrl.isClosed) return;
    ctrl.add(<T>[...la!, ...lb!]);
  }

  ctrl = StreamController<List<T>>(
    onListen: () {
      sa = a.listen((v) {
        la = v;
        emit();
      }, onError: (Object e, StackTrace st) {
        la ??= <T>[];
        if (lb == null) {
          ctrl.addError(e, st);
        } else {
          emit();
        }
      });
      sb = b.listen((v) {
        lb = v;
        emit();
      }, onError: (Object _) {
        lb = <T>[];
        emit();
      });
    },
    onCancel: () async {
      await sa?.cancel();
      await sb?.cancel();
    },
  );
  return ctrl.stream;
}

// 6b. Appointment işlemleri (yazma) - {dataRoot}/bookings (veya randevunun kendi kökü)
final appointmentActionsProvider = Provider<AppointmentActions>((ref) {
  return AppointmentActions(ref.watch(dataRootProvider));
});

class AppointmentActions {
  AppointmentActions(this.rootPath);
  final String rootPath;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  /// Bir randevunun kendi kökü ([AppAppointment.rootPath]); yalnızca bu merkezin kökleri kabul edilir.
  String _rootOf(String? root) {
    final r = (root ?? '').trim();
    if (r.isEmpty) return rootPath;
    if (r == 'merchants/$mid' || r.startsWith('merchants/$mid/branchData/')) return r;
    throw StateError('Booking does not belong to this center');
  }

  DatabaseReference _bookings([String? root]) => FirebaseDatabase.instance.ref(_rootOf(root)).child('bookings');

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  /// Müşteri uygulamasının slot kapasitesi için okuduğu herkese açık doluluk kaydı:
  /// merchants/{mid}/busy/{bookingId} = {start, end, branch}. Müşteri randevu alırken yazar,
  /// müşteri iptal edince siler. Panel de kendi randevuları için yazar (oluştur / yeniden aç /
  /// ertele) ve iptal / silmede kaldırır; böylece panel randevuları müşteri slotlarını bloklar.
  DatabaseReference _busy(String id) => FirebaseDatabase.instance.ref('merchants/$mid/busy/$id');

  Future<void> _releaseSlot(String id) async {
    try {
      await _busy(id).remove();
    } catch (_) {
      // Doluluk kaydı en iyi çabayla temizlenir; randevu durumu zaten yazıldı.
    }
  }

  static int _n(Object? x) => x is num ? x.toInt() : (int.tryParse('${x ?? ''}') ?? 0);

  /// Doluluk kaydındaki şube: şube kökünde o şube; ana kökte randevunun branchId'si, yoksa
  /// merkez şubenin kimliği (müşteri uygulaması merkez şubeyi bu kimlikle seçer).
  Future<String> _slotBranch(String root, Object? bookingBranchId) async {
    final parts = root.split('/');
    if (parts.length >= 4 && parts[2] == 'branchData') return parts[3];
    final b = bookingBranchId?.toString() ?? '';
    if (b.isNotEmpty) return b;
    try {
      return centerBranchIdFrom((await FirebaseDatabase.instance.ref('merchants/$mid/branches').get()).value);
    } catch (_) {
      return '';
    }
  }

  Future<int> _maxPerSlot() async {
    try {
      final v = (await FirebaseDatabase.instance.ref('merchants/$mid/settings/booking/maxPerSlot').get()).value;
      final n = _n(v);
      if (v != null) return n < 1 ? 1 : n;
    } catch (_) {}
    return 3;
  }

  /// Ayarlardaki slot uzunluğu (müşteri uygulaması: 10..480 dk, varsayılan 60).
  Future<int> _slotMs() async {
    var m = 60;
    try {
      final v = (await FirebaseDatabase.instance.ref('merchants/$mid/settings/booking/slotMinutes').get()).value;
      if (v != null) m = _n(v);
    } catch (_) {}
    if (m < 10) m = 10;
    if (m > 480) m = 480;
    return m * 60000;
  }

  /// Çakışma kontrolü: müşteri uygulamasıyla aynı kural (slotUsage). Doluysa StateError.
  Future<void> _ensureCapacity(int startMs, int endMs, String branch, {String excludeId = ''}) async {
    Object? raw;
    try {
      raw = (await FirebaseDatabase.instance
              .ref('merchants/$mid/busy')
              .orderByChild('start')
              .startAt(startMs - 24 * 3600 * 1000)
              .endAt(endMs)
              .get())
          .value;
    } catch (_) {
      // İndeks/kural yoksa tüm düğümü oku (küçük, kişisel veri içermez).
      try {
        raw = (await FirebaseDatabase.instance.ref('merchants/$mid/busy').get()).value;
      } catch (_) {
        return; // okunamıyorsa eski davranış: engelleme yok
      }
    }
    final max = await _maxPerSlot();
    final slotMs = await _slotMs();
    if (peakSlotUsage(raw, startMs, endMs, branch, slotMs: slotMs, excludeId: excludeId) >= max) {
      throw StateError('This time slot is fully booked ($max per slot). Choose another time.');
    }
  }

  /// Randevunun doluluk kaydını (yoksa) yazar. [check] true ise kapasite kontrol edilir.
  Future<void> _reserveSlot(String id, String root, {bool check = false}) async {
    if ((await _busy(id).get()).exists) return;
    final b = (await _bookings(root).child(id).get()).value;
    if (b is! Map) return;
    final s = _n(b['start']);
    if (s <= 0) return;
    final dur = _n(b['durationMinutes']);
    final e = s + (dur > 0 ? dur : 60) * 60000;
    final branch = await _slotBranch(root, b['branchId']);
    if (check) await _ensureCapacity(s, e, branch, excludeId: id);
    await _busy(id).set(<String, Object?>{'start': s, 'end': e, 'branch': branch});
  }

  /// status: pending | confirmed | completed | cancelled
  Future<void> setStatus(String id, String status, {String? root}) async {
    AccessGuard.require(Perms.appointmentsEdit);
    _guard();
    final r = _rootOf(root);
    await _bookings(r).child(id).update(<String, Object?>{
      'status': status,
      'statusChangedAt': ServerValue.timestamp,
      if (status == 'completed') 'completedAt': ServerValue.timestamp,
      if (status == 'cancelled') 'cancelledAt': ServerValue.timestamp,
    });
    if (status == 'cancelled') {
      await _releaseSlot(id);
    } else if (status == 'pending' || status == 'confirmed') {
      // İptalden geri açılan randevu (uygulama veya panel) slotunu yeniden tutar. Durum zaten
      // yazıldı; slot o arada dolduysa kayıt yazılmaz (müşteri tarafı ayrıca kontrol eder).
      try {
        await _reserveSlot(id, r);
      } catch (_) {}
    }
  }

  Future<String> create({
    required AppCustomer customer,
    AppVehicle? vehicle,
    required String service,
    required DateTime start,
    int durationMinutes = 60,
    double price = 0,
    String technician = '',
    String notes = '',
    String status = 'confirmed',
  }) async {
    AccessGuard.require(Perms.appointmentsCreate);
    _guard();
    final s = start.millisecondsSinceEpoch;
    final dur = durationMinutes > 0 ? durationMinutes : 60;
    final e = s + dur * 60000;
    final branch = await _slotBranch(rootPath, null);
    // Çift rezervasyonu önle: müşteri uygulamasının gördüğü doluluğa göre kontrol.
    if (status == 'pending' || status == 'confirmed') {
      await _ensureCapacity(s, e, branch);
    }
    final node = _bookings().push();
    final id = node.key ?? '';
    final rel = rootPath.substring('merchants/$mid'.length); // '' veya /branchData/{bid}
    final relPath = rel.isEmpty ? '' : '${rel.substring(1)}/';
    await FirebaseDatabase.instance.ref('merchants/$mid').update(<String, Object?>{
      '${relPath}bookings/$id': <String, Object?>{
        'customerId': customer.id,
        'customerName': customer.name,
        'customerPhone': customer.phone,
        'vehicleId': vehicle?.id ?? '',
        'vehicleLabel': vehicle?.name ?? '',
        'plate': vehicle?.plate ?? '',
        'serviceName': service,
        'start': s,
        'durationMinutes': durationMinutes,
        'price': price,
        'technician': technician,
        'notes': notes,
        'status': status,
        'source': 'admin',
        if (branch.isNotEmpty) 'branchId': branch,
        'createdAt': ServerValue.timestamp,
      },
      // Panel randevusu da müşteri slotunu tutar (aynı atomik yazımda).
      if (status == 'pending' || status == 'confirmed')
        'busy/$id': <String, Object?>{'start': s, 'end': e, 'branch': branch},
    });
    return id;
  }

  /// Yeni saati tutar, eskisini bırakır (aynı kayıt güncellenir). Yeni saat doluysa StateError ve
  /// randevu değişmez.
  Future<void> reschedule(String id, DateTime start, {String? root}) async {
    AccessGuard.require(Perms.appointmentsEdit);
    _guard();
    final r = _rootOf(root);
    final s = start.millisecondsSinceEpoch;
    final booking = (await _bookings(r).child(id).get()).value;
    final status = booking is Map ? AppAppointment.normalizeStatus(booking['status']) : '';
    final active = status == 'pending' || status == 'confirmed';

    int dur = 60 * 60000;
    final busySnap = await _busy(id).get();
    final bv = busySnap.value;
    if (bv is Map) {
      final os = _n(bv['start']);
      final oe = _n(bv['end']);
      if (oe > os) dur = oe - os;
    } else if (booking is Map) {
      final d = _n(booking['durationMinutes']);
      if (d > 0) dur = d * 60000;
    }
    final branch = bv is Map && (bv['branch']?.toString() ?? '').isNotEmpty
        ? bv['branch'].toString()
        : await _slotBranch(r, booking is Map ? booking['branchId'] : null);
    if (active) await _ensureCapacity(s, s + dur, branch, excludeId: id);

    await _bookings(r).child(id).update(<String, Object?>{
      'start': s,
      'rescheduledAt': ServerValue.timestamp,
    });
    if (active) {
      try {
        await _busy(id).set(<String, Object?>{'start': s, 'end': s + dur, 'branch': branch});
      } catch (_) {}
    }
  }

  Future<void> delete(String id, {String? root}) async {
    AccessGuard.require(Perms.appointmentsDelete);
    _guard();
    await _bookings(_rootOf(root)).child(id).remove();
    await _releaseSlot(id);
  }
}

// 6c. Randevu rozeti — "görüldü" filigranı: {dataRoot}/settings/appointmentsSeenAt (ms)
// Şube kapsamlıdır (dataRoot). Randevu başına bayrak yazmak yerine tek bir zaman damgası tutulur:
// sayfa açıldığında yalnızca okunmamış randevu varsa TEK yazma yapılır.
final appointmentsSeenAtProvider = StreamProvider<int?>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(null);
  return FirebaseDatabase.instance
      .ref(ref.watch(dataRootProvider))
      .child('settings')
      .child('appointmentsSeenAt')
      .onValue
      .map((e) {
    final v = e.snapshot.value;
    if (v is num && v > 0) return normEpochMs(v.toInt());
    return null;
  });
});

/// Kenar çubuğundaki "Appointments" rozeti. Veri yüklenmeden 0 döner (yanıp sönen sahte sayı yok).
final unseenAppointmentsCountProvider = Provider<int>((ref) {
  final list = ref.watch(appointmentsProvider).asData?.value;
  final seen = ref.watch(appointmentsSeenAtProvider);
  if (list == null || seen is! AsyncData<int?>) return 0;
  return countUnseenAppointments(list, seen.value);
});

final appointmentSeenActionsProvider = Provider<AppointmentSeenActions>((ref) {
  return AppointmentSeenActions(ref.watch(dataRootProvider));
});

class AppointmentSeenActions {
  AppointmentSeenActions(this.rootPath);
  final String rootPath;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  /// Filigranı yalnızca İLERİ taşır (transaction): iki sekme / iki yönetici aynı anda açsa da
  /// geri gitmez, yeni gelen randevuyu yanlışlıkla "görüldü" saymaz.
  Future<void> markSeenUpTo(int ms) async {
    if (mid.isEmpty || ms <= 0) return;
    await FirebaseDatabase.instance
        .ref(rootPath)
        .child('settings')
        .child('appointmentsSeenAt')
        .runTransaction((cur) {
      final c = cur is num ? normEpochMs(cur.toInt()) : 0;
      if (c >= ms) return Transaction.abort();
      return Transaction.success(ms);
    });
  }
}

// 6d. Dashboard aylık ciro hedefi — {dataRoot}/settings/dashboard/monthlyRevenueGoal (EGP)
// Şube seçiliyken şubenin kendi hedefi okunur/yazılır (ciro da şube kapsamlıdır).
final monthlyRevenueGoalProvider = StreamProvider<double?>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(null);
  return FirebaseDatabase.instance
      .ref(ref.watch(dataRootProvider))
      .child('settings')
      .child('dashboard')
      .child('monthlyRevenueGoal')
      .onValue
      .map((e) => sanitizeRevenueGoal(e.snapshot.value));
});

final dashboardGoalActionsProvider = Provider<DashboardGoalActions>((ref) {
  return DashboardGoalActions(ref.watch(dataRootProvider));
});

class DashboardGoalActions {
  DashboardGoalActions(this.rootPath);
  final String rootPath;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  Future<double> saveMonthlyRevenueGoal(double value) async {
    AccessGuard.require(Perms.financeSensitive);
    if (mid.isEmpty) throw StateError('No merchant session');
    final v = sanitizeRevenueGoal(value);
    if (v == null) throw StateError('Enter a goal greater than zero.');
    await FirebaseDatabase.instance.ref(rootPath).child('settings').child('dashboard').update(<String, Object?>{
      'monthlyRevenueGoal': v,
      'monthlyRevenueGoalUpdatedAt': ServerValue.timestamp,
    });
    return v;
  }
}

// 7. Invoices (Faturalar) - merchants/{mid}/invoices
final invoicesProvider = StreamProvider<List<AppInvoice>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);

  return FirebaseDatabase.instance.ref(ref.watch(dataRootProvider)).child('invoices').onValue.map((e) {
    final list = <AppInvoice>[];
    final root = _asMap(e.snapshot.value);
    if (root == null) return list;

    root.forEach((key, value) {
      final data = _asMap(value);
      if (data == null) return;
      try {
        list.add(AppInvoice.fromMap(key.toString(), data));
      } catch (_) {}
    });
    return list;
  });
});

// 8. Live Jobs (İş Emirleri / Live Status) - merchants/{mid}/jobOrders
final liveJobsProvider = StreamProvider<List<AppJobOrder>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);

  return FirebaseDatabase.instance.ref(ref.watch(dataRootProvider)).child('jobOrders').onValue.map((e) {
    final list = <AppJobOrder>[];
    final root = _asMap(e.snapshot.value);
    if (root == null) return list;

    root.forEach((key, value) {
      final data = _asMap(value);
      if (data == null) return;
      try {
        list.add(AppJobOrder.fromMap(key.toString(), data));
      } catch (_) {}
    });
    return list;
  });
});

// 8b. Job Order işlemleri (yazma) - merchants/{mid}/jobOrders
final jobOrderActionsProvider = Provider<JobOrderActions>((ref) {
  return JobOrderActions(ref.watch(dataRootProvider));
});

/// Randevu geri bağlantıları (jobOrderId / invoiceId) randevunun KENDİ köküne yazılır.
/// Şube görünümünde müşteri uygulamasının ana köke yazdığı bir randevudan iş emri / fatura
/// oluşturulabilir; bağlantı şube köküne yazılsaydı orada yarım (sahte) bir randevu oluşurdu.
///   • randevu [rootPath] altında → alanlar [updates]'e göreli eklenir (tek atomik yazım)
///   • randevu ana kökte (merchants/{mid}) → dönen fonksiyon ana yazımdan sonra çağrılır
///   • randevu bulunamazsa → hiçbir şey yazılmaz (yarım kayıt oluşmaz)
Future<Future<void> Function()> addBookingLink(
  String rootPath,
  String mid,
  String bookingId,
  Map<String, Object?> fields,
  Map<String, Object?> updates,
) async {
  Future<void> noop() async {}
  if (bookingId.isEmpty || mid.isEmpty || fields.isEmpty) return noop;
  final db = FirebaseDatabase.instance;
  Future<bool> exists(String root) async {
    try {
      return (await db.ref('$root/bookings/$bookingId').get()).exists;
    } catch (_) {
      return false;
    }
  }

  if (await exists(rootPath)) {
    fields.forEach((k, v) => updates['bookings/$bookingId/$k'] = v);
    return noop;
  }
  final main = 'merchants/$mid';
  if (main != rootPath && await exists(main)) {
    return () async {
      try {
        await db.ref('$main/bookings/$bookingId').update(fields);
      } catch (_) {}
    };
  }
  return noop;
}

class JobOrderActions {
  JobOrderActions(this.rootPath);
  final String rootPath;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  DatabaseReference get _m => FirebaseDatabase.instance.ref(rootPath);
  DatabaseReference get _jobs => _m.child('jobOrders');

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  /// L-01: Toplamı sunucudaki güncel parça listesi + işçilikten transaction ile yeniden hesaplar.
  /// (Parça / işçilik yazımları istemcideki eski job.partsTotal ile toplam yazıyordu; aynı anda iki
  /// düzenleme olursa bir kalemin tutarı kaybolabiliyordu.)
  Future<void> _syncPrice(String jobId) async {
    try {
      await _jobs.child(jobId).runTransaction((cur) {
        if (cur is! Map) return Transaction.success(cur);
        final m = _deepCopy(cur) as Map<String, Object?>;
        final price = jobPriceFromMap(m);
        if (m['price'] is num && (m['price'] as num).toDouble() == price) return Transaction.abort();
        m['price'] = price;
        return Transaction.success(m);
      });
    } catch (_) {}
  }

  /// Yeni iş emri açar. Kod: JO-0001 (merchants/{mid}/counters/jobOrders transaction).
  /// bookingId verilirse randevuya jobOrderId/jobOrderCode yazılır (tek atomik update).
  Future<String> create({
    required String customerId,
    required String customerName,
    String customerPhone = '',
    String vehicleId = '',
    required String vehicleLabel,
    String plate = '',
    String bookingId = '',
    required String service,
    String complaint = '',
    String technician = '',
    bool priority = false,
    double estimateHours = 0,
    double laborCost = 0,
    int mileage = 0,
    int fuel = 50,
    String branch = '',
    String notes = '',
    List<String> tasks = const [],
    int existingMax = 0,
  }) async {
    AccessGuard.require(Perms.jobsCreate);
    _guard();

    // S-03: Formdaki "alınmış randevu" süzgeci yalnızca bu sekmede yüklü iş listesine bakar. Başka
    // bir sekme / personel aynı randevudan iş emri açtıysa ikinci bir iş emri oluşturulmaz.
    if (bookingId.isNotEmpty) {
      for (final root in <String>{rootPath, 'merchants/$mid'}) {
        try {
          final linked = await FirebaseDatabase.instance.ref('$root/bookings/$bookingId/jobOrderId').get();
          final jid = linked.value?.toString() ?? '';
          if (jid.isNotEmpty && (await _jobs.child(jid).child('code').get()).exists) {
            throw StateError('This booking already has a job order.');
          }
        } on StateError {
          rethrow;
        } catch (_) {}
      }
    }

    final result = await _m.child('counters').child('jobOrders').runTransaction((current) {
      final c = current is int ? current : (int.tryParse('$current') ?? 0);
      return Transaction.success((c > existingMax ? c : existingMax) + 1);
    });
    final n = (result.snapshot.value as num?)?.toInt() ?? (existingMax + 1);
    final code = 'JO-${n.toString().padLeft(4, '0')}';

    final node = _jobs.push();
    final id = node.key ?? '';

    final taskMap = <String, Object?>{};
    for (var i = 0; i < tasks.length; i++) {
      final k = node.child('tasks').push().key ?? 't$i';
      taskMap[k] = <String, Object?>{'title': tasks[i], 'done': false, 'order': i};
    }

    final updates = <String, Object?>{
      'jobOrders/$id': <String, Object?>{
        'code': code,
        'stage': 'received',
        'customerId': customerId,
        'ownerId': customerId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'vehicleId': vehicleId,
        'vehicleLabel': vehicleLabel,
        'plate': plate,
        'bookingId': bookingId,
        'service': service,
        'complaint': complaint,
        'technician': technician,
        'priority': priority,
        'waitingParts': false,
        'estimateHours': estimateHours,
        'laborCost': laborCost,
        'price': laborCost,
        'mileageIn': mileage,
        'fuel': fuel,
        'branch': branch,
        'notes': notes,
        'tasks': taskMap,
        'history': <String, Object?>{
          'h0': <String, Object?>{'stage': 'received', 'at': ServerValue.timestamp},
        },
        'createdAt': ServerValue.timestamp,
        'stageChangedAt': ServerValue.timestamp,
        'closedAt': 0,
        'statsRecorded': false,
        'source': 'admin',
      },
    };
    final after = await addBookingLink(rootPath, mid, bookingId, <String, Object?>{
      'jobOrderId': id,
      'jobOrderCode': code,
      'statusChangedAt': ServerValue.timestamp,
    }, updates);
    await _m.update(updates);
    await after();
    return code;
  }

  /// Aşama değiştirir + history'ye olay yazar. closing=true ise closedAt set edilir.
  Future<void> setStage(AppJobOrder job, String stage, {bool closing = false}) async {
    // Canlı durum panosu da aşama değiştirir: live.update izni de yeterlidir.
    if (!AccessGuard.can(Perms.liveUpdate)) AccessGuard.require(Perms.jobsStages);
    _guard();
    final hk = _jobs.child(job.id).child('history').push().key ??
        DateTime.now().millisecondsSinceEpoch.toString();
    await _jobs.child(job.id).update(<String, Object?>{
      'stage': stage,
      'stageChangedAt': ServerValue.timestamp,
      'closedAt': closing ? ServerValue.timestamp : 0,
      'history/$hk': <String, Object?>{'stage': stage, 'at': ServerValue.timestamp},
    });
  }

  /// TESLİMAT — tek atomik güncelleme:
  /// iş emri (aşama, kapanış, geçmiş, km, not) + araç (durum, son servis, km) + müşteri (ziyaret).
  /// Müşteri harcaması (totalSpend) burada değil, fatura tahsilatında artar.
  Future<void> deliver(AppJobOrder job, {int mileageOut = 0, String note = ''}) async {
    AccessGuard.require(Perms.jobsStages);
    _guard();
    final root = FirebaseDatabase.instance.ref();
    final base = '$rootPath/jobOrders/${job.id}';
    final hk = _jobs.child(job.id).child('history').push().key ??
        DateTime.now().millisecondsSinceEpoch.toString();

    final updates = <String, Object?>{
      '$base/stage': 'delivered',
      '$base/stageChangedAt': ServerValue.timestamp,
      '$base/closedAt': ServerValue.timestamp,
      '$base/deliveredAt': ServerValue.timestamp,
      '$base/history/$hk': <String, Object?>{'stage': 'delivered', 'at': ServerValue.timestamp},
      if (mileageOut > 0) '$base/mileageOut': mileageOut,
      if (note.trim().isNotEmpty) '$base/deliveryNote': note.trim(),
    };

    // Müşteri uygulamasından şubeye bağlanan müşterilerin verisi customers/{uid} altındadır.
    final branchLocal = rootPath.split('/').length > 3 && !await isLinkedBranchCustomer(rootPath, job.ownerId);

    // Araç (kayıt silinmişse hayalet düğüm oluşmasın diye önce varlığını kontrol et)
    if (job.ownerId.isNotEmpty && job.vehicleId.isNotEmpty) {
      final customerBase = branchLocal
          ? '$rootPath/customers/${job.ownerId}'
          : 'customers/${job.ownerId}';
      final vPath = '$customerBase/vehicles/${job.vehicleId}';
      final vs = await root.child(vPath).get();
      if (vs.exists) {
        final vMap = vs.value is Map ? Map<dynamic, dynamic>.from(vs.value as Map) : <dynamic, dynamic>{};
        final curKm = vehicleOdometer(vMap);
        updates['$vPath/status'] = 'Ready';
        updates['$vPath/lastService'] = ServerValue.timestamp;
        updates['$vPath/updatedAt'] = ServerValue.timestamp;
        if (mileageOut > curKm) {
          updates['$vPath/mileage'] = mileageOut;
          // Müşteri uygulamasının okuduğu eski alan da güncel kalsın.
          if (vMap.containsKey('km')) updates['$vPath/km'] = mileageOut;
        }
      }
    }

    // Müşteri ziyareti (bir iş emri için yalnızca bir kez)
    if (!job.statsRecorded && job.ownerId.isNotEmpty) {
      final customerBase = branchLocal
          ? '$rootPath/customers/${job.ownerId}'
          : 'customers/${job.ownerId}/merchants/$mid';
      final cs = await root.child(customerBase).get();
      if (cs.exists) {
        updates['$customerBase/visits'] = ServerValue.increment(1);
        updates['$customerBase/lastVisit'] = ServerValue.timestamp;
        updates['$base/statsRecorded'] = true;
      }
    }

    await root.update(updates);
  }

  Future<void> toggleTask(String jobId, String taskId, bool done) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    await _jobs.child(jobId).child('tasks').child(taskId).update(<String, Object?>{
      'done': done,
      'doneAt': done ? ServerValue.timestamp : null,
    });
  }

  Future<void> addTask(AppJobOrder job, String title) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    final next = job.tasks.isEmpty ? 0 : job.tasks.last.order + 1;
    await _jobs.child(job.id).child('tasks').push().set(<String, Object?>{
      'title': title,
      'done': false,
      'order': next,
    });
  }

  Future<void> removeTask(String jobId, String taskId) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    await _jobs.child(jobId).child('tasks').child(taskId).remove();
  }

  Future<void> setTechnician(String jobId, String name) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    await _jobs.child(jobId).update(<String, Object?>{'technician': name});
  }

  Future<void> setPriority(String jobId, bool v) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    await _jobs.child(jobId).update(<String, Object?>{'priority': v});
  }

  Future<void> setWaitingParts(String jobId, bool v) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    await _jobs.child(jobId).update(<String, Object?>{'waitingParts': v});
  }

  Future<void> setNotes(String jobId, String notes) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    await _jobs.child(jobId).update(<String, Object?>{'notes': notes});
  }

  /// İşçilik değişince toplam (price) yeniden hesaplanır.
  Future<void> setLabor(AppJobOrder job, double labor) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    await _jobs.child(job.id).update(<String, Object?>{
      'laborCost': labor,
      'price': labor + job.partsTotal,
    });
    await _syncPrice(job.id);
  }

  Future<void> addPart(AppJobOrder job,
      {required String name, required int qty, required double unitPrice}) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    final k = _jobs.child(job.id).child('parts').push().key ??
        DateTime.now().millisecondsSinceEpoch.toString();
    await _jobs.child(job.id).update(<String, Object?>{
      'parts/$k': <String, Object?>{
        'name': name,
        'qty': qty,
        'unitPrice': unitPrice,
        'addedAt': ServerValue.timestamp,
      },
      'price': job.laborCost + job.partsTotal + qty * unitPrice,
    });
    await _syncPrice(job.id);
  }

  /// Parça ekler ve (ürün seçildiyse) stoktan düşer — TEK atomik update:
  /// ya hepsi yazılır ya hiçbiri. Stok hareketinin anahtarı parça anahtarıyla aynıdır
  /// (parça başına tek, benzersiz hareket).
  Future<void> addPartWithStock(
    AppJobOrder job, {
    required String name,
    required int qty,
    required double unitPrice,
    AppProduct? product,
  }) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    final k = _jobs.child(job.id).child('parts').push().key ??
        DateTime.now().millisecondsSinceEpoch.toString();
    await _m.update(<String, Object?>{
      'jobOrders/${job.id}/parts/$k': <String, Object?>{
        'name': name,
        'qty': qty,
        'unitPrice': unitPrice,
        'addedAt': ServerValue.timestamp,
        if (product != null) 'productId': product.id,
      },
      'jobOrders/${job.id}/price': job.laborCost + job.partsTotal + qty * unitPrice,
      if (product != null) ...<String, Object?>{
        'inventory/${product.id}/stock': ServerValue.increment(-qty.toDouble()),
        'inventory/${product.id}/updatedAt': ServerValue.timestamp,
        'inventory/${product.id}/movements/$k': <String, Object?>{
          'type': 'out',
          'qty': -qty.toDouble(),
          'note': 'Used in job order',
          'ref': job.code,
          'at': ServerValue.timestamp,
        },
      },
    });
    await _syncPrice(job.id);
  }

  /// Parçayı siler ve stoğa iade eder. Silme önce transaction ile "sahiplenilir"
  /// (çift tıklama / eşzamanlı çağrı ikinci kez iade yapamaz); iade hareketi
  /// parça başına tek ve benzersizdir (ret_{partId}).
  Future<void> removePartWithStock(AppJobOrder job, AppJobPart part, {String productId = ''}) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    final partRef = _jobs.child(job.id).child('parts').child(part.id);
    Object? removed;
    final claim = await partRef.runTransaction((cur) {
      removed = null;
      if (cur == null) return Transaction.success(null);
      removed = _deepCopy(cur);
      return Transaction.success(null);
    });
    final snap = removed;
    if (!claim.committed || snap == null) return; // zaten silinmiş: idempotent

    var pid = part.productId.isNotEmpty ? part.productId : productId;
    if (snap is Map && snap['productId'] != null && snap['productId'].toString().isNotEmpty) {
      pid = snap['productId'].toString();
    }
    if (pid.isNotEmpty) {
      // Ürün silinmişse boş bir stok düğümü oluşturma
      final exists = (await _m.child('inventory').child(pid).child('name').get()).exists;
      if (!exists) pid = '';
    }

    final total = job.laborCost + job.partsTotal - part.total;
    try {
      await _m.update(<String, Object?>{
        'jobOrders/${job.id}/price': total < 0 ? 0 : total,
        if (pid.isNotEmpty) ...<String, Object?>{
          'inventory/$pid/stock': ServerValue.increment(part.qty.toDouble()),
          'inventory/$pid/updatedAt': ServerValue.timestamp,
          'inventory/$pid/movements/ret_${part.id}': <String, Object?>{
            'type': 'return',
            'qty': part.qty.toDouble(),
            'note': 'Returned from job order',
            'ref': job.code,
            'at': ServerValue.timestamp,
          },
        },
      });
    } catch (_) {
      // İkinci adım başarısızsa parçayı geri koy: iş emri ve stok tutarlı kalsın
      try {
        await partRef.set(snap);
      } catch (_) {}
      rethrow;
    }
    await _syncPrice(job.id);
  }

  Future<void> removePart(AppJobOrder job, AppJobPart part) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    final total = job.laborCost + job.partsTotal - part.total;
    await _jobs.child(job.id).update(<String, Object?>{
      'parts/${part.id}': null,
      'price': total < 0 ? 0 : total,
    });
    await _syncPrice(job.id);
  }

  /// Müşteriden ek hizmet onayı ister (müşteri uygulaması: Canlı Durum > Dijital Onay,
  /// 3 saatlik geri sayım). Kayıt: jobOrders/{jobId}/serviceOrders/{oid}
  Future<void> requestApproval(
    AppJobOrder job, {
    required String serviceName,
    required double basePrice,
    int discountPercent = 0,
  }) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    final disc = discountPercent < 0 ? 0 : (discountPercent > 100 ? 100 : discountPercent);
    final fin = basePrice * (100 - disc) / 100;
    final ref = _jobs.child(job.id).child('serviceOrders').push();
    await ref.set(<String, Object?>{
      'serviceName': serviceName,
      'basePrice': basePrice,
      'discountPercent': disc,
      'finalPrice': fin,
      'status': 'Pending Approval',
      'timestamp': ServerValue.timestamp,
      'requestedBy': FirebaseAuth.instance.currentUser?.uid ?? mid,
    });
  }

  /// Bekleyen (veya süresi dolan) onay isteğini siler.
  Future<void> cancelApproval(AppJobOrder job, String approvalId) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    await _jobs.child(job.id).child('serviceOrders').child(approvalId).remove();
  }

  /// Onaylanan ek hizmeti iş emrine kalem olarak ekler (tek atomik update).
  Future<void> applyApproval(AppJobOrder job, AppJobApproval a) async {
    AccessGuard.require(Perms.jobsEdit);
    _guard();
    if (!a.isApproved || a.applied) return;
    final k = _jobs.child(job.id).child('parts').push().key ??
        DateTime.now().millisecondsSinceEpoch.toString();
    await _jobs.child(job.id).update(<String, Object?>{
      'parts/$k': <String, Object?>{
        'name': a.serviceName,
        'qty': 1,
        'unitPrice': a.finalPrice,
        'addedAt': ServerValue.timestamp,
        'fromApproval': a.id,
      },
      'serviceOrders/${a.id}/applied': true,
      'price': job.laborCost + job.partsTotal + a.finalPrice,
    });
    await _syncPrice(job.id);
  }

  /// M-05: İş emrini siler ve bağlı kayıtları tutarlı bırakır (tek atomik update):
  ///  • Aktif (void olmayan) faturası varsa silinmez — önce fatura iptal edilmeli / silinmeli.
  ///  • Teslim EDİLMEMİŞ işte stoktan düşülmüş parçalar stoğa iade edilir (hareket anahtarı
  ///    ret_{partId}: removePartWithStock ile aynı, parça başına tek iade). Teslim edilmiş işin
  ///    parçaları kullanılmıştır; stok değişmez.
  ///  • Randevudaki jobOrderId / jobOrderCode bağı (randevunun kendi kökünde) temizlenir.
  Future<void> delete(String jobId) async {
    AccessGuard.require(Perms.jobsDelete);
    _guard();
    final snap = await _jobs.child(jobId).get();
    final j = _asMap(snap.value);
    if (j == null) return; // zaten silinmiş

    // 1) Aktif fatura
    final invIds = <String>{
      j['invoiceId']?.toString().trim() ?? '',
      (j['invoiceLock']?.toString().trim() ?? '').split('|').first,
    }..removeWhere((e) => e.isEmpty);
    for (final id in invIds) {
      final st = await _m.child('invoices').child(id).child('status').get();
      if (st.exists && st.value?.toString() != 'void') {
        final no = (await _m.child('invoices').child(id).child('number').get()).value?.toString() ?? id;
        throw StateError('This job order has invoice $no. Void or delete the invoice first.');
      }
    }

    final updates = <String, Object?>{'jobOrders/$jobId': null};
    final code = j['code']?.toString() ?? '';

    // 2) Stok iadesi (yalnızca teslim edilmemiş işte)
    if ((j['stage']?.toString() ?? '') != 'delivered') {
      final parts = _asMap(j['parts']) ?? const <dynamic, dynamic>{};
      final existing = <String, bool>{};
      for (final e in parts.entries) {
        final p = _asMap(e.value);
        final pid = p?['productId']?.toString() ?? '';
        if (p == null || pid.isEmpty) continue;
        final qty = (p['qty'] is num) ? (p['qty'] as num).toDouble() : (double.tryParse('${p['qty']}') ?? 0);
        if (qty <= 0) continue;
        existing[pid] ??= (await _m.child('inventory').child(pid).child('name').get()).exists;
        if (existing[pid] != true) continue; // ürün silinmiş: boş stok düğümü oluşturma
        final mk = 'inventory/$pid/movements/ret_${e.key}';
        if ((await _m.child(mk).get()).exists) continue; // zaten iade edilmiş
        updates['inventory/$pid/stock'] = ServerValue.increment(qty);
        updates['inventory/$pid/updatedAt'] = ServerValue.timestamp;
        updates[mk] = <String, Object?>{
          'type': 'return',
          'qty': qty,
          'note': 'Returned: job order deleted',
          'ref': code,
          'at': ServerValue.timestamp,
        };
      }
    }

    // 3) Randevu bağı
    final bookingId = j['bookingId']?.toString() ?? '';
    Future<void> Function()? unlinkMain;
    if (bookingId.isNotEmpty) {
      final here = await _m.child('bookings').child(bookingId).child('jobOrderId').get();
      if (here.value?.toString() == jobId) {
        updates['bookings/$bookingId/jobOrderId'] = null;
        updates['bookings/$bookingId/jobOrderCode'] = null;
      } else if (rootPath != 'merchants/$mid') {
        final mainRef = FirebaseDatabase.instance.ref('merchants/$mid/bookings/$bookingId');
        final main = await mainRef.child('jobOrderId').get();
        if (main.value?.toString() == jobId) {
          unlinkMain = () => mainRef.update(<String, Object?>{'jobOrderId': null, 'jobOrderCode': null});
        }
      }
    }

    await _m.update(updates);
    if (unlinkMain != null) {
      try {
        await unlinkMain();
      } catch (_) {}
    }
  }
}

// 9. Suppliers (Tedarikçiler) - merchants/{mid}/suppliers
final suppliersProvider = StreamProvider<List<AppSupplier>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);

  return FirebaseDatabase.instance.ref(ref.watch(dataRootProvider)).child('suppliers').onValue.map((e) {
    final list = <AppSupplier>[];
    final root = _asMap(e.snapshot.value);
    if (root == null) return list;

    root.forEach((key, value) {
      final data = _asMap(value);
      if (data == null) return;
      try {
        list.add(AppSupplier.fromMap(key.toString(), data));
      } catch (_) {}
    });
    return list;
  });
});

// 9b. Supplier işlemleri (yazma)
final supplierActionsProvider = Provider<SupplierActions>((ref) {
  return SupplierActions(ref.watch(dataRootProvider), actor: ref.watch(actorProvider));
});

/// receive() sonucu.
class ReceiveResult {
  const ReceiveResult({
    required this.number,
    required this.status,
    required this.stockedLines,
    required this.unmatched,
    required this.billed,
    this.duplicate = false,
  });
  final String number;

  /// Bu teslimat daha önce kaydedilmişti; hiçbir şey yeniden yazılmadı.
  final bool duplicate;

  /// partial | received
  final String status;
  final int stockedLines;

  /// Envanterde ürünü olmayan kalemler: Inventory → Add product içinde eklenmeyi bekler.
  final List<String> unmatched;

  /// Borca ve giderlere yazılan tutar (0 → gider kaydı oluşmaz).
  final double billed;
}

// ───────── Satın alma kilidi ─────────
// Stok + hareket + gider + sipariş TEK atomik update ile yazılır; ondan önce kaynak düğüm (sipariş
// veya ürün) transaction ile kilitlenir. Aynı işlem kimliği ikinci kez gelirse [done] yolunda kaydı
// bulunur ve hiçbir şey yazılmaz. Yarıda kalan kilit 2 dk sonra devralınır (faturadaki stok durum
// makinesiyle aynı kural): nihai update kilidi de sildiğinden duran kilit "uygulanmadı" demektir.
const int _purchaseLockMs = 120000;

bool _purchaseLocked(Map<dynamic, dynamic> m) {
  final l = m['purchaseLock'];
  if (l is! Map) return false;
  final at = l['at'] is num ? (l['at'] as num).toInt() : 0;
  return DateTime.now().millisecondsSinceEpoch - at < _purchaseLockMs;
}

class _PurchaseClaim {
  _PurchaseClaim(this.ref, this.token, this.data, {required this.duplicate});
  final DatabaseReference ref;
  final String token;

  /// Kilitlenen düğümün güncel kopyası.
  final Map<dynamic, dynamic> data;
  final bool duplicate;

  Future<void> release() async {
    try {
      await ref.child('purchaseLock').runTransaction((cur) {
        if (cur == null) return Transaction.success(null); // önbellek boş: sunucu değeriyle yeniden çalışır
        return cur is Map && cur['token'] == token ? Transaction.success(null) : Transaction.abort();
      }, applyLocally: false);
    } catch (_) {}
  }
}

Future<_PurchaseClaim> _claimPurchase(DatabaseReference ref, {required String done, required String missing}) async {
  final token = ref.push().key ?? '${DateTime.now().microsecondsSinceEpoch}';
  var busy = false, duplicate = false;
  Map<dynamic, dynamic>? data;
  await ref.runTransaction((cur) {
    busy = duplicate = false;
    data = null;
    if (cur == null) return Transaction.success(null); // önbellek boş: sunucu değeriyle yeniden çalışır
    final m = _deepCopy(cur) as Map<String, Object?>;
    data = m;
    final parts = done.split('/');
    final group = m[parts.first];
    if (group is Map && group[parts.last] != null) {
      duplicate = true;
      return Transaction.abort();
    }
    if (_purchaseLocked(m)) {
      busy = true;
      return Transaction.abort();
    }
    m['purchaseLock'] = {'token': token, 'at': DateTime.now().millisecondsSinceEpoch};
    return Transaction.success(m);
  }, applyLocally: false);
  if (data == null) throw StateError(missing);
  if (busy) throw StateError('This is already being processed. Wait a moment and check the result before trying again.');
  return _PurchaseClaim(ref, token, data!, duplicate: duplicate);
}

/// Gider kaydı + denetim satırı (stokla aynı atomik update'e eklenir).
Map<String, Object?> _purchaseExpense(DatabaseReference root, AppExpense e) => {
      'expenses/${e.id}': e.toMap(),
      'expenseLog/${root.child('expenseLog').push().key}': {
        'action': 'create',
        'expenseId': e.id,
        'title': e.title,
        'category': e.category,
        'amount': e.amount,
        'paidAmount': e.paidAmount,
        'by': e.createdByName,
        'byId': e.createdById,
        'at': ServerValue.timestamp,
      },
    };

class SupplierActions {
  SupplierActions(this.rootPath, {this.actor = const Actor('', '')});
  final String rootPath;
  final Actor actor;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  DatabaseReference get _m => FirebaseDatabase.instance.ref(rootPath);
  DatabaseReference get _root => _m.child('suppliers');

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  Future<String> create({
    required String name,
    required String category,
    String city = '',
    String address = '',
    required String contactName,
    required String phone,
    String email = '',
    List<String> products = const [],
    int paymentTerms = 30,
    int leadTimeDays = 3,
    double openingBalance = 0,
    double rating = 0,
    String notes = '',
    bool favorite = false,
  }) async {
    AccessGuard.require(Perms.suppliersCreate);
    _guard();
    final node = _root.push();
    await node.set(<String, Object?>{
      'name': name,
      'category': category,
      'city': city,
      'address': address,
      'contactName': contactName,
      'phone': phone,
      'email': email,
      'products': products,
      'paymentTerms': paymentTerms,
      'leadTimeDays': leadTimeDays,
      'openingBalance': openingBalance,
      'rating': rating,
      'notes': notes,
      'favorite': favorite,
      'active': true,
      'lastOrderAt': 0,
      'createdAt': ServerValue.timestamp,
    });
    return node.key ?? '';
  }

  /// Serbest alan güncelleme: name, category, phone, favorite, active, rating, products...
  Future<void> update(String id, Map<String, Object?> data) async {
    AccessGuard.require(Perms.suppliersEdit);
    _guard();
    await _root.child(id).update(data);
    if (data.containsKey('openingBalance')) await _syncExpensePayments(id);
  }

  /// Teslim alınıp envantere eklenmemiş kalem varken silinemez (kaynak kaybolurdu). Gider kayıtları
  /// durur; tedarikçi artık olmadığından Expenses'tan yönetilebilir hale gelirler.
  Future<void> delete(String id) async {
    AccessGuard.require(Perms.suppliersDelete);
    _guard();
    final s = await _load(id);
    if (s != null) {
      final inv = _asMap((await _m.child('inventory').get()).value) ?? const {};
      final products = [for (final e in inv.entries) if (e.value is Map) AppProduct.fromMap(e.key.toString(), e.value as Map)];
      final waiting = StockPlanner.receivedLines([s], products);
      if (waiting.isNotEmpty) {
        throw StateError('${waiting.length} received item(s) from this supplier are not in inventory yet. Add them from Inventory → Add product first.');
      }
    }
    await _m.update(<String, Object?>{
      'suppliers/$id': null,
      if (s != null)
        for (final o in s.orders)
          for (final r in o.receipts)
            if (r.expenseId.isNotEmpty) 'expenses/${r.expenseId}/supplierId': null,
    });
  }

  Future<AppSupplier?> _load(String id) async {
    final m = _asMap((await _root.child(id).get()).value);
    return m == null ? null : AppSupplier.fromMap(id, m);
  }

  /// Tedarikçi ödemelerinin teslimat giderlerine yansıyan kısmı (yalnızca değişenler). Ödeme ikinci
  /// bir gider değildir; mevcut giderin ödenen tutarını artırır.
  Map<String, Object?> _expensePaymentUpdates(AppSupplier s) {
    final paid = s.expenseAllocation;
    final last = s.payments.isEmpty ? '' : s.payments.first.method.toLowerCase(); // 'Bank transfer' → bank
    final method = expensePaymentMethods.firstWhere((k) => last.startsWith(k), orElse: () => '');
    final now = DateTime.now().millisecondsSinceEpoch;
    final out = <String, Object?>{};
    for (final o in s.orders) {
      for (final r in o.receipts) {
        final p = paid[r.id];
        if (p == null || toCents(p) == toCents(r.expensePaid)) continue;
        out['suppliers/${s.id}/orders/${o.id}/receipts/${r.id}/expensePaid'] = p;
        out['expenses/${r.expenseId}/paidAmount'] = p;
        out['expenses/${r.expenseId}/status'] = ExpenseStatus.derive(money2(r.billed), p);
        out['expenses/${r.expenseId}/paidAt'] = p > 0 ? now : 0;
        out['expenses/${r.expenseId}/method'] = p > 0 ? method : '';
        out['expenses/${r.expenseId}/updatedAt'] = now;
      }
    }
    return out;
  }

  /// Ödemeler ile giderleri eşitler; aynı anda başka bir ödeme/teslimat yazıldıysa fark kalmayana dek
  /// yeniden okur. Asıl kayıt zaten yazılmıştır: hata olursa sonraki ödeme/teslimat düzeltir.
  Future<void> _syncExpensePayments(String supplierId) async {
    try {
      for (var i = 0; i < 5; i++) {
        final s = await _load(supplierId);
        if (s == null) return;
        final u = _expensePaymentUpdates(s);
        if (u.isEmpty) return;
        await _m.update(u);
      }
    } catch (_) {}
  }

  /// Satın alma siparişi: PO-0001 (merchants/{mid}/counters/purchaseOrders).
  Future<String> placeOrder(
      String supplierId, {
        required List<AppSupplierItem> items,
        required int expectedAt,
        String notes = '',
        int existingMax = 0,
      }) async {
    AccessGuard.require(Perms.suppliersEdit);
    _guard();
    final result = await _m.child('counters').child('purchaseOrders').runTransaction((current) {
      final c = current is int ? current : (int.tryParse('$current') ?? 0);
      return Transaction.success((c > existingMax ? c : existingMax) + 1);
    });
    final n = (result.snapshot.value as num?)?.toInt() ?? (existingMax + 1);
    final number = 'PO-${n.toString().padLeft(4, '0')}';

    final total = items.fold<double>(0, (s, i) => s + i.total);
    final oid = _root.child(supplierId).child('orders').push().key ?? '';
    await _root.child(supplierId).update(<String, Object?>{
      'orders/$oid': <String, Object?>{
        'number': number,
        'status': 'placed',
        'items': [
          for (final i in items)
            <String, Object?>{
              'productId': i.productId,
              'sku': i.sku,
              'name': i.name,
              'qty': i.qty,
              'unitPrice': i.unitPrice,
              'received': 0,
            },
        ],
        'total': total,
        'notes': notes,
        'expectedAt': expectedAt,
        'createdAt': ServerValue.timestamp,
      },
      'lastOrderAt': ServerValue.timestamp,
    });
    return number;
  }

  /// status: placed | shipped | cancelled  (teslim alma için receive() kullanılır — stok ve borç birlikte güncellenir)
  /// Kısmi teslim alınmış sipariş: "placed" (yeniden aç) → partial'a döner; "cancelled" → kalan kısmı kapatır
  /// (teslim alınan miktar ve borç korunur).
  Future<void> setOrderStatus(String supplierId, String orderId, String status) async {
    AccessGuard.require(Perms.suppliersEdit);
    _guard();
    if (status == 'received' || status == 'partial') {
      throw StateError('Use receive() to receive items so stock and payables stay in sync.');
    }
    final ref = _root.child(supplierId).child('orders').child(orderId);
    String? error;
    await ref.runTransaction((cur) {
      error = 'Order not found.';
      if (cur == null) return Transaction.success(null); // önbellek boş: sunucu değeriyle yeniden çalışır
      error = null;
      final m = _deepCopy(cur) as Map<String, Object?>;
      final o = AppSupplierOrder.fromMap(orderId, m);
      if (o.status == 'received') error = 'A fully received order cannot be changed.';
      if (_purchaseLocked(m)) error = 'A delivery for ${o.number} is being recorded. Try again in a moment.';
      if (error != null) return Transaction.abort();
      m['status'] = (status == 'placed' || status == 'shipped') && o.receivedQty > 0 ? 'partial' : status;
      m['statusChangedAt'] = DateTime.now().millisecondsSinceEpoch;
      return Transaction.success(m);
    }, applyLocally: false);
    if (error != null) throw StateError(error!);
  }

  /// Teslim alma: seçilen kalemlerin miktarını PO'ya, stoğa, hareket kaydına ve tedarikçi borcuna
  /// TEK atomik güncellemeyle işler; aynı update teslimatın giderini de (po_{orderId}_{receiptId})
  /// oluşturur. Kısmi teslimat desteklenir.
  /// [receiptId]: diyalog açılırken bir kez alınan kimlik. Aynı kimlikle ikinci çağrı (çift tıklama,
  /// yeniden deneme) hiçbir şey yazmaz ve ilk sonucu döner.
  /// [qtyByItem]: kalem indeksi → bu teslimatta gelen miktar.
  /// [invoiceAmount]: tedarikçinin gerçek fatura tutarı (0 → teslim alınan malın PO değeri borca yazılır).
  Future<ReceiveResult> receive(
      String supplierId,
      String orderId, {
        required Map<int, int> qtyByItem,
        required List<AppProduct> products,
        String receiptId = '',
        String invoiceNo = '',
        double invoiceAmount = 0,
        String note = '',
      }) async {
    AccessGuard.require(Perms.suppliersEdit);
    _guard();
    final orderRef = _root.child(supplierId).child('orders').child(orderId);
    final rid = receiptId.isNotEmpty ? receiptId : newReceiptId();
    final claim = await _claimPurchase(orderRef, done: 'receipts/$rid', missing: 'Order not found.');
    if (claim.duplicate) {
      final o = AppSupplierOrder.fromMap(orderId, claim.data);
      final r = o.receipts.firstWhere((x) => x.id == rid);
      return ReceiveResult(
        number: o.number,
        status: o.status,
        stockedLines: r.lines.where((l) => l.stocked).length,
        unmatched: [for (final l in r.lines) if (!l.stocked) l.name],
        billed: r.billed,
        duplicate: true,
      );
    }
    final ReceiveResult result;
    try {
      result = await _receive(supplierId, orderId, rid, claim.data,
          qtyByItem: qtyByItem, products: products, invoiceNo: invoiceNo, invoiceAmount: invoiceAmount, note: note);
    } catch (_) {
      await claim.release();
      rethrow;
    }
    await _syncExpensePayments(supplierId);
    return result;
  }

  String newReceiptId() => _root.push().key ?? 'r${DateTime.now().microsecondsSinceEpoch}';

  Future<ReceiveResult> _receive(
    String supplierId,
    String orderId,
    String rid,
    Map<dynamic, dynamic> data, {
    required Map<int, int> qtyByItem,
    required List<AppProduct> products,
    required String invoiceNo,
    required double invoiceAmount,
    required String note,
  }) async {
    final o = AppSupplierOrder.fromMap(orderId, data);
    if (!o.isOpen) throw StateError('${o.number} is ${o.status} and cannot receive items.');

    final lines = <int, int>{};
    qtyByItem.forEach((idx, q) {
      if (q > 0) lines[idx] = q;
    });
    if (lines.isEmpty) throw StateError('Enter a received quantity for at least one item.');

    var value = 0.0;
    for (final e in lines.entries) {
      if (e.key < 0 || e.key >= o.items.length) throw StateError('Invalid order line.');
      final it = o.items[e.key];
      if (e.value > it.remaining) {
        throw StateError('${it.name}: only ${it.remaining} left to receive.');
      }
      value += e.value * it.unitPrice;
    }

    final billedDelta = invoiceAmount > 0 ? invoiceAmount : value;
    var allDone = true;
    for (var i = 0; i < o.items.length; i++) {
      final got = o.items[i].received + (lines[i] ?? 0);
      if (got < o.items[i].qty) allDone = false;
    }
    final newStatus = allDone ? 'received' : 'partial';

    final base = 'suppliers/$supplierId/orders/$orderId';
    final supplierName = (await _root.child(supplierId).child('name').get()).value?.toString() ?? '';
    final termsRaw = (await _root.child(supplierId).child('paymentTerms').get()).value;
    final terms = termsRaw is num ? termsRaw.toInt() : 0;
    final updates = <String, Object?>{};
    final receiptLines = <Map<String, Object?>>[];
    var stocked = 0;
    final unmatched = <String>[];

    final existing = <String, bool>{};
    final perProduct = <String, int>{};
    for (final e in lines.entries) {
      final it = o.items[e.key];
      updates['$base/items/${e.key}/received'] = it.received + e.value;

      var p = StockPlanner.matchProduct(it, products);
      // Liste açıkken silinmiş ürün için boş stok düğümü oluşturma; kalem eklenmeyi beklesin.
      if (p != null && !(existing[p.id] ??= (await _m.child('inventory/${p.id}/name').get()).exists)) p = null;
      // Eski kayıtta ürünü zaten olan kalemin önceki teslimatları elle stoklanmıştı (bkz. receivedLines).
      final already = it.stockedDerived && p != null ? it.received : it.stocked;
      updates['$base/items/${e.key}/stocked'] = already + (p != null ? e.value : 0);
      if (p != null) {
        perProduct[p.id] = (perProduct[p.id] ?? 0) + e.value;
        stocked++;
      } else {
        unmatched.add(it.name);
      }
      receiptLines.add(<String, Object?>{
        'index': e.key,
        'name': it.name,
        'qty': e.value,
        'stocked': p != null,
      });
    }
    final amount = money2(billedDelta);
    final expenseId = amount > 0 ? 'po_${orderId}_$rid' : '';
    // Aynı ürüne bağlı birden fazla kalem tek stok/hareket yazımında toplanır (yol çakışması olmasın).
    perProduct.forEach((pid, qty) {
      final ib = 'inventory/$pid';
      updates['$ib/stock'] = ServerValue.increment(qty);
      updates['$ib/updatedAt'] = ServerValue.timestamp;
      updates['$ib/lastRestockedAt'] = ServerValue.timestamp;
      updates['$ib/movements/$rid'] = <String, Object?>{
        'type': 'in',
        'qty': qty,
        'note': 'Received ${o.number}${invoiceNo.isEmpty ? '' : ' · Inv $invoiceNo'}',
        'ref': o.number,
        'supplierId': supplierId,
        'orderId': orderId,
        'receiptId': rid,
        if (expenseId.isNotEmpty) 'expenseId': expenseId,
        'at': ServerValue.timestamp,
      };
    });

    updates['$base/status'] = newStatus;
    updates['$base/statusChangedAt'] = ServerValue.timestamp;
    updates['$base/lastReceivedAt'] = ServerValue.timestamp;
    if (allDone) updates['$base/receivedAt'] = ServerValue.timestamp;
    updates['$base/billedAmount'] = ServerValue.increment(billedDelta);
    updates['$base/receipts/$rid'] = <String, Object?>{
      'at': ServerValue.timestamp,
      'invoiceNo': invoiceNo,
      'invoiceAmount': invoiceAmount > 0 ? invoiceAmount : 0,
      'value': value,
      'note': note,
      'lines': receiptLines,
      if (expenseId.isNotEmpty) 'expenseId': expenseId,
    };
    updates['$base/purchaseLock'] = null;

    if (expenseId.isNotEmpty) {
      final now = DateTime.now();
      final approved = AccessGuard.can(Perms.expensesApprove);
      final names = [for (final l in receiptLines) '${l['qty']} × ${l['name']}'].join(', ');
      updates.addAll(_purchaseExpense(
        _m,
        AppExpense(
          id: expenseId,
          title: 'Stock purchase · ${o.number}',
          category: ExpenseCategories.stockPurchases,
          amount: amount,
          paidAmount: 0,
          date: now.millisecondsSinceEpoch,
          payee: supplierName,
          payeeType: 'supplier',
          dueDate: DateTime(now.year, now.month, now.day + terms, 23, 59, 59).millisecondsSinceEpoch,
          reference: invoiceNo.isEmpty ? o.number : '${o.number} · Inv $invoiceNo',
          notes: note.isEmpty ? names : '$names\n$note',
          createdById: actor.id,
          createdByName: actor.name,
          createdAt: now.millisecondsSinceEpoch,
          updatedAt: now.millisecondsSinceEpoch,
          approved: approved,
          approvedByName: approved ? actor.name : '',
          source: 'purchase',
          supplierId: supplierId,
          orderId: orderId,
          receiptId: rid,
        ),
      ));
    }

    await _m.update(updates);
    return ReceiveResult(
      number: o.number,
      status: newStatus,
      stockedLines: stocked,
      unmatched: unmatched,
      billed: billedDelta,
    );
  }

  /// Siparişin kalan tüm kalemlerini teslim alır.
  Future<ReceiveResult> receiveAll(
    String supplierId,
    AppSupplierOrder o, {
    required List<AppProduct> products,
    String invoiceNo = '',
    double invoiceAmount = 0,
    String note = '',
  }) {
    final q = <int, int>{
      for (var i = 0; i < o.items.length; i++)
        if (o.items[i].remaining > 0) i: o.items[i].remaining,
    };
    return receive(supplierId, o.id,
        qtyByItem: q, products: products, invoiceNo: invoiceNo, invoiceAmount: invoiceAmount, note: note);
  }

  Future<void> recordPayment(String supplierId,
      {required double amount, String method = 'Cash', String note = ''}) async {
    AccessGuard.require(Perms.suppliersEdit);
    _guard();
    await _writePayment(supplierId, _root.child(supplierId).child('payments').push().key ?? 'p${DateTime.now().microsecondsSinceEpoch}', <String, Object?>{
      'amount': amount,
      'method': method,
      'note': note,
      'createdAt': ServerValue.timestamp,
    });
  }

  Future<void> deletePayment(String supplierId, String paymentId) async {
    AccessGuard.require(Perms.suppliersDelete);
    _guard();
    await _writePayment(supplierId, paymentId, null);
  }

  /// Ödemeyi ve teslimat giderlerinin ödenen kısmını tek update ile yazar.
  Future<void> _writePayment(String supplierId, String paymentId, Map<String, Object?>? payment) async {
    final raw = _asMap((await _root.child(supplierId).get()).value);
    if (raw == null) throw StateError('Supplier not found.');
    final payments = _asMap(raw['payments']) ?? <dynamic, dynamic>{};
    if (payment == null) {
      payments.remove(paymentId);
    } else {
      payments[paymentId] = {...payment, 'createdAt': DateTime.now().millisecondsSinceEpoch};
    }
    raw['payments'] = payments;
    await _m.update(<String, Object?>{
      ..._expensePaymentUpdates(AppSupplier.fromMap(supplierId, raw)),
      'suppliers/$supplierId/payments/$paymentId': payment,
    });
    await _syncExpensePayments(supplierId);
  }
}

// 10. Inventory (Stok / Ürünler) - merchants/{mid}/inventory
// Ürünler, açık satın alma siparişlerinden gelen "yoldaki miktar" (onOrder) ve tedarik süresiyle
// zenginleştirilir. Tedarikçi verisi değişince akış yeniden kurulmadan (flicker olmadan) tekrar yayınlanır.
final inventoryProvider = StreamProvider<List<AppProduct>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);

  final root = ref.watch(dataRootProvider);
  final ctrl = StreamController<List<AppProduct>>();
  List<AppProduct>? raw;
  var sups = const <AppSupplier>[];

  void emit() {
    if (raw == null || ctrl.isClosed) return;
    ctrl.add(StockPlanner.decorate(raw!, sups));
  }

  ref.listen<AsyncValue<List<AppSupplier>>>(suppliersProvider, (_, next) {
    final v = next.asData?.value;
    if (v != null) {
      sups = v;
      emit();
    }
  }, fireImmediately: true);

  final sub = FirebaseDatabase.instance.ref(root).child('inventory').onValue.listen((e) {
    final list = <AppProduct>[];
    final map = _asMap(e.snapshot.value);
    if (map != null) {
      map.forEach((key, value) {
        final data = _asMap(value);
        if (data == null) return;
        try {
          list.add(AppProduct.fromMap(key.toString(), data));
        } catch (_) {}
      });
    }
    raw = list;
    emit();
  }, onError: (Object err, StackTrace st) {
    if (!ctrl.isClosed) ctrl.addError(err, st);
  });

  ref.onDispose(() {
    sub.cancel();
    ctrl.close();
  });
  return ctrl.stream;
});

// 10b. Inventory işlemleri (yazma)
final inventoryActionsProvider = Provider<InventoryActions>((ref) {
  return InventoryActions(ref.watch(dataRootProvider), actor: ref.watch(actorProvider));
});

class InventoryActions {
  InventoryActions(this.rootPath, {this.actor = const Actor('', '')});
  final String rootPath;
  final Actor actor;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  DatabaseReference get _m => FirebaseDatabase.instance.ref(rootPath);
  DatabaseReference get _root => _m.child('inventory');

  /// Form açılırken bir kez alınan işlem kimliği (çift gönderim ikinci kayıt üretmez).
  String newOpId() => _root.push().key ?? 'op${DateTime.now().microsecondsSinceEpoch}';

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  /// Ürün oluşturur. Gider OLUŞTURMAZ.
  /// [from]: teslim alınmış sipariş kaleminden ekleme. [stock] kadarı siparişten düşülür, ürün
  /// siparişe bağlanır; satın alma gideri teslim alırken yazıldığından burada tekrar yazılmaz.
  Future<String> create({
    required String name,
    String sku = '',
    String barcode = '',
    String brand = '',
    required String category,
    String unit = 'pcs',
    String description = '',
    double stock = 0,
    double reorderPoint = 0,
    double maxStock = 0,
    double costPrice = 0,
    double sellPrice = 0,
    String location = '',
    String supplierId = '',
    String supplierName = '',
    List<String> compatible = const [],
    String notes = '',
    bool active = true,
    AppReceivedLine? from,
    String opId = '',
  }) async {
    AccessGuard.require(Perms.inventoryCreate);
    _guard();
    final id = opId.isNotEmpty ? opId : newOpId();
    final node = _root.child(id);
    final mv = node.child('movements').push().key ?? 'm0';

    final data = <String, Object?>{
      'name': name,
      'sku': sku,
      'barcode': barcode,
      'brand': brand,
      'category': category,
      'unit': unit,
      'description': description,
      'stock': stock,
      'reorderPoint': reorderPoint,
      'maxStock': maxStock,
      'costPrice': costPrice,
      'sellPrice': sellPrice,
      'location': location,
      'supplierId': supplierId,
      'supplierName': supplierName,
      'compatible': compatible,
      'notes': notes,
      'active': active,
      'createdAt': ServerValue.timestamp,
      'updatedAt': ServerValue.timestamp,
      'lastRestockedAt': stock > 0 ? ServerValue.timestamp : 0,
    };
    if (from != null) {
      await _import(from, qty: stock, opId: id, productId: id, sku: sku, build: (mv) => {
            'inventory/$id': <String, Object?>{...data, 'movements': <String, Object?>{id: mv}},
          });
      return id;
    }
    if (stock > 0) {
      data['movements'] = <String, Object?>{
        mv: <String, Object?>{
          'type': 'in',
          'qty': stock,
          'note': 'Opening stock',
          'ref': '',
          'at': ServerValue.timestamp,
        },
      };
    }
    await node.set(data);
    return id;
  }

  /// Teslim alınmış kalemi mevcut ürünün stoğuna ekler (gider teslim alırken yazılmıştı).
  Future<void> addReceived(AppReceivedLine from, AppProduct p, {int? qty, String opId = ''}) async {
    AccessGuard.require(Perms.inventoryEdit);
    _guard();
    if (!(await _root.child('${p.id}/name').get()).exists) throw StateError('Product not found.');
    final q = qty ?? from.qty;
    final id = opId.isNotEmpty ? opId : newOpId();
    await _import(from, qty: q.toDouble(), opId: id, productId: p.id, sku: p.sku, build: (mv) => {
          'inventory/${p.id}/stock': ServerValue.increment(q),
          'inventory/${p.id}/updatedAt': ServerValue.timestamp,
          'inventory/${p.id}/lastRestockedAt': ServerValue.timestamp,
          'inventory/${p.id}/movements/$id': mv,
        });
  }

  /// Sipariş kalemi → envanter: ürün/stok + hareket + siparişteki "envantere eklendi" miktarı tek
  /// atomik update. Sipariş kilitli okunduğu için aynı miktar iki kez eklenemez.
  Future<void> _import(
    AppReceivedLine from, {
    required double qty,
    required String opId,
    required String productId,
    required String sku,
    required Map<String, Object?> Function(Map<String, Object?> movement) build,
  }) async {
    final base = 'suppliers/${from.supplier.id}/orders/${from.order.id}';
    final claim = await _claimPurchase(_m.child(base), done: 'imports/$opId', missing: 'Order not found.');
    if (claim.duplicate) return;
    try {
      final o = AppSupplierOrder.fromMap(from.order.id, claim.data);
      if (from.index >= o.items.length) throw StateError('Invalid order line.');
      final it = o.items[from.index];
      final n = qty.round();
      if (n < 1 || n != qty) throw StateError('Enter a whole quantity of at least 1.');
      if (n > it.awaitingStock || it.productId != from.item.productId) {
        throw StateError(it.awaitingStock <= 0 || it.productId != from.item.productId
            ? '${it.name} was already added to inventory.'
            : '${it.name}: only ${it.awaitingStock} received and not yet in inventory.');
      }
      await _m.update(<String, Object?>{
        ...build(<String, Object?>{
          'type': 'in',
          'qty': n,
          'note': 'Received ${o.number}',
          'ref': o.number,
          'supplierId': from.supplier.id,
          'orderId': o.id,
          'orderItem': from.index,
          'at': ServerValue.timestamp,
        }),
        '$base/items/${from.index}/stocked': it.stocked + n,
        '$base/items/${from.index}/productId': productId,
        '$base/items/${from.index}/sku': sku,
        '$base/imports/$opId': <String, Object?>{
          'item': from.index,
          'qty': n,
          'productId': productId,
          'by': actor.name,
          'at': ServerValue.timestamp,
        },
        '$base/purchaseLock': null,
      });
    } catch (_) {
      await claim.release();
      rethrow;
    }
  }

  /// Siparişsiz satın alma (doğrudan stok girişi): stok + hareket + gider tek atomik update.
  /// Aynı [opId] ikinci kez gelirse hiçbir şey yazılmaz (false döner). Sayım, düzeltme, hasar ve
  /// iade [adjust] ile yapılır ve gider oluşturmaz.
  Future<bool> receivePurchase(
    AppProduct p, {
    required double qty,
    required double unitCost,
    required String opId,
    bool paid = false,
    String method = '',
    String note = '',
    String reference = '',
  }) async {
    AccessGuard.require(Perms.inventoryEdit);
    _guard();
    final amount = money2(qty * unitCost);
    if (qty <= 0) throw ArgumentError('Enter a quantity greater than zero.');
    if (amount <= 0) throw ArgumentError('Enter the unit purchase cost.');
    final claim = await _claimPurchase(_root.child(p.id), done: 'movements/$opId', missing: 'Product not found.');
    if (claim.duplicate) return false;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final approved = AccessGuard.can(Perms.expensesApprove);
      final expenseId = 'pur_$opId';
      final base = 'inventory/${p.id}';
      await _m.update(<String, Object?>{
        '$base/stock': ServerValue.increment(qty),
        '$base/updatedAt': ServerValue.timestamp,
        '$base/lastRestockedAt': ServerValue.timestamp,
        '$base/movements/$opId': <String, Object?>{
          'type': 'in',
          'qty': qty,
          'note': note,
          'ref': reference,
          'expenseId': expenseId,
          'at': ServerValue.timestamp,
        },
        '$base/purchaseLock': null,
        ..._purchaseExpense(
          _m,
          AppExpense(
            id: expenseId,
            title: 'Stock purchase · ${p.name}',
            category: ExpenseCategories.stockPurchases,
            amount: amount,
            paidAmount: paid ? amount : 0,
            date: now,
            method: paid ? method : '',
            payee: p.supplierName,
            payeeType: p.supplierName.isEmpty ? '' : 'supplier',
            paidAt: paid ? now : 0,
            reference: reference,
            notes: note,
            createdById: actor.id,
            createdByName: actor.name,
            createdAt: now,
            updatedAt: now,
            approved: approved,
            approvedByName: approved ? actor.name : '',
            source: 'purchase',
            productId: p.id,
          ),
        ),
      });
      return true;
    } catch (_) {
      await claim.release();
      rethrow;
    }
  }

  /// Serbest alan güncelleme (stok HARİÇ — stok için adjust kullan).
  Future<void> update(String id, Map<String, Object?> data) async {
    AccessGuard.require(Perms.inventoryEdit);
    _guard();
    await _root.child(id).update(<String, Object?>{
      ...data,
      'updatedAt': ServerValue.timestamp,
    });
  }

  /// Stok hareketi. delta işaretlidir (+ artış, - azalış).
  /// type: in | out | damaged | return | count
  /// İş emrinden parça düşmek için: adjust(product, -qty, type: 'out', reference: 'JO-0001')
  /// Gider OLUŞTURMAZ. [opId] verilirse aynı kimlikle ikinci çağrı hiçbir şey yazmaz.
  Future<void> adjust(
      AppProduct p,
      double delta, {
        required String type,
        String note = '',
        String reference = '',
        String opId = '',
      }) async {
    AccessGuard.require(Perms.inventoryEdit);
    _guard();
    if (delta == 0) return;
    final k = opId.isNotEmpty ? opId : newOpId();
    final claim = opId.isEmpty ? null : await _claimPurchase(_root.child(p.id), done: 'movements/$opId', missing: 'Product not found.');
    if (claim != null && claim.duplicate) return;
    try {
      await _root.child(p.id).update(<String, Object?>{
        if (claim != null) 'purchaseLock': null,
        'stock': ServerValue.increment(delta),
        'updatedAt': ServerValue.timestamp,
        if (delta > 0 && type == 'in') 'lastRestockedAt': ServerValue.timestamp,
        'movements/$k': <String, Object?>{
          'type': type,
          'qty': delta,
          'note': note,
          'ref': reference,
          'at': ServerValue.timestamp,
        },
      });
    } catch (_) {
      await claim?.release();
      rethrow;
    }
  }

  Future<void> delete(String id) async {
    AccessGuard.require(Perms.inventoryDelete);
    _guard();
    await _root.child(id).remove();
  }

  // ───────── Fatura stok durum makinesi ─────────
  // invoices/{id}/stockState:  ''(yok) → deducting → deducted → returning → returned
  //  • deducting / returning: yalnızca GEÇİCİ "işleniyor" durumu (pending). Stok yazılmadan önceki
  //    anı gösterir; gerçek stok + hareket + nihai durum TEK atomik update'te yazıldığı için
  //    geçici durumda takılı kalmak "stok uygulanmadı" demektir ve 2 dk sonra güvenle devralınır.
  //  • deducted: stok düşüldü (stockMoves'a satır başına ürün+miktar yazılır).
  //  • returned: TERMİNAL. Bir daha ne düşüm ne iade yapılabilir.
  // Eski faturalar: stockState yok + stockDeducted == true  →  "deducted" sayılır.
  // stockDeducted (bool) geriye dönük uyumluluk için durumla senkron tutulur.
  static const int _stockStaleMs = 120000;

  DatabaseReference _invNode(String invoiceId) =>
      FirebaseDatabase.instance.ref(rootPath).child('invoices').child(invoiceId);

  /// Durum geçişini transaction ile sahiplenir. Başarılıysa faturanın (güncel) kopyasını döner;
  /// geçiş izinli değilse (zaten yapılmış / başkası işliyor) null döner.
  Future<Map<String, Object?>?> _claimStock(String invoiceId, {required bool deduct}) async {
    Map<String, Object?>? snap;
    final r = await _invNode(invoiceId).runTransaction((cur) {
      snap = null;
      if (cur == null) return Transaction.success(null); // yerel önbellek boş: sunucu değeriyle yeniden çalışır
      final map = _deepCopy(cur) as Map<String, Object?>;
      var st = map['stockState']?.toString() ?? '';
      if (st.isEmpty && map['stockDeducted'] == true) st = 'deducted';
      final at = map['stockStateAt'] is num ? (map['stockStateAt'] as num).toInt() : 0;
      final stale = DateTime.now().millisecondsSinceEpoch - at >= _stockStaleMs;
      final allowed = deduct
          ? (st.isEmpty || (st == 'deducting' && stale))
          : (st == 'deducted' || (st == 'returning' && stale));
      if (!allowed) return Transaction.abort();
      map['stockState'] = deduct ? 'deducting' : 'returning';
      map['stockStateAt'] = DateTime.now().millisecondsSinceEpoch;
      snap = map;
      return Transaction.success(map);
    });
    return r.committed ? snap : null;
  }

  /// Atomik update başarısız olduysa geçici durumu eski haline döndürür.
  Future<void> _releaseStock(String invoiceId, String transient, String? restore) async {
    try {
      await _invNode(invoiceId).child('stockState').runTransaction((cur) {
        return cur?.toString() == transient ? Transaction.success(restore) : Transaction.abort();
      });
    } catch (_) {}
  }

  /// Fatura kalemlerinden stok düşer. İdempotent: aynı fatura için ikinci çağrı 0 döner.
  /// Düşülen kalem sayısını döner.
  Future<int> deductForInvoice(AppInvoice inv, List<AppProduct> products) async {
    _guard();
    final claimed = await _claimStock(inv.id, deduct: true);
    if (claimed == null) return 0;

    try {
      final left = <String, double>{};
      final totalOut = <String, double>{};
      final updates = <String, Object?>{};
      final base = 'invoices/${inv.id}';
      var n = 0;
      for (var i = 0; i < inv.lines.length; i++) {
        final l = inv.lines[i];
        if (l.productId.isEmpty) continue;
        AppProduct? p;
        for (final x in products) {
          if (x.id == l.productId) p = x;
        }
        if (p == null) continue;
        final startStock = p.stock;
        final avail = left.putIfAbsent(p.id, () => startStock);
        final q = math.min(l.qty, avail);
        if (q <= 0) continue;
        left[p.id] = avail - q;
        totalOut[p.id] = (totalOut[p.id] ?? 0) + q;
        updates['inventory/${p.id}/movements/out_${inv.id}_$i'] = <String, Object?>{
          'type': 'out',
          'qty': -q,
          'note': 'Invoice ${inv.number}',
          'ref': inv.number,
          'at': ServerValue.timestamp,
        };
        // İade, gerçekten düşülen miktarı geri verebilsin diye satır başına kayıt
        updates['$base/stockMoves/$i'] = <String, Object?>{'productId': p.id, 'qty': q};
        n++;
      }
      totalOut.forEach((pid, q) {
        updates['inventory/$pid/stock'] = ServerValue.increment(-q);
        updates['inventory/$pid/updatedAt'] = ServerValue.timestamp;
      });
      // Nihai durum, stokla AYNI atomik update'te yazılır
      updates['$base/stockState'] = 'deducted';
      updates['$base/stockDeducted'] = true;
      updates['$base/stockStateAt'] = DateTime.now().millisecondsSinceEpoch;
      await FirebaseDatabase.instance.ref(rootPath).update(updates);
      return n;
    } catch (_) {
      await _releaseStock(inv.id, 'deducting', null);
      rethrow;
    }
  }

  /// Void edilen faturanın stoğunu iade eder. Yalnızca "deducted" durumundan yapılır ve
  /// "returned" terminal olduğu için ikinci iade ya da sonradan yeniden düşüm mümkün değildir.
  Future<void> returnForInvoice(AppInvoice inv, List<AppProduct> products) async {
    _guard();
    final claimed = await _claimStock(inv.id, deduct: false);
    if (claimed == null) return;

    try {
      final root = FirebaseDatabase.instance.ref(rootPath);
      final base = 'invoices/${inv.id}';
      final existsCache = <String, bool>{};
      Future<bool> productExists(String pid) async => existsCache[pid] ??=
          (await root.child('inventory').child(pid).child('name').get()).exists;

      // Düşülen satırlar: stockMoves (yeni) — yoksa eski faturalar için kalem miktarları
      final rows = <String, MapEntry<String, double>>{}; // satır → (ürün, miktar)
      final moves = _paymentsMap(claimed['stockMoves']);
      if (moves.isNotEmpty) {
        moves.forEach((idx, v) {
          if (v is! Map) return;
          final pid = v['productId']?.toString() ?? '';
          final q = v['qty'] is num ? (v['qty'] as num).toDouble() : 0.0;
          if (pid.isNotEmpty && q > 0) rows[idx] = MapEntry(pid, q);
        });
      } else {
        for (var i = 0; i < inv.lines.length; i++) {
          final l = inv.lines[i];
          if (l.productId.isNotEmpty && l.qty > 0) rows['$i'] = MapEntry(l.productId, l.qty);
        }
      }

      final totalIn = <String, double>{};
      final updates = <String, Object?>{};
      for (final e in rows.entries) {
        final pid = e.value.key;
        final q = e.value.value;
        if (!await productExists(pid)) continue; // silinmiş ürün için boş düğüm oluşturma
        totalIn[pid] = (totalIn[pid] ?? 0) + q;
        updates['inventory/$pid/movements/ret_${inv.id}_${e.key}'] = <String, Object?>{
          'type': 'return',
          'qty': q,
          'note': 'Voided ${inv.number}',
          'ref': inv.number,
          'at': ServerValue.timestamp,
        };
      }
      totalIn.forEach((pid, q) {
        updates['inventory/$pid/stock'] = ServerValue.increment(q);
        updates['inventory/$pid/updatedAt'] = ServerValue.timestamp;
      });
      updates['$base/stockState'] = 'returned';
      updates['$base/stockDeducted'] = false;
      updates['$base/stockStateAt'] = DateTime.now().millisecondsSinceEpoch;
      await root.update(updates);
    } catch (_) {
      await _releaseStock(inv.id, 'returning', 'deducted');
      rethrow;
    }
  }
}

// 11. Subscription (abonelik) - merchants/{mid}/subscription
final subscriptionInfoProvider = StreamProvider<AppSubscription>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const AppSubscription());

  return FirebaseDatabase.instance
      .ref('merchants')
      .child(mid)
      .child('subscription')
      .onValue
      .map((e) => AppSubscription.fromMap(_asMap(e.snapshot.value)));
});

// 11b. Ödemeler / fatura geçmişi - merchants/{mid}/payments
final paymentsProvider = StreamProvider<List<AppPayment>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);

  return FirebaseDatabase.instance.ref('merchants').child(mid).child('payments').onValue.map((e) {
    final list = <AppPayment>[];
    final root = _asMap(e.snapshot.value);
    if (root == null) return list;
    root.forEach((key, value) {
      final data = _asMap(value);
      if (data == null) return;
      try {
        list.add(AppPayment.fromMap(key.toString(), data));
      } catch (_) {}
    });
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  });
});

// 11c. Revline ödeme bilgileri - platform/billing
final billingConfigProvider = StreamProvider<AppBillingConfig>((ref) {
  return FirebaseDatabase.instance.ref('platform').child('billing').onValue.map((e) {
    final m = _asMap(e.snapshot.value);
    return m == null ? const AppBillingConfig() : AppBillingConfig.fromMap(m);
  });
});

// 11d. Şube sayısı - merchants/{mid}/branches
final branchCountProvider = StreamProvider<int>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(0);

  return FirebaseDatabase.instance.ref('merchants').child(mid).child('branches').onValue.map((e) {
    final v = e.snapshot.value;
    if (v is Map) return v.length;
    if (v is List) return v.where((x) => x != null).length;
    return 0;
  });
});

// 11e. Abonelik işlemleri (yazma)
final subscriptionActionsProvider = Provider<SubscriptionActions>((ref) {
  return SubscriptionActions(ref.watch(currentMerchantIdProvider));
});

class SubscriptionActions {
  SubscriptionActions(this.mid);
  final String mid;

  DatabaseReference get _root => FirebaseDatabase.instance.ref();
  DatabaseReference get _m => _root.child('merchants').child(mid);

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  /// Ay ekleme (ay sonu taşmasını düzeltir: 31 Ocak + 1 ay = 28/29 Şubat)
  static DateTime addMonths(DateTime d, int n) {
    final y = d.year + (d.month - 1 + n) ~/ 12;
    final m = (d.month - 1 + n) % 12 + 1;
    final last = DateTime(y, m + 1, 0).day;
    return DateTime(y, m, d.day > last ? last : d.day, d.hour, d.minute, d.second);
  }

  /// Manuel ödeme (InstaPay / banka havalesi): referans tekilleştirilir, plan GEÇİCİ aktif olur,
  /// ödeme "verifying" olarak kaydedilir. Onay: payments/{pid}/status = "paid".
  /// amount == 0 ise (plan kredisi yetiyorsa) ödeme gerekmez, direkt aktif olur.
  Future<AppPayment> submitPayment({
    required AppSubscription current,
    required String merchantName,
    required String plan,
    required String period,
    required String method,
    required double amount,
    double credit = 0,
    String reference = '',
    String sender = '',
  }) async {
    AccessGuard.requireOwner();
    _guard();
    final now = DateTime.now();
    final nowMs = now.millisecondsSinceEpoch;
    final free = amount <= 0;
    final refKey = reference.trim().toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (!free && refKey.length < 8) {
      throw StateError('Enter the transaction reference number from your payment receipt.');
    }

    // 1) Referansı benzersiz kilitle (aynı referansla ikinci ödeme yapılamaz)
    var claimed = false;
    if (!free) {
      try {
        final res = await _root.child('platform').child('paymentRefs').child(refKey).runTransaction((cur) {
          if (cur != null) return Transaction.abort();
          return Transaction.success(<String, Object?>{'mid': mid, 'at': nowMs});
        });
        if (!res.committed) {
          throw StateError('This reference number was already used for another payment.');
        }
        claimed = true;
      } on FirebaseException {
        // Kurallar platform/paymentRefs'e izin vermiyorsa devam et (kuralları açman önerilir)
      }
    }

    // 2) Fatura numarası
    var n = 0;
    try {
      final r = await _m.child('counters').child('billing').runTransaction((c) {
        final v = c is int ? c : (int.tryParse('$c') ?? 0);
        return Transaction.success(v + 1);
      });
      n = (r.snapshot.value as num?)?.toInt() ?? 0;
    } catch (_) {}
    if (n == 0) n = (nowMs ~/ 1000) % 100000;
    final invoice = 'SUB-${n.toString().padLeft(4, '0')}';

    // 3) Dönem hesabı (aynı plan + hâlâ aktifse mevcut bitişe eklenir)
    final months = period == 'yearly' ? 12 : 1;
    final extending = current.isPaidLive && current.plan == plan && current.periodEnd > nowMs;
    final start = extending ? DateTime.fromMillisecondsSinceEpoch(current.periodEnd) : now;
    final end = addMonths(start, months);

    final pid = _m.child('payments').push().key ?? 'p$nowMs';
    final payment = <String, Object?>{
      'invoice': invoice,
      'plan': plan,
      'period': period,
      'amount': amount,
      'credit': credit,
      'method': free ? 'credit' : method,
      'reference': reference.trim(),
      'sender': sender.trim(),
      'status': free ? 'paid' : 'verifying',
      'createdAt': nowMs,
      'verifiedAt': free ? nowMs : 0,
      'periodStart': start.millisecondsSinceEpoch,
      'periodEnd': end.millisecondsSinceEpoch,
      'note': '',
    };

    final prev = (current.provisional && current.previous.isNotEmpty)
        ? Map<String, Object?>.from(current.previous)
        : <String, Object?>{
      'plan': current.plan,
      'active': current.active,
      'period': current.period,
      'trialEndsAt': current.trialEndsAt,
      'startedAt': current.startedAt,
      'renewsAt': current.renewsAt,
    };

    final updates = <String, Object?>{
      'payments/$pid': payment,
      'subscription/plan': plan,
      'subscription/active': true,
      'subscription/period': period,
      'subscription/startedAt': extending ? current.periodStart : nowMs,
      'subscription/renewsAt': end.millisecondsSinceEpoch,
      'subscription/cancelAt': 0,
      'subscription/cancelledAt': 0,
      'subscription/cancelReason': '',
      'subscription/provisional': !free,
      'subscription/provisionalPaymentId': free ? '' : pid,
      'subscription/previous': free ? null : prev,
      'subscription/updatedAt': nowMs,
    };

    try {
      await _m.update(updates);
    } catch (e) {
      if (claimed) {
        try {
          await _root.child('platform').child('paymentRefs').child(refKey).remove();
        } catch (_) {}
      }
      rethrow;
    }

    // 4) Platform ödeme kuyruğu (doğrulama için) — best effort
    if (!free) {
      try {
        await _root.child('platform').child('paymentRequests').child(pid).set(<String, Object?>{
          'mid': mid,
          'merchantName': merchantName,
          'paymentId': pid,
          'invoice': invoice,
          'plan': plan,
          'period': period,
          'amount': amount,
          'method': method,
          'reference': reference.trim(),
          'sender': sender.trim(),
          'status': 'pending',
          'createdAt': nowMs,
        });
      } catch (_) {}
      if (claimed) {
        try {
          await _root.child('platform').child('paymentRefs').child(refKey).update({'pid': pid});
        } catch (_) {}
      }
    }

    return AppPayment.fromMap(pid, payment);
  }

  /// Doğrulama sonucunu aboneliğe yansıtır:
  /// paid -> geçici durum kalkar, rejected/cancelled -> önceki plana geri döner.
  Future<void> reconcile(AppSubscription s, List<AppPayment> payments) async {
    if (mid.isEmpty || !s.provisional || s.provisionalPaymentId.isEmpty) return;
    AppPayment? p;
    for (final x in payments) {
      if (x.id == s.provisionalPaymentId) {
        p = x;
        break;
      }
    }
    if (p == null) return;
    final sub = _m.child('subscription');
    if (p.status == 'paid') {
      await sub.update(<String, Object?>{
        'provisional': false,
        'provisionalPaymentId': '',
        'previous': null,
      });
    } else if (p.status == 'rejected' || p.status == 'cancelled') {
      final prev = s.previous;
      await sub.update(<String, Object?>{
        'plan': prev['plan'] ?? 'trial',
        'active': prev['active'] ?? false,
        'period': prev['period'] ?? 'monthly',
        'trialEndsAt': prev['trialEndsAt'] ?? 0,
        'startedAt': prev['startedAt'] ?? 0,
        'renewsAt': prev['renewsAt'] ?? 0,
        'cancelAt': 0,
        'provisional': false,
        'provisionalPaymentId': '',
        'previous': null,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });
    }
  }

  /// Bekleyen ödeme talebini iptal eder (plan eski haline döner).
  Future<void> cancelPayment(AppPayment p) async {
    AccessGuard.requireOwner();
    _guard();
    if (p.status != 'verifying') return;
    await _m.child('payments').child(p.id).update(<String, Object?>{
      'status': 'cancelled',
      'note': 'Cancelled by merchant',
    });
    try {
      await _root.child('platform').child('paymentRequests').child(p.id).update({'status': 'cancelled'});
    } catch (_) {}
  }

  /// Dönem sonunda iptal (gerçek kayıt + olay günlüğü)
  Future<void> cancel(AppSubscription s, {String reason = ''}) async {
    AccessGuard.requireOwner();
    _guard();
    final now = DateTime.now().millisecondsSinceEpoch;
    await _m.child('subscription').update(<String, Object?>{
      'cancelAt': s.periodEnd > 0 ? s.periodEnd : now,
      'cancelledAt': now,
      'cancelReason': reason,
      'updatedAt': now,
    });
    await _m.child('subscriptionEvents').push().set(<String, Object?>{
      'type': 'cancel',
      'reason': reason,
      'at': now,
    });
  }

  Future<void> resume() async {
    AccessGuard.requireOwner();
    _guard();
    final now = DateTime.now().millisecondsSinceEpoch;
    await _m.child('subscription').update(<String, Object?>{
      'cancelAt': 0,
      'cancelledAt': 0,
      'cancelReason': '',
      'updatedAt': now,
    });
    await _m.child('subscriptionEvents').push().set(<String, Object?>{'type': 'resume', 'at': now});
  }
}

// 12. Branches (Şubeler) - merchants/{mid}/branches
Map<String, Map<dynamic, dynamic>> _branchEntries(dynamic raw) {
  final out = <String, Map<dynamic, dynamic>>{};
  if (raw is Map) {
    raw.forEach((k, v) {
      final m = _asMap(v);
      if (m != null) out[k.toString()] = m;
    });
  } else if (raw is List) {
    for (var i = 0; i < raw.length; i++) {
      final m = _asMap(raw[i]);
      if (m != null) out['$i'] = m;
    }
  }
  return out;
}

final branchesProvider = StreamProvider<List<AppBranch>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);

  return FirebaseDatabase.instance.ref('merchants').child(mid).child('branches').onValue.map((e) {
    final list = <AppBranch>[];
    _branchEntries(e.snapshot.value).forEach((key, data) {
      try {
        list.add(AppBranch.fromMap(key, data));
      } catch (_) {}
    });
    list.sort((a, b) {
      if (a.isDefault != b.isDefault) return a.isDefault ? -1 : 1;
      return a.createdAt.compareTo(b.createdAt);
    });
    // Hiçbiri default değilse ilkini default say
    if (list.isNotEmpty && !list.any((b) => b.isDefault)) list.first.isDefault = true;
    return list;
  });
});

/// Şubeler + merkez bilgisi tek görünümde. Merkez şubenin adres/telefon/WhatsApp/harita/saatleri
/// Settings'ten okunur (tek kaynak); iki sayfa birbirinden sapamaz. Sayfalar bunu izler.
/// (Ham akış `branchesProvider` olarak kalır; yazma işlemleri ve sayım için.)
final branchViewProvider = Provider<AsyncValue<List<AppBranch>>>((ref) {
  final raw = ref.watch(branchesProvider);
  final center = ref.watch(centerSettingsProvider).asData?.value;
  return raw.whenData((list) => _withCenter(list, center));
});

List<AppBranch> _withCenter(List<AppBranch> list, AppCenterSettings? c) {
  if (c == null || list.isEmpty) return list;
  // `isCenter` işaretli şube yoksa (eski kayıtlar) ana/ilk şube merkez sayılır.
  AppBranch? flagged;
  for (final b in list) {
    if (b.isCenter) {
      flagged = b;
      break;
    }
  }
  final centerId = (flagged ?? list.firstWhere((b) => b.isDefault, orElse: () => list.first)).id;
  return [for (final b in list) b.id == centerId ? b.withCenter(c) : b];
}

class BranchInput {
  const BranchInput({
    required this.name,
    required this.managerName,
    this.managerPhone = '',
    required this.address,
    this.area = '',
    required this.city,
    this.mapsUrl = '',
    required this.phone,
    this.whatsapp = '',
    this.email = '',
    this.notes = '',
    this.bays = 1,
    this.technicians = 0,
    this.services = const [],
    this.amenities = const [],
    this.hours = const {},
    this.makeDefault = false,
  });

  final String name, managerName, managerPhone, address, area, city, mapsUrl, phone, whatsapp, email, notes;
  final int bays, technicians;
  final List<String> services, amenities;
  final Map<String, AppBranchHours> hours;
  final bool makeDefault;

  /// Merkez bilgilerinden ana şube girdisi (Settings -> Branches'ta tek dokunuşla kurulum).
  /// Hiçbir şey yeniden yazılmaz: ad, yönetici, adres, telefon, WhatsApp, harita, saatler Settings'ten alınır.
  factory BranchInput.fromCenter(AppCenterSettings s) => BranchInput(
    name: s.name.trim().isEmpty ? 'Main branch' : s.name.trim(),
    managerName: s.ownerName.trim(),
    address: s.address.trim(),
    city: '',
    phone: s.phone.trim(),
    whatsapp: s.whatsapp.trim(),
    mapsUrl: s.mapsUrl.trim(),
    hours: {for (final k in kBranchDays) k: AppBranchHours.fromDay(s.hours[k] ?? AppDayHours.defaultFor(k))},
    makeDefault: true,
  );

  Map<String, Object?> toMap() => <String, Object?>{
    'name': name,
    'managerName': managerName,
    'managerPhone': managerPhone,
    'address': address,
    'area': area,
    'city': city,
    'mapsUrl': mapsUrl,
    'phone': phone,
    'whatsapp': whatsapp,
    'email': email,
    'notes': notes,
    'bays': bays,
    'technicians': technicians,
    'services': services,
    'amenities': amenities,
    'hours': {for (final e in hours.entries) e.key: e.value.toMap()},
  };
}

final branchActionsProvider = Provider<BranchActions>((ref) {
  return BranchActions(ref.watch(currentMerchantIdProvider));
});

class BranchActions {
  BranchActions(this.mid);
  final String mid;

  DatabaseReference get _root => FirebaseDatabase.instance.ref();
  DatabaseReference get _branches => _root.child('merchants').child(mid).child('branches');

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

  static String _prefix(String name) {
    final letters = name.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
    if (letters.length >= 3) return letters.substring(0, letters.length > 5 ? 5 : letters.length);
    return (letters + 'BRX').substring(0, 3);
  }

  /// Benzersiz şube kodu üretir (ör. SMOUH-7K2P) ve platform/branchCodes altında rezerve eder.
  Future<String> _claimCode(String name, String bid, Set<String> taken) async {
    final r = math.Random.secure();
    for (var i = 0; i < 12; i++) {
      final suffix = List.generate(4, (_) => _alphabet[r.nextInt(_alphabet.length)]).join();
      final code = '${_prefix(name)}-$suffix';
      if (taken.contains(code)) continue;
      try {
        final res = await _root.child('platform').child('branchCodes').child(code).runTransaction((cur) {
          if (cur != null) return Transaction.abort();
          return Transaction.success(<String, Object?>{'mid': mid, 'bid': bid});
        });
        if (res.committed) return code;
      } on FirebaseException {
        return code; // Kurallar izin vermiyorsa yerel benzersizlik yeterli
      }
    }
    throw StateError('Could not generate a unique branch code. Please try again.');
  }

  /// Kod kaydını yalnızca BU şubeye aitse siler. (Önceden koşulsuz siliniyordu: merkez kodunu
  /// taşıyan bir şube kaydı silindiğinde merkezin {mid, center:true} kaydı da silinirdi.)
  Future<void> _release(String code, String bid) async {
    if (code.isEmpty || !CodeRegistry.validKey(code)) return;
    try {
      await _root.child('platform').child('branchCodes').child(code).runTransaction((cur) {
        if (cur is Map && cur['mid']?.toString() == mid && cur['bid']?.toString() == bid && cur['center'] != true) {
          return Transaction.success(null);
        }
        return Transaction.abort();
      });
    } catch (_) {}
  }

  /// Merkezin servis kodu (placeholder '------' ise boş döner).
  Future<String> _centerCode() async {
    final s = await _root.child('merchants').child(mid).child('serviceCode').get();
    final v = s.value?.toString().trim() ?? '';
    return v.replaceAll('-', '').isEmpty ? '' : v;
  }

  /// Yeni şube. Plan limiti (null = sınırsız) ve ad tekrarı burada da kontrol edilir. Kodu döner.
  /// İLK şube her zaman merkezdir: merkezin servis kodunu kullanır, yeni kod üretilmez.
  Future<String> create(BranchInput input, {required int? limit}) async {
    AccessGuard.require(Perms.branchesCreate);
    _guard();
    final snap = await _branches.get();
    final existing = _branchEntries(snap.value);
    if (limit != null && existing.length >= limit) {
      throw StateError('Your plan allows $limit branch${limit == 1 ? '' : 'es'}. Upgrade to add more.');
    }
    final lower = input.name.trim().toLowerCase();
    if (existing.values.any((m) => (m['name']?.toString() ?? '').trim().toLowerCase() == lower)) {
      throw StateError('A branch named "${input.name.trim()}" already exists.');
    }

    final node = _branches.push();
    final bid = node.key ?? '';
    final isCenter = existing.isEmpty;
    final centerCode = isCenter ? await _centerCode() : '';
    final claimed = centerCode.isEmpty; // true -> platform/branchCodes altında yeni kod rezerve edildi
    final taken = existing.values.map((m) => m['code']?.toString() ?? '').toSet();
    final code = claimed ? await _claimCode(input.name, bid, taken) : centerCode;

    final makeDefault = isCenter || input.makeDefault;
    final updates = <String, Object?>{
      bid: <String, Object?>{
        ...input.toMap(),
        'code': code,
        'isCenter': isCenter,
        'active': true,
        'isDefault': makeDefault,
        'createdAt': ServerValue.timestamp,
        'updatedAt': ServerValue.timestamp,
      },
    };
    if (makeDefault) {
      for (final k in existing.keys) {
        updates['$k/isDefault'] = false;
      }
    }
    try {
      await _branches.update(updates);
    } catch (e) {
      if (claimed) await _release(code, bid);
      rethrow;
    }
    return code;
  }

  /// [center] true ise adres/telefon/WhatsApp/harita/saatler yazılmaz: bunların tek sahibi Settings'tir
  /// (SettingsActions.saveProfile / saveHours merkez şubeye aynı güncellemede kopyalar).
  Future<void> update(String id, BranchInput input, {bool center = false}) async {
    AccessGuard.require(Perms.branchesEdit);
    _guard();
    final data = <String, Object?>{...input.toMap()};
    if (center) {
      for (final k in const ['address', 'phone', 'whatsapp', 'mapsUrl', 'hours']) {
        data.remove(k);
      }
    }
    await _branches.child(id).update(<String, Object?>{
      ...data,
      'updatedAt': ServerValue.timestamp,
    });
  }

  Future<void> setDefault(String id, List<String> allIds) async {
    AccessGuard.require(Perms.branchesManage);
    _guard();
    final updates = <String, Object?>{
      for (final k in allIds) '$k/isDefault': k == id,
    };
    await _branches.update(updates);
  }

  Future<void> setActive(String id, bool active) async {
    AccessGuard.require(Perms.branchesManage);
    _guard();
    await _branches.child(id).update(<String, Object?>{
      'active': active,
      'updatedAt': ServerValue.timestamp,
    });
  }

  Future<String> regenerateCode(AppBranch b, Iterable<String> takenCodes) async {
    AccessGuard.require(Perms.branchesManage);
    _guard();
    if (b.isCenter) throw StateError('The main branch uses your center service code, which is permanent.');
    final code = await _claimCode(b.name, b.id, takenCodes.toSet());
    await _branches.child(b.id).update(<String, Object?>{
      'code': code,
      'codeUpdatedAt': ServerValue.timestamp,
      'updatedAt': ServerValue.timestamp,
    });
    await _release(b.code, b.id);
    return code;
  }

  /// Silinen şube default ise en eski diğer şube otomatik default olur.
  Future<void> delete(AppBranch b, List<AppBranch> all) async {
    AccessGuard.require(Perms.branchesManage);
    _guard();
    if (b.isCenter) throw StateError('This is your main branch (your center) and can’t be deleted.');
    final others = all.where((x) => x.id != b.id).toList()
      ..sort((a, c) => a.createdAt.compareTo(c.createdAt));
    // L-02: şubenin verisi (merchants/{mid}/branchData/{bid}) SİLİNMEZ; şube kaydı arşive
    // taşınır, böylece veri sahipsiz kalmaz ve gerekirse geri getirilebilir.
    final archived = await _branches.child(b.id).get();
    final base = FirebaseDatabase.instance.ref('merchants/$mid');
    final updates = <String, Object?>{
      'branches/${b.id}': null,
      'archivedBranches/${b.id}': <String, Object?>{
        if (archived.value is Map) ...Map<String, Object?>.from((archived.value as Map).map((k, v) => MapEntry(k.toString(), v))),
        'archivedAt': ServerValue.timestamp,
        'dataPath': 'merchants/$mid/branchData/${b.id}',
      },
    };
    if (b.isDefault && others.isNotEmpty) updates['branches/${others.first.id}/isDefault'] = true;
    await base.update(updates);
    await _release(b.code, b.id);
  }
}

// 12. Fatura ayarları - merchants/{mid}/invoiceSettings
final invoiceSettingsProvider = StreamProvider<AppInvoiceSettings>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const AppInvoiceSettings());

  return FirebaseDatabase.instance.ref(ref.watch(dataRootProvider)).child('invoiceSettings').onValue.map((e) {
    final m = _asMap(e.snapshot.value);
    return m == null ? const AppInvoiceSettings() : AppInvoiceSettings.fromMap(m);
  });
});

// 12b. Fatura işlemleri (yazma)
final invoiceActionsProvider = Provider<InvoiceActions>((ref) {
  return InvoiceActions(ref.watch(dataRootProvider));
});

class InvoiceCreated {
  const InvoiceCreated(this.id, this.number);
  final String id;
  final String number;
}

/// Transaction içinde RTDB verisini güvenle değiştirebilmek için derin kopya.
Object? _deepCopy(Object? v) {
  if (v is Map) {
    return <String, Object?>{for (final e in v.entries) e.key.toString(): _deepCopy(e.value)};
  }
  if (v is List) return <Object?>[for (final e in v) _deepCopy(e)];
  return v;
}

/// Bir faturanın payments düğümünü {id: {...}} haritası olarak döner.
Map<String, Object?> _paymentsMap(Object? raw) {
  if (raw is Map) return <String, Object?>{for (final e in raw.entries) e.key.toString(): _deepCopy(e.value)};
  if (raw is List) {
    final m = <String, Object?>{};
    for (var i = 0; i < raw.length; i++) {
      if (raw[i] != null) m['$i'] = _deepCopy(raw[i]);
    }
    return m;
  }
  return <String, Object?>{};
}

class InvoiceActions {
  InvoiceActions(this.rootPath);
  final String rootPath;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  DatabaseReference get _m => FirebaseDatabase.instance.ref(rootPath);
  DatabaseReference get _inv => _m.child('invoices');

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  int _now() => DateTime.now().millisecondsSinceEpoch;

  /// İş emri ile bağ: jobOrders/{id}/invoiceId (randevu bağı için [_bookingLink]).
  Map<String, Object?> _links(String jobId, String invId, String number, {bool clear = false}) {
    final u = <String, Object?>{};
    if (jobId.isNotEmpty) {
      u['jobOrders/$jobId/invoiceId'] = clear ? null : invId;
      u['jobOrders/$jobId/invoiceNumber'] = clear ? null : number;
      // Sunucu tarafı "iş emri başına tek fatura" kilidi (bkz. _lockJob)
      if (clear) u['jobOrders/$jobId/invoiceLock'] = null;
    }
    return u;
  }

  /// Randevu ile bağ: bookings/{id}/invoiceId — randevunun kendi kökünde (bkz. addBookingLink).
  Future<Future<void> Function()> _bookingLink(
    String bookingId,
    String invId,
    String number,
    Map<String, Object?> updates, {
    bool clear = false,
  }) =>
      addBookingLink(rootPath, mid, bookingId, <String, Object?>{
        'invoiceId': clear ? null : invId,
        'invoiceNumber': clear ? null : number,
      }, updates);

  /// İş emri başına tek aktif fatura — atomik kilit.
  /// jobOrders/{jobId}/invoiceLock = "{invoiceId}|{ms}" değeri transaction ile alınır;
  /// iki kullanıcı aynı anda oluşturursa yalnızca biri kilidi alır, diğeri StateError alır.
  /// Yarım kalmış (fatura yazılmamış, 45 sn'den eski) kilitler devralınır; void/silinen
  /// faturaların kilidi _links(clear: true) ile zaten temizlenir.
  Future<String> _lockJob(String jobId, String invId) async {
    final lockRef = _m.child('jobOrders').child(jobId).child('invoiceLock');
    final linkRef = _m.child('jobOrders').child(jobId).child('invoiceId');

    Future<String?> liveInvoiceNumber(String id) async {
      if (id.isEmpty) return null;
      final st = await _inv.child(id).child('status').get();
      if (!st.exists || st.value?.toString() == 'void') return null;
      final no = await _inv.child(id).child('number').get();
      return no.value?.toString() ?? id;
    }

    // Eski sürümle oluşmuş bağ (kilit yok, invoiceId var)
    final linked = (await linkRef.get()).value?.toString().trim() ?? '';
    final linkedNo = await liveInvoiceNumber(linked);
    if (linkedNo != null) {
      throw StateError('This job order already has invoice $linkedNo.');
    }

    for (var attempt = 0; attempt < 3; attempt++) {
      final mine = '$invId|${_now()}';
      String? other;
      final r = await lockRef.runTransaction((cur) {
        other = null;
        final c = cur?.toString().trim() ?? '';
        if (c.isEmpty) return Transaction.success(mine);
        other = c;
        return Transaction.abort();
      });
      if (r.committed) return mine;

      final held = other;
      if (held == null) continue; // yarış: tekrar dene
      final parts = held.split('|');
      final heldId = parts.first;
      final heldAt = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;

      final no = await liveInvoiceNumber(heldId);
      if (no != null) throw StateError('This job order already has invoice $no.');
      if (_now() - heldAt < 45000) {
        throw StateError('An invoice is already being created for this job order. Please try again in a moment.');
      }
      // Eski/yetim kilit: yalnızca hâlâ aynı değerse devral
      final take = await lockRef.runTransaction((cur) {
        return cur?.toString().trim() == held ? Transaction.success(mine) : Transaction.abort();
      });
      if (take.committed) return mine;
    }
    throw StateError('Could not reserve this job order for invoicing. Please try again.');
  }

  Future<void> _unlockJob(String jobId, String lock) async {
    try {
      await _m.child('jobOrders').child(jobId).child('invoiceLock').runTransaction((cur) {
        return cur?.toString() == lock ? Transaction.success(null) : Transaction.abort();
      });
    } catch (_) {}
  }

  /// Yeni fatura. forcedNumber boşsa sayaçtan (counters/invoices) numara verilir.
  /// jobOrderId doluysa iş emri başına tek aktif fatura sunucu tarafında güvence altındadır.
  Future<InvoiceCreated> create(
      Map<String, Object?> data, {
        String prefix = 'INV',
        String forcedNumber = '',
        int existingMax = 0,
      }) async {
    AccessGuard.require(Perms.invoicesCreate);
    _guard();
    final node = _inv.push();
    final id = node.key ?? 'i${_now()}';
    final jobId = data['jobOrderId']?.toString() ?? '';

    // 1) Önce kilit (numara sayacı boşuna ilerlemesin)
    String lock = '';
    if (jobId.isNotEmpty) lock = await _lockJob(jobId, id);

    try {
      var number = forcedNumber.trim();
      if (number.isEmpty) {
        var n = 0;
        try {
          final r = await _m.child('counters').child('invoices').runTransaction((cur) {
            final c = cur is int ? cur : (int.tryParse('$cur') ?? 0);
            return Transaction.success((c > existingMax ? c : existingMax) + 1);
          });
          n = (r.snapshot.value as num?)?.toInt() ?? 0;
        } catch (_) {}
        if (n == 0) n = existingMax + 1;
        number = '$prefix-${n.toString().padLeft(4, '0')}';
      }

      final now = _now();
      final payload = <String, Object?>{
        ...data,
        'number': number,
        'createdAt': now,
        'updatedAt': now,
        // M-06: müşteri harcaması (totalSpend) bu faturada 0'dan itibaren sadakat senkronuyla izlenir.
        'spendTracked': true,
      };
      final updates = <String, Object?>{
        'invoices/$id': payload,
        ..._links(jobId, id, number),
        if (jobId.isNotEmpty) 'jobOrders/$jobId/invoiceLock': lock,
      };
      final after = await _bookingLink(data['bookingId']?.toString() ?? '', id, number, updates);
      await _m.update(updates);
      await after();
      return InvoiceCreated(id, number);
    } catch (_) {
      if (jobId.isNotEmpty) await _unlockJob(jobId, lock);
      rethrow;
    }
  }

  Future<void> update(String id, Map<String, Object?> data) async {
    AccessGuard.require(Perms.invoicesEdit);
    _guard();
    await _inv.child(id).update(<String, Object?>{...data, 'updatedAt': _now()});
  }

  /// Taslak -> gönderildi / ödeme bekliyor
  Future<void> issue(AppInvoice inv) async {
    AccessGuard.require(Perms.invoicesEdit);
    _guard();
    await _inv.child(inv.id).update(<String, Object?>{
      'status': 'pending',
      'sentAt': _now(),
      'updatedAt': _now(),
    });
  }

  /// Ödeme ekler. Tutar, kalan bakiye ve fatura durumu TEK transaction içinde,
  /// sunucudaki güncel fatura üzerinden kontrol edilir (eşzamanlı ödemeler birbirini ezmez).
  Future<void> addPayment(
      AppInvoice inv, {
        required double amount,
        required String method,
        int at = 0,
        String note = '',
        String reference = '',
      }) async {
    AccessGuard.require(Perms.invoicesPayment);
    _guard();
    if (amount <= 0) throw StateError('Enter an amount greater than zero.');
    final ref = _inv.child(inv.id);
    final key = ref.child('payments').push().key ?? 'p${_now()}';
    final when = at > 0 ? at : _now();

    String? error;
    var duplicate = false;
    final res = await ref.runTransaction((cur) {
      error = null;
      duplicate = false;
      if (cur == null) return Transaction.success(null); // yerel önbellek boş: sunucu değeriyle yeniden çalışır
      final map = _deepCopy(cur) as Map<String, Object?>;
      final live = AppInvoice.fromMap(inv.id, map);
      if (live.status == 'void') {
        error = 'This invoice is void.';
        return Transaction.abort();
      }
      final pays = _paymentsMap(map['payments']);
      if (pays.containsKey(key)) {
        duplicate = true; // aynı işlem zaten uygulanmış
        return Transaction.abort();
      }
      if (amount > live.balance + 0.005) {
        error = 'The amount is higher than the balance due.';
        return Transaction.abort();
      }
      pays[key] = <String, Object?>{
        'amount': amount,
        'method': method,
        'at': when,
        'note': note,
        'reference': reference,
      };
      final paidAfter = live.amountPaid + amount;
      final full = paidAfter >= live.total - 0.005;
      map['payments'] = pays;
      map['status'] = full ? 'paid' : (live.status == 'draft' ? 'pending' : live.status);
      if (full) map['paidAt'] = when;
      map['updatedAt'] = _now();
      return Transaction.success(map);
    });

    if (!res.committed) {
      if (duplicate) return;
      throw StateError(error ?? 'The payment could not be saved. Please try again.');
    }
    if (res.snapshot.value == null) throw StateError('Invoice not found.');
  }

  /// Ödemeyi siler. Gerçekten silindiyse true; ödeme zaten yoksa (çift tıklama, başka oturum) false döner —
  /// çağıran taraf müşteri harcamasını yalnızca true durumunda geri almalıdır.
  Future<bool> removePayment(AppInvoice inv, AppInvoicePayment p) async {
    AccessGuard.require(Perms.invoicesPayment);
    _guard();
    final ref = _inv.child(inv.id);
    var missing = false;
    final res = await ref.runTransaction((cur) {
      missing = false;
      if (cur == null) return Transaction.success(null);
      final map = _deepCopy(cur) as Map<String, Object?>;
      final live = AppInvoice.fromMap(inv.id, map);
      final pays = _paymentsMap(map['payments']);
      if (!pays.containsKey(p.id)) {
        missing = true; // zaten silinmiş
        return Transaction.abort();
      }
      AppInvoicePayment? removed;
      for (final x in live.payments) {
        if (x.id == p.id) removed = x;
      }
      final remaining = live.amountPaid - (removed?.amount ?? p.amount);
      final reopen = live.status == 'paid' && remaining < live.total - 0.005;
      pays.remove(p.id);
      if (pays.isEmpty) {
        map.remove('payments');
      } else {
        map['payments'] = pays;
      }
      if (reopen) {
        map['status'] = 'pending';
        map['paidAt'] = 0;
      }
      map['updatedAt'] = _now();
      return Transaction.success(map);
    });
    if (!res.committed && !missing) {
      throw StateError('The payment could not be removed. Please try again.');
    }
    return res.committed && res.snapshot.value != null;
  }

  /// Faturayı iptal eder. Durum transaction ile sahiplenilir: fatura zaten void ise (çift tıklama,
  /// başka oturum) hiçbir şey yazılmaz ve false döner — çağıran taraf stok/harcama iadesini
  /// yalnızca true durumunda yapmalıdır.
  Future<bool> voidInvoice(AppInvoice inv, String reason) async {
    AccessGuard.require(Perms.invoicesDelete);
    _guard();
    final claim = await _inv.child(inv.id).child('status').runTransaction((cur) {
      // Not: cur == null (önbellek boş ya da eski faturada status alanı yok) için de 'void' önerilir;
      // sunucudaki değer farklıysa transaction güncel değerle yeniden çalışır.
      if (cur?.toString() == 'void') return Transaction.abort();
      return Transaction.success('void');
    });
    if (!claim.committed) return false;
    final updates = <String, Object?>{
      'invoices/${inv.id}/status': 'void',
      'invoices/${inv.id}/voidedAt': _now(),
      'invoices/${inv.id}/voidReason': reason,
      'invoices/${inv.id}/updatedAt': _now(),
      ..._links(inv.jobOrderId, inv.id, inv.number, clear: true),
    };
    final after = await _bookingLink(inv.bookingId, inv.id, inv.number, updates, clear: true);
    await _m.update(updates);
    await after();
    return true;
  }

  Future<void> delete(AppInvoice inv) async {
    AccessGuard.require(Perms.invoicesDelete);
    _guard();
    final updates = <String, Object?>{
      'invoices/${inv.id}': null,
      ..._links(inv.jobOrderId, inv.id, inv.number, clear: true),
    };
    final after = await _bookingLink(inv.bookingId, inv.id, inv.number, updates, clear: true);
    await _m.update(updates);
    await after();
  }

  Future<void> saveSettings(Map<String, Object?> data) async {
    AccessGuard.require(Perms.settingsEdit);
    _guard();
    await _m.child('invoiceSettings').update(data);
  }
}

// 10. Loyalty - program ayarları: merchants/{mid}/loyalty/config
/// Merkez düzeyindeki sadakat yapılandırması (merchants/{mid}/loyalty/config) — müşteri uygulamasının
/// tier eşikleri için okuduğu tek kaynak. Panelde gösterilen tier bununla hesaplanır.
final merchantLoyaltyConfigProvider = StreamProvider<AppLoyaltyConfig>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const AppLoyaltyConfig());
  return FirebaseDatabase.instance
      .ref('merchants/$mid/loyalty/config')
      .onValue
      .map((e) => AppLoyaltyConfig.fromMap(_asMap(e.snapshot.value)));
});

final loyaltyConfigProvider = StreamProvider<AppLoyaltyConfig>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const AppLoyaltyConfig());
  return FirebaseDatabase.instance
      .ref(ref.watch(dataRootProvider))
      .child('loyalty')
      .child('config')
      .onValue
      .map((e) => AppLoyaltyConfig.fromMap(_asMap(e.snapshot.value)));
});

// 10b. Loyalty - hızlı ödül kuralları: merchants/{mid}/loyalty/rules
final loyaltyRulesLiveProvider = StreamProvider<List<AppLoyaltyRule>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);
  return FirebaseDatabase.instance
      .ref(ref.watch(dataRootProvider))
      .child('loyalty')
      .child('rules')
      .onValue
      .map((e) {
    final list = <AppLoyaltyRule>[];
    final root = _asMap(e.snapshot.value);
    if (root == null) return list;
    root.forEach((key, value) {
      final data = _asMap(value);
      if (data == null) return;
      try {
        list.add(AppLoyaltyRule.fromMap(key.toString(), data));
      } catch (_) {}
    });
    list.sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));
    return list;
  });
});

// 10c. Loyalty - ödül kataloğu: merchants/{mid}/rewards
final loyaltyRewardsProvider = StreamProvider<List<AppLoyaltyReward>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);
  return FirebaseDatabase.instance.ref(ref.watch(dataRootProvider)).child('rewards').onValue.map((e) {
    final list = <AppLoyaltyReward>[];
    final root = _asMap(e.snapshot.value);
    if (root == null) return list;
    root.forEach((key, value) {
      final data = _asMap(value);
      if (data == null) return;
      try {
        list.add(AppLoyaltyReward.fromMap(key.toString(), data));
      } catch (_) {}
    });
    list.sort((a, b) => a.cost.compareTo(b.cost));
    return list;
  });
});

// 10d. Loyalty - puan hareketleri (son 300): merchants/{mid}/loyaltyLog
final loyaltyLogProvider = StreamProvider<List<AppLoyaltyLog>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);
  return FirebaseDatabase.instance
      .ref(ref.watch(dataRootProvider))
      .child('loyaltyLog')
      .limitToLast(300)
      .onValue
      .map((e) {
    final list = <AppLoyaltyLog>[];
    final root = _asMap(e.snapshot.value);
    if (root == null) return list;
    root.forEach((key, value) {
      final data = _asMap(value);
      if (data == null) return;
      try {
        list.add(AppLoyaltyLog.fromMap(key.toString(), data));
      } catch (_) {}
    });
    list.sort((a, b) => b.at.compareTo(a.at));
    return list;
  });
});

// 10e. Loyalty - üyeler (bu merchant'a bağlı müşteriler) - customers/{uid}
final loyaltyMembersProvider = StreamProvider<List<AppLoyaltyMember>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);

  final bid = ref.watch(activeBranchIdProvider);
  final loyalty = ref.watch(merchantLoyaltyConfigProvider).asData?.value;
  if (bid != null && bid.isNotEmpty) {
    return branchCustomersStream(ref).map((root) {
      final list = <AppLoyaltyMember>[];
      root.forEach((key, data) {
        try {
          list.add(AppLoyaltyMember.fromMap(key, data, mid: mid, loyalty: loyalty));
        } catch (_) {}
      });
      return list;
    });
  }
  return mainMembersStream(ref).map((root) {
    final list = <AppLoyaltyMember>[];
    root.forEach((key, data) {
      try {
        list.add(AppLoyaltyMember.fromMap(key, data, mid: mid, loyalty: loyalty));
      } catch (_) {}
    });
    return list;
  });
});

// 10e. Ödül talepleri (müşteri uygulamasından) - merchants/{mid}/claims
// Şube verisinden bağımsız: müşteri uygulaması her zaman merchants/{mid}/claims'e yazar.
final rewardClaimsProvider = StreamProvider<List<AppRewardClaim>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value([]);

  return FirebaseDatabase.instance.ref('merchants/$mid/claims').limitToLast(500).onValue.map((e) {
    final list = <AppRewardClaim>[];
    final root = _asMap(e.snapshot.value);
    if (root == null) return list;
    root.forEach((key, value) {
      final data = _asMap(value);
      if (data == null) return;
      try {
        list.add(AppRewardClaim.fromMap(key.toString(), data));
      } catch (_) {}
    });
    list.sort((a, b) => b.at.compareTo(a.at));
    return list;
  });
});

// 10f. Loyalty işlemleri (yazma)
final loyaltyActionsProvider = Provider<LoyaltyActions>((ref) {
  return LoyaltyActions(ref.watch(dataRootProvider));
});

class LoyaltyActions {
  LoyaltyActions(this.rootPath);
  final String rootPath;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  DatabaseReference get _m => FirebaseDatabase.instance.ref(rootPath);
  DatabaseReference get _loyalty => _m.child('loyalty');
  bool get _isBranchRoot => rootPath.split('/').length > 3;

  /// Şubeye yerel kayıt mı (admin'in eklediği), yoksa müşteri uygulamasından bağlanan müşteri mi?
  /// Bağlananların sadakat verisi merkez düzeyinde customers/{uid}/merchants/{mid} altındadır
  /// (müşteri uygulaması da burayı okur) - böylece iki taraf aynı bakiyeyi görür.
  Future<bool> _branchLocal(String uid) async => _isBranchRoot && !await isLinkedBranchCustomer(rootPath, uid);

  String _memberPath(String uid, bool branchLocal) =>
      branchLocal ? '$rootPath/customers/$uid' : 'customers/$uid/merchants/$mid';

  Future<DatabaseReference> _memberNode(String uid) async =>
      FirebaseDatabase.instance.ref(_memberPath(uid, await _branchLocal(uid)));

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  /// Puan ekler / düşer / bakiyeyi sabitler. Bakiye transaction ile güncellenir (0'ın altına inmez).
  /// Yeni bakiyeyi döner. type: adjust | bonus | campaign | earn
  Future<int> adjust({
    required String customerId,
    required String customerName,
    required int delta,
    String reason = '',
    String type = 'adjust',
    bool absolute = false,
  }) async {
    AccessGuard.require(Perms.loyaltyEdit);
    _guard();
    var before = 0;
    final bl = await _branchLocal(customerId);
    final memberPath = _memberPath(customerId, bl);
    final res = await FirebaseDatabase.instance.ref(memberPath).child('loyaltyPoints').runTransaction((cur) {
      before = cur is num ? cur.toInt() : (int.tryParse('$cur') ?? 0);
      final next = absolute ? delta : before + delta;
      return Transaction.success(next < 0 ? 0 : next);
    });
    final after = (res.snapshot.value as num?)?.toInt() ?? 0;
    final eff = after - before;
    final logKey = _m.child('loyaltyLog').push().key ?? DateTime.now().millisecondsSinceEpoch.toString();

    await FirebaseDatabase.instance.ref().update(<String, Object?>{
      if (!_isBranchRoot) 'customers/$customerId/connectedMerchants/$mid': true,
      if (eff > 0) '$memberPath/lifetimePoints': ServerValue.increment(eff),
      '$rootPath/loyaltyLog/$logKey': <String, Object?>{
        'customerId': customerId,
        'customerName': customerName,
        'delta': eff,
        'reason': reason,
        'type': type,
        'balanceAfter': after,
        'at': ServerValue.timestamp,
      },
    });
    return after;
  }

  // ── Fatura → otomatik sadakat puanı ──
  // invoices/{id}/loyalty: { points, customerId, earnRate, updatedAt, lock }
  //  • points: bu fatura için müşteriye o ana kadar verilmiş NET puan (tek doğruluk kaynağı).
  //  • Her ödeme / ödeme silme / iptal / düzenleme sonrası hedef puan yeniden hesaplanır ve yalnızca
  //    FARK uygulanır → aynı olay tekrar işlense de çift puan oluşmaz (idempotent).
  //  • Kilit (transaction) iki sekmenin aynı farkı iki kez uygulamasını engeller; bakiye, günlük kaydı
  //    ve faturadaki points TEK atomik update ile yazılır. Yarım kalan kilit 2 dk sonra devralınır.
  //  • earnRate ilk ödülde faturaya sabitlenir: oran sonradan değişse de eski fatura yeniden puanlanmaz.
  static const int _invLoyaltyLockMs = 120000;

  /// Faturanın puanını uzlaştırır; müşteri bakiyesine uygulanan net değişimi döner.
  Future<int> syncInvoicePoints(String invoiceId, AppLoyaltyConfig cfg, {AppLoyaltyConfig? centerCfg}) async {
    _guard();
    if (invoiceId.isEmpty) return 0;
    // M-08: Şube görünümünde yalnızca şubeye YEREL (uygulamasız) müşteriler şube yapılandırmasıyla
    // puanlanır; uygulamaya bağlı müşteriler merkez yapılandırmasıyla (müşteri uygulamasının
    // gösterdiği kazanım oranı / seviye eşikleri).
    if (centerCfg != null) {
      if (!_isBranchRoot) {
        cfg = centerCfg;
      } else {
        try {
          final c = (await _m.child('invoices').child(invoiceId).child('customerId').get()).value?.toString() ?? '';
          if (c.isNotEmpty && !await _branchLocal(c)) cfg = centerCfg;
        } catch (_) {}
      }
    }
    var net = 0;
    var waits = 0;
    // Kilit sürerken gelen başka bir olay atlanmış olabilir: değişiklik kalmayana kadar tekrarla.
    // M-07: Kilit başka bir sekmede / işlemde tutuluyorsa eskiden hemen vazgeçiliyordu (tam ödenmiş
    // faturada bir "sonraki değişiklik" olmadığı için puan hiç verilmiyordu). Artık kilidin bırakılması
    // kısa süre beklenir; yine olmazsa Faturalar sayfasındaki uzlaştırma (reconcileInvoices) tamamlar.
    for (var round = 0; round < 6; round++) {
      final step = await _syncInvoiceOnce(invoiceId, cfg);
      if (step.locked) {
        if (waits++ >= 3) break;
        await Future<void>.delayed(const Duration(milliseconds: 1500));
        continue;
      }
      final eff = step.eff;
      if (eff == null) break;
      net += eff;
    }
    return net;
  }

  /// M-06: Eski (bu sürümden önce oluşturulmuş) faturada harcama tabanını, ödeme / iptal /
  /// düzenlemeden ÖNCE kaydeder: eski akış o ana kadarki ödemeleri totalSpend'e zaten yazmıştı.
  Future<void> ensureSpendBaseline(String invoiceId) async {
    if (invoiceId.isEmpty || mid.isEmpty) return;
    try {
      await _m.child('invoices').child(invoiceId).runTransaction((cur) {
        if (cur is! Map) return Transaction.success(cur);
        if (cur['spendTracked'] == true) return Transaction.abort();
        final lraw = cur['loyalty'];
        if (lraw is Map && lraw.containsKey('spend')) return Transaction.abort();
        final map = _deepCopy(cur) as Map<String, Object?>;
        final inv = AppInvoice.fromMap(invoiceId, map);
        final l = lraw is Map ? Map<String, Object?>.from(lraw) : <String, Object?>{};
        l['spend'] = invoiceSpendTarget(isVoid: inv.status == 'void', amountPaid: inv.amountPaid, total: inv.total);
        map['loyalty'] = l;
        return Transaction.success(map);
      });
    } catch (_) {}
  }

  Future<({int? eff, bool locked})> _syncInvoiceOnce(String invoiceId, AppLoyaltyConfig cfg) async {
    final invRef = _m.child('invoices').child(invoiceId);
    final token = invRef.push().key ?? 'l${DateTime.now().microsecondsSinceEpoch}';
    ({
      String customerId,
      String customerName,
      String number,
      int awarded,
      int target,
      double rate,
      double spendCredited,
      double spendTarget,
      String lock,
    })? plan;
    var locked = false;

    final res = await invRef.runTransaction((cur) {
      plan = null;
      locked = false;
      if (cur == null) return Transaction.success(null); // yerel önbellek boş: sunucu değeriyle yeniden çalışır
      final map = _deepCopy(cur) as Map<String, Object?>;
      final inv = AppInvoice.fromMap(invoiceId, map);
      final lraw = map['loyalty'];
      final l = lraw is Map ? Map<String, Object?>.from(lraw) : <String, Object?>{};
      final now = DateTime.now().millisecondsSinceEpoch;
      final held = l['lock']?.toString() ?? '';
      if (held.isNotEmpty) {
        final at = int.tryParse(held.split('|').last) ?? 0;
        if (now - at < _invLoyaltyLockMs) {
          locked = true;
          return Transaction.abort();
        }
      }
      final pv = l['points'];
      final awarded = pv is num ? pv.toInt() : (int.tryParse('${pv ?? ''}') ?? 0);
      final storedCust = l['customerId']?.toString() ?? '';
      final rv = l['earnRate'];
      final storedRate = rv is num ? rv.toDouble() : 0.0;
      final rate = storedRate > 0 ? storedRate : cfg.earnRate;
      final isVoid = inv.status == 'void';

      // M-06: totalSpend da puanla AYNI kilit ve AYNI atomik yazımda uzlaştırılır (idempotent).
      final spendNow = invoiceSpendTarget(isVoid: isVoid, amountPaid: inv.amountPaid, total: inv.total);
      final sv = l['spend'];
      final credited = invoiceSpendCredited(
        stored: sv is num ? sv.toDouble() : (double.tryParse('${sv ?? ''}') ?? -1),
        spendTracked: map['spendTracked'] == true,
        legacyBaseline: spendNow,
      );

      final curCust = inv.customerId.trim();
      // Verilmiş puan / harcama, verildiği müşteriye bağlıdır. Faturanın müşterisi değiştiyse önce eski
      // müşteriden geri alınır (hedef 0), sonraki turda yeni müşteriye verilir.
      final hasCredit = awarded > 0 || credited > 0;
      final moved = hasCredit && storedCust.isNotEmpty && storedCust != curCust;
      final cust = hasCredit && storedCust.isNotEmpty ? storedCust : curCust;
      if (cust.isEmpty) return Transaction.abort();
      final target = moved
          ? 0
          : loyaltyInvoiceTarget(
              isVoid: isVoid,
              amountPaid: inv.amountPaid,
              total: inv.total,
              enabled: cfg.enabled,
              earnRate: rate,
              awarded: awarded,
            );
      final spendTarget = moved ? 0.0 : spendNow;
      if (target == awarded && (spendTarget - credited).abs() < 0.005) return Transaction.abort();
      final lock = '$token|$now';
      l['lock'] = lock;
      map['loyalty'] = l;
      plan = (
        customerId: cust,
        customerName: inv.customerName,
        number: inv.number,
        awarded: awarded,
        target: target,
        rate: rate,
        spendCredited: credited,
        spendTarget: spendTarget,
        lock: lock,
      );
      return Transaction.success(map);
    });
    final p = plan;
    if (!res.committed || p == null) return (eff: null, locked: locked);

    final base = '$rootPath/invoices/$invoiceId/loyalty';
    try {
      final memberPath = _memberPath(p.customerId, await _branchLocal(p.customerId));
      final delta = p.target - p.awarded;
      final spendDelta = ((p.spendTarget - p.spendCredited) * 100).roundToDouble() / 100;
      final b = await FirebaseDatabase.instance.ref(memberPath).child('loyaltyPoints').get();
      final balance = b.value is num ? (b.value as num).toInt() : (int.tryParse('${b.value ?? ''}') ?? 0);
      // Geri almada bakiye 0'ın altına inmez (müşteri puanı zaten harcamış olabilir).
      final eff = loyaltyEffectiveDelta(delta, balance);
      final label = p.number.isEmpty ? 'Invoice' : 'Invoice ${p.number}';
      final keepCustomer = p.target > 0 || p.spendTarget > 0;
      await FirebaseDatabase.instance.ref().update(<String, Object?>{
        if (eff != 0) '$memberPath/loyaltyPoints': ServerValue.increment(eff),
        if (delta != 0) '$memberPath/lifetimePoints': ServerValue.increment(delta),
        if (spendDelta != 0) '$memberPath/totalSpend': ServerValue.increment(spendDelta),
        if (spendDelta > 0) '$memberPath/lastVisit': ServerValue.timestamp,
        '$base/points': p.target,
        '$base/spend': p.spendTarget,
        '$base/customerId': keepCustomer ? p.customerId : null,
        '$base/earnRate': p.target > 0 ? p.rate : null,
        '$base/updatedAt': ServerValue.timestamp,
        '$base/lock': null,
        if (delta != 0)
          '$rootPath/loyaltyLog/inv_${invoiceId}_$token': <String, Object?>{
            'customerId': p.customerId,
            'customerName': p.customerName,
            'delta': eff,
            'reason': delta > 0 ? label : 'Reversed · $label',
            'type': delta > 0 ? 'earn' : 'adjust',
            'source': 'invoice',
            'invoiceId': invoiceId,
            'balanceAfter': balance + eff,
            'at': ServerValue.timestamp,
          },
      });
      return (eff: eff, locked: false);
    } catch (_) {
      try {
        await FirebaseDatabase.instance.ref('$base/lock').runTransaction((cur) {
          return cur?.toString() == p.lock ? Transaction.success(null) : Transaction.abort();
        });
      } catch (_) {}
      rethrow;
    }
  }

  /// Toplu puan (kampanya). İşlenen üye sayısını döner.
  Future<int> bulkAdjust(List<AppLoyaltyMember> members,
      {required int delta, String reason = '', String type = 'campaign'}) async {
    AccessGuard.require(Perms.loyaltyEdit);
    _guard();
    var n = 0;
    for (final m in members) {
      await adjust(customerId: m.id, customerName: m.name, delta: delta, reason: reason, type: type);
      n++;
    }
    return n;
  }

  /// Ödül kullandırır: puan düşer, claims'e yazılır. Yetersiz puanda StateError fırlatır.
  Future<void> redeem({
    required String customerId,
    required String customerName,
    required AppLoyaltyReward reward,
  }) async {
    AccessGuard.require(Perms.loyaltyRewards);
    _guard();
    final bl = await _branchLocal(customerId);
    final memberPath = _memberPath(customerId, bl);
    final res = await FirebaseDatabase.instance.ref(memberPath).child('loyaltyPoints').runTransaction((cur) {
      final b = cur is num ? cur.toInt() : 0;
      if (b < reward.cost) return Transaction.abort();
      return Transaction.success(b - reward.cost);
    });
    if (!res.committed) throw StateError('Not enough points');
    final after = (res.snapshot.value as num?)?.toInt() ?? 0;
    final ck = FirebaseDatabase.instance.ref(memberPath).child('claims').push().key ?? DateTime.now().millisecondsSinceEpoch.toString();
    final lk = _m.child('loyaltyLog').push().key ?? '${DateTime.now().millisecondsSinceEpoch}r';

    await FirebaseDatabase.instance.ref().update(<String, Object?>{
      if (!_isBranchRoot) 'customers/$customerId/connectedMerchants/$mid': true,
      '$memberPath/claims/$ck': <String, Object?>{
        'rewardId': reward.id,
        'title': reward.title,
        'cost': reward.cost,
        'status': 'claimed',
        'source': 'admin',
        'claimedAt': ServerValue.timestamp,
      },
      '$rootPath/loyaltyLog/$lk': <String, Object?>{
        'customerId': customerId,
        'customerName': customerName,
        'delta': -reward.cost,
        'reason': reward.title,
        'type': 'redeem',
        'balanceAfter': after,
        'at': ServerValue.timestamp,
      },
    });
  }

  // ── Ödül talepleri (merchants/{mid}/claims) ──

  DatabaseReference get _claims => FirebaseDatabase.instance.ref('merchants/$mid/claims');

  /// Talebin durumunu yalnızca hâlâ "bekleyen" ise değiştirir (çift teslim / çift iade engeli).
  Future<void> _moveClaim(AppRewardClaim c, String to) async {
    final snap = await _claims.child(c.id).get();
    if (!snap.exists) throw StateError('This claim no longer exists.');
    final res = await _claims.child(c.id).child('status').runTransaction((cur) {
      if (cur != null && !AppRewardClaim.isPendingStatus(cur)) return Transaction.abort();
      return Transaction.success(to);
    });
    if (!res.committed) throw StateError('This claim was already handled by someone else.');
  }

  /// Üyenin claim kopyası: customers/{uid}/merchants/{mid}/claims/{claimId} (varsa güncellenir).
  Future<void> _mirrorClaim(AppRewardClaim c, Map<String, Object?> fields, Map<String, Object?> updates) async {
    if (c.customerId.isEmpty) return;
    final path = 'customers/${c.customerId}/merchants/$mid/claims/${c.id}';
    final exists = (await FirebaseDatabase.instance.ref(path).get()).exists;
    if (!exists) return;
    fields.forEach((k, v) => updates['$path/$k'] = v);
  }

  /// Ödülü teslim eder: status = redeemed.
  Future<void> fulfillClaim(AppRewardClaim c) async {
    AccessGuard.require(Perms.loyaltyRewards);
    _guard();
    await _moveClaim(c, 'redeemed');
    final base = 'merchants/$mid/claims/${c.id}';
    final updates = <String, Object?>{
      '$base/redeemedAt': ServerValue.timestamp,
      '$base/redeemedBy': FirebaseAuth.instance.currentUser?.uid ?? mid,
    };
    await _mirrorClaim(c, {'status': 'redeemed', 'redeemedAt': ServerValue.timestamp}, updates);
    await FirebaseDatabase.instance.ref().update(updates);
  }

  /// Talebi iptal eder. [refundPoints] > 0 ise puan müşteriye iade edilir (lifetimePoints artmaz).
  Future<void> cancelClaim(
    AppRewardClaim c, {
    int refundPoints = 0,
    String customerName = '',
    String reason = '',
  }) async {
    AccessGuard.require(Perms.loyaltyRewards);
    _guard();
    await _moveClaim(c, 'cancelled');
    final base = 'merchants/$mid/claims/${c.id}';
    final updates = <String, Object?>{
      '$base/cancelledAt': ServerValue.timestamp,
      '$base/cancelledBy': FirebaseAuth.instance.currentUser?.uid ?? mid,
      if (reason.trim().isNotEmpty) '$base/cancelReason': reason.trim(),
      if (refundPoints > 0 && c.customerId.isNotEmpty) '$base/refundedPoints': refundPoints,
    };
    await _mirrorClaim(c, {'status': 'cancelled', 'cancelledAt': ServerValue.timestamp}, updates);

    if (refundPoints > 0 && c.customerId.isNotEmpty) {
      final res = await (await _memberNode(c.customerId)).child('loyaltyPoints').runTransaction((cur) {
        final b = cur is num ? cur.toInt() : (int.tryParse('$cur') ?? 0);
        return Transaction.success(b + refundPoints);
      });
      final after = (res.snapshot.value as num?)?.toInt() ?? 0;
      final lk = _m.child('loyaltyLog').push().key ?? '${DateTime.now().millisecondsSinceEpoch}f';
      updates['$rootPath/loyaltyLog/$lk'] = <String, Object?>{
        'customerId': c.customerId,
        'customerName': customerName,
        'delta': refundPoints,
        'reason': 'Refund · ${c.title.isEmpty ? 'Reward claim' : c.title}',
        'type': 'adjust',
        'balanceAfter': after,
        'at': ServerValue.timestamp,
      };
    }
    await FirebaseDatabase.instance.ref().update(updates);
  }

  Future<void> setMemberTier(String customerId, String tier) async {
    AccessGuard.require(Perms.loyaltyEdit);
    _guard();
    // tierManual: personelin seçtiği tier sabitlenir; müşteri uygulaması ve panel bunu aynen gösterir
    // (harcamaya göre otomatik yükseltme bu üye için durur, "Recalculate tiers" ile kalkar).
    await (await _memberNode(customerId)).update(<String, Object?>{'tier': tier, 'tierManual': true});
  }

  /// Eşiklere göre tüm üyelerin tier'ını yeniden hesaplar. Değişen üye sayısını döner.
  Future<int> recalcTiers(List<AppLoyaltyMember> members, AppLoyaltyConfig cfg) async {
    AccessGuard.require(Perms.loyaltyEdit);
    _guard();
    final updates = <String, Object?>{};
    for (final m in members) {
      final t = cfg.tierFor(m.totalSpend);
      // L-08: etkin kademe ile değil, KAYITLI kademe ile karşılaştır.
      if (tierNeedsRecalc(m, cfg)) {
        final p = _memberPath(m.id, _isBranchRoot && !m.linked);
        updates['$p/tier'] = t;
        updates['$p/tierManual'] = null; // eşiklere göre yeniden hesap elle sabitlemeyi kaldırır
      }
    }
    if (updates.isEmpty) return 0;
    await FirebaseDatabase.instance.ref().update(updates);
    return updates.length ~/ 2;
  }

  Future<void> setConfig(AppLoyaltyConfig c) async {
    AccessGuard.require(Perms.loyaltyEdit);
    _guard();
    await _loyalty.child('config').set(<String, Object?>{
      'enabled': c.enabled,
      'earnRate': c.earnRate,
      'redeemRate': c.redeemRate,
      'silverAt': c.silverAt,
      'goldAt': c.goldAt,
      'platinumAt': c.platinumAt,
      'updatedAt': ServerValue.timestamp,
    });
  }

  // ── Kurallar ──
  Future<void> saveRule({String? id, required String label, String description = '', required int points, bool enabled = true}) async {
    AccessGuard.require(Perms.loyaltyEdit);
    _guard();
    final node = id == null ? _loyalty.child('rules').push() : _loyalty.child('rules').child(id);
    await node.update(<String, Object?>{
      'label': label,
      'description': description,
      'points': points,
      'enabled': enabled,
      if (id == null) 'createdAt': ServerValue.timestamp,
    });
  }

  Future<void> setRuleEnabled(String id, bool v) async {
    AccessGuard.require(Perms.loyaltyEdit);
    _guard();
    await _loyalty.child('rules').child(id).update(<String, Object?>{'enabled': v});
  }

  Future<void> deleteRule(String id) async {
    AccessGuard.require(Perms.loyaltyEdit);
    _guard();
    await _loyalty.child('rules').child(id).remove();
  }

  Future<void> seedDefaultRules() async {
    AccessGuard.require(Perms.loyaltyEdit);
    _guard();
    const defs = [
      ['Welcome bonus', 'First visit at your center', 100],
      ['Visit bonus', 'Every completed service visit', 50],
      ['Referral', 'Brought a new customer', 200],
      ['Review', 'Left a review of your center', 75],
    ];
    final updates = <String, Object?>{};
    for (final d in defs) {
      final k = _loyalty.child('rules').push().key ?? d[0].toString();
      updates[k] = <String, Object?>{
        'label': d[0],
        'description': d[1],
        'points': d[2],
        'enabled': true,
        'createdAt': ServerValue.timestamp,
      };
    }
    await _loyalty.child('rules').update(updates);
  }

  // ── Ödüller ──
  Future<void> saveReward({String? id, required String title, String description = '', required int cost, bool active = true}) async {
    AccessGuard.require(Perms.loyaltyRewards);
    _guard();
    final node = id == null ? _m.child('rewards').push() : _m.child('rewards').child(id);
    await node.update(<String, Object?>{
      'title': title,
      'description': description,
      'cost': cost,
      'active': active,
      if (id == null) 'createdAt': ServerValue.timestamp,
    });
  }

  Future<void> setRewardActive(String id, bool v) async {
    AccessGuard.require(Perms.loyaltyRewards);
    _guard();
    await _m.child('rewards').child(id).update(<String, Object?>{'active': v});
  }

  Future<void> deleteReward(String id) async {
    AccessGuard.require(Perms.loyaltyRewards);
    _guard();
    await _m.child('rewards').child(id).remove();
  }

  Future<void> seedDefaultRewards() async {
    AccessGuard.require(Perms.loyaltyRewards);
    _guard();
    const defs = [
      ['Free car wash', 'Exterior wash on your next visit', 500],
      ['Tire rotation', 'Complimentary tire rotation', 800],
      ['10% off next service', 'Applied to the next invoice', 1000],
      ['Free oil change', 'Oil and filter change, labor included', 2000],
    ];
    final updates = <String, Object?>{};
    for (final d in defs) {
      final k = _m.child('rewards').push().key ?? d[0].toString();
      updates[k] = <String, Object?>{
        'title': d[0],
        'description': d[1],
        'cost': d[2],
        'active': true,
        'createdAt': ServerValue.timestamp,
      };
    }
    await _m.child('rewards').update(updates);
  }
}

String _authMsg(Object e) {
  if (e is FirebaseAuthException) {
    switch (e.code) {
      case 'wrong-password':
      case 'invalid-credential':
      case 'invalid-login-credentials':
        return 'The current password is incorrect.';
      case 'weak-password':
        return 'Choose a stronger password (min 6 characters).';
      case 'requires-recent-login':
        return 'Please sign in again, then retry.';
      case 'too-many-requests':
        return 'Too many attempts. Try again in a few minutes.';
      case 'network-request-failed':
        return 'Network error. Check your connection.';
      default:
        return e.message ?? 'Something went wrong.';
    }
  }
  return '$e';
}

// 11. Center Settings - merchants/{mid}
final centerSettingsProvider = StreamProvider<AppCenterSettings?>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(null);
  return merchantFieldsStream(mid, kCenterSettingsKeys).map((data) {
    if (data == null) return null;
    return AppCenterSettings.fromMap(mid, data);
  });
});

// 11b. Settings işlemleri (yazma)
final settingsActionsProvider = Provider<SettingsActions>((ref) {
  return SettingsActions(ref.watch(currentMerchantIdProvider));
});

class SettingsActions {
  SettingsActions(this.mid);
  final String mid;

  DatabaseReference get _m => FirebaseDatabase.instance.ref('merchants').child(mid);

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  /// Merkez şubenin id'si: `isCenter` işaretli kayıt, yoksa ana (default), o da yoksa en eski şube.
  /// Şube kaydı henüz yoksa null (merkez o zaman sanal ana şubedir, kopyalanacak bir şey yok).
  Future<String?> _centerBranchId() async {
    final snap = await _m.child('branches').get();
    final v = snap.value;
    if (v is! Map) return null;
    String? flagged;
    String? main;
    String? oldest;
    num oldestAt = double.infinity;
    v.forEach((k, e) {
      if (e is! Map) return;
      final id = k.toString();
      if (e['isCenter'] == true) flagged ??= id;
      if (e['isDefault'] == true) main ??= id;
      final at = e['createdAt'] is num ? e['createdAt'] as num : double.maxFinite;
      if (at < oldestAt) {
        oldestAt = at;
        oldest = id;
      }
    });
    return flagged ?? main ?? oldest;
  }

  Future<void> saveProfile({
    required String name,
    required String slogan,
    required String ownerName,
    required String phone,
    required String address,
    required String whatsapp,
    required String mapsUrl,
    String? logoUrl,
    String? primaryColor,
    String? secondaryColor,
  }) async {
    AccessGuard.require(Perms.settingsEdit);
    _guard();
    // Merkez şubenin kopyası AYNI atomik güncellemede yazılır: Settings tek kaynak,
    // müşteri uygulaması / dışa aktarma şube kaydından okusa bile tutarlı kalır.
    final cid = await _centerBranchId();
    await _m.update(<String, Object?>{
      'name': name,
      'slogan': slogan,
      'ownerName': ownerName,
      'phone': phone,
      'address': address,
      'settings/channels/whatsapp': whatsapp,
      'settings/channels/mapsUrl': mapsUrl,
      if (logoUrl != null) 'logoUrl': logoUrl,
      if (primaryColor != null) 'primaryColor': primaryColor,
      if (secondaryColor != null) 'secondaryColor': secondaryColor,
      'updatedAt': ServerValue.timestamp,
      if (cid != null) ...{
        'branches/$cid/phone': phone,
        'branches/$cid/address': address,
        'branches/$cid/whatsapp': whatsapp,
        'branches/$cid/mapsUrl': mapsUrl,
        'branches/$cid/updatedAt': ServerValue.timestamp,
      },
    });
  }

  /// Cloudinary'ye yüklenen logonun URL'sini merkez altına kaydeder (merchants/{mid}/logoUrl).
  Future<void> saveLogo(String url) async {
    AccessGuard.require(Perms.settingsEdit);
    _guard();
    await _m.update(<String, Object?>{
      'logoUrl': url,
      'updatedAt': ServerValue.timestamp,
    });
  }

  Future<void> saveHours(Map<String, AppDayHours> hours) async {
    AccessGuard.require(Perms.settingsEdit);
    _guard();
    final map = <String, Object?>{
      for (final e in hours.entries) e.key: <String, Object?>{'closed': e.value.closed, 'open': e.value.open, 'close': e.value.close},
    };
    // Çalışma saatleri merkez şubenin de saatleridir: aynı güncellemede kopyalanır.
    final cid = await _centerBranchId();
    await _m.update(<String, Object?>{
      'settings/hours': map,
      if (cid != null) 'branches/$cid/hours': map,
      if (cid != null) 'branches/$cid/updatedAt': ServerValue.timestamp,
    });
  }

  Future<void> saveBooking({
    required int slotMinutes,
    required int bufferMinutes,
    required int maxPerSlot,
    required int advanceDays,
    required int cancelWindowHours,
    required bool autoConfirm,
  }) async {
    AccessGuard.require(Perms.settingsEdit);
    _guard();
    await _m.child('settings').child('booking').set(<String, Object?>{
      'slotMinutes': slotMinutes,
      'bufferMinutes': bufferMinutes,
      'maxPerSlot': maxPerSlot,
      'advanceDays': advanceDays,
      'cancelWindowHours': cancelWindowHours,
      'autoConfirm': autoConfirm,
    });
  }

  Future<void> saveBilling({
    required double taxRate,
    required String invoicePrefix,
    required String invoiceFooter,
    required int paymentTerms,
    required List<String> payMethods,
  }) async {
    AccessGuard.require(Perms.settingsEdit);
    _guard();
    await _m.child('settings').child('billing').set(<String, Object?>{
      'taxRate': taxRate,
      'invoicePrefix': invoicePrefix,
      'invoiceFooter': invoiceFooter,
      'paymentTerms': paymentTerms,
      'payMethods': payMethods,
    });
  }

  Future<void> setNotification(String key, bool value) async {
    AccessGuard.require(Perms.settingsEdit);
    _guard();
    await _m.child('settings').child('notifications').update(<String, Object?>{key: value});
  }

  Future<void> changePassword({required String current, required String next}) async {
    AccessGuard.requireOwner();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) throw StateError('No signed-in user.');
    try {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: user.email!, password: current));
      await user.updatePassword(next);
    } catch (e) {
      throw StateError(_authMsg(e));
    }
  }

  /// Merkez verisini siler, sonra hesabı siler (önce şifre ile yeniden doğrulama).
  Future<void> deleteWorkspace({required String password}) async {
    AccessGuard.requireOwner();
    _guard();
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.email == null) throw StateError('No signed-in user.');
    try {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(email: user.email!, password: password));
    } catch (e) {
      throw StateError(_authMsg(e));
    }
    // L-03: merkezin ve şubelerinin kodları kayıt defterinden bırakılır (yalnızca bu merkeze
    // ait kayıtlar); aksi halde silinen merkezin kodları sonsuza dek "dolu" kalır ve müşteri
    // uygulaması silinmiş merkeze yönlendirilirdi.
    await _releaseAllCodes();
    await _m.remove();
    try {
      await user.delete();
    } catch (e) {
      throw StateError(_authMsg(e));
    }
  }

  Future<void> _releaseAllCodes() async {
    try {
      final res = await Future.wait([_m.child('serviceCode').get(), _m.child('branches').get()]);
      final center = res[0].value?.toString().trim() ?? '';
      if (center.isNotEmpty) await CodeRegistry.releaseCenter(mid, center);
      final branches = res[1].value;
      if (branches is Map) {
        for (final e in branches.entries) {
          final b = e.value;
          if (b is! Map) continue;
          final code = b['code']?.toString().trim() ?? '';
          if (code.isEmpty || !CodeRegistry.validKey(code)) continue;
          final bid = e.key.toString();
          await FirebaseDatabase.instance.ref('${CodeRegistry.path}/$code').runTransaction((cur) {
            if (cur is Map && cur['mid']?.toString() == mid && cur['bid']?.toString() == bid) {
              return Transaction.success(null);
            }
            return Transaction.abort();
          });
        }
      }
    } catch (_) {
      // En iyi çaba: kod bırakılamasa da hesap silme işlemi sürer.
    }
  }

  Future<Object?> exportData() async {
    AccessGuard.requireOwner();
    _guard();
    final snap = await _m.get();
    return snap.value;
  }
}

// 13. Notifications / Campaigns - {dataRoot}/notifications
// Gönderimler (NotificationActions.createCampaign) her zaman {dataRoot}/notifications altına yazılır.
// Eski sürümün {dataRoot}/campaigns düğümünde kayıt varsa geriye dönük uyumluluk için birleştirilir.
List<AppCampaign> _parseCampaigns(Object? raw, String node) {
  final list = <AppCampaign>[];
  final root = _asMap(raw);
  if (root == null) return list;
  root.forEach((key, value) {
    final data = _asMap(value);
    if (data == null) return;
    // Başlığı/metni olmayan düğümler kampanya kaydı değildir (ör. ayar/sayaç alanları)
    final title = data['title']?.toString().trim() ?? '';
    final body = data['body']?.toString().trim() ?? '';
    if (title.isEmpty && body.isEmpty) return;
    try {
      list.add(AppCampaign.fromMap(key.toString(), data, node: node));
    } catch (_) {}
  });
  return list;
}

final campaignsProvider = StreamProvider<List<AppCampaign>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const <AppCampaign>[]);
  final root = FirebaseDatabase.instance.ref(ref.watch(dataRootProvider));

  final ctrl = StreamController<List<AppCampaign>>();
  var current = const <AppCampaign>[];
  var legacy = const <AppCampaign>[];
  var gotCurrent = false;

  void emit() {
    if (ctrl.isClosed || !gotCurrent) return;
    final ids = {for (final c in current) c.id};
    final list = [...current, ...legacy.where((c) => !ids.contains(c.id))]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    ctrl.add(list);
  }

  final s1 = root.child('notifications').limitToLast(200).onValue.listen((e) {
    current = _parseCampaigns(e.snapshot.value, 'notifications');
    gotCurrent = true;
    emit();
  }, onError: (Object err, StackTrace st) {
    if (!ctrl.isClosed) ctrl.addError(err, st);
  });
  // Eski düğüm okunamazsa (kural / boş) yalnızca güncel kayıtlar gösterilir.
  final s2 = root.child('campaigns').limitToLast(200).onValue.listen((e) {
    legacy = _parseCampaigns(e.snapshot.value, 'campaigns');
    emit();
  }, onError: (Object _) {});

  ref.onDispose(() {
    s1.cancel();
    s2.cancel();
    ctrl.close();
  });
  return ctrl.stream;
});

/// Açılma takibi: kampanya alıcılarının uygulama içi kutusundaki (customers/{uid}/inbox/{campaignId})
/// okundu bilgisini toplar. Yalnızca gelen kutusu kopyası yazılmış push kampanyalarının alıcıları
/// dinlenir (en yeni 100 kampanya, en fazla 300 müşteri). Sonuç: campaignId -> okuyan uid'ler.
const int _kReadTrackCampaigns = 100;
const int _kReadTrackUids = 300;

final _campaignRecipientKeyProvider = Provider.autoDispose<String>((ref) {
  final list = ref.watch(campaignsProvider).asData?.value ?? const <AppCampaign>[];
  final uids = <String>{};
  for (final c in list.take(_kReadTrackCampaigns)) {
    if (c.channel != 'push' || !c.inbox) continue;
    for (final u in c.results.keys) {
      if (u.isEmpty || u.contains('/') || u.contains('.')) continue;
      uids.add(u);
      if (uids.length >= _kReadTrackUids) break;
    }
    if (uids.length >= _kReadTrackUids) break;
  }
  final sorted = uids.toList()..sort();
  return sorted.join(',');
});

// autoDispose: alıcı dinleyicileri yalnızca Notifications sayfası açıkken çalışır.
final campaignReadersProvider = StreamProvider.autoDispose<Map<String, Set<String>>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  final key = ref.watch(_campaignRecipientKeyProvider);
  if (mid.isEmpty || key.isEmpty) return Stream.value(const <String, Set<String>>{});
  final uids = key.split(',');

  final ctrl = StreamController<Map<String, Set<String>>>();
  final perUid = <String, Set<String>>{}; // uid -> okuduğu campaignId'ler
  final subs = <StreamSubscription<DatabaseEvent>>[];

  void emit() {
    if (ctrl.isClosed) return;
    final out = <String, Set<String>>{};
    perUid.forEach((uid, cids) {
      for (final cid in cids) {
        (out[cid] ??= <String>{}).add(uid);
      }
    });
    ctrl.add(out);
  }

  for (final uid in uids) {
    subs.add(FirebaseDatabase.instance.ref('customers/$uid/inbox').onValue.listen((e) {
      final m = _asMap(e.snapshot.value);
      final read = <String>{};
      m?.forEach((cid, v) {
        final entry = _asMap(v);
        if (entry == null) return;
        // Yalnızca bu merkezin kayıtları
        final owner = entry['merchantId']?.toString() ?? '';
        if (owner.isNotEmpty && owner != mid) return;
        if (inboxEntryRead(entry)) read.add((entry['campaignId']?.toString().isNotEmpty ?? false) ? entry['campaignId'].toString() : cid.toString());
      });
      perUid[uid] = read;
      emit();
    }, onError: (Object _) {
      perUid.remove(uid);
      emit();
    }));
  }
  emit();

  ref.onDispose(() {
    for (final s in subs) {
      s.cancel();
    }
    ctrl.close();
  });
  return ctrl.stream;
});

/// Notifications sayfasındaki Push Sent / Delivered / Open Rate kutuları.
final pushStatsProvider = Provider.autoDispose<PushStats>((ref) {
  final list = ref.watch(campaignsProvider).asData?.value ?? const <AppCampaign>[];
  final readers = ref.watch(campaignReadersProvider).asData?.value ?? const <String, Set<String>>{};
  return computePushStats(list, readers);
});

// 13b. Push altyapı ayarları - platform/push
// C-02: Yalnızca gatewayUrl okunur. platform/push düğümünün tamamı (içinde servis hesabı private
// key'i bulunabilir) artık tarayıcıya indirilmez.
final pushConfigProvider = StreamProvider<AppPushConfig>((ref) {
  return FirebaseDatabase.instance.ref('platform/push/gatewayUrl').onValue.map((e) {
    final url = e.snapshot.value?.toString().trim() ?? '';
    return AppPushConfig(gatewayUrl: url);
  });
});

// 13c. Notification işlemleri (yazma)
final notificationActionsProvider = Provider<NotificationActions>((ref) {
  return NotificationActions(ref.watch(dataRootProvider));
});

class NotificationActions {
  NotificationActions(this.rootPath);
  final String rootPath;
  String get mid => rootPath.split('/').length > 1 ? rootPath.split('/')[1] : '';

  DatabaseReference get _m => FirebaseDatabase.instance.ref(rootPath);

  void _guard() {
    if (mid.isEmpty) throw StateError('No merchant session');
  }

  Future<String> createCampaign(Map<String, Object?> data) async {
    AccessGuard.require(Perms.notificationsSend);
    _guard();
    final node = _m.child('notifications').push();
    await node.set(<String, Object?>{
      ...data,
      'createdAt': ServerValue.timestamp,
      'createdBy': FirebaseAuth.instance.currentUser?.uid ?? mid,
    });
    return node.key ?? '';
  }

  Future<void> updateCampaign(String id, Map<String, Object?> data, {bool finished = false}) async {
    AccessGuard.require(Perms.notificationsManage);
    _guard();
    await _m.child('notifications').child(id).update(<String, Object?>{
      ...data,
      if (finished) 'finishedAt': ServerValue.timestamp,
    });
  }

  /// Yalnızca geçmiş kaydını siler (gönderilmiş mesajlar geri alınamaz).
  /// [node]: kaydın bulunduğu düğüm — notifications (güncel) ya da campaigns (eski sürüm).
  Future<void> deleteCampaign(String id, {String node = 'notifications'}) async {
    AccessGuard.require(Perms.notificationsManage);
    _guard();
    if (id.isEmpty) return;
    final n = node == 'campaigns' ? 'campaigns' : 'notifications';
    await _m.child(n).child(id).remove();
  }

  /// Müşteri uygulaması bildirim merkezi için: customers/{uid}/inbox/{campaignId}
  Future<void> writeInbox(
      String campaignId,
      String merchantName,
      Map<String, Map<String, String>> byUid, {
        String channel = 'push',
      }) async {
    _guard();
    final entries = byUid.entries.toList();
    for (var i = 0; i < entries.length; i += 150) {
      final chunk = entries.sublist(i, math.min(i + 150, entries.length));
      final updates = <String, Object?>{
        for (final e in chunk)
          'customers/${e.key}/inbox/$campaignId': <String, Object?>{
            'title': e.value['title'] ?? '',
            'body': e.value['body'] ?? '',
            'merchantId': mid,
            'merchantName': merchantName,
            'campaignId': campaignId,
            'channel': channel,
            'read': false,
            'at': ServerValue.timestamp,
          },
      };
      await FirebaseDatabase.instance.ref().update(updates);
    }
  }

  /// Geçersiz (UNREGISTERED) token'ı müşteri kaydından temizler.
  Future<void> removeToken(String uid, String token) async {
    _guard();
    final ref = FirebaseDatabase.instance.ref('customers/$uid');
    final single = await ref.child('fcmToken').get();
    if (single.exists && single.value?.toString() == token) await ref.child('fcmToken').remove();
    final profile = await ref.child('profile').child('fcmToken').get();
    if (profile.exists && profile.value?.toString() == token) await ref.child('profile').child('fcmToken').remove();

    final multi = await ref.child('fcmTokens').get();
    final v = multi.value;
    if (v is Map) {
      for (final e in v.entries) {
        final val = e.value;
        final key = e.key.toString();
        // {token: ..} | düz değer | eski biçim: anahtar = token ({platform,..} veya true)
        final t = val is Map ? (val['token']?.toString() ?? key) : (val == true ? key : val?.toString());
        if (t == token) await ref.child('fcmTokens').child(key).remove();
      }
    } else if (v is List) {
      final kept = v.where((x) => x?.toString() != token).toList();
      await ref.child('fcmTokens').set(kept.isEmpty ? null : kept);
    }
  }

  /// Merkezin kendi WhatsApp numarasını (E.164, + ile) ve ülkesini kaydeder.
  Future<void> saveWhatsApp(String e164, String countryIso) async {
    AccessGuard.require(Perms.settingsEdit);
    _guard();
    await FirebaseDatabase.instance.ref('merchants/$mid/settings/channels').update(<String, Object?>{
      'whatsapp': e164,
      'waCountry': countryIso,
    });
  }
}