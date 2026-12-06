// lib/features/migration/engine/exporter.dart
//
// Dışa aktarma ve resmî REVLINE şablonları. Sütun adları şema anahtarlarıdır (customer_id,
// vehicle_id, job_order_id …): dışa aktarılan dosya REVLINE'a veya başka bir sisteme ilişkileri
// koparmadan yeniden yüklenebilir. Gizli alanlar (FCM token, kilitler, kimlik doğrulama) yazılmaz.
// Saf Dart.

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:excel/excel.dart';

import '../../../data/models/model1.dart';
import 'schema.dart';

class ExportTable {
  ExportTable(this.entity, this.name, this.columns, this.rows);
  final MEntity? entity;
  final String name;
  final List<String> columns;
  final List<List<Object?>> rows;
}

class ExportData {
  ExportData({
    this.customers = const [],
    this.vehicles = const [],
    this.appointments = const [],
    this.jobs = const [],
    this.invoices = const [],
    this.suppliers = const [],
    this.products = const [],
  });
  final List<AppCustomer> customers;
  final List<AppVehicle> vehicles;
  final List<AppAppointment> appointments;
  final List<AppJobOrder> jobs;
  final List<AppInvoice> invoices;
  final List<AppSupplier> suppliers;
  final List<AppProduct> products;
}

String _d(DateTime? d) => d == null ? '' : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String _dt(DateTime? d) => d == null ? '' : '${_d(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
String _ms(int ms) => ms <= 0 ? '' : _d(DateTime.fromMillisecondsSinceEpoch(ms));
String _msT(int ms) => ms <= 0 ? '' : _dt(DateTime.fromMillisecondsSinceEpoch(ms));

bool _inRange(DateTime? d, DateTime? from, DateTime? to) {
  if (d == null) return from == null && to == null;
  if (from != null && d.isBefore(from)) return false;
  if (to != null && !d.isBefore(DateTime(to.year, to.month, to.day).add(const Duration(days: 1)))) return false;
  return true;
}

