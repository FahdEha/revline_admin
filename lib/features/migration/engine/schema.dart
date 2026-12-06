// lib/features/migration/engine/schema.dart
//
// REVLINE veri taşıma — hedef şema kayıt defteri.
//
// Buradaki her alan, mevcut REVLINE veri katmanının (provider1.dart / model1.dart) GERÇEKTEN yazdığı
// ve okuduğu bir alana karşılık gelir. Yeni hedef alan uydurulmaz. Şemada karşılığı olmayan ama
// eski yazılımlarda sık görülen alanlar [UnsupportedField] olarak, nedeniyle birlikte listelenir:
// bunlar canlı kayıtlara yazılmaz, taşıma arşivinde (migration/archive) korunur.
//
// Saf Dart: Flutter / Firebase içe aktarmaz (VM testlerinde çalışır).

/// İçe aktarılabilen REVLINE varlıkları. Sıra = bağımlılık sırası (yazım sırası).
enum MEntity {
  customers,
  vehicles,
  suppliers,
  inventory,
  appointments,
  jobOrders,
  serviceHistory,
  invoices,
  invoiceLines,
}

extension MEntityInfo on MEntity {
  String get label => switch (this) {
        MEntity.customers => 'Customers',
        MEntity.vehicles => 'Vehicles',
        MEntity.suppliers => 'Suppliers',
        MEntity.inventory => 'Inventory',
        MEntity.appointments => 'Appointments',
        MEntity.jobOrders => 'Job Orders',
        MEntity.serviceHistory => 'Service History',
        MEntity.invoices => 'Invoices',
        MEntity.invoiceLines => 'Invoice Lines',
      };

  String get singular => switch (this) {
        MEntity.customers => 'customer',
        MEntity.vehicles => 'vehicle',
        MEntity.suppliers => 'supplier',
        MEntity.inventory => 'inventory item',
        MEntity.appointments => 'appointment',
        MEntity.jobOrders => 'job order',
        MEntity.serviceHistory => 'service record',
        MEntity.invoices => 'invoice',
        MEntity.invoiceLines => 'invoice line',
      };

  /// Kısa açıklama: kayıt REVLINE'da nereye gider.
  String get destination => switch (this) {
        MEntity.customers => 'Customers list (with loyalty balance)',
        MEntity.vehicles => 'Vehicles, attached to their owner',
        MEntity.suppliers => 'Suppliers',
        MEntity.inventory => 'Inventory (opening stock movement)',
        MEntity.appointments => 'Appointments calendar',
        MEntity.jobOrders => 'Job Orders board',
        MEntity.serviceHistory => 'Delivered job orders (vehicle service history)',
        MEntity.invoices => 'Invoices (with payments)',
        MEntity.invoiceLines => 'Line items of imported invoices',
      };

  /// Bağımsız bir dosyada / sayfada yer alabilir mi? (Fatura satırları faturaya eklenir.)
  bool get isChild => this == MEntity.invoiceLines;
}

enum FType { id, text, longText, integer, decimal, money, date, dateTime, time, boolean, phone, email, enumeration, list, ref }

extension FTypeInfo on FType {
  String get label => switch (this) {
        FType.id => 'Identifier',
        FType.text => 'Text',
        FType.longText => 'Long text',
        FType.integer => 'Whole number',
        FType.decimal => 'Number',
        FType.money => 'Amount (EGP)',
        FType.date => 'Date',
        FType.dateTime => 'Date & time',
        FType.time => 'Time',
        FType.boolean => 'Yes / No',
        FType.phone => 'Phone',
        FType.email => 'Email',
        FType.enumeration => 'Choice',
        FType.list => 'List',
        FType.ref => 'Link to another record',
      };
}

class FieldDef {
  const FieldDef(
    this.key,
    this.label, {
    this.type = FType.text,
    this.required = false,
    this.refEntity,
    this.enumValues = const {},
    this.help = '',
    this.example = '',
    this.exportOnly = false,
  });

  /// Kararlı anahtar (şablon başlığı, eşleme profili, test).
  final String key;
  final String label;
  final FType type;
  final bool required;

  /// [FType.ref] için hedef varlık.
  final MEntity? refEntity;

