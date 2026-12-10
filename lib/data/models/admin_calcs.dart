// lib/data/models/admin_calcs.dart
//
// Saf (Firebase / Flutter bağımsız) hesaplamalar. Sağlayıcılar (provider1.dart) ve sayfalar
// bu fonksiyonları kullanır; VM üzerinde birim testleriyle doğrulanır (test/admin_calcs_test.dart).

import 'model1.dart';

const int kDayMs = 86400000;

// ───────────────────────── Müşteri düzenleme / arşiv ─────────────────────────
//
// {dataRoot}/customerMeta/{uid}: merkezin müşteriyle ilgili KENDİ kayıtları. customers/{uid}/profile
// müşterinin kendisine aittir ve bağlı olduğu tüm merkezlerce paylaşılır; panel onu değiştirmez.
//   archived: {at, by, byId}           aktif listeden kaldırıldı
//   edits/{alan}: {value, was}         bu merkezin düzeltmesi; müşteri alanı kendi uygulamasından
//                                      sonradan değiştirirse (was artık tutmaz) müşterininki geçerlidir

const List<String> kCustomerEditFields = ['name', 'phone', 'email', 'notes'];

/// Ham kayıttaki alanın gösterilen değeri (AppCustomer.fromMap ile aynı öncelik).
String customerFieldValue(Map<dynamic, dynamic> raw, String field, String mid) {
  if (field == 'notes') {
    final ms = raw['merchants'] is Map ? (raw['merchants'] as Map)[mid] : null;
    return ((ms is Map ? ms['notes'] : null) ?? raw['notes'])?.toString() ?? '';
  }
  final profile = raw['profile'] is Map ? raw['profile'] as Map : raw;
  return (profile[field] ?? raw[field])?.toString() ?? '';
}

/// Ham müşteri kaydına merkezin düzeltmelerini ve arşiv işaretini uygular (kaynağı değiştirmez).
Map<dynamic, dynamic> applyCustomerMeta(Map<dynamic, dynamic> raw, dynamic meta, String mid) {
  if (meta is! Map) return raw;
  final out = Map<dynamic, dynamic>.of(raw);
  final edits = meta['edits'];
  if (edits is Map) {
    for (final f in kCustomerEditFields) {
      final e = edits[f];
      if (e is! Map || customerFieldValue(raw, f, mid) != (e['was']?.toString() ?? '')) continue;
      final v = e['value']?.toString() ?? '';
      if (f == 'notes') {
        final all = out['merchants'] is Map ? out['merchants'] as Map : null;
        final ms = all?[mid];
        if (all != null && ms is Map) {
          out['merchants'] = {...all, mid: {...ms, 'notes': v}};
        } else {
          out['notes'] = v;
        }
      } else if (out['profile'] is Map) {
        out['profile'] = {...out['profile'] as Map, f: v};
      } else {
        out[f] = v;
      }
    }
  }
  if (meta['archived'] is Map) out[kCustomerArchivedKey] = true;
  return out;
}

// ───────────────────────── Zaman yardımcıları ─────────────────────────

/// Saniye cinsinden yazılmış zaman damgalarını milisaniyeye çevirir (model1._normMs ile aynı kural).
int normEpochMs(int v) => (v > 0 && v < 100000000000) ? v * 1000 : v;

const String _pushChars = '-0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz';

/// Firebase push() anahtarının ilk 8 karakterinde gömülü oluşturulma zamanı (ms). Geçersizse 0.
int pushIdTimeMs(String id) {
  if (id.length != 20) return 0;
  var t = 0;
  for (var i = 0; i < 8; i++) {
    final v = _pushChars.indexOf(id[i]);
    if (v < 0) return 0;
    t = t * 64 + v;
  }
  // 2015 öncesi / 2100 sonrası değerler push anahtarı değildir.
  if (t < 1420070400000 || t > 4102444800000) return 0;
  return t;
}

// ───────────────────────── 1) Randevu rozeti ─────────────────────────

/// Randevunun "geliş" zamanı: createdAt (s/ms), yoksa push anahtarındaki zaman.
int appointmentArrivalMs(AppAppointment a) {
  final c = normEpochMs(a.createdAt);
  return c > 0 ? c : pushIdTimeMs(a.id);
}