/// İstenen varlıklar için tablolar (tarih aralığı randevu / iş emri / faturaya uygulanır).
List<ExportTable> buildExportTables(ExportData data, Set<MEntity> entities, {DateTime? from, DateTime? to}) {
  final out = <ExportTable>[];
  final custName = {for (final c in data.customers) c.id: c.name};

  if (entities.contains(MEntity.customers)) {
    out.add(ExportTable(MEntity.customers, 'Customers', [
      'id', 'name', 'phone', 'email', 'tier', 'loyalty_points', 'total_spend', 'visits', 'joined_at', 'last_visit', 'notes',
    ], [
      for (final c in data.customers)
        [c.id, c.name, c.phone, c.email, c.tier, c.points, c.totalSpend, c.visits, _d(c.joinedAt), _d(c.lastVisit), c.notes],
    ]));
  }
  if (entities.contains(MEntity.vehicles)) {
    out.add(ExportTable(MEntity.vehicles, 'Vehicles', [
      'id', 'customer_id', 'owner_name', 'brand', 'model', 'year', 'plate', 'vin', 'color', 'mileage', 'next_service_km', 'last_service',
    ], [
      for (final v in data.vehicles)
        [v.id, v.ownerId, v.ownerName.isEmpty ? (custName[v.ownerId] ?? '') : v.ownerName, v.brand, v.model, v.year > 0 ? v.year : null, v.plate, v.vin, v.color, v.mileage, v.nextServiceKm > 0 ? v.nextServiceKm : null, _d(v.lastService)],
    ]));
  }
  if (entities.contains(MEntity.suppliers)) {
    out.add(ExportTable(MEntity.suppliers, 'Suppliers', [
      'id', 'name', 'category', 'contact_name', 'phone', 'email', 'city', 'address', 'products', 'payment_terms', 'lead_time_days', 'opening_balance', 'outstanding_balance', 'rating', 'notes', 'active',
    ], [
      for (final s in data.suppliers)
        [s.id, s.name, s.category, s.contactName, s.phone, s.email, s.city, s.address, s.products.join(', '), s.paymentTerms, s.leadTimeDays, s.openingBalance, s.outstanding, s.rating, s.notes, s.active ? 'yes' : 'no'],
    ]));
  }
  if (entities.contains(MEntity.inventory)) {
    out.add(ExportTable(MEntity.inventory, 'Inventory', [
      'id', 'name', 'sku', 'barcode', 'brand', 'category', 'unit', 'stock', 'reorder_point', 'max_stock', 'cost_price', 'sell_price', 'location', 'supplier_id', 'supplier_name', 'compatible', 'description', 'notes', 'active',
    ], [
      for (final p in data.products)
        [p.id, p.name, p.sku, p.barcode, p.brand, p.category, p.unit, p.stock, p.reorderPoint, p.maxStock, p.costPrice, p.sellPrice, p.location, p.supplierId, p.supplierName, p.compatible.join(', '), p.description, p.notes, p.active ? 'yes' : 'no'],
    ]));
  }
  if (entities.contains(MEntity.appointments)) {
    out.add(ExportTable(MEntity.appointments, 'Appointments', [
      'id', 'customer_id', 'vehicle_id', 'customer_name', 'customer_phone', 'plate', 'date', 'duration_minutes', 'service', 'price', 'technician', 'status', 'notes', 'job_order_id',
    ], [
      for (final a in data.appointments.where((a) => _inRange(a.start, from, to)))
        [a.id, a.customerId, a.vehicleId, a.customerName, a.customerPhone, a.plate, _dt(a.start), a.durationMinutes, a.service, a.price, a.technician, a.status, a.notes, ''],
    ]));
  }
  if (entities.contains(MEntity.jobOrders)) {
    out.add(ExportTable(MEntity.jobOrders, 'Job Orders', [
      'id', 'job_number', 'customer_id', 'vehicle_id', 'customer_name', 'customer_phone', 'plate', 'vehicle_label', 'service', 'complaint', 'technician', 'status', 'priority', 'labor_cost', 'parts_cost', 'total_cost', 'mileage_in', 'estimate_hours', 'check_in_date', 'delivered_at', 'notes',
    ], [
      for (final j in data.jobs.where((j) => _inRange(j.createdAt > 0 ? DateTime.fromMillisecondsSinceEpoch(j.createdAt) : null, from, to)))
        [j.id, j.code, j.ownerId, j.vehicleId, j.customerName, j.customerPhone, j.plate, j.vehicleLabel, j.service, j.complaint, j.technician, j.stage, j.priority ? 'yes' : 'no', j.laborCost, j.partsTotal, j.price, j.mileageIn, j.estimateHours, _msT(j.createdAt), j.stage == 'delivered' ? _msT(j.closedAt) : '', j.notes],
    ]));
  }
  if (entities.contains(MEntity.invoices)) {
    final invs = data.invoices.where((i) => _inRange(i.issuedAt, from, to)).toList();
    out.add(ExportTable(MEntity.invoices, 'Invoices', [
      'id', 'number', 'customer_id', 'vehicle_id', 'job_order_id', 'customer_name', 'customer_phone', 'customer_email', 'customer_address', 'customer_tax_id', 'plate', 'vehicle_label', 'issued_at', 'due_at', 'subtotal', 'discount_amount', 'tax_rate', 'tax_amount', 'total', 'paid_amount', 'balance', 'status', 'notes',
    ], [
      for (final i in invs)
        [i.id, i.number, i.customerId, i.vehicleId, i.jobOrderId, i.customerName, i.customerPhone, i.customerEmail, i.customerAddress, i.customerTaxId, i.plate, i.vehicleLabel, _d(i.issuedAt), _ms(i.dueAt), i.subtotal, i.discountAmount, i.taxRate, i.tax, i.total, i.amountPaid, i.balance, i.state, i.notes],
    ]));
    out.add(ExportTable(MEntity.invoiceLines, 'Invoice Lines', ['invoice_id', 'title', 'description', 'qty', 'unit_price', 'amount', 'kind', 'unit'], [
      for (final i in invs)
        for (final l in i.lines) [i.id, l.title, l.description, l.qty, l.unitPrice, l.amount, l.kind, l.unit],
    ]));
    out.add(ExportTable(null, 'Invoice Payments', ['invoice_id', 'amount', 'method', 'paid_at', 'reference', 'note'], [
      for (final i in invs)
        for (final p in i.payments) [i.id, p.amount, p.method, _msT(p.at), p.reference, p.note],
    ]));
  }
  return out;
}