  /// [FType.enumeration] için: kanonik değer -> kabul edilen kaynak değerleri (EN + AR).
  final Map<String, List<String>> enumValues;
  final String help;
  final String example;

  /// Yalnızca doğrulama / bilgi amaçlı (ör. kalan bakiye): kayda yazılmaz.
  final bool exportOnly;
}

/// Şemada karşılığı olmayan, bilinen bir kaynak alanı. Arşivlenir, canlı kayda yazılmaz.
class UnsupportedField {
  const UnsupportedField(this.key, this.label, this.reason);
  final String key;
  final String label;
  final String reason;
}

class EntitySchema {
  const EntitySchema(this.entity, this.fields, {this.unsupported = const [], this.notes = ''});
  final MEntity entity;
  final List<FieldDef> fields;
  final List<UnsupportedField> unsupported;
  final String notes;

  FieldDef? field(String key) {
    for (final f in fields) {
      if (f.key == key) return f;
    }
    return null;
  }

  Iterable<FieldDef> get requiredFields => fields.where((f) => f.required);
}

// ───────────────────────── Enum sözlükleri ─────────────────────────

/// Loyalty kademeleri — AppLoyaltyConfig.tierNames ile aynı.
const _tiers = <String, List<String>>{
  'Bronze': ['bronze', 'برونزي', 'برونز', 'basic', 'standard', 'عادي'],
  'Silver': ['silver', 'فضي', 'فضى', 'فضة'],
  'Gold': ['gold', 'ذهبي', 'ذهبى', 'ذهب', 'vip'],
  'Platinum': ['platinum', 'بلاتيني', 'بلاتينى', 'بلاتين', 'premium'],
};

/// Randevu durumu — AppAppointment.normalizeStatus ile aynı kanonik değerler.
const _appointmentStatus = <String, List<String>>{
  'pending': ['pending', 'new', 'requested', 'waiting', 'قيد الانتظار', 'معلق', 'جديد', 'في الانتظار', 'منتظر'],
  'confirmed': ['confirmed', 'approved', 'accepted', 'upcoming', 'scheduled', 'booked', 'مؤكد', 'تم التأكيد', 'مقبول', 'محجوز'],
  'completed': ['completed', 'done', 'finished', 'attended', 'closed', 'مكتمل', 'تم', 'منتهي', 'انتهى', 'حضر'],
  'cancelled': ['cancelled', 'canceled', 'rejected', 'declined', 'no show', 'noshow', 'missed', 'ملغي', 'ملغى', 'الغاء', 'إلغاء', 'مرفوض', 'لم يحضر'],
};

/// İş emri aşamaları — job_orders_page.dart `_stages` ile aynı.
const _jobStages = <String, List<String>>{
  'received': ['received', 'new', 'open', 'opened', 'pending', 'check in', 'checked in', 'checkin', 'waiting', 'queued', 'مستلم', 'جديد', 'مفتوح', 'استلام', 'في الانتظار', 'وارد'],
  'diagnosis': ['diagnosis', 'diagnosing', 'inspection', 'inspecting', 'checking', 'تشخيص', 'فحص', 'كشف'],
  'repairing': ['repairing', 'repair', 'in progress', 'in service', 'working', 'under repair', 'processing', 'جاري الإصلاح', 'تحت الإصلاح', 'قيد التنفيذ', 'جاري العمل', 'اصلاح', 'إصلاح', 'صيانة'],
  'washing': ['washing', 'wash', 'cleaning', 'غسيل', 'تنظيف'],
  'ready': ['ready', 'completed', 'complete', 'done', 'finished', 'ready for pickup', 'جاهز', 'مكتمل', 'انتهى', 'تم', 'جاهز للتسليم'],
  'delivered': ['delivered', 'closed', 'picked up', 'collected', 'returned', 'تم التسليم', 'مسلم', 'مسلّم', 'تسليم', 'مغلق', 'استلمها العميل'],
};

