// lib/data/models/model1.dart

// --- Safe Parsers ---
int _pInt(dynamic v) => v == null ? 0 : (v is int ? v : int.tryParse(v.toString()) ?? 0);
double _pDouble(dynamic v) => v == null ? 0.0 : (v is double ? v : (v is int ? v.toDouble() : double.tryParse(v.toString()) ?? 0.0));
DateTime _pDate(dynamic v) {
  if (v == null) return DateTime.now();
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  return DateTime.tryParse(v.toString()) ?? DateTime.now();
}

Map<dynamic, dynamic>? _pMap(dynamic v) => v is Map ? Map<dynamic, dynamic>.from(v) : null;

/// Ham müşteri kaydına customerMeta'dan eklenen işaret (RTDB'de müşteri kaydına yazılmaz).
const String kCustomerArchivedKey = '_archived';

/// Araç kilometresi: panel 'mileage', müşteri uygulaması 'km' alanını yazar. Büyük olan döner.
/// Bir müşteri kaydındaki (customers/{uid}) tüm cihaz token'ları, tekrarsız.
///   fcmToken                         eski tek cihaz alanı (son kullanılan cihaz)
///   profile/fcmToken                 daha eski sürümler
///   fcmTokens/{key} = {token,...}    müşteri uygulaması (çoklu cihaz)
///   fcmTokens/{token} = {platform,…} eski canlı-durum servisi (anahtar = token)
///   fcmTokens/{key} = 'token' | [..] liste / düz değer
/// Müşteri push'u kapattıysa (settings/notifications/push == false) boş döner: tercih sunucu
/// tarafında da korunur. Aynı token birden çok alanda olsa da bir kez döner → çift bildirim yok.
Set<String> customerPushTokens(Map<dynamic, dynamic> map) {
  final settings = map['settings'];
  if (settings is Map) {
    final n = settings['notifications'];
    if (n is Map && n['push'] == false) return <String>{};
  }
  final tokens = <String>{};
  void add(dynamic v, [String key = '']) {
    if (v is Map) {
      final t = v['token'];
      if (t != null) {
        add(t);
      } else if (key.isNotEmpty) {
        add(key); // eski biçim: anahtarın kendisi token
      }
      return;
    }
    if (v == true && key.isNotEmpty) {
      add(key);
      return;
    }
    final s = v?.toString().trim() ?? '';
    if (s.length > 20 && s != 'true') tokens.add(s);
  }

  add(map['fcmToken']);
  final profile = map['profile'];
  if (profile is Map) add(profile['fcmToken']);
  final multi = map['fcmTokens'];
  if (multi is Map) {
    multi.forEach((k, v) => add(v, k.toString()));
  } else if (multi is List) {
    for (final v in multi) {
      add(v);
    }
  }
  return tokens;
}

int vehicleOdometer(Map<dynamic, dynamic> map) {
  int n(dynamic v) => v is num ? v.toInt() : (num.tryParse(v?.toString() ?? '')?.toInt() ?? 0);
  final a = n(map['mileage']);
  final b = n(map['km']);
  return a >= b ? a : b;
}
List<dynamic> _pList(dynamic v) => v is List ? v : (v is Map ? v.values.toList() : const []);

// ==========================================
// 1. MERCHANT (Merkez / İşletme)
// ==========================================
class AppMerchant {
  final String id;
  final String name;
  final String ownerName;
  final String serviceCode;
  final String logoUrl;
  final String primaryColor;
  final String plan;
  final bool isActive;
  final int trialEndsAt;
  final bool codeActive;
  final int codeUpdatedAt;

  AppMerchant({
    required this.id,
    required this.name,
    required this.ownerName,
    required this.serviceCode,
    required this.logoUrl,
    required this.primaryColor,
    required this.plan,
    required this.isActive,
    required this.trialEndsAt,
    this.codeActive = true,
    this.codeUpdatedAt = 0,
  });

  factory AppMerchant.fromMap(String id, Map<dynamic, dynamic> map) {
    final sub = _pMap(map['subscription']) ?? {};
    return AppMerchant(
      id: id,
      name: map['name']?.toString() ?? 'Revline Center',
      ownerName: map['ownerName']?.toString() ?? '',
      serviceCode: map['serviceCode']?.toString() ?? '------',
      logoUrl: map['logoUrl']?.toString() ?? '',
      primaryColor: map['primaryColor']?.toString() ?? '#00EEFF',
      plan: sub['plan']?.toString() ?? 'trial',
      isActive: sub['active'] == true,
      trialEndsAt: _pInt(sub['trialEndsAt']),
      codeActive: map['codeActive'] != false,
      codeUpdatedAt: _pInt(map['codeUpdatedAt']),
    );
  }
}

// ==========================================
// 2. CUSTOMER (Evrensel Müşteri Modeli)
// Hiyerarşi: customers/{uid}
// ==========================================
class AppCustomer {
  final String id;
  final String name;
  final String phone;
  final String email;
  final String tier;
  final int points;
  final double totalSpend;
  final int visits;
  final DateTime joinedAt;
  final DateTime lastVisit;
  final String notes;
  final Map<String, dynamic> connectedMerchants;

  /// Şube kaydı müşteri uygulamasından gelen bir BAĞLANTI ise true: veriler (profil, araç, sadakat)
  /// customers/{uid} altında tutulur, şube düğümü yalnızca bağlantıdır.
  final bool linked;

  /// customers/{uid}/fcmToken (string) veya fcmTokens (liste/map) altındaki cihaz token'ları
  final List<String> fcmTokens;

  /// F-04: müşteri uygulamadan hesabını sildi (customers/{uid}/profile/accountDeleted). Kayıt
  /// (fatura, iş, araç geçmişi) korunur; panel yalnızca işaret gösterir.
  final bool accountDeleted;

  /// Merkezin aktif listesinden kaldırılmış ({dataRoot}/customerMeta/{uid}/archived). Müşterinin
  /// kendi hesabı, faturaları, işleri, randevuları ve sadakat kaydı aynen durur.
  final bool archived;

  AppCustomer({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.tier,
    required this.points,
    required this.totalSpend,
    required this.visits,
    required this.joinedAt,
    required this.lastVisit,
    required this.notes,
    required this.connectedMerchants,
    this.fcmTokens = const [],
    this.linked = false,
    this.accountDeleted = false,
    this.archived = false,
  });

  bool get canPush => fcmTokens.isNotEmpty;

  factory AppCustomer.fromMap(String id, Map<dynamic, dynamic> map, {String? currentMid, AppLoyaltyConfig? loyalty}) {
    final profile = _pMap(map['profile']) ?? map;

    // Müşterinin spesifik merkezdeki verileri: customers/{uid}/merchants/{mid}
    Map<dynamic, dynamic> merchantSpecific = {};
    final merchantsRoot = _pMap(map['merchants']);
    if (currentMid != null && merchantsRoot != null && merchantsRoot.containsKey(currentMid)) {
      merchantSpecific = _pMap(merchantsRoot[currentMid]) ?? {};
    }

    final connectedRaw = _pMap(map['connectedMerchants']);
    final connected = connectedRaw != null
        ? Map<String, dynamic>.from(connectedRaw.map((k, v) => MapEntry(k.toString(), v)))
        : <String, dynamic>{};

    // FCM token'ları (tekrarsız, çoklu cihaz, push tercihi dahil) — bkz. customerPushTokens
    final tokens = customerPushTokens(map);

    return AppCustomer(
      id: id,
      name: profile['name']?.toString() ?? map['name']?.toString() ?? 'Unknown Customer',
      phone: profile['phone']?.toString() ?? map['phone']?.toString() ?? '',
      email: profile['email']?.toString() ?? map['email']?.toString() ?? '',
      tier: loyalty == null
          ? (merchantSpecific['tier']?.toString() ?? map['tier']?.toString() ?? 'Bronze')
          : loyalty.effectiveTier(
              stored: merchantSpecific['tier'] ?? map['tier'],
              manual: (merchantSpecific['tierManual'] ?? map['tierManual']) == true,
              spend: _pDouble(merchantSpecific['totalSpend'] ?? map['totalSpend']),
            ),
      points: merchantSpecific.containsKey('loyaltyPoints')
          ? _pInt(merchantSpecific['loyaltyPoints'])
          : _pInt(map['points'] ?? map['loyaltyPoints']),
      totalSpend: _pDouble(merchantSpecific['totalSpend'] ?? map['totalSpend']),
      visits: _pInt(merchantSpecific['visits'] ?? map['visits']),
      joinedAt: _pDate(merchantSpecific['joinedAt'] ?? map['joinedAt']),
      lastVisit: _pDate(merchantSpecific['lastVisit'] ?? map['lastVisit']),
      notes: merchantSpecific['notes']?.toString() ?? map['notes']?.toString() ?? '',
      connectedMerchants: connected,
      fcmTokens: tokens.toList(),
      linked: map['linked'] == true,
      accountDeleted: profile['accountDeleted'] == true,
      archived: map[kCustomerArchivedKey] == true,
    );
  }
}

// ==========================================
// 3. VEHICLE (Araç Modeli)
// Hiyerarşi: customers/{uid}/vehicles/{vid} veya merchants/{mid}/vehicles
// ==========================================
class AppVehicle {
  final String id;
  final String ownerId;
  final String ownerName;
  final String brand;
  final String model;
  final int year;
  final String plate;
  final int mileage;
  final String status;
  final String color;
  final String vin;
  final int nextServiceKm;
  final DateTime? lastService;

  AppVehicle({
    required this.id,
    required this.ownerId,
    required this.ownerName,
    required this.brand,
    required this.model,
    required this.year,
    required this.plate,
    required this.mileage,
    required this.status,
    this.color = '',
    this.vin = '',
    this.nextServiceKm = 0,
    this.lastService,
  });

  /// "Audi A5 (2025)"
  String get title => '$brand $model ${year > 0 ? "($year)" : ""}'.trim();

  /// "Audi A5"
  String get name => '$brand $model'.trim();

  factory AppVehicle.fromMap(
      String id,
      Map<dynamic, dynamic> map, {
        String ownerIdFallback = '',
        String ownerNameFallback = '',
      }) {
    final rawOwnerId = map['ownerId']?.toString() ?? '';
    final rawOwnerName = map['ownerName']?.toString() ?? '';
    return AppVehicle(
      id: id,
      ownerId: rawOwnerId.isEmpty ? ownerIdFallback : rawOwnerId,
      ownerName: rawOwnerName.isEmpty ? ownerNameFallback : rawOwnerName,
      brand: map['brand']?.toString() ?? map['make']?.toString() ?? '',
      model: map['model']?.toString() ?? '',
      year: _pInt(map['year']),
      plate: map['plate']?.toString() ?? '',
      // Müşteri uygulaması kilometreyi tarihsel olarak 'km' alanına yazar; panel 'mileage' kullanır.
      // Kilometre geriye gitmez: ikisinden büyük olanı esas alınır.
      mileage: vehicleOdometer(map),
      status: map['status']?.toString() ?? 'Ready',
      color: map['color']?.toString() ?? '',
      vin: map['vin']?.toString() ??
          map['chassis']?.toString() ??
          map['chassisNumber']?.toString() ??
          '',
      nextServiceKm: _pInt(map['nextServiceKm']),
      lastService: map['lastService'] == null ? null : _pDate(map['lastService']),
    );
  }
}

// ==========================================
// 4. APPOINTMENT (Randevu Modeli)
// Hiyerarşi: merchants/{mid}/bookings veya Bookings/{bid}
// ==========================================
class AppAppointment {
  final String id;
  final String customerId;
  final String customerName;
  final String customerPhone;
  final String vehicleId;
  final String vehicleLabel;
  final String plate;
  final String service;
  final String technician;
  final String branch;
  final String notes;
  final DateTime start;
  final int durationMinutes;

  /// pending | confirmed | completed | cancelled
  final String status;
  final double price;
  final String source;
  final int createdAt;

  /// Şube kimliği (müşteri uygulaması `branchId` yazar; boş = belirtilmemiş).
  final String branchId;

  /// Kaydın okunduğu veri kökü: merchants/{mid} veya merchants/{mid}/branchData/{bid}.
  /// Şube görünümünde ana kökteki (müşteri uygulamasının yazdığı) şube randevuları da listelenir;
  /// yazma işlemleri kaydın kendi köküne gider. Boş = aktif veri kökü.
  final String rootPath;

  AppAppointment({
    required this.id,
    required this.customerId,
    required this.customerName,
    this.customerPhone = '',
    this.vehicleId = '',
    this.vehicleLabel = '',
    this.plate = '',
    required this.service,
    this.technician = '',
    this.branch = '',
    this.notes = '',
    required this.start,
    this.durationMinutes = 60,
    required this.status,
    required this.price,
    this.source = '',
    this.createdAt = 0,
    this.branchId = '',
    this.rootPath = '',
  });

