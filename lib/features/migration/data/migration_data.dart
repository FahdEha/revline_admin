// lib/features/migration/data/migration_data.dart
//
// Taşıma motorunun uygulamaya bağlandığı yer: Firebase RTDB deposu, oturumdaki işletme/şube
// bağlamı, mevcut veri anlık görüntüsü (sağlayıcılarda zaten yüklü listelerden), içe aktarma
// geçmişi ve eşleme profilleri. İşletme ve şube kimlikleri YALNIZCA oturumdan alınır; yüklenen
// dosyalardaki merchant/branch değerlerine asla güvenilmez.

import 'dart:async';

import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/admin_calcs.dart';
import '../../../data/models/finance_models.dart';
import '../../../data/models/model1.dart';
import '../../../providers/access_guard.dart';
import '../../../providers/finance_providers.dart';
import '../../../providers/provider1.dart';
import '../engine/executor.dart';
import '../engine/normalize.dart';
import '../engine/plan.dart';
import '../engine/profiles.dart';
import '../engine/schema.dart';
import '../engine/store.dart';

// ───────────────────────── Firebase deposu ─────────────────────────

class FirebaseMigrationStore implements MigrationStore {
  FirebaseMigrationStore([FirebaseDatabase? db]) : _db = db ?? FirebaseDatabase.instance;
  final FirebaseDatabase _db;

  @override
  Future<Object?> read(String path) async => (await _db.ref(path).get()).value;

  @override
  Future<void> update(Map<String, Object?> updates) => _db.ref().update(updates);

  @override
  String newKey() => _db.ref().push().key!;

  @override
  Future<int> reserveCounter(String path, int count, {int floor = 0}) async {
    final res = await _db.ref(path).runTransaction((cur) {
      final c = cur is num ? cur.toInt() : int.tryParse('$cur') ?? 0;
      final base = c > floor ? c : floor;
      return Transaction.success(base + count);
    });
    if (!res.committed) throw StateError('Could not reserve numbers.');
    final v = res.snapshot.value;
    final end = v is num ? v.toInt() : int.parse('$v');
    return end - count + 1;
  }
}

final migrationStoreProvider = Provider<MigrationStore>((ref) => FirebaseMigrationStore());

// ───────────────────────── İzinler ─────────────────────────

/// Bir varlığı içe aktarmak için gereken izin.
String importPermission(MEntity e) => switch (e) {
      MEntity.customers => Perms.customersCreate,
      MEntity.vehicles => Perms.vehiclesCreate,
      MEntity.suppliers => Perms.suppliersCreate,
      MEntity.inventory => Perms.inventoryCreate,
      MEntity.appointments => Perms.appointmentsCreate,
      MEntity.jobOrders || MEntity.serviceHistory => Perms.jobsCreate,
      MEntity.invoices || MEntity.invoiceLines => Perms.invoicesCreate,
    };

/// Bir varlığı dışa aktarmak için gereken görüntüleme izni (ayrıca reports.export gerekir).
String exportPermission(MEntity e) => switch (e) {
      MEntity.customers => Perms.customersView,
      MEntity.vehicles => Perms.vehiclesView,
      MEntity.suppliers => Perms.suppliersView,
      MEntity.inventory => Perms.inventoryView,
      MEntity.appointments => Perms.appointmentsView,
      MEntity.jobOrders || MEntity.serviceHistory => Perms.jobsView,
      MEntity.invoices || MEntity.invoiceLines => Perms.invoicesView,
    };

/// Geri alma: içe aktarılan kayıtları silmek sahibin veya tüm silme izinlerine sahip personelin işidir.
bool canRollback() =>
    AccessGuard.scope.isOwner ||
    [Perms.customersDelete, Perms.vehiclesDelete, Perms.jobsDelete, Perms.invoicesDelete, Perms.appointmentsDelete, Perms.inventoryDelete, Perms.suppliersDelete]
        .every(AccessGuard.can);

// ───────────────────────── Bağlam ─────────────────────────