/// İlişkileri iç içe koruyan JSON: müşterilerin altında araçları; faturaların altında satır ve ödemeleri.
String buildExportJson(List<ExportTable> tables, {required String scope, required DateTime at}) {
  final byName = {for (final t in tables) t.name: t};
  List<Map<String, Object?>> rows(ExportTable t) => [
        for (final r in t.rows) {for (var i = 0; i < t.columns.length; i++) if (r[i] != null && r[i] != '') t.columns[i]: r[i]},
      ];
  final out = <String, Object?>{
    'format': 'revline-export',
    'version': 1,
    'exportedAt': at.toIso8601String(),
    'scope': scope,
  };
  final vehicles = byName['Vehicles'] == null ? <Map<String, Object?>>[] : rows(byName['Vehicles']!);
  if (byName['Customers'] != null) {
    final vByOwner = <String, List<Map<String, Object?>>>{};
    for (final v in vehicles) {
      vByOwner.putIfAbsent(v['customer_id']?.toString() ?? '', () => []).add(Map.of(v)..remove('customer_id'));
    }
    out['customers'] = [
      for (final c in rows(byName['Customers']!)) {...c, if ((vByOwner[c['id']] ?? const []).isNotEmpty) 'vehicles': vByOwner[c['id']]},
    ];
    final known = rows(byName['Customers']!).map((c) => c['id']).toSet();
    final orphan = vehicles.where((v) => !known.contains(v['customer_id'])).toList();
    if (orphan.isNotEmpty) out['vehicles'] = orphan;
  } else if (vehicles.isNotEmpty) {
    out['vehicles'] = vehicles;
  }
  for (final n in ['Suppliers', 'Inventory', 'Appointments', 'Job Orders']) {
    final t = byName[n];
    if (t != null) out[n.toLowerCase().replaceAll(' ', '_')] = rows(t);
  }
  if (byName['Invoices'] != null) {
    final lines = byName['Invoice Lines'] == null ? const <Map<String, Object?>>[] : rows(byName['Invoice Lines']!);
    final pays = byName['Invoice Payments'] == null ? const <Map<String, Object?>>[] : rows(byName['Invoice Payments']!);
    out['invoices'] = [
      for (final i in rows(byName['Invoices']!))
        {
          ...i,
          'lines': [for (final l in lines.where((l) => l['invoice_id'] == i['id'])) Map.of(l)..remove('invoice_id')],
          'payments': [for (final p in pays.where((p) => p['invoice_id'] == i['id'])) Map.of(p)..remove('invoice_id')],
        },
    ];
  }
  return const JsonEncoder.withIndent('  ').convert(out);
}

// ───────────────────────── Dosya yazıcıları ─────────────────────────

/// CSV formül enjeksiyonu koruması (OWASP): = + - @ TAB CR ile başlayan METİN hücrelerine ' eklenir.
/// Sayılar değiştirilmez (negatif tutarlar sayı olarak kalır).
String csvSafeText(String s) {
  if (s.isEmpty) return s;
  const danger = ['=', '+', '-', '@', '\t', '\r'];
  return danger.contains(s[0]) ? "'$s" : s;
}

String _csvCell(Object? v) {
  String s;
  if (v == null) {
    s = '';
  } else if (v is num) {
    s = v is double && v == v.roundToDouble() ? v.toInt().toString() : v.toString();
  } else if (v is bool) {
    s = v ? 'yes' : 'no';
  } else {
    s = csvSafeText(v.toString());
  }
  if (s.contains(',') || s.contains('"') || s.contains('\n') || s.contains('\r') || s.contains(';')) {
    s = '"${s.replaceAll('"', '""')}"';
  }
  return s;
}

