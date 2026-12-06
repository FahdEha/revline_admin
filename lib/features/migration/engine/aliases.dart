// lib/features/migration/engine/aliases.dart
//
// Çok dilli takma ad sözlüğü (İngilizce, kısaltmalar, veritabanı adları, Mısır Arapçası, MSA).
//
// GENİŞLETME: Yeni bir takma ad eklemek için ilgili listeye bir satır eklemek yeterlidir; motor
// kodu değişmez. Yazım biçimi önemli değildir: "Customer_Name", "customerName", "customer-name"
// hepsi aynı biçime (normalizeHeader) indirgenir. Arapça harekeler ve elif/ya/ta-marbuta
// farkları da eşlemede yok sayılır.
//
// Aynı takma ad bir varlıkta iki alana yazılırsa motor "belirsiz" der ve kullanıcıya sorar
// (ör. faturada "status" hem fatura hem ödeme durumu olabilir).

import 'schema.dart';

// Ortak gruplar ----------------------------------------------------------------

const _sourceIdBase = [
  'id', 'record id', 'row id', 'ref', 'reference', 'ref no', 'reference number', 'external id', 'ext id', 'source id',
  'legacy id', 'old id', 'key', 'uid', 'guid', 'pk', 'رقم', 'المعرف', 'معرف', 'رقم السجل', 'م', 'مسلسل',
];

/// Envanter dışındaki varlıklarda "code" kaydın kimliğidir (envanterde SKU'dur).
const _sourceId = [..._sourceIdBase, 'code', 'serial', 'sn', 'كود', 'الكود'];

const _customerId = [
  'customer id', 'customer code', 'customer no', 'customer number', 'customer ref', 'client id', 'client code', 'client no',
  'client number', 'account id', 'account no', 'account number', 'account code', 'owner id', 'owner code', 'cust id', 'cust no',
  'custid', 'customerid', 'clientid', 'cid', 'customer key', 'fk customer', 'customer fk',
  'كود العميل', 'رقم العميل', 'معرف العميل', 'كود الزبون', 'رقم الزبون', 'رقم الحساب', 'كود الحساب', 'كود المالك', 'رقم المالك',
];

const _vehicleId = [
  'vehicle id', 'vehicle code', 'vehicle no', 'vehicle ref', 'car id', 'car code', 'car no', 'auto id', 'unit id', 'vid',
  'vehicleid', 'carid', 'fk vehicle', 'vehicle fk', 'كود السيارة', 'رقم السيارة الداخلي', 'معرف السيارة', 'كود العربية', 'كود المركبة',
];

const _customerName = [
  'customer', 'customer name', 'customer full name', 'customer fullname', 'client', 'client name', 'client full name',
  'full name', 'fullname', 'name', 'owner', 'owner name', 'account name', 'contact name', 'cust name', 'customername', 'clientname',
  'اسم العميل', 'اسم الزبون', 'العميل', 'الزبون', 'الاسم', 'اسم', 'الاسم بالكامل', 'الاسم الكامل', 'اسم صاحب السيارة', 'صاحب السيارة',
  'اسم المالك', 'المالك', 'اسم صاحب العربية', 'صاحب العربية',
];

const _phone = [
  'phone', 'phone number', 'phone no', 'mobile', 'mobile number', 'mobile no', 'mob', 'mob no', 'cell', 'cell phone', 'cellphone',
  'telephone', 'tel', 'tel no', 'contact', 'contact number', 'contact no', 'contact phone', 'primary phone', 'phone 1', 'mobile 1',
  'gsm', 'msisdn', 'customer phone', 'customer mobile', 'client phone', 'client mobile', 'phonenumber', 'mobilenumber',
  'رقم الهاتف', 'الهاتف', 'هاتف', 'رقم الموبايل', 'الموبايل', 'موبايل', 'رقم التليفون', 'التليفون', 'تليفون', 'رقم الجوال', 'الجوال',
  'جوال', 'رقم المحمول', 'المحمول', 'محمول', 'التلفون', 'رقم التلفون', 'تلفون', 'رقم التواصل', 'رقم العميل للتواصل', 'موبايل العميل', 'تليفون العميل',
];

const _email = [
  'email', 'e mail', 'email address', 'mail', 'e mail address', 'customer email', 'client email', 'contact email',
  'البريد الالكتروني', 'البريد الإلكتروني', 'البريد', 'بريد الكتروني', 'ايميل', 'الايميل', 'إيميل', 'الإيميل', 'ميل',
];