/// Fatura durumu — AppInvoice.status kanonik değerleri (partial/overdue türetilir).
const _invoiceStatus = <String, List<String>>{
  'draft': ['draft', 'مسودة'],
  'pending': ['pending', 'issued', 'sent', 'open', 'unpaid', 'due', 'outstanding', 'partial', 'partially paid', 'overdue', 'غير مدفوع', 'مستحق', 'صادرة', 'مفتوحة', 'جزئي', 'مدفوع جزئيا', 'متأخر'],
  'paid': ['paid', 'settled', 'closed', 'complete', 'completed', 'fully paid', 'مدفوع', 'مدفوعة', 'خالص', 'تم الدفع', 'مسدد'],
  'void': ['void', 'voided', 'cancelled', 'canceled', 'refunded', 'ملغي', 'ملغاة', 'ملغى', 'مرتجع'],
};

/// Ödeme yöntemi — AppInvoicePayment.method.
const _paymentMethods = <String, List<String>>{
  'cash': ['cash', 'نقدي', 'نقدا', 'نقداً', 'كاش', 'نقد'],
  'card': ['card', 'credit card', 'debit card', 'visa', 'mastercard', 'pos', 'كارت', 'بطاقة', 'فيزا', 'بطاقة ائتمان'],
  'instapay': ['instapay', 'insta pay', 'انستاباي', 'انستا باي'],
  'bank': ['bank', 'bank transfer', 'transfer', 'wire', 'تحويل', 'تحويل بنكي', 'بنك'],
  'cheque': ['cheque', 'check', 'شيك'],
  'wallet': ['wallet', 'e-wallet', 'ewallet', 'vodafone cash', 'mobile wallet', 'محفظة', 'فودافون كاش', 'محفظة الكترونية'],
};

/// Fatura satırı türü — AppInvoiceLine.kind.
const _lineKinds = <String, List<String>>{
  'service': ['service', 'خدمة', 'خدمه'],
  'labor': ['labor', 'labour', 'workmanship', 'مصنعية', 'اجرة', 'أجرة', 'عمالة'],
  'part': ['part', 'parts', 'spare', 'spare part', 'product', 'item', 'قطعة', 'قطع غيار', 'قطع', 'منتج'],
  'other': ['other', 'misc', 'أخرى', 'اخرى', 'متنوع'],
};

// ───────────────────────── Ortak alanlar ─────────────────────────

const _extId = FieldDef('external_id', 'Source record ID',
    type: FType.id, help: 'ID in the old system. Used to link records across files and to make re-imports safe.', example: 'C-1001');

/// Personel (çalışan) — teknisyenden AYRI bir alandır. Mevcut REVLINE personel profiline
/// (merchants/{mid}/staff) ad, telefon veya e-posta ile bağlanır; kayda staffId + staffName yazılır.
const _staffField = FieldDef('staff_name', 'Staff member',
    help: 'The employee who handled or created the record (service advisor, cashier, receptionist). Linked to an existing REVLINE staff profile by name, phone or email. Not the technician.',
    example: 'Mona Adel');

const _customerRef = FieldDef('customer_id', 'Customer (source ID)',
    type: FType.ref, refEntity: MEntity.customers, help: 'Source ID of the customer this record belongs to.', example: 'C-1001');

const _vehicleRef = FieldDef('vehicle_id', 'Vehicle (source ID)',
    type: FType.ref, refEntity: MEntity.vehicles, help: 'Source ID of the vehicle.', example: 'V-2001');

// ───────────────────────── Varlık şemaları ─────────────────────────