/// UTF-8 BOM'lu CSV (Excel Arapçayı doğru açar), CRLF satır sonları.
Uint8List tableToCsvBytes(ExportTable t) {
  final b = StringBuffer();
  b.write(t.columns.map(_csvCell).join(','));
  b.write('\r\n');
  for (final r in t.rows) {
    b.write(r.map(_csvCell).join(','));
    b.write('\r\n');
  }
  return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(b.toString())]);
}

/// Her varlık ayrı sayfada. İsteğe bağlı "Instructions" sayfası.
Uint8List tablesToXlsx(List<ExportTable> tables, {List<String> instructions = const []}) {
  final book = Excel.createExcel();
  final header = CellStyle(bold: true, fontSize: 10, backgroundColorHex: ExcelColor.fromHexString('#EFE3D0'));
  final names = <String>{};
  String sheetName(String n) {
    var s = n.replaceAll(RegExp(r'[\[\]\*\?/\\:]'), ' ');
    if (s.length > 31) s = s.substring(0, 31);
    var x = s;
    var i = 2;
    while (names.contains(x)) {
      x = '${s.substring(0, s.length > 28 ? 28 : s.length)} $i';
      i++;
    }
    names.add(x);
    return x;
  }

  if (instructions.isNotEmpty) {
    final n = sheetName('Instructions');
    final sh = book[n];
    for (var i = 0; i < instructions.length; i++) {
      sh.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: i)).value = TextCellValue(instructions[i]);
      if (i == 0) sh.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0)).cellStyle = CellStyle(bold: true, fontSize: 14);
    }
    sh.setColumnWidth(0, 110);
  }
  String? first;
  for (final t in tables) {
    final n = sheetName(t.name);
    first ??= n;
    final sh = book[n];
    for (var c = 0; c < t.columns.length; c++) {
      final cell = sh.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0));
      cell.value = TextCellValue(t.columns[c]);
      cell.cellStyle = header;
      sh.setColumnWidth(c, 18);
    }
    for (var r = 0; r < t.rows.length; r++) {
      final row = t.rows[r];
      for (var c = 0; c < row.length; c++) {
        final v = row[c];
        if (v == null || v == '') continue;
        final cell = sh.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: r + 1));
        if (v is int) {
          cell.value = IntCellValue(v);
        } else if (v is double) {
          cell.value = DoubleCellValue(v);
        } else if (v is bool) {
          cell.value = TextCellValue(v ? 'yes' : 'no');
        } else {
          cell.value = TextCellValue(v.toString());
        }
      }
    }
  }
  final def = instructions.isNotEmpty ? 'Instructions' : (first ?? 'Sheet1');
  book.setDefaultSheet(def);
  if (!names.contains('Sheet1')) book.delete('Sheet1');
  return Uint8List.fromList(book.encode()!);
}

Uint8List zipFiles(Map<String, Uint8List> files) {
  final a = Archive();
  files.forEach((name, bytes) => a.addFile(ArchiveFile(name, bytes.length, bytes)));
  return Uint8List.fromList(ZipEncoder().encode(a)!);
}

// ───────────────────────── Şablonlar ─────────────────────────

/// Şablonlara dahil edilen varlıklar.
const kTemplateEntities = [
  MEntity.customers,
  MEntity.vehicles,
  MEntity.suppliers,
  MEntity.inventory,
  MEntity.appointments,
  MEntity.jobOrders,
  MEntity.serviceHistory,
  MEntity.invoices,
  MEntity.invoiceLines,
];

