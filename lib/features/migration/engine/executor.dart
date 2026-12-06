// lib/features/migration/engine/executor.dart
//
// İçe aktarma yürütücüsü ve güvenli geri alma.
//
// Yazım yolları mevcut REVLINE veri katmanıyla birebir aynıdır (provider1.dart / customers_page.dart):
//   Ana şube müşterisi  customers/{id}  + merchants/{mid}/memberIndex/{id}
//   Şube müşterisi      merchants/{mid}/branchData/{bid}/customers/{id}   (yerel şube kaydı modeli)
//   Araç                {müşteri kökü}/vehicles/{vid}
//   Tedarikçi / stok    {kök}/suppliers/{id}, {kök}/inventory/{id}
//   Randevu             {kök}/bookings/{id}  (+ ileri tarihli aktifse merchants/{mid}/busy/{id})
//   İş emri / geçmiş    {kök}/jobOrders/{id}   (kod: {kök}/counters/jobOrders)
//   Fatura              {kök}/invoices/{id}     (numara: {kök}/counters/invoices)
// Taşıma meta verisi:   {kök}/migration/{batches|manifests|refs|archive|errors}
//
// Güvenceler:
//  - Kimlikler ve sayaç numaraları yazımdan ÖNCE atanır → ağ hatasında yeniden deneme aynı yollara
//    aynı veriyi yazar (çift kayıt oluşmaz).
//  - Her parça (kayıtlar + refs + manifest + arşiv) tek atomik çok-yollu güncellemedir.
//  - Mevcut hiçbir kayıt güncellenmez veya silinmez; yalnızca yeni düğümler oluşturulur.
//  - Merchant / şube kimliği dosyadan asla okunmaz; [MigrationContext] oturumdan gelir.

import 'dart:async';

import 'normalize.dart';
import 'plan.dart';
import 'schema.dart';
import 'source.dart';
import 'store.dart';

class MigrationContext {
  MigrationContext({
    required this.merchantId,
    this.branchId,
    required this.userUid,
    this.userName = '',
    this.centerBranchId = '',
    this.invoicePrefix = 'INV',
    this.seller = const {},
    this.invoiceAccent = '#1F2937',
    this.showLogo = true,
    this.showSignatures = true,
    this.terms = '',
    this.footer = '',
    this.paymentInstructions = '',
  }) {
    if (merchantId.isEmpty || merchantId.contains('/')) throw StateError('No authenticated merchant session.');
    if (branchId != null && branchId!.contains('/')) throw StateError('Invalid branch.');
  }

  final String merchantId;
  final String? branchId;
  final String userUid;
  final String userName;
  final String centerBranchId;
  final String invoicePrefix;
  final Map<String, String> seller;
  final String invoiceAccent;
  final bool showLogo;
  final bool showSignatures;
  final String terms;
  final String footer;
  final String paymentInstructions;

  bool get isBranch => branchId != null && branchId!.isNotEmpty;
  String get dataRoot => isBranch ? 'merchants/$merchantId/branchData/$branchId' : 'merchants/$merchantId';
  String get migrationRoot => '$dataRoot/migration';
}

class ExecOptions {
  ExecOptions({this.creditLoyaltyForInvoices = false, this.mode = 'full', this.profileIds = const []});

  /// false (varsayılan): geçmiş faturalar sadakat puanı / harcama üretmez (müşteri bakiyesi müşteri
  /// dosyasından gelir). true: REVLINE normal kuralıyla ödenen faturalara puan verir.
  final bool creditLoyaltyForInvoices;
  final String mode;
  final List<String> profileIds;
}

enum RecordOutcome { created, alreadyImported, usedExisting, failed, skipped }

class RecordResult {
  RecordResult(this.record, this.outcome, [this.message = '']);
  final StagedRecord record;
  final RecordOutcome outcome;
  final String message;
}

class MigrationProgress {
  const MigrationProgress(this.phase, this.done, this.total, {this.entity});
  final String phase;
  final int done;
  final int total;
  final MEntity? entity;
  double get fraction => total == 0 ? 0 : done / total;
}

class BatchResult {
  BatchResult(this.batchId, this.results, this.status, {this.fatal});
  final String batchId;
  final List<RecordResult> results;
  final String status;
  final String? fatal;

  int count(RecordOutcome o) => results.where((r) => r.outcome == o).length;
  Map<MEntity, Map<RecordOutcome, int>> get byEntity {
    final out = <MEntity, Map<RecordOutcome, int>>{};
    for (final r in results) {
      final m = out.putIfAbsent(r.record.entity, () => {});
      m[r.outcome] = (m[r.outcome] ?? 0) + 1;
    }
    return out;
  }
}

/// Bir varlığın parmak izinden hariç tutulan, ayrıca izlenen alt düğümleri.
Set<String> fingerprintExcludes(MEntity e) => e == MEntity.customers ? {'vehicles'} : const {};

const _order = [
  MEntity.customers,
  MEntity.vehicles,
  MEntity.suppliers,
  MEntity.inventory,
  MEntity.appointments,
  MEntity.jobOrders,
  MEntity.serviceHistory,
  MEntity.invoices,
];

/// Geçmiş faturaların puan üretmemesi için fatura başına sabitlenen kazanç oranı (bkz. ExecOptions).
const double kNoLoyaltyEarnRate = 1e12;

class MigrationExecutor {
  MigrationExecutor(this.store, this.ctx, {this.retryDelays = const [Duration(seconds: 1), Duration(seconds: 3), Duration(seconds: 6)]});
  final MigrationStore store;
  final MigrationContext ctx;
  final List<Duration> retryDelays;

  /// Aynı oturumdaki yeniden denemelerde aynı kimlik ve numaralar kullanılır.
  final Map<String, String> _assignedIds = {};
  final Map<String, String> _assignedCodes = {};
  String? _batchId;

  String get batchId => _batchId ??= 'mb${DateTime.now().millisecondsSinceEpoch}${store.newKey().replaceAll(RegExp(r'[^A-Za-z0-9]'), '').substring(0, 6)}';