/// Admin panelinin kendi oluşturduğu randevular "yeni gelen" sayılmaz.
bool isIncomingAppointment(AppAppointment a) => a.source.trim().toLowerCase() != 'admin';

/// Okunmamış (görülmemiş) randevu sayısı.
/// [seenAt] = {dataRoot}/settings/appointmentsSeenAt. Hiç yazılmamışsa (null) yalnızca onay
/// bekleyen gelen randevular sayılır; böylece eski geçmiş kayıtlar ilk açılışta rozet şişirmez.
int countUnseenAppointments(Iterable<AppAppointment> list, int? seenAt) {
  var n = 0;
  for (final a in list) {
    if (!isIncomingAppointment(a)) continue;
    if (seenAt == null || seenAt <= 0) {
      if (a.isPending) n++;
      continue;
    }
    final t = appointmentArrivalMs(a);
    if (t > seenAt) n++;
  }
  return n;
}

/// "Görüldü" filigranı olarak yazılacak değer: yüklü randevuların en yeni geliş zamanı.
/// Sunucu saatine değil kayıtların kendi zamanına dayanır (istemci saat kayması etkilemez).
int latestAppointmentArrivalMs(Iterable<AppAppointment> list) {
  var m = 0;
  for (final a in list) {
    final t = appointmentArrivalMs(a);
    if (t > m) m = t;
  }
  return m;
}

// ───────────────────────── 2) Aylık ciro hedefi ─────────────────────────

const double kRevenueGoalMax = 1000000000; // 1 milyar EGP: makul üst sınır

/// Kayıtlı hedefi doğrular. Eksik, sıfır, negatif, sonsuz ya da sayı olmayan değerler null döner.
double? sanitizeRevenueGoal(Object? raw) {
  double? v;
  if (raw is num) {
    v = raw.toDouble();
  } else if (raw is String) {
    v = double.tryParse(raw.replaceAll(',', '').trim());
  }
  if (v == null || v.isNaN || v.isInfinite || v <= 0) return null;
  if (v > kRevenueGoalMax) return kRevenueGoalMax;
  return v.roundToDouble();
}

/// Hedefe ulaşma oranı (0..1). Hedef yoksa 0.
double revenueGoalRatio(double revenue, double? goal) {
  if (goal == null || goal <= 0 || revenue.isNaN || revenue <= 0) return 0;
  final r = revenue / goal;
  return r.isFinite ? r.clamp(0.0, 1.0) : 0;
}

/// Kaydırıcı aralığı: hedefin ve bu ayın cirosunun rahatça sığacağı yuvarlak bir üst sınır.
double revenueGoalSliderMax(double? goal, double monthlyRevenue) {
  final base = [goal ?? 0, monthlyRevenue, 100000.0].reduce((a, b) => a > b ? a : b) * 2;
  final steps = [100000.0, 250000.0, 500000.0, 1000000.0, 2500000.0, 5000000.0, 10000000.0, 25000000.0, 50000000.0, 100000000.0, 250000000.0, 500000000.0, kRevenueGoalMax];
  for (final s in steps) {
    if (base <= s) return s;
  }
  return kRevenueGoalMax;
}

/// Kaydırıcı adımı (aralığın ~1/200'ü, yuvarlak bir sayıya çekilmiş).
double revenueGoalStep(double sliderMax) {
  if (sliderMax <= 250000) return 1000;
  if (sliderMax <= 1000000) return 5000;
  if (sliderMax <= 5000000) return 25000;
  if (sliderMax <= 25000000) return 100000;
  return 1000000;
}

// ───────────────────────── 6) Kalan abonelik günü ─────────────────────────

class SubscriptionRemaining {
  const SubscriptionRemaining({required this.state, required this.days, required this.hasEndDate});

  /// AppSubscription.state: trial | trial_expired | active | verifying | cancelling | expired | inactive
  final String state;

  /// Kalan tam gün (yukarı yuvarlanır, en az 0). Bitiş tarihi yoksa 0.
  final int days;
  final bool hasEndDate;

  bool get isTrial => state == 'trial' || state == 'trial_expired';
  bool get isExpired => state == 'trial_expired' || state == 'expired' || state == 'inactive';
}

SubscriptionRemaining subscriptionRemaining(AppSubscription s, int nowMs) {
  final end = s.endMs;
  final st = s.state;
  if (end <= 0) return SubscriptionRemaining(state: st, days: 0, hasEndDate: false);
  final left = end - nowMs;
  final days = left <= 0 ? 0 : (left / kDayMs).ceil();
  return SubscriptionRemaining(state: st, days: days, hasEndDate: true);
}