/// Birbiriyle bağlantılı örnek satırlar (aynı kimlikler şablonlar arasında tutarlıdır).
const Map<MEntity, List<Map<String, Object?>>> _examples = {
  MEntity.customers: [
    {'external_id': 'C-1001', 'name': 'Ahmed Mohamed', 'phone': '01012345678', 'email': 'ahmed@example.com', 'joined_at': '2023-04-18', 'tier': 'Silver', 'loyalty_points': 250, 'total_spend': 18500, 'visits': 7, 'notes': 'Prefers morning visits'},
    {'external_id': 'C-1002', 'name': 'منى السيد', 'phone': '01198765432', 'joined_at': '2024-01-05', 'tier': 'Bronze', 'loyalty_points': 0, 'visits': 2},
  ],
  MEntity.vehicles: [
    {'external_id': 'V-2001', 'customer_id': 'C-1001', 'brand': 'Toyota', 'model': 'Corolla', 'year': 2019, 'plate': 'ABC 123', 'vin': 'JTDBR32E720123456', 'color': 'White', 'mileage': 84500, 'next_service_km': 90000},
    {'external_id': 'V-2002', 'customer_id': 'C-1002', 'brand': 'Hyundai', 'model': 'Elantra', 'year': 2021, 'plate': 'س ط ر 456', 'color': 'Silver', 'mileage': 32000},
  ],
  MEntity.suppliers: [
    {'external_id': 'S-301', 'name': 'Delta Auto Parts', 'category': 'Spare parts', 'contact_name': 'Mahmoud Saeed', 'phone': '0233445566', 'email': 'sales@delta.example', 'city': 'Cairo', 'products': 'Filters, Brake pads', 'payment_terms': 30, 'lead_time_days': 3, 'opening_balance': 4500, 'active': 'yes'},
  ],
  MEntity.inventory: [
    {'external_id': 'P-501', 'name': 'Oil filter', 'sku': 'OF-1022', 'brand': 'Bosch', 'category': 'Filters', 'unit': 'pcs', 'stock': 24, 'reorder_point': 5, 'max_stock': 60, 'cost_price': 85, 'sell_price': 140, 'location': 'Shelf B2', 'supplier_id': 'S-301', 'compatible': 'Corolla, Elantra'},
    {'external_id': 'P-502', 'name': 'Front brake pads', 'sku': 'BP-7781', 'brand': 'Brembo', 'category': 'Brakes', 'unit': 'set', 'stock': 6, 'reorder_point': 2, 'cost_price': 650, 'sell_price': 900, 'supplier_id': 'S-301'},
  ],
  MEntity.appointments: [
    {'external_id': 'A-801', 'customer_id': 'C-1001', 'vehicle_id': 'V-2001', 'date': '2025-02-14', 'time': '10:30', 'duration_minutes': 60, 'service': 'Oil change', 'price': 650, 'status': 'confirmed'},
  ],
  MEntity.jobOrders: [
    {'external_id': 'J-7781', 'job_number': 'WO-5521', 'customer_id': 'C-1001', 'vehicle_id': 'V-2001', 'service': 'Front brake service', 'complaint': 'Noise when braking', 'diagnosis': 'Worn pads', 'technician': 'Karim', 'staff_name': 'Mona Adel', 'labor_cost': 400, 'parts_cost': 900, 'total_cost': 1300, 'mileage_in': 84500, 'status': 'delivered', 'check_in_date': '2025-01-09 09:15', 'delivered_at': '2025-01-09 17:40'},
  ],
  MEntity.serviceHistory: [
    {'external_id': 'H-6001', 'customer_id': 'C-1002', 'vehicle_id': 'V-2002', 'service_date': '2024-11-02', 'service': '30,000 km service', 'labor_cost': 350, 'parts_cost': 1200, 'mileage_in': 30100, 'technician': 'Hany'},
  ],
  MEntity.invoices: [
    {'external_id': 'I-9001', 'number': 'INV-0931', 'customer_id': 'C-1001', 'vehicle_id': 'V-2001', 'job_order_id': 'J-7781', 'issued_at': '2025-01-09', 'description': 'Front brake service', 'tax_rate': 14, 'total': 1482, 'paid_amount': 1482, 'payment_method': 'cash', 'status': 'paid'},
  ],
  MEntity.invoiceLines: [
    {'invoice_id': 'I-9001', 'title': 'Front brake pads', 'qty': 1, 'unit_price': 900, 'kind': 'part'},
    {'invoice_id': 'I-9001', 'title': 'Brake service labor', 'qty': 1, 'unit_price': 400, 'kind': 'labor'},
  ],
};

String templateHeader(FieldDef f) => f.required ? '${f.key} *' : f.key;

List<FieldDef> _templateFields(MEntity e) => schemaOf(e).fields.where((f) => !f.exportOnly).toList();