  DateTime get end => start.add(Duration(minutes: durationMinutes));
  bool get isPending => status == 'pending';
  bool get isActive => status == 'pending' || status == 'confirmed';

  static String normalizeStatus(dynamic v) {
    switch ((v?.toString() ?? '').trim().toLowerCase()) {
      case 'confirmed':
      case 'approved':
      case 'accepted':
      case 'upcoming':
        return 'confirmed';
      case 'completed':
      case 'done':
      case 'finished':
        return 'completed';
      case 'cancelled':
      case 'canceled':
      case 'rejected':
      case 'declined':
        return 'cancelled';
      default:
        return 'pending';
    }
  }

  factory AppAppointment.fromMap(String id, Map<dynamic, dynamic> map, {String rootPath = ''}) {
    var start = _pDate(map['start'] ?? map['bookingDate']);

    // Müşteri uygulaması tarihi ve saati ayrı yazarsa birleştir.
    final t = (map['time'] ?? map['bookingTime'])?.toString().trim();
    if (t != null && start.hour == 0 && start.minute == 0) {
      final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(t);
      if (m != null) {
        start = DateTime(start.year, start.month, start.day,
            int.parse(m.group(1)!), int.parse(m.group(2)!));
      }
    }

    final dur = _pInt(map['durationMinutes'] ?? map['duration']);
    final brandModel =
    '${map['brand'] ?? map['make'] ?? ''} ${map['model'] ?? ''}'.trim();

    return AppAppointment(
      id: id,
      customerId: map['customerId']?.toString() ?? map['userId']?.toString() ?? '',
      customerName: map['customerName']?.toString() ?? map['fullName']?.toString() ?? '',
      customerPhone: map['customerPhone']?.toString() ?? map['phone']?.toString() ?? '',
      vehicleId: map['vehicleId']?.toString() ?? '',
      vehicleLabel: map['vehicleLabel']?.toString() ??
          map['vehicle']?.toString() ??
          brandModel,
      plate: map['plate']?.toString() ?? '',
      service: map['serviceName']?.toString() ??
          map['service']?.toString() ??
          'Service Maintenance',
      technician: map['technician']?.toString() ?? '',
      branch: map['branchName']?.toString() ?? map['branch']?.toString() ?? '',
      notes: map['notes']?.toString() ?? '',
      start: start,
      durationMinutes: dur > 0 ? dur : 60,
      status: normalizeStatus(map['status']),
      price: _pDouble(map['price'] ?? map['servicePrice']),
      source: map['source']?.toString() ?? '',
      createdAt: _pInt(map['createdAt']),
      branchId: map['branchId']?.toString() ?? '',
      rootPath: rootPath,
    );
  }
}

// ==========================================
// 5. INVOICE (Fatura Modeli)
// Hiyerarşi: merchants/{mid}/invoices
// ==========================================
// ==========================================
// 5. INVOICE (Fatura) — merchants/{mid}/invoices/{iid}
// ==========================================
double _r2(double v) => (v * 100).roundToDouble() / 100;

class AppInvoiceLine {
  final String title;
  final String description;
  final double qty;
  final double unitPrice;

  /// service | labor | part | other
  final String kind;
  final String productId;
  final String unit;

  const AppInvoiceLine({
    required this.title,
    this.description = '',
    this.qty = 1,
    this.unitPrice = 0,
    this.kind = 'service',
    this.productId = '',
    this.unit = '',
  });

  double get amount => _r2(qty * unitPrice);

  Map<String, Object?> toMap() => <String, Object?>{
    'title': title,
    'description': description,
    'qty': qty,
    'unitPrice': unitPrice,
    'kind': kind,
    'productId': productId,
    'unit': unit,
  };

  factory AppInvoiceLine.fromMap(Map<dynamic, dynamic> m) {
    final q = _pDouble(m['qty']);
    return AppInvoiceLine(
      title: m['title']?.toString() ?? '',
      description: m['description']?.toString() ?? '',
      qty: q > 0 ? q : 1,
      unitPrice: _pDouble(m['unitPrice'] ?? m['price']),
      kind: m['kind']?.toString() ?? 'service',
      productId: m['productId']?.toString() ?? '',
      unit: m['unit']?.toString() ?? '',
    );
  }
}

class AppInvoicePayment {
  final String id;
  final double amount;

  /// cash | instapay | bank | card | cheque | wallet
  final String method;
  final int at;
  final String note;
  final String reference;

  const AppInvoicePayment({
    required this.id,
    required this.amount,
    required this.method,
    required this.at,
    required this.note,
    required this.reference,
  });

  factory AppInvoicePayment.fromMap(String id, Map<dynamic, dynamic> m) {
    return AppInvoicePayment(
      id: id,
      amount: _pDouble(m['amount']),
      method: m['method']?.toString() ?? 'cash',
      at: _normMs(_pInt(m['at'])),
      note: m['note']?.toString() ?? '',
      reference: m['reference']?.toString() ?? '',
    );
  }
}

/// merchants/{mid}/invoiceSettings — merkezin fatura bilgileri ve varsayılanları
class AppInvoiceSettings {
  final String name;
  final String tagline;
  final String address;
  final String phone;
  final String email;
  final String website;
  final String taxId;
  final String commercialReg;
  final String prefix;
  final double taxRate;
  final int dueDays;
  final String notes;
  final String terms;
  final String paymentInstructions;
  final String footer;
  final String accent;
  final bool showLogo;
  final bool showSignatures;

  const AppInvoiceSettings({
    this.name = '',
    this.tagline = '',
    this.address = '',
    this.phone = '',
    this.email = '',
    this.website = '',
    this.taxId = '',
    this.commercialReg = '',
    this.prefix = 'INV',
    this.taxRate = 14,
    this.dueDays = 14,
    this.notes = '',
    this.terms = "Payment is due by the due date shown above. Warranty on parts follows the manufacturer's terms.",
    this.paymentInstructions = '',
    this.footer = 'Thank you for your business.',
    this.accent = '',
    this.showLogo = true,
    this.showSignatures = true,
  });

  factory AppInvoiceSettings.fromMap(Map<dynamic, dynamic> m) {
    const d = AppInvoiceSettings();
    String s(String k, String fb) => m.containsKey(k) ? (m[k]?.toString() ?? '') : fb;
    return AppInvoiceSettings(
      name: s('name', d.name),
      tagline: s('tagline', d.tagline),
      address: s('address', d.address),
      phone: s('phone', d.phone),
      email: s('email', d.email),
      website: s('website', d.website),
      taxId: s('taxId', d.taxId),
      commercialReg: s('commercialReg', d.commercialReg),
      prefix: (m['prefix']?.toString().trim().isNotEmpty ?? false) ? m['prefix'].toString().trim() : d.prefix,
      taxRate: m.containsKey('taxRate') ? _pDouble(m['taxRate']) : d.taxRate,
      dueDays: m.containsKey('dueDays') ? _pInt(m['dueDays']) : d.dueDays,
      notes: s('notes', d.notes),
      terms: s('terms', d.terms),
      paymentInstructions: s('paymentInstructions', d.paymentInstructions),
      footer: s('footer', d.footer),
      accent: s('accent', d.accent),
      showLogo: m['showLogo'] != false,
      showSignatures: m['showSignatures'] != false,
    );
  }
}

class AppInvoice {
  final String id;
  final String number;

  /// draft | pending | paid | void  (partial / overdue türetilir: bkz. state)
  final String status;
  final String title;

  final String customerId;
  final String customerName;
  final String customerPhone;
  final String customerEmail;
  final String customerAddress;
  final String customerTaxId;

  final String vehicleId;
  final String vehicleLabel;
  final String plate;
  final int mileage;
  final String jobOrderId;
  final String jobOrderCode;
  final String bookingId;
  final String branch;

  final DateTime issuedAt;
  final int dueAt;

  final List<AppInvoiceLine> lines;

  /// percent | amount
  final String discountType;
  final double discountValue;
  final double taxRate;

  final String notes;
  final String terms;
  final String paymentInstructions;
  final String footer;

  /// Fatura kesildiği andaki işletme bilgileri (sonradan ayarlar değişse de bozulmaz)
  final Map<String, String> seller;
  final String accent;
  final bool showLogo;
  final bool showVehicle;
  final bool showSignatures;
  final bool deductStock;
  final bool stockDeducted;

  final int createdAt;
  final int sentAt;
  final int paidAt;
  final int voidedAt;
  final String voidReason;
  final List<AppInvoicePayment> payments;
  final double _legacyTotal;

  /// invoices/{id}/loyalty — bu fatura için müşteriye verilmiş NET puan / totalSpend'e yazılmış
  /// tutar (M-06/M-07). [loyaltySpend] < 0: alan yok (eski fatura).
  final int loyaltyPoints;
  final double loyaltyEarnRate;
  final double loyaltySpend;
  final String loyaltyCustomerId;

  /// Fatura bu sürümle oluşturuldu: harcama takibi 0'dan başlar (eski faturalarda taban alınır).
  final bool spendTracked;

  AppInvoice({
    required this.id,
    required this.number,
    required this.status,
    this.title = 'INVOICE',
    this.customerId = '',
    this.customerName = '',
    this.customerPhone = '',
    this.customerEmail = '',
    this.customerAddress = '',
    this.customerTaxId = '',
    this.vehicleId = '',
    this.vehicleLabel = '',
    this.plate = '',
    this.mileage = 0,
    this.jobOrderId = '',
    this.jobOrderCode = '',
    this.bookingId = '',
    this.branch = '',
    required this.issuedAt,
    this.dueAt = 0,
    this.lines = const [],
    this.discountType = 'percent',
    this.discountValue = 0,
    this.taxRate = 0,
    this.notes = '',
    this.terms = '',
    this.paymentInstructions = '',
    this.footer = '',
    this.seller = const {},
    this.accent = '',
    this.showLogo = true,
    this.showVehicle = true,
    this.showSignatures = true,
    this.deductStock = false,
    this.stockDeducted = false,
    this.createdAt = 0,
    this.sentAt = 0,
    this.paidAt = 0,
    this.voidedAt = 0,
    this.voidReason = '',
    this.payments = const [],
    double legacyTotal = 0,
    this.loyaltyPoints = 0,
    this.loyaltyEarnRate = 0,
    this.loyaltySpend = -1,
    this.loyaltyCustomerId = '',
    this.spendTracked = false,
  }) : _legacyTotal = legacyTotal;

  // ── Hesaplar ──
  double get subtotal => lines.isEmpty ? _legacyTotal : _r2(lines.fold<double>(0, (s, l) => s + l.amount));

  double get discountAmount {
    if (lines.isEmpty || discountValue <= 0) return 0;
    final sub = subtotal;
    if (discountType == 'percent') {
      final pct = discountValue > 100 ? 100 : discountValue;
      return _r2(sub * pct / 100);
    }
    return _r2(discountValue > sub ? sub : discountValue);
  }

  double get taxable => _r2(subtotal - discountAmount);
  double get tax => lines.isEmpty ? 0 : _r2(taxable * taxRate / 100);
  double get total => lines.isEmpty ? _legacyTotal : _r2(taxable + tax);

  double get amountPaid {
    if (payments.isEmpty) return status == 'paid' ? total : 0;
    return _r2(payments.fold<double>(0, (s, p) => s + p.amount));
  }

  double get balance {
    final b = _r2(total - amountPaid);
    return b < 0 ? 0 : b;
  }

  bool get isOverdueByDate {
    if (dueAt <= 0) return false;
    return DateTime.now().millisecondsSinceEpoch > dueAt + 86399999;
  }

  /// draft | pending | partial | paid | overdue | void
  String get state {
    if (status == 'void') return 'void';
    if (status == 'draft') return 'draft';
    if (status == 'paid') return 'paid';
    if (total > 0 && amountPaid >= total - 0.005) return 'paid';
    if (isOverdueByDate) return 'overdue';
    if (amountPaid > 0) return 'partial';
    return 'pending';
  }