const customersSchema = EntitySchema(
  MEntity.customers,
  [
    _extId,
    FieldDef('name', 'Customer name', required: true, help: 'Full name. Or map First name + Last name.', example: 'Ahmed Mohamed'),
    FieldDef('first_name', 'First name', example: 'Ahmed'),
    FieldDef('last_name', 'Last name', example: 'Mohamed'),
    FieldDef('phone', 'Phone / mobile', type: FType.phone, required: true, help: 'Egyptian mobile or landline. Used for duplicate checks.', example: '01012345678'),
    FieldDef('email', 'Email', type: FType.email, example: 'ahmed@example.com'),
    FieldDef('notes', 'Notes', type: FType.longText, example: 'Prefers morning visits'),
    FieldDef('joined_at', 'Customer since', type: FType.date, example: '2023-04-18'),
    FieldDef('last_visit', 'Last visit', type: FType.date, example: '2025-01-09'),
    FieldDef('tier', 'Loyalty tier', type: FType.enumeration, enumValues: _tiers, example: 'Silver'),
    FieldDef('loyalty_points', 'Loyalty points balance', type: FType.integer, example: '250'),
    FieldDef('total_spend', 'Total spend', type: FType.money, help: 'Lifetime spend carried over from the old system.', example: '18500'),
    FieldDef('visits', 'Number of visits', type: FType.integer, example: '7'),
  ],
  unsupported: [
    UnsupportedField('address', 'Address', 'REVLINE customer profiles have no address field. Kept in the migration archive (invoices can carry the billing address).'),
    UnsupportedField('city', 'City / area', 'No city field on customer profiles. Kept in the migration archive.'),
    UnsupportedField('company', 'Company name', 'No company field on customer profiles. Kept in the migration archive.'),
    UnsupportedField('tax_number', 'Tax number', 'No tax ID on customer profiles. Kept in the migration archive (invoices can carry it).'),
    UnsupportedField('customer_type', 'Customer type', 'REVLINE has no customer type. Kept in the migration archive.'),
    UnsupportedField('customer_status', 'Customer status', 'Customer records have no status. Kept in the migration archive.'),
    UnsupportedField('whatsapp', 'WhatsApp / second phone', 'Only one phone number per customer is supported. Kept in the migration archive.'),
    UnsupportedField('gender', 'Gender', 'Not stored by REVLINE. Kept in the migration archive.'),
    UnsupportedField('birth_date', 'Birth date', 'Not stored by REVLINE. Kept in the migration archive.'),
    UnsupportedField('national_id', 'National ID', 'Government IDs are not stored by REVLINE. Kept in the migration archive.'),
  ],
  notes: 'Imported customers are created as records of your center without a customer-app login. '
      'If the customer later signs up in the REVLINE app, the app creates its own account.',
);

const vehiclesSchema = EntitySchema(
  MEntity.vehicles,
  [
    _extId,
    _customerRef,
    FieldDef('brand', 'Make / brand', example: 'Toyota'),
    FieldDef('model', 'Model', example: 'Corolla'),
    FieldDef('year', 'Model year', type: FType.integer, example: '2019'),
    FieldDef('plate', 'Plate number', help: 'Used for duplicate checks.', example: 'ABC 123'),
    FieldDef('vin', 'VIN / chassis number', example: 'JTDBR32E720123456'),
    FieldDef('color', 'Color', example: 'White'),
    FieldDef('mileage', 'Mileage / odometer (km)', type: FType.integer, example: '84500'),
    FieldDef('next_service_km', 'Next service at (km)', type: FType.integer, example: '90000'),
    FieldDef('last_service', 'Last service date', type: FType.date, example: '2025-01-09'),
    FieldDef('owner_phone', 'Owner phone (for linking)', type: FType.phone,
        help: 'Used to find the owner when no customer ID is available. Never stored on the vehicle.', example: '01012345678'),
  ],
  unsupported: [
    UnsupportedField('engine_number', 'Engine number', 'Vehicles have no engine number field. Kept in the migration archive.'),
    UnsupportedField('fuel_type', 'Fuel type', 'Vehicles have no fuel type field. Kept in the migration archive.'),
    UnsupportedField('transmission', 'Transmission', 'Vehicles have no transmission field. Kept in the migration archive.'),
    UnsupportedField('vehicle_notes', 'Vehicle notes', 'Vehicles have no notes field. Kept in the migration archive.'),
    UnsupportedField('registration_date', 'Registration / license date', 'Not stored on vehicles. Kept in the migration archive.'),
    UnsupportedField('owner_name', 'Owner name', 'The owner is linked through the customer; the name comes from the customer record.'),
  ],
);