const _plate = [
  'plate', 'plate number', 'plate no', 'plate num', 'number plate', 'license plate', 'licence plate', 'license', 'license no',
  'license number', 'licence number', 'registration', 'registration number', 'registration no', 'reg', 'reg no', 'reg number',
  'rego', 'tag', 'tag number', 'car plate', 'vehicle plate', 'plates', 'plateno', 'licenseplate', 'car number', 'vehicle number',
  'رقم اللوحة', 'اللوحة', 'لوحة', 'رقم اللوحه', 'اللوحه', 'رقم السيارة', 'رقم العربية', 'رقم العربيه', 'نمرة', 'النمرة', 'النمره',
  'رقم النمرة', 'رقم الرخصة', 'لوحة السيارة', 'رقم المركبة', 'لوحات',
];

const _vehicleLabel = [
  'vehicle', 'car', 'automobile', 'vehicle description', 'vehicle details', 'car details', 'vehicle info', 'vehicle name',
  'make model', 'make and model', 'car model', 'المركبة', 'السيارة', 'العربية', 'العربيه', 'بيانات السيارة', 'نوع وموديل السيارة',
];

const _technician = [
  'technician', 'tech', 'mechanic', 'assigned to', 'assigned technician', 'technician name', 'mechanic name', 'worker',
  'engineer', 'الفني', 'فني', 'اسم الفني', 'الميكانيكي', 'ميكانيكي', 'الصنايعي', 'صنايعي', 'المهندس', 'العامل',
];

/// Personel (teknisyen DEĞİL): servis danışmanı, kasiyer, kaydı açan çalışan.
const _staff = [
  'staff', 'staff name', 'staff member', 'employee', 'employee name', 'created by', 'opened by', 'issued by', 'entered by',
  'handled by', 'user', 'username', 'service advisor', 'advisor', 'sa', 'receptionist', 'cashier', 'sales person', 'salesperson',
  'الموظف', 'اسم الموظف', 'موظف', 'الموظف المسؤول', 'المستخدم', 'بواسطة', 'مستشار الخدمة', 'موظف الاستقبال', 'المستشار', 'الكاشير',
  'المحاسب', 'منشئ الفاتورة', 'اسم المستخدم',
];

const _notes = [
  'notes', 'note', 'remarks', 'remark', 'comments', 'comment', 'memo', 'observations', 'details',
  'ملاحظات', 'ملاحظة', 'ملاحظه', 'تعليق', 'تعليقات', 'ملحوظة', 'ملحوظات',
];

const _active = [
  'active', 'is active', 'enabled', 'status active', 'status', 'state', 'نشط', 'فعال', 'الحالة', 'حالة', 'مفعل',
];

// Varlık sözlükleri ------------------------------------------------------------