// ───────────────────────── 7) Otomatik sadakat puanı ─────────────────────────

/// Bir faturanın sahip olması gereken toplam puan.
/// - void → 0 (verilen puanlar geri alınır)
/// - program kapalı → mevcut ödül korunur (yeni puan verilmez, geri alma da yapılmaz)
/// - aksi halde: gerçekten ödenmiş tutar (fatura toplamını aşamaz) / earnRate, aşağı yuvarlanır.
///   Kısmi ödemeler kademeli puan kazandırır; ödeme silinirse puan aynı oranda düşer.
int loyaltyInvoiceTarget({
  required bool isVoid,
  required double amountPaid,
  required double total,
  required bool enabled,
  required double earnRate,
  required int awarded,
}) {
  if (isVoid) return 0;
  if (!enabled) return awarded;
  if (earnRate <= 0 || amountPaid.isNaN || total.isNaN) return awarded < 0 ? 0 : awarded;
  final paid = amountPaid < 0 ? 0.0 : (total > 0 && amountPaid > total ? total : amountPaid);
  // Kayan nokta artığı (ör. 99.99999) puan kaybettirmesin
  final pts = ((paid + 1e-6) / earnRate).floor();
  return pts < 0 ? 0 : pts;
}

/// Geri alma sırasında bakiyeyi 0'ın altına düşürmeyen etkin değişim.
int loyaltyEffectiveDelta(int delta, int balance) {
  if (delta >= 0) return delta;
  final b = balance < 0 ? 0 : balance;
  return delta < -b ? -b : delta;
}

// ───────────────────────── 4) Push istatistikleri ─────────────────────────

const Set<String> _reachedResults = {'ok', 'inbox', 'opened'};

class CampaignReach {
  const CampaignReach({required this.delivered, required this.opened, required this.trackable});

  /// Müşteriye ulaşan mesaj (FCM kabul etti ya da uygulama içi kutuya yazıldı)
  final int delivered;

  /// Açılan / okunan
  final int opened;

  /// Açılma takibi yapılabilen teslimler (uygulama içi kutu kopyası olanlar)
  final int trackable;
}

/// [readers] = bu kampanyanın gelen kutusu kopyasını okumuş müşteri uid'leri.
CampaignReach campaignReach(AppCampaign c, {Set<String> readers = const {}}) {
  int delivered;
  if (c.results.isNotEmpty) {
    delivered = c.inbox
        ? c.results.length
        : c.results.values.where(_reachedResults.contains).length;
  } else {
    delivered = c.inbox ? c.recipients : c.sent;
  }
  if (c.delivered > delivered) delivered = c.delivered;

  final trackable = c.inbox ? delivered : (c.delivered > 0 ? c.delivered : 0);
  var opened = readers.length;
  if (c.opened > opened) opened = c.opened;
  if (opened > delivered) opened = delivered;
  return CampaignReach(delivered: delivered, opened: opened, trackable: trackable);
}

class PushStats {
  const PushStats({required this.sent, required this.delivered, required this.opened, required this.trackable});

  /// FCM'in kabul ettiği push sayısı
  final int sent;
  final int delivered;
  final int opened;
  final int trackable;

  /// Açılma oranı; takip edilebilir teslim yoksa null (veri yok — 0% gösterilmez).
  double? get openRate => trackable > 0 ? opened / trackable : null;
}

/// Yalnızca push kanalındaki kampanyalar sayılır (WhatsApp wa.me teslimatı ölçülemez).
PushStats computePushStats(Iterable<AppCampaign> campaigns, Map<String, Set<String>> readersByCampaign) {
  var sent = 0, delivered = 0, opened = 0, trackable = 0;
  for (final c in campaigns) {
    if (c.channel != 'push') continue;
    final r = campaignReach(c, readers: readersByCampaign[c.id] ?? const {});
    sent += c.sent;
    delivered += r.delivered;
    trackable += r.trackable;
    if (r.trackable > 0) opened += r.opened > r.trackable ? r.trackable : r.opened;
  }
  return PushStats(sent: sent, delivered: delivered, opened: opened, trackable: trackable);
}

