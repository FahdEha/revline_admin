// Veri Taşıma motoru testleri (saf Dart, VM'de çalışır; Firebase yerine bellek içi depo).
//   flutter test test/migration_engine_test.dart
//
// Tüm veriler sahte test verisidir.

import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/core/i18n/ar_migration.dart';
import 'package:revline_admin/core/i18n/i18n.dart';
import 'package:revline_admin/data/models/model1.dart';
import 'package:revline_admin/features/migration/engine/convert.dart';
import 'package:revline_admin/features/migration/engine/executor.dart';
import 'package:revline_admin/features/migration/engine/exporter.dart';
import 'package:revline_admin/features/migration/engine/mapper.dart';
import 'package:revline_admin/features/migration/engine/normalize.dart';
import 'package:revline_admin/features/migration/engine/parsers.dart';
import 'package:revline_admin/features/migration/engine/plan.dart';
import 'package:revline_admin/features/migration/engine/profiles.dart';
import 'package:revline_admin/features/migration/engine/schema.dart';
import 'package:revline_admin/features/migration/engine/similarity.dart';
import 'package:revline_admin/features/migration/engine/source.dart';
import 'package:revline_admin/features/migration/engine/store.dart';
import 'package:revline_admin/features/migration/ui/migration_kit.dart' show mt, tl;

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));

var _seq = 0;
ParsedFile _parse(String name, String text) => parseSourceFile(name, _b(text), idPrefix: 't${_seq++}');

/// Sihirbazın yaptığı gibi: varlık tahmini + öneriler + önerilerin onaylanması.
List<DatasetPlan> _autoPlans(List<ParsedFile> files, {bool confirm = true}) {
  final out = <DatasetPlan>[];
  final byId = <String, DatasetPlan>{};
  for (final f in files) {
    for (final ds in f.datasets) {
      final parent = ds.parentId == null ? null : byId[ds.parentId];
      final g = guessEntity(ds, parentEntity: parent?.entity);
      final p = DatasetPlan(ds: ds, entity: g.entity, include: g.entity != null);
      if (g.entity != null) p.mappings = suggestMappings(g.entity!, ds);
      if (confirm) {
        for (final m in p.mappings) {
          confirmSuggestion(m);
        }
      }
      byId[ds.id] = p;
      out.add(p);
    }
  }
  return out;
}

DatasetPlan _plan(ParsedFile f, MEntity e, [int i = 0]) {
  final p = DatasetPlan(ds: f.datasets[i], entity: e);
  p.mappings = suggestMappings(e, f.datasets[i]);
  return p;
}

MigrationContext _ctx({String mid = 'm1', String? branch}) => MigrationContext(merchantId: mid, branchId: branch, userUid: mid, userName: 'Owner');

MigrationExecutor _exec(MemoryMigrationStore s, [MigrationContext? c]) => MigrationExecutor(s, c ?? _ctx(), retryDelays: const [Duration.zero, Duration.zero]);

Map<String, Object?> _m(Object? v) => (v as Map).cast<String, Object?>();

const _customersCsv = 'Customer ID,Customer Name,Mobile,Email\r\n'
    'C-1001,Ahmed Mohamed,01012345678,ahmed@example.com\r\n'
    'C-1002,منى السيد,01198765432,\r\n';

const _vehiclesCsv = 'vehicle_id,customer_id,brand,model,year,plate,vin\n'
    'V-2001,C-1001,Toyota,Corolla,2019,ABC 123,JTDBR32E720123456\n'
    'V-2002,C-1002,Hyundai,Elantra,2021,س ط ر 456,\n';

const _invoicesJson = '''
{
  "invoices": [
    {"invoice_id": "I-9001", "number": "INV-0931", "customer_id": "C-1001", "vehicle_id": "V-2001", "issued_at": "2025-01-09",
     "status": "paid", "payment_method": "cash",
     "lines": [ {"title": "Brake pads", "qty": 1, "unit_price": 900, "kind": "part"},
                {"title": "Labor", "qty": 1, "unit_price": 400, "kind": "labor"} ] }
  ]
}
''';