  /// Planı uygular. [existing] sayaç tabanları ve mevcut müşteri bilgileri içindir.
  Future<BatchResult> run(
    MigrationAnalysis analysis,
    ExistingSnapshot existing, {
    ExecOptions? options,
    required List<String> fileNames,
    void Function(MigrationProgress p)? onProgress,
  }) async {
    final opt = options ?? ExecOptions();
    final root = ctx.dataRoot;
    final mig = ctx.migrationRoot;
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = batchId;
    final results = <RecordResult>[];
    final exCust = {for (final c in existing.customers) c.id: c};
    final exVeh = {for (final v in existing.vehicles) v.id: v};

    final toWrite = <StagedRecord>[
      for (final e in _order) ...analysis.records.where((r) => r.entity == e && r.decision == Decision.create),
    ];
    for (final r in analysis.records.where((r) => r.entity != MEntity.invoiceLines && r.decision == Decision.useExisting)) {
      results.add(RecordResult(r, r.duplicate?.definitive == true ? RecordOutcome.alreadyImported : RecordOutcome.usedExisting, r.decisionReason));
    }
    for (final r in analysis.records.where((r) => r.entity != MEntity.invoiceLines && (r.decision == Decision.blocked || r.decision == Decision.needsReview))) {
      results.add(RecordResult(r, RecordOutcome.skipped, r.decisionReason));
    }

    final entities = toWrite.map((r) => r.entity).toSet();
    final fileFormats = analysis.records.map((r) => r.plan.ds.format.name).toSet().toList();
    final batchBase = <String, Object?>{
      'id': id,
      'merchantId': ctx.merchantId,
      'branchId': ctx.branchId ?? '',
      'userUid': ctx.userUid,
      'userName': ctx.userName,
      'createdAt': now,
      'mode': opt.mode,
      'files': fileNames,
      'formats': fileFormats,
      'entities': [for (final e in entities) e.name],
      'profiles': opt.profileIds,
      'totalSource': analysis.records.where((r) => r.entity != MEntity.invoiceLines).length,
      'status': 'running',
    };
    try {
      await _withRetry(() => store.update({'$mig/batches/$id': batchBase}));
    } catch (e) {
      return BatchResult(id, results, 'failed',
          fatal: isPermissionError(e)
              ? 'The database refused the import (permission denied). Nothing was written.'
              : 'Could not start the import: network problem. Nothing was written. Check your connection and try again.');
    }

    // 1) Zaten içe aktarılmış mı? (başka sekme / önceki oturum) — refs tazelenir.
    onProgress?.call(const MigrationProgress('Checking earlier imports', 0, 1));
    final freshRefs = <String, Map<String, RefEntry>>{};
    for (final ns in toWrite.map((r) => refNamespace(r.entity)).toSet()) {
      final raw = await _withRetry(() => store.read('$mig/refs/$ns'));
      final m = <String, RefEntry>{};
      if (raw is Map) {
        raw.forEach((k, v) {
          if (v is Map) m[k.toString()] = RefEntry(v['id']?.toString() ?? '', v['b']?.toString() ?? '', v['p']?.toString() ?? '');
        });
      }
      freshRefs[ns] = m;
    }
    final already = <StagedRecord, RefEntry>{};
    for (final r in toWrite) {
      final ref = freshRefs[refNamespace(r.entity)]?[r.key];
      if (ref != null && ref.id.isNotEmpty && ref.batchId != id) already[r] = ref;
    }

    // 2) Kimlikler, yollar, kodlar
    String newIdFor(StagedRecord r) => _assignedIds.putIfAbsent(r.uid, () {
          final ref = freshRefs[refNamespace(r.entity)]?[r.key];
          if (ref != null && ref.batchId == id && ref.id.isNotEmpty) return ref.id; // bu partide yazılmış
          return store.newKey();
        });
    for (final r in toWrite) {
      final a = already[r];
      r.newId = a?.id ?? newIdFor(r);
    }

    final jobs = toWrite.where((r) => (r.entity == MEntity.jobOrders || r.entity == MEntity.serviceHistory) && !already.containsKey(r)).toList();
    final needCode = jobs.where((r) => !_assignedCodes.containsKey(r.uid)).toList();
    if (needCode.isNotEmpty) {
      var maxCode = 0;
      for (final c in existing.jobCodes) {
        final m = RegExp(r'(\d+)$').firstMatch(c);
        if (m != null) maxCode = maxCode > int.parse(m[1]!) ? maxCode : int.parse(m[1]!);
      }
      final first = await _withRetry(() => store.reserveCounter('$root/counters/jobOrders', needCode.length, floor: maxCode));
      for (var i = 0; i < needCode.length; i++) {
        _assignedCodes[needCode[i].uid] = 'JO-${(first + i).toString().padLeft(4, '0')}';
      }
    }
    final invoices = toWrite.where((r) => r.entity == MEntity.invoices && !already.containsKey(r)).toList();
    final usedNumbers = <String>{...existing.invoiceNumbers};
    final needNumber = <StagedRecord>[];
    for (final r in invoices) {
      if (_assignedCodes.containsKey(r.uid)) {
        usedNumbers.add(_assignedCodes[r.uid]!);
        continue;
      }
      final n = r.text('number').trim();
      if (n.isNotEmpty && !usedNumbers.contains(n)) {
        _assignedCodes[r.uid] = n;
        usedNumbers.add(n);
      } else {
        if (n.isNotEmpty) r.warn('renumbered', 'Invoice number "$n" was already used — REVLINE gave it a new number.');
        needNumber.add(r);
      }
    }
    if (needNumber.isNotEmpty) {
      var maxNo = 0;
      for (final n in usedNumbers) {
        if (!n.startsWith('${ctx.invoicePrefix}-')) continue;
        final m = RegExp(r'(\d+)$').firstMatch(n);
        if (m != null) maxNo = maxNo > int.parse(m[1]!) ? maxNo : int.parse(m[1]!);
      }
      final first = await _withRetry(() => store.reserveCounter('$root/counters/invoices', needNumber.length, floor: maxNo));
      for (var i = 0; i < needNumber.length; i++) {
        _assignedCodes[needNumber[i].uid] = '${ctx.invoicePrefix}-${(first + i).toString().padLeft(4, '0')}';
      }
    }

    // Faturayla bağlanan, bu partide oluşturulan iş emirleri: bağlantı iş emri yazılırken eklenir.
    final jobInvoice = <StagedRecord, StagedRecord>{};
    for (final inv in invoices) {
      final j = inv.links[MEntity.jobOrders]?.staged;
      if (j != null && j.decision == Decision.create && !already.containsKey(j) && !jobInvoice.containsKey(j)) jobInvoice[j] = inv;
    }
    // Araç son servis tarihi: dosyada yoksa bağlı teslim edilmiş işlerin en yenisi.
    final lastServiceOf = <StagedRecord, int>{};
    for (final j in jobs) {
      final v = j.links[MEntity.vehicles]?.staged;
      if (v == null || jobStage(j) != 'delivered') continue;
      final at = _jobDates(j, now).closed;
      if (at > (lastServiceOf[v] ?? 0)) lastServiceOf[v] = at;
    }

    // 3) Yazım
    final failed = <StagedRecord>{};
    String? fatal;
    var done = 0;
    final total = toWrite.length;

    for (final r in already.keys) {
      results.add(RecordResult(r, RecordOutcome.alreadyImported, 'Already imported in batch ${shortBatch(already[r]!.batchId)}.'));
      done++;
    }

    for (final e in _order) {
      final group = toWrite.where((r) => r.entity == e && !already.containsKey(r)).toList();
      for (var i = 0; i < group.length; i += MigrationLimits.writeChunk) {
        final chunk = group.sublist(i, i + MigrationLimits.writeChunk > group.length ? group.length : i + MigrationLimits.writeChunk);
        final updates = <String, Object?>{};
        final written = <StagedRecord>[];
        for (final r in chunk) {
          if (fatal != null) {
            results.add(RecordResult(r, RecordOutcome.failed, fatal));
            failed.add(r);
            continue;
          }
          final dep = _failedDependency(r, failed);
          if (dep != null) {
            results.add(RecordResult(r, RecordOutcome.failed, 'Not imported because the linked ${dep.entity.singular} (${dep.src.location}) failed.'));
            failed.add(r);
            continue;
          }
          final built = _build(r, now, exCust, exVeh, jobInvoice, lastServiceOf, opt);
          if (built == null) {
            results.add(RecordResult(r, RecordOutcome.failed, r.decisionReason.isEmpty ? 'Could not build the record.' : r.decisionReason));
            failed.add(r);
            continue;
          }
          r.path = built.path;
          updates[built.path] = built.payload;
          updates.addAll(built.aux);
          updates['$mig/refs/${refNamespace(r.entity)}/${r.key}'] = {'id': r.newId, 'b': id, 'p': built.path};
          updates['$mig/manifests/$id/${r.newId}'] = {
            'e': r.entity.name,
            'p': built.path,
            if (built.aux.isNotEmpty) 'a': built.aux.keys.toList(),
            'f': fingerprint(built.payload, exclude: fingerprintExcludes(r.entity)),
            if (built.refs.isNotEmpty) 'r': built.refs,
            'k': r.key,
            'ns': refNamespace(r.entity),
            'at': now,
          };
          if (r.extras.isNotEmpty) {
            updates['$mig/archive/$id/${r.newId}'] = {
              'e': r.entity.name,
              'file': r.plan.ds.fileName,
              'src': r.plan.ds.label,
              'loc': r.src.location,
              'fields': [
                for (final x in r.extras.entries) {'k': x.key, 'v': _archiveValue(x.value)},
              ],
            };
          }
          written.add(r);
        }
        if (written.isEmpty) continue;
        try {
          await _withRetry(() => store.update(updates));
          for (final r in written) {
            results.add(RecordResult(r, RecordOutcome.created));
          }
        } catch (err) {
          final msg = isPermissionError(err)
              ? 'Permission denied by the database. The remaining records were not written.'
              : 'Network error after ${retryDelays.length + 1} attempts. Run the import again — records already written are detected and not duplicated.';
          if (isPermissionError(err)) fatal = msg;
          for (final r in written) {
            results.add(RecordResult(r, RecordOutcome.failed, msg));
            failed.add(r);
          }
        }
        done += chunk.length;
        onProgress?.call(MigrationProgress('Importing ${e.label.toLowerCase()}', done, total, entity: e));
      }
    }

    // 4) Parti kaydı ve hata günlüğü (kişisel veri içermez: konum + kod + alan)
    final res = BatchResult(id, results, '');
    final created = res.count(RecordOutcome.created);
    final failedN = res.count(RecordOutcome.failed);
    final skipped = res.count(RecordOutcome.skipped);
    final status = fatal != null && created == 0
        ? 'failed'
        : failedN > 0
            ? 'partial'
            : (skipped > 0 ? 'completed_with_issues' : 'completed');
    final perEntity = <String, Object?>{};
    res.byEntity.forEach((e, m) {
      perEntity[e.name] = {for (final o in m.entries) o.key.name: o.value};
    });
    final perFile = <String, Map<String, int>>{};
    for (final r in results) {
      final f = perFile.putIfAbsent(_safeKey(r.record.plan.ds.fileName), () => {});
      f[r.outcome.name] = (f[r.outcome.name] ?? 0) + 1;
    }
    final errors = <Map<String, Object?>>[];
    for (final r in analysis.records) {
      for (final i in r.issues) {
        if (errors.length >= 2000) break;
        errors.add({'file': r.plan.ds.fileName, 'src': r.plan.ds.label, 'loc': r.src.location, 'e': r.entity.name, 'sev': i.severity.name, 'code': i.code, 'field': i.field});
      }
    }
    for (final r in results.where((x) => x.outcome == RecordOutcome.failed)) {
      if (errors.length >= 2000) break;
      errors.add({'file': r.record.plan.ds.fileName, 'src': r.record.plan.ds.label, 'loc': r.record.src.location, 'e': r.record.entity.name, 'sev': 'error', 'code': 'write_failed', 'field': ''});
    }
    final finish = <String, Object?>{
      '$mig/batches/$id/status': status,
      '$mig/batches/$id/finishedAt': DateTime.now().millisecondsSinceEpoch,
      '$mig/batches/$id/totals': {
        'created': created,
        'failed': failedN,
        'skipped': skipped,
        'alreadyImported': res.count(RecordOutcome.alreadyImported),
        'usedExisting': res.count(RecordOutcome.usedExisting),
        'warnings': analysis.records.fold<int>(0, (s, r) => s + r.issues.where((i) => i.severity == Severity.warning).length),
        'unmappedFields': analysis.unmapped.length,
      },
      '$mig/batches/$id/perEntity': perEntity,
      '$mig/batches/$id/perFile': perFile,
      '$mig/batches/$id/fatal': ?fatal,
    };
    for (var i = 0; i < errors.length; i += 400) {
      final part = errors.sublist(i, i + 400 > errors.length ? errors.length : i + 400);
      finish['$mig/errors/$id/c${i ~/ 400}'] = part;
    }
    try {
      await _withRetry(() => store.update(finish));
    } catch (_) {
      // Parti özeti yazılamadıysa kayıtlar yine de manifest + refs ile izlenebilir.
    }
    onProgress?.call(MigrationProgress('Finished', total, total));
    return BatchResult(id, results, status, fatal: fatal);
  }