/// Oturumdaki işletme / şube ve fatura ayarlarından yürütme bağlamı.
Future<MigrationContext> buildMigrationContext(WidgetRef ref) async {
  final mid = ref.read(currentMerchantIdProvider);
  if (mid.isEmpty) throw StateError('Sign in again to continue.');
  final bid = ref.read(activeBranchIdProvider);
  final scope = ref.read(accessScopeProvider);
  final settings = ref.read(invoiceSettingsProvider).asData?.value ?? const AppInvoiceSettings();
  final merchant = ref.read(merchantProvider).asData?.value;
  String center = '';
  try {
    center = centerBranchIdFrom((await FirebaseDatabase.instance.ref('merchants/$mid/branches').get()).value);
  } catch (_) {}
  return MigrationContext(
    merchantId: mid,
    branchId: (bid == null || bid.isEmpty) ? null : bid,
    userUid: scope.isOwner ? mid : (scope.staffId.isEmpty ? mid : scope.staffId),
    userName: scope.isOwner ? (merchant?.ownerName ?? '') : scope.staffName,
    centerBranchId: center,
    invoicePrefix: settings.prefix.isEmpty ? 'INV' : settings.prefix,
    seller: {
      'name': settings.name.isNotEmpty ? settings.name : (merchant?.name ?? ''),
      'tagline': settings.tagline,
      'address': settings.address,
      'phone': settings.phone,
      'email': settings.email,
      'website': settings.website,
      'taxId': settings.taxId,
      'regNo': settings.commercialReg,
    },
    invoiceAccent: settings.accent.isNotEmpty ? settings.accent : '#1F2937',
    showLogo: settings.showLogo,
    showSignatures: settings.showSignatures,
    terms: settings.terms,
    footer: settings.footer,
    paymentInstructions: settings.paymentInstructions,
  );
}

// ───────────────────────── Mevcut veri ─────────────────────────

/// Sağlayıcılarda yüklü listeler (aktif veri kökü). Yüklenmemişse bekler.
class LoadedData {
  LoadedData(this.customers, this.vehicles, this.appointments, this.jobs, this.invoices, this.suppliers, this.products, {this.staff = const []});
  final List<AppCustomer> customers;
  final List<AppVehicle> vehicles;
  final List<AppAppointment> appointments;
  final List<AppJobOrder> jobs;
  final List<AppInvoice> invoices;
  final List<AppSupplier> suppliers;
  final List<AppProduct> products;

  /// Personel profilleri (işletme düzeyi, merchants/{mid}/staff) — "Staff member" eşlemesi için.
  final List<AppStaff> staff;
}

Future<LoadedData> loadCurrentData(WidgetRef ref) async {
  Future<List<T>> get<T>(StreamProvider<List<T>> p) async {
    final v = ref.read(p);
    if (v.hasValue) return v.requireValue;
    return ref.read(p.future).timeout(const Duration(seconds: 30));
  }

  final r = await Future.wait<Object>([
    get(allCustomersProvider),
    get(vehiclesProvider),
    get(appointmentsProvider),
    get(liveJobsProvider),
    get(invoicesProvider),
    get(suppliersProvider),
    get(inventoryProvider),
  ]);
  // Personel listesi okunamazsa (izin vb.) içe aktarma yine çalışır; personel adları bağlantısız metin olarak kalır.
  List<AppStaff> staff = const [];
  try {
    staff = await get(staffListProvider);
  } catch (_) {}
  return LoadedData(
    r[0] as List<AppCustomer>,
    r[1] as List<AppVehicle>,
    r[2] as List<AppAppointment>,
    r[3] as List<AppJobOrder>,
    r[4] as List<AppInvoice>,
    r[5] as List<AppSupplier>,
    r[6] as List<AppProduct>,
    staff: staff,
  );
}