/// Gelen kutusu kaydı okunmuş mu? (müşteri uygulaması read / readAt / opened alanlarından birini yazar)
bool inboxEntryRead(Object? v) {
  if (v is! Map) return false;
  if (v['read'] == true || v['opened'] == true) return true;
  final ra = v['readAt'] ?? v['openedAt'];
  if (ra is num && ra > 0) return true;
  return false;
}

/// Telefon eşleştirme anahtarı (StagePush müşteri eşleştirmesi): yalnızca rakamların son 10 hanesi.
/// EG: 01xxxxxxxxx ve +20 1xxxxxxxxx aynı anahtarı verir. 10 haneden kısa numaralar güvenli
/// eşleştirilemez → boş döner (boş anahtar asla eşleşme sayılmamalı).
String phoneMatchKey(String s) {
  final d = s.replaceAll(RegExp(r'[^0-9]'), '');
  return d.length < 10 ? '' : d.substring(d.length - 10);
}

// ───────────────────────── Şubeler / randevu doluluğu ─────────────────────────

/// merchants/{mid}/branches içinden merkez (ana) şubenin kimliği: `isCenter`, yoksa `isDefault`,
/// yoksa en eski (createdAt) kayıt — branchViewProvider/_withCenter ile aynı kural. Şube yoksa ''.
String centerBranchIdFrom(Object? branchesRaw) {
  final entries = <MapEntry<String, Map<dynamic, dynamic>>>[];
  if (branchesRaw is Map) {
    branchesRaw.forEach((k, v) {
      if (v is Map) entries.add(MapEntry(k.toString(), v));
    });
  } else if (branchesRaw is List) {
    for (var i = 0; i < branchesRaw.length; i++) {
      final v = branchesRaw[i];
      if (v is Map) entries.add(MapEntry('$i', v));
    }
  }
  if (entries.isEmpty) return '';
  for (final e in entries) {
    if (e.value['isCenter'] == true) return e.key;
  }
  for (final e in entries) {
    if (e.value['isDefault'] == true) return e.key;
  }
  int created(Map m) {
    final v = m['createdAt'];
    return v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
  }

  entries.sort((a, b) => created(a.value).compareTo(created(b.value)));
  return entries.first.key;
}

/// Ana kökteki (merchants/{mid}/bookings) bir randevu, [activeBranchId] şubesinin görünümünde
/// listelenmeli mi? Müşteri uygulaması tüm randevuları ana köke `branchId` ile yazar.
bool mainRootBookingInBranchView(String bookingBranchId, String activeBranchId) =>
    activeBranchId.isNotEmpty && bookingBranchId == activeBranchId;

/// merchants/{mid}/busy kayıtlarında [startMs, endMs) aralığıyla çakışan ve [branch] şubesini
/// etkileyen kayıt sayısı. Kural müşteri uygulamasıyla AYNIDIR (booking_screen._usedAt):
/// kaydın şubesi boşsa, istenen şube boşsa veya şubeler aynıysa sayılır. [excludeId] (erteleme)
/// sayılmaz.
int slotUsage(Object? busyRaw, int startMs, int endMs, String branch, {String excludeId = ''}) {
  if (busyRaw is! Map) return 0;
  int n(Object? x) => x is num ? x.toInt() : (int.tryParse('${x ?? ''}') ?? 0);
  var used = 0;
  busyRaw.forEach((k, v) {
    if (v is! Map || k.toString() == excludeId) return;
    final s = n(v['start']);
    var e = n(v['end']);
    if (s <= 0) return;
    if (e <= s) e = s + 60 * 60000;
    if (!(s < endMs && e > startMs)) return;
    final b = v['branch']?.toString() ?? '';
    if (b.isEmpty || branch.isEmpty || b == branch) used++;
  });
  return used;
}

/// L-07: randevunun kapladığı HER slotun ([startMs, endMs) aralığını [slotMs] parçalara bölerek)
/// en yüksek doluluğu. Müşteri uygulamasının kuralıyla aynı (booking_screen: her slot ayrı
/// kontrol edilir). Tüm aralığın toplam çakışma sayısını kullanmak, birbirini izleyen farklı
/// randevuları aynı slottaymış gibi sayıp gereksiz "dolu" hatası veriyordu.
int peakSlotUsage(Object? busyRaw, int startMs, int endMs, String branch,
    {required int slotMs, String excludeId = ''}) {
  final step = slotMs > 0 ? slotMs : 60 * 60000;
  var peak = 0;
  for (var t = startMs; t < endMs; t += step) {
    final e = t + step < endMs ? t + step : endMs;
    final u = slotUsage(busyRaw, t, e, branch, excludeId: excludeId);
    if (u > peak) peak = u;
  }
  return peak;
}