  StagedRecord? _failedDependency(StagedRecord r, Set<StagedRecord> failed) {
    for (final l in r.links.values) {
      final s = l.staged;
      if (s != null && failed.contains(s)) return s;
    }
    return null;
  }

  Future<T> _withRetry<T>(Future<T> Function() f) async {
    for (var attempt = 0;; attempt++) {
      try {
        return await f();
      } catch (e) {
        if (isPermissionError(e) || attempt >= retryDelays.length) rethrow;
        await Future<void>.delayed(retryDelays[attempt]);
      }
    }
  }

  // ───────────────────────── Bağlantı çözümü ─────────────────────────

  /// Bağlantının hedef REVLINE kimliği (planda oluşturulan, kullanılan mevcut, ya da mevcut kayıt).
  String? _idOf(Link? l) {
    if (l == null) return null;
    if (l.existingId != null) return l.existingId;
    final s = l.staged!;
    if (s.decision == Decision.create) return s.newId;
    if (s.decision == Decision.useExisting) return s.duplicate?.existingId;
    return null;
  }

  ({String name, String phone, String email}) _customerInfo(Link? l, Map<String, ExistingCustomer> exCust) {
    if (l == null) return (name: '', phone: '', email: '');
    final s = l.staged;
    if (s != null && s.decision == Decision.create) return (name: s.text('name'), phone: s.text('phone'), email: s.text('email'));
    final c = exCust[_idOf(l)];
    if (c != null) return (name: c.name, phone: c.phone, email: '');
    if (s != null) return (name: s.text('name'), phone: s.text('phone'), email: s.text('email'));
    return (name: '', phone: '', email: '');
  }