/// Önceki içe aktarımların referans haritası (yalnızca bu veri kökü).
Future<Map<String, Map<String, RefEntry>>> loadRefs(MigrationStore store, MigrationContext ctx) async {
  final raw = await store.read('${ctx.migrationRoot}/refs');
  final out = <String, Map<String, RefEntry>>{};
  if (raw is Map) {
    raw.forEach((ns, m) {
      if (m is! Map) return;
      final x = <String, RefEntry>{};
      m.forEach((k, v) {
        if (v is Map) x[k.toString()] = RefEntry(v['id']?.toString() ?? '', v['b']?.toString() ?? '', v['p']?.toString() ?? '');
      });
      out[ns.toString()] = x;
    });
  }
  return out;
}

ExistingSnapshot snapshotFrom(LoadedData d, Map<String, Map<String, RefEntry>> refs) => ExistingSnapshot(
      customers: [for (final c in d.customers) ExistingCustomer(c.id, c.name, c.phone, linked: c.linked)],
      vehicles: [
        for (final v in d.vehicles) ExistingVehicle(v.id, v.ownerId, v.plate, v.vin, label: '${v.brand} ${v.model}'.trim()),
      ],
      suppliers: [for (final s in d.suppliers) ExistingSupplier(s.id, s.name, s.phone)],
      products: [for (final p in d.products) ExistingProduct(p.id, p.name, p.sku, p.barcode)],
      invoiceNumbers: {for (final i in d.invoices) if (i.number.isNotEmpty) textKey(i.number)},
      jobCodes: [for (final j in d.jobs) j.code],
      appointments: [for (final a in d.appointments) ExistingAppointment(a.id, a.customerId, a.start.millisecondsSinceEpoch)],
      staff: [for (final s in d.staff) ExistingStaff(s.id, s.name, phone: s.phone, email: s.email, active: !s.isInactive)],
      refs: refs,
    );

/// Geri alma için "kim kime başvuruyor" dizini.
ReferenceIndex referenceIndexFrom(LoadedData d) {
  final x = ReferenceIndex();
  for (final v in d.vehicles) {
    x.add(v.id, [v.ownerId]);
  }
  for (final a in d.appointments) {
    x.add(a.id, [a.customerId, a.vehicleId]);
  }
  for (final j in d.jobs) {
    x.add(j.id, [j.ownerId, j.vehicleId, j.bookingId]);
  }
  for (final i in d.invoices) {
    x.add(i.id, [i.customerId, i.vehicleId, i.jobOrderId, i.bookingId]);
  }
  for (final p in d.products) {
    x.add(p.id, [p.supplierId]);
  }
  return x;
}

// ───────────────────────── Geçmiş ─────────────────────────

class MigrationBatchInfo {
  MigrationBatchInfo(this.id, this.raw);
  final String id;
  final Map raw;

  int _i(Object? v) => v is num ? v.toInt() : int.tryParse('$v') ?? 0;
  Map _m(Object? v) => v is Map ? v : const {};
  List<String> _l(Object? v) => v is List ? v.map((e) => '$e').toList() : (v is Map ? v.values.map((e) => '$e').toList() : const []);

  int get createdAt => _i(raw['createdAt']);
  int get finishedAt => _i(raw['finishedAt']);
  String get status => raw['status']?.toString() ?? '';
  String get mode => raw['mode']?.toString() ?? 'full';
  String get userName => raw['userName']?.toString() ?? '';
  String get fatal => raw['fatal']?.toString() ?? '';
  List<String> get files => _l(raw['files']);
  List<String> get formats => _l(raw['formats']);
  List<String> get entities => _l(raw['entities']);
  int total(String k) => _i(_m(raw['totals'])[k]);
  Map<String, Map<String, int>> get perEntity => {
        for (final e in _m(raw['perEntity']).entries) '${e.key}': {for (final x in _m(e.value).entries) '${x.key}': _i(x.value)},
      };
  Map<String, Map<String, int>> get perFile => {
        for (final e in _m(raw['perFile']).entries) '${e.key}': {for (final x in _m(e.value).entries) '${x.key}': _i(x.value)},
      };
  Map get rollback => _m(raw['rollback']);