final Map<MEntity, Map<String, List<String>>> kAliases = {
  MEntity.customers: {
    'external_id': [..._sourceId, ..._customerId],
    'name': _customerName,
    'first_name': ['first name', 'firstname', 'fname', 'given name', 'forename', 'first', 'الاسم الأول', 'الاسم الاول', 'اسم أول'],
    'last_name': ['last name', 'lastname', 'lname', 'surname', 'family name', 'last', 'اسم العائلة', 'اللقب', 'الاسم الأخير', 'اسم العيلة'],
    'phone': _phone,
    'email': _email,
    'notes': [..._notes, 'description', 'customer notes', 'الوصف', 'وصف'],
    'joined_at': [
      'created', 'created at', 'created date', 'creation date', 'date created', 'registration date', 'registered', 'registered at',
      'join date', 'joined', 'joined at', 'customer since', 'since', 'signup date', 'start date', 'opened', 'date added', 'added on',
      'تاريخ التسجيل', 'تاريخ الإنشاء', 'تاريخ الانشاء', 'تاريخ الاضافة', 'تاريخ الإضافة', 'عميل منذ', 'تاريخ الانضمام',
    ],
    'last_visit': ['last visit', 'last visit date', 'last service', 'last seen', 'last activity', 'اخر زيارة', 'آخر زيارة', 'تاريخ اخر زيارة'],
    'tier': ['tier', 'level', 'loyalty tier', 'loyalty level', 'membership', 'membership level', 'class', 'grade', 'category', 'المستوى', 'الفئة', 'العضوية', 'مستوى الولاء', 'الدرجة'],
    'loyalty_points': [
      'points', 'loyalty points', 'reward points', 'points balance', 'current points', 'balance points', 'loyalty balance',
      'current balance', 'النقاط', 'نقاط', 'رصيد النقاط', 'نقاط الولاء', 'النقاط الحالية', 'رصيد الولاء',
    ],
    'total_spend': [
      'total spend', 'total spent', 'lifetime value', 'ltv', 'total purchases', 'total sales', 'spend', 'revenue', 'total amount',
      'اجمالي المشتريات', 'إجمالي المشتريات', 'اجمالي الانفاق', 'إجمالي الإنفاق', 'اجمالي المبيعات', 'اجمالي المدفوعات',
    ],
    'visits': ['visits', 'visit count', 'number of visits', 'no of visits', 'total visits', 'عدد الزيارات', 'الزيارات', 'زيارات'],
    // bilinen ama desteklenmeyen
    'address': ['address', 'customer address', 'street', 'street address', 'location', 'full address', 'address 1', 'address line 1', 'العنوان', 'عنوان', 'عنوان العميل', 'الشارع'],
    'city': ['city', 'area', 'district', 'region', 'governorate', 'state', 'zone', 'المدينة', 'المنطقة', 'المحافظة', 'الحي'],
    'company': ['company', 'company name', 'organization', 'organisation', 'business name', 'employer', 'الشركة', 'اسم الشركة', 'المؤسسة', 'جهة العمل'],
    'tax_number': ['tax number', 'tax id', 'tax no', 'vat number', 'vat no', 'trn', 'tin', 'الرقم الضريبي', 'رقم التسجيل الضريبي', 'البطاقة الضريبية'],
    'customer_type': ['customer type', 'client type', 'type', 'account type', 'segment', 'نوع العميل', 'النوع', 'نوع الحساب'],
    'customer_status': ['customer status', 'account status', 'client status', 'حالة العميل', 'حالة الحساب'],
    'whatsapp': ['whatsapp', 'whats app', 'whatsapp number', 'wa', 'phone 2', 'mobile 2', 'alternate phone', 'alt phone', 'second phone', 'other phone', 'واتساب', 'واتس', 'رقم الواتساب', 'رقم الواتس', 'موبايل 2', 'هاتف اخر', 'هاتف آخر'],
    'gender': ['gender', 'sex', 'النوع الاجتماعي', 'الجنس'],
    'birth_date': ['birth date', 'birthday', 'date of birth', 'dob', 'تاريخ الميلاد', 'عيد الميلاد'],
    'national_id': ['national id', 'national number', 'id number', 'ssn', 'passport', 'الرقم القومي', 'رقم البطاقة', 'جواز السفر'],
  },
  MEntity.vehicles: {
    'external_id': [..._sourceId, ..._vehicleId],
    'customer_id': _customerId,
    'brand': ['make', 'brand', 'manufacturer', 'car make', 'vehicle make', 'car brand', 'vehicle brand', 'mfr', 'mark', 'marque', 'الماركة', 'ماركة', 'الماركه', 'الشركة المصنعة', 'المصنع', 'نوع السيارة', 'النوع', 'ماركة السيارة'],
    'model': ['model', 'car model', 'vehicle model', 'model name', 'mdl', 'الموديل', 'موديل', 'موديل السيارة', 'الطراز', 'طراز'],
    'year': ['year', 'model year', 'manufacturing year', 'manufacture year', 'make year', 'production year', 'yr', 'build year', 'سنة الصنع', 'سنة الموديل', 'سنه الصنع', 'السنة', 'سنة', 'سنة التصنيع'],
    'plate': _plate,
    'vin': ['vin', 'vin number', 'vin no', 'chassis', 'chassis number', 'chassis no', 'frame number', 'frame no', 'serial number', 'رقم الشاسيه', 'الشاسيه', 'شاسيه', 'رقم الشاسي', 'رقم الهيكل', 'الشاسيه رقم'],
    'color': ['color', 'colour', 'car color', 'paint', 'exterior color', 'اللون', 'لون', 'لون السيارة'],
    'mileage': ['mileage', 'odometer', 'odo', 'km', 'kms', 'kilometers', 'kilometres', 'current mileage', 'current km', 'reading', 'odometer reading', 'العداد', 'عداد', 'الكيلومترات', 'كيلومترات', 'المسافة المقطوعة', 'قراءة العداد', 'الكيلو'],
    'next_service_km': ['next service km', 'next service', 'next service mileage', 'service due km', 'next oil change', 'الصيانة القادمة', 'الصيانة القادمة كم', 'موعد الصيانة القادمة'],
    'last_service': ['last service', 'last service date', 'last serviced', 'last visit', 'اخر صيانة', 'آخر صيانة', 'تاريخ اخر صيانة'],
    'owner_phone': [..._phone, 'owner phone', 'owner mobile', 'هاتف المالك', 'موبايل المالك', 'رقم المالك'],
    'engine_number': ['engine number', 'engine no', 'motor number', 'motor no', 'engine', 'رقم الموتور', 'رقم المحرك', 'الموتور', 'المحرك'],
    'fuel_type': ['fuel', 'fuel type', 'gas type', 'نوع الوقود', 'الوقود', 'بنزين', 'نوع البنزين'],
    'transmission': ['transmission', 'gearbox', 'gear', 'trans', 'ناقل الحركة', 'الفتيس', 'فتيس', 'نوع الفتيس'],
    'vehicle_notes': _notes,
    'registration_date': ['registration date', 'license date', 'license expiry', 'license expiration', 'تاريخ الترخيص', 'تاريخ الرخصة', 'انتهاء الرخصة'],
    'owner_name': _customerName,
  },
  MEntity.suppliers: {
    'external_id': [..._sourceId, 'supplier id', 'supplier code', 'supplier no', 'vendor id', 'vendor code', 'vendor no', 'كود المورد', 'رقم المورد'],
    'name': ['supplier', 'supplier name', 'vendor', 'vendor name', 'company', 'company name', 'name', 'business name', 'المورد', 'اسم المورد', 'الشركة', 'اسم الشركة', 'الاسم', 'اسم'],
    'category': ['category', 'type', 'supplier type', 'vendor type', 'class', 'group', 'الفئة', 'التصنيف', 'النوع', 'نوع المورد', 'المجموعة'],
    'contact_name': ['contact', 'contact name', 'contact person', 'person', 'representative', 'rep', 'sales rep', 'المسؤول', 'اسم المسؤول', 'الشخص المسؤول', 'المندوب', 'اسم المندوب', 'جهة الاتصال'],
    'phone': _phone,
    'email': _email,
    'city': ['city', 'area', 'district', 'governorate', 'region', 'المدينة', 'المنطقة', 'المحافظة'],
    'address': ['address', 'street', 'location', 'full address', 'العنوان', 'عنوان', 'عنوان المورد'],
    'products': ['products', 'items', 'supplies', 'products supplied', 'what they sell', 'المنتجات', 'الأصناف', 'الاصناف', 'المنتجات الموردة'],
    'payment_terms': ['payment terms', 'terms', 'credit days', 'credit terms', 'net days', 'due days', 'شروط الدفع', 'مدة السداد', 'أيام الائتمان', 'ايام الاجل', 'الأجل', 'الاجل'],
    'lead_time_days': ['lead time', 'lead time days', 'delivery days', 'delivery time', 'مدة التوريد', 'مدة التسليم', 'أيام التوريد'],
    'opening_balance': ['opening balance', 'balance', 'balance due', 'amount owed', 'payable', 'outstanding', 'debt', 'الرصيد', 'رصيد افتتاحي', 'الرصيد الافتتاحي', 'المستحق', 'مديونية', 'المديونية'],
    'rating': ['rating', 'rate', 'score', 'stars', 'التقييم', 'تقييم'],
    'notes': _notes,
    'active': _active,
    'tax_number': ['tax number', 'tax id', 'tax no', 'vat number', 'trn', 'الرقم الضريبي', 'البطاقة الضريبية'],
    'website': ['website', 'web', 'url', 'site', 'الموقع', 'الموقع الالكتروني'],
  },
  MEntity.inventory: {
    'external_id': [..._sourceIdBase, 'item id', 'product id', 'stock id', 'part id', 'كود الصنف الداخلي', 'معرف الصنف'],
    'name': ['item', 'item name', 'product', 'product name', 'part', 'part name', 'name', 'title', 'الصنف', 'اسم الصنف', 'المنتج', 'اسم المنتج', 'القطعة', 'اسم القطعة', 'الاسم', 'اسم', 'البيان'],
    'sku': ['sku', 'item code', 'product code', 'part number', 'part no', 'part code', 'code', 'article', 'article number', 'catalog number', 'oem', 'oem number', 'stock code', 'كود الصنف', 'كود', 'الكود', 'رقم القطعة', 'كود المنتج', 'رقم الصنف'],
    'barcode': ['barcode', 'bar code', 'ean', 'upc', 'gtin', 'الباركود', 'باركود'],
    'brand': ['brand', 'make', 'manufacturer', 'الماركة', 'ماركة', 'الشركة المصنعة'],
    'category': ['category', 'group', 'type', 'class', 'family', 'الفئة', 'التصنيف', 'المجموعة', 'النوع', 'القسم'],
    'unit': ['unit', 'uom', 'unit of measure', 'measure', 'الوحدة', 'وحدة', 'وحدة القياس'],
    'description': ['description', 'details', 'long description', 'specs', 'specification', 'الوصف', 'وصف', 'التفاصيل', 'المواصفات'],
    'stock': ['quantity', 'qty', 'stock', 'stock quantity', 'on hand', 'qty on hand', 'in stock', 'available', 'balance', 'current stock', 'count', 'الكمية', 'كمية', 'الرصيد', 'المخزون', 'الكمية المتاحة', 'العدد', 'الموجود'],
    'reorder_point': ['minimum stock', 'min stock', 'min qty', 'minimum', 'min', 'reorder point', 'reorder level', 'safety stock', 'الحد الأدنى', 'الحد الادنى', 'حد الطلب', 'أقل كمية'],
    'max_stock': ['maximum stock', 'max stock', 'max qty', 'maximum', 'max', 'الحد الأقصى', 'الحد الاقصى', 'أقصى كمية'],
    'cost_price': ['cost', 'cost price', 'purchase price', 'buy price', 'buying price', 'unit cost', 'landed cost', 'سعر الشراء', 'التكلفة', 'تكلفة', 'سعر التكلفة', 'سعر الجملة'],
    'sell_price': ['price', 'selling price', 'sale price', 'sell price', 'retail price', 'unit price', 'list price', 'سعر البيع', 'السعر', 'سعر', 'سعر القطاعي', 'سعر المستهلك'],
    'location': ['location', 'bin', 'shelf', 'rack', 'warehouse', 'storage', 'store location', 'الموقع', 'الرف', 'المخزن', 'مكان التخزين'],
    'supplier_id': ['supplier id', 'supplier code', 'vendor id', 'vendor code', 'supplier no', 'كود المورد', 'رقم المورد'],
    'supplier_name': ['supplier', 'supplier name', 'vendor', 'vendor name', 'المورد', 'اسم المورد'],
    'compatible': ['compatible', 'compatible vehicles', 'fits', 'fitment', 'applications', 'car models', 'السيارات المتوافقة', 'يناسب', 'متوافق مع'],
    'notes': _notes,
    'active': _active,
  },
  MEntity.appointments: {
    'external_id': [..._sourceId, 'appointment id', 'booking id', 'reservation id', 'appointment no', 'booking no', 'رقم الحجز', 'رقم الموعد', 'كود الحجز'],
    'customer_id': _customerId,
    'vehicle_id': _vehicleId,
    'customer_name': _customerName,
    'customer_phone': _phone,
    'plate': _plate,
    'date': ['date', 'appointment date', 'booking date', 'scheduled date', 'scheduled', 'scheduled at', 'start', 'start date', 'start time', 'date time', 'datetime', 'when', 'التاريخ', 'تاريخ', 'تاريخ الموعد', 'تاريخ الحجز', 'الموعد', 'ميعاد', 'الميعاد'],
    'time': ['time', 'appointment time', 'booking time', 'slot', 'hour', 'الوقت', 'وقت', 'الساعة', 'ساعة', 'وقت الموعد'],
    'duration_minutes': ['duration', 'duration minutes', 'minutes', 'length', 'المدة', 'مدة', 'المدة بالدقائق'],
    'service': ['service', 'service type', 'service name', 'type', 'reason', 'purpose', 'job type', 'الخدمة', 'خدمة', 'نوع الخدمة', 'سبب الزيارة', 'نوع الصيانة'],
    'price': ['price', 'amount', 'cost', 'estimate', 'quoted price', 'السعر', 'سعر', 'التكلفة', 'المبلغ'],
    'technician': _technician,
    'staff_name': _staff,
    'status': ['status', 'appointment status', 'booking status', 'state', 'الحالة', 'حالة', 'حالة الحجز', 'حالة الموعد'],
    'notes': [..._notes, 'description', 'الوصف'],
    'created_at': ['created', 'created at', 'created date', 'booked at', 'booked on', 'تاريخ الإنشاء', 'تاريخ الانشاء', 'تاريخ التسجيل'],
  },
  MEntity.jobOrders: _jobAliases(serviceHistory: false),
  MEntity.serviceHistory: _jobAliases(serviceHistory: true),
  MEntity.invoices: {
    'external_id': [..._sourceId, 'invoice id', 'bill id', 'receipt id', 'معرف الفاتورة', 'كود الفاتورة'],
    'number': ['invoice number', 'invoice no', 'invoice num', 'invoice', 'inv no', 'inv number', 'bill number', 'bill no', 'receipt number', 'receipt no', 'document number', 'doc no', 'number', 'no', 'رقم الفاتورة', 'رقم الفاتوره', 'الفاتورة', 'رقم الإيصال', 'رقم الايصال', 'رقم المستند'],
    'customer_id': _customerId,
    'vehicle_id': _vehicleId,
    'job_order_id': ['job order id', 'job id', 'work order id', 'repair order id', 'job no', 'job number', 'wo id', 'ro id', 'wo no', 'ro no', 'job ref', 'رقم أمر الشغل', 'رقم امر الشغل', 'أمر الشغل', 'امر الشغل', 'رقم أمر العمل', 'رقم امر العمل', 'أمر العمل'],
    'customer_name': _customerName,
    'customer_phone': _phone,
    'customer_email': _email,
    'customer_address': ['address', 'billing address', 'customer address', 'bill to address', 'العنوان', 'عنوان العميل', 'عنوان الفاتورة'],
    'customer_tax_id': ['tax number', 'tax id', 'customer tax id', 'vat number', 'trn', 'الرقم الضريبي', 'البطاقة الضريبية', 'الرقم الضريبي للعميل'],
    'plate': _plate,
    'vehicle_label': _vehicleLabel,
    'mileage': ['mileage', 'odometer', 'km', 'kms', 'العداد', 'الكيلومترات', 'قراءة العداد'],
    'issued_at': ['date', 'invoice date', 'issue date', 'issued', 'issued at', 'issued on', 'bill date', 'billing date', 'created', 'created at', 'document date', 'التاريخ', 'تاريخ', 'تاريخ الفاتورة', 'تاريخ الاصدار', 'تاريخ الإصدار'],
    'due_at': ['due date', 'due', 'due on', 'payment due', 'تاريخ الاستحقاق', 'الاستحقاق', 'موعد السداد'],
    'description': ['description', 'service', 'details', 'item', 'items', 'work description', 'البيان', 'الوصف', 'التفاصيل', 'الخدمة'],
    'subtotal': ['subtotal', 'sub total', 'net', 'net amount', 'amount before tax', 'before tax', 'gross', 'المجموع', 'الاجمالي قبل الضريبة', 'الإجمالي قبل الضريبة', 'المجموع الفرعي', 'الصافي قبل الضريبة'],
    'labor_amount': ['labor', 'labour', 'labor amount', 'labor cost', 'labour cost', 'labor total', 'workmanship', 'service charge', 'المصنعية', 'مصنعية', 'اجرة اليد', 'أجرة اليد', 'قيمة المصنعية', 'تكلفة العمالة'],
    'parts_amount': ['parts', 'parts amount', 'parts cost', 'parts total', 'spare parts', 'materials', 'قطع الغيار', 'قيمة قطع الغيار', 'تكلفة القطع', 'الخامات'],
    'discount_amount': ['discount', 'discount amount', 'disc', 'disc amount', 'rebate', 'الخصم', 'خصم', 'قيمة الخصم'],
    'discount_percent': ['discount percent', 'discount %', 'discount rate', 'disc percent', 'disc %', 'نسبة الخصم', 'الخصم %'],
    'tax_amount': ['tax', 'tax amount', 'vat', 'vat amount', 'sales tax', 'gst', 'الضريبة', 'ضريبة', 'قيمة الضريبة', 'ضريبة القيمة المضافة', 'قيمة الضريبة المضافة'],
    'tax_rate': ['tax rate', 'tax percent', 'vat rate', 'vat percent', 'tax %', 'vat %', 'نسبة الضريبة', 'الضريبة %'],
    'total': ['total', 'total amount', 'grand total', 'amount', 'invoice total', 'final amount', 'net total', 'amount due', 'total due', 'الاجمالي', 'الإجمالي', 'اجمالي', 'إجمالي', 'المبلغ', 'المبلغ الاجمالي', 'الصافي', 'صافي الفاتورة', 'قيمة الفاتورة'],
    'paid_amount': ['paid', 'paid amount', 'amount paid', 'payment', 'payments', 'received', 'amount received', 'collected', 'المدفوع', 'مدفوع', 'المبلغ المدفوع', 'المحصل', 'المسدد', 'المقبوض'],
    'balance': ['balance', 'remaining', 'remaining balance', 'balance due', 'outstanding', 'unpaid', 'المتبقي', 'الباقي', 'المتبقى', 'الرصيد', 'المستحق'],
    'payment_method': ['payment method', 'payment type', 'method', 'paid by', 'payment mode', 'tender', 'طريقة الدفع', 'وسيلة الدفع', 'نوع الدفع'],
    'status': ['status', 'invoice status', 'payment status', 'state', 'paid status', 'الحالة', 'حالة الفاتورة', 'حالة الدفع', 'حالة السداد'],
    'paid_at': ['paid at', 'paid on', 'payment date', 'paid date', 'date paid', 'تاريخ الدفع', 'تاريخ السداد', 'تاريخ التحصيل'],
    'notes': _notes,
    'branch_id': ['branch', 'branch id', 'branch code', 'location id', 'الفرع', 'كود الفرع'],
    'staff_name': _staff,
  },
  MEntity.invoiceLines: {
    'invoice_id': ['invoice id', 'invoice', 'invoice no', 'invoice number', 'inv id', 'bill id', 'parent id', 'رقم الفاتورة', 'الفاتورة', 'كود الفاتورة'],
    'title': ['item', 'item name', 'name', 'title', 'product', 'service', 'part', 'line', 'line item', 'الصنف', 'البند', 'الخدمة', 'القطعة', 'الاسم', 'البيان'],
    'description': ['description', 'details', 'note', 'الوصف', 'التفاصيل'],
    'qty': ['qty', 'quantity', 'count', 'units', 'الكمية', 'كمية', 'العدد'],
    'unit_price': ['unit price', 'price', 'rate', 'each', 'price each', 'unit cost', 'سعر الوحدة', 'السعر', 'سعر'],
    'amount': ['amount', 'total', 'line total', 'value', 'subtotal', 'الإجمالي', 'الاجمالي', 'القيمة', 'المبلغ'],
    'kind': ['kind', 'type', 'line type', 'item type', 'category', 'النوع', 'نوع البند'],
    'unit': ['unit', 'uom', 'الوحدة', 'وحدة'],
  },
};