  /// Müşterinin kayıt kökü (araç yolu için): ana şube customers/{id}; şubede yerel kayıt veya bağlıysa customers/{id}.
  String? _customerBase(Link? l, Map<String, ExistingCustomer> exCust) {
    final cid = _idOf(l);
    if (cid == null || cid.isEmpty) return null;
    if (!ctx.isBranch) return 'customers/$cid';
    final staged = l!.staged;
    if (staged != null && staged.decision == Decision.create) return '${ctx.dataRoot}/customers/$cid';
    final linked = l.existingId != null ? l.existingLinked : (exCust[cid]?.linked ?? false);
    return linked ? 'customers/$cid' : '${ctx.dataRoot}/customers/$cid';
  }

  ({String label, String plate}) _vehicleInfo(Link? l, Map<String, ExistingVehicle> exVeh) {
    if (l == null) return (label: '', plate: '');
    final s = l.staged;
    if (s != null) {
      final y = s.values['year'];
      return (label: '${s.text('brand')} ${s.text('model')}${y is int ? ' ($y)' : ''}'.trim(), plate: s.text('plate'));
    }
    final v = exVeh[l.existingId];
    return (label: v?.label ?? '', plate: v?.plate ?? '');
  }

  ({int created, int closed, int stageChanged}) _jobDates(StagedRecord r, int now) {
    int ms(String k) => r.values[k] is DateTime ? (r.values[k] as DateTime).millisecondsSinceEpoch : 0;
    if (r.entity == MEntity.serviceHistory) {
      final d = ms('service_date');
      final at = d > 0 ? d : now;
      return (created: at, closed: at, stageChanged: at);
    }
    final created = ms('check_in_date') > 0 ? ms('check_in_date') : now;
    final delivered = ms('delivered_at');
    final completed = ms('completed_at');
    final stage = jobStage(r);
    final closed = stage == 'delivered' ? (delivered > 0 ? delivered : (completed > 0 ? completed : created)) : 0;
    final changed = closed > 0 ? closed : (completed > 0 ? completed : created);
    return (created: created, closed: closed, stageChanged: changed);
  }

  // ───────────────────────── Kayıt oluşturucular ─────────────────────────