  factory AppInvoice.fromMap(String id, Map<dynamic, dynamic> map) {
    final lines = <AppInvoiceLine>[];
    for (final raw in _pList(map['lines'])) {
      final m = _pMap(raw);
      if (m == null) continue;
      lines.add(AppInvoiceLine.fromMap(m));
    }

    final payments = <AppInvoicePayment>[];
    final pm = _pMap(map['payments']);
    if (pm != null) {
      pm.forEach((k, v) {
        final m = _pMap(v);
        if (m == null) return;
        try {
          payments.add(AppInvoicePayment.fromMap(k.toString(), m));
        } catch (_) {}
      });
      payments.sort((a, b) => a.at.compareTo(b.at));
    }

    final sellerRaw = _pMap(map['seller']);

    var status = (map['status']?.toString() ?? 'pending').trim().toLowerCase();
    if (status == 'cancelled' || status == 'canceled' || status == 'voided') status = 'void';
    if (!const ['draft', 'pending', 'paid', 'void'].contains(status)) status = 'pending';

    return AppInvoice(
      id: id,
      number: map['number']?.toString() ?? 'INV-0000',
      status: status,
      title: (map['title']?.toString().trim().isNotEmpty ?? false) ? map['title'].toString() : 'INVOICE',
      customerId: map['customerId']?.toString() ?? '',
      customerName: map['customerName']?.toString() ?? '',
      customerPhone: map['customerPhone']?.toString() ?? '',
      customerEmail: map['customerEmail']?.toString() ?? '',
      customerAddress: map['customerAddress']?.toString() ?? '',
      customerTaxId: map['customerTaxId']?.toString() ?? '',
      vehicleId: map['vehicleId']?.toString() ?? '',
      vehicleLabel: map['vehicleLabel']?.toString() ?? '',
      plate: map['plate']?.toString() ?? '',
      mileage: _pInt(map['mileage']),
      jobOrderId: map['jobOrderId']?.toString() ?? '',
      jobOrderCode: map['jobOrderCode']?.toString() ?? '',
      bookingId: map['bookingId']?.toString() ?? '',
      branch: map['branch']?.toString() ?? '',
      issuedAt: _pDate(map['issuedAt']),
      dueAt: _normMs(_pInt(map['dueAt'])),
      lines: lines,
      discountType: map['discountType']?.toString() == 'amount' ? 'amount' : 'percent',
      discountValue: _pDouble(map['discountValue']),
      taxRate: _pDouble(map['taxRate']),
      notes: map['notes']?.toString() ?? '',
      terms: map['terms']?.toString() ?? '',
      paymentInstructions: map['paymentInstructions']?.toString() ?? '',
      footer: map['footer']?.toString() ?? '',
      seller: sellerRaw == null
          ? const {}
          : Map<String, String>.from(sellerRaw.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''))),
      accent: map['accent']?.toString() ?? '',
      showLogo: map['showLogo'] != false,
      showVehicle: map['showVehicle'] != false,
      showSignatures: map['showSignatures'] != false,
      deductStock: map['deductStock'] == true,
      stockDeducted: map['stockDeducted'] == true,
      createdAt: _normMs(_pInt(map['createdAt'])),
      sentAt: _normMs(_pInt(map['sentAt'])),
      paidAt: _normMs(_pInt(map['paidAt'])),
      voidedAt: _normMs(_pInt(map['voidedAt'])),
      voidReason: map['voidReason']?.toString() ?? '',
      payments: payments,
      legacyTotal: _pDouble(map['total']),
      loyaltyPoints: _pInt(_pMap(map['loyalty'])?['points']),
      loyaltyEarnRate: _pDouble(_pMap(map['loyalty'])?['earnRate']),
      loyaltySpend: (_pMap(map['loyalty'])?.containsKey('spend') ?? false)
          ? _pDouble(_pMap(map['loyalty'])!['spend'])
          : -1,
      loyaltyCustomerId: _pMap(map['loyalty'])?['customerId']?.toString() ?? '',
      spendTracked: map['spendTracked'] == true,
    );
  }
}

// ==========================================
// 6. JOB ORDER (İş Emri / Live Status)
// Hiyerarşi: merchants/{mid}/jobOrders/{jid}
// ==========================================
class AppJobTask {
  final String id;
  final String title;
  final bool done;
  final int order;

  const AppJobTask({
    required this.id,
    required this.title,
    required this.done,
    required this.order,
  });
}

class AppJobEvent {
  final String stage;
  final int at;

  const AppJobEvent({required this.stage, required this.at});
}

class AppJobPart {
  final String id;
  final String name;
  final int qty;
  final double unitPrice;

  /// Envanterden eklendiyse ürün kimliği (iade için); eski kayıtlarda boş.
  final String productId;

  const AppJobPart({
    required this.id,
    required this.name,
    required this.qty,
    required this.unitPrice,
    this.productId = '',
  });

  double get total => qty * unitPrice;
}

/// merchants/{mid}/jobOrders/{jobId}/serviceOrders/{oid}
/// Servisin müşteriden istediği ek hizmet onayı (müşteri uygulamasında "Dijital Onay" kartı).
class AppJobApproval {
  final String id;
  final String serviceName;
  final double basePrice;
  final int discountPercent;
  final double finalPrice;

  /// Pending Approval | Approved | Rejected
  final String status;
  final int timestamp;
  final int respondedAt;

  /// Onaylanan hizmet iş emrine kalem olarak eklendi mi?
  final bool applied;

  const AppJobApproval({
    required this.id,
    required this.serviceName,
    required this.basePrice,
    required this.discountPercent,
    required this.finalPrice,
    required this.status,
    required this.timestamp,
    this.respondedAt = 0,
    this.applied = false,
  });

  /// Müşteri uygulamasındaki onay penceresi (3 saat).
  static const int windowMs = 3 * 60 * 60 * 1000;

  bool get isPending => status == 'Pending Approval';
  bool get isApproved => status == 'Approved';
  bool get isRejected => status == 'Rejected';
  int get expiresAt => timestamp > 0 ? _normMs(timestamp) + windowMs : 0;
  bool get isExpired =>
      isPending && expiresAt > 0 && DateTime.now().millisecondsSinceEpoch > expiresAt;

  factory AppJobApproval.fromMap(String id, Map<dynamic, dynamic> m) {
    return AppJobApproval(
      id: id,
      serviceName: m['serviceName']?.toString() ?? '',
      basePrice: _pDouble(m['basePrice']),
      discountPercent: _pInt(m['discountPercent']),
      finalPrice: _pDouble(m['finalPrice']),
      status: m['status']?.toString() ?? '',
      timestamp: _pInt(m['timestamp']),
      respondedAt: _pInt(m['respondedAt']),
      applied: m['applied'] == true,
    );
  }
}

class AppJobOrder {
  final String id;
  final String code;
  final String stage;
  final String vehicleId;
  final String ownerId;
  final String plate;
  final String vehicleLabel;
  final String customerName;
  final String technician;
  final bool priority;
  final bool waitingParts;
  final String notes;
  final double price;
  final List<AppJobTask> tasks;
  final List<AppJobEvent> history;
  final int createdAt;
  final int stageChangedAt;
  final int closedAt;
  final bool statsRecorded;

  // ── Yeni alanlar ──
  final String customerPhone;
  final String service;
  final String complaint;
  final String branch;
  final String bookingId;
  final double laborCost;
  final int mileageIn;
  final int fuel; // 0-100
  final double estimateHours;
  final List<AppJobPart> parts;
  final List<AppJobApproval> approvals;

  AppJobOrder({
    required this.id,
    required this.code,
    required this.stage,
    required this.vehicleId,
    required this.ownerId,
    required this.plate,
    required this.vehicleLabel,
    required this.customerName,
    required this.technician,
    required this.priority,
    required this.waitingParts,
    required this.notes,
    required this.price,
    required this.tasks,
    required this.history,
    required this.createdAt,
    required this.stageChangedAt,
    required this.closedAt,
    required this.statsRecorded,
    this.customerPhone = '',
    this.service = '',
    this.complaint = '',
    this.branch = '',
    this.bookingId = '',
    this.laborCost = 0.0,
    this.mileageIn = 0,
    this.fuel = 50,
    this.estimateHours = 0.0,
    this.parts = const [],
    this.approvals = const [],
  });

  /// Minutes spent in the current stage.
  int get stageMinutes {
    final since = stageChangedAt > 0 ? stageChangedAt : createdAt;
    if (since <= 0) return 0;
    final diff = DateTime.now().millisecondsSinceEpoch - since;
    return diff < 0 ? 0 : diff ~/ 60000;
  }

  int get doneTasks => tasks.where((t) => t.done).length;

  double get taskProgress => tasks.isEmpty ? 0.0 : doneTasks / tasks.length;

  double get partsTotal => parts.fold<double>(0, (s, p) => s + p.total);

  factory AppJobOrder.fromMap(String id, Map<dynamic, dynamic> map) {
    final tasks = <AppJobTask>[];
    final tasksMap = _pMap(map['tasks']);
    if (tasksMap != null) {
      tasksMap.forEach((k, v) {
        final t = _pMap(v);
        if (t == null) return;
        tasks.add(AppJobTask(
          id: k.toString(),
          title: t['title']?.toString() ?? '',
          done: t['done'] == true,
          order: _pInt(t['order']),
        ));
      });
      tasks.sort((a, b) => a.order.compareTo(b.order));
    }

    final history = <AppJobEvent>[];
    final histMap = _pMap(map['history']);
    if (histMap != null) {
      histMap.forEach((k, v) {
        final e = _pMap(v);
        if (e == null) return;
        history.add(AppJobEvent(
          stage: e['stage']?.toString() ?? '',
          at: _pInt(e['at']),
        ));
      });
      history.sort((a, b) => a.at.compareTo(b.at));
    }

    final parts = <AppJobPart>[];
    final partsMap = _pMap(map['parts']);
    if (partsMap != null) {
      partsMap.forEach((k, v) {
        final p = _pMap(v);
        if (p == null) return;
        final q = _pInt(p['qty']);
        parts.add(AppJobPart(
          id: k.toString(),
          name: p['name']?.toString() ?? '',
          qty: q > 0 ? q : 1,
          unitPrice: _pDouble(p['unitPrice']),
          productId: p['productId']?.toString() ?? '',
        ));
      });
      parts.sort((a, b) => a.id.compareTo(b.id));
    }
    final approvals = <AppJobApproval>[];
    final apMap = _pMap(map['serviceOrders']);
    if (apMap != null) {
      apMap.forEach((k, v) {
        final a = _pMap(v);
        if (a == null) return;
        approvals.add(AppJobApproval.fromMap(k.toString(), a));
      });
      approvals.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    }
    final partsSum = parts.fold<double>(0, (s, p) => s + p.total);
    final price = _pDouble(map['price']);
    // Eski kayıtlarda laborCost yoksa: toplam - parça = işçilik
    final labor = map.containsKey('laborCost')
        ? _pDouble(map['laborCost'])
        : (price - partsSum > 0 ? price - partsSum : 0.0);

    return AppJobOrder(
      id: id,
      code: map['code']?.toString() ?? '',
      stage: map['stage']?.toString() ?? 'received',
      vehicleId: map['vehicleId']?.toString() ?? '',
      ownerId: map['ownerId']?.toString() ?? map['customerId']?.toString() ?? '',
      plate: map['plate']?.toString() ?? '',
      vehicleLabel: map['vehicleLabel']?.toString() ?? '',
      customerName: map['customerName']?.toString() ?? '',
      technician: map['technician']?.toString() ?? '',
      priority: map['priority'] == true,
      waitingParts: map['waitingParts'] == true,
      notes: map['notes']?.toString() ?? '',
      price: price,
      tasks: tasks,
      history: history,
      createdAt: _pInt(map['createdAt']),
      stageChangedAt: _pInt(map['stageChangedAt']),
      closedAt: _pInt(map['closedAt']),
      statsRecorded: map['statsRecorded'] == true,
      customerPhone: map['customerPhone']?.toString() ?? '',
      service: map['service']?.toString() ?? '',
      complaint: map['complaint']?.toString() ?? '',
      branch: map['branch']?.toString() ?? '',
      bookingId: map['bookingId']?.toString() ?? '',
      laborCost: labor,
      mileageIn: _pInt(map['mileageIn']),
      fuel: map.containsKey('fuel') ? _pInt(map['fuel']) : 50,
      estimateHours: _pDouble(map['estimateHours']),
      parts: parts,
      approvals: approvals,
    );
  }
}

// ==========================================
// 7. SUPPLIER (Tedarikçi)
// Hiyerarşi: merchants/{mid}/suppliers/{sid}  (altında orders/ ve payments/)
// ==========================================
class AppSupplierItem {
  /// inventory/{pid} bağlantısı. Boşsa kalem serbest metindir (eski siparişler / stok dışı kalemler).
  final String productId;
  final String sku;
  final String name;
  final int qty;
  final double unitPrice;

  /// Bu kalemden şimdiye kadar teslim alınan miktar (kısmi teslimat için).
  final int received;

  /// Teslim alınan miktarın envantere işlenmiş kısmı. Kalanı ([awaitingStock]) envanterde ürünü
  /// olmayan kalemdir ve tamamı eklenene kadar Inventory → Add product içinde kaynak olarak sunulur.
  final int stocked;