const suppliersSchema = EntitySchema(
  MEntity.suppliers,
  [
    _extId,
    FieldDef('name', 'Supplier name', required: true, example: 'Delta Auto Parts'),
    FieldDef('category', 'Category', example: 'Spare parts'),
    FieldDef('contact_name', 'Contact person', example: 'Mahmoud Saeed'),
    FieldDef('phone', 'Phone', type: FType.phone, example: '0233445566'),
    FieldDef('email', 'Email', type: FType.email, example: 'sales@delta.example'),
    FieldDef('city', 'City', example: 'Cairo'),
    FieldDef('address', 'Address', type: FType.longText, example: '12 Gameat El Dowal St'),
    FieldDef('products', 'Products supplied', type: FType.list, help: 'Separate with commas.', example: 'Filters, Brake pads'),
    FieldDef('payment_terms', 'Payment terms (days)', type: FType.integer, help: '0 = cash. "Net 30" is read as 30.', example: '30'),
    FieldDef('lead_time_days', 'Lead time (days)', type: FType.integer, example: '3'),
    FieldDef('opening_balance', 'Opening balance owed', type: FType.money, example: '4500'),
    FieldDef('rating', 'Rating (0-5)', type: FType.decimal, example: '4.5'),
    FieldDef('notes', 'Notes', type: FType.longText),
    FieldDef('active', 'Active', type: FType.boolean, example: 'yes'),
  ],
  unsupported: [
    UnsupportedField('tax_number', 'Tax number', 'Suppliers have no tax ID field. Kept in the migration archive.'),
    UnsupportedField('website', 'Website', 'Suppliers have no website field. Kept in the migration archive.'),
  ],
);

const inventorySchema = EntitySchema(
  MEntity.inventory,
  [
    _extId,
    FieldDef('name', 'Item name', required: true, example: 'Oil filter'),
    FieldDef('sku', 'SKU / item code', help: 'Used for duplicate checks.', example: 'OF-1022'),
    FieldDef('barcode', 'Barcode', example: '6221234567890'),
    FieldDef('brand', 'Brand', example: 'Bosch'),
    FieldDef('category', 'Category', example: 'Filters'),
    FieldDef('unit', 'Unit', example: 'pcs'),
    FieldDef('description', 'Description', type: FType.longText),
    FieldDef('stock', 'Quantity in stock', type: FType.decimal, example: '24'),
    FieldDef('reorder_point', 'Minimum stock', type: FType.decimal, example: '5'),
    FieldDef('max_stock', 'Maximum stock', type: FType.decimal, example: '60'),
    FieldDef('cost_price', 'Cost / purchase price', type: FType.money, example: '85'),
    FieldDef('sell_price', 'Selling price', type: FType.money, example: '140'),
    FieldDef('location', 'Storage location', example: 'Shelf B2'),
    FieldDef('supplier_id', 'Supplier (source ID)', type: FType.ref, refEntity: MEntity.suppliers, example: 'S-301'),
    FieldDef('supplier_name', 'Supplier name', example: 'Delta Auto Parts'),
    FieldDef('compatible', 'Compatible vehicles', type: FType.list, example: 'Corolla, Elantra'),
    FieldDef('notes', 'Notes', type: FType.longText),
    FieldDef('active', 'Active', type: FType.boolean, example: 'yes'),
  ],
);

const appointmentsSchema = EntitySchema(
  MEntity.appointments,
  [
    _extId,
    _customerRef,
    _vehicleRef,
    FieldDef('customer_name', 'Customer name', example: 'Ahmed Mohamed'),
    FieldDef('customer_phone', 'Customer phone', type: FType.phone, example: '01012345678'),
    FieldDef('plate', 'Plate number', example: 'ABC 123'),
    FieldDef('date', 'Appointment date', type: FType.dateTime, required: true, example: '2025-02-14 10:30'),
    FieldDef('time', 'Appointment time', type: FType.time, example: '10:30'),
    FieldDef('duration_minutes', 'Duration (minutes)', type: FType.integer, example: '60'),
    FieldDef('service', 'Service type', example: 'Oil change'),
    FieldDef('price', 'Price', type: FType.money, example: '650'),
    FieldDef('technician', 'Technician', example: 'Karim'),
    _staffField,
    FieldDef('status', 'Appointment status', type: FType.enumeration, enumValues: _appointmentStatus, example: 'confirmed'),
    FieldDef('notes', 'Notes', type: FType.longText),
    FieldDef('created_at', 'Created date', type: FType.dateTime),
  ],
);