  _Built? _build(
    StagedRecord r,
    int now,
    Map<String, ExistingCustomer> exCust,
    Map<String, ExistingVehicle> exVeh,
    Map<StagedRecord, StagedRecord> jobInvoice,
    Map<StagedRecord, int> lastServiceOf,
    ExecOptions opt,
  ) {
    final id = r.newId!;
    final root = ctx.dataRoot;
    final mid = ctx.merchantId;
    final meta = <String, Object?>{
      'importBatchId': batchId,
      'importedAt': now,
      if (r.externalId != null) 'importRef': r.externalId,
    };
    int? ms(String k) => r.values[k] is DateTime ? (r.values[k] as DateTime).millisecondsSinceEpoch : null;
    num? n(String k) => r.values[k] is num ? r.values[k] as num : null;
    String t(String k) => r.text(k);

    switch (r.entity) {
      case MEntity.customers:
        final name = t('name');
        final phone = t('phone');
        final email = t('email');
        final points = (n('loyalty_points') ?? 0).toInt();
        final tier = t('tier').isEmpty ? 'Bronze' : t('tier');
        final joined = ms('joined_at') ?? now;
        final aux = <String, Object?>{};
        if (points > 0) {
          final lk = store.newKey();
          aux['$root/loyaltyLog/$lk'] = {
            'customerId': id,
            'customerName': name,
            'delta': points,
            'reason': 'Opening balance (import)',
            'type': 'adjust',
            'balanceAfter': points,
            'at': now,
          };
        }
        final profile = {'name': name, 'phone': phone, if (email.isNotEmpty) 'email': email};
        final loyalty = <String, Object?>{
          'joinedAt': joined,
          'loyaltyPoints': points,
          'tier': tier,
          if (r.values.containsKey('tier')) 'tierManual': true,
          'totalSpend': (n('total_spend') ?? 0).toDouble(),
          'visits': (n('visits') ?? 0).toInt(),
          if (ms('last_visit') != null) 'lastVisit': ms('last_visit'),
          if (t('notes').isNotEmpty) 'notes': t('notes'),
        };
        if (!ctx.isBranch) {
          aux['merchants/$mid/memberIndex/$id'] = true;
          return _Built('customers/$id', {
            'profile': profile,
            'connectedMerchants': {mid: true},
            'merchants': {mid: loyalty},
            'source': 'import',
            'createdAt': now,
            ...meta,
          }, aux);
        }
        return _Built('$root/customers/$id', {
          'id': id,
          'ownerId': id,
          'name': name,
          'phone': phone,
          'email': email,
          'profile': profile,
          ...loyalty,
          'source': 'import',
          'createdAt': now,
          ...meta,
        }, aux);

      case MEntity.vehicles:
        final cl = r.links[MEntity.customers];
        final base = _customerBase(cl, exCust);
        final ownerId = _idOf(cl);
        if (base == null || ownerId == null) {
          r.decisionReason = 'The owner could not be resolved.';
          return null;
        }
        final brand = t('brand');
        final ls = ms('last_service') ?? lastServiceOf[r];
        return _Built('$base/vehicles/$id', {
          'id': id,
          'ownerId': ownerId,
          'ownerName': _customerInfo(cl, exCust).name,
          'brand': brand,
          'make': brand,
          'model': t('model'),
          'year': (n('year') ?? 0).toInt(),
          'color': t('color'),
          'plate': t('plate'),
          'vin': t('vin'),
          'mileage': (n('mileage') ?? 0).toInt(),
          'status': 'Ready',
          'nextServiceKm': (n('next_service_km') ?? 0).toInt(),
          'lastService': ?ls,
          'createdAt': now,
          'updatedAt': now,
          ...meta,
        }, const {}, refs: [ownerId]);

      case MEntity.suppliers:
        return _Built('$root/suppliers/$id', {
          'name': t('name'),
          'category': t('category'),
          'city': t('city'),
          'address': t('address'),
          'contactName': t('contact_name'),
          'phone': t('phone'),
          'email': t('email'),
          'products': r.values['products'] is List ? r.values['products'] : const <String>[],
          'paymentTerms': (n('payment_terms') ?? 30).toInt(),
          'leadTimeDays': (n('lead_time_days') ?? 3).toInt(),
          'openingBalance': (n('opening_balance') ?? 0).toDouble(),
          'rating': (n('rating') ?? 0).toDouble(),
          'notes': t('notes'),
          'favorite': false,
          'active': r.values['active'] is bool ? r.values['active'] : true,
          'lastOrderAt': 0,
          'createdAt': now,
          ...meta,
        }, const {});

      case MEntity.inventory:
        final sl = r.links[MEntity.suppliers];
        final supplierId = _idOf(sl) ?? '';
        final supplierName = sl?.staged?.text('name') ?? t('supplier_name');
        final stock = (n('stock') ?? 0).toDouble();
        final mv = store.newKey();
        return _Built('$root/inventory/$id', {
          'name': t('name'),
          'sku': t('sku'),
          'barcode': t('barcode'),
          'brand': t('brand'),
          'category': t('category').isEmpty ? 'General' : t('category'),
          'unit': t('unit').isEmpty ? 'pcs' : t('unit'),
          'description': t('description'),
          'stock': stock,
          'reorderPoint': (n('reorder_point') ?? 0).toDouble(),
          'maxStock': (n('max_stock') ?? 0).toDouble(),
          'costPrice': (n('cost_price') ?? 0).toDouble(),
          'sellPrice': (n('sell_price') ?? 0).toDouble(),
          'location': t('location'),
          'supplierId': supplierId,
          'supplierName': supplierName,
          'compatible': r.values['compatible'] is List ? r.values['compatible'] : const <String>[],
          'notes': t('notes'),
          'active': r.values['active'] is bool ? r.values['active'] : true,
          'createdAt': now,
          'updatedAt': now,
          'lastRestockedAt': stock > 0 ? now : 0,
          if (stock > 0)
            'movements': {
              mv: {'type': 'in', 'qty': stock, 'note': 'Opening stock (import)', 'ref': 'import:$batchId', 'at': now},
            },
          ...meta,
        }, const {}, refs: [if (supplierId.isNotEmpty) supplierId]);

      case MEntity.appointments:
        final cl = r.links[MEntity.customers];
        final cid = _idOf(cl);
        final start = appointmentStart(r);
        if (cid == null || start == null) {
          r.decisionReason = 'Customer or date missing.';
          return null;
        }
        final ci = _customerInfo(cl, exCust);
        final vl = r.links[MEntity.vehicles];
        final vi = _vehicleInfo(vl, exVeh);
        final dur = (n('duration_minutes') ?? 60).toInt();
        final s = start.millisecondsSinceEpoch;
        final status = t('status').isEmpty ? 'confirmed' : t('status');
        final branch = ctx.isBranch ? ctx.branchId! : ctx.centerBranchId;
        final aux = <String, Object?>{};
        if ((status == 'pending' || status == 'confirmed') && s > now) {
          aux['merchants/$mid/busy/$id'] = {'start': s, 'end': s + (dur > 0 ? dur : 60) * 60000, 'branch': branch};
        }
        return _Built('$root/bookings/$id', {
          'customerId': cid,
          'customerName': t('customer_name').isEmpty ? ci.name : t('customer_name'),
          'customerPhone': t('customer_phone').isEmpty ? ci.phone : t('customer_phone'),
          'vehicleId': _idOf(vl) ?? '',
          'vehicleLabel': vi.label,
          'plate': t('plate').isEmpty ? vi.plate : t('plate'),
          'serviceName': t('service').isEmpty ? 'Service' : t('service'),
          'start': s,
          'durationMinutes': dur > 0 ? dur : 60,
          'price': (n('price') ?? 0).toDouble(),
          'technician': t('technician'),
          'staffId': ?r.staffId,
          'staffName': ?r.staffName,
          'notes': t('notes'),
          'status': status,
          'source': 'import',
          if (branch.isNotEmpty) 'branchId': branch,
          'createdAt': ms('created_at') ?? now,
          ...meta,
        }, aux, refs: [cid, if (_idOf(vl) != null) _idOf(vl)!]);

      case MEntity.jobOrders:
      case MEntity.serviceHistory:
        final cl = r.links[MEntity.customers];
        final cid = _idOf(cl) ?? '';
        if (cid.isEmpty) {
          r.decisionReason = 'Customer could not be resolved.';
          return null;
        }
        final ci = _customerInfo(cl, exCust);
        final vl = r.links[MEntity.vehicles];
        final vid = _idOf(vl) ?? '';
        final vi = _vehicleInfo(vl, exVeh);
        final stage = jobStage(r);
        final d = _jobDates(r, now);
        final c = jobCosts(r);
        final code = _assignedCodes[r.uid] ?? '';
        final notes = [
          t('notes'),
          if (t('diagnosis').isNotEmpty) 'Diagnosis: ${t('diagnosis')}',
          if (t('customer_notes').isNotEmpty) 'Customer notes: ${t('customer_notes')}',
          if (t('job_number').isNotEmpty) 'Previous system job #: ${t('job_number')}',
        ].where((s) => s.isNotEmpty).join('\n');
        final inv = jobInvoice[r];
        final history = <String, Object?>{
          'h0': {'stage': 'received', 'at': d.created},
          if (stage != 'received') 'h1': {'stage': stage, 'at': d.stageChanged},
        };
        return _Built('$root/jobOrders/$id', {
          'code': code,
          'stage': stage,
          'customerId': cid,
          'ownerId': cid,
          'customerName': t('customer_name').isEmpty ? ci.name : t('customer_name'),
          'customerPhone': t('customer_phone').isEmpty ? ci.phone : t('customer_phone'),
          'vehicleId': vid,
          'vehicleLabel': t('vehicle_label').isEmpty ? vi.label : t('vehicle_label'),
          'plate': t('plate').isEmpty ? vi.plate : t('plate'),
          'bookingId': '',
          'service': t('service').isEmpty ? (r.entity == MEntity.serviceHistory ? 'Service' : 'General service') : t('service'),
          'complaint': t('complaint'),
          'technician': t('technician'),
          'staffId': ?r.staffId,
          'staffName': ?r.staffName,
          'priority': r.values['priority'] == true,
          'waitingParts': false,
          'estimateHours': (n('estimate_hours') ?? 0).toDouble(),
          'laborCost': c.labor,
          'price': c.price,
          'mileageIn': (n('mileage_in') ?? 0).toInt(),
          if (n('mileage_out') != null) 'mileageOut': n('mileage_out')!.toInt(),
          'fuel': 50,
          'branch': '',
          'notes': notes,
          if (c.parts > 0)
            'parts': {
              'p0': {'name': 'Parts (imported)', 'qty': 1, 'unitPrice': c.parts, 'productId': ''},
            },
          'history': history,
          'createdAt': d.created,
          'stageChangedAt': d.stageChanged,
          'closedAt': d.closed,
          if (stage == 'delivered') 'deliveredAt': d.closed,
          // Teslim edilmiş tarihî işler müşteri ziyaretini ikinci kez saymasın.
          'statsRecorded': stage == 'delivered',
          'source': 'import',
          if (inv != null) 'invoiceId': inv.newId,
          if (inv != null) 'invoiceNumber': _assignedCodes[inv.uid] ?? '',
          if (inv != null) 'invoiceLock': '${inv.newId}|$now',
          ...meta,
        }, const {}, refs: [cid, if (vid.isNotEmpty) vid]);

      case MEntity.invoices:
        final cl = r.links[MEntity.customers];
        final cid = _idOf(cl) ?? '';
        final ci = _customerInfo(cl, exCust);
        final vl = r.links[MEntity.vehicles];
        final vid = _idOf(vl) ?? '';
        final vi = _vehicleInfo(vl, exVeh);
        final jl = r.links[MEntity.jobOrders];
        final jid = _idOf(jl) ?? '';
        final jcode = jl?.staged != null ? (_assignedCodes[jl!.staged!.uid] ?? '') : '';
        final a = invoiceAmounts(r);
        final issued = ms('issued_at') ?? now;
        final number = _assignedCodes[r.uid] ?? '';
        final payments = <String, Object?>{};
        if (a.paid > 0) {
          payments[store.newKey()] = {
            'amount': a.paid,
            'method': t('payment_method').isEmpty ? 'cash' : t('payment_method'),
            'at': ms('paid_at') ?? issued,
            'note': 'Imported payment',
            'reference': '',
          };
        }
        return _Built('$root/invoices/$id', {
          'number': number,
          'status': a.status,
          'title': 'INVOICE',
          'customerId': cid,
          'customerName': t('customer_name').isEmpty ? ci.name : t('customer_name'),
          'customerPhone': t('customer_phone').isEmpty ? ci.phone : t('customer_phone'),
          'customerEmail': t('customer_email').isEmpty ? ci.email : t('customer_email'),
          'customerAddress': t('customer_address'),
          'staffId': ?r.staffId,
          'staffName': ?r.staffName,
          'customerTaxId': t('customer_tax_id'),
          'vehicleId': vid,
          'vehicleLabel': t('vehicle_label').isEmpty ? vi.label : t('vehicle_label'),
          'plate': t('plate').isEmpty ? vi.plate : t('plate'),
          'mileage': (n('mileage') ?? 0).toInt(),
          'jobOrderId': jid,
          'jobOrderCode': jcode,
          'bookingId': '',
          'branch': '',
          'issuedAt': issued,
          'dueAt': ms('due_at') ?? 0,
          'lines': a.lines,
          'discountType': a.discountType,
          'discountValue': a.discountValue,
          'taxRate': a.taxRate,
          'subtotal': a.subtotal,
          'discountAmount': a.discountAmount,
          'tax': a.tax,
          'total': a.total,
          'notes': t('notes'),
          'terms': ctx.terms,
          'paymentInstructions': ctx.paymentInstructions,
          'footer': ctx.footer,
          'seller': ctx.seller,
          'accent': ctx.invoiceAccent,
          'showLogo': ctx.showLogo,
          'showVehicle': true,
          'showSignatures': ctx.showSignatures,
          'deductStock': false,
          'stockDeducted': false,
          'source': 'import',
          'createdAt': issued,
          'updatedAt': now,
          if (a.status != 'draft') 'sentAt': issued,
          if (a.status == 'paid') 'paidAt': ms('paid_at') ?? issued,
          if (a.status == 'void') 'voidedAt': issued,
          if (a.status == 'void') 'voidReason': 'Imported as void',
          if (payments.isNotEmpty) 'payments': payments,
          if (opt.creditLoyaltyForInvoices) 'spendTracked': true,
          if (!opt.creditLoyaltyForInvoices) 'loyalty': {'points': 0, 'earnRate': kNoLoyaltyEarnRate, 'customerId': cid, 'imported': true},
          ...meta,
        }, const {}, refs: [if (cid.isNotEmpty) cid, if (vid.isNotEmpty) vid, if (jid.isNotEmpty) jid]);

      case MEntity.invoiceLines:
        return null;
    }
  }
}