// ───────────────────────── C-01) Merkez üye indeksi ─────────────────────────
//
// merchants/{mid}/memberIndex/{uid} = true
// Admin paneli ana şube listesini artık TÜM `customers` düğümünü dinleyerek değil, bu indeksteki
// müşterileri tek tek dinleyerek kurar. İndeks; müşteri uygulaması bağlanınca, admin müşteri
// eklerken ve (bir kez) eski veriden göç ile doldurulur. Üyelik kuralı yine isMainBranchMember'dır:
// indeks yalnızca "aday" listesidir (şubeye özel / bağlantısı kesilmiş müşteriler süzülür).

/// İndeks düğümündeki aday müşteri kimlikleri (değeri true / map olanlar).
Set<String> memberIndexIds(Object? raw) {
  final out = <String>{};
  if (raw is Map) {
    raw.forEach((k, v) {
      if (v != null && v != false) out.add(k.toString());
    });
  }
  return out;
}

/// Göç: bir müşteri kaydı bu merkezle herhangi bir bağ taşıyor mu?
/// (connectedMerchants/{mid} — false dahil, merchants/{mid} düğümü veya branchMemberships/{mid})
bool hasMerchantLink(Map<dynamic, dynamic> customer, String mid) {
  final c = customer['connectedMerchants'];
  if (c is Map && c.containsKey(mid)) return true;
  final m = customer['merchants'];
  if (m is Map && m[mid] is Map) return true;
  final b = customer['branchMemberships'];
  if (b is Map && b[mid] is Map) return true;
  return false;
}

/// Göç: `customers` kökünden bu merkezin indeks girdileri.
Map<String, Object?> memberIndexFromCustomers(Object? customersRoot, String mid) {
  final out = <String, Object?>{};
  if (customersRoot is! Map) return out;
  customersRoot.forEach((uid, data) {
    if (data is Map && hasMerchantLink(data, mid)) out[uid.toString()] = true;
  });
  return out;
}

// ───────────────────────── L-01) İş emri toplamı ─────────────────────────