const _jobFields = <FieldDef>[
  _extId,
  FieldDef('job_number', 'Job / work order number', help: 'Kept as a reference. REVLINE assigns its own JO- code.', example: 'WO-5521'),
  _customerRef,
  _vehicleRef,
  FieldDef('customer_name', 'Customer name', example: 'Ahmed Mohamed'),
  FieldDef('customer_phone', 'Customer phone', type: FType.phone, example: '01012345678'),
  FieldDef('plate', 'Plate number', example: 'ABC 123'),
  FieldDef('vehicle_label', 'Vehicle description', example: 'Toyota Corolla 2019'),
  FieldDef('service', 'Service / work description', example: 'Front brake service'),
  FieldDef('complaint', 'Customer complaint', type: FType.longText, example: 'Noise when braking'),
  FieldDef('diagnosis', 'Diagnosis', type: FType.longText, help: 'Added to the job notes.', example: 'Worn pads'),
  FieldDef('technician', 'Technician / mechanic', example: 'Karim'),
  _staffField,
  FieldDef('labor_cost', 'Labor cost', type: FType.money, example: '400'),
  FieldDef('parts_cost', 'Parts cost', type: FType.money, example: '900'),
  FieldDef('total_cost', 'Total cost', type: FType.money, example: '1300'),
  FieldDef('mileage_in', 'Mileage in (km)', type: FType.integer, example: '84500'),
  FieldDef('mileage_out', 'Mileage out (km)', type: FType.integer),
  FieldDef('estimate_hours', 'Estimated hours', type: FType.decimal, example: '2'),
  FieldDef('notes', 'Internal notes', type: FType.longText),
  FieldDef('customer_notes', 'Customer notes', type: FType.longText, help: 'Added to the job notes.'),
];

const jobOrdersSchema = EntitySchema(
  MEntity.jobOrders,
  [
    ..._jobFields,
    FieldDef('status', 'Job status / stage', type: FType.enumeration, enumValues: _jobStages, example: 'repairing'),
    FieldDef('priority', 'Priority', type: FType.boolean, help: 'High / urgent = priority job.', example: 'yes'),
    FieldDef('check_in_date', 'Check-in date', type: FType.dateTime, example: '2025-01-09 09:15'),
    FieldDef('completed_at', 'Completion date', type: FType.dateTime),
    FieldDef('delivered_at', 'Delivery date', type: FType.dateTime),
  ],
  unsupported: [
    UnsupportedField('discount', 'Discount', 'Discounts belong to invoices in REVLINE. Import them with the invoice.'),
    UnsupportedField('tax', 'Tax / VAT', 'Tax belongs to invoices in REVLINE. Import it with the invoice.'),
    UnsupportedField('payment_status', 'Payment status', 'Payment status belongs to invoices in REVLINE. Import it with the invoice.'),
    UnsupportedField('expected_completion', 'Expected completion date', 'Use "Estimated hours". Kept in the migration archive.'),
    UnsupportedField('branch_id', 'Branch ID', 'Ignored for security: the branch always comes from your current REVLINE branch.'),
  ],
);

const serviceHistorySchema = EntitySchema(
  MEntity.serviceHistory,
  [
    ..._jobFields,
    FieldDef('service_date', 'Service date', type: FType.dateTime, required: true, example: '2024-11-02'),
  ],
  unsupported: [
    UnsupportedField('branch_id', 'Branch ID', 'Ignored for security: the branch always comes from your current REVLINE branch.'),
    UnsupportedField('discount', 'Discount', 'Discounts belong to invoices in REVLINE. Import them with the invoice.'),
  ],
  notes: 'Service history records become delivered job orders, so they appear on the vehicle history and in reports.',
);