class _Built {
  _Built(this.path, this.payload, this.aux, {this.refs = const []});
  final String path;
  final Map<String, Object?> payload;

  /// Kayda ait yardımcı yollar (üye indeksi, slot, sadakat günlüğü) — geri almada birlikte kaldırılır.
  final Map<String, Object?> aux;

  /// Bu kaydın başvurduğu kimlikler (geri alma bağımlılık denetimi).
  final List<String> refs;
}

Object? _archiveValue(Object? v) {
  if (v is DateTime) return v.toIso8601String();
  if (v is num || v is bool || v is String) return v;
  if (v is List) return v.map(_archiveValue).toList();
  return v?.toString();
}

String _safeKey(String s) {
  final k = s.replaceAll(RegExp(r'[.#$\[\]/]'), '_').trim();
  return k.isEmpty ? '_' : k;
}

// ───────────────────────── Geri alma ─────────────────────────

enum RollbackStatus { removable, modified, referenced, dependency, missing, outsideScope }

extension RollbackStatusInfo on RollbackStatus {
  String get label => switch (this) {
        RollbackStatus.removable => 'Will be removed',
        RollbackStatus.modified => 'Kept — changed after import',
        RollbackStatus.referenced => 'Kept — used by newer records',
        RollbackStatus.dependency => 'Kept — a kept record depends on it',
        RollbackStatus.missing => 'Already deleted',
        RollbackStatus.outsideScope => 'Kept — not part of this workspace',
      };
}