  /// Kayıtta `stocked` alanı yok (bu özellikten önce teslim alınmış); değer teslimatlardan türetildi.
  final bool stockedDerived;

  const AppSupplierItem({
    this.productId = '',
    this.sku = '',
    required this.name,
    required this.qty,
    required this.unitPrice,
    this.received = 0,
    this.stocked = 0,
    this.stockedDerived = false,
  });

  int get awaitingStock => received > stocked ? received - stocked : 0;

  double get total => qty * unitPrice;
  int get remaining => received >= qty ? 0 : qty - received;
  bool get fullyReceived => received >= qty;
  double get receivedValue => (received > qty ? qty : received) * unitPrice;
}

/// Bir teslim alma (receipt) satırı: PO kaleminden ne kadar geldi.
class AppPoReceiptLine {
  final int index;
  final String name;
  final int qty;

  /// Stok kaydına işlendi mi? (false: kalem envanterdeki bir ürüne bağlanamadı)
  final bool stocked;
  const AppPoReceiptLine({required this.index, required this.name, required this.qty, required this.stocked});
}

/// merchants/{mid}/suppliers/{sid}/orders/{oid}/receipts/{rid}
class AppPoReceipt {
  final String id;
  final int at;
  final String invoiceNo;

  /// Tedarikçinin gerçek fatura tutarı (girilmediyse 0 → teslim alınan malın değeri kullanılır).
  final double invoiceAmount;

  /// Teslim alınan malın PO fiyatıyla değeri.
  final double value;
  final String note;
  final List<AppPoReceiptLine> lines;

  /// Bu teslimatın gider kaydı (expenses/{expenseId}); eski teslimatlarda boş.
  final String expenseId;

  /// Tedarikçi ödemelerinden bu teslimata düşen ve gidere yazılmış tutar.
  final double expensePaid;

  const AppPoReceipt({
    required this.id,
    required this.at,
    required this.invoiceNo,
    required this.invoiceAmount,
    required this.value,
    required this.note,
    required this.lines,
    this.expenseId = '',
    this.expensePaid = 0,
  });

  /// Bu teslimatın tedarikçi borcuna yazılan tutarı.
  double get billed => invoiceAmount > 0 ? invoiceAmount : value;

  factory AppPoReceipt.fromMap(String id, Map<dynamic, dynamic> map) {
    final lines = <AppPoReceiptLine>[];
    for (final raw in _pList(map['lines'])) {
      final m = _pMap(raw);
      if (m == null) continue;
      lines.add(AppPoReceiptLine(
        index: _pInt(m['index']),
        name: m['name']?.toString() ?? '',
        qty: _pInt(m['qty']),
        stocked: m['stocked'] != false,
      ));
    }
    return AppPoReceipt(
      id: id,
      at: _pInt(map['at']),
      invoiceNo: map['invoiceNo']?.toString() ?? '',
      invoiceAmount: _pDouble(map['invoiceAmount']),
      value: _pDouble(map['value']),
      note: map['note']?.toString() ?? '',
      lines: lines,
      expenseId: map['expenseId']?.toString() ?? '',
      expensePaid: _pDouble(map['expensePaid']),
    );
  }
}

class AppSupplierOrder {
  final String id;
  final String number;

  /// placed | shipped | partial | received | cancelled
  final String status;
  final List<AppSupplierItem> items;
  final double total;
  final String notes;
  final int createdAt;
  final int expectedAt;
  final int receivedAt;

  /// Teslim alınan mal için tedarikçi borcuna yazılan toplam (receipts toplamı).
  final double billedAmount;
  final bool hasBilledField;
  final List<AppPoReceipt> receipts;

  AppSupplierOrder({
    required this.id,
    required this.number,
    required this.status,
    required this.items,
    required this.total,
    required this.notes,
    required this.createdAt,
    required this.expectedAt,
    required this.receivedAt,
    this.billedAmount = 0,
    this.hasBilledField = false,
    this.receipts = const [],
  });

  /// Teslimat bekleyen sipariş (kısmi teslim alınmış olanlar dahil).
  bool get isOpen => status == 'placed' || status == 'shipped' || status == 'partial';
  bool get isPartial => status == 'partial';

  /// Bu siparişin tedarikçi borcuna yansıyan tutarı: yalnızca TESLİM ALINAN mal.
  /// Eski siparişler (receipts yok): received ise tüm tutar, aksi halde 0.
  double get billed => hasBilledField ? billedAmount : (status == 'received' ? total : 0);

  int get orderedQty => items.fold<int>(0, (s, i) => s + i.qty);
  int get receivedQty => items.fold<int>(0, (s, i) => s + (i.received > i.qty ? i.qty : i.received));
  double get progress => orderedQty > 0 ? receivedQty / orderedQty : 0;

  /// Henüz gelmemiş kısmın PO değeri (açık siparişlerde).
  double get pendingValue => isOpen ? items.fold<double>(0, (s, i) => s + i.remaining * i.unitPrice) : 0;

  static String normalizeStatus(dynamic v) {
    switch ((v?.toString() ?? '').trim().toLowerCase()) {
      case 'shipped':
      case 'in_transit':
        return 'shipped';
      case 'partial':
      case 'partially_received':
        return 'partial';
      case 'received':
      case 'delivered':
      case 'completed':
        return 'received';
      case 'cancelled':
      case 'canceled':
        return 'cancelled';
      default:
        return 'placed';
    }
  }

  factory AppSupplierOrder.fromMap(String id, Map<dynamic, dynamic> map) {
    final status = normalizeStatus(map['status']);
    final rawItems = _pList(map['items']);
    var anyReceivedField = false;
    for (final raw in rawItems) {
      final m = _pMap(raw);
      if (m != null && m.containsKey('received')) anyReceivedField = true;
    }
    // Eski kayıtlar: 'received' durumunda ama kalem bazlı alan yok → tamamı teslim alınmış say.
    final legacyDone = status == 'received' && !anyReceivedField;

    final receipts = <AppPoReceipt>[];
    final rm = _pMap(map['receipts']);
    if (rm != null) {
      rm.forEach((k, v) {
        final m = _pMap(v);
        if (m == null) return;
        try {
          receipts.add(AppPoReceipt.fromMap(k.toString(), m));
        } catch (_) {}
      });
      receipts.sort((a, b) => b.at.compareTo(a.at));
    }

    final items = <AppSupplierItem>[];
    for (var idx = 0; idx < rawItems.length; idx++) {
      final m = _pMap(rawItems[idx]);
      if (m == null) continue;
      final q = _pInt(m['qty']);
      final qty = q > 0 ? q : 1;
      var got = legacyDone ? qty : _pInt(m['received']);
      if (got < 0) got = 0;
      if (got > qty) got = qty;
      final derived = !m.containsKey('stocked');
      var inStock = derived ? got : _pInt(m['stocked']);
      if (derived) {
        for (final r in receipts) {
          for (final l in r.lines) {
            if (l.index == idx && !l.stocked) inStock -= l.qty;
          }
        }
      }
      items.add(AppSupplierItem(
        productId: m['productId']?.toString() ?? '',
        sku: m['sku']?.toString() ?? '',
        name: m['name']?.toString() ?? '',
        qty: qty,
        unitPrice: _pDouble(m['unitPrice']),
        received: got,
        stocked: inStock < 0 ? 0 : inStock,
        stockedDerived: derived,
      ));
    }
    final sum = items.fold<double>(0, (s, i) => s + i.total);
    return AppSupplierOrder(
      id: id,
      number: map['number']?.toString() ?? 'PO-0000',
      status: status,
      items: items,
      billedAmount: _pDouble(map['billedAmount']),
      hasBilledField: map.containsKey('billedAmount'),
      receipts: receipts,
      total: map.containsKey('total') ? _pDouble(map['total']) : sum,
      notes: map['notes']?.toString() ?? '',
      createdAt: _pInt(map['createdAt']),
      expectedAt: _pInt(map['expectedAt']),
      receivedAt: _pInt(map['receivedAt']),
    );
  }
}

class AppSupplierPayment {
  final String id;
  final double amount;
  final String method;
  final String note;
  final int createdAt;

  AppSupplierPayment({
    required this.id,
    required this.amount,
    required this.method,
    required this.note,
    required this.createdAt,
  });

  factory AppSupplierPayment.fromMap(String id, Map<dynamic, dynamic> map) {
    return AppSupplierPayment(
      id: id,
      amount: _pDouble(map['amount']),
      method: map['method']?.toString() ?? 'Cash',
      note: map['note']?.toString() ?? '',
      createdAt: _pInt(map['createdAt']),
    );
  }
}

class AppSupplier {
  final String id;
  final String name;
  final String category;
  final String city;
  final String address;
  final String contactName;
  final String phone;
  final String email;
  final List<String> products;
  final int paymentTerms; // gün (0 = peşin)
  final int leadTimeDays;
  final double openingBalance;
  final double rating; // 0-5
  final String notes;
  final bool favorite;
  final bool active;
  final int createdAt;
  final int lastOrderAt;
  final List<AppSupplierOrder> orders;
  final List<AppSupplierPayment> payments;

  AppSupplier({
    required this.id,
    required this.name,
    required this.category,
    required this.city,
    required this.address,
    required this.contactName,
    required this.phone,
    required this.email,
    required this.products,
    required this.paymentTerms,
    required this.leadTimeDays,
    required this.openingBalance,
    required this.rating,
    required this.notes,
    required this.favorite,
    required this.active,
    required this.createdAt,
    required this.lastOrderAt,
    required this.orders,
    required this.payments,
  });

  /// İptal edilmeyen siparişlerin PO toplamı (taahhüt edilen tutar — borç DEĞİL).
  double get ordersTotal => orders.where((o) => o.status != 'cancelled').fold<double>(0, (s, o) => s + o.total);

  double get paidTotal => payments.fold<double>(0, (s, p) => s + p.amount);

  /// Teslim alınıp faturalanan mal tutarı (kısmi teslimatlar dahil).
  double get invoicedTotal => orders.fold<double>(0, (s, o) => s + o.billed);

  /// Teslimat bekleyen, henüz borca yazılmamış PO değeri.
  double get pendingDeliveryTotal => orders.fold<double>(0, (s, o) => s + o.pendingValue);

  /// Toplam borçlanılan tutar (açılış bakiyesi + teslim alınan/faturalanan mal)
  double get billedTotal => openingBalance + invoicedTotal;

  /// Kalan borç = açılış + teslim alınan mal - ödemeler
  double get outstanding {
    final v = billedTotal - paidTotal;
    return v < 0 ? 0 : v;
  }

  /// Ödemelerin gider kaydı olan teslimatlara dağılımı (receipt id → ödenen): önce açılış bakiyesi
  /// ve gider kaydı olmayan eski borç, sonra teslimatlar eskiden yeniye kapanır. Kuruş hesabı.
  Map<String, double> get expenseAllocation {
    final linked = [
      for (final o in orders)
        for (final r in o.receipts)
          if (r.expenseId.isNotEmpty) r,
    ]..sort((a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.id.compareTo(b.id));
    int cents(double v) => (v * 100).round();
    final linkedTotal = linked.fold<int>(0, (s, r) => s + cents(r.billed));
    final older = cents(billedTotal) - linkedTotal;
    var pool = cents(paidTotal) - (older > 0 ? older : 0);
    final out = <String, double>{};
    for (final r in linked) {
      final due = cents(r.billed);
      final paid = pool <= 0 ? 0 : (pool < due ? pool : due);
      pool -= paid;
      out[r.id] = paid / 100;
    }
    return out;
  }

  int get openOrders => orders.where((o) => o.isOpen).length;

  DateTime? get lastOrder {
    if (lastOrderAt > 0) return DateTime.fromMillisecondsSinceEpoch(lastOrderAt);
    if (orders.isNotEmpty && orders.first.createdAt > 0) {
      return DateTime.fromMillisecondsSinceEpoch(orders.first.createdAt);
    }
    return null;
  }

  factory AppSupplier.fromMap(String id, Map<dynamic, dynamic> map) {
    final orders = <AppSupplierOrder>[];
    final om = _pMap(map['orders']);
    if (om != null) {
      om.forEach((k, v) {
        final m = _pMap(v);
        if (m == null) return;
        try {
          orders.add(AppSupplierOrder.fromMap(k.toString(), m));
        } catch (_) {}
      });
      orders.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }

    final payments = <AppSupplierPayment>[];
    final pm = _pMap(map['payments']);
    if (pm != null) {
      pm.forEach((k, v) {
        final m = _pMap(v);
        if (m == null) return;
        try {
          payments.add(AppSupplierPayment.fromMap(k.toString(), m));
        } catch (_) {}
      });
      payments.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }

    final products = _pList(map['products'])
        .map((e) => e?.toString() ?? '')
        .where((e) => e.trim().isNotEmpty)
        .toList();

    return AppSupplier(
      id: id,
      name: map['name']?.toString() ?? 'Unnamed supplier',
      category: map['category']?.toString() ?? '',
      city: map['city']?.toString() ?? '',
      address: map['address']?.toString() ?? '',
      contactName: map['contactName']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      products: products,
      paymentTerms: _pInt(map['paymentTerms']),
      leadTimeDays: map.containsKey('leadTimeDays') ? _pInt(map['leadTimeDays']) : 3,
      openingBalance: _pDouble(map['openingBalance']),
      rating: _pDouble(map['rating']),
      notes: map['notes']?.toString() ?? '',
      favorite: map['favorite'] == true,
      active: map['active'] != false,
      createdAt: _pInt(map['createdAt']),
      lastOrderAt: _pInt(map['lastOrderAt']),
      orders: orders,
      payments: payments,
    );
  }
}

// ==========================================
// 8. INVENTORY (Stok / Ürün)
// Hiyerarşi: merchants/{mid}/inventory/{pid}  (altında movements/)
// ==========================================
class AppStockMove {
  final String id;