  /// "running" kaldı ama 30 dk'dır bitmedi → yarıda kesilmiş (sekme kapandı vb.).
  bool get interrupted => status == 'running' && DateTime.now().millisecondsSinceEpoch - createdAt > 30 * 60 * 1000;

  String get statusLabel => interrupted
      ? 'Interrupted'
      : switch (status) {
          'running' => 'Running',
          'completed' => 'Completed',
          'completed_with_issues' => 'Completed with skipped rows',
          'partial' => 'Partially imported',
          'failed' => 'Failed',
          'rolled_back' => 'Rolled back',
          'partially_rolled_back' => 'Partially rolled back',
          _ => status,
        };

  bool get canRollBack => status != 'rolled_back' && status != 'running' || interrupted;
}

final migrationBatchesProvider = StreamProvider<List<MigrationBatchInfo>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const []);
  final root = ref.watch(dataRootProvider);
  return FirebaseDatabase.instance.ref('$root/migration/batches').orderByChild('createdAt').limitToLast(100).onValue.map((e) {
    final v = e.snapshot.value;
    final out = <MigrationBatchInfo>[];
    if (v is Map) {
      v.forEach((k, x) {
        if (x is Map) out.add(MigrationBatchInfo(k.toString(), x));
      });
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  });
});

/// Bir partinin hata/uyarı günlüğü (kişisel veri yok: dosya, konum, alan, kod).
Future<List<Map<String, String>>> loadBatchErrors(MigrationStore store, MigrationContext ctx, String batchId) async {
  final raw = await store.read('${ctx.migrationRoot}/errors/$batchId');
  final out = <Map<String, String>>[];
  void addAll(Object? part) {
    final items = part is List ? part : (part is Map ? part.values.toList() : const []);
    for (final it in items) {
      if (it is Map) out.add({for (final e in it.entries) '${e.key}': '${e.value ?? ''}'});
    }
  }

  if (raw is Map) {
    final keys = raw.keys.map((k) => '$k').toList()..sort((a, b) => (int.tryParse(a.substring(1)) ?? 0).compareTo(int.tryParse(b.substring(1)) ?? 0));
    for (final k in keys) {
      addAll(raw[k]);
    }
  } else if (raw is List) {
    for (final p in raw) {
      addAll(p);
    }
  }
  return out;
}

// ───────────────────────── Profiller ─────────────────────────

/// Profiller işletme düzeyindedir (tüm şubeler aynı eski sistemi kullanır).
final mappingProfilesProvider = StreamProvider<List<MappingProfile>>((ref) {
  final mid = ref.watch(currentMerchantIdProvider);
  if (mid.isEmpty) return Stream.value(const []);
  return FirebaseDatabase.instance.ref('merchants/$mid/migration/profiles').onValue.map((e) {
    final v = e.snapshot.value;
    final out = <MappingProfile>[];
    if (v is Map) {
      v.forEach((k, x) {
        final p = MappingProfile.fromJson(k.toString(), x);
        if (p != null) out.add(p);
      });
    }
    out.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return out;
  });
});

class ProfileRepository {
  ProfileRepository(this.store, this.merchantId);
  final MigrationStore store;
  final String merchantId;
  String get _base => 'merchants/$merchantId/migration/profiles';

  Future<MappingProfile> save(DatasetPlan plan, String name, {MappingProfile? replace}) async {
    final id = replace?.id ?? store.newKey();
    final p = profileFromPlan(plan, id: id, name: name.trim().isEmpty ? 'Profile' : name.trim(), now: DateTime.now().millisecondsSinceEpoch, previous: replace);
    await store.update({'$_base/$id': p.toJson()});
    return p;
  }

  Future<void> markUsed(Iterable<MappingProfile> used) async {
    if (used.isEmpty) return;
    await store.update({for (final p in used) '$_base/${p.id}/uses': p.uses + 1});
  }

  Future<void> delete(String id) => store.update({'$_base/$id': null});
}