class RollbackItem {
  RollbackItem(this.id, this.entity, this.path, this.aux, this.refs, this.fp, this.refKey, this.ns);
  final String id;
  final MEntity entity;
  final String path;
  final List<String> aux;
  final List<String> refs;
  final String fp;
  final String refKey;
  final String ns;
  RollbackStatus status = RollbackStatus.removable;
  String reason = '';
}

class RollbackPlan {
  RollbackPlan(this.batchId, this.items);
  final String batchId;
  final List<RollbackItem> items;
  Iterable<RollbackItem> get removable => items.where((i) => i.status == RollbackStatus.removable);
  Iterable<RollbackItem> get conflicts =>
      items.where((i) => i.status != RollbackStatus.removable && i.status != RollbackStatus.missing);
}

/// Mevcut REVLINE verisinde "kim kime başvuruyor" dizini (sağlayıcılardaki yüklü listelerden).
class ReferenceIndex {
  /// referrerId -> başvurduğu kimlikler
  final Map<String, Set<String>> _refs = {};

  void add(String referrerId, Iterable<String> targets) {
    if (referrerId.isEmpty) return;
    final s = _refs.putIfAbsent(referrerId, () => <String>{});
    for (final t in targets) {
      if (t.isNotEmpty) s.add(t);
    }
  }

  /// [target] kimliğine, [except] dışındaki hangi kayıtlar başvuruyor?
  List<String> referrersOf(String target, Set<String> except) =>
      [for (final e in _refs.entries) if (!except.contains(e.key) && e.value.contains(target)) e.key];
}

class RollbackService {
  RollbackService(this.store, this.ctx);
  final MigrationStore store;
  final MigrationContext ctx;

  bool _inScope(String path) {
    final mid = ctx.merchantId;
    final root = ctx.dataRoot;
    if (path.startsWith('$root/')) return path.split('/').length > root.split('/').length + 1;
    if (!ctx.isBranch && RegExp(r'^customers/[^/]+(/vehicles/[^/]+)?$').hasMatch(path)) return true;
    if (ctx.isBranch && RegExp(r'^customers/[^/]+/vehicles/[^/]+$').hasMatch(path)) return true;
    if (RegExp('^merchants/${RegExp.escape(mid)}/(memberIndex|busy)/[^/]+\$').hasMatch(path)) return true;
    return false;
  }