void main() {
  // ───────────────────────── Ayrıştırma ─────────────────────────
  group('parsing', () {
    test('CSV with BOM, semicolons, quotes and Arabic headers', () {
      final bytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('الاسم;رقم الموبايل;ملاحظات\n"أحمد; علي";01012345678;"قال ""مرحبا"""\n')]);
      final f = parseSourceFile('عملاء.csv', bytes, idPrefix: 'x');
      final ds = f.datasets.single;
      expect(ds.headers, ['الاسم', 'رقم الموبايل', 'ملاحظات']);
      expect(ds.records.single.values['الاسم'], 'أحمد; علي');
      expect(ds.records.single.values['ملاحظات'], 'قال "مرحبا"');
    });

    test('UTF-16 LE text is decoded', () {
      final s = 'name,phone\nSara,01011112222\n';
      final bytes = Uint8List.fromList([0xFF, 0xFE, for (final c in s.codeUnits) ...[c & 0xFF, c >> 8]]);
      final f = parseSourceFile('c.csv', bytes, idPrefix: 'u');
      expect(f.datasets.single.records.single.values['name'], 'Sara');
    });

    test('unterminated quote gives a clear error', () {
      expect(() => _parse('bad.csv', 'a,b\n"x,1\n'), throwsA(isA<SourceParseException>()));
    });

    test('title rows above the header are skipped', () {
      final f = _parse('c.csv', 'Customer export\n\nname,phone,email\nA,01012345678,a@x.com\n');
      expect(f.datasets.single.headers, ['name', 'phone', 'email']);
      expect(f.datasets.single.records.length, 1);
    });

    test('unsupported extension and invalid JSON are rejected', () {
      expect(() => _parse('x.pdf', 'abc'), throwsA(isA<SourceParseException>()));
      expect(() => _parse('x.json', '{"a": [1,2,'), throwsA(isA<SourceParseException>()));
    });

    test('multi-sheet XLSX gives one dataset per sheet', () {
      final book = Excel.createExcel();
      final c = book['Customers'];
      c.appendRow([TextCellValue('name'), TextCellValue('phone')]);
      c.appendRow([TextCellValue('Ahmed'), TextCellValue('01012345678')]);
      final v = book['Vehicles'];
      v.appendRow([TextCellValue('plate'), TextCellValue('brand'), TextCellValue('year')]);
      v.appendRow([TextCellValue('ABC 123'), TextCellValue('Kia'), const IntCellValue(2020)]);
      book.delete('Sheet1');
      final f = parseSourceFile('data.xlsx', Uint8List.fromList(book.encode()!), idPrefix: 'x');
      expect(f.datasets.map((d) => d.label).toSet(), {'Customers', 'Vehicles'});
      final veh = f.datasets.firstWhere((d) => d.label == 'Vehicles');
      expect(veh.records.single.values['year'], 2020);
    });

    test('nested JSON: child lists become linked datasets', () {
      final f = _parse('all.json', '''
        {"customers": [
          {"id": "C1", "name": "A", "phone": "01012345678", "address": {"city": "Cairo"},
           "vehicles": [{"plate": "P1"}, {"plate": "P2"}]},
          {"id": "C2", "name": "B", "phone": "01112345678"}
        ]}''');
      final cust = f.datasets.firstWhere((d) => d.parentId == null);
      final veh = f.datasets.firstWhere((d) => d.parentId != null);
      expect(cust.records.length, 2);
      expect(cust.headers, contains('address.city'));
      expect(veh.parentId, cust.id);
      expect(veh.records.length, 2);
      expect(veh.records.every((r) => r.parentIndex == 0), isTrue);
      expect(veh.records[1].location, contains('vehicles[1]'));
    });

    test('keyed JSON collections (Firebase style) keep their keys', () {
      final f = _parse('fb.json', '{"customers": {"k1": {"name": "A", "phone": "01012345678"}, "k2": {"name": "B", "phone": "01112345678"}}}');
      final ds = f.datasets.single;
      expect(ds.records.length, 2);
      expect(ds.headers, contains('_key'));
    });
  });

  // ───────────────────────── Normalizasyon ─────────────────────────
  group('normalization & Arabic', () {
    test('Arabic-Indic digits and letter variants', () {
      expect(asciiDigits('٠١٢٣٤٥٦٧٨٩'), '0123456789');
      expect(normalizeArabic('إسم'), normalizeArabic('اسم'));
      expect(normalizeArabic('مُحَمَّد'), normalizeArabic('محمد'));
      expect(normalizeArabic('الحالة'), normalizeArabic('الحاله'));
    });

    test('header normalization', () {
      expect(normalizeHeader('customerPhone'), 'customer phone');
      expect(normalizeHeader(' Customer_Phone # '), 'customer phone');
      expect(normalizeHeader('VINNumber'), 'vin number');
    });

    test('Egyptian phones', () {
      expect(normalizePhone('+20 101 234 5678').value, '01012345678');
      expect(normalizePhone('00201012345678').value, '01012345678');
      final excel = normalizePhone(1012345678); // Excel'in sildiği baştaki 0
      expect(excel.value, '01012345678');
      expect(excel.warning, isNotNull);
      expect(normalizePhone('٠١٠١٢٣٤٥٦٧٨').value, '01012345678');
      expect(normalizePhone('abc').ok, isFalse);
    });

    test('similarity', () {
      expect(levenshtein('phone', 'phnoe'), 2);
      expect(headerSimilarity('phone number', 'phone numbr'), greaterThan(0.85));
      expect(headerSimilarity('phone number', 'phone no'), greaterThan(headerSimilarity('phone number', 'plate')));
      expect(headerSimilarity('plate', 'invoice total'), lessThan(0.5));
    });
  });

  // ───────────────────────── Dönüştürme ─────────────────────────
  group('conversion', () {
    test('Egyptian amounts', () {
      expect(parseDecimal('1,250.50 EGP').value, 1250.5);
      expect(parseDecimal('1.250,50', style: NumberStyle.commaDecimal).value, 1250.5);
      expect(parseDecimal('(300)').value, -300);
      expect(parseDecimal('٣٥٠ ج.م').value, 350);
      expect(parseDecimal('abc').error, isNotNull);
    });

    test('dates: ISO, Excel serial, ambiguous and confirmed formats', () {
      expect(parseDateValue('2025-01-09').value, DateTime(2025, 1, 9));
      expect(parseDateValue(45658).value, DateTime(2025, 1, 1));
      expect(parseDateValue('31/12/2025').value, DateTime(2025, 12, 31));
      final amb = parseDateValue('01/02/2025');
      expect(amb.value, isNull);
      expect(amb.review, isTrue);
      expect(parseDateValue('01/02/2025', order: DateOrder.dmy).value, DateTime(2025, 2, 1));
      expect(parseDateValue('01/02/2025', order: DateOrder.mdy).value, DateTime(2025, 1, 2));
      expect(inferDateOrder(['13/01/2025', '01/02/2025']), DateOrder.dmy);
      expect(dateOrderNeeded(['01/02/2025', '03/04/2025']), isTrue);
    });

    test('booleans, emails, lists, enums', () {
      expect(parseBool('yes').value, isTrue);
      expect(parseBool('no').value, isFalse);
      expect(parseEmail('bad@').error, isNotNull);
      expect(parseList('a, b; c').value, ['a', 'b', 'c']);
      final status = schemaOf(MEntity.appointments).field('status')!;
      expect(parseEnum('Confirmed', status).value, 'confirmed');
      final unknown = parseEnum('Waiting for CEO', status);
      expect(unknown.review, isTrue);
      expect(parseEnum('Waiting for CEO', status, userMap: {enumKey('Waiting for CEO'): 'pending'}).value, 'pending');
    });

    test('formula-protection apostrophe is stripped on import', () {
      expect(cleanText("'=1+1"), '=1+1');
    });
  });

  // ───────────────────────── Eşleme ─────────────────────────
  group('mapping', () {
    test('level 1: exact schema key', () {
      final m = suggestField(MEntity.customers, 'phone', const []);
      expect((m.target, m.status, m.level), ('phone', MapStatus.auto, 1));
    });

    test('level 2: English and Arabic aliases', () {
      expect(suggestField(MEntity.customers, 'Mobile', const []).target, 'phone');
      final ar = suggestField(MEntity.customers, 'رقم الموبايل', const []);
      expect((ar.target, ar.level), ('phone', 2));
      expect(suggestField(MEntity.vehicles, 'رقم اللوحة', const []).target, 'plate');
      expect(suggestField(MEntity.vehicles, 'رقم الشاسيه', const []).target, 'vin');
    });

    test('level 3: normalized headers with entity prefixes', () {
      final m = suggestField(MEntity.customers, 'CustomerMobileNumber', const []);
      expect(m.target, 'phone');
      expect(m.status, MapStatus.auto);
    });

    test('level 4: similarity needs confirmation', () {
      final m = suggestField(MEntity.customers, 'Phone Numbr', const []);
      expect(m.target, 'phone');
      expect(m.status, MapStatus.suggested);
      expect(m.level, 4);
    });

    test('level 5: context from sample values', () {
      final m = suggestField(MEntity.customers, 'Column 7', const ['a@b.com', 'x@y.org', 'q@w.net']);
      expect(m.target, 'email');
      expect(m.status, MapStatus.suggested);
      expect(m.level, 5);
    });

    test('generic "Status" is not auto-mapped', () {
      final m = suggestField(MEntity.inventory, 'Status', const ['In stock']);
      expect(m.status, isNot(MapStatus.auto));
      expect(m.status.needsAttention, isTrue);
    });

    test('merchant / branch IDs from files are never trusted', () {
      for (final h in ['merchant_id', 'Branch ID', 'merchantId']) {
        expect(suggestField(MEntity.customers, h, const ['m-evil']).status, MapStatus.unsupported, reason: h);
      }
    });

    test('the same REVLINE field can be used by several columns', () {
      final f = _parse('c.csv', 'name,phone,mobile\nA,01012345678,01112345678\n');
      final maps = suggestMappings(MEntity.customers, f.datasets.single);
      // ikisi de telefona bağlı: biri otomatik, diğeri onay bekliyor (asla engellenmez)
      expect(maps.where((m) => m.target == 'phone').length, 2);
      expect(maps.where((m) => m.status == MapStatus.ambiguous), isEmpty);
      for (final m in maps) {
        confirmSuggestion(m);
      }
      expect(maps.where((m) => m.status.isActive && m.target == 'phone').length, 2);
      // elle seçim diğer sütunu serbest bırakmaz
      setManualMapping(maps, 'name', 'phone');
      expect(maps.where((m) => m.status.isActive && m.target == 'phone').length, 3);
      setManualMapping(maps, 'name', 'name');
      expect(sourcesFor(maps, 'phone'), ['phone', 'mobile']);
    });

    test('manual mapping and ignore', () {
      final f = _parse('c.csv', 'Client,Tel,Foo\nA,01012345678,x\n');
      final maps = suggestMappings(MEntity.customers, f.datasets.single);
      setManualMapping(maps, 'Foo', null);
      expect(maps.firstWhere((m) => m.source == 'Foo').status, MapStatus.ignored);
    });

    test('entity guessing from names and headers', () {
      expect(guessEntity(_parse('العملاء.csv', 'الاسم,الهاتف\nA,01012345678\n').datasets.single).entity, MEntity.customers);
      expect(guessEntity(_parse('export.csv', 'plate,vin,brand,model,year\nX,,Kia,Rio,2020\n').datasets.single).entity, MEntity.vehicles);
      expect(guessEntity(_parse('x.csv', 'invoice number,total,tax,issued at\n1,100,14,2025-01-01\n').datasets.single).entity, MEntity.invoices);
    });
  });

  // ───────────────────────── Profiller ─────────────────────────
  group('profiles', () {
    test('save, serialize and re-apply to the same layout', () {
      final f = _parse('old.csv', 'Client Ref,Client,Tel,Remarks,Joined\nA1,A,01012345678,x,01/02/2024\n');
      final p = _plan(f, MEntity.customers);
      setManualMapping(p.mappings, 'Client Ref', 'external_id');
      setManualMapping(p.mappings, 'Client', 'name');
      setManualMapping(p.mappings, 'Remarks', null);
      p.dateFormats['Joined'] = DateFmt.ddMmYyyy;
      final prof = profileFromPlan(p, id: 'p1', name: 'Old system', now: 1);
      final back = MappingProfile.fromJson('p1', jsonDecode(jsonEncode(prof.toJson())))!;
      expect(back.columns, prof.columns);

      // Aynı sistemden, sütun sırası farklı yeni dosya
      final g = _parse('old2.csv', 'Tel,Joined,Client,Remarks,Client Ref\n01112345678,03/04/2024,B,y,A2\n');
      final q = _plan(g, MEntity.customers);
      final match = matchProfile(back, q.ds.headers);
      expect(match.exact, isTrue);
      applyProfile(q, back);
      String? t(String s) => q.mappings.firstWhere((m) => m.source == s).target;
      expect(t('Client Ref'), 'external_id');
      expect(t('Client'), 'name');
      expect(q.mappings.firstWhere((m) => m.source == 'Remarks').status, MapStatus.ignored);
      expect(q.dateFormats['Joined'], DateFmt.ddMmYyyy);
      expect(q.profileId, 'p1');
    });

    test('compatibility: very different files do not match', () {
      final a = _plan(_parse('a.csv', 'name,phone\nA,01012345678\n'), MEntity.customers);
      final prof = profileFromPlan(a, id: 'p', name: 'x');
      final other = _parse('b.csv', 'sku,stock,price,brand\n1,2,3,4\n');
      expect(matchProfile(prof, other.datasets.single.headers).compatible, isFalse);
    });
  });

  // ───────────────────────── Doğrulama ─────────────────────────
  group('validation', () {
    test('missing required values block the record; others continue', () {
      final f = _parse('c.csv', 'name,phone\nA,01012345678\nB,\n');
      final a = analyzePlan([_plan(f, MEntity.customers)], ExistingSnapshot(), AnalysisOptions());
      expect(a.records.where((r) => r.decision == Decision.create).length, 1);
      expect(a.blocked, 1);
    });

    test('ambiguous dates need a confirmed format', () {
      final f = _parse('c.csv', 'name,phone,joined_at\nA,01012345678,01/02/2024\nB,01112345678,03/04/2024\n');
      final p = _plan(f, MEntity.customers);
      var a = analyzePlan([p], ExistingSnapshot(), AnalysisOptions());
      expect(a.needsReview, 2);
      p.dateFormats['joined_at'] = DateFmt.ddMmYyyy;
      a = analyzePlan([p], ExistingSnapshot(), AnalysisOptions());
      expect(a.needsReview, 0);
      expect(a.records.first.values['joined_at'], DateTime(2024, 2, 1));
    });

    test('unknown enum labels go to review, then resolve via value map', () {
      final f = _parse('a.csv', 'customer_phone,date,status\n01012345678,2025-03-01 10:00,Waiting CEO\n');
      final p = _plan(f, MEntity.appointments);
      for (final m in p.mappings) {
        confirmSuggestion(m);
      }
      var a = analyzePlan([p], ExistingSnapshot(customers: [const ExistingCustomer('cu1', 'A', '01012345678')]), AnalysisOptions());
      expect(a.records.single.issues.any((i) => i.code == 'unknown_value'), isTrue);
      p.valueMaps['status'] = {enumKey('Waiting CEO'): 'pending'};
      a = analyzePlan([p], ExistingSnapshot(customers: [const ExistingCustomer('cu1', 'A', '01012345678')]), AnalysisOptions());
      expect(a.records.single.values['status'], 'pending');
    });

    test('unmapped columns are reported and archived, never discarded', () {
      final f = _parse('c.csv', 'name,phone,Favourite colour\nA,01012345678,blue\n');
      final a = analyzePlan([_plan(f, MEntity.customers)], ExistingSnapshot(), AnalysisOptions());
      expect(a.unmapped.map((u) => u.field), contains('Favourite colour'));
      expect(a.records.single.extras['Favourite colour'], 'blue');
    });
  });

  // ───────────────────────── Yinelenenler ─────────────────────────
  group('duplicates', () {
    final existing = ExistingSnapshot(
      customers: [const ExistingCustomer('cu1', 'Ahmed Mohamed', '01012345678')],
      vehicles: [const ExistingVehicle('ve1', 'cu1', 'ABC 123', 'JTDBR32E720123456')],
    );

    test('same phone → review by default (a phone match is not proof of the same person)', () {
      final f = _parse('c.csv', 'name,phone\nAhmed M.,+201012345678\n');
      final a = analyzePlan([_plan(f, MEntity.customers)], existing, AnalysisOptions());
      expect(a.records.single.duplicate?.existingId, 'cu1');
      expect(a.records.single.decision, Decision.needsReview);
    });

    test('bulk policy: keep existing / import new', () {
      final f = _parse('c.csv', 'name,phone\nAhmed M.,01012345678\n');
      final o = AnalysisOptions()..duplicatePolicy[MEntity.customers] = DuplicatePolicy.useExisting;
      expect(analyzePlan([_plan(f, MEntity.customers)], existing, o).records.single.decision, Decision.useExisting);
      final n = AnalysisOptions()..duplicatePolicy[MEntity.customers] = DuplicatePolicy.importNew;
      expect(analyzePlan([_plan(f, MEntity.customers)], existing, n).records.single.decision, Decision.create);
    });

    test('names alone are never a match', () {
      final f = _parse('c.csv', 'name,phone\nAhmed Mohamed,01099999999\n');
      final a = analyzePlan([_plan(f, MEntity.customers)], existing, AnalysisOptions());
      expect(a.records.single.duplicate, isNull);
      expect(a.records.single.decision, Decision.create);
    });

    test('vehicles match by VIN / plate', () {
      final f = _parse('v.csv', 'customer_phone,plate,vin,brand\n01012345678,abc-123,,Toyota\n');
      final a = analyzePlan([_plan(f, MEntity.vehicles)], existing, AnalysisOptions());
      expect(a.records.single.duplicate?.existingId, 've1');
    });

    test('duplicates inside the uploaded files are caught', () {
      final f = _parse('c.csv', 'id,name,phone\nC1,A,01012345678\nC1,A,01012345678\n');
      final a = analyzePlan([_plan(f, MEntity.customers)], ExistingSnapshot(), AnalysisOptions());
      expect(a.records.where((r) => r.decision == Decision.create).length, 1);
    });
  });

  // ───────────────────────── Tam taşıma ─────────────────────────
  group('full migration across files', () {
    test('relationships resolved across CSV + CSV + nested JSON; external IDs never become Firebase keys', () async {
      final files = [_parse('customers.csv', _customersCsv), _parse('vehicles.csv', _vehiclesCsv), _parse('invoices.json', _invoicesJson)];
      final plans = _autoPlans(files);
      expect(plans.map((p) => p.entity).toSet(), containsAll([MEntity.customers, MEntity.vehicles, MEntity.invoices, MEntity.invoiceLines]));
      final a = analyzePlan(plans, ExistingSnapshot(), AnalysisOptions());
      expect(a.blocked, 0, reason: a.records.expand((r) => r.issues).map((i) => i.message).join('\n'));
      expect(a.needsReview, 0);

      final store = MemoryMigrationStore();
      final res = await _exec(store).run(a, ExistingSnapshot(), fileNames: ['customers.csv', 'vehicles.csv', 'invoices.json']);
      expect(res.status, 'completed', reason: res.fatal);
      expect(res.count(RecordOutcome.created), 5); // 2 müşteri + 2 araç + 1 fatura

      final customers = _m(store.data['customers']);
      expect(customers.keys, isNot(contains('C-1001')));
      final ahmedId = customers.entries.firstWhere((e) => _m(_m(e.value)['profile'])['phone'] == '01012345678').key;
      final ahmed = _m(customers[ahmedId]);
      expect(_m(ahmed['connectedMerchants'])['m1'], true);
      expect(_m(_m(store.data['merchants'])['m1'])['memberIndex'], containsPair(ahmedId, true));

      final vehicles = _m(ahmed['vehicles']);
      final corolla = _m(vehicles.values.single);
      expect(corolla['ownerId'], ahmedId);
      expect(corolla['vin'], 'JTDBR32E720123456');

      final invoices = _m(_m(_m(store.data['merchants'])['m1'])['invoices']);
      final inv = _m(invoices.values.single);
      expect(inv['customerId'], ahmedId);
      expect(inv['vehicleId'], vehicles.keys.single);
      expect(inv['number'], 'INV-0931');
      expect((inv['lines'] as Map).length, 2);
      expect(inv['total'], 1300);
      // Geçmiş fatura sadakat puanı üretmez (varsayılan)
      expect(_m(inv['loyalty'])['points'], 0);

      // Arşiv + manifest + refs + parti kaydı
      final mig = _m(_m(_m(store.data['merchants'])['m1'])['migration']);
      expect(_m(mig['batches']).length, 1);
      expect(_m(_m(mig['batches']).values.single)['status'], 'completed');
      expect(_m(mig['refs']).keys, containsAll(['customers', 'vehicles', 'invoices']));
      expect(_m(_m(mig['manifests']).values.single).length, 5);
    });

    test('merchant isolation: rows claiming another merchant still go to the signed-in one', () async {
      final f = _parse('c.csv', 'name,phone,merchant_id,branch_id\nA,01012345678,m2,b9\n');
      final p = _plan(f, MEntity.customers);
      final a = analyzePlan([p], ExistingSnapshot(), AnalysisOptions());
      final store = MemoryMigrationStore();
      await _exec(store).run(a, ExistingSnapshot(), fileNames: ['c.csv']);
      expect(_m(store.data['merchants']).keys, ['m1']);
      final c = _m(_m(store.data['customers']).values.single);
      expect(_m(c['connectedMerchants']).keys, ['m1']);
      // Dosyadaki değer yalnızca arşivde metin olarak saklanır (hiçbir alan atılmaz), yol olarak kullanılmaz.
      final archive = _m(_m(_m(_m(_m(store.data['merchants'])['m1'])['migration'])['archive']).values.single);
      expect(jsonEncode(archive), contains('"v":"m2"'));
    });

    test('branch import writes only under the branch data root', () async {
      final f = _parse('c.csv', 'name,phone\nA,01012345678\n');
      final a = analyzePlan([_plan(f, MEntity.customers)], ExistingSnapshot(), AnalysisOptions());
      final store = MemoryMigrationStore();
      await _exec(store, _ctx(branch: 'b1')).run(a, ExistingSnapshot(), fileNames: ['c.csv']);
      expect(store.data.keys, ['merchants']);
      final bd = _m(_m(_m(store.data['merchants'])['m1'])['branchData']);
      expect(_m(bd['b1']).keys, containsAll(['customers', 'migration']));
    });

    test('dependency order: job orders get codes and invoices link to them', () async {
      final files = [
        _parse('customers.csv', _customersCsv),
        _parse('vehicles.csv', _vehiclesCsv),
        _parse('jobs.csv', 'job_id,customer_id,vehicle_id,service,labor_cost,parts_cost,status,check_in_date\nJ-1,C-1001,V-2001,Brakes,400,900,delivered,2025-01-09\n'),
        _parse('invoices.csv', 'invoice_id,job_order_id,customer_id,vehicle_id,number,issued_at,total,status\nI-1,J-1,C-1001,V-2001,INV-7,2025-01-09,1300,paid\n'),
      ];
      final plans = _autoPlans(files);
      expect(plans[2].entity, MEntity.jobOrders);
      final a = analyzePlan(plans, ExistingSnapshot(), AnalysisOptions());
      expect(a.blocked, 0, reason: a.records.expand((r) => r.issues).map((i) => '${i.code} ${i.message}').join('\n'));
      final store = MemoryMigrationStore();
      final res = await _exec(store).run(a, ExistingSnapshot(), fileNames: ['x']);
      expect(res.status, 'completed', reason: res.fatal);
      final m1 = _m(_m(store.data['merchants'])['m1']);
      final jobId = _m(m1['jobOrders']).keys.single;
      final job = _m(_m(m1['jobOrders'])[jobId]);
      expect(job['code'], startsWith('JO-'));
      expect(job['stage'], 'delivered');
      expect(_m(_m(m1['invoices']).values.single)['jobOrderId'], jobId);
    });
  });

  // ───────────────────────── Yeniden deneme / idempotans ─────────────────────────
  group('retries & idempotency', () {
    test('transient failures are retried', () async {
      final f = _parse('c.csv', 'name,phone\nA,01012345678\nB,01112345678\n');
      final a = analyzePlan([_plan(f, MEntity.customers)], ExistingSnapshot(), AnalysisOptions());
      final store = MemoryMigrationStore()..failNextUpdates = 2;
      final res = await _exec(store).run(a, ExistingSnapshot(), fileNames: ['c.csv']);
      expect(res.status, 'completed');
      expect(_m(store.data['customers']).length, 2);
    });

    test('permission denied stops cleanly with nothing written', () async {
      final f = _parse('c.csv', 'name,phone\nA,01012345678\n');
      final a = analyzePlan([_plan(f, MEntity.customers)], ExistingSnapshot(), AnalysisOptions());
      final store = MemoryMigrationStore()..deniedPrefixes.add('merchants/m1');
      final res = await _exec(store).run(a, ExistingSnapshot(), fileNames: ['c.csv']);
      expect(res.status, 'failed');
      expect(res.fatal, contains('permission'));
      expect(store.data, isEmpty);
    });

    test('running the same files again creates nothing new', () async {
      final store = MemoryMigrationStore();
      List<DatasetPlan> plans() => _autoPlans([_parse('customers.csv', _customersCsv), _parse('vehicles.csv', _vehiclesCsv)]);
      final a1 = analyzePlan(plans(), ExistingSnapshot(), AnalysisOptions());
      await _exec(store).run(a1, ExistingSnapshot(), fileNames: ['a']);
      final before = jsonEncode(store.data['customers']);

      // 1) Önceki içe aktarım bilinmeden (eski anlık görüntü) yeniden çalıştırma: yürütücü refs'i tazeler.
      final a2 = analyzePlan(plans(), ExistingSnapshot(), AnalysisOptions());
      final r2 = await _exec(store).run(a2, ExistingSnapshot(), fileNames: ['a']);
      expect(r2.count(RecordOutcome.created), 0);
      expect(r2.count(RecordOutcome.alreadyImported), 4);
      expect(jsonEncode(store.data['customers']), before);

      // 2) refs ile analiz: kesin eşleşme, inceleme gerekmez.
      final refsRaw = _m(_m(_m(_m(store.data['merchants'])['m1'])['migration'])['refs']);
      final refs = {
        for (final ns in refsRaw.entries)
          ns.key: {for (final e in _m(ns.value).entries) e.key: RefEntry('${_m(e.value)['id']}', '${_m(e.value)['b']}', '${_m(e.value)['p']}')},
      };
      final a3 = analyzePlan(plans(), ExistingSnapshot(refs: refs), AnalysisOptions());
      expect(a3.toCreate, 0);
      expect(a3.needsReview, 0);
    });
  });

  // ───────────────────────── Geri alma ─────────────────────────
  group('rollback', () {
    Future<(MemoryMigrationStore, String)> imported() async {
      final store = MemoryMigrationStore({
        'customers': {
          'old1': {'profile': {'name': 'Existing', 'phone': '01000000000'}},
        },
      });
      final plans = _autoPlans([_parse('customers.csv', _customersCsv), _parse('vehicles.csv', _vehiclesCsv)]);
      final a = analyzePlan(plans, ExistingSnapshot(), AnalysisOptions());
      final r = await _exec(store).run(a, ExistingSnapshot(), fileNames: ['a']);
      return (store, r.batchId);
    }

    test('removes only the batch records and leaves everything else', () async {
      final (store, batch) = await imported();
      final svc = RollbackService(store, _ctx());
      final plan = await svc.analyze(batch, ReferenceIndex());
      expect(plan.removable.length, 4);
      final r = await svc.execute(plan);
      expect(r.removed, 4);
      expect(_m(store.data['customers']).keys, ['old1']);
      final mig = _m(_m(_m(store.data['merchants'])['m1'])['migration']);
      expect(_m(_m(mig['batches'])[batch])['status'], 'rolled_back');
      expect(mig['refs'], isNull);
      expect(_m(_m(store.data['merchants'])['m1'])['memberIndex'], isNull);
    });

    test('keeps records changed after import or used by newer records', () async {
      final (store, batch) = await imported();
      final customers = _m(store.data['customers']);
      final ids = customers.keys.where((k) => k != 'old1').toList();
      // 1) müşteri sonradan düzenlendi
      await store.update({'customers/${ids[0]}/profile/name': 'Edited later'});
      // 2) diğer müşterinin aracını yeni bir iş emri kullanıyor
      final vehOf1 = _m(_m(customers[ids[1]])['vehicles']).keys.single;
      final index = ReferenceIndex()..add('newJob', [vehOf1]);

      final svc = RollbackService(store, _ctx());
      final plan = await svc.analyze(batch, index);
      final byId = {for (final i in plan.items) i.id: i.status};
      expect(byId[ids[0]], RollbackStatus.modified);
      expect(byId[vehOf1], RollbackStatus.referenced);
      expect(byId[ids[1]], RollbackStatus.dependency); // tutulan aracın sahibi
      final r = await svc.execute(plan);
      expect(r.kept, greaterThan(0));
      expect(_m(store.data['customers']).keys, containsAll(['old1', ids[0], ids[1]]));
      final mig = _m(_m(_m(store.data['merchants'])['m1'])['migration']);
      expect(_m(_m(mig['batches'])[batch])['status'], 'partially_rolled_back');
    });

    test('a batch of another workspace cannot be rolled back from here', () async {
      final (store, batch) = await imported();
      final plan = await RollbackService(store, _ctx(mid: 'm2')).analyze(batch, ReferenceIndex());
      expect(plan.removable, isEmpty);
    });
  });

  // ───────────────────────── Dışa aktarma & şablonlar ─────────────────────────
  group('export & templates', () {
    test('CSV formula injection protection', () {
      expect(csvSafeText('=HYPERLINK("http://x")'), "'=HYPERLINK(\"http://x\")");
      expect(csvSafeText('+201012345678'), "'+201012345678");
      expect(csvSafeText('-5'), "'-5");
      expect(csvSafeText('@cmd'), "'@cmd");
      expect(csvSafeText('Ahmed'), 'Ahmed');
      final bytes = tableToCsvBytes(ExportTable(null, 'T', ['a', 'b'], [
        ['=1+1', -5.0],
        ['x, y', 'quote "q"'],
      ]));
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      final text = utf8.decode(bytes.sublist(3));
      expect(text, contains("'=1+1,-5"));
      expect(text, contains('"x, y","quote ""q"""'));
    });

    test('exported workbook re-imports with the same columns', () {
      final t = ExportTable(MEntity.customers, 'Customers', ['id', 'name', 'phone'], [
        ['abc', 'منى', '01012345678'],
      ]);
      final f = parseSourceFile('e.xlsx', tablesToXlsx([t]), idPrefix: 'e');
      expect(f.datasets.single.headers, ['id', 'name', 'phone']);
      expect(f.datasets.single.records.single.values['name'], 'منى');
    });

    test('JSON export nests vehicles under customers and lines under invoices', () {
      final json = jsonDecode(buildExportJson([
        ExportTable(MEntity.customers, 'Customers', ['id', 'name'], [['c1', 'A']]),
        ExportTable(MEntity.vehicles, 'Vehicles', ['id', 'customer_id', 'plate'], [['v1', 'c1', 'P']]),
        ExportTable(MEntity.invoices, 'Invoices', ['id', 'number'], [['i1', 'INV-1']]),
        ExportTable(MEntity.invoiceLines, 'Invoice Lines', ['invoice_id', 'title'], [['i1', 'Oil']]),
        ExportTable(null, 'Invoice Payments', ['invoice_id', 'amount'], [['i1', 50]]),
      ], scope: 'main', at: DateTime(2025)));
      expect(json['customers'][0]['vehicles'][0]['plate'], 'P');
      expect(json['invoices'][0]['lines'][0]['title'], 'Oil');
      expect(json['invoices'][0]['payments'][0]['amount'], 50);
    });

    test('imported records are readable by the app models, export filters by date and re-imports cleanly', () async {
      final store = MemoryMigrationStore();
      final plans = _autoPlans([_parse('customers.csv', _customersCsv), _parse('vehicles.csv', _vehiclesCsv), _parse('invoices.json', _invoicesJson)]);
      await _exec(store).run(analyzePlan(plans, ExistingSnapshot(), AnalysisOptions()), ExistingSnapshot(), fileNames: ['x']);

      final custRaw = _m(store.data['customers']);
      final customers = [for (final e in custRaw.entries) AppCustomer.fromMap(e.key, _m(e.value), currentMid: 'm1')];
      final vehicles = [
        for (final c in custRaw.entries)
          for (final v in _m(_m(c.value)['vehicles'] ?? <String, Object?>{}).entries) AppVehicle.fromMap(v.key, _m(v.value), ownerIdFallback: c.key),
      ];
      final invRaw = _m(_m(_m(store.data['merchants'])['m1'])['invoices']);
      final invoices = [for (final e in invRaw.entries) AppInvoice.fromMap(e.key, _m(e.value))];
      expect(customers.map((c) => c.phone).toSet(), {'01012345678', '01198765432'});
      expect(vehicles.length, 2);
      expect(invoices.single.total, 1300);
      expect(invoices.single.lines.length, 2);
      expect(customers.map((c) => c.id), contains(invoices.single.customerId));

      final data = ExportData(customers: customers, vehicles: vehicles, invoices: invoices);
      final ents = {MEntity.customers, MEntity.vehicles, MEntity.invoices};
      final jan = buildExportTables(data, ents, from: DateTime(2025, 1, 1), to: DateTime(2025, 1, 31));
      expect(jan.firstWhere((t) => t.name == 'Invoices').rows.length, 1);
      expect(jan.firstWhere((t) => t.name == 'Invoice Lines').rows.length, 2);
      final feb = buildExportTables(data, ents, from: DateTime(2025, 2, 1));
      expect(feb.firstWhere((t) => t.name == 'Invoices').rows, isEmpty);
      expect(feb.firstWhere((t) => t.name == 'Customers').rows.length, 2); // tarih aralığı müşterilere uygulanmaz

      // REVLINE dışa aktarımı başka bir çalışma alanına yeniden yüklenebilir
      final f = parseSourceFile('export.xlsx', tablesToXlsx(jan), idPrefix: 'rx');
      final again = analyzePlan(_autoPlans([f]), ExistingSnapshot(), AnalysisOptions());
      expect(again.blocked + again.needsReview, 0, reason: again.records.expand((r) => r.issues).map((i) => '${i.code} ${i.message}').join('; '));
      expect(again.of(MEntity.invoices).single.links[MEntity.customers], isNotNull);
    });

    test('ZIP of several CSVs', () {
      final z = zipFiles({'a.csv': Uint8List.fromList([1, 2]), 'b.csv': Uint8List.fromList([3])});
      expect(z.sublist(0, 2), [0x50, 0x4B]);
    });

    test('every template column maps automatically to a real REVLINE field', () {
      for (final e in kTemplateEntities) {
        final f = parseSourceFile('${templateFileBase(e)}.csv', templateCsv(e), idPrefix: 'tp');
        final maps = suggestMappings(e, f.datasets.single);
        final bad = maps.where((m) => m.status != MapStatus.auto).map((m) => '${m.source}: ${m.status}').toList();
        expect(bad, isEmpty, reason: e.label);
      }
    });

    test('complete template workbook imports end-to-end without errors', () async {
      final f = parseSourceFile('template.xlsx', templateXlsx(kTemplateEntities), idPrefix: 'tw');
      final plans = _autoPlans([f]);
      final guessed = {for (final p in plans.where((p) => p.active)) p.ds.label: p.entity};
      for (final e in kTemplateEntities) {
        expect(guessed[e.label], e, reason: e.label);
      }
      final a = analyzePlan(plans, ExistingSnapshot(), AnalysisOptions());
      final problems = a.records.where((r) => r.decision != Decision.create).map((r) => '${r.location}: ${r.decisionReason} ${r.issues.map((i) => i.message).join('; ')}');
      expect(problems, isEmpty);
      final store = MemoryMigrationStore();
      final res = await _exec(store).run(a, ExistingSnapshot(), fileNames: ['template.xlsx']);
      expect(res.status, 'completed', reason: res.fatal);
      expect(res.count(RecordOutcome.failed), 0);
    });

    test('complete JSON template (nested) imports end-to-end', () {
      final f = parseSourceFile('template.json', _b(templateJson(kTemplateEntities)), idPrefix: 'tj');
      final plans = _autoPlans([f]);
      final a = analyzePlan(plans, ExistingSnapshot(), AnalysisOptions());
      expect(a.of(MEntity.vehicles).length, 2);
      expect(a.of(MEntity.invoiceLines).length, 2);
      expect(a.blocked + a.needsReview, 0, reason: a.records.expand((r) => r.issues).map((i) => i.message).join('\n'));
    });
  });

  group('date formats', () {
    test('all eight formats read correctly when chosen', () {
      final want = DateTime(2025, 1, 9);
      final cases = {
        DateFmt.ddMmYyyy: '09-01-2025',
        DateFmt.mmDdYyyy: '01-09-2025',
        DateFmt.yyyyMmDd: '2025-01-09',
        DateFmt.yyyyDdMm: '2025-09-01',
        DateFmt.ddMmmYyyy: '09-Jan-2025',
        DateFmt.mmmDdYyyy: 'Jan-09-2025',
        DateFmt.yyyyMmmDd: '2025-Jan-09',
        DateFmt.yyyyDdMmm: '2025-09-Jan',
      };
      cases.forEach((fmt, raw) {
        expect(parseDateValue(raw, order: fmt.order).value, want, reason: '${fmt.pattern}: $raw');
      });
    });

    test('separators, month names, Arabic month names and Arabic-Indic digits', () {
      final want = DateTime(2025, 1, 9);
      for (final raw in ['09/01/2025', '09-01-2025', '09.01.2025', '09 01 2025', '9 January 2025', '9th Jan 2025']) {
        expect(parseDateValue(raw, order: DateOrder.dmy).value, want, reason: raw);
      }
      expect(parseDateValue('January 9, 2025', order: DateOrder.mdy).value, want);
      expect(parseDateValue('٠٩/٠١/٢٠٢٥', order: DateOrder.dmy).value, want);
      expect(parseDateValue('٩ يناير ٢٠٢٥').value, want); // ay adı varsa sıra belirsiz değildir
      expect(parseDateValue('9 أكتوبر 2025').value, DateTime(2025, 10, 9));
      expect(parseDateValue('2025-ديسمبر-31').value, DateTime(2025, 12, 31));
      expect(parseDateValue('09/01/2025 14:30', order: DateOrder.dmy).value, DateTime(2025, 1, 9, 14, 30));
    });

    test('ambiguous dates are never guessed and a chosen order is never swapped', () {
      final amb = parseDateValue('03/04/2025');
      expect(amb.review, isTrue);
      expect(amb.value, isNull);
      expect(parseDateValue('03/04/2025', order: DateOrder.dmy).value, DateTime(2025, 4, 3));
      expect(parseDateValue('03/04/2025', order: DateOrder.mdy).value, DateTime(2025, 3, 4));
      // Seçilen sıraya uymayan değer takas edilmez, hata olur
      final bad = parseDateValue('25/12/2025', order: DateOrder.mdy);
      expect(bad.value, isNull);
      expect(bad.error, contains('MM-DD-YYYY'));
      // YYYY-DD-MM açıkça seçildiğinde
      expect(parseDateValue('2025-31-12', order: DateOrder.ydm).value, DateTime(2025, 12, 31));
      expect(parseDateValue('2025-12-31', order: DateOrder.ydm).value, isNull);
      // ISO tireli yazım varsayılan olarak YYYY-MM-DD
      expect(parseDateValue('2025-03-04').value, DateTime(2025, 3, 4));
      expect(inferDateOrder(['2025-03-04', '2025-05-06']), DateOrder.ymd);
    });

    test('column inference, fit check and saved format names', () {
      expect(inferDateOrder(['12/31/2025', '01/02/2025']), DateOrder.mdy);
      expect(inferDateOrder(['01/02/2025', '03/04/2025']), isNull);
      expect(dateOrderNeeded(['05/05/2025']), isFalse);
      expect(dateOrderFits(DateOrder.dmy, ['31/12/2025', '01/02/2025']), isTrue);
      expect(dateOrderFits(DateOrder.mdy, ['31/12/2025', '01/02/2025']), isFalse);
      expect(DateFmt.byName('ddMmmYyyy'), DateFmt.ddMmmYyyy);
      expect(DateFmt.byName('dmy'), DateFmt.ddMmYyyy); // eski profiller
      expect(DateFmt.byName('mdy'), DateFmt.mmDdYyyy);
      expect(DateFmt.byName('nope'), isNull);
    });

    test('the chosen format applies per column and different columns can differ', () {
      final f = _parse('a.csv', 'name,phone,date,last_visit\nA,01012345678,03/04/2025,04/03/2025\n');
      final p = _plan(f, MEntity.customers);
      setManualMapping(p.mappings, 'date', 'joined_at');
      setManualMapping(p.mappings, 'last_visit', 'last_visit');
      final dateCols = [for (final m in p.mappings) if (m.target != null && schemaOf(MEntity.customers).field(m.target!)?.type == FType.date) m.source];
      expect(dateCols.length, 2);
      var a = analyzePlan([p], ExistingSnapshot(), AnalysisOptions());
      expect(a.records.single.issues.where((i) => i.code == 'ambiguous_date'), isNotEmpty);
      p.dateFormats[dateCols[0]] = DateFmt.ddMmYyyy;
      p.dateFormats[dateCols[1]] = DateFmt.mmDdYyyy;
      a = analyzePlan([p], ExistingSnapshot(), AnalysisOptions());
      final r = a.records.single;
      expect(r.issues.where((i) => i.code == 'ambiguous_date'), isEmpty);
      final dates = [for (final c in dateCols) r.values[p.mappings.firstWhere((m) => m.source == c).target]];
      expect(dates, [DateTime(2025, 4, 3), DateTime(2025, 4, 3)]);
    });

    test('profiles keep month-name formats and still read old "dmy" values', () {
      final f = _parse('a.csv', 'name,phone,date\nA,01012345678,Jan-09-2025\n');
      final p = _plan(f, MEntity.customers);
      p.dateFormats['date'] = DateFmt.mmmDdYyyy;
      final prof = profileFromPlan(p, id: 'p1', name: 'Old system', now: 1);
      final json = jsonDecode(jsonEncode(prof.toJson())) as Map;
      final back = MappingProfile.fromJson('p1', json)!;
      final q = _plan(_parse('b.csv', 'name,phone,date\nB,01098765432,Feb-10-2025\n'), MEntity.customers);
      applyProfile(q, back);
      expect(q.dateFormats['date'], DateFmt.mmmDdYyyy);
      // Eski profil: tarih biçimi "dmy" olarak saklanmıştı
      final legacy = jsonDecode(jsonEncode(prof.toJson()).replaceAll('"mmmDdYyyy"', '"dmy"')) as Map;
      final q2 = _plan(_parse('c.csv', 'name,phone,date\nC,01098765432,10/02/2025\n'), MEntity.customers);
      applyProfile(q2, MappingProfile.fromJson('p1', legacy)!);
      expect(q2.dateFormats['date'], DateFmt.ddMmYyyy);
    });
  });

  group('several columns to one field', () {
    test('first valid value wins, other values are archived with a warning', () {
      final f = _parse('c.csv', 'name,phone,mobile\nA,,01012345678\nB,01011111111,01022222222\nC,01033333333,01033333333\n');
      final p = _autoPlans([f]).single;
      expect(sourcesFor(p.mappings, 'phone'), ['phone', 'mobile']);
      final a = analyzePlan([p], ExistingSnapshot(), AnalysisOptions());
      final rs = a.records;
      expect(rs[0].values['phone'], '01012345678');
      expect(rs[0].issues.where((i) => i.code == 'multiple_values'), isEmpty);
      expect(rs[1].values['phone'], '01011111111');
      expect(rs[1].issues.where((i) => i.code == 'multiple_values').length, 1);
      expect(rs[1].extras.values.map((v) => '$v'), contains('01022222222'));
      expect(rs[2].issues.where((i) => i.code == 'multiple_values'), isEmpty); // aynı değer → uyarı yok
      expect(a.blocked, 0);
    });

    test('invalid first value falls back to the next column', () {
      final f = _parse('c.csv', 'name,phone,mobile\nA,not a phone,01012345678\n');
      final p = _autoPlans([f]).single;
      final r = analyzePlan([p], ExistingSnapshot(), AnalysisOptions()).records.single;
      expect(r.values['phone'], '01012345678');
      expect(r.decision, Decision.create);
    });

    test('long text columns are joined', () {
      final f = _parse('c.csv', 'name,phone,notes,remarks\nA,01012345678,Prefers mornings,VIP\nB,01098765432,Same,Same\n');
      final p = _plan(f, MEntity.customers);
      setManualMapping(p.mappings, 'notes', 'notes');
      setManualMapping(p.mappings, 'remarks', 'notes');
      expect(sourcesFor(p.mappings, 'notes'), ['notes', 'remarks']);
      final rs = analyzePlan([p], ExistingSnapshot(), AnalysisOptions()).records;
      expect(rs[0].values['notes'], 'Prefers mornings\nVIP');
      expect(rs[1].values['notes'], 'Same');
    });
  });

  group('staff and technician', () {
    const jobsCsv = 'Job ID,Customer ID,Service,Technician Name,Staff Name\n'
        'J-1,C-1001,Oil change,Karim,Mona Adel\n'
        'J-2,C-1001,Brakes,Hany,mona adel\n'
        'J-3,C-1001,Tyres,Karim,Unknown Person\n'
        'J-4,C-1001,AC,Karim,Sara\n';
    final staff = [
      const ExistingStaff('s1', 'Mona Adel', phone: '01055555555', email: 'mona@example.com'),
      const ExistingStaff('s2', 'Sara', active: true),
      const ExistingStaff('s3', 'Sara', active: true),
    ];

    test('staff name and technician map to separate fields', () {
      final f = _parse('jobs.csv', jobsCsv);
      final p = _plan(f, MEntity.jobOrders);
      expect(sourcesFor(p.mappings, 'staff_name'), ['Staff Name']);
      expect(sourcesFor(p.mappings, 'technician'), ['Technician Name']);
      for (final h in ['Service Advisor', 'Cashier', 'Created By', 'الموظف', 'اسم الموظف']) {
        final g = _plan(_parse('x.csv', 'Job ID,Customer ID,$h\nJ,C,X\n'), MEntity.jobOrders);
        expect(g.mappings.firstWhere((m) => m.source == h).target, 'staff_name', reason: h);
      }
      final t = _plan(_parse('x.csv', 'Job ID,Customer ID,الفني\nJ,C,X\n'), MEntity.jobOrders);
      expect(t.mappings.firstWhere((m) => m.source == 'الفني').target, 'technician');
    });

    test('staff is linked to existing REVLINE staff; technician stays free text', () async {
      final plans = [_plan(_parse('customers.csv', _customersCsv), MEntity.customers), _plan(_parse('jobs.csv', jobsCsv), MEntity.jobOrders)];
      final existing = ExistingSnapshot(staff: staff);
      final a = analyzePlan(plans, existing, AnalysisOptions());
      final jobs = a.of(MEntity.jobOrders).toList();
      expect(jobs[0].staffId, 's1');
      expect(jobs[1].staffId, 's1'); // büyük/küçük harf farkı
      expect(jobs[2].staffId, isNull);
      expect(jobs[2].staffName, 'Unknown Person');
      expect(jobs[2].issues.map((i) => i.code), contains('staff_not_found'));
      expect(jobs[3].staffId, isNull);
      expect(jobs[3].issues.map((i) => i.code), contains('staff_ambiguous'));
      expect(jobs[0].values['technician'], 'Karim');

      final store = MemoryMigrationStore();
      final res = await _exec(store).run(a, existing, fileNames: ['customers.csv', 'jobs.csv']);
      expect(res.status, isNot('failed'), reason: res.fatal);
      final saved = _m(_m(_m(store.data['merchants'])['m1'])['jobOrders']).values.map(_m).toList();
      final oil = saved.firstWhere((j) => j['service'] == 'Oil change');
      expect(oil['staffId'], 's1');
      expect(oil['staffName'], 'Mona Adel');
      expect(oil['technician'], 'Karim');
      final tyres = saved.firstWhere((j) => j['service'] == 'Tyres');
      expect(tyres.containsKey('staffId'), isFalse);
      expect(tyres['staffName'], 'Unknown Person');
    });

    test('staff matched by phone or email; inactive duplicates prefer the active profile', () {
      final f = _parse('a.csv', 'customer_id,date,staff\nC-1001,2025-01-09,01055555555\nC-1001,2025-01-10,MONA@example.com\nC-1001,2025-01-11,Omar\n');
      final plans = [_plan(_parse('customers.csv', _customersCsv), MEntity.customers), _plan(f, MEntity.appointments)];
      final a = analyzePlan(plans, ExistingSnapshot(staff: [
        ...staff,
        const ExistingStaff('o1', 'Omar', active: false),
        const ExistingStaff('o2', 'Omar'),
      ]), AnalysisOptions());
      final ap = a.of(MEntity.appointments).toList();
      expect(ap.map((r) => r.staffId), ['s1', 's1', 'o2']);
    });
  });

  group('localization', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      await I18n.apply('ar');
    });
    tearDownAll(() async => I18n.apply('en'));

    bool translated(String s) => I18n.translate(s) != s;

    test('every schema label, help text and status has an Arabic translation', () {
      final missing = <String>[];
      void need(String s) {
        if (s.trim().isNotEmpty && !translated(s)) missing.add(s);
      }

      for (final e in MEntity.values) {
        need(e.label);
        need(e.singular);
        final sc = schemaOf(e);
        need(sc.notes);
        for (final f in sc.fields) {
          need(f.label);
          need(f.help);
        }
        for (final u in sc.unsupported) {
          need(u.label);
          need(u.reason);
        }
      }
      for (final t in FType.values) {
        need(t.label);
      }
      for (final s in MapStatus.values) {
        need(s.label);
      }
      for (final d in Decision.values) {
        need(d.label);
      }
      for (final d in DuplicatePolicy.values) {
        need(d.label);
      }
      for (final r in RollbackStatus.values) {
        need(r.label);
      }
      expect(missing, isEmpty);
    });

    test('dictionary templates keep their placeholders', () {
      final ph = RegExp(r'\{\d+\}');
      kArMigrationPatterns.forEach((en, ar) {
        expect(ph.allMatches(ar).map((m) => m[0]).toSet(), ph.allMatches(en).map((m) => m[0]).toSet(), reason: en);
      });
    });

    test('engine messages and UI templates are translated with their values', () {
      expect(I18n.translate('Staff member: no REVLINE staff profile matches "Omar". The name is saved on the record without a staff link.'), contains('Omar'));
      expect(translated('Staff member: no REVLINE staff profile matches "Omar". The name is saved on the record without a staff link.'), isTrue);
      expect(tl('Applied to {0} date columns.', [3]), 'طُبّق على 3 عمود تاريخ.');
      final m = mt('Phone: several columns have different values. Used "phone"; the others (mobile) are kept in the migration archive.');
      expect(m, contains('أرشيف الترحيل'));
      expect(mt('c.csv › Row 4'), 'c.csv › الصف 4');
      expect(mt('date order is ambiguous (for example day/month or month/day) — choose the date format for this column'), contains('اختر تنسيق التاريخ'));
    });
  });
}