  /// in | out | damaged | return | count
  final String type;

  /// İşaretli miktar: + stok artışı, - stok azalışı
  final double qty;
  final String note;
  final String reference;
  final int at;

  const AppStockMove({
    required this.id,
    required this.type,
    required this.qty,
    required this.note,
    required this.reference,
    required this.at,
  });
}

class AppProduct {
  final String id;
  final String name;
  final String sku;
  final String barcode;
  final String brand;
  final String category;
  final String unit;
  final String description;
  final double stock;
  final double reorderPoint;
  final double maxStock;
  final double costPrice;
  final double sellPrice;
  final String location;
  final String supplierId;
  final String supplierName;
  final List<String> compatible;
  final String notes;
  final bool active;
  final int createdAt;
  final int updatedAt;
  final int lastRestockedAt;
  final List<AppStockMove> movements;

  /// Açık satın alma siparişlerinde bekleyen (henüz teslim alınmamış) miktar.
  /// inventoryProvider tarafından suppliers/orders'tan hesaplanıp doldurulur.
  final double onOrder;

  /// Bağlı tedarikçinin tedarik süresi (gün). inventoryProvider tarafından doldurulur.
  final int leadTimeDays;

  AppProduct({
    required this.id,
    required this.name,
    required this.sku,
    required this.barcode,
    required this.brand,
    required this.category,
    required this.unit,
    required this.description,
    required this.stock,
    required this.reorderPoint,
    required this.maxStock,
    required this.costPrice,
    required this.sellPrice,
    required this.location,
    required this.supplierId,
    required this.supplierName,
    required this.compatible,
    required this.notes,
    required this.active,
    required this.createdAt,
    required this.updatedAt,
    required this.lastRestockedAt,
    required this.movements,
    this.onOrder = 0,
    this.leadTimeDays = 0,
  });

  AppProduct withPlanning({required double onOrder, required int leadTimeDays}) => AppProduct(
        id: id,
        name: name,
        sku: sku,
        barcode: barcode,
        brand: brand,
        category: category,
        unit: unit,
        description: description,
        stock: stock,
        reorderPoint: reorderPoint,
        maxStock: maxStock,
        costPrice: costPrice,
        sellPrice: sellPrice,
        location: location,
        supplierId: supplierId,
        supplierName: supplierName,
        compatible: compatible,
        notes: notes,
        active: active,
        createdAt: createdAt,
        updatedAt: updatedAt,
        lastRestockedAt: lastRestockedAt,
        movements: movements,
        onOrder: onOrder,
        leadTimeDays: leadTimeDays,
      );

  bool get outOfStock => stock <= 0;
  bool get lowStock => stock > 0 && reorderPoint > 0 && stock <= reorderPoint;

  /// Stok + yoldaki (açık sipariş) miktar.
  double get projectedStock => stock + onOrder;

  /// Fiziksel stok düşük/bitmiş ama açık siparişler eşik üstüne çıkarıyor → tekrar sipariş gerekmez.
  bool get isCovered => onOrder > 0 && projectedStock > reorderPoint;

  /// Uyarı/yeniden sipariş listelerinde gösterilecek mi? (açık siparişle karşılananlar hariç)
  bool get needsAttention => active && (outOfStock || lowStock) && !isCovered;

  /// Son 60 günde iş emri/fatura vb. ile kullanılan (type == 'out') günlük ortalama miktar.
  double get avgDailyUsage {
    const windowDays = 60;
    final now = DateTime.now().millisecondsSinceEpoch;
    final from = now - windowDays * 86400000;
    var used = 0.0;
    for (final m in movements) {
      if (m.type == 'out' && m.qty < 0 && m.at >= from) used += -m.qty;
    }
    if (used <= 0) return 0;
    final start = createdAt > from ? createdAt : from;
    final days = ((now - start) / 86400000).clamp(7, windowDays).toDouble();
    return used / days;
  }

  /// Tedarik süresi boyunca beklenen tüketim.
  double get leadDemand => avgDailyUsage * leadTimeDays;

  /// Güvenlik stoğu: tedarik süresi tüketiminin %50'si.
  double get safetyStock => leadDemand > 0 ? (leadDemand * 0.5).ceilToDouble() : 0;

  /// Teslimat geldiğinde ulaşılmak istenen seviye (max stok; yoksa reorder x3; güvenlik stoğu tabanı).
  num get targetLevel {
    final base = maxStock > 0 ? maxStock : (reorderPoint > 0 ? reorderPoint * 3 : 10);
    final floor = reorderPoint + safetyStock;
    return base < floor ? floor : base;
  }

  double get stockValue => stock * costPrice;
  double get retailValue => stock * sellPrice;

  /// Brüt marj % = (satış - maliyet) / satış
  double get margin => sellPrice > 0 ? (sellPrice - costPrice) / sellPrice * 100 : 0;

  /// Mark-up % = (satış - maliyet) / maliyet
  double get markup => costPrice > 0 ? (sellPrice - costPrice) / costPrice * 100 : 0;

  /// Doluluk çubuğunun tam dolu sayıldığı seviye
  double get capacity {
    if (maxStock > 0) return maxStock;
    if (reorderPoint > 0) return reorderPoint * 3;
    return stock > 0 ? stock : 1;
  }

  double get fill => (stock / capacity).clamp(0.0, 1.0);

  /// Önerilen sipariş miktarı:
  /// hedef seviye − (mevcut stok + açık siparişler) + tedarik süresi boyunca beklenen tüketim.
  /// 0 dönerse yeni sipariş gerekmez (açık siparişler yeterli).
  double get suggestedOrderQty {
    final q = targetLevel - projectedStock + leadDemand;
    return q >= 1 ? q.ceilToDouble() : 0;
  }

  factory AppProduct.fromMap(String id, Map<dynamic, dynamic> map) {
    final moves = <AppStockMove>[];
    final mm = _pMap(map['movements']);
    if (mm != null) {
      mm.forEach((k, v) {
        final m = _pMap(v);
        if (m == null) return;
        moves.add(AppStockMove(
          id: k.toString(),
          type: m['type']?.toString() ?? 'in',
          qty: _pDouble(m['qty']),
          note: m['note']?.toString() ?? '',
          reference: m['ref']?.toString() ?? '',
          at: _pInt(m['at']),
        ));
      });
      moves.sort((a, b) => b.at.compareTo(a.at));
    }

    final compat = _pList(map['compatible'])
        .map((e) => e?.toString() ?? '')
        .where((e) => e.trim().isNotEmpty)
        .toList();

    return AppProduct(
      id: id,
      name: map['name']?.toString() ?? 'Unnamed product',
      sku: map['sku']?.toString() ?? '',
      barcode: map['barcode']?.toString() ?? '',
      brand: map['brand']?.toString() ?? '',
      category: map['category']?.toString() ?? '',
      unit: map['unit']?.toString() ?? 'pcs',
      description: map['description']?.toString() ?? '',
      stock: _pDouble(map['stock']),
      reorderPoint: _pDouble(map['reorderPoint'] ?? map['minStock']),
      maxStock: _pDouble(map['maxStock']),
      costPrice: _pDouble(map['costPrice']),
      sellPrice: _pDouble(map['sellPrice'] ?? map['unitPrice']),
      location: map['location']?.toString() ?? '',
      supplierId: map['supplierId']?.toString() ?? '',
      supplierName: map['supplierName']?.toString() ?? '',
      compatible: compat,
      notes: map['notes']?.toString() ?? '',
      active: map['active'] != false,
      createdAt: _pInt(map['createdAt']),
      updatedAt: _pInt(map['updatedAt']),
      lastRestockedAt: _pInt(map['lastRestockedAt']),
      movements: moves,
    );
  }
}

/// Açık bir siparişin henüz gelmemiş bir satırı.
class AppOpenPoLine {
  final AppSupplier supplier;
  final AppSupplierOrder order;
  final int index;
  final AppSupplierItem item;
  const AppOpenPoLine({required this.supplier, required this.order, required this.index, required this.item});
}

/// Teslim alınmış ama henüz envantere eklenmemiş sipariş kalemi (Inventory → Add product kaynağı).
class AppReceivedLine {
  final AppSupplier supplier;
  final AppSupplierOrder order;
  final int index;
  final AppSupplierItem item;

  /// Kalem artık envanterdeki bir ürüne karşılık geliyorsa o ürün (stok ona eklenir).
  final AppProduct? match;
  const AppReceivedLine({required this.supplier, required this.order, required this.index, required this.item, this.match});

  int get qty => item.awaitingStock;
  String get key => '${supplier.id}/${order.id}/$index';
}

/// Satın alma siparişleri ↔ envanter bağlantısı (yoldaki miktar, ürün eşleştirme).
class StockPlanner {
  /// Kalemi envanterdeki ürüne bağlar: önce productId; eski kayıtlarda yalnızca ADI TEK ürünle eşleşirse.
  static AppProduct? matchProduct(AppSupplierItem i, List<AppProduct> products) {
    if (i.productId.isNotEmpty) {
      for (final p in products) {
        if (p.id == i.productId) return p;
      }
      return null;
    }
    final key = i.name.trim().toLowerCase();
    if (key.isEmpty) return null;
    AppProduct? hit;
    var n = 0;
    for (final p in products) {
      if (p.name.trim().toLowerCase() == key) {
        hit = p;
        n++;
      }
    }
    return n == 1 ? hit : null;
  }

  /// Teslimat bekleyen satırlar. [productId] verilirse yalnızca o ürüne ait olanlar.
  static List<AppOpenPoLine> openLines(List<AppSupplier> suppliers, List<AppProduct> products, {String? productId}) {
    final out = <AppOpenPoLine>[];
    for (final s in suppliers) {
      for (final o in s.orders) {
        if (!o.isOpen) continue;
        for (var idx = 0; idx < o.items.length; idx++) {
          final it = o.items[idx];
          if (it.remaining <= 0) continue;
          if (productId != null) {
            if (matchProduct(it, products)?.id != productId) continue;
          }
          out.add(AppOpenPoLine(supplier: s, order: o, index: idx, item: it));
        }
      }
    }
    return out;
  }

  /// Teslim alınıp envantere eklenmeyi bekleyen kalemler (kısmi teslim / iptal edilmiş siparişler
  /// dahil: yalnızca gerçekten gelen miktar). Eski kayıtlarda ürünü zaten olan kalemler atlanır;
  /// o dönemde stok elle güncelleniyordu.
  static List<AppReceivedLine> receivedLines(List<AppSupplier> suppliers, List<AppProduct> products) {
    final out = <AppReceivedLine>[];
    for (final s in suppliers) {
      for (final o in s.orders) {
        for (var idx = 0; idx < o.items.length; idx++) {
          final it = o.items[idx];
          if (it.awaitingStock <= 0) continue;
          final p = matchProduct(it, products);
          if (it.stockedDerived && p != null) continue;
          out.add(AppReceivedLine(supplier: s, order: o, index: idx, item: it, match: p));
        }
      }
    }
    return out;
  }

  static Map<String, double> openOrderQty(List<AppSupplier> suppliers, List<AppProduct> products) {
    final map = <String, double>{};
    for (final l in openLines(suppliers, products)) {
      final p = matchProduct(l.item, products);
      if (p == null) continue;
      map[p.id] = (map[p.id] ?? 0) + l.item.remaining;
    }
    return map;
  }