/// İş emri toplamı (price) = işçilik + Σ(parça adet × birim fiyat) — veritabanındaki GÜNCEL
/// kayıttan hesaplanır (istemcideki eski job.partsTotal değerinden değil).
double jobPriceFromMap(Map<dynamic, dynamic> job) {
  double d(Object? v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
  var total = d(job['laborCost']);
  final parts = job['parts'];
  final list = parts is Map ? parts.values : (parts is List ? parts : const <Object?>[]);
  for (final p in list) {
    if (p is Map) total += d(p['qty']) * d(p['unitPrice']);
  }
  return total < 0 ? 0 : total;
}

// ───────────────────────── M-06 / M-07) Fatura → müşteri harcaması ─────────────────────────

/// Bir faturanın müşterinin totalSpend değerine katması gereken tutar: iptalde 0, aksi halde
/// gerçekten ödenmiş tutar (fatura toplamını aşamaz). 2 ondalığa yuvarlanır.
double invoiceSpendTarget({required bool isVoid, required double amountPaid, required double total}) {
  if (isVoid || amountPaid.isNaN || amountPaid <= 0) return 0;
  final paid = (total > 0 && amountPaid > total) ? total : amountPaid;
  return (paid * 100).roundToDouble() / 100;
}

/// Faturanın daha önce totalSpend'e yazılmış tutarı.
///  - loyalty/spend varsa: o değer
///  - yeni (spendTracked) fatura: 0
///  - eski fatura (alan yok): eski akış her ödemede totalSpend'i zaten artırıyordu → güncel hedef
///    taban kabul edilir (çift sayım olmaz).
double invoiceSpendCredited({
  required double stored,
  required bool spendTracked,
  required double legacyBaseline,
}) {
  if (stored >= 0) return stored;
  return spendTracked ? 0 : legacyBaseline;
}

/// Sayfa açılışındaki uzlaştırma: faturanın puanı / harcaması güncel ödeme durumuyla uyumsuz mu?
bool invoiceLoyaltyOutOfSync(AppInvoice inv, AppLoyaltyConfig cfg) {
  if (inv.status == 'draft') return false;
  final cust = inv.customerId.trim();
  if (cust.isEmpty && inv.loyaltyPoints == 0) return false;
  if (inv.loyaltyCustomerId.isNotEmpty && cust.isNotEmpty && inv.loyaltyCustomerId != cust) return true;
  final rate = inv.loyaltyEarnRate > 0 ? inv.loyaltyEarnRate : cfg.earnRate;
  final pts = loyaltyInvoiceTarget(
    isVoid: inv.status == 'void',
    amountPaid: inv.amountPaid,
    total: inv.total,
    enabled: cfg.enabled,
    earnRate: rate,
    awarded: inv.loyaltyPoints,
  );
  if (pts != inv.loyaltyPoints) return true;
  if (inv.loyaltySpend < 0 && !inv.spendTracked) return false; // eski fatura: taban kabul
  final target = invoiceSpendTarget(isVoid: inv.status == 'void', amountPaid: inv.amountPaid, total: inv.total);
  final credited = inv.loyaltySpend < 0 ? 0.0 : inv.loyaltySpend;
  return (target - credited).abs() > 0.004;
}

// ───────────────────────── Tahsilat (M-01) ─────────────────────────
//
// Panel (Dashboard) ve Raporlar aynı "tahsil edilen" tanımını kullanır:
//   • Tahsilat, ödemenin yapıldığı tarihe yazılır (payments[].at).
//   • Ödeme kaydı olmayan eski 'paid' faturalar: tutarın tamamı paidAt (yoksa düzenlenme) tarihine.
//   • İptal (void) ve taslak (draft) faturalar tahsilat sayılmaz.
//   • Açık bakiye = toplam − ödenen (kısmi ödemeler düşülür).

class InvoiceCollection {
  const InvoiceCollection(this.invoice, this.atMs, this.amount);
  final AppInvoice invoice;
  final int atMs;
  final double amount;
  DateTime get at => DateTime.fromMillisecondsSinceEpoch(atMs);
}

bool invoiceCountsForRevenue(AppInvoice inv) {
  final s = inv.status.trim().toLowerCase();
  return s != 'void' && s != 'draft' && s != 'cancelled' && s != 'canceled' && s != 'refunded';
}

/// Faturanın tahsilat olayları (tarih + tutar).
List<InvoiceCollection> invoiceCollections(AppInvoice inv) {
  if (!invoiceCountsForRevenue(inv)) return const [];
  final fallbackMs = inv.paidAt > 0
      ? normEpochMs(inv.paidAt)
      : (inv.createdAt > 0 ? normEpochMs(inv.createdAt) : inv.issuedAt.millisecondsSinceEpoch);
  if (inv.payments.isEmpty) {
    final s = inv.status.trim().toLowerCase();
    final paid = s == 'paid' || s == 'completed' || s == 'settled';
    return (paid && inv.total > 0) ? [InvoiceCollection(inv, fallbackMs, inv.total)] : const [];
  }
  return [
    for (final p in inv.payments)
      if (p.amount != 0) InvoiceCollection(inv, p.at > 0 ? normEpochMs(p.at) : fallbackMs, p.amount),
  ];
}

/// Tüm faturaların tahsilat olayları.
List<InvoiceCollection> collectionsOf(Iterable<AppInvoice> invoices) =>
    [for (final i in invoices) ...invoiceCollections(i)];

/// [fromMs, toMs) aralığında tahsil edilen toplam.
double collectedBetween(Iterable<InvoiceCollection> events, int fromMs, int toMs) =>
    events.where((e) => e.atMs >= fromMs && e.atMs < toMs).fold<double>(0, (s, e) => s + e.amount);

/// Faturanın açık bakiyesi (iptal/taslak → 0).
double invoiceOutstanding(AppInvoice inv) => invoiceCountsForRevenue(inv) ? inv.balance : 0;

// ───────────────────────── L-08) Kademe yeniden hesabı ─────────────────────────

/// Üyenin KAYITLI kademesi harcamasına göre olması gerekenden farklı mı?
bool tierNeedsRecalc(AppLoyaltyMember m, AppLoyaltyConfig cfg) =>
    cfg.tierFor(m.totalSpend) != m.storedTier;