const invoicesSchema = EntitySchema(
  MEntity.invoices,
  [
    _extId,
    FieldDef('number', 'Invoice number', help: 'Kept when unique; otherwise REVLINE numbers it.', example: 'INV-0931'),
    _customerRef,
    _vehicleRef,
    FieldDef('job_order_id', 'Job order (source ID)', type: FType.ref, refEntity: MEntity.jobOrders, example: 'J-7781'),
    FieldDef('customer_name', 'Customer name', example: 'Ahmed Mohamed'),
    FieldDef('customer_phone', 'Customer phone', type: FType.phone, example: '01012345678'),
    FieldDef('customer_email', 'Customer email', type: FType.email),
    FieldDef('customer_address', 'Billing address', type: FType.longText),
    FieldDef('customer_tax_id', 'Customer tax ID'),
    FieldDef('plate', 'Plate number', example: 'ABC 123'),
    FieldDef('vehicle_label', 'Vehicle description', example: 'Toyota Corolla 2019'),
    FieldDef('mileage', 'Mileage (km)', type: FType.integer),
    FieldDef('issued_at', 'Invoice date', type: FType.date, required: true, example: '2025-01-09'),
    FieldDef('due_at', 'Due date', type: FType.date, example: '2025-01-23'),
    FieldDef('description', 'Description', help: 'Used as the line title when no line items are imported.', example: 'Brake service'),
    FieldDef('subtotal', 'Subtotal', type: FType.money, example: '1300'),
    FieldDef('labor_amount', 'Labor amount', type: FType.money, example: '400'),
    FieldDef('parts_amount', 'Parts amount', type: FType.money, example: '900'),
    FieldDef('discount_amount', 'Discount (amount)', type: FType.money, example: '100'),
    FieldDef('discount_percent', 'Discount (%)', type: FType.decimal),
    FieldDef('tax_amount', 'Tax / VAT amount', type: FType.money, example: '168'),
    FieldDef('tax_rate', 'Tax / VAT rate (%)', type: FType.decimal, example: '14'),
    FieldDef('total', 'Total amount', type: FType.money, example: '1368'),
    FieldDef('paid_amount', 'Paid amount', type: FType.money, example: '1368'),
    FieldDef('balance', 'Remaining balance', type: FType.money, exportOnly: true, help: 'Used to check totals only.'),
    FieldDef('payment_method', 'Payment method', type: FType.enumeration, enumValues: _paymentMethods, example: 'cash'),
    FieldDef('status', 'Invoice status', type: FType.enumeration, enumValues: _invoiceStatus, example: 'paid'),
    FieldDef('paid_at', 'Payment date', type: FType.date),
    _staffField,
    FieldDef('notes', 'Notes', type: FType.longText),
  ],
  unsupported: [
    UnsupportedField('branch_id', 'Branch ID', 'Ignored for security: the branch always comes from your current REVLINE branch.'),
  ],
  notes: 'Imported invoices never change stock levels.',
);

const invoiceLinesSchema = EntitySchema(
  MEntity.invoiceLines,
  [
    FieldDef('invoice_id', 'Invoice (source ID)', type: FType.ref, refEntity: MEntity.invoices, required: true, example: 'I-9001'),
    FieldDef('title', 'Item / service', required: true, example: 'Brake pads'),
    FieldDef('description', 'Description'),
    FieldDef('qty', 'Quantity', type: FType.decimal, example: '2'),
    FieldDef('unit_price', 'Unit price', type: FType.money, example: '450'),
    FieldDef('amount', 'Line total', type: FType.money, help: 'Used when no unit price is given.', example: '900'),
    FieldDef('kind', 'Line type', type: FType.enumeration, enumValues: _lineKinds, example: 'part'),
    FieldDef('unit', 'Unit', example: 'pcs'),
  ],
);

const Map<MEntity, EntitySchema> kSchemas = {
  MEntity.customers: customersSchema,
  MEntity.vehicles: vehiclesSchema,
  MEntity.suppliers: suppliersSchema,
  MEntity.inventory: inventorySchema,
  MEntity.appointments: appointmentsSchema,
  MEntity.jobOrders: jobOrdersSchema,
  MEntity.serviceHistory: serviceHistorySchema,
  MEntity.invoices: invoicesSchema,
  MEntity.invoiceLines: invoiceLinesSchema,
};

EntitySchema schemaOf(MEntity e) => kSchemas[e]!;

/// Alanlar arası "biri yeterli" zorunlulukları (ör. ad YA DA ad+soyad).
bool requiredSatisfied(MEntity e, String fieldKey, Set<String> mappedTargets) {
  if (mappedTargets.contains(fieldKey)) return true;
  if (e == MEntity.customers && fieldKey == 'name') {
    return mappedTargets.contains('first_name') || mappedTargets.contains('last_name');
  }
  return false;
}

/// Kaynak dosyadan GELEN ve hiçbir zaman güvenilmeyen alanlar (çok kiracılı izolasyon).
const kNeverTrustedSourceKeys = <String>{'merchant id', 'merchantid', 'mid', 'tenant id', 'tenant', 'branch id', 'branchid', 'company id'};