  /// Ürünlere yoldaki miktarı ve tedarik süresini işler.
  static List<AppProduct> decorate(List<AppProduct> products, List<AppSupplier> suppliers) {
    final onOrder = openOrderQty(suppliers, products);
    final lead = <String, int>{for (final s in suppliers) s.id: s.leadTimeDays};
    return [
      for (final p in products) p.withPlanning(onOrder: onOrder[p.id] ?? 0, leadTimeDays: lead[p.supplierId] ?? 0),
    ];
  }
}

// ==========================================
// 9. SUBSCRIPTION & BILLING
// merchants/{mid}/subscription · merchants/{mid}/payments/{pid} · platform/billing
// ==========================================
int _normMs(int v) => (v > 0 && v < 100000000000) ? v * 1000 : v;

class AppSubscription {
  /// trial | standard | premium | enterprise
  final String plan;
  final bool active;

  /// monthly | yearly
  final String period;
  final int trialEndsAt;
  final int startedAt;
  final int renewsAt;

  /// > 0 ise dönem sonunda iptal planlanmış
  final int cancelAt;
  final int cancelledAt;
  final String cancelReason;

  /// Ödeme doğrulanana kadar geçici aktivasyon
  final bool provisional;
  final String provisionalPaymentId;
  final Map<String, dynamic> previous;

  const AppSubscription({
    this.plan = 'trial',
    this.active = true,
    this.period = 'monthly',
    this.trialEndsAt = 0,
    this.startedAt = 0,
    this.renewsAt = 0,
    this.cancelAt = 0,
    this.cancelledAt = 0,
    this.cancelReason = '',
    this.provisional = false,
    this.provisionalPaymentId = '',
    this.previous = const {},
  });

  bool get isTrial => plan.isEmpty || plan == 'trial';
  int get trialEnd => _normMs(trialEndsAt);
  int get periodEnd => _normMs(renewsAt);
  int get periodStart => _normMs(startedAt);
  int get endMs => isTrial ? trialEnd : periodEnd;

  /// trial | trial_expired | active | verifying | cancelling | expired | inactive
  String get state {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (isTrial) {
      return (trialEnd > 0 && now > trialEnd) ? 'trial_expired' : 'trial';
    }
    final end = periodEnd;
    if (end > 0 && now > end) return 'expired';
    if (!active) return 'inactive';
    if (cancelAt > 0) return 'cancelling';
    if (provisional) return 'verifying';
    return 'active';
  }

  bool get isPaidLive => const ['active', 'verifying', 'cancelling'].contains(state);
  bool get isLive => state == 'trial' || isPaidLive;

  factory AppSubscription.fromMap(Map<dynamic, dynamic>? raw) {
    final m = raw ?? const <dynamic, dynamic>{};
    final prev = _pMap(m['previous']);
    return AppSubscription(
      plan: m['plan']?.toString() ?? 'trial',
      active: m.containsKey('active') ? m['active'] == true : true,
      period: m['period']?.toString() == 'yearly' ? 'yearly' : 'monthly',
      trialEndsAt: _pInt(m['trialEndsAt']),
      startedAt: _pInt(m['startedAt']),
      renewsAt: _pInt(m['renewsAt']),
      cancelAt: _pInt(m['cancelAt']),
      cancelledAt: _pInt(m['cancelledAt']),
      cancelReason: m['cancelReason']?.toString() ?? '',
      provisional: m['provisional'] == true,
      provisionalPaymentId: m['provisionalPaymentId']?.toString() ?? '',
      previous: prev == null
          ? const {}
          : Map<String, dynamic>.from(prev.map((k, v) => MapEntry(k.toString(), v))),
    );
  }
}

class AppPayment {
  final String id;
  final String invoice;
  final String plan;
  final String period;
  final double amount;
  final double credit;

  /// instapay | bank | card | credit
  final String method;
  final String reference;
  final String sender;

  /// verifying | paid | rejected | cancelled | refunded
  final String status;
  final int createdAt;
  final int verifiedAt;
  final int periodStart;
  final int periodEnd;
  final String note;

  const AppPayment({
    required this.id,
    required this.invoice,
    required this.plan,
    required this.period,
    required this.amount,
    required this.credit,
    required this.method,
    required this.reference,
    required this.sender,
    required this.status,
    required this.createdAt,
    required this.verifiedAt,
    required this.periodStart,
    required this.periodEnd,
    required this.note,
  });

  bool get isPaid => status == 'paid';
  bool get isPending => status == 'verifying';
  bool get isRejected => status == 'rejected';

  factory AppPayment.fromMap(String id, Map<dynamic, dynamic> m) {
    return AppPayment(
      id: id,
      invoice: m['invoice']?.toString() ?? 'SUB-0000',
      plan: m['plan']?.toString() ?? '',
      period: m['period']?.toString() == 'yearly' ? 'yearly' : 'monthly',
      amount: _pDouble(m['amount']),
      credit: _pDouble(m['credit']),
      method: m['method']?.toString() ?? '',
      reference: m['reference']?.toString() ?? '',
      sender: m['sender']?.toString() ?? '',
      status: m['status']?.toString() ?? 'verifying',
      createdAt: _normMs(_pInt(m['createdAt'])),
      verifiedAt: _normMs(_pInt(m['verifiedAt'])),
      periodStart: _normMs(_pInt(m['periodStart'])),
      periodEnd: _normMs(_pInt(m['periodEnd'])),
      note: m['note']?.toString() ?? '',
    );
  }
}

/// platform/billing — Revline'ın ödeme bilgileri (DB'den değiştirilebilir)
class AppBillingConfig {
  final bool configured;
  final String instapayAddress;
  final String instapayName;
  final String bankName;
  final String bankAccountName;
  final String bankAccount;

  /// Banka bilgisi gerçekten girilmiş mi (varsayılan demo değil).
  final bool bankConfigured;

  /// REVLINE Payments Worker adresi (XPay ödemeleri). Boşsa çevrimiçi ödeme kapalı.
  final String paymentsApiUrl;

  const AppBillingConfig({
    this.configured = false,
    this.bankConfigured = false,
    this.paymentsApiUrl = '',
    this.instapayAddress = 'revline@instapay',
    this.instapayName = 'Revline',
    this.bankName = 'Your bank',
    this.bankAccountName = 'Revline',
    this.bankAccount = 'EG00 0000 0000 0000 0000 0000 0000',
  });

  factory AppBillingConfig.fromMap(Map<dynamic, dynamic> m) {
    const d = AppBillingConfig();
    String s(String k, String fb) {
      final v = m[k]?.toString().trim() ?? '';
      return v.isEmpty ? fb : v;
    }

    return AppBillingConfig(
      configured: m['instapayAddress']?.toString().trim().isNotEmpty ?? false,
      instapayAddress: s('instapayAddress', d.instapayAddress),
      instapayName: s('instapayName', d.instapayName),
      bankName: s('bankName', d.bankName),
      bankAccountName: s('bankAccountName', d.bankAccountName),
      bankAccount: s('bankAccount', d.bankAccount),
      bankConfigured: m['bankAccount']?.toString().trim().isNotEmpty ?? false,
      paymentsApiUrl: m['paymentsApiUrl']?.toString().trim() ?? '',
    );
  }
}

// ==========================================
// 10. BRANCH (Şube)
// Hiyerarşi: merchants/{mid}/branches/{bid}
// ==========================================
const List<String> kBranchDays = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

/// Plana göre en fazla şube sayısı. null = sınırsız.
/// TEK KAYNAK: Settings ve Branches sayfaları aynı fonksiyonu kullanır.
///   standard = 1 · premium = 2 · enterprise = 4 · trial = standard gibi (1)
int? branchLimitForPlan(String plan) {
  switch (plan.trim().toLowerCase()) {
    case 'enterprise':
      return 4;
    case 'premium':
      return 2;
    default:
      return 1; // standard, trial ve bilinmeyen planlar
  }
}

/// Tam özel görünüm (logo + renkler): Premium ve Enterprise.
/// Standard ve deneme sadece logo yükleyebilir.
bool planAllowsColors(String plan) {
  final p = plan.trim().toLowerCase();
  return p == 'premium' || p == 'enterprise';
}

/// Haftalık otomatik e-posta raporu (gelişmiş rapor & analitik): sadece Enterprise.
bool planAllowsWeeklyReport(String plan) => plan.trim().toLowerCase() == 'enterprise';

class AppBranchHours {
  final bool closed;
  final String open; // HH:mm
  final String close; // HH:mm

  const AppBranchHours({this.closed = false, this.open = '09:00', this.close = '18:00'});

  AppBranchHours copyWith({bool? closed, String? open, String? close}) =>
      AppBranchHours(closed: closed ?? this.closed, open: open ?? this.open, close: close ?? this.close);

  /// Settings'teki çalışma saati kaydını şube saatine çevirir.
  static AppBranchHours fromDay(AppDayHours d) => AppBranchHours(closed: d.closed, open: d.open, close: d.close);

  Map<String, Object?> toMap() => <String, Object?>{'closed': closed, 'open': open, 'close': close};

  static int toMinutes(String s) {
    final p = s.split(':');
    if (p.length < 2) return 0;
    return (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
  }

  bool isOpenAt(int minutes) {
    if (closed) return false;
    final o = toMinutes(open);
    final c = toMinutes(close);
    if (c == o) return true; // 24 saat
    return c > o ? (minutes >= o && minutes < c) : (minutes >= o || minutes < c);
  }
}

class AppBranch {
  final String id;
  final String name;
  final String code;
  bool isDefault;
  final bool active;

  /// true → bu şube merkezin kendisidir (ana şube). Kodu = merkezin servis kodu;
  /// adres, telefon, WhatsApp, harita linki ve çalışma saatleri Settings'ten gelir.
  final bool isCenter;
  final String address;
  final String area;
  final String city;
  final String mapsUrl;
  final String phone;
  final String whatsapp;
  final String email;
  final String managerName;
  final String managerPhone;
  final int bays;
  final int technicians;
  final List<String> services;
  final List<String> amenities;
  final String notes;
  final Map<String, AppBranchHours> hours;
  final int createdAt;
  final int updatedAt;

  AppBranch({
    required this.id,
    required this.name,
    required this.code,
    this.isDefault = false,
    this.active = true,
    this.isCenter = false,
    this.address = '',
    this.area = '',
    this.city = '',
    this.mapsUrl = '',
    this.phone = '',
    this.whatsapp = '',
    this.email = '',
    this.managerName = '',
    this.managerPhone = '',
    this.bays = 0,
    this.technicians = 0,
    this.services = const [],
    this.amenities = const [],
    this.notes = '',
    this.hours = const {},
    this.createdAt = 0,
    this.updatedAt = 0,
  });

  String get fullAddress => [address, area, city].where((e) => e.trim().isNotEmpty).join(', ');

  /// Merkez (Settings) bilgilerini bu şubenin üstüne bindirir.
  /// Settings'ten gelenler: adres, telefon, WhatsApp, harita linki, çalışma saatleri.
  /// Şubeye ait kalanlar: ad, yönetici, bölge/şehir, kapasite, hizmetler, notlar.
  AppBranch withCenter(AppCenterSettings c) => AppBranch(
    id: id,
    name: name,
    // Merkez şubenin kodu HER ZAMAN merkezin güncel servis kodudur (kod yenilenince kayıttaki
    // eski kod gösterilip QR'a basılmasın — müşteri o kodla "geçersiz" alıyordu).
    code: c.serviceCode.replaceAll('-', '').trim().isEmpty ? code : c.serviceCode.trim(),
    isDefault: isDefault,
    active: active,
    isCenter: true,
    address: c.address.trim(),
    area: area,
    city: city,
    mapsUrl: c.mapsUrl.trim(),
    phone: c.phone.trim(),
    whatsapp: c.whatsapp.trim(),
    email: email,
    managerName: managerName,
    managerPhone: managerPhone,
    bays: bays,
    technicians: technicians,
    services: services,
    amenities: amenities,
    notes: notes,
    hours: {
      for (final k in kBranchDays) k: AppBranchHours.fromDay(c.hours[k] ?? AppDayHours.defaultFor(k)),
    },
    createdAt: createdAt,
    updatedAt: updatedAt,
  );

  AppBranchHours get todayHours => hours[kBranchDays[DateTime.now().weekday - 1]] ?? const AppBranchHours();

  bool get isOpenNow {
    if (!active) return false;
    final n = DateTime.now();
    return todayHours.isOpenAt(n.hour * 60 + n.minute);
  }