  Future<RollbackPlan> analyze(String batchId, ReferenceIndex index) async {
    final raw = await store.read('${ctx.migrationRoot}/manifests/$batchId');
    final items = <RollbackItem>[];
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v is! Map || v['x'] != null) return; // x = zaten geri alındı
        final e = MEntity.values.where((x) => x.name == v['e']).firstOrNull;
        if (e == null) return;
        List<String> strs(Object? o) => o is List ? o.map((x) => x.toString()).toList() : (o is Map ? o.values.map((x) => x.toString()).toList() : const []);
        items.add(RollbackItem(k.toString(), e, v['p']?.toString() ?? '', strs(v['a']), strs(v['r']), v['f']?.toString() ?? '',
            v['k']?.toString() ?? '', v['ns']?.toString() ?? e.name));
      });
    }
    final ids = items.map((i) => i.id).toSet();
    final byId = {for (final i in items) i.id: i};

    for (final it in items) {
      if (!_inScope(it.path) || it.aux.any((a) => !_inScope(a))) {
        it.status = RollbackStatus.outsideScope;
        it.reason = 'This record path is outside your current workspace or branch.';
        continue;
      }
      final cur = await store.read(it.path);
      if (cur == null) {
        it.status = RollbackStatus.missing;
        it.reason = 'It was already deleted.';
        continue;
      }
      if (fingerprint(cur, exclude: fingerprintExcludes(it.entity)) != it.fp) {
        it.status = RollbackStatus.modified;
        it.reason = 'It was edited or used after the import.';
        continue;
      }
      if (it.entity == MEntity.customers && cur is Map) {
        final vs = cur['vehicles'];
        if (vs is Map && vs.keys.any((k) => !ids.contains(k.toString()))) {
          it.status = RollbackStatus.referenced;
          it.reason = 'A vehicle added later belongs to this customer.';
          continue;
        }
      }
      final users = index.referrersOf(it.id, ids);
      if (users.isNotEmpty) {
        it.status = RollbackStatus.referenced;
        it.reason = '${users.length} newer record(s) refer to it (for example job orders, invoices or appointments).';
      }
    }

    // Tutulan bir kaydın başvurduğu kayıt da tutulur (ilişki kopmasın).
    var changed = true;
    while (changed) {
      changed = false;
      for (final it in items) {
        if (it.status == RollbackStatus.removable || it.status == RollbackStatus.missing) continue;
        for (final t in it.refs) {
          final dep = byId[t];
          if (dep != null && dep.status == RollbackStatus.removable) {
            dep.status = RollbackStatus.dependency;
            dep.reason = 'A kept ${it.entity.singular} refers to it.';
            changed = true;
          }
        }
        // Tutulan araç → sahibi müşteri de tutulur
        if (it.entity == MEntity.vehicles) {
          final m = RegExp(r'customers/([^/]+)/vehicles/').firstMatch(it.path);
          final owner = m == null ? null : byId[m[1]];
          if (owner != null && owner.status == RollbackStatus.removable) {
            owner.status = RollbackStatus.dependency;
            owner.reason = 'One of its vehicles is kept.';
            changed = true;
          }
        }
      }
    }
    return RollbackPlan(batchId, items);
  }

  /// Yalnızca bu partinin oluşturduğu ve değişmemiş kayıtları kaldırır. Her kayıt silinmeden hemen
  /// önce yeniden doğrulanır. Özyinelemeli "kör" silme yoktur: yalnızca manifestteki tam yollar.
  Future<({int removed, int kept})> execute(RollbackPlan plan, {void Function(int done, int total)? onProgress}) async {
    final mig = ctx.migrationRoot;
    final now = DateTime.now().millisecondsSinceEpoch;
    final targets = plan.removable.toList();
    var removed = 0;
    // Alt kayıtlar önce (araçlar müşteriden önce), faturalar iş emrinden önce
    const order = [MEntity.invoices, MEntity.jobOrders, MEntity.serviceHistory, MEntity.appointments, MEntity.inventory, MEntity.suppliers, MEntity.vehicles, MEntity.customers];
    targets.sort((a, b) => order.indexOf(a.entity).compareTo(order.indexOf(b.entity)));
    for (var i = 0; i < targets.length; i += 25) {
      final chunk = targets.sublist(i, i + 25 > targets.length ? targets.length : i + 25);
      final updates = <String, Object?>{};
      for (final it in chunk) {
        final cur = await store.read(it.path);
        if (cur == null || fingerprint(cur, exclude: fingerprintExcludes(it.entity)) != it.fp) {
          it.status = cur == null ? RollbackStatus.missing : RollbackStatus.modified;
          it.reason = cur == null ? 'It was already deleted.' : 'It changed while the rollback was running.';
          continue;
        }
        if (it.entity == MEntity.customers && cur is Map) {
          final vs = cur['vehicles'];
          final stillHas = vs is Map && vs.isNotEmpty && vs.keys.any((k) => !targets.any((t) => t.id == k.toString()));
          if (stillHas) {
            it.status = RollbackStatus.referenced;
            it.reason = 'A vehicle added later belongs to this customer.';
            continue;
          }
        }
        updates[it.path] = null;
        for (final a in it.aux) {
          updates[a] = null;
        }
        if (it.refKey.isNotEmpty) updates['$mig/refs/${it.ns}/${it.refKey}'] = null;
        updates['$mig/manifests/${plan.batchId}/${it.id}/x'] = now;
        removed++;
      }
      if (updates.isNotEmpty) await store.update(updates);
      onProgress?.call(i + chunk.length, targets.length);
    }
    final kept = plan.items.where((i) => i.status != RollbackStatus.removable && i.status != RollbackStatus.missing).length;
    await store.update({
      '$mig/batches/${plan.batchId}/status': kept == 0 ? 'rolled_back' : 'partially_rolled_back',
      '$mig/batches/${plan.batchId}/rollback': {'at': now, 'removed': removed, 'kept': kept, 'by': ctx.userUid},
    });
    return (removed: removed, kept: kept);
  }
}

/// Plaka/telefon gibi değerlerin geçmiş özetinde gösterilmemesi için yardımcı (testlerde kullanılır).
bool looksLikePersonalData(String s) => phoneKey(s).length >= 8 || RegExp(r'@').hasMatch(s);