Map<String, List<String>> _jobAliases({required bool serviceHistory}) => {
      'external_id': [
        ..._sourceId, 'job id', 'job order id', 'work order id', 'repair order id', 'ro id', 'wo id', 'record id', 'history id', 'service id',
        'معرف أمر الشغل', 'كود أمر الشغل', 'كود امر الشغل', 'كود الخدمة',
      ],
      'job_number': [
        'job number', 'job no', 'job order number', 'job order no', 'work order number', 'work order no', 'wo number', 'wo no', 'ro number',
        'ro no', 'repair order number', 'repair order no', 'job card', 'job card no', 'card number', 'ticket', 'ticket no',
        'رقم أمر الشغل', 'رقم امر الشغل', 'رقم أمر العمل', 'رقم امر العمل', 'رقم كارت الشغل', 'رقم الكارت', 'رقم أمر الإصلاح', 'رقم التذكرة',
      ],
      'customer_id': _customerId,
      'vehicle_id': _vehicleId,
      'customer_name': _customerName,
      'customer_phone': _phone,
      'plate': _plate,
      'vehicle_label': _vehicleLabel,
      'service': [
        'service', 'service type', 'service name', 'job', 'job type', 'job description', 'work', 'work description', 'work done',
        'work performed', 'labor description', 'labour description', 'repair', 'repair description', 'operation', 'task', 'title',
        'الخدمة', 'نوع الخدمة', 'وصف العمل', 'الشغل', 'الشغل المطلوب', 'الأعمال', 'الاعمال', 'الاعمال المنفذة', 'الإصلاح', 'نوع الصيانة', 'الصيانة', 'البيان',
      ],
      'complaint': [
        'complaint', 'customer complaint', 'problem', 'issue', 'symptom', 'symptoms', 'concern', 'customer concern', 'reported issue', 'fault',
        'الشكوى', 'شكوى العميل', 'المشكلة', 'العطل', 'وصف العطل', 'العيب',
      ],
      'diagnosis': ['diagnosis', 'diagnostic', 'findings', 'inspection result', 'cause', 'التشخيص', 'تشخيص', 'نتيجة الفحص', 'الفحص', 'سبب العطل'],
      'technician': _technician,
      'staff_name': _staff,
      'labor_cost': ['labor', 'labour', 'labor cost', 'labour cost', 'labor amount', 'labor charge', 'labor total', 'workmanship', 'المصنعية', 'مصنعية', 'أجرة اليد', 'اجرة اليد', 'تكلفة المصنعية'],
      'parts_cost': ['parts', 'parts cost', 'parts amount', 'parts total', 'spare parts', 'materials', 'material cost', 'قطع الغيار', 'تكلفة قطع الغيار', 'قيمة القطع', 'الخامات'],
      'total_cost': ['total', 'total cost', 'total amount', 'amount', 'grand total', 'price', 'cost', 'final amount', 'net amount', 'الاجمالي', 'الإجمالي', 'التكلفة', 'التكلفة الاجمالية', 'المبلغ', 'السعر', 'الصافي'],
      'mileage_in': [
        'mileage', 'mileage in', 'odometer', 'odometer in', 'km', 'kms', 'km in', 'mileage at service', 'reading',
        'العداد', 'قراءة العداد', 'الكيلومترات', 'عداد الدخول', 'الكيلو',
      ],
      'mileage_out': ['mileage out', 'odometer out', 'km out', 'exit mileage', 'عداد الخروج', 'قراءة العداد عند الخروج'],
      'estimate_hours': ['estimate hours', 'estimated hours', 'hours', 'labor hours', 'labour hours', 'time estimate', 'الساعات', 'عدد الساعات', 'الوقت المتوقع'],
      'notes': ['notes', 'internal notes', 'remarks', 'comments', 'memo', 'technician notes', 'ملاحظات', 'ملاحظات داخلية', 'ملاحظات الفني', 'تعليقات'],
      'customer_notes': ['customer notes', 'customer remarks', 'customer comments', 'ملاحظات العميل', 'تعليقات العميل'],
      if (!serviceHistory) ...{
        'status': ['status', 'job status', 'stage', 'state', 'order status', 'progress', 'الحالة', 'حالة', 'حالة أمر الشغل', 'حالة امر الشغل', 'المرحلة'],
        'priority': ['priority', 'urgent', 'is urgent', 'rush', 'الأولوية', 'الاولوية', 'مستعجل', 'عاجل'],
        'check_in_date': [
          'check in', 'check in date', 'checkin', 'checkin date', 'date in', 'received date', 'received at', 'open date', 'opened at',
          'created', 'created at', 'date', 'start date', 'تاريخ الدخول', 'تاريخ الاستلام', 'تاريخ الفتح', 'التاريخ', 'تاريخ', 'تاريخ الإنشاء',
        ],
        'completed_at': ['completed', 'completed at', 'completion date', 'finish date', 'finished at', 'actual completion', 'done date', 'تاريخ الانتهاء', 'تاريخ الإنجاز', 'تاريخ الانجاز'],
        'delivered_at': ['delivered', 'delivered at', 'delivery date', 'date out', 'closed at', 'close date', 'pickup date', 'تاريخ التسليم', 'تاريخ الخروج', 'تاريخ الإغلاق', 'تاريخ الاغلاق'],
        'discount': ['discount', 'disc', 'الخصم', 'خصم'],
        'tax': ['tax', 'vat', 'tax amount', 'الضريبة', 'ضريبة'],
        'payment_status': ['payment status', 'paid', 'is paid', 'payment', 'حالة الدفع', 'مدفوع', 'حالة السداد'],
        'expected_completion': ['expected completion', 'expected date', 'promised date', 'eta', 'due date', 'التاريخ المتوقع', 'موعد التسليم المتوقع'],
      } else ...{
        'service_date': ['service date', 'date', 'visit date', 'date of service', 'serviced on', 'serviced at', 'تاريخ الخدمة', 'التاريخ', 'تاريخ', 'تاريخ الزيارة', 'تاريخ الصيانة'],
        'discount': ['discount', 'disc', 'الخصم', 'خصم'],
      },
      'branch_id': ['branch', 'branch id', 'branch code', 'location id', 'الفرع', 'كود الفرع'],
    };