  factory AppBranch.fromMap(String id, Map<dynamic, dynamic> map) {
    List<String> strs(dynamic v) =>
        _pList(v).map((e) => e?.toString() ?? '').where((e) => e.trim().isNotEmpty).toList();

    final hm = _pMap(map['hours']);
    final hours = <String, AppBranchHours>{};
    for (final d in kBranchDays) {
      final h = _pMap(hm?[d]);
      hours[d] = h == null
          ? const AppBranchHours()
          : AppBranchHours(
        closed: h['closed'] == true,
        open: h['open']?.toString() ?? '09:00',
        close: h['close']?.toString() ?? '18:00',
      );
    }

    return AppBranch(
      id: id,
      name: map['name']?.toString() ?? 'Main Branch',
      code: map['code']?.toString() ?? '',
      isDefault: map['isDefault'] == true,
      active: map['active'] != false,
      isCenter: map['isCenter'] == true,
      address: map['address']?.toString() ?? '',
      area: map['area']?.toString() ?? '',
      city: map['city']?.toString() ?? '',
      mapsUrl: map['mapsUrl']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      whatsapp: map['whatsapp']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      managerName: map['managerName']?.toString() ?? map['manager']?.toString() ?? '',
      managerPhone: map['managerPhone']?.toString() ?? '',
      bays: _pInt(map['bays']),
      technicians: _pInt(map['technicians']),
      services: strs(map['services']),
      amenities: strs(map['amenities']),
      notes: map['notes']?.toString() ?? '',
      hours: hours,
      createdAt: _pInt(map['createdAt']),
      updatedAt: _pInt(map['updatedAt']),
    );
  }
}

// ==========================================
// 8. LOYALTY (Sadakat Programı)
// merchants/{mid}/loyalty/config
// merchants/{mid}/loyalty/rules/{id}
// merchants/{mid}/rewards/{id}
// merchants/{mid}/loyaltyLog/{id}
// customers/{uid}/merchants/{mid}/{loyaltyPoints, lifetimePoints, tier, claims/{cid}}
// ==========================================
class AppLoyaltyConfig {
  static const tierNames = ['Bronze', 'Silver', 'Gold', 'Platinum'];

  final bool enabled;
  final double earnRate; // kaç EGP harcamada 1 puan
  final int redeemRate; // kaç puan = 1 EGP
  final double silverAt; // yaşam boyu harcama eşikleri (EGP)
  final double goldAt;
  final double platinumAt;

  const AppLoyaltyConfig({
    this.enabled = true,
    this.earnRate = 10,
    this.redeemRate = 10,
    this.silverAt = 5000,
    this.goldAt = 20000,
    this.platinumAt = 50000,
  });

  static String normalizeTier(dynamic v) {
    final s = (v?.toString() ?? '').trim().toLowerCase();
    for (final t in tierNames) {
      if (t.toLowerCase() == s) return t;
    }
    return 'Bronze';
  }

  /// Puanların EGP karşılığı (yükümlülük)
  double valueOf(int points) => redeemRate > 0 ? points / redeemRate : 0.0;

  /// Bir tutarın kazandıracağı puan
  int pointsFor(double amount) => earnRate > 0 ? (amount / earnRate).floor() : 0;

  double thresholdOf(String tier) {
    switch (tier) {
      case 'Silver':
        return silverAt;
      case 'Gold':
        return goldAt;
      case 'Platinum':
        return platinumAt;
      default:
        return 0;
    }
  }

  /// Müşteriye ve panele gösterilen TEK tier kuralı (müşteri uygulaması offers_screen ile aynı):
  ///   • personel tier'ı elle sabitlediyse (tierManual == true) → kayıtlı tier aynen
  ///   • aksi halde → kayıtlı tier ile harcamadan hesaplanan tier'ın YÜKSEĞİ
  ///     (puan/harcama arttıkça otomatik yükselir; panelin yükselttiği tier korunur)
  String effectiveTier({required Object? stored, required bool manual, required double spend}) {
    final s = normalizeTier(stored);
    if (manual) return s;
    final c = tierFor(spend);
    return tierNames.indexOf(c) > tierNames.indexOf(s) ? c : s;
  }

  String tierFor(double spend) {
    if (spend >= platinumAt) return 'Platinum';
    if (spend >= goldAt) return 'Gold';
    if (spend >= silverAt) return 'Silver';
    return 'Bronze';
  }

  String? nextTier(String tier) {
    final i = tierNames.indexOf(tier);
    return (i < 0 || i >= tierNames.length - 1) ? null : tierNames[i + 1];
  }

  factory AppLoyaltyConfig.fromMap(Map<dynamic, dynamic>? m) {
    if (m == null) return const AppLoyaltyConfig();
    final earn = _pDouble(m['earnRate']);
    final redeem = _pInt(m['redeemRate']);
    return AppLoyaltyConfig(
      enabled: m['enabled'] != false,
      earnRate: earn > 0 ? earn : 10,
      redeemRate: redeem > 0 ? redeem : 10,
      silverAt: m.containsKey('silverAt') ? _pDouble(m['silverAt']) : 5000,
      goldAt: m.containsKey('goldAt') ? _pDouble(m['goldAt']) : 20000,
      platinumAt: m.containsKey('platinumAt') ? _pDouble(m['platinumAt']) : 50000,
    );
  }
}

class AppLoyaltyRule {
  final String id;
  final String label;
  final String description;
  final int points;
  final bool enabled;

  AppLoyaltyRule({
    required this.id,
    required this.label,
    required this.description,
    required this.points,
    required this.enabled,
  });

  factory AppLoyaltyRule.fromMap(String id, Map<dynamic, dynamic> m) => AppLoyaltyRule(
    id: id,
    label: m['label']?.toString() ?? 'Rule',
    description: m['description']?.toString() ?? '',
    points: _pInt(m['points']),
    enabled: m['enabled'] != false,
  );
}

class AppLoyaltyReward {
  final String id;
  final String title;
  final String description;
  final int cost;
  final bool active;
  final int createdAt;

  AppLoyaltyReward({
    required this.id,
    required this.title,
    required this.description,
    required this.cost,
    required this.active,
    required this.createdAt,
  });

  factory AppLoyaltyReward.fromMap(String id, Map<dynamic, dynamic> m) => AppLoyaltyReward(
    id: id,
    title: m['title']?.toString() ?? 'Reward',
    description: m['description']?.toString() ?? '',
    cost: _pInt(m['cost']),
    active: m['active'] != false,
    createdAt: _pInt(m['createdAt']),
  );
}

class AppLoyaltyClaim {
  final String id;
  final String rewardId;
  final String title;
  final int cost;
  final String status;
  final int at;

  /// Müşterinin ödülü talep ederken üretilen 6 haneli kupon kodu (yoksa boş).
  final String redemptionCode;

  AppLoyaltyClaim({
    required this.id,
    required this.rewardId,
    required this.title,
    required this.cost,
    required this.status,
    required this.at,
    this.redemptionCode = '',
  });
}

/// merchants/{mid}/claims/{claimId} — müşteri uygulamasından gelen ödül talebi.
/// Alanlar: customerId, rewardId, redemptionCode, status (+ isteğe bağlı title, cost, claimedAt).
/// Teslim edilince status = 'redeemed' olur.
class AppRewardClaim {
  final String id;
  final String customerId;
  final String rewardId;
  final String code;
  final String status;
  final String title;
  final int cost;
  final int at;
  final int redeemedAt;
  final String redeemedBy;
  final int cancelledAt;
  final String cancelReason;

  const AppRewardClaim({
    required this.id,
    required this.customerId,
    required this.rewardId,
    required this.code,
    required this.status,
    required this.title,
    required this.cost,
    required this.at,
    this.redeemedAt = 0,
    this.redeemedBy = '',
    this.cancelledAt = 0,
    this.cancelReason = '',
  });

  /// Teslim bekleyen durumlar (müşteri uygulaması hangisini yazarsa yazsın).
  static const pendingStates = <String>{'', 'pending', 'claimed', 'active', 'issued', 'new', 'open'};
  static const doneStates = <String>{'redeemed', 'delivered', 'fulfilled', 'completed', 'used'};
  static const cancelledStates = <String>{'cancelled', 'canceled', 'rejected', 'refunded', 'expired', 'void'};

  static String norm(Object? s) => s?.toString().trim().toLowerCase() ?? '';

  static bool isPendingStatus(Object? s) => pendingStates.contains(norm(s));

  String get state => norm(status);
  bool get isPending => pendingStates.contains(state);
  bool get isDone => doneStates.contains(state);
  bool get isCancelled => cancelledStates.contains(state);

  /// pending | done | cancelled
  String get bucket => isDone ? 'done' : (isCancelled ? 'cancelled' : 'pending');

  factory AppRewardClaim.fromMap(String id, Map<dynamic, dynamic> m) => AppRewardClaim(
    id: id,
    customerId: (m['customerId'] ?? m['userId'] ?? m['uid'] ?? '').toString(),
    rewardId: (m['rewardId'] ?? '').toString(),
    code: (m['redemptionCode'] ?? m['code'] ?? '').toString().trim(),
    status: (m['status'] ?? '').toString(),
    title: (m['title'] ?? m['rewardTitle'] ?? m['rewardName'] ?? '').toString(),
    cost: _pInt(m['cost'] ?? m['pointsCost'] ?? m['points']),
    at: _pInt(m['claimedAt'] ?? m['createdAt'] ?? m['at']),
    redeemedAt: _pInt(m['redeemedAt']),
    redeemedBy: (m['redeemedBy'] ?? '').toString(),
    cancelledAt: _pInt(m['cancelledAt']),
    cancelReason: (m['cancelReason'] ?? '').toString(),
  );
}

class AppLoyaltyLog {
  final String id;
  final String customerId;
  final String customerName;
  final int delta;
  final String reason;

  /// adjust | bonus | campaign | redeem | earn
  final String type;
  final int balanceAfter;
  final int at;

  AppLoyaltyLog({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.delta,
    required this.reason,
    required this.type,
    required this.balanceAfter,
    required this.at,
  });

  factory AppLoyaltyLog.fromMap(String id, Map<dynamic, dynamic> m) => AppLoyaltyLog(
    id: id,
    customerId: m['customerId']?.toString() ?? '',
    customerName: m['customerName']?.toString() ?? '',
    delta: _pInt(m['delta']),
    reason: m['reason']?.toString() ?? '',
    type: m['type']?.toString() ?? 'adjust',
    balanceAfter: _pInt(m['balanceAfter']),
    at: _pInt(m['at']),
  );
}

class AppLoyaltyMember {
  final String id;
  final String name;
  final String phone;
  final String tier;
  final int points;
  final int lifetimePoints;
  final double totalSpend;
  final int visits;
  final DateTime joinedAt;
  final DateTime lastVisit;
  final List<AppLoyaltyClaim> claims;

  /// Şube kaydı müşteri uygulamasından bağlanmışsa true (sadakat customers/{uid}/merchants/{mid} altında).
  final bool linked;

  /// Merkezin aktif müşteri listesinden kaldırılmış (bkz. AppCustomer.archived).
  final bool archived;

  /// L-08: veritabanında KAYITLI kademe ([tier] ise etkin kademedir: kayıtlı ile harcamaya göre
  /// hesaplananın yükseği, elle sabitlenmişse kayıtlı).
  final String storedTier;

  AppLoyaltyMember({
    required this.id,
    required this.name,
    required this.phone,
    required this.tier,
    required this.points,
    required this.lifetimePoints,
    required this.totalSpend,
    required this.visits,
    required this.joinedAt,
    required this.lastVisit,
    required this.claims,
    this.linked = false,
    this.archived = false,
    String? storedTier,
  }) : storedTier = storedTier ?? tier;