ExportTable templateTable(MEntity e) {
  final fields = _templateFields(e);
  return ExportTable(e, e.label, [for (final f in fields) templateHeader(f)], [
    for (final ex in _examples[e] ?? const <Map<String, Object?>>[]) [for (final f in fields) ex[f.key]],
  ]);
}

String _same(String s) => s;

/// Şablonun talimat satırları. [t] arayüz dilinde çeviri içindir (Arapça şablon talimatları); sütun anahtarları hep İngilizce kalır.
List<String> templateInstructions(Iterable<MEntity> entities, {String Function(String) t = _same}) => [
      t('REVLINE import template'),
      t('Fill one row per record. Columns marked * are required. Leave a cell empty when you have no value.'),
      t('Keep the "external_id" values from your old system: they link records across sheets and files (customer_id, vehicle_id, supplier_id, job_order_id, invoice_id) and make re-imports safe.'),
      t('Dates: use YYYY-MM-DD (for example 2025-01-09). Times: HH:MM (24-hour). Amounts: plain numbers in EGP without currency signs.'),
      t('Phones: Egyptian numbers such as 01012345678. Arabic text is fully supported.'),
      t('Delete the example rows before importing your own data.'),
      '',
      for (final e in entities) ...[
        '${t(e.label)}: ${schemaOf(e).fields.where((f) => !f.exportOnly).map((f) => '${f.key}${f.required ? t(' (required)') : ''} = ${t(f.label)}${f.help.isEmpty ? '' : ' — ${t(f.help)}'}').join('; ')}',
        if (schemaOf(e).notes.isNotEmpty) t('   Note: ${schemaOf(e).notes}'),
      ],
    ];

Uint8List templateXlsx(List<MEntity> entities, {String Function(String) t = _same}) =>
    tablesToXlsx([for (final e in entities) templateTable(e)], instructions: templateInstructions(entities, t: t));

Uint8List templateCsv(MEntity e) => tableToCsvBytes(templateTable(e));

/// JSON şablonu. Tek varlıkta düz dizi; hepsi seçiliyse iç içe örnek (müşteri → araçlar, fatura → satırlar).
String templateJson(List<MEntity> entities, {String Function(String) t = _same}) {
  final out = <String, Object?>{'_instructions': templateInstructions(entities, t: t)};
  Map<String, Object?> row(MEntity e, Map<String, Object?> ex) => {
        for (final f in _templateFields(e)) f.key: ex[f.key] ?? (f.type == FType.money || f.type == FType.integer || f.type == FType.decimal ? null : ''),
      }..removeWhere((k, v) => v == null);
  final nest = entities.contains(MEntity.customers) && entities.contains(MEntity.vehicles);
  final nestLines = entities.contains(MEntity.invoices) && entities.contains(MEntity.invoiceLines);
  for (final e in entities) {
    if (nest && e == MEntity.vehicles) continue;
    if (nestLines && e == MEntity.invoiceLines) continue;
    final list = <Map<String, Object?>>[];
    for (final ex in _examples[e] ?? const <Map<String, Object?>>[]) {
      final r = row(e, ex);
      if (nest && e == MEntity.customers) {
        r['vehicles'] = [
          for (final v in _examples[MEntity.vehicles]!.where((v) => v['customer_id'] == ex['external_id'])) row(MEntity.vehicles, v)..remove('customer_id'),
        ];
      }
      if (nestLines && e == MEntity.invoices) {
        r['lines'] = [
          for (final l in _examples[MEntity.invoiceLines]!.where((l) => l['invoice_id'] == ex['external_id'])) row(MEntity.invoiceLines, l)..remove('invoice_id'),
        ];
      }
      list.add(r);
    }
    out[_jsonKey(e)] = list;
  }
  return const JsonEncoder.withIndent('  ').convert(out);
}

String _jsonKey(MEntity e) => switch (e) {
      MEntity.jobOrders => 'job_orders',
      MEntity.serviceHistory => 'service_history',
      MEntity.invoiceLines => 'invoice_lines',
      _ => e.name,
    };

String templateFileBase(MEntity e) => 'revline_template_${_jsonKey(e)}';