/// Dosya / sayfa / JSON koleksiyon adından varlık tahmini için anahtar sözcükler.
const Map<MEntity, List<String>> kEntityNameHints = {
  MEntity.customers: ['customer', 'customers', 'client', 'clients', 'contacts', 'members', 'accounts', 'عملاء', 'العملاء', 'زبائن', 'الزبائن', 'عميل'],
  MEntity.vehicles: ['vehicle', 'vehicles', 'car', 'cars', 'fleet', 'autos', 'سيارات', 'السيارات', 'مركبات', 'المركبات', 'عربيات', 'العربيات'],
  MEntity.suppliers: ['supplier', 'suppliers', 'vendor', 'vendors', 'موردين', 'الموردين', 'الموردون', 'مورد'],
  MEntity.inventory: ['inventory', 'stock', 'items', 'products', 'parts', 'spare parts', 'warehouse', 'مخزون', 'المخزون', 'الأصناف', 'الاصناف', 'المنتجات', 'قطع الغيار', 'المخزن'],
  MEntity.appointments: ['appointment', 'appointments', 'booking', 'bookings', 'reservations', 'schedule', 'calendar', 'مواعيد', 'المواعيد', 'حجوزات', 'الحجوزات'],
  MEntity.jobOrders: ['job orders', 'job order', 'jobs', 'work orders', 'work order', 'repair orders', 'repair order', 'job cards', 'tickets', 'أوامر الشغل', 'اوامر الشغل', 'أوامر العمل', 'اوامر العمل', 'كروت الشغل'],
  MEntity.serviceHistory: ['service history', 'history', 'service records', 'services', 'maintenance', 'maintenance history', 'visits', 'سجل الخدمة', 'سجل الصيانة', 'الصيانات', 'السجل', 'تاريخ الخدمة'],
  MEntity.invoices: ['invoice', 'invoices', 'bills', 'billing', 'sales', 'receipts', 'فواتير', 'الفواتير', 'مبيعات', 'المبيعات', 'إيصالات'],
  MEntity.invoiceLines: ['invoice lines', 'invoice items', 'line items', 'lines', 'items', 'invoice details', 'details', 'بنود الفاتورة', 'تفاصيل الفاتورة', 'البنود'],
};