  factory AppLoyaltyMember.fromMap(String id, Map<dynamic, dynamic> map, {required String mid, AppLoyaltyConfig? loyalty}) {
    final profile = _pMap(map['profile']) ?? map;
    final root = _pMap(map['merchants']);
    final ms = (root != null ? _pMap(root[mid]) : null) ?? map;

    final claims = <AppLoyaltyClaim>[];
    final cm = _pMap(ms['claims']);
    if (cm != null) {
      cm.forEach((k, v) {
        final c = _pMap(v);
        if (c == null) {
          claims.add(AppLoyaltyClaim(id: k.toString(), rewardId: k.toString(), title: k.toString(), cost: 0, status: 'claimed', at: 0));
          return;
        }
        claims.add(AppLoyaltyClaim(
          id: k.toString(),
          rewardId: c['rewardId']?.toString() ?? '',
          title: (c['title'] ?? c['rewardTitle'] ?? c['name'] ?? 'Reward').toString(),
          cost: _pInt(c['cost'] ?? c['points']),
          status: c['status']?.toString() ?? 'claimed',
          at: _pInt(c['claimedAt'] ?? c['at'] ?? c['createdAt']),
          redemptionCode: (c['redemptionCode'] ?? c['code'] ?? '').toString(),
        ));
      });
      claims.sort((a, b) => b.at.compareTo(a.at));
    }

    final points = ms.containsKey('loyaltyPoints')
        ? _pInt(ms['loyaltyPoints'])
        : _pInt(map['points'] ?? map['loyaltyPoints']);
    final lifetime = _pInt(ms['lifetimePoints']);

    return AppLoyaltyMember(
      id: id,
      name: profile['name']?.toString() ?? map['name']?.toString() ?? 'Unknown Customer',
      phone: profile['phone']?.toString() ?? map['phone']?.toString() ?? '',
      tier: loyalty == null
          ? AppLoyaltyConfig.normalizeTier(ms['tier'] ?? map['tier'])
          : loyalty.effectiveTier(
              stored: ms['tier'] ?? map['tier'],
              manual: (ms['tierManual'] ?? map['tierManual']) == true,
              spend: _pDouble(ms['totalSpend'] ?? map['totalSpend']),
            ),
      points: points,
      lifetimePoints: lifetime > points ? lifetime : points,
      totalSpend: _pDouble(ms['totalSpend'] ?? map['totalSpend']),
      visits: _pInt(ms['visits'] ?? map['visits']),
      joinedAt: _pDate(ms['joinedAt'] ?? map['joinedAt']),
      lastVisit: _pDate(ms['lastVisit'] ?? map['lastVisit']),
      claims: claims,
      linked: map['linked'] == true,
      archived: map[kCustomerArchivedKey] == true,
      storedTier: AppLoyaltyConfig.normalizeTier(ms['tier'] ?? map['tier']),
    );
  }
}

// ==========================================
// 9. CENTER SETTINGS (Merkez Ayarları)
// merchants/{mid}: name, slogan, ownerName, phone, email, address, logoUrl,
//   primaryColor, secondaryColor, serviceCode, subscription{plan,active,trialEndsAt}
// merchants/{mid}/branches/{bid}   <- şubelerin TEK deposu (Branches sayfası ile ortak; eski branchList kalktı)
// merchants/{mid}/settings/{hours, booking, billing, notifications, channels}
// ==========================================
// class AppBranch {
//   final String id;
//   final String name;
//   final String address;
//   final String phone;
//
//   AppBranch({required this.id, required this.name, required this.address, required this.phone});
//
//   factory AppBranch.fromMap(String id, Map<dynamic, dynamic> m) => AppBranch(
//     id: id,
//     name: m['name']?.toString() ?? 'Branch',
//     address: m['address']?.toString() ?? '',
//     phone: m['phone']?.toString() ?? '',
//   );
// }

class AppDayHours {
  final bool closed;
  final String open; // HH:mm
  final String close; // HH:mm

  const AppDayHours({required this.closed, required this.open, required this.close});

  AppDayHours copyWith({bool? closed, String? open, String? close}) =>
      AppDayHours(closed: closed ?? this.closed, open: open ?? this.open, close: close ?? this.close);

  static AppDayHours defaultFor(String key) => AppDayHours(closed: key == 'fri', open: '09:00', close: '18:00');
}

class AppCenterSettings {
  static const dayKeys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  final String id;
  final String name;
  final String slogan;
  final String ownerName;
  final String phone;
  final String email;
  final String address;
  final String logoUrl;
  final String primaryColor;
  final String secondaryColor;
  final String serviceCode;
  final bool codeActive;
  final String plan;
  final bool subActive;
  final int trialEndsAt;
  /// merchants/{mid}/branches altındaki kayıt sayısı (tek şube deposu).
  final int branchCount;
  final Map<String, AppDayHours> hours;

  // booking
  final int slotMinutes;
  final int bufferMinutes;
  final int maxPerSlot;
  final int advanceDays;
  final int cancelWindowHours;
  final bool autoConfirm;

  // billing
  final double taxRate;
  final String invoicePrefix;
  final String invoiceFooter;
  final int paymentTerms;
  final List<String> payMethods;

  // notifications & channels
  final Map<String, bool> notifications;
  final String whatsapp;
  final String mapsUrl;

  AppCenterSettings({
    required this.id,
    required this.name,
    required this.slogan,
    required this.ownerName,
    required this.phone,
    required this.email,
    required this.address,
    required this.logoUrl,
    required this.primaryColor,
    required this.secondaryColor,
    required this.serviceCode,
    required this.codeActive,
    required this.plan,
    required this.subActive,
    required this.trialEndsAt,
    required this.branchCount,
    required this.hours,
    required this.slotMinutes,
    required this.bufferMinutes,
    required this.maxPerSlot,
    required this.advanceDays,
    required this.cancelWindowHours,
    required this.autoConfirm,
    required this.taxRate,
    required this.invoicePrefix,
    required this.invoiceFooter,
    required this.paymentTerms,
    required this.payMethods,
    required this.notifications,
    required this.whatsapp,
    required this.mapsUrl,
  });

  bool get isTrial => plan == 'trial';

  /// trialEndsAt geçmişse (trial) veya abonelik aktif değilse süre dolmuş sayılır.
  bool get isExpired {
    if (!subActive) return true;
    if (isTrial && trialEndsAt > 0 && trialEndsAt < DateTime.now().millisecondsSinceEpoch) return true;
    return false;
  }

  /// Özel renkler: Premium ve Enterprise. (Logo her planda serbest.)
  bool get brandingUnlocked => planAllowsColors(plan);

  /// Haftalık e-posta raporu: sadece Enterprise.
  bool get weeklyReportUnlocked => planAllowsWeeklyReport(plan);

  /// Plan başına şube limiti (null = sınırsız). Tek kaynak: [branchLimitForPlan].
  int? get branchLimit => branchLimitForPlan(plan);

  /// Kullanılan şube sayısı. Merkez her zaman 1. şubedir: kayıt henüz yoksa bile sayılır.
  int get branchesUsed => branchCount == 0 ? 1 : branchCount;

  bool notif(String key, {bool def = true}) => notifications[key] ?? def;

  factory AppCenterSettings.fromMap(String id, Map<dynamic, dynamic> map) {
    final sub = _pMap(map['subscription']) ?? {};
    final st = _pMap(map['settings']) ?? {};

    // Şubeler TEK yerde: merchants/{mid}/branches/{bid}. Eski kayıtlarda `branches` düz bir
    // sayı olabilir; o durumda kayıt yok sayılır (merkez yine de 1. şube kabul edilir).
    var branchCount = 0;
    final rawBranches = map['branches'];
    if (rawBranches is Map) {
      branchCount = rawBranches.values.where((v) => v is Map).length;
    } else if (rawBranches is List) {
      branchCount = rawBranches.where((v) => v is Map).length;
    }

    final hm = _pMap(st['hours']) ?? {};
    final hours = <String, AppDayHours>{};
    for (final k in dayKeys) {
      final d = _pMap(hm[k]);
      final def = AppDayHours.defaultFor(k);
      hours[k] = d == null
          ? def
          : AppDayHours(
        closed: d.containsKey('closed') ? d['closed'] == true : def.closed,
        open: d['open']?.toString() ?? def.open,
        close: d['close']?.toString() ?? def.close,
      );
    }

    final bk = _pMap(st['booking']) ?? {};
    final bl = _pMap(st['billing']) ?? {};
    final ch = _pMap(st['channels']) ?? {};
    final nf = _pMap(st['notifications']) ?? {};

    final methods = _pList(bl['payMethods']).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();

    return AppCenterSettings(
      id: id,
      name: map['name']?.toString() ?? 'Revline Center',
      slogan: map['slogan']?.toString() ?? '',
      ownerName: map['ownerName']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      email: map['email']?.toString() ?? '',
      address: map['address']?.toString() ?? '',
      logoUrl: map['logoUrl']?.toString() ?? '',
      primaryColor: map['primaryColor']?.toString() ?? '#8B1528',
      secondaryColor: map['secondaryColor']?.toString() ?? '#A62B3F',
      serviceCode: map['serviceCode']?.toString() ?? '------',
      codeActive: map['codeActive'] != false,
      plan: (sub['plan']?.toString() ?? 'trial').trim().toLowerCase(),
      subActive: sub['active'] == true,
      trialEndsAt: _pInt(sub['trialEndsAt']),
      branchCount: branchCount,
      hours: hours,
      slotMinutes: bk.containsKey('slotMinutes') ? _pInt(bk['slotMinutes']) : 60,
      bufferMinutes: _pInt(bk['bufferMinutes']),
      maxPerSlot: bk.containsKey('maxPerSlot') ? _pInt(bk['maxPerSlot']) : 3,
      advanceDays: bk.containsKey('advanceDays') ? _pInt(bk['advanceDays']) : 30,
      cancelWindowHours: bk.containsKey('cancelWindowHours') ? _pInt(bk['cancelWindowHours']) : 12,
      autoConfirm: bk['autoConfirm'] == true,
      taxRate: bl.containsKey('taxRate') ? _pDouble(bl['taxRate']) : 14,
      invoicePrefix: bl['invoicePrefix']?.toString() ?? 'INV',
      invoiceFooter: bl['invoiceFooter']?.toString() ?? '',
      paymentTerms: _pInt(bl['paymentTerms']),
      payMethods: methods.isEmpty ? const ['Cash', 'Card', 'InstaPay'] : methods,
      notifications: {for (final e in nf.entries) e.key.toString(): e.value == true},
      whatsapp: ch['whatsapp']?.toString() ?? '',
      mapsUrl: ch['mapsUrl']?.toString() ?? '',
    );
  }
}

// ==========================================
// 11. NOTIFICATIONS / CAMPAIGNS
// merchants/{mid}/notifications/{cid}  ·  platform/push
// ==========================================
class AppCampaign {
  final String id;
  final String title;
  final String body;

  /// push | whatsapp
  final String channel;
  final String audience;

  /// sending | sent | partial | failed | inbox_only | queued
  final String status;

  /// direct | gateway | none | wa.me
  final String transport;
  final int recipients;
  final int reachable;
  final int sent;
  final int failed;
  final int invalid;
  final int noToken;

  /// Müşteri uygulaması tarafından artırılır
  final int delivered;
  final int opened;
  final bool inbox;
  final int createdAt;
  final int finishedAt;

  /// uid -> ok | failed | invalid | no_token | inbox | opened | pending | no_number | skipped
  final Map<String, String> results;

  /// Kaydın bulunduğu düğüm (dataRoot altında): notifications (güncel) | campaigns (eski sürüm)
  final String node;

  const AppCampaign({
    required this.id,
    required this.title,
    required this.body,
    required this.channel,
    required this.audience,
    required this.status,
    required this.transport,
    required this.recipients,
    required this.reachable,
    required this.sent,
    required this.failed,
    required this.invalid,
    required this.noToken,
    required this.delivered,
    required this.opened,
    required this.inbox,
    required this.createdAt,
    required this.finishedAt,
    required this.results,
    this.node = 'notifications',
  });

  double get openRate => delivered > 0 ? opened / delivered : 0;

  factory AppCampaign.fromMap(String id, Map<dynamic, dynamic> m, {String node = 'notifications'}) {
    final r = _pMap(m['results']);
    return AppCampaign(
      id: id,
      title: m['title']?.toString() ?? '',
      body: m['body']?.toString() ?? '',
      channel: m['channel']?.toString() == 'whatsapp' ? 'whatsapp' : 'push',
      audience: m['audience']?.toString() ?? '',
      status: m['status']?.toString() ?? 'sent',
      transport: m['transport']?.toString() ?? '',
      recipients: _pInt(m['recipients']),
      reachable: _pInt(m['reachable']),
      sent: _pInt(m['sent']),
      failed: _pInt(m['failed']),
      invalid: _pInt(m['invalid']),
      noToken: _pInt(m['noToken']),
      delivered: _pInt(m['delivered']),
      opened: _pInt(m['opened']),
      inbox: m['inbox'] == true,
      createdAt: _normMs(_pInt(m['createdAt'])),
      finishedAt: _normMs(_pInt(m['finishedAt'])),
      results: r == null ? const {} : Map<String, String>.from(r.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''))),
      node: node,
    );
  }
}

/// platform/push — gönderim altyapısı ayarları (Firebase konsolundan elle girilir)
///
/// C-02: Panel YALNIZCA güvenilir bir push gateway'i (gatewayUrl) kullanır. Servis hesabı JSON'u
/// (private key) artık tarayıcıya hiç indirilmez ve tarayıcıda imzalama yapılmaz; `serviceAccount`
/// alanı okunmaz. Gateway yoksa bildirimler yalnızca uygulama içi kutuya (inbox) yazılır.
class AppPushConfig {
  final String projectId;
  final String gatewayUrl;

  const AppPushConfig({this.projectId = '', this.gatewayUrl = ''});

  bool get hasGateway => gatewayUrl.trim().startsWith('http');
  bool get ready => hasGateway;

  factory AppPushConfig.fromMap(Map<dynamic, dynamic> m) => AppPushConfig(
    projectId: m['projectId']?.toString().trim() ?? '',
    gatewayUrl: m['gatewayUrl']?.toString().trim() ?? '',
  );
}