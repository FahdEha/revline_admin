// lib/features/invoices/invoices_page.dart

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/file_download.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/admin_calcs.dart' show invoiceLoyaltyOutOfSync;
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import 'job_invoice_flow.dart';
import '../../core/i18n/i18n.dart';

// ───────────────────────── Config ─────────────────────────
const _accentChoices = [0xFF1F2937, 0xFFB8923A, 0xFF0E7490, 0xFF15803D, 0xFF9F1239, 0xFF6D28D9, 0xFFC2410C, 0xFF1D4ED8];
const _monthShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _paperW = 794.0;
const _paperMinH = 1123.0;

// ───────────────────────── Tokens ─────────────────────────
const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 320);
const _surface = Color(0xFF130A0F);
const _ink = Color(0xFF0A0C10);

// Outer-page design tokens (invoices list)
const _kBgAsset = 'assets/images/admin_bg_revline.png';
const _red = Color(0xFFE0123F);
const _redHi = Color(0xFFFF2E5F);
const _wine = Color(0xFF0A0508);
const _fillRedTop = Color(0xD0731030);
const _fillRedBot = Color(0xE03A0A1B);
const _mint = Color(0xFF7FD6B2);
const _up = Color(0xFF34D17A);
const _down = Color(0xFFFF3B62);
const _gold = Color(0xFFF2C46C);
TextStyle _pj(double s, {Color? c, FontWeight w = FontWeight.w500, double? ls, double? h}) =>
    GoogleFonts.plusJakartaSans(fontSize: s, color: c ?? Colors.white, fontWeight: w, letterSpacing: ls, height: h);

TextStyle _outfit(double s, {Color? c, FontWeight w = FontWeight.w600, double? ls}) =>
    GoogleFonts.outfit(fontSize: s, color: c ?? AppColors.textPrimary, fontWeight: w, letterSpacing: ls);
TextStyle _inter(double s, {Color? c, FontWeight w = FontWeight.w400, double? ls, double? h}) =>
    GoogleFonts.inter(fontSize: s, color: c ?? AppColors.textSecondary, fontWeight: w, letterSpacing: ls, height: h);
TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? AppColors.textPrimary, fontWeight: w);

// ───────────────────────── Helpers ─────────────────────────
int _now() => DateTime.now().millisecondsSinceEpoch;
DateTime _dt(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);
DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
String _two(int n) => n.toString().padLeft(2, '0');
String _hm(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';
double _r2(double v) => (v * 100).roundToDouble() / 100;
double _parseD(String s) => double.tryParse(s.trim().replaceAll(',', '.')) ?? 0;
int _codeNum(String c) => int.tryParse(RegExp(r'(\d+)\s*$').firstMatch(c)?.group(1) ?? '') ?? 0;
bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

String _num(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  var s = v.toStringAsFixed(2);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  s = s.replaceFirst(RegExp(r'\.$'), '');
  return s;
}

String _hex(Color c) => '#${[c.r, c.g, c.b].map((v) => (v * 255).round().toRadixString(16).padLeft(2, '0')).join()}';

Color _parseHex(String s, Color fb) {
  var h = s.replaceAll('#', '').trim();
  if (h.length == 6) h = 'FF$h';
  final v = int.tryParse(h, radix: 16);
  return v == null ? fb : Color(v);
}

String _waNumber(String phone) {
  var d = phone.replaceAll(RegExp(r'[^0-9]'), '');
  if (d.startsWith('00')) {
    d = d.substring(2);
  } else if (d.startsWith('0')) {
    d = '20${d.substring(1)}';
  }
  return d;
}

class _Info {
  _Info(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

_Info _stInfo(String s) {
  switch (s) {
    case 'draft':
      return _Info('Draft', AppColors.textTertiary, LucideIcons.edit2);
    case 'pending':
      return _Info('Unpaid', AppColors.amber, LucideIcons.clock);
    case 'partial':
      return _Info('Partially paid', AppColors.cyan, LucideIcons.wallet);
    case 'paid':
      return _Info('Paid', AppColors.jade, LucideIcons.checkCircle2);
    case 'overdue':
      return _Info('Overdue', AppColors.crimson, LucideIcons.alertTriangle);
    default:
      return _Info('Void', AppColors.textDisabled, LucideIcons.xCircle);
  }
}

const _methods = ['cash', 'instapay', 'bank', 'card', 'cheque', 'wallet'];

String _mLabel(String m) {
  switch (m) {
    case 'cash':
      return 'Cash';
    case 'instapay':
      return 'InstaPay';
    case 'bank':
      return 'Bank transfer';
    case 'card':
      return 'Card';
    case 'cheque':
      return 'Cheque';
    case 'wallet':
      return 'Mobile wallet';
    default:
      return m.isEmpty ? '—' : m;
  }
}

IconData _mIcon(String m) {
  switch (m) {
    case 'cash':
      return LucideIcons.wallet;
    case 'instapay':
      return LucideIcons.zap;
    case 'bank':
      return LucideIcons.building2;
    case 'card':
      return LucideIcons.creditCard;
    case 'cheque':
      return LucideIcons.fileText;
    default:
      return LucideIcons.phone;
  }
}

Map<String, String> _sellerDefaults(AppInvoiceSettings s, AppMerchant? m) => <String, String>{
  'name': s.name.isNotEmpty ? s.name : (m?.name ?? ''),
  'tagline': s.tagline,
  'address': s.address,
  'phone': s.phone,
  'email': s.email,
  'website': s.website,
  'taxId': s.taxId,
  'regNo': s.commercialReg,
};

Map<String, String> _sellerOf(AppInvoice inv, AppInvoiceSettings s, AppMerchant? m) {
  final d = _sellerDefaults(s, m);
  if (inv.seller.isEmpty) return d;
  return <String, String>{...d, ...inv.seller};
}

Color _accentOf(String invoiceHex, AppInvoiceSettings s) {
  const fb = Color(0xFF1F2937);
  if (invoiceHex.isNotEmpty) return _parseHex(invoiceHex, fb);
  if (s.accent.isNotEmpty) return _parseHex(s.accent, fb);
  return fb;
}

List<MapEntry<DateTime, double>> _collections(List<AppInvoice> list) {
  final out = <MapEntry<DateTime, double>>[];
  for (final i in list) {
    if (i.status == 'void' || i.status == 'draft') continue;
    if (i.payments.isNotEmpty) {
      for (final p in i.payments) {
        out.add(MapEntry(_dt(p.at > 0 ? p.at : i.createdAt), p.amount));
      }
    } else if (i.status == 'paid') {
      out.add(MapEntry(i.paidAt > 0 ? _dt(i.paidAt) : i.issuedAt, i.total));
    }
  }
  return out;
}

Future<void> _copy(BuildContext ctx, String label, String value) async {
  if (value.trim().isEmpty) return;
  await Clipboard.setData(ClipboardData(text: value));
  if (!ctx.mounted) return;
  Toast.show(ctx, title: '$label copied', message: value);
}

// ───────────────────────── Backend yardımcıları ─────────────────────────
Future<int> _deductStock(WidgetRef ref, AppInvoice inv) async {
  final products = ref.read(inventoryProvider).asData?.value ?? const <AppProduct>[];
  // Idempotent + atomik: stockDeducted bayrağı transaction ile alınır, düşümler tek update'te yazılır
  return ref.read(inventoryActionsProvider).deductForInvoice(inv, products);
}

Future<void> _returnStock(WidgetRef ref, AppInvoice inv) async {
  final products = ref.read(inventoryProvider).asData?.value ?? const <AppProduct>[];
  await ref.read(inventoryActionsProvider).returnForInvoice(inv, products);
}

/// Ödenen tutara göre sadakat puanını uzlaştırır (otomatik kazanım / kısmi ödeme / iade / iptal).
/// İdempotenttir: aynı fatura için tekrar çağrılması çift puan üretmez (bkz. LoyaltyActions.syncInvoicePoints).
/// Müşteri bakiyesine uygulanan net puan değişimini döner; hata faturalama akışını bozmaz (null).
/// Bağımlılıklar işlem BAŞINDA (ilk await'ten önce) alınır: çekmece/diyalog kapansa bile
/// (widget dispose) puan senkronu yine tamamlanır.
class _LoyaltySync {
  _LoyaltySync(WidgetRef ref)
      : _actions = ref.read(loyaltyActionsProvider),
        _cfg = ref.read(loyaltyConfigProvider).asData?.value,
        _cfgFuture = ref.read(loyaltyConfigProvider.future),
        _center = ref.read(merchantLoyaltyConfigProvider).asData?.value,
        _centerFuture = ref.read(merchantLoyaltyConfigProvider.future);

  final LoyaltyActions _actions;
  final AppLoyaltyConfig? _cfg;
  final Future<AppLoyaltyConfig> _cfgFuture;
  // M-08: müşteri uygulaması MERKEZ yapılandırmasını gösterir; uygulamaya bağlı (ve ana şube)
  // müşterilere puan merkez yapılandırmasıyla verilir.
  final AppLoyaltyConfig? _center;
  final Future<AppLoyaltyConfig> _centerFuture;

  /// M-06: eski faturada harcama tabanını değişiklikten ÖNCE kaydeder (bkz. ensureSpendBaseline).
  Future<void> baseline(String invoiceId) => _actions.ensureSpendBaseline(invoiceId);

  Future<int?> run(String invoiceId) async {
    if (invoiceId.isEmpty) return 0;
    try {
      final cfg = _cfg ?? await _cfgFuture;
      AppLoyaltyConfig? center;
      try {
        center = _center ?? await _centerFuture;
      } catch (_) {}
      return await _actions.syncInvoicePoints(invoiceId, cfg, centerCfg: center);
    } catch (_) {
      return null;
    }
  }
}

String _pointsNote(int? net) {
  if (net == null) return ' Loyalty points could not be updated — they will sync on the next change.';
  if (net > 0) return ' +$net loyalty pts.';
  if (net < 0) return ' $net loyalty pts.';
  return '';
}

Future<void> _issueInvoice(BuildContext ctx, WidgetRef ref, AppInvoice inv) async {
  try {
    await ref.read(invoiceActionsProvider).issue(inv);
    var msg = '${inv.number} is now waiting for payment.';
    if (inv.deductStock && !inv.stockDeducted && inv.jobOrderId.isEmpty) {
      final n = await _deductStock(ref, inv);
      if (n > 0) msg += ' $n inventory item${n == 1 ? '' : 's'} deducted.';
    }
    if (ctx.mounted) Toast.show(ctx, title: 'Invoice issued', message: msg);
  } catch (e) {
    if (ctx.mounted) Toast.show(ctx, title: 'Could not issue', message: '$e', tone: StatusTone.warning);
  }
}

// ───────────────────────── Yazdırma / indirme / paylaşma ─────────────────────────
String _invoiceHtml(AppInvoice inv, Map<String, String> seller, Color accent, {String logoUrl = ''}) {
  const esc0 = HtmlEscape();
  String e(String s) => esc0.convert(s);
  String br(String s) => e(s).replaceAll('\n', '<br>');
  final a = _hex(accent);
  final st = inv.state;
  final sName = seller['name'] ?? '';

  final stamp = st == 'paid'
      ? '<div class="stamp paid">PAID</div>'
      : (st == 'void' ? '<div class="stamp void">VOID</div>' : (st == 'draft' ? '<div class="stamp draft">DRAFT</div>' : ''));

  final initials = sName.trim().isEmpty
      ? '?'
      : sName.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
  final logo = (inv.showLogo)
      ? (logoUrl.isNotEmpty
      ? '<img class="logo" src="${e(logoUrl)}" alt="">'
      : '<div class="logo mono">${e(initials)}</div>')
      : '';

  final rows = StringBuffer();
  if (inv.lines.isEmpty) {
    rows.write('<tr><td class="n">1</td><td><b>Services</b></td><td class="r">1</td><td class="r">${e(Fmt.egp(inv.total))}</td><td class="r">${e(Fmt.egp(inv.total))}</td></tr>');
  } else {
    for (var i = 0; i < inv.lines.length; i++) {
      final l = inv.lines[i];
      rows.write('<tr><td class="n">${i + 1}</td><td><b>${e(l.title)}</b>${l.description.isEmpty ? '' : '<div class="sub">${br(l.description)}</div>'}</td>'
          '<td class="r">${e(_num(l.qty))}${l.unit.isEmpty ? '' : ' ${e(l.unit)}'}</td><td class="r">${e(Fmt.egp(l.unitPrice))}</td><td class="r">${e(Fmt.egp(l.amount))}</td></tr>');
    }
  }

  String tot(String k, String v, {String cls = ''}) => '<tr class="$cls"><td>${e(k)}</td><td class="r">$v</td></tr>';
  final totals = StringBuffer()..write(tot('Subtotal', e(Fmt.egp(inv.subtotal))));
  if (inv.discountAmount > 0) {
    final label = inv.discountType == 'percent' ? 'Discount (${_num(inv.discountValue)}%)' : 'Discount';
    totals.write(tot(label, '- ${e(Fmt.egp(inv.discountAmount))}'));
  }
  if (inv.taxRate > 0) totals.write(tot('VAT (${_num(inv.taxRate)}%)', e(Fmt.egp(inv.tax))));
  totals.write(tot('Total', e(Fmt.egp(inv.total)), cls: 'grand'));
  if (inv.amountPaid > 0) totals.write(tot('Paid', '- ${e(Fmt.egp(inv.amountPaid))}'));
  if (inv.amountPaid > 0 || st == 'pending' || st == 'overdue') {
    totals.write(tot('Balance due', e(Fmt.egp(inv.balance)), cls: 'bal'));
  }

  String contact(String label, String? v) => (v == null || v.trim().isEmpty) ? '' : '<div class="c"><span>${e(label)}</span> ${e(v)}</div>';
  final billTo = StringBuffer()
    ..write('<div class="nm">${e(inv.customerName.isEmpty ? 'Customer' : inv.customerName)}</div>')
    ..write(contact('Phone', inv.customerPhone))
    ..write(contact('Email', inv.customerEmail))
    ..write(inv.customerAddress.trim().isEmpty ? '' : '<div class="c">${br(inv.customerAddress)}</div>')
    ..write(contact('Tax ID', inv.customerTaxId));

  final veh = StringBuffer()
    ..write('<div class="nm">${e(inv.vehicleLabel.isEmpty ? '—' : inv.vehicleLabel)}</div>')
    ..write(contact('Plate', inv.plate))
    ..write(inv.mileage > 0 ? contact('Odometer', '${inv.mileage} km') : '')
    ..write(contact('Job order', inv.jobOrderCode))
    ..write(contact('Branch', inv.branch));

  final due = inv.dueAt > 0 ? Fmt.date(_dt(inv.dueAt)) : '—';
  final bottomLeft = StringBuffer();
  if (inv.paymentInstructions.trim().isNotEmpty) {
    bottomLeft.write('<div class="lbl">PAYMENT DETAILS</div><div class="txt">${br(inv.paymentInstructions)}</div>');
  }
  if (inv.notes.trim().isNotEmpty) {
    bottomLeft.write('<div class="lbl" style="margin-top:14px">NOTES</div><div class="txt">${br(inv.notes)}</div>');
  }
  final terms = inv.terms.trim().isEmpty ? '' : '<div class="lbl">TERMS &amp; CONDITIONS</div><div class="txt">${br(inv.terms)}</div>';

  final sig = inv.showSignatures
      ? '<div class="sigs"><div><div class="line"></div>Authorized signature</div><div><div class="line"></div>Customer signature</div></div>'
      : '';

  return '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><title>${e(inv.number)}${sName.isEmpty ? '' : ' · ${e(sName)}'}</title>
<meta name="viewport" content="width=device-width,initial-scale=1">
<link href="https://fonts.googleapis.com/css2?family=Inter:wght@400;500;600;700&family=Outfit:wght@600;700&family=JetBrains+Mono:wght@500&display=swap" rel="stylesheet">
<style>
*{box-sizing:border-box}html,body{margin:0;padding:0}
body{background:#e9ecf1;font-family:Inter,Arial,sans-serif;color:#14171f;-webkit-print-color-adjust:exact;print-color-adjust:exact}
.page{position:relative;width:210mm;min-height:297mm;margin:20px auto;background:#fff;padding:16mm 15mm 12mm;display:flex;flex-direction:column;box-shadow:0 20px 60px rgba(20,23,31,.14)}
.top{display:flex;justify-content:space-between;gap:24px}
.brand{display:flex;gap:14px;align-items:flex-start;max-width:62%}
.logo{width:56px;height:56px;border-radius:12px;object-fit:contain;flex:none}
.logo.mono{background:$a;color:#fff;display:flex;align-items:center;justify-content:center;font:700 20px Outfit,sans-serif}
.sn{font:700 22px Outfit,sans-serif;letter-spacing:-.3px}
.tag{font-size:11px;color:#6b7280;margin-top:2px}
.sc{font-size:11px;color:#6b7280;line-height:1.55;margin-top:6px}
.right{text-align:right;min-width:220px}
.ttl{font:700 30px Outfit,sans-serif;letter-spacing:2px;color:$a}
.num{font:500 13px 'JetBrains Mono',monospace;margin-top:4px}
.dates{margin-top:12px;font-size:12px;color:#6b7280}.dates b{color:#14171f;font-weight:600;margin-left:8px}
.rule{height:3px;background:$a;border-radius:2px;margin:18px 0 18px}
.parties{display:flex;gap:14px}.box{flex:1;background:#f8f9fb;border:1px solid #e5e7eb;border-radius:8px;padding:14px}
.lbl{font-size:9.5px;letter-spacing:1.4px;font-weight:700;color:$a;margin-bottom:8px}
.nm{font-weight:700;font-size:14px;margin-bottom:4px}.c{font-size:11.5px;color:#4b5563;line-height:1.55}.c span{color:#9ca3af}
table.items{width:100%;border-collapse:collapse;margin-top:20px}
table.items th{background:$a;color:#fff;font-size:10px;letter-spacing:1px;text-align:left;padding:9px 10px;font-weight:600}
table.items th.r,table.items td.r{text-align:right}
table.items td{padding:11px 10px;border-bottom:1px solid #eceef3;font-size:12.5px;vertical-align:top}
table.items td.n{width:28px;color:#9ca3af}.sub{font-size:11px;color:#6b7280;margin-top:3px;line-height:1.45}
.sum{display:flex;justify-content:flex-end;margin-top:16px}
table.tot{width:300px;border-collapse:collapse}table.tot td{padding:6px 10px;font-size:12.5px;color:#4b5563}
table.tot td.r{text-align:right;color:#14171f;font-weight:600}
table.tot tr.grand td{background:$a;color:#fff;font-size:14px;font-weight:700;border-radius:6px}
table.tot tr.bal td{font-weight:700;font-size:13.5px;color:#14171f;border-top:1px solid #e5e7eb}
.cols{display:flex;gap:28px;margin-top:22px}.cols>div{flex:1}.txt{font-size:11.5px;color:#4b5563;line-height:1.6}
.sigs{display:flex;gap:40px;margin-top:46px;font-size:10.5px;color:#9ca3af}.sigs>div{flex:1}.sigs .line{border-top:1px solid #cbd0d8;margin-bottom:6px}
.grow{flex:1}
.foot{text-align:center;font-size:11px;color:#6b7280;padding-top:14px;margin-top:18px;border-top:3px solid $a}
.stamp{position:absolute;right:60px;top:210px;transform:rotate(-14deg);border:4px solid;border-radius:10px;padding:6px 22px;font:700 34px Outfit,sans-serif;letter-spacing:4px;opacity:.16}
.stamp.paid{color:#15803d;border-color:#15803d}.stamp.void{color:#b91c1c;border-color:#b91c1c}.stamp.draft{color:#6b7280;border-color:#6b7280}
@page{size:A4;margin:0}
@media print{body{background:#fff}.page{margin:0;box-shadow:none;width:210mm;min-height:297mm}}
</style></head><body><div class="page">
$stamp
<div class="top">
<div class="brand">$logo<div><div class="sn">${e(sName)}</div>
${(seller['tagline'] ?? '').isEmpty ? '' : '<div class="tag">${e(seller['tagline']!)}</div>'}
<div class="sc">${(seller['address'] ?? '').isEmpty ? '' : '${br(seller['address']!)}<br>'}${(seller['phone'] ?? '').isEmpty ? '' : '${e(seller['phone']!)}<br>'}${(seller['email'] ?? '').isEmpty ? '' : '${e(seller['email']!)}<br>'}${(seller['website'] ?? '').isEmpty ? '' : '${e(seller['website']!)}<br>'}${(seller['taxId'] ?? '').isEmpty ? '' : 'Tax ID: ${e(seller['taxId']!)}'}${(seller['regNo'] ?? '').isEmpty ? '' : ' &nbsp;·&nbsp; C.R.: ${e(seller['regNo']!)}'}</div></div></div>
<div class="right"><div class="ttl">${e(inv.title)}</div><div class="num">${e(inv.number)}</div>
<div class="dates">Issue date<b>${e(Fmt.date(inv.issuedAt))}</b><br>Due date<b>${e(due)}</b></div></div>
</div>
<div class="rule"></div>
<div class="parties"><div class="box"><div class="lbl">BILL TO</div>$billTo</div>
${inv.showVehicle ? '<div class="box"><div class="lbl">VEHICLE &amp; SERVICE</div>$veh</div>' : ''}</div>
<table class="items"><thead><tr><th>#</th><th>DESCRIPTION</th><th class="r">QTY</th><th class="r">UNIT PRICE</th><th class="r">AMOUNT</th></tr></thead><tbody>$rows</tbody></table>
<div class="sum"><table class="tot">$totals</table></div>
<div class="cols"><div>$bottomLeft</div><div>$terms</div></div>
<div class="grow"></div>
$sig
<div class="foot">${e(inv.footer)}</div>
</div></body></html>''';
}

void _printInvoice(BuildContext ctx, AppInvoice inv, AppInvoiceSettings st, AppMerchant? m) {
  try {
    printHtmlDocument(_invoiceHtml(inv, _sellerOf(inv, st, m), _accentOf(inv.accent, st), logoUrl: m?.logoUrl ?? ''));
  } catch (e) {
    Toast.show(ctx, title: 'Could not open print view', message: '$e', tone: StatusTone.warning);
  }
}

void _downloadInvoice(BuildContext ctx, AppInvoice inv, AppInvoiceSettings st, AppMerchant? m) {
  try {
    downloadTextFile(
      fileName: '${inv.number}.html',
      content: _invoiceHtml(inv, _sellerOf(inv, st, m), _accentOf(inv.accent, st), logoUrl: m?.logoUrl ?? ''),
      mimeType: 'text/html;charset=utf-8',
    );
    Toast.show(ctx, title: 'Invoice downloaded', message: '${inv.number}.html · open it and use Print → Save as PDF.');
  } catch (e) {
    Toast.show(ctx, title: 'Download failed', message: '$e', tone: StatusTone.warning);
  }
}

void _whatsApp(BuildContext ctx, AppInvoice inv, Map<String, String> seller) {
  final phone = _waNumber(inv.customerPhone);
  if (phone.isEmpty) {
    Toast.show(ctx, title: 'No phone number', message: 'Add the customer phone to send on WhatsApp.', tone: StatusTone.warning);
    return;
  }
  final due = inv.dueAt > 0 ? Fmt.date(_dt(inv.dueAt)) : '—';
  final msg = 'Hello ${inv.customerName.isEmpty ? '' : inv.customerName},\n'
      'your invoice ${inv.number} from ${seller['name'] ?? ''} is ready.\n'
      'Total: ${Fmt.egp(inv.total)}  ·  Balance due: ${Fmt.egp(inv.balance)}  ·  Due: $due\n'
      '${(seller['phone'] ?? '').isEmpty ? '' : 'Questions? Call ${seller['phone']}.\n'}Thank you!';
  try {
    openExternalUrl('https://wa.me/$phone?text=${Uri.encodeComponent(msg)}');
  } catch (e) {
    Toast.show(ctx, title: 'Could not open WhatsApp', message: '$e', tone: StatusTone.warning);
  }
}

void _exportCsv(BuildContext ctx, List<AppInvoice> list) {
  if (list.isEmpty) {
    Toast.show(ctx, title: 'Nothing to export', message: 'There are no invoices yet.', tone: StatusTone.warning);
    return;
  }
  String cell(Object? v) {
    var s = v?.toString() ?? '';
    if (s.startsWith('=') || s.startsWith('@')) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  final rows = <List<Object?>>[
    ['Number', 'Status', 'Customer', 'Phone', 'Vehicle', 'Plate', 'Issued', 'Due', 'Subtotal', 'Discount', 'VAT', 'Total', 'Paid', 'Balance', 'Job order'],
    for (final i in list)
      [
        i.number,
        _stInfo(i.state).label,
        i.customerName,
        i.customerPhone,
        i.vehicleLabel,
        i.plate,
        Fmt.date(i.issuedAt),
        i.dueAt > 0 ? Fmt.date(_dt(i.dueAt)) : '',
        i.subtotal.toStringAsFixed(2),
        i.discountAmount.toStringAsFixed(2),
        i.tax.toStringAsFixed(2),
        i.total.toStringAsFixed(2),
        i.amountPaid.toStringAsFixed(2),
        i.balance.toStringAsFixed(2),
        i.jobOrderCode,
      ],
  ];
  final csv = rows.map((r) => r.map(cell).join(',')).join('\r\n');
  final n = DateTime.now();
  try {
    downloadTextFile(fileName: 'invoices_${n.year}${_two(n.month)}${_two(n.day)}.csv', content: csv);
    Toast.show(ctx, title: 'Export ready', message: '${list.length} invoices exported.');
  } catch (e) {
    Toast.show(ctx, title: 'Export failed', message: '$e', tone: StatusTone.warning);
  }
}

// ───────────────────────── Overlays ─────────────────────────
Future<T?> _showSheet<T>(BuildContext context, Widget Function(BuildContext) builder, {bool dismissible = true}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.6),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: _ease, reverseCurve: Curves.easeInCubic);
      final pop = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8 * fade.value, sigmaY: 8 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.05), end: Offset.zero).animate(move),
              child: ScaleTransition(scale: Tween<double>(begin: 0.95, end: 1).animate(pop), child: child),
            ),
          ),
        ],
      );
    },
  );
}

Future<T?> _showDrawer<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.5),
    transitionDuration: const Duration(milliseconds: 440),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 6 * fade.value, sigmaY: 6 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          SlideTransition(
            position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(move),
            child: FadeTransition(opacity: fade, child: child),
          ),
        ],
      );
    },
  );
}

/// İş emri sayfasından da çağrılabilir: showInvoiceStudio(context, jobOrderId: job.id)
Future<void> showInvoiceStudio(BuildContext context, {String? jobOrderId}) =>
    _showStudio(context, jobId: jobOrderId);

Future<void> _showStudio(BuildContext context, {AppInvoice? edit, AppInvoice? duplicate, String? jobId}) =>
    _showSheet<void>(context, (_) => _InvoiceStudio(host: context, edit: edit, duplicate: duplicate, jobId: jobId), dismissible: false);

void _showDetail(BuildContext context, String id) => _showDrawer<void>(context, (_) => _InvoiceDrawer(id: id, host: context));
void _showSettings(BuildContext context) => _showSheet<void>(context, (_) => const _SettingsDialog());
void _showVoid(BuildContext context, AppInvoice inv) => _showSheet<void>(context, (_) => _VoidDialog(invoice: inv));

// ───────────────────────── Page ─────────────────────────
class InvoicesPage extends ConsumerStatefulWidget {
  const InvoicesPage({super.key});

  @override
  ConsumerState<InvoicesPage> createState() => _InvoicesPageState();
}

class _InvoicesPageState extends ConsumerState<InvoicesPage> {
  String _query = '';
  String _status = 'all';
  String _period = 'all';
  String _sort = 'new';
  bool _handlingIntent = false;
  final TextEditingController _searchCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    invoiceIntent.addListener(_onIntent);
  }

  @override
  void dispose() {
    invoiceIntent.removeListener(_onIntent);
    _searchCtl.dispose();
    super.dispose();
  }

  void _onIntent() {
    if (mounted) setState(() {});
  }

  /// Job Orders'tan gelen yönlendirme: fatura detayını ya da iş emrinden dolu Studio'yu açar.
  void _consumeIntent(List<AppInvoice> all) {
    if (invoiceIntent.value == null || _handlingIntent) return;
    _handlingIntent = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handlingIntent = false;
      final it = invoiceIntent.value;
      invoiceIntent.value = null;
      if (!mounted || it == null) return;
      final invId = it.invoiceId;
      if (invId != null && invId.isNotEmpty) {
        _showDetail(context, invId);
        return;
      }
      final job = it.jobId;
      if (job == null || job.isEmpty) return;
      final existing = invoiceForJob(all, job);
      if (existing != null) {
        _showDetail(context, existing.id);
      } else {
        _showStudio(context, jobId: job);
      }
    });
  }

  // M-07 / F-03: sayfa açılışında (oturum + veri kökü başına bir kez) yarım kalmış puan / harcama
  // senkronlarını tamamla.
  static final Set<String> _reconciled = {};
  void _reconcileOnce(List<AppInvoice> all) {
    final root = ref.read(dataRootProvider);
    if (root.split('/').length < 2 || !_reconciled.add(root)) return;
    final loyalty = _LoyaltySync(ref);
    final cfgF = ref.read(merchantLoyaltyConfigProvider.future);
    Future<void>(() async {
      try {
        final cfg = await cfgF;
        for (final inv in all) {
          if (invoiceLoyaltyOutOfSync(inv, cfg)) await loyalty.run(inv.id);
        }
      } catch (_) {
        _reconciled.remove(root);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(invoicesProvider);
    final all = async.asData?.value;
    if (all != null) _consumeIntent(all);
    if (all != null) _reconcileOnce(all);
    final settings = ref.watch(invoiceSettingsProvider).asData?.value ?? const AppInvoiceSettings();
    final merchant = ref.watch(merchantProvider).asData?.value;
    final list = all ?? const <AppInvoice>[];

    return Stack(
      fit: StackFit.passthrough,
      children: [
        const Positioned.fill(child: _PageBackdrop()),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              _Hero(
                onSettings: () => _showSettings(context),
                onExport: () => _exportCsv(context, list),
                onNew: () => _showStudio(context),
              ),
              const SizedBox(height: 26),
              if (all == null)
                (async.hasError ? _ErrorBox(message: '${async.error}') : const _Skeleton())
              else
                ..._content(context, all, settings, merchant),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _content(BuildContext context, List<AppInvoice> all, AppInvoiceSettings settings, AppMerchant? merchant) {
    final q = _query.trim().toLowerCase();
    final now = DateTime.now();

    bool inPeriod(AppInvoice i) {
      switch (_period) {
        case 'month':
          return i.issuedAt.year == now.year && i.issuedAt.month == now.month;
        case '30d':
          return now.difference(i.issuedAt).inDays <= 30;
        case 'year':
          return i.issuedAt.year == now.year;
        default:
          return true;
      }
    }

    final base = all.where((i) {
      if (!inPeriod(i)) return false;
      if (q.isEmpty) return true;
      return i.number.toLowerCase().contains(q) ||
          i.customerName.toLowerCase().contains(q) ||
          i.plate.toLowerCase().contains(q) ||
          i.vehicleLabel.toLowerCase().contains(q) ||
          i.jobOrderCode.toLowerCase().contains(q) ||
          i.customerPhone.contains(q);
    }).toList();

    int count(String s) => s == 'all' ? base.length : base.where((i) => i.state == s).length;

    final filtered = base.where((i) => _status == 'all' || i.state == _status).toList()
      ..sort((a, b) {
        switch (_sort) {
          case 'amount':
            return b.total.compareTo(a.total);
          case 'due':
            final ad = a.dueAt == 0 ? 1 << 50 : a.dueAt;
            final bd = b.dueAt == 0 ? 1 << 50 : b.dueAt;
            return ad.compareTo(bd);
          case 'name':
            return a.customerName.toLowerCase().compareTo(b.customerName.toLowerCase());
          default:
            final c = b.issuedAt.compareTo(a.issuedAt);
            return c != 0 ? c : b.createdAt.compareTo(a.createdAt);
        }
      });

    const statuses = ['all', 'draft', 'pending', 'partial', 'paid', 'overdue', 'void'];

    return [
      _Overview(list: all),
      const SizedBox(height: 22),
      // ── status row: search + status tabs
      LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 900;
        final search = _SearchBox(controller: _searchCtl, onChanged: (v) => setState(() => _query = v));
        final status = _GlassTabs(
          items: statuses,
          labels: const {'all': 'All', 'draft': 'Draft', 'pending': 'Unpaid', 'partial': 'Partial', 'paid': 'Paid', 'overdue': 'Overdue', 'void': 'Void'},
          counts: {for (final s in statuses) s: count(s)},
          value: _status,
          expand: true,
          minItem: 78,
          delay: const Duration(milliseconds: 200),
          onChanged: (v) => setState(() => _status = v),
        );
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 34, child: search),
              const SizedBox(width: 14),
              const _VDivider(),
              const SizedBox(width: 14),
              Expanded(flex: 66, child: status),
            ],
          );
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [search, const SizedBox(height: 10), status]);
      }),
      const SizedBox(height: 12),
      // ── period chips + sort
      LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 820;
        Widget chip(String key, String label, int i) => _GlassChip(
              label: label,
              selected: _period == key,
              icon: LucideIcons.calendar,
              delay: Duration(milliseconds: 260 + i * 40),
              onTap: () => setState(() => _period = key),
            );
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            chip('all', 'All time', 0),
            chip('month', 'This month', 1),
            chip('30d', 'Last 30 days', 2),
            chip('year', 'This year', 3),
            if (wide) const _VDivider(),
            _GlassTabs(
              items: const ['new', 'amount', 'due', 'name'],
              labels: const {'new': 'Newest', 'amount': 'Amount', 'due': 'Due date', 'name': 'Customer'},
              value: _sort,
              minItem: 92,
              selectedIcon: LucideIcons.star,
              delay: const Duration(milliseconds: 420),
              onChanged: (v) => setState(() => _sort = v),
            ),
          ],
        );
      }),
      const SizedBox(height: 18),
      AnimatedSize(
        duration: const Duration(milliseconds: 420),
        curve: _ease,
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        child: filtered.isEmpty
            ? _Empty(hasAny: all.isNotEmpty)
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < filtered.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _InvoiceRow(
                        key: ValueKey('${filtered[i].id}|$_status|$_period|$_sort'),
                        inv: filtered[i],
                        index: i,
                        settings: settings,
                        merchant: merchant,
                      ),
                    ),
                ],
              ),
      ),
      const SizedBox(height: 16),
    ];
  }
}

// ───────────────────────── Backdrop ─────────────────────────
class _PageBackdrop extends StatelessWidget {
  const _PageBackdrop();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth.isFinite ? c.maxWidth : 1200.0;
          final imgH = math.min(820.0, math.max(380.0, w * 0.56));
          return Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: _wine),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: RtlMirror(child: Image.asset(
                  _kBgAsset,
                  fit: BoxFit.cover,
                  alignment: Alignment.topCenter,
                  filterQuality: FilterQuality.medium,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                )),
              ),
              // vertical fade into the page colour
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [_wine.withValues(alpha: 0.0), _wine.withValues(alpha: 0.22), _wine.withValues(alpha: 0.78), _wine],
                      stops: const [0, 0.42, 0.82, 1],
                    ),
                  ),
                ),
              ),
              // left vignette keeps the headline calm
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: imgH,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [_wine.withValues(alpha: 0.72), _wine.withValues(alpha: 0.28), _wine.withValues(alpha: 0.0)],
                      stops: const [0, 0.38, 0.72],
                    ),
                  ),
                ),
              ),
              // soft crimson glow, bottom right
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0.95, 1.0),
                      radius: 0.95,
                      colors: [Color(0x40B10E36), Color(0x00B10E36)],
                    ),
                  ),
                ),
              ),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(-1.0, -0.1),
                      radius: 0.6,
                      colors: [Color(0x18E0123F), Color(0x00E0123F)],
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      ),
    );
  }
}

// ───────────────────────── Glass primitives ─────────────────────────
Color _fade(Color c, double k) => c.withValues(alpha: math.min(1.0, math.max(0.0, c.a * k)));

/// Real backdrop-blur glass with a soft bevel (no hard outline), outside-only shadow,
/// smooth entrance, hover and press animations.
class _Glass extends StatefulWidget {
  const _Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding = EdgeInsets.zero,
    this.tint,
    this.blur = 26,
    this.shadow = true,
    this.useBlur = true,
    this.delay = Duration.zero,
    this.dy = 16,
    this.onTap,
    this.active = false,
    this.focused = false,
    this.enter = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsets padding;
  final Color? tint;
  final double blur;
  final bool shadow;
  final bool useBlur;
  final Duration delay;
  final double dy;
  final VoidCallback? onTap;
  final bool active;
  final bool focused;
  final bool enter;

  @override
  State<_Glass> createState() => _GlassState();
}

class _GlassState extends State<_Glass> with TickerProviderStateMixin {
  late final AnimationController _in;
  late final Animation<double> _enter;
  late final AnimationController _hv;
  late final AnimationController _pr;
  late final AnimationController _ac;
  late final AnimationController _fc;

  @override
  void initState() {
    super.initState();
    final total = 640 + widget.delay.inMilliseconds;
    _in = AnimationController(vsync: this, duration: Duration(milliseconds: total));
    _enter = CurvedAnimation(parent: _in, curve: Interval(widget.delay.inMilliseconds / total, 1, curve: Curves.easeOutCubic));
    _hv = AnimationController(vsync: this, duration: const Duration(milliseconds: 240));
    _pr = AnimationController(vsync: this, duration: const Duration(milliseconds: 120));
    _ac = AnimationController(vsync: this, duration: const Duration(milliseconds: 400), value: widget.active ? 1 : 0);
    _fc = AnimationController(vsync: this, duration: const Duration(milliseconds: 300), value: widget.focused ? 1 : 0);
    if (widget.enter) {
      _in.forward();
    } else {
      _in.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant _Glass old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      widget.active ? _ac.forward() : _ac.reverse();
    }
    if (old.focused != widget.focused) {
      widget.focused ? _fc.forward() : _fc.reverse();
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _hv.dispose();
    _pr.dispose();
    _ac.dispose();
    _fc.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tappable = widget.onTap != null;
    Widget out = AnimatedBuilder(
      animation: Listenable.merge([_enter, _hv, _pr, _ac, _fc]),
      builder: (context, _) {
        final t = math.min(1.0, math.max(0.0, _enter.value));
        final h = Curves.easeOut.transform(_hv.value);
        final p = _pr.value;
        final ac = Curves.easeOutCubic.transform(_ac.value);
        final fc = Curves.easeOutCubic.transform(_fc.value);
        final r = BorderRadius.circular(widget.radius);

        Color top;
        Color bottom;
        final tint = widget.tint;
        if (tint != null) {
          top = tint.withValues(alpha: 0.30 + 0.05 * h);
          bottom = tint.withValues(alpha: 0.05);
        } else {
          top = Colors.white.withValues(alpha: 0.085 + 0.035 * h);
          bottom = Colors.white.withValues(alpha: 0.03 + 0.015 * h);
        }
        top = Color.lerp(top, _fillRedTop, ac)!;
        bottom = Color.lerp(bottom, _fillRedBot, ac)!;
        top = _fade(top, t);
        bottom = _fade(bottom, t);

        final sigma = math.max(0.001, widget.blur * t);

        Widget body = DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [top, bottom]),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: const Alignment(0, -0.1),
                colors: [Colors.white.withValues(alpha: 0.05 * t), Colors.white.withValues(alpha: 0)],
              ),
            ),
            child: Padding(
              padding: widget.padding,
              child: Opacity(opacity: t, child: widget.child),
            ),
          ),
        );
        if (widget.useBlur) {
          body = BackdropFilter(filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: body);
        }
        body = ClipRRect(borderRadius: r, child: body);
        body = CustomPaint(
          painter: _ShadowPainter(
            radius: widget.radius,
            alpha: widget.shadow ? 0.26 * t * (1 + 0.25 * h) : 0,
            color: Color.lerp(Colors.black, _red, ac * 0.55)!,
          ),
          foregroundPainter: _BevelPainter(
            radius: widget.radius,
            alpha: t,
            tint: tint,
            mix: math.max(ac, fc * 0.9),
            boost: h,
          ),
          child: body,
        );
        return Transform.translate(
          offset: Offset(0, (1 - t) * widget.dy - h * 1.5),
          child: Transform.scale(scale: 1 - p * 0.012, child: body),
        );
      },
    );

    if (tappable) {
      out = MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _hv.forward(),
        onExit: (_) => _hv.reverse(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _pr.forward(),
          onTapUp: (_) => _pr.reverse(),
          onTapCancel: () => _pr.reverse(),
          onTap: widget.onTap,
          child: out,
        ),
      );
    }
    return out;
  }
}

/// Shadow drawn only OUTSIDE the glass so the glass itself never darkens.
class _ShadowPainter extends CustomPainter {
  const _ShadowPainter({required this.radius, required this.alpha, required this.color});
  final double radius;
  final double alpha;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003) return;
    final rr = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius));
    final clip = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(-90, -90, size.width + 180, size.height + 180))
      ..addRRect(rr);
    canvas.save();
    canvas.clipPath(clip);
    canvas.drawRRect(
      rr.shift(const Offset(0, 12)),
      Paint()
        ..color = color.withValues(alpha: math.min(1.0, math.max(0.0, alpha)))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ShadowPainter o) => o.radius != radius || o.alpha != alpha || o.color != color;
}

/// Soft, beveled glass edge: light from the top-left, faint inner rim, no hard stroke.
class _BevelPainter extends CustomPainter {
  const _BevelPainter({required this.radius, required this.alpha, this.tint, this.mix = 0, this.boost = 0});
  final double radius;
  final double alpha;
  final Color? tint;
  final double mix;
  final double boost;

  @override
  void paint(Canvas canvas, Size size) {
    if (alpha <= 0.003 || size.isEmpty) return;
    final rect = Offset.zero & size;
    var base = Colors.white;
    if (tint != null) base = Color.lerp(base, tint!, 0.30)!;
    base = Color.lerp(base, _redHi, math.min(1.0, math.max(0.0, mix)))!;
    final strong = (0.26 + 0.22 * mix + 0.08 * boost) * alpha;

    final outer = RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(math.max(0, radius - 0.5)));
    canvas.drawRRect(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            base.withValues(alpha: strong),
            base.withValues(alpha: 0.045 * alpha),
            base.withValues(alpha: 0.03 * alpha),
            base.withValues(alpha: strong * 0.5),
          ],
          stops: const [0, 0.38, 0.62, 1],
        ).createShader(rect),
    );

    final inner = RRect.fromRectAndRadius(rect.deflate(1.7), Radius.circular(math.max(0, radius - 1.7)));
    canvas.drawRRect(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.085 * alpha),
            Colors.white.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0.09 * alpha),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _BevelPainter o) =>
      o.radius != radius || o.alpha != alpha || o.mix != mix || o.boost != boost || o.tint != tint;
}

class _VDivider extends StatelessWidget {
  const _VDivider();

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 1, height: 22, child: DecoratedBox(decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.10))));
}

// ───────────────────────── Hero ─────────────────────────
class _Hero extends StatelessWidget {
  const _Hero({required this.onSettings, required this.onExport, required this.onNew});
  final VoidCallback onSettings;
  final VoidCallback onExport;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    final left = _FadeSlide(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('FINANCIAL OVERVIEW', style: _pj(10.5, c: _red, w: FontWeight.w700, ls: 2.2)),
              const SizedBox(width: 10),
              Container(width: 24, height: 1, color: _red.withValues(alpha: 0.55)),
            ],
          ),
          const SizedBox(height: 8),
          Text('Invoices', style: _pj(36, c: const Color(0xFFF5F2F4), w: FontWeight.w700, ls: -1.2, h: 1.05)),
          const SizedBox(height: 6),
          Text('Track your invoices and payments in one place', style: _pj(13, c: Colors.white.withValues(alpha: 0.58), w: FontWeight.w400)),
        ],
      ),
    );
    final bar = _ActionBar(onSettings: onSettings, onExport: onExport, onNew: onNew);
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 760) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Expanded(child: left), const SizedBox(width: 16), bar],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [left, const SizedBox(height: 16), SingleChildScrollView(scrollDirection: Axis.horizontal, child: bar)],
      );
    });
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.onSettings, required this.onExport, required this.onNew});
  final VoidCallback onSettings;
  final VoidCallback onExport;
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 20,
      blur: 28,
      padding: const EdgeInsets.all(6),
      delay: const Duration(milliseconds: 120),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _BarButton(icon: LucideIcons.settings, label: 'Invoice settings', onTap: onSettings),
          Container(width: 1, height: 20, margin: const EdgeInsets.symmetric(horizontal: 6), color: Colors.white.withValues(alpha: 0.10)),
          _BarButton(icon: LucideIcons.download, label: 'Export CSV', onTap: onExport, soft: true),
          const SizedBox(width: 6),
          _PrimaryButton(icon: LucideIcons.plus, label: 'New invoice', onTap: onNew),
        ],
      ),
    );
  }
}

class _BarButton extends StatefulWidget {
  const _BarButton({required this.icon, required this.label, required this.onTap, this.soft = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool soft;

  @override
  State<_BarButton> createState() => _BarButtonState();
}

class _BarButtonState extends State<_BarButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final base = widget.soft ? 0.055 : 0.0;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: _ease,
          child: AnimatedContainer(
            duration: _fast,
            curve: _ease,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: _hover ? 0.11 : base),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 15, color: Colors.white.withValues(alpha: _hover ? 1 : 0.84)),
                const SizedBox(width: 8),
                Text(widget.label, style: _pj(12, c: Colors.white.withValues(alpha: _hover ? 1 : 0.9), w: FontWeight.w500)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PrimaryButton extends StatefulWidget {
  const _PrimaryButton({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  State<_PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<_PrimaryButton> {
  bool _hover = false;
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapUp: (_) => setState(() => _down = false),
        onTapCancel: () => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 120),
          curve: _ease,
          child: AnimatedContainer(
            duration: _med,
            curve: _ease,
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: _hover ? const [Color(0xFFD9174A), Color(0xFF93102E)] : const [Color(0xFFC4153F), Color(0xFF7E0D29)],
              ),
              boxShadow: [BoxShadow(color: _red.withValues(alpha: _hover ? 0.42 : 0.28), blurRadius: _hover ? 22 : 16, offset: const Offset(0, 5), spreadRadius: -3)],
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: const Alignment(0, 0.1),
                colors: [Colors.white.withValues(alpha: 0.20), Colors.white.withValues(alpha: 0)],
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(widget.icon, size: 15, color: Colors.white),
                const SizedBox(width: 8),
                Text(widget.label, style: _pj(12, c: Colors.white, w: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Overview (KPI + trend) ─────────────────────────
/// Outstanding balance of every issued invoice as it stood at [t].
double _outstandingAt(List<AppInvoice> list, DateTime t) {
  var sum = 0.0;
  for (final i in list) {
    if (i.status == 'void' || i.status == 'draft') continue;
    if (!i.issuedAt.isBefore(t)) continue;
    var paid = 0.0;
    if (i.payments.isNotEmpty) {
      for (final p in i.payments) {
        if (_dt(p.at > 0 ? p.at : i.createdAt).isBefore(t)) paid += p.amount;
      }
    } else if (i.status == 'paid') {
      final at = i.paidAt > 0 ? _dt(i.paidAt) : i.issuedAt;
      if (at.isBefore(t)) paid = i.total;
    }
    sum += math.max(0.0, i.total - paid);
  }
  return sum;
}

class _Overview extends StatefulWidget {
  const _Overview({required this.list});
  final List<AppInvoice> list;

  @override
  State<_Overview> createState() => _OverviewState();
}

class _OverviewState extends State<_Overview> {
  int _range = 6;

  Widget _subText(String s) => Text(s, maxLines: 1, style: _pj(10.5, c: Colors.white.withValues(alpha: 0.52), w: FontWeight.w400));

  Widget _delta(double cur, double prev, {required bool upIsGood}) {
    if (prev <= 0 && cur <= 0) return _subText('No activity yet');
    if (prev <= 0) return _subText('New this month');
    final pct = ((cur - prev) / prev * 100).round();
    final flat = pct == 0;
    final up = pct > 0;
    final c = flat ? Colors.white.withValues(alpha: 0.55) : ((up == upIsGood) ? _up : _down);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(flat ? LucideIcons.minus : (up ? LucideIcons.arrowUp : LucideIcons.arrowDown), size: 11, color: c),
        const SizedBox(width: 3),
        Text('${up ? '+' : ''}$pct%', style: _pj(10.5, c: c, w: FontWeight.w700)),
        const SizedBox(width: 4),
        _subText('vs last month'),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    DateTime mAt(int back) => DateTime(now.year, now.month - back, 1);

    final live = list.where((i) => i.state != 'draft' && i.state != 'void').toList();
    final billed = live.where((i) => !i.issuedAt.isBefore(monthStart)).fold<double>(0, (a, i) => a + i.total);
    final col = _collections(list);
    double colIn(DateTime a, DateTime b) => col.where((e) => !e.key.isBefore(a) && e.key.isBefore(b)).fold<double>(0, (s, e) => s + e.value);
    final collected = col.where((e) => !e.key.isBefore(monthStart)).fold<double>(0, (a, e) => a + e.value);
    final collectedPrev = colIn(mAt(1), mAt(0));
    final outstanding = list.where((i) => const ['pending', 'partial', 'overdue'].contains(i.state)).fold<double>(0, (a, i) => a + i.balance);
    final outNow = _outstandingAt(list, mAt(-1));
    final outPrev = _outstandingAt(list, mAt(0));
    final overdueCount = list.where((i) => i.state == 'overdue').length;
    final drafts = list.where((i) => i.state == 'draft').length;

    final billedSeries = [for (var k = 5; k >= 0; k--) live.where((i) => !i.issuedAt.isBefore(mAt(k)) && i.issuedAt.isBefore(mAt(k - 1))).fold<double>(0, (a, i) => a + i.total)];
    final collectedSeries = [for (var k = 5; k >= 0; k--) colIn(mAt(k), mAt(k - 1))];
    final outSeries = [for (var k = 5; k >= 0; k--) _outstandingAt(list, mAt(k - 1))];

    final trendValues = [for (var k = _range - 1; k >= 0; k--) colIn(mAt(k), mAt(k - 1))];
    final trendLabels = [for (var k = _range - 1; k >= 0; k--) _monthShort[mAt(k).month - 1]];

    final k1 = _KpiCard(
      icon: LucideIcons.fileText,
      label: 'Billed This Month',
      value: billed,
      tint: const Color(0xFFB4123A),
      iconBg: const Color(0xFF6B2033),
      iconFg: const Color(0xFFFFB6C6),
      sparkColor: _red,
      series: billedSeries,
      delay: const Duration(milliseconds: 60),
      sub: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 5, height: 5, decoration: BoxDecoration(color: _red, shape: BoxShape.circle, boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.6), blurRadius: 6)])),
          const SizedBox(width: 6),
          _subText('$drafts draft${drafts == 1 ? '' : 's'}'),
        ],
      ),
    );
    final k2 = _KpiCard(
      icon: LucideIcons.checkCircle2,
      label: 'Collected',
      value: collected,
      tint: const Color(0xFF2E8B62),
      iconBg: const Color(0xFF2E5A45),
      iconFg: const Color(0xFF86E0B8),
      sparkColor: _up,
      series: collectedSeries,
      delay: const Duration(milliseconds: 130),
      sub: _delta(collected, collectedPrev, upIsGood: true),
    );
    final k3 = _KpiCard(
      icon: LucideIcons.clock,
      label: 'Outstanding',
      value: outstanding,
      tint: const Color(0xFFC9822B),
      iconBg: const Color(0xFF6E4B2E),
      iconFg: _gold,
      sparkColor: const Color(0xFFE0485F),
      series: outSeries,
      delay: const Duration(milliseconds: 200),
      sub: _delta(outNow, outPrev, upIsGood: false),
      badge: overdueCount > 0
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(color: _down.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(20)),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(LucideIcons.alertTriangle, size: 9, color: _down),
                  const SizedBox(width: 4),
                  Text('$overdueCount overdue', style: _pj(9, c: _down, w: FontWeight.w600)),
                ],
              ),
            )
          : null,
    );

    final trend = _TrendCard(
      values: trendValues,
      labels: trendLabels,
      range: _range,
      onRange: (n) => setState(() => _range = n),
      delay: const Duration(milliseconds: 260),
    );

    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      const gap = SizedBox(width: 14);
      if (w >= 1000) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(flex: 64, child: Row(children: [Expanded(child: k1), gap, Expanded(child: k2), gap, Expanded(child: k3)])),
            gap,
            Expanded(flex: 36, child: trend),
          ],
        );
      }
      if (w >= 640) {
        return Column(
          children: [
            Row(children: [Expanded(child: k1), gap, Expanded(child: k2), gap, Expanded(child: k3)]),
            const SizedBox(height: 14),
            trend,
          ],
        );
      }
      return Column(children: [k1, const SizedBox(height: 12), k2, const SizedBox(height: 12), k3, const SizedBox(height: 12), trend]);
    });
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.tint,
    required this.iconBg,
    required this.iconFg,
    required this.sparkColor,
    required this.series,
    required this.sub,
    required this.delay,
    this.badge,
  });
  final IconData icon;
  final String label;
  final double value;
  final Color tint;
  final Color iconBg;
  final Color iconFg;
  final Color sparkColor;
  final List<double> series;
  final Widget sub;
  final Duration delay;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 108,
      child: _Glass(
        radius: 22,
        tint: tint,
        delay: delay,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: Align(
                  alignment: AlignmentDirectional.bottomEnd,
                  child: FractionallySizedBox(
                    widthFactor: 0.54,
                    heightFactor: 0.56,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 1400),
                      curve: _ease,
                      builder: (_, t, __) => CustomPaint(painter: _SparkPainter(values: series, color: sparkColor, t: t)),
                    ),
                  ),
                ),
              ),
            ),
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [iconBg.withValues(alpha: 0.95), iconBg.withValues(alpha: 0.55)]),
                        boxShadow: [BoxShadow(color: iconFg.withValues(alpha: 0.16), blurRadius: 16, spreadRadius: -2)],
                      ),
                      child: Icon(icon, size: 19, color: iconFg),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(11, c: Colors.white.withValues(alpha: 0.62), w: FontWeight.w500)),
                          const SizedBox(height: 4),
                          TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: 0, end: value),
                            duration: const Duration(milliseconds: 900),
                            curve: _ease,
                            builder: (_, v, __) => FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text(Fmt.egp(v), maxLines: 1, style: _pj(19, c: Colors.white, w: FontWeight.w700, ls: -0.4)),
                            ),
                          ),
                          const SizedBox(height: 5),
                          FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: sub),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (badge != null) PositionedDirectional(top: 10, end: 12, child: badge!),
          ],
        ),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  const _SparkPainter({required this.values, required this.color, required this.t});
  final List<double> values;
  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || t <= 0) return;
    var v = values;
    if (v.length < 2 || v.every((e) => e <= 0)) v = const [0.30, 0.46, 0.38, 0.58, 0.50, 0.78];
    final lo = v.reduce(math.min);
    final hi = v.reduce(math.max);
    final span = (hi - lo) == 0 ? 1.0 : (hi - lo);
    final n = v.length;
    final pts = <Offset>[
      for (var i = 0; i < n; i++)
        Offset(i / (n - 1) * size.width, size.height * (1 - (0.14 + 0.72 * ((v[i] - lo) / span)))),
    ];
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < n - 1; i++) {
      final p0 = i > 0 ? pts[i - 1] : pts[i];
      final p1 = pts[i];
      final p2 = pts[i + 1];
      final p3 = i + 2 < n ? pts[i + 2] : p2;
      final c1 = Offset(p1.dx + (p2.dx - p0.dx) / 6, math.min(size.height, math.max(0.0, p1.dy + (p2.dy - p0.dy) / 6)));
      final c2 = Offset(p2.dx - (p3.dx - p1.dx) / 6, math.min(size.height, math.max(0.0, p2.dy - (p3.dy - p1.dy) / 6)));
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * t, size.height));
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.26), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..color = color.withValues(alpha: 0.55),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SparkPainter o) => o.t != t || o.color != color || o.values != values;
}

class _TrendCard extends StatelessWidget {
  const _TrendCard({required this.values, required this.labels, required this.range, required this.onRange, required this.delay});
  final List<double> values;
  final List<String> labels;
  final int range;
  final ValueChanged<int> onRange;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 22,
      delay: delay,
      padding: const EdgeInsets.fromLTRB(16, 13, 14, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(LucideIcons.barChart2, size: 15, color: Colors.white.withValues(alpha: 0.82)),
              const SizedBox(width: 8),
              Expanded(child: Text('Collection Trend', maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(12.5, c: Colors.white, w: FontWeight.w600))),
              _RangeMenu(range: range, onChanged: onRange),
            ],
          ),
          const SizedBox(height: 8),
          _TrendBars(values: values, labels: labels),
        ],
      ),
    );
  }
}

class _RangeMenu extends StatelessWidget {
  const _RangeMenu({required this.range, required this.onChanged});
  final int range;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: '',
      padding: EdgeInsets.zero,
      color: const Color(0xFF1B0E14),
      elevation: 14,
      shadowColor: Colors.black,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      offset: const Offset(0, 34),
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final n in const [3, 6, 12])
          PopupMenuItem<int>(
            value: n,
            height: 38,
            child: Text('Last $n Months', style: _pj(12, c: Colors.white.withValues(alpha: n == range ? 1 : 0.68), w: n == range ? FontWeight.w600 : FontWeight.w500)),
          ),
      ],
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(14)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Last $range Months', style: _pj(11.5, c: Colors.white.withValues(alpha: 0.86), w: FontWeight.w500)),
            const SizedBox(width: 6),
            Icon(LucideIcons.chevronDown, size: 13, color: Colors.white.withValues(alpha: 0.6)),
          ],
        ),
      ),
    );
  }
}

class _TrendBars extends StatefulWidget {
  const _TrendBars({required this.values, required this.labels});
  final List<double> values;
  final List<String> labels;

  @override
  State<_TrendBars> createState() => _TrendBarsState();
}

class _TrendBarsState extends State<_TrendBars> {
  int? _hot;
  static const _tipH = 22.0;
  static const _barMax = 60.0;
  static const _lblH = 14.0;

  Widget _bar(int i, double h, double bw, bool hot) {
    final r = math.min(8.0, bw / 2);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: h),
      duration: Duration(milliseconds: 600 + i * 70),
      curve: _ease,
      builder: (_, hh, child) => SizedBox(width: bw, height: hh, child: child),
      child: AnimatedContainer(
        duration: _med,
        curve: _ease,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.vertical(top: Radius.circular(r), bottom: const Radius.circular(2)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: hot ? const [Color(0xFFE5154A), Color(0xFF5E0E22)] : [Colors.white.withValues(alpha: 0.22), Colors.white.withValues(alpha: 0.07)],
          ),
          boxShadow: hot ? [BoxShadow(color: _red.withValues(alpha: 0.42), blurRadius: 20, spreadRadius: -3)] : const [],
        ),
      ),
    );
  }

  Widget _tip(double v) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 5, height: 5, decoration: BoxDecoration(color: _red, shape: BoxShape.circle, boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.6), blurRadius: 6)])),
            const SizedBox(width: 6),
            Text(Fmt.egp(v), maxLines: 1, style: _pj(10.5, c: Colors.white, w: FontWeight.w600)),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final v = widget.values;
    final n = v.length;
    const total = _tipH + _barMax + 8 + _lblH;
    if (n == 0) return const SizedBox(height: total);
    final peak = v.fold<double>(0, math.max);
    final hot = math.min(n - 1, math.max(0, _hot ?? n - 1));
    double hOf(int i) => peak <= 0 ? 6.0 : math.max(6.0, v[i] / peak * _barMax);

    return SizedBox(
      height: total,
      child: LayoutBuilder(builder: (context, c) {
        final slot = c.maxWidth / n;
        final bw = math.min(24.0, math.max(8.0, slot * 0.5));
        const tipW = 120.0;
        final cx = (hot + 0.5) * slot;
        final tipLeft = math.min(math.max(0.0, c.maxWidth - tipW), math.max(0.0, cx - tipW / 2));
        final tipTop = math.max(0.0, _tipH + _barMax - hOf(hot) - 22);
        return MouseRegion(
          onExit: (_) => setState(() => _hot = null),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: _tipH,
                height: _barMax,
                child: Row(
                  children: [
                    for (var i = 0; i < n; i++)
                      Expanded(
                        child: MouseRegion(
                          onEnter: (_) => setState(() => _hot = i),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => setState(() => _hot = i),
                            child: Align(alignment: Alignment.bottomCenter, child: _bar(i, hOf(i), bw, i == hot)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: _lblH,
                child: Row(
                  children: [
                    for (var i = 0; i < n; i++)
                      Expanded(
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: _fast,
                            style: _pj(10, c: Colors.white.withValues(alpha: i == hot ? 0.88 : 0.42), w: i == hot ? FontWeight.w600 : FontWeight.w500),
                            child: Text(i < widget.labels.length ? widget.labels[i] : '', maxLines: 1),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              AnimatedPositioned(
                duration: const Duration(milliseconds: 300),
                curve: _ease,
                left: tipLeft,
                top: tipTop,
                width: tipW,
                height: 18,
                child: IgnorePointer(child: Center(child: _tip(v[hot]))),
              ),
            ],
          ),
        );
      }),
    );
  }
}

// ───────────────────────── Filters ─────────────────────────
class _SearchBox extends StatefulWidget {
  const _SearchBox({required this.controller, required this.onChanged});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  State<_SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<_SearchBox> {
  final FocusNode _focus = FocusNode();

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_rebuild);
    widget.controller.addListener(_rebuild);
  }

  @override
  void dispose() {
    _focus.removeListener(_rebuild);
    widget.controller.removeListener(_rebuild);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final has = widget.controller.text.isNotEmpty;
    return SizedBox(
      height: 36,
      child: _Glass(
        radius: 18,
        focused: _focus.hasFocus,
        delay: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Icon(LucideIcons.search, size: 15, color: Colors.white.withValues(alpha: _focus.hasFocus ? 0.9 : 0.55)),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: widget.controller,
                focusNode: _focus,
                onChanged: widget.onChanged,
                cursorColor: _red,
                cursorWidth: 1.4,
                style: _pj(12.5, c: Colors.white, w: FontWeight.w500),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  filled: false,
                  hintText: tr('Number, customer, plate or job order'),
                  hintStyle: _pj(12.5, c: Colors.white.withValues(alpha: 0.38), w: FontWeight.w400),
                ),
              ),
            ),
            AnimatedSwitcher(
              duration: _fast,
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: has
                  ? GestureDetector(
                      key: const ValueKey('x'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        widget.controller.clear();
                        widget.onChanged('');
                      },
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 8),
                        child: Icon(LucideIcons.x, size: 14, color: Colors.white.withValues(alpha: 0.6)),
                      ),
                    )
                  : const SizedBox.shrink(key: ValueKey('n')),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.label, required this.selected, required this.onTap, required this.delay, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Duration delay;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 18,
      active: selected,
      delay: delay,
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 15),
      child: SizedBox(
        height: 36,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 280),
              curve: _ease,
              child: (selected && icon != null)
                  ? Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: Icon(icon, size: 14, color: Colors.white))
                  : const SizedBox.shrink(),
            ),
            AnimatedDefaultTextStyle(
              duration: _fast,
              style: _pj(12, c: Colors.white.withValues(alpha: selected ? 1 : 0.66), w: selected ? FontWeight.w600 : FontWeight.w500),
              child: Text(label, maxLines: 1),
            ),
          ],
        ),
      ),
    );
  }
}

class _GlassTabs extends StatelessWidget {
  const _GlassTabs({
    required this.items,
    required this.labels,
    required this.value,
    required this.onChanged,
    this.counts,
    this.selectedIcon,
    this.minItem = 84,
    this.expand = false,
    this.delay = Duration.zero,
  });
  final List<String> items;
  final Map<String, String> labels;
  final String value;
  final ValueChanged<String> onChanged;
  final Map<String, int>? counts;
  final IconData? selectedIcon;
  final double minItem;
  final bool expand;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    const pad = 4.0;
    const innerH = 28.0;
    return LayoutBuilder(builder: (context, c) {
      final avail = c.hasBoundedWidth ? c.maxWidth - pad * 2 : minItem * items.length;
      final itemW = expand ? math.max(minItem, avail / items.length) : minItem;
      final total = itemW * items.length;
      final idx = math.max(0, items.indexOf(value));

      final inner = SizedBox(
        width: total,
        height: innerH,
        child: Stack(
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 460),
              curve: Curves.easeOutCubic,
              left: idx * itemW,
              top: 0,
              bottom: 0,
              width: itemW,
              child: CustomPaint(
                foregroundPainter: const _BevelPainter(radius: 14, alpha: 1, mix: 1),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7A1131), Color(0xFF3F0B1C)]),
                    boxShadow: [BoxShadow(color: _red.withValues(alpha: 0.30), blurRadius: 18, spreadRadius: -3)],
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final it in items)
                  SizedBox(
                    width: itemW,
                    height: innerH,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => onChanged(it),
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AnimatedSize(
                                  duration: const Duration(milliseconds: 260),
                                  curve: _ease,
                                  child: (selectedIcon != null && it == value)
                                      ? Padding(padding: const EdgeInsetsDirectional.only(end: 7), child: Icon(selectedIcon, size: 13, color: Colors.white))
                                      : const SizedBox.shrink(),
                                ),
                                AnimatedDefaultTextStyle(
                                  duration: _fast,
                                  style: _pj(12, c: Colors.white.withValues(alpha: it == value ? 1 : 0.64), w: it == value ? FontWeight.w600 : FontWeight.w500),
                                  child: Text(labels[it] ?? it, maxLines: 1),
                                ),
                                if (counts != null && counts!.containsKey(it)) ...[
                                  const SizedBox(width: 6),
                                  AnimatedDefaultTextStyle(
                                    duration: _fast,
                                    style: _pj(10.5, c: Colors.white.withValues(alpha: it == value ? 0.78 : 0.36), w: FontWeight.w500),
                                    child: Text('${counts![it]}', maxLines: 1),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );

      return _Glass(
        radius: 18,
        delay: delay,
        padding: const EdgeInsets.all(pad),
        child: total > avail + 0.5 ? SingleChildScrollView(scrollDirection: Axis.horizontal, child: inner) : inner,
      );
    });
  }
}

// ───────────────────────── List row ─────────────────────────
class _Look {
  const _Look(this.fg, this.base);
  final Color fg;
  final Color base;
}

_Look _look(String s) {
  switch (s) {
    case 'paid':
      return const _Look(_mint, Color(0xFF2E8B62));
    case 'draft':
      return const _Look(Color(0xFFBDBAC4), Color(0xFF8A8794));
    case 'pending':
      return const _Look(Color(0xFFF2BE62), Color(0xFFC9822B));
    case 'partial':
      return const _Look(Color(0xFF74C8FF), Color(0xFF2F8FCB));
    case 'overdue':
      return const _Look(Color(0xFFFF5273), Color(0xFFE0123F));
    default:
      return const _Look(Color(0xFF8E8B95), Color(0xFF55525C));
  }
}

class _InvoiceRow extends ConsumerStatefulWidget {
  const _InvoiceRow({super.key, required this.inv, required this.index, required this.settings, required this.merchant});
  final AppInvoice inv;
  final int index;
  final AppInvoiceSettings settings;
  final AppMerchant? merchant;

  @override
  ConsumerState<_InvoiceRow> createState() => _InvoiceRowState();
}

class _InvoiceRowState extends ConsumerState<_InvoiceRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final i = widget.inv;
    final info = _stInfo(i.state);
    final look = _look(i.state);
    final partialLeft = const ['pending', 'partial', 'overdue'].contains(i.state) && i.amountPaid > 0;
    final sub = [if (i.vehicleLabel.isNotEmpty) i.vehicleLabel, if (i.plate.isNotEmpty) i.plate, if (i.jobOrderCode.isNotEmpty) i.jobOrderCode].join('  •  ');
    final leftText = '${Fmt.egp(i.balance)} left';

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: _Glass(
        radius: 22,
        delay: Duration(milliseconds: math.min(widget.index * 38, 380)),
        useBlur: widget.index < 40,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        onTap: () => _showDetail(context, i.id),
        child: LayoutBuilder(builder: (context, c) {
          final narrow = c.maxWidth < 700;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // status tile
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(15),
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [look.base.withValues(alpha: 0.30), look.base.withValues(alpha: 0.10)]),
                  boxShadow: (i.state == 'paid' || i.state == 'overdue') ? [BoxShadow(color: look.base.withValues(alpha: 0.22), blurRadius: 16, spreadRadius: -4)] : const [],
                ),
                child: Icon(info.icon, size: 19, color: look.fg),
              ),
              const SizedBox(width: 14),
              // identity
              Expanded(
                flex: 5,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(i.number, maxLines: 1, style: _pj(12.5, c: _redHi, w: FontWeight.w700, ls: 0.2)),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(i.customerName.isEmpty ? 'Customer' : i.customerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(13.5, c: Colors.white, w: FontWeight.w600)),
                        ),
                      ],
                    ),
                    if (sub.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(11.5, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w400)),
                    ],
                    if (narrow && partialLeft) ...[
                      const SizedBox(height: 3),
                      Text(leftText, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(10.5, c: look.fg, w: FontWeight.w600)),
                    ],
                  ],
                ),
              ),
              if (!narrow) ...[
                const SizedBox(width: 18),
                const _VDivider(),
                const SizedBox(width: 20),
                Expanded(
                  flex: 3,
                  child: Row(
                    children: [
                      Icon(LucideIcons.calendar, size: 17, color: Colors.white.withValues(alpha: 0.5)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Issued ${Fmt.date(i.issuedAt)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(12, c: Colors.white.withValues(alpha: 0.86), w: FontWeight.w500)),
                            const SizedBox(height: 3),
                            Text(
                              i.dueAt > 0 ? 'Due ${Fmt.date(_dt(i.dueAt))}' : 'No due date',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _pj(12, c: i.state == 'overdue' ? _down : Colors.white.withValues(alpha: 0.5), w: FontWeight.w400),
                            ),
                            if (partialLeft) ...[
                              const SizedBox(height: 2),
                              Text(leftText, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(10.5, c: look.fg, w: FontWeight.w600)),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(width: 12),
              // amount + badge
              SizedBox(
                width: narrow ? 100 : 116,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    FittedBox(fit: BoxFit.scaleDown, child: Text(Fmt.egp(i.total), maxLines: 1, style: _pj(14, c: Colors.white, w: FontWeight.w700, ls: -0.2))),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(color: look.fg.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(20)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(info.icon, size: 11, color: look.fg),
                          const SizedBox(width: 5),
                          Flexible(child: Text(info.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _pj(10.5, c: look.fg, w: FontWeight.w600))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: narrow ? 10 : 20),
              _GlassIconBtn(
                icon: LucideIcons.fileText,
                tooltip: tr('Print'),
                onTap: () => _printInvoice(context, i, widget.settings, widget.merchant),
              ),
              const SizedBox(width: 8),
              AnimatedSlide(
                duration: _med,
                curve: _ease,
                offset: Offset(_hover ? 0.25 : 0, 0),
                child: Icon(LucideIcons.chevronRight, size: 16, color: Colors.white.withValues(alpha: _hover ? 0.85 : 0.45)),
              ),
            ],
          );
        }),
      ),
    );
  }
}

class _GlassIconBtn extends StatefulWidget {
  const _GlassIconBtn({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_GlassIconBtn> createState() => _GlassIconBtnState();
}

class _GlassIconBtnState extends State<_GlassIconBtn> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(widget.tooltip),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: _fast,
            curve: _ease,
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: _hover ? 0.14 : 0.07),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(widget.icon, size: 15, color: Colors.white.withValues(alpha: _hover ? 0.96 : 0.74)),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Paper data ─────────────────────────
class _PLine {
  const _PLine(this.title, this.desc, this.qty, this.unit, this.price, this.amount);
  final String title;
  final String desc;
  final double qty;
  final String unit;
  final double price;
  final double amount;
}

class _PaperData {
  _PaperData({
    required this.title,
    required this.number,
    required this.issued,
    required this.due,
    required this.state,
    required this.seller,
    required this.logoUrl,
    required this.billName,
    required this.billPhone,
    required this.billEmail,
    required this.billAddress,
    required this.billTax,
    required this.vehicle,
    required this.plate,
    required this.mileage,
    required this.jobCode,
    required this.branch,
    required this.lines,
    required this.subtotal,
    required this.discountType,
    required this.discountValue,
    required this.discountAmount,
    required this.taxRate,
    required this.tax,
    required this.total,
    required this.paid,
    required this.notes,
    required this.terms,
    required this.payInstr,
    required this.footer,
    required this.accent,
    required this.showLogo,
    required this.showVehicle,
    required this.showSignatures,
  });

  final String title;
  final String number;
  final DateTime issued;
  final DateTime? due;
  final String state;
  final Map<String, String> seller;
  final String logoUrl;
  final String billName;
  final String billPhone;
  final String billEmail;
  final String billAddress;
  final String billTax;
  final String vehicle;
  final String plate;
  final String mileage;
  final String jobCode;
  final String branch;
  final List<_PLine> lines;
  final double subtotal;
  final String discountType;
  final double discountValue;
  final double discountAmount;
  final double taxRate;
  final double tax;
  final double total;
  final double paid;
  final String notes;
  final String terms;
  final String payInstr;
  final String footer;
  final Color accent;
  final bool showLogo;
  final bool showVehicle;
  final bool showSignatures;

  double get balance => math.max(0, _r2(total - paid));

  factory _PaperData.fromInvoice(AppInvoice i, Map<String, String> seller, String logoUrl, Color accent) {
    final lines = i.lines.isEmpty
        ? [_PLine('Services', '', 1, '', i.total, i.total)]
        : [for (final l in i.lines) _PLine(l.title, l.description, l.qty, l.unit, l.unitPrice, l.amount)];
    return _PaperData(
      title: i.title,
      number: i.number,
      issued: i.issuedAt,
      due: i.dueAt > 0 ? _dt(i.dueAt) : null,
      state: i.state,
      seller: seller,
      logoUrl: logoUrl,
      billName: i.customerName,
      billPhone: i.customerPhone,
      billEmail: i.customerEmail,
      billAddress: i.customerAddress,
      billTax: i.customerTaxId,
      vehicle: i.vehicleLabel,
      plate: i.plate,
      mileage: i.mileage > 0 ? '${i.mileage}' : '',
      jobCode: i.jobOrderCode,
      branch: i.branch,
      lines: lines,
      subtotal: i.subtotal,
      discountType: i.discountType,
      discountValue: i.discountValue,
      discountAmount: i.discountAmount,
      taxRate: i.taxRate,
      tax: i.tax,
      total: i.total,
      paid: i.amountPaid,
      notes: i.notes,
      terms: i.terms,
      payInstr: i.paymentInstructions,
      footer: i.footer,
      accent: accent,
      showLogo: i.showLogo,
      showVehicle: i.showVehicle,
      showSignatures: i.showSignatures,
    );
  }
}

// ───────────────────────── Paper (gerçek kağıt) ─────────────────────────
class _PaperInput extends StatefulWidget {
  const _PaperInput({
    required this.controller,
    required this.style,
    required this.accent,
    this.hint = '',
    this.align = TextAlign.start,
    this.multiline = false,
    this.onChanged,
    this.formatters,
    this.keyboard,
  });
  final TextEditingController controller;
  final TextStyle style;
  final Color accent;
  final String hint;
  final TextAlign align;
  final bool multiline;
  final ValueChanged<String>? onChanged;
  final List<TextInputFormatter>? formatters;
  final TextInputType? keyboard;

  @override
  State<_PaperInput> createState() => _PaperInputState();
}

class _PaperInputState extends State<_PaperInput> {
  final FocusNode _f = FocusNode();
  bool _hover = false;

  @override
  void initState() {
    super.initState();
    _f.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.accent;
    final active = _hover || _f.hasFocus;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        decoration: BoxDecoration(
          color: active ? a.withValues(alpha: 0.07) : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          border: Border(bottom: BorderSide(color: _f.hasFocus ? a : (_hover ? a.withValues(alpha: 0.35) : Colors.transparent), width: 1.2)),
        ),
        child: TextField(
          controller: widget.controller,
          focusNode: _f,
          style: widget.style,
          textAlign: widget.align,
          maxLines: widget.multiline ? null : 1,
          minLines: 1,
          keyboardType: widget.multiline ? TextInputType.multiline : widget.keyboard,
          inputFormatters: widget.formatters,
          onChanged: widget.onChanged,
          cursorColor: a,
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            fillColor: Colors.transparent,
            hoverColor: Colors.transparent,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            hintText: tr(widget.hint),
            hintStyle: widget.style.copyWith(color: const Color(0xFFB8BEC8)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          ),
        ),
      ),
    );
  }
}

class _Paper extends StatelessWidget {
  const _Paper({required this.d, this.s});
  final _PaperData d;
  final _StudioState? s;

  static const _inkC = Color(0xFF14171F);
  static const _muted = Color(0xFF6B7280);
  static const _rule = Color(0xFFE5E7EB);

  bool get _ed => s != null;

  TextStyle _t(double sz, {Color c = _inkC, FontWeight w = FontWeight.w400, double? ls, double? h}) =>
      GoogleFonts.inter(fontSize: sz, color: c, fontWeight: w, letterSpacing: ls, height: h);
  TextStyle _h(double sz, {Color c = _inkC, FontWeight w = FontWeight.w700, double? ls}) =>
      GoogleFonts.outfit(fontSize: sz, color: c, fontWeight: w, letterSpacing: ls);
  TextStyle _m(double sz, {Color c = _inkC, FontWeight w = FontWeight.w500}) =>
      GoogleFonts.jetBrainsMono(fontSize: sz, color: c, fontWeight: w);

  Widget _field(String key, String text, TextStyle st, {String hint = '', TextAlign align = TextAlign.start, bool multi = false}) {
    final studio = s;
    if (studio == null) return Text(text, style: st, textAlign: align);
    return _PaperInput(
      controller: studio.c(key),
      style: st,
      hint: hint,
      align: align,
      multiline: multi,
      accent: d.accent,
      onChanged: (_) => studio.refresh(),
    );
  }

  /// Okuma modunda boşsa gizlenir, düzenleme modunda yer tutucu ile görünür.
  Widget _opt(String key, String text, TextStyle st, {String hint = '', bool multi = false, String? label}) {
    if (!_ed && text.trim().isEmpty) return const SizedBox.shrink();
    final f = _field(key, text, st, hint: hint, multi: multi);
    if (label == null) return f;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('$label ', style: _t(10.5, c: const Color(0xFF9CA3AF)))),
        Expanded(child: f),
      ],
    );
  }

  Widget _logo() {
    final name = d.seller['name'] ?? '';
    final initials = name.trim().isEmpty ? '?' : name.trim().split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();
    final mono = Container(
      width: 56,
      height: 56,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: d.accent, borderRadius: BorderRadius.circular(12)),
      child: Text(initials, style: _h(20, c: Colors.white)),
    );
    if (d.logoUrl.isEmpty) return mono;
    return SizedBox(
      width: 56,
      height: 56,
      child: Image.network(d.logoUrl, fit: BoxFit.contain, errorBuilder: (_, __, ___) => mono),
    );
  }

  Widget _dateRow(String label, DateTime? v, bool due) {
    final text = v == null ? '—' : Fmt.date(v);
    final studio = s;
    final w = Text(text, style: _t(12, w: FontWeight.w600));
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: _t(11.5, c: _muted)),
          const SizedBox(width: 10),
          studio == null
              ? w
              : InkWell(
            borderRadius: BorderRadius.circular(4),
            onTap: () => studio.pickDate(due),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(color: d.accent.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(4)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [w, const SizedBox(width: 5), Icon(LucideIcons.calendar, size: 11, color: d.accent)]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header() {
    final sl = d.seller;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (d.showLogo) ...[_logo(), const SizedBox(width: 14)],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _field('sName', sl['name'] ?? '', _h(22, ls: -0.3), hint: 'Business name'),
                    _opt('sTag', sl['tagline'] ?? '', _t(11, c: _muted), hint: 'Tagline'),
                    const SizedBox(height: 6),
                    _opt('sAddr', sl['address'] ?? '', _t(11, c: _muted, h: 1.5), hint: 'Address', multi: true),
                    _opt('sPhone', sl['phone'] ?? '', _t(11, c: _muted), hint: 'Phone', label: 'Tel'),
                    _opt('sEmail', sl['email'] ?? '', _t(11, c: _muted), hint: 'Email', label: 'Email'),
                    _opt('sWeb', sl['website'] ?? '', _t(11, c: _muted), hint: 'Website', label: 'Web'),
                    _opt('sTax', sl['taxId'] ?? '', _t(11, c: _muted), hint: 'Tax registration no.', label: 'Tax ID'),
                    _opt('sReg', sl['regNo'] ?? '', _t(11, c: _muted), hint: 'Commercial register no.', label: 'C.R.'),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 20),
        SizedBox(
          width: 232,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _field('title', d.title, _h(30, c: d.accent, ls: 1.5), align: TextAlign.end, hint: 'INVOICE'),
              _field('number', d.number, _m(13), align: TextAlign.end, hint: 'Invoice number'),
              const SizedBox(height: 8),
              _dateRow('Issue date', d.issued, false),
              _dateRow('Due date', d.due, true),
            ],
          ),
        ),
      ],
    );
  }

  Widget _box(String label, List<Widget> kids) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(color: const Color(0xFFF8F9FB), borderRadius: BorderRadius.circular(8), border: Border.all(color: _rule)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: _t(9.5, c: d.accent, w: FontWeight.w700, ls: 1.4)),
        const SizedBox(height: 8),
        ...kids,
      ],
    ),
  );

  Widget _parties() {
    final bill = _box('BILL TO', [
      _field('cName', d.billName, _t(14, w: FontWeight.w700), hint: 'Customer name'),
      _opt('cPhone', d.billPhone, _t(11.5, c: const Color(0xFF4B5563)), hint: 'Phone', label: 'Phone'),
      _opt('cEmail', d.billEmail, _t(11.5, c: const Color(0xFF4B5563)), hint: 'Email', label: 'Email'),
      _opt('cAddr', d.billAddress, _t(11.5, c: const Color(0xFF4B5563), h: 1.5), hint: 'Address', multi: true),
      _opt('cTax', d.billTax, _t(11.5, c: const Color(0xFF4B5563)), hint: 'Tax ID', label: 'Tax ID'),
    ]);
    final veh = _box('VEHICLE & SERVICE', [
      _field('vLabel', d.vehicle, _t(14, w: FontWeight.w700), hint: 'Vehicle, e.g. Audi A5 2025'),
      _opt('vPlate', d.plate, _m(11.5, c: const Color(0xFF4B5563)), hint: 'Plate', label: 'Plate'),
      _opt('vKm', d.mileage, _t(11.5, c: const Color(0xFF4B5563)), hint: 'Odometer (km)', label: 'Odometer'),
      if (d.jobCode.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Job order  ${d.jobCode}', style: _t(11.5, c: const Color(0xFF4B5563)))),
      _opt('branch', d.branch, _t(11.5, c: const Color(0xFF4B5563)), hint: 'Branch', label: 'Branch'),
    ]);
    if (!d.showVehicle) return bill;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: bill), const SizedBox(width: 14), Expanded(child: veh)]);
  }

  Widget _th(String t, {bool right = false}) => Text(t, textAlign: right ? TextAlign.end : TextAlign.start, style: _t(10, c: Colors.white, w: FontWeight.w600, ls: 1));

  Widget _tableHead() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    decoration: BoxDecoration(color: d.accent, borderRadius: const BorderRadius.vertical(top: Radius.circular(6))),
    child: Row(
      children: [
        SizedBox(width: 26, child: _th('#')),
        Expanded(child: _th('DESCRIPTION')),
        SizedBox(width: 70, child: _th('QTY', right: true)),
        SizedBox(width: 104, child: _th('UNIT PRICE', right: true)),
        SizedBox(width: 108, child: _th('AMOUNT', right: true)),
        if (_ed) const SizedBox(width: 74),
      ],
    ),
  );

  Widget _readRow(int i, _PLine l) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
    decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFECEEF3)))),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 26, child: Text('${i + 1}', style: _t(12, c: const Color(0xFF9CA3AF)))),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l.title, style: _t(12.5, w: FontWeight.w600)),
              if (l.desc.trim().isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(l.desc, style: _t(11, c: _muted, h: 1.45))),
            ],
          ),
        ),
        SizedBox(width: 70, child: Text('${_num(l.qty)}${l.unit.isEmpty ? '' : ' ${l.unit}'}', textAlign: TextAlign.end, style: _t(12.5))),
        SizedBox(width: 104, child: Text(Fmt.egp(l.price), textAlign: TextAlign.end, style: _m(12))),
        SizedBox(width: 108, child: Text(Fmt.egp(l.amount), textAlign: TextAlign.end, style: _m(12, w: FontWeight.w600))),
      ],
    ),
  );

  Widget _miniBtn(IconData icon, String tip, VoidCallback onTap, {Color? color}) => Tooltip(
    message: tr(tip),
    child: InkWell(
      borderRadius: BorderRadius.circular(5),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(4), child: Icon(icon, size: 13, color: color ?? const Color(0xFF9CA3AF))),
    ),
  );

  Widget _editRow(int i, _LineEd l) {
    final st = s!;
    const numFmt = <TextInputFormatter>[];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFFECEEF3)))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 26, child: Padding(padding: const EdgeInsets.only(top: 5), child: Text('${i + 1}', style: _t(12, c: const Color(0xFF9CA3AF))))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PaperInput(controller: l.title, style: _t(12.5, w: FontWeight.w600), hint: 'Item or service', accent: d.accent, onChanged: (_) => st.refresh()),
                _PaperInput(controller: l.desc, style: _t(11, c: _muted, h: 1.45), hint: 'Description (optional)', multiline: true, accent: d.accent, onChanged: (_) => st.refresh()),
              ],
            ),
          ),
          SizedBox(
            width: 70,
            child: _PaperInput(
              controller: l.qty,
              style: _t(12.5),
              align: TextAlign.end,
              hint: '1',
              accent: d.accent,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')), ...numFmt],
              onChanged: (_) => st.refresh(),
            ),
          ),
          SizedBox(
            width: 104,
            child: _PaperInput(
              controller: l.price,
              style: _m(12),
              align: TextAlign.end,
              hint: '0',
              accent: d.accent,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              onChanged: (_) => st.refresh(),
            ),
          ),
          SizedBox(width: 108, child: Padding(padding: const EdgeInsetsDirectional.only(top: 6, end: 4), child: Text(Fmt.egp(l.amount), textAlign: TextAlign.end, style: _m(12, w: FontWeight.w600)))),
          SizedBox(
            width: 74,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _miniBtn(LucideIcons.arrowUp, 'Move up', () => st.moveLine(i, -1)),
                _miniBtn(LucideIcons.copy, 'Duplicate', () => st.dupLine(i)),
                _miniBtn(LucideIcons.trash2, 'Remove', () => st.removeLine(i), color: AppColors.crimson),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _table() {
    final studio = s;
    return Column(
      children: [
        _tableHead(),
        if (studio != null) ...[
          for (var i = 0; i < studio._lines.length; i++) _editRow(i, studio._lines[i]),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => studio.addLine(),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), border: Border.all(color: d.accent.withValues(alpha: 0.35))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [Icon(LucideIcons.plus, size: 14, color: d.accent), const SizedBox(width: 8), Text('Add line', style: _t(12, c: d.accent, w: FontWeight.w600))],
                ),
              ),
            ),
          ),
        ] else
          for (var i = 0; i < d.lines.length; i++) _readRow(i, d.lines[i]),
      ],
    );
  }

  Widget _tr(String k, String v, {bool bold = false, Color? color, Widget? mid}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
    child: Row(
      children: [
        Text(k, style: _t(12.5, c: color ?? const Color(0xFF4B5563), w: bold ? FontWeight.w700 : FontWeight.w400)),
        if (mid != null) ...[const SizedBox(width: 8), Expanded(child: mid)] else const Spacer(),
        Text(v, style: _m(12.5, c: color ?? _inkC, w: bold ? FontWeight.w700 : FontWeight.w600)),
      ],
    ),
  );

  Widget _discountMid() {
    final st = s!;
    Widget tog(String key, String label) {
      final on = st._discType == key;
      return InkWell(
        borderRadius: BorderRadius.circular(5),
        onTap: () => st.setDiscType(key),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(color: on ? d.accent : Colors.transparent, borderRadius: BorderRadius.circular(5), border: Border.all(color: on ? d.accent : _rule)),
          child: Text(label, style: _t(10, c: on ? Colors.white : _muted, w: FontWeight.w600)),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        tog('percent', '%'),
        const SizedBox(width: 4),
        tog('amount', 'EGP'),
        const SizedBox(width: 6),
        SizedBox(
          width: 58,
          child: _PaperInput(
            controller: st.c('discount'),
            style: _m(12),
            align: TextAlign.end,
            hint: '0',
            accent: d.accent,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            onChanged: (_) => st.refresh(),
          ),
        ),
      ],
    );
  }

  Widget _taxMid() {
    final st = s!;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        SizedBox(
          width: 46,
          child: _PaperInput(
            controller: st.c('tax'),
            style: _m(12),
            align: TextAlign.end,
            hint: '0',
            accent: d.accent,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            onChanged: (_) => st.refresh(),
          ),
        ),
        Text('%', style: _t(12, c: _muted)),
      ],
    );
  }

  Widget _totals() {
    final rows = <Widget>[
      _tr('Subtotal', Fmt.egp(d.subtotal)),
      if (_ed) _tr('Discount', '- ${Fmt.egp(d.discountAmount)}', mid: _discountMid()) else if (d.discountAmount > 0) _tr(d.discountType == 'percent' ? 'Discount (${_num(d.discountValue)}%)' : 'Discount', '- ${Fmt.egp(d.discountAmount)}'),
      if (_ed) _tr('VAT', Fmt.egp(d.tax), mid: _taxMid()) else if (d.taxRate > 0) _tr('VAT (${_num(d.taxRate)}%)', Fmt.egp(d.tax)),
    ];
    return SizedBox(
      width: 320,
      child: Column(
        children: [
          ...rows,
          Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            decoration: BoxDecoration(color: d.accent, borderRadius: BorderRadius.circular(6)),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: _tr('Total', Fmt.egp(d.total), bold: true, color: Colors.white),
            ),
          ),
          if (d.paid > 0) _tr('Paid', '- ${Fmt.egp(d.paid)}'),
          if (d.paid > 0 || d.state == 'pending' || d.state == 'overdue' || d.state == 'partial')
            Container(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: _rule))),
              child: _tr('Balance due', Fmt.egp(d.balance), bold: true),
            ),
        ],
      ),
    );
  }

  Widget _labelText(String label, String key, String text, String hint) {
    if (!_ed && text.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: _t(9.5, c: d.accent, w: FontWeight.w700, ls: 1.4)),
          const SizedBox(height: 5),
          _field(key, text, _t(11.5, c: const Color(0xFF4B5563), h: 1.6), hint: hint, multi: true),
        ],
      ),
    );
  }

  Widget _stamp() {
    String? label;
    Color color = const Color(0xFF6B7280);
    if (d.state == 'paid') {
      label = 'PAID';
      color = const Color(0xFF15803D);
    } else if (d.state == 'void') {
      label = 'VOID';
      color = const Color(0xFFB91C1C);
    } else if (d.state == 'draft') {
      label = 'DRAFT';
    }
    if (label == null) return const SizedBox.shrink();
    return PositionedDirectional(
      end: 70,
      top: 230,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: -0.25,
          child: Opacity(
            opacity: 0.16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: color, width: 4)),
              child: Text(label, style: _h(34, c: color, ls: 4)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _paperW,
      constraints: const BoxConstraints(minHeight: _paperMinH),
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(48, 44, 48, 34),
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _header(),
              Container(height: 3, margin: const EdgeInsets.symmetric(vertical: 18), decoration: BoxDecoration(color: d.accent, borderRadius: BorderRadius.circular(2))),
              _parties(),
              const SizedBox(height: 20),
              _table(),
              const SizedBox(height: 16),
              Align(alignment: AlignmentDirectional.centerEnd, child: _totals()),
              const SizedBox(height: 22),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _labelText('PAYMENT DETAILS', 'pay', d.payInstr, 'Bank account, InstaPay address, wallet number…'),
                        _labelText('NOTES', 'notes', d.notes, 'Notes for the customer'),
                      ],
                    ),
                  ),
                  const SizedBox(width: 28),
                  Expanded(child: _labelText('TERMS & CONDITIONS', 'terms', d.terms, 'Payment terms, warranty…')),
                ],
              ),
              if (d.showSignatures) ...[
                const SizedBox(height: 30),
                Row(
                  children: [
                    for (final t in const ['Authorized signature', 'Customer signature']) ...[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(height: 1, color: const Color(0xFFCBD0D8)),
                            const SizedBox(height: 6),
                            Text(t, style: _t(10.5, c: const Color(0xFF9CA3AF))),
                          ],
                        ),
                      ),
                      if (t.startsWith('Auth')) const SizedBox(width: 40),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: 24),
              Container(
                padding: const EdgeInsets.only(top: 12),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: d.accent, width: 3))),
                child: Center(child: SizedBox(width: 420, child: _field('footer', d.footer, _t(11, c: _muted), align: TextAlign.center, hint: 'Footer message'))),
              ),
            ],
          ),
          _stamp(),
        ],
      ),
    );
  }
}

// ───────────────────────── Invoice Studio (editor) ─────────────────────────
class _Tot {
  const _Tot(this.sub, this.disc, this.taxable, this.rate, this.tax, this.total);
  final double sub;
  final double disc;
  final double taxable;
  final double rate;
  final double tax;
  final double total;
}

class _LineEd {
  _LineEd({String title = '', String desc = '', double qty = 1, double price = 0, this.kind = 'service', this.productId = '', this.unit = ''})
      : title = TextEditingController(text: title),
        desc = TextEditingController(text: desc),
        qty = TextEditingController(text: _num(qty)),
        price = TextEditingController(text: price == 0 ? '' : _num(price));

  factory _LineEd.from(AppInvoiceLine l) => _LineEd(title: l.title, desc: l.description, qty: l.qty, price: l.unitPrice, kind: l.kind, productId: l.productId, unit: l.unit);

  final TextEditingController title;
  final TextEditingController desc;
  final TextEditingController qty;
  final TextEditingController price;
  String kind;
  String productId;
  String unit;

  double get q => _parseD(qty.text);
  double get p => _parseD(price.text);
  double get amount => _r2((q <= 0 ? 1 : q) * p);
  bool get blank => title.text.trim().isEmpty && p == 0;

  AppInvoiceLine toLine() => AppInvoiceLine(
    title: title.text.trim(),
    description: desc.text.trim(),
    qty: q <= 0 ? 1 : q,
    unitPrice: p,
    kind: kind,
    productId: productId,
    unit: unit,
  );

  void dispose() {
    title.dispose();
    desc.dispose();
    qty.dispose();
    price.dispose();
  }
}

class _InvoiceStudio extends ConsumerStatefulWidget {
  const _InvoiceStudio({required this.host, this.edit, this.duplicate, this.jobId});
  final BuildContext host;
  final AppInvoice? edit;
  final AppInvoice? duplicate;
  final String? jobId;

  @override
  ConsumerState<_InvoiceStudio> createState() => _StudioState();
}

class _StudioState extends ConsumerState<_InvoiceStudio> {
  final Map<String, TextEditingController> _c = {};
  TextEditingController c(String k) => _c.putIfAbsent(k, () => TextEditingController());

  final List<_LineEd> _lines = [];
  String _customerId = '';
  String _vehicleId = '';
  String _jobId = '';
  String _jobCode = '';
  String _bookingId = '';
  late DateTime _issue;
  late DateTime _due;
  String _discType = 'percent';
  Color _accent = const Color(0xFF1F2937);
  bool _showLogo = true;
  bool _showVeh = true;
  bool _showSig = true;
  bool _deduct = false;
  bool _numberTouched = false;
  bool _saving = false;
  String? _err;
  String _source = 'blank';
  String _mobileTab = 'form';
  String _logoUrl = '';

  bool get _isEdit => widget.edit != null;

  AppInvoiceSettings get _settings => ref.read(invoiceSettingsProvider).asData?.value ?? const AppInvoiceSettings();
  AppMerchant? get _merchant => ref.read(merchantProvider).asData?.value;

  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _logoUrl = _merchant?.logoUrl ?? '';
    final src = widget.edit ?? widget.duplicate;
    if (src != null) {
      _seedFromInvoice(src, duplicate: widget.edit == null);
    } else {
      _seedBlank();
      final id = widget.jobId;
      if (id != null) {
        final jobs = ref.read(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];
        for (final j in jobs) {
          if (j.id == id) _applyJob(j);
        }
      }
    }
  }

  @override
  void dispose() {
    for (final x in _c.values) {
      x.dispose();
    }
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  String _nextNumber(List<AppInvoice> invs, String prefix) {
    var mx = 0;
    for (final i in invs) {
      mx = math.max(mx, _codeNum(i.number));
    }
    return '$prefix-${(mx + 1).toString().padLeft(4, '0')}';
  }

  void _seedSeller(Map<String, String> sd) {
    c('sName').text = sd['name'] ?? '';
    c('sTag').text = sd['tagline'] ?? '';
    c('sAddr').text = sd['address'] ?? '';
    c('sPhone').text = sd['phone'] ?? '';
    c('sEmail').text = sd['email'] ?? '';
    c('sWeb').text = sd['website'] ?? '';
    c('sTax').text = sd['taxId'] ?? '';
    c('sReg').text = sd['regNo'] ?? '';
  }

  void _seedBlank() {
    final st = _settings;
    final invs = ref.read(invoicesProvider).asData?.value ?? const <AppInvoice>[];
    _seedSeller(_sellerDefaults(st, _merchant));
    c('title').text = 'INVOICE';
    c('number').text = _nextNumber(invs, st.prefix);
    c('tax').text = _num(st.taxRate);
    c('notes').text = st.notes;
    c('terms').text = st.terms;
    c('pay').text = st.paymentInstructions;
    c('footer').text = st.footer;
    _issue = _day(DateTime.now());
    _due = _issue.add(Duration(days: st.dueDays));
    _accent = _accentOf('', st);
    _showLogo = st.showLogo;
    _showSig = st.showSignatures;
    _lines.add(_LineEd());
  }

  void _seedFromInvoice(AppInvoice i, {required bool duplicate}) {
    final st = _settings;
    final invs = ref.read(invoicesProvider).asData?.value ?? const <AppInvoice>[];
    _seedSeller(_sellerOf(i, st, _merchant));
    c('title').text = i.title;
    c('number').text = duplicate ? _nextNumber(invs, st.prefix) : i.number;
    _numberTouched = !duplicate;
    c('cName').text = i.customerName;
    c('cPhone').text = i.customerPhone;
    c('cEmail').text = i.customerEmail;
    c('cAddr').text = i.customerAddress;
    c('cTax').text = i.customerTaxId;
    c('vLabel').text = i.vehicleLabel;
    c('vPlate').text = i.plate;
    c('vKm').text = i.mileage > 0 ? '${i.mileage}' : '';
    c('branch').text = i.branch;
    c('discount').text = i.discountValue > 0 ? _num(i.discountValue) : '';
    c('tax').text = _num(i.taxRate);
    c('notes').text = i.notes;
    c('terms').text = i.terms;
    c('pay').text = i.paymentInstructions;
    c('footer').text = i.footer;
    _customerId = i.customerId;
    _vehicleId = i.vehicleId;
    if (!duplicate) {
      _jobId = i.jobOrderId;
      _jobCode = i.jobOrderCode;
      _bookingId = i.bookingId;
    }
    _discType = i.discountType;
    _issue = duplicate ? _day(DateTime.now()) : _day(i.issuedAt);
    _due = duplicate ? _issue.add(Duration(days: st.dueDays)) : (i.dueAt > 0 ? _day(_dt(i.dueAt)) : _issue.add(Duration(days: st.dueDays)));
    _accent = _accentOf(i.accent, st);
    _showLogo = i.showLogo;
    _showVeh = i.showVehicle;
    _showSig = i.showSignatures;
    _deduct = i.deductStock;
    for (final l in i.lines) {
      _lines.add(_LineEd.from(l));
    }
    if (_lines.isEmpty) _lines.add(_LineEd(title: 'Services', price: i.total));
  }

  // ── Kaynaklardan doldurma ──
  void _applyCustomer(AppCustomer cu) {
    setState(() {
      _customerId = cu.id;
      c('cName').text = cu.name;
      c('cPhone').text = cu.phone;
      c('cEmail').text = cu.email;
      c('custSearch').clear();
      _vehicleId = '';
    });
  }

  void _applyVehicle(AppVehicle v) {
    setState(() {
      _vehicleId = v.id;
      c('vLabel').text = v.title;
      c('vPlate').text = v.plate;
      c('vKm').text = v.mileage > 0 ? '${v.mileage}' : '';
    });
  }

  void _applyJob(AppJobOrder j) {
    final plan = buildJobInvoicePlan(
      job: j,
      settings: _settings,
      merchant: _merchant,
      customers: ref.read(allCustomersProvider).asData?.value ?? const <AppCustomer>[],
      products: ref.read(inventoryProvider).asData?.value ?? const <AppProduct>[],
    );
    setState(() {
      _source = 'job';
      _jobId = j.id;
      _jobCode = j.code;
      _bookingId = j.bookingId;
      _customerId = j.ownerId;
      c('cName').text = plan.customerName;
      c('cPhone').text = plan.customerPhone;
      c('cEmail').text = plan.customerEmail;
      _vehicleId = j.vehicleId;
      c('vLabel').text = j.vehicleLabel;
      c('vPlate').text = j.plate;
      c('vKm').text = j.mileageIn > 0 ? '${j.mileageIn}' : '';
      c('branch').text = j.branch;
      _deduct = false; // parçalar iş emrine eklenirken stoktan zaten düşüldü
      for (final l in _lines) {
        l.dispose();
      }
      _lines.clear();
      for (final l in plan.lines) {
        _lines.add(_LineEd.from(l));
      }
      if (_lines.isEmpty) _lines.add(_LineEd());
    });
  }

  void _applyAppt(AppAppointment a) {
    final customers = ref.read(allCustomersProvider).asData?.value ?? const <AppCustomer>[];
    AppCustomer? cu;
    for (final x in customers) {
      if (x.id == a.customerId) cu = x;
    }
    setState(() {
      _source = 'appt';
      _bookingId = a.id;
      _jobId = '';
      _jobCode = '';
      _customerId = a.customerId;
      c('cName').text = cu?.name ?? a.customerName;
      c('cPhone').text = cu?.phone ?? a.customerPhone;
      c('cEmail').text = cu?.email ?? '';
      _vehicleId = a.vehicleId;
      c('vLabel').text = a.vehicleLabel;
      c('vPlate').text = a.plate;
      c('branch').text = a.branch;
      if (a.notes.trim().isNotEmpty) c('notes').text = a.notes;
      for (final l in _lines) {
        l.dispose();
      }
      _lines.clear();
      _lines.add(_LineEd(title: a.service, price: a.price));
    });
  }

  // ── Kalemler ──
  void addLine({String title = '', double price = 0, double qty = 1, String kind = 'service', String productId = '', String unit = '', String desc = ''}) {
    setState(() {
      if (_lines.length == 1 && _lines.first.blank && title.isNotEmpty) {
        _lines.first.dispose();
        _lines.clear();
      }
      _lines.add(_LineEd(title: title, price: price, qty: qty, kind: kind, productId: productId, unit: unit, desc: desc));
    });
  }

  void removeLine(int i) {
    setState(() {
      _lines[i].dispose();
      _lines.removeAt(i);
      if (_lines.isEmpty) _lines.add(_LineEd());
    });
  }

  void dupLine(int i) {
    final l = _lines[i];
    setState(() => _lines.insert(i + 1, _LineEd(title: l.title.text, desc: l.desc.text, qty: l.q <= 0 ? 1 : l.q, price: l.p, kind: l.kind, productId: l.productId, unit: l.unit)));
  }

  void moveLine(int i, int dir) {
    final j = i + dir;
    if (j < 0 || j >= _lines.length) return;
    setState(() {
      final l = _lines.removeAt(i);
      _lines.insert(j, l);
    });
  }

  void setDiscType(String t) => setState(() => _discType = t);

  Future<void> pickDate(bool due) async {
    final init = due ? _due : _issue;
    final d = await showDatePicker(context: context, initialDate: init, firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d == null || !mounted) return;
    setState(() {
      if (due) {
        _due = _day(d);
      } else {
        _issue = _day(d);
        if (_due.isBefore(_issue)) _due = _issue;
      }
    });
  }

  // ── Hesap ──
  _Tot _tot() {
    var sub = 0.0;
    for (final l in _lines) {
      if (l.blank) continue;
      sub += l.amount;
    }
    sub = _r2(sub);
    final dv = _parseD(c('discount').text);
    var disc = _discType == 'percent' ? sub * math.min(dv, 100) / 100 : math.min(dv, sub);
    disc = _r2(disc);
    final taxable = _r2(sub - disc);
    final rate = _parseD(c('tax').text);
    final tax = _r2(taxable * rate / 100);
    return _Tot(sub, disc, taxable, rate, tax, _r2(taxable + tax));
  }

  Map<String, String> _seller() => <String, String>{
    'name': c('sName').text.trim(),
    'tagline': c('sTag').text.trim(),
    'address': c('sAddr').text.trim(),
    'phone': c('sPhone').text.trim(),
    'email': c('sEmail').text.trim(),
    'website': c('sWeb').text.trim(),
    'taxId': c('sTax').text.trim(),
    'regNo': c('sReg').text.trim(),
  };

  _PaperData _paper(_Tot t, String stateKey) {
    final lines = [
      for (final l in _lines)
        if (!l.blank) _PLine(l.title.text.trim(), l.desc.text.trim(), l.q <= 0 ? 1 : l.q, l.unit, l.p, l.amount),
    ];
    return _PaperData(
      title: c('title').text.trim().isEmpty ? 'INVOICE' : c('title').text.trim(),
      number: c('number').text.trim(),
      issued: _issue,
      due: _due,
      state: stateKey,
      seller: _seller(),
      logoUrl: _logoUrl,
      billName: c('cName').text,
      billPhone: c('cPhone').text,
      billEmail: c('cEmail').text,
      billAddress: c('cAddr').text,
      billTax: c('cTax').text,
      vehicle: c('vLabel').text,
      plate: c('vPlate').text,
      mileage: c('vKm').text,
      jobCode: _jobCode,
      branch: c('branch').text,
      lines: lines,
      subtotal: t.sub,
      discountType: _discType,
      discountValue: _parseD(c('discount').text),
      discountAmount: t.disc,
      taxRate: t.rate,
      tax: t.tax,
      total: t.total,
      paid: widget.edit?.amountPaid ?? 0,
      notes: c('notes').text,
      terms: c('terms').text,
      payInstr: c('pay').text,
      footer: c('footer').text,
      accent: _accent,
      showLogo: _showLogo,
      showVehicle: _showVeh,
      showSignatures: _showSig,
    );
  }

  Map<String, Object?> _toMap(String status, _Tot t) => <String, Object?>{
    'status': status,
    'title': c('title').text.trim().isEmpty ? 'INVOICE' : c('title').text.trim(),
    'customerId': _customerId,
    'customerName': c('cName').text.trim(),
    'customerPhone': c('cPhone').text.trim(),
    'customerEmail': c('cEmail').text.trim(),
    'customerAddress': c('cAddr').text.trim(),
    'customerTaxId': c('cTax').text.trim(),
    'vehicleId': _vehicleId,
    'vehicleLabel': c('vLabel').text.trim(),
    'plate': c('vPlate').text.trim(),
    'mileage': int.tryParse(c('vKm').text.trim()) ?? 0,
    'jobOrderId': _jobId,
    'jobOrderCode': _jobCode,
    'bookingId': _bookingId,
    'branch': c('branch').text.trim(),
    'issuedAt': _issue.millisecondsSinceEpoch,
    'dueAt': _due.millisecondsSinceEpoch,
    'lines': [for (final l in _lines) if (!l.blank) l.toLine().toMap()],
    'discountType': _discType,
    'discountValue': _parseD(c('discount').text),
    'taxRate': t.rate,
    'subtotal': t.sub,
    'discountAmount': t.disc,
    'tax': t.tax,
    'total': t.total,
    'notes': c('notes').text.trim(),
    'terms': c('terms').text.trim(),
    'paymentInstructions': c('pay').text.trim(),
    'footer': c('footer').text.trim(),
    'seller': _seller(),
    'accent': _hex(_accent),
    'showLogo': _showLogo,
    'showVehicle': _showVeh,
    'showSignatures': _showSig,
    'deductStock': _deduct,
  };

  String? _validate(_Tot t, List<AppInvoice> invs) {
    if (c('cName').text.trim().isEmpty) return 'Add the customer name.';
    final valid = _lines.where((l) => !l.blank && l.title.text.trim().isNotEmpty).toList();
    if (valid.isEmpty) return 'Add at least one item with a title.';
    if (_lines.any((l) => !l.blank && l.title.text.trim().isEmpty)) return 'Every item needs a title (or remove the empty line).';
    if (t.total < 0) return 'The total cannot be negative.';
    final number = c('number').text.trim();
    if (number.isEmpty) return 'Invoice number is required.';
    if (invs.any((i) => i.number.toLowerCase() == number.toLowerCase() && i.id != widget.edit?.id)) {
      return 'Another invoice already uses $number.';
    }
    if (_due.isBefore(_issue)) return 'The due date cannot be before the issue date.';
    return null;
  }

  Future<void> _save({required bool issue}) async {
    if (_saving) return;
    final invs = ref.read(invoicesProvider).asData?.value ?? const <AppInvoice>[];
    final t = _tot();
    final err = _validate(t, invs);
    if (err != null) {
      setState(() => _err = err);
      return;
    }
    setState(() {
      _saving = true;
      _err = null;
    });
    final actions = ref.read(invoiceActionsProvider);
    final loyalty = _LoyaltySync(ref);
    final edit = widget.edit;
    final host = widget.host;
    try {
      var id = edit?.id ?? '';
      var number = c('number').text.trim();
      var status = edit?.status ?? (issue ? 'pending' : 'draft');
      if (edit != null && edit.status == 'draft' && issue) status = 'pending';

      if (edit == null) {
        final data = _toMap(status, t);
        if (status == 'pending') data['sentAt'] = _now();
        var mx = 0;
        for (final i in invs) {
          mx = math.max(mx, _codeNum(i.number));
        }
        final created = await actions.create(data, prefix: _settings.prefix, forcedNumber: _numberTouched ? number : '', existingMax: mx);
        id = created.id;
        number = created.number;
      } else {
        final data = _toMap(status, t);
        data['number'] = number;
        final paid = edit.amountPaid;
        if (status == 'paid' && paid < t.total - 0.005) {
          data['status'] = 'pending';
          data['paidAt'] = 0;
        } else if (status == 'pending' && t.total > 0 && paid >= t.total - 0.005) {
          data['status'] = 'paid';
        }
        if (edit.status == 'draft' && issue) data['sentAt'] = _now();
        await loyalty.baseline(id);
        await actions.update(id, data);
        // Toplam değiştiyse (ör. ödenen tutar artık toplamı aşıyor) kazanılan puan yeniden hesaplanır.
        await loyalty.run(id);
      }

      final finalStatus = edit == null ? status : (status == 'draft' ? 'draft' : status);
      var extra = '';
      if (_deduct && _jobId.isEmpty && finalStatus != 'draft' && !(edit?.stockDeducted ?? false)) {
        final tmp = AppInvoice(
          id: id,
          number: number,
          status: finalStatus,
          issuedAt: _issue,
          lines: [for (final l in _lines) if (!l.blank) l.toLine()],
        );
        final n = await _deductStock(ref, tmp);
        if (n > 0) extra = ' $n inventory item${n == 1 ? '' : 's'} deducted.';
      }

      if (!mounted) return;
      Navigator.of(context).pop();
      if (host.mounted) {
        Toast.show(
          host,
          title: edit == null ? (issue ? 'Invoice issued' : 'Draft saved') : 'Invoice updated',
          message: '$number · ${Fmt.egp(t.total)}.$extra',
        );
        if (edit == null) _showDetail(host, id);
      }
    } catch (e) {
      if (mounted) setState(() => _err = 'Could not save: ${e.toString().replaceFirst('Bad state: ', '')}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveAsDefault() async {
    try {
      final s = _seller();
      await ref.read(invoiceActionsProvider).saveSettings(<String, Object?>{
        'name': s['name'],
        'tagline': s['tagline'],
        'address': s['address'],
        'phone': s['phone'],
        'email': s['email'],
        'website': s['website'],
        'taxId': s['taxId'],
        'commercialReg': s['regNo'],
        'accent': _hex(_accent),
        'showLogo': _showLogo,
        'showSignatures': _showSig,
      });
      if (mounted) Toast.show(context, title: 'Saved as default', message: 'New invoices will use these business details.');
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not save', message: '$e', tone: StatusTone.warning);
    }
  }

  // ───────── UI ─────────
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = math.min(1440.0, size.width - 24);
    final h = size.height - 24;
    final wide = w >= 1040;
    final t = _tot();
    final edit = widget.edit;
    final stateKey = edit?.state ?? 'draft';
    final data = _paper(t, stateKey);

    final head = Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 14),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.hairline))),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: _red.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(13)),
            child: const Icon(LucideIcons.fileText, size: 18, color: _red),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_isEdit ? 'Edit ${edit!.number}' : (widget.duplicate != null ? 'Duplicate invoice' : 'New invoice'), style: _outfit(18)),
                Text('Edit on the paper or in the panel. Everything updates live.', maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11, c: AppColors.textTertiary)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          if (w >= 760)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('TOTAL', style: _inter(8.5, c: AppColors.textTertiary, ls: 1.1)),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: t.total),
                    duration: const Duration(milliseconds: 400),
                    curve: _ease,
                    builder: (_, v, __) => Text(Fmt.egp(v), style: _mono(17, c: _red, w: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          if (!_isEdit || edit!.status == 'draft')
            _Btn(label: 'Save draft', icon: LucideIcons.edit2, color: AppColors.textSecondary, onTap: _saving ? null : () => _save(issue: false)),
          const SizedBox(width: 8),
          _Btn(
            label: _isEdit && edit!.status != 'draft' ? 'Save changes' : 'Save & issue',
            icon: LucideIcons.check,
            filled: true,
            onTap: _saving ? null : () => _save(issue: true),
          ),
          const SizedBox(width: 6),
          _Tap(
            radius: 12,
            onTap: _saving ? null : () => Navigator.of(context).pop(),
            child: const SizedBox(width: 36, height: 36, child: Icon(LucideIcons.x, size: 17, color: AppColors.textTertiary)),
          ),
        ],
      ),
    );

    final errBar = AnimatedSize(
      duration: _med,
      curve: _ease,
      alignment: Alignment.topCenter,
      child: _err == null
          ? const SizedBox(width: double.infinity)
          : Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        color: AppColors.crimson.withValues(alpha: 0.1),
        child: Row(
          children: [
            const Icon(LucideIcons.alertTriangle, size: 14, color: AppColors.crimson),
            const SizedBox(width: 10),
            Expanded(child: Text(_err!, style: _inter(12, c: AppColors.crimson))),
          ],
        ),
      ),
    );

    Widget paperView() => Container(
      color: const Color(0xFF0A0C11),
      child: LayoutBuilder(builder: (context, cc) {
        final avail = math.max(260.0, cc.maxWidth - 40);
        final scale = math.min(1.0, avail / _paperW);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          child: Center(
            child: Container(
              width: _paperW * scale,
              decoration: BoxDecoration(boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 40, offset: const Offset(0, 16))]),
              child: FittedBox(
                fit: BoxFit.fitWidth,
                alignment: Alignment.topCenter,
                child: SizedBox(width: _paperW, child: _Paper(d: data, s: this)),
              ),
            ),
          ),
        );
      }),
    );

    final form = SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
      child: _form(t),
    );

    Widget body;
    if (wide) {
      body = Row(
        children: [
          SizedBox(width: 440, child: form),
          Container(width: 1, color: AppColors.hairline),
          Expanded(child: paperView()),
        ],
      );
    } else {
      body = Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _Segmented(
                items: const ['form', 'paper'],
                labels: const {'form': 'Details', 'paper': 'Paper'},
                value: _mobileTab,
                itemWidth: 110,
                onChanged: (v) => setState(() => _mobileTab = v),
              ),
            ),
          ),
          Expanded(child: _mobileTab == 'form' ? form : paperView()),
        ],
      );
    }

    return Center(
      child: SizedBox(
        width: w,
        height: h,
        child: Material(
          color: _surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28), side: const BorderSide(color: AppColors.hairline)),
          child: Column(children: [head, errBar, Expanded(child: body)]),
        ),
      ),
    );
  }

  Widget _form(_Tot t) {
    final invs = ref.watch(invoicesProvider).asData?.value ?? const <AppInvoice>[];
    final st = ref.watch(invoiceSettingsProvider).asData?.value ?? const AppInvoiceSettings();
    final customers = ref.watch(customersProvider).asData?.value ?? const <AppCustomer>[];
    final vehicles = ref.watch(vehiclesProvider).asData?.value ?? const <AppVehicle>[];
    final products = ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[];

    final custQ = c('custSearch').text.trim().toLowerCase();
    final custMatches = custQ.isEmpty
        ? const <AppCustomer>[]
        : customers.where((x) => x.name.toLowerCase().contains(custQ) || x.phone.contains(custQ)).take(5).toList();
    final ownerVehicles = _customerId.isEmpty ? const <AppVehicle>[] : vehicles.where((v) => v.ownerId == _customerId).toList();

    final itemQ = c('itemSearch').text.trim().toLowerCase();
    final itemMatches = itemQ.isEmpty
        ? const <AppProduct>[]
        : products.where((p) => p.active && (p.name.toLowerCase().contains(itemQ) || p.sku.toLowerCase().contains(itemQ))).take(5).toList();

    // Sık kullanılan kalemler (geçmiş faturalardan)
    final freq = <String, int>{};
    final last = <String, double>{};
    for (final i in invs) {
      for (final l in i.lines) {
        final k = l.title.trim();
        if (k.isEmpty || l.productId.isNotEmpty) continue;
        freq[k] = (freq[k] ?? 0) + 1;
        last[k] = l.unitPrice;
      }
    }
    final popular = (freq.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(8).map((e) => e.key).toList();

    final dueDays = _due.difference(_issue).inDays;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!_isEdit && widget.duplicate == null) _sourcePanel(),
        _Panel(
          title: 'Customer',
          icon: LucideIcons.user,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Field(controller: c('custSearch'), hint: 'Search your customers by name or phone', icon: LucideIcons.search, onChanged: (_) => refresh()),
              AnimatedSize(
                duration: _med,
                curve: _ease,
                alignment: Alignment.topCenter,
                child: custMatches.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    children: [
                      for (final cu in custMatches)
                        _PickTile(
                          title: cu.name,
                          subtitle: [if (cu.phone.isNotEmpty) prettyPhone(cu.phone), cu.tier].join('  ·  '),
                          icon: LucideIcons.user,
                          color: _red,
                          selected: _customerId == cu.id,
                          onTap: () => _applyCustomer(cu),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const _Label('Name'),
              _Field(controller: c('cName'), hint: 'Customer name', icon: LucideIcons.user, onChanged: (_) => refresh()),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const _Label('Phone'), _Field(controller: c('cPhone'), hint: '+20…', icon: LucideIcons.phone, onChanged: (_) => refresh())])),
                  const SizedBox(width: 10),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const _Label('Email'), _Field(controller: c('cEmail'), hint: 'name@mail.com', icon: LucideIcons.mail, onChanged: (_) => refresh())])),
                ],
              ),
              const SizedBox(height: 10),
              const _Label('Address'),
              _Field(controller: c('cAddr'), hint: 'Billing address (optional)', icon: LucideIcons.mapPin, maxLines: 2, onChanged: (_) => refresh()),
              const SizedBox(height: 10),
              const _Label('Customer tax ID'),
              _Field(controller: c('cTax'), hint: 'For company customers (optional)', icon: LucideIcons.hash, onChanged: (_) => refresh()),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Vehicle & job',
          icon: LucideIcons.car,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (ownerVehicles.isNotEmpty) ...[
                const _Label('Customer vehicles'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [for (final v in ownerVehicles) _PickChip(label: '${v.name}${v.plate.isEmpty ? '' : ' · ${v.plate}'}', icon: LucideIcons.car, selected: _vehicleId == v.id, onTap: () => _applyVehicle(v))],
                ),
                const SizedBox(height: 12),
              ],
              const _Label('Vehicle'),
              _Field(controller: c('vLabel'), hint: 'e.g. Audi A5 2025', icon: LucideIcons.car, onChanged: (_) => refresh()),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const _Label('Plate'), _Field(controller: c('vPlate'), hint: 'EGY 9999', icon: LucideIcons.shieldCheck, onChanged: (_) => refresh())])),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const _Label('Odometer'),
                        _Field(controller: c('vKm'), hint: '0', icon: LucideIcons.gauge, suffix: 'km', keyboard: TextInputType.number, formatters: [FilteringTextInputFormatter.digitsOnly], onChanged: (_) => refresh()),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const _Label('Branch'),
              _Field(controller: c('branch'), hint: 'Which branch served the vehicle?', icon: LucideIcons.building2, onChanged: (_) => refresh()),
              if (_jobCode.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    _Badge(label: 'Linked to $_jobCode', color: AppColors.cyan, icon: LucideIcons.wrench),
                    const SizedBox(width: 8),
                    _MiniLink('Unlink', () => setState(() {
                      _jobId = '';
                      _jobCode = '';
                    })),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Document',
          icon: LucideIcons.fileText,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const _Label('Invoice number'),
                            const Spacer(),
                            if (!_isEdit && _numberTouched)
                              _MiniLink('Auto', () => setState(() {
                                _numberTouched = false;
                                c('number').text = _nextNumber(invs, st.prefix);
                              }), icon: LucideIcons.rotateCcw),
                          ],
                        ),
                        _Field(controller: c('number'), hint: 'INV-0001', icon: LucideIcons.hash, onChanged: (_) {
                          _numberTouched = true;
                          refresh();
                        }),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const _Label('Title'), _Field(controller: c('title'), hint: 'INVOICE', onChanged: (_) => refresh())])),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _DateTile(label: 'Issue date', value: Fmt.date(_issue), onTap: () => pickDate(false))),
                  const SizedBox(width: 10),
                  Expanded(child: _DateTile(label: 'Due date', value: Fmt.date(_due), onTap: () => pickDate(true))),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final d in const [0, 7, 14, 30, 60])
                    _PickChip(label: d == 0 ? 'Due on receipt' : 'Net $d', selected: dueDays == d, onTap: () => setState(() => _due = _issue.add(Duration(days: d)))),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Items',
          icon: LucideIcons.package,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Edit quantities, prices and descriptions directly on the paper.', style: _inter(11, c: AppColors.textTertiary, h: 1.4)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Btn(label: 'Service line', icon: LucideIcons.plus, onTap: () => addLine()),
                  _Btn(label: 'Labor', icon: LucideIcons.wrench, color: AppColors.cyan, onTap: () => addLine(title: 'Labor', kind: 'labor')),
                ],
              ),
              const SizedBox(height: 12),
              const _Label('Add from inventory'),
              _Field(controller: c('itemSearch'), hint: 'Search parts by name or SKU', icon: LucideIcons.search, onChanged: (_) => refresh()),
              AnimatedSize(
                duration: _med,
                curve: _ease,
                alignment: Alignment.topCenter,
                child: itemMatches.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Column(
                    children: [
                      for (final p in itemMatches)
                        _PickTile(
                          title: p.name,
                          subtitle: '${Fmt.egp(p.sellPrice)}  ·  ${_num(p.stock)} ${p.unit} in stock',
                          icon: LucideIcons.package,
                          color: AppColors.jade,
                          selected: false,
                          onTap: () {
                            c('itemSearch').clear();
                            addLine(title: p.name, price: p.sellPrice, kind: 'part', productId: p.id, unit: p.unit, desc: p.sku);
                          },
                        ),
                    ],
                  ),
                ),
              ),
              if (popular.isNotEmpty) ...[
                const SizedBox(height: 14),
                const _Label('Frequently invoiced'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [for (final p in popular) _PickChip(label: p, icon: LucideIcons.plus, selected: false, onTap: () => addLine(title: p, price: last[p] ?? 0))],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Pricing',
          icon: LucideIcons.wallet,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Label('Discount'),
              Row(
                children: [
                  _Segmented(
                    items: const ['percent', 'amount'],
                    labels: const {'percent': '%', 'amount': 'EGP'},
                    value: _discType,
                    itemWidth: 64,
                    onChanged: setDiscType,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Field(
                      controller: c('discount'),
                      hint: '0',
                      keyboard: const TextInputType.numberWithOptions(decimal: true),
                      formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                      onChanged: (_) => refresh(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const _Label('VAT rate'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in const [0, 5, 14])
                    _PickChip(label: r == 0 ? 'No VAT' : '$r%', selected: _parseD(c('tax').text) == r.toDouble(), onTap: () => setState(() => c('tax').text = '$r')),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.hairline)),
                child: Column(
                  children: [
                    _SumRow('Subtotal', Fmt.egp(t.sub)),
                    if (t.disc > 0) _SumRow('Discount', '- ${Fmt.egp(t.disc)}'),
                    if (t.rate > 0) _SumRow('VAT ${_num(t.rate)}%', Fmt.egp(t.tax)),
                    Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: AppColors.hairline),
                    _SumRow('Total', Fmt.egp(t.total), strong: true),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Payment details & notes',
          icon: LucideIcons.creditCard,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Label('Payment instructions'),
              _Field(controller: c('pay'), hint: 'Bank account, InstaPay address, wallet…', maxLines: 3, onChanged: (_) => refresh()),
              const SizedBox(height: 10),
              const _Label('Notes'),
              _Field(controller: c('notes'), hint: 'Visible to the customer', maxLines: 2, onChanged: (_) => refresh()),
              const SizedBox(height: 10),
              const _Label('Terms & conditions'),
              _Field(controller: c('terms'), hint: 'Payment terms, warranty…', maxLines: 3, onChanged: (_) => refresh()),
              const SizedBox(height: 10),
              const _Label('Footer'),
              _Field(controller: c('footer'), hint: 'Thank you for your business.', onChanged: (_) => refresh()),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Look & options',
          icon: LucideIcons.palette,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Label('Accent color'),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final v in _accentChoices)
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() => _accent = Color(v)),
                      child: AnimatedContainer(
                        duration: _fast,
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(v),
                          shape: BoxShape.circle,
                          border: Border.all(color: _accent.toARGB32Safe() == v ? Colors.white : Colors.transparent, width: 2.5),
                        ),
                        child: _accent.toARGB32Safe() == v ? const Icon(LucideIcons.check, size: 14, color: Colors.white) : null,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _SwitchRow(icon: LucideIcons.star, title: 'Show logo', subtitle: 'Your center logo (or initials) in the header', color: _red, value: _showLogo, onChanged: (v) => setState(() => _showLogo = v)),
              const SizedBox(height: 8),
              _SwitchRow(icon: LucideIcons.car, title: 'Vehicle block', subtitle: 'Plate, odometer and job order', color: AppColors.cyan, value: _showVeh, onChanged: (v) => setState(() => _showVeh = v)),
              const SizedBox(height: 8),
              _SwitchRow(icon: LucideIcons.edit2, title: 'Signature lines', subtitle: 'Authorized and customer signatures', color: AppColors.plasma, value: _showSig, onChanged: (v) => setState(() => _showSig = v)),
              const SizedBox(height: 8),
              _SwitchRow(
                icon: LucideIcons.package,
                title: 'Deduct inventory stock',
                subtitle: 'Parts from your inventory are deducted when the invoice is issued',
                color: AppColors.jade,
                value: _deduct,
                onChanged: (v) => setState(() => _deduct = v),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: Text('Business details are edited on the paper header and saved with this invoice.', style: _inter(10.5, c: AppColors.textTertiary, h: 1.4))),
                  const SizedBox(width: 10),
                  _Btn(label: 'Save as default', icon: LucideIcons.check, color: AppColors.textSecondary, onTap: _saveAsDefault),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sourcePanel() {
    final jobs = ref.watch(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];
    final appts = ref.watch(appointmentsProvider).asData?.value ?? const <AppAppointment>[];
    final invs = ref.watch(invoicesProvider).asData?.value ?? const <AppInvoice>[];
    final invJobs = <String>{for (final i in invs) if (i.jobOrderId.isNotEmpty && i.status != 'void') i.jobOrderId};
    final invAppts = <String>{for (final i in invs) if (i.bookingId.isNotEmpty && i.status != 'void') i.bookingId};

    int rank(String s) => s == 'delivered' ? 0 : (s == 'ready' ? 1 : 2);
    final openJobs = (jobs.where((j) => !invJobs.contains(j.id)).toList()
      ..sort((a, b) {
        final r = rank(a.stage).compareTo(rank(b.stage));
        return r != 0 ? r : b.createdAt.compareTo(a.createdAt);
      }))
        .take(8)
        .toList();
    final openAppts = (appts.where((a) => !invAppts.contains(a.id) && (a.status == 'completed' || a.status == 'confirmed')).toList()
      ..sort((a, b) => b.start.compareTo(a.start)))
        .take(8)
        .toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: _Panel(
        title: 'Start from',
        icon: LucideIcons.zap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Segmented(
              items: const ['blank', 'job', 'appt'],
              labels: const {'blank': 'Blank', 'job': 'Job order', 'appt': 'Appointment'},
              counts: {'job': openJobs.length, 'appt': openAppts.length},
              value: _source,
              itemWidth: 118,
              onChanged: (v) => setState(() => _source = v),
            ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.only(top: _source == 'blank' ? 0 : 12),
                child: _source == 'job'
                    ? (openJobs.isEmpty
                    ? Text('Every job order already has an invoice.', style: _inter(11.5, c: AppColors.textTertiary))
                    : Column(
                  children: [
                    for (final j in openJobs)
                      _PickTile(
                        title: '${j.code.isEmpty ? 'Job' : j.code}${j.plate.isEmpty ? '' : ' · ${j.plate}'}',
                        subtitle: [if (j.customerName.isNotEmpty) j.customerName, if (j.vehicleLabel.isNotEmpty) j.vehicleLabel, j.stage].join('  ·  '),
                        trailing: j.price > 0 ? Fmt.egp(j.price) : null,
                        icon: LucideIcons.wrench,
                        color: AppColors.cyan,
                        selected: _jobId == j.id,
                        onTap: () => _applyJob(j),
                      ),
                  ],
                ))
                    : (_source == 'appt'
                    ? (openAppts.isEmpty
                    ? Text('No confirmed or completed appointments waiting for an invoice.', style: _inter(11.5, c: AppColors.textTertiary))
                    : Column(
                  children: [
                    for (final a in openAppts)
                      _PickTile(
                        title: a.service,
                        subtitle: '${a.customerName}  ·  ${Fmt.date(a.start)}',
                        trailing: a.price > 0 ? Fmt.egp(a.price) : null,
                        icon: LucideIcons.calendar,
                        color: AppColors.plasma,
                        selected: _bookingId == a.id,
                        onTap: () => _applyAppt(a),
                      ),
                  ],
                ))
                    : const SizedBox(width: double.infinity)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

extension on Color {
  int toARGB32Safe() => (0xFF << 24) | ((r * 255).round() << 16) | ((g * 255).round() << 8) | (b * 255).round();
}

class _DateTile extends StatelessWidget {
  const _DateTile({required this.label, required this.value, required this.onTap});
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(label),
        Container(
          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(13), border: Border.all(color: AppColors.hairline)),
          child: _Tap(
            radius: 13,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(
                children: [
                  const Icon(LucideIcons.calendar, size: 14, color: AppColors.textTertiary),
                  const SizedBox(width: 9),
                  Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12.5, c: AppColors.textPrimary))),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SumRow extends StatelessWidget {
  const _SumRow(this.k, this.v, {this.strong = false});
  final String k;
  final String v;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(k, style: _inter(12, c: strong ? AppColors.textPrimary : AppColors.textTertiary, w: strong ? FontWeight.w600 : FontWeight.w400)),
          const Spacer(),
          Text(v, style: _mono(strong ? 14 : 12, c: strong ? _red : AppColors.textPrimary, w: strong ? FontWeight.w600 : FontWeight.w500)),
        ],
      ),
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({required this.title, required this.subtitle, required this.icon, required this.color, required this.selected, required this.onTap, this.trailing});
  final String title;
  final String subtitle;
  final String? trailing;
  final IconData icon;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedContainer(
        duration: _med,
        curve: _ease,
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.09) : Colors.white.withValues(alpha: 0.025),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? color.withValues(alpha: 0.55) : AppColors.hairline),
        ),
        child: _Tap(
          radius: 14,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                  child: Icon(icon, size: 14, color: color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12.5, c: AppColors.textPrimary, w: FontWeight.w500)),
                      const SizedBox(height: 2),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10.5, c: AppColors.textTertiary)),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), Text(trailing!, style: _mono(11, w: FontWeight.w600))],
                const SizedBox(width: 8),
                AnimatedScale(
                  scale: selected ? 1 : 0.4,
                  duration: _med,
                  curve: Curves.easeOutBack,
                  child: AnimatedOpacity(
                    opacity: selected ? 1 : 0,
                    duration: _fast,
                    child: Container(padding: const EdgeInsets.all(4), decoration: BoxDecoration(color: color, shape: BoxShape.circle), child: const Icon(LucideIcons.check, size: 11, color: _ink)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Detail drawer ─────────────────────────
class _InvoiceDrawer extends ConsumerStatefulWidget {
  const _InvoiceDrawer({required this.id, required this.host});
  final String id;
  final BuildContext host;

  @override
  ConsumerState<_InvoiceDrawer> createState() => _InvoiceDrawerState();
}

class _InvoiceDrawerState extends ConsumerState<_InvoiceDrawer> {
  AppInvoice? _last;
  String _tab = 'preview';

  final _amount = TextEditingController();
  final _ref = TextEditingController();
  final _note = TextEditingController();
  String _method = 'cash';
  DateTime _payDate = DateTime.now();
  String? _payErr;
  double _lastBalance = -1;
  // Çift tıklamada aynı ödemenin iki kez kaydedilmesini / iki kez silinmesini önler.
  bool _paying = false;
  final Set<String> _removing = <String>{};

  @override
  void dispose() {
    _amount.dispose();
    _ref.dispose();
    _note.dispose();
    super.dispose();
  }

  InvoiceActions get _a => ref.read(invoiceActionsProvider);

  Future<void> _pay(AppInvoice inv) async {
    if (_paying) return;
    final amt = _parseD(_amount.text);
    if (amt <= 0) {
      setState(() => _payErr = 'Enter an amount greater than zero.');
      return;
    }
    final now = DateTime.now();
    final at = _sameDay(_payDate, now) ? _now() : DateTime(_payDate.year, _payDate.month, _payDate.day, 12).millisecondsSinceEpoch;
    _paying = true;
    final loyalty = _LoyaltySync(ref);
    try {
      await loyalty.baseline(inv.id);
      await _a.addPayment(inv, amount: amt, method: _method, at: at, note: _note.text.trim(), reference: _ref.text.trim());
      // Puan VE müşteri harcaması (totalSpend) tek, idempotent senkronda (M-06): çekmece kapansa da tamamlanır.
      final pts = await loyalty.run(inv.id);
      if (!mounted) return;
      _ref.clear();
      _note.clear();
      if (!mounted) return;
      setState(() => _payErr = null);
      Toast.show(context, title: 'Payment recorded', message: '${inv.number} · ${Fmt.egp(amt)} via ${_mLabel(_method)}.${_pointsNote(pts)}');
    } catch (e) {
      if (mounted) setState(() => _payErr = e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      _paying = false;
    }
  }

  Future<void> _removePay(AppInvoice inv, AppInvoicePayment p) async {
    if (!_removing.add(p.id)) return;
    final loyalty = _LoyaltySync(ref);
    try {
      await loyalty.baseline(inv.id);
      final removed = await _a.removePayment(inv, p);
      if (!removed) return; // zaten silinmiş
      final pts = await loyalty.run(inv.id);
      if (mounted) Toast.show(context, title: 'Payment removed', message: '${Fmt.egp(p.amount)}.${_pointsNote(pts)}', tone: StatusTone.warning);
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not remove', message: '$e', tone: StatusTone.warning);
    } finally {
      _removing.remove(p.id);
    }
  }

  Future<void> _delete(AppInvoice inv) async {
    final host = widget.host;
    final actions = _a;
    Navigator.of(context).pop();
    try {
      await actions.delete(inv);
      if (host.mounted) Toast.show(host, title: 'Invoice deleted', message: inv.number, tone: StatusTone.warning);
    } catch (e) {
      if (host.mounted) Toast.show(host, title: 'Could not delete', message: '$e', tone: StatusTone.warning);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(invoicesProvider).asData?.value ?? const <AppInvoice>[];
    for (final e in list) {
      if (e.id == widget.id) {
        _last = e;
        break;
      }
    }
    final inv = _last;
    if (inv == null) return const SizedBox.shrink();

    final st = ref.watch(invoiceSettingsProvider).asData?.value ?? const AppInvoiceSettings();
    final merchant = ref.watch(merchantProvider).asData?.value;
    final seller = _sellerOf(inv, st, merchant);
    final accent = _accentOf(inv.accent, st);
    final state = inv.state;
    final info = _stInfo(state);
    final payable = const ['pending', 'partial', 'overdue'].contains(state);

    if (_lastBalance != inv.balance) {
      _lastBalance = inv.balance;
      _amount.text = inv.balance > 0 ? _num(inv.balance) : '';
    }

    final data = _PaperData.fromInvoice(inv, seller, merchant?.logoUrl ?? '', accent);

    Widget content;
    switch (_tab) {
      case 'payments':
        content = _paymentsTab(inv, payable);
        break;
      case 'info':
        content = _infoTab(inv);
        break;
      default:
        content = _previewTab(data);
    }

    return _DrawerShell(
      maxWidth: 680,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(color: info.color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(15), border: Border.all(color: info.color.withValues(alpha: 0.3))),
                  child: Icon(info.icon, size: 20, color: info.color),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: Text(inv.number, style: _outfit(20), maxLines: 1, overflow: TextOverflow.ellipsis)),
                          const SizedBox(width: 10),
                          _Badge(label: info.label, color: info.color, icon: info.icon),
                        ],
                      ),
                      Text(inv.customerName.isEmpty ? 'Customer' : inv.customerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12, c: AppColors.textTertiary)),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                Expanded(child: _Metric(label: 'Total', value: Fmt.egp(inv.total), color: _red)),
                const SizedBox(width: 8),
                Expanded(child: _Metric(label: 'Paid', value: Fmt.egp(inv.amountPaid), color: AppColors.jade)),
                const SizedBox(width: 8),
                Expanded(child: _Metric(label: 'Balance', value: Fmt.egp(inv.balance), color: inv.balance > 0 ? (state == 'overdue' ? AppColors.crimson : AppColors.amber) : AppColors.textTertiary)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (state == 'draft') _Btn(label: 'Issue invoice', icon: LucideIcons.check, filled: true, onTap: () => _issueInvoice(context, ref, inv)),
                if (payable) _Btn(label: 'Record payment', icon: LucideIcons.wallet, filled: true, color: AppColors.jade, onTap: () => setState(() => _tab = 'payments')),
                if (state != 'void') _Btn(label: 'Edit', icon: LucideIcons.edit2, color: AppColors.textSecondary, onTap: () => _showStudio(context, edit: inv)),
                _Btn(label: 'Print', icon: LucideIcons.fileText, color: _red, onTap: () => _printInvoice(context, inv, st, merchant)),
                _Btn(label: 'Download', icon: LucideIcons.download, color: AppColors.textSecondary, onTap: () => _downloadInvoice(context, inv, st, merchant)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _Segmented(
                items: const ['preview', 'payments', 'info'],
                labels: const {'preview': 'Preview', 'payments': 'Payments', 'info': 'Details'},
                counts: {'payments': inv.payments.length},
                value: _tab,
                itemWidth: 118,
                onChanged: (v) => setState(() => _tab = v),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              switchInCurve: _ease,
              layoutBuilder: (current, previous) => Stack(alignment: Alignment.topCenter, fit: StackFit.expand, children: [...previous, if (current != null) current]),
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween<Offset>(begin: const Offset(0.03, 0), end: Offset.zero).animate(a), child: c)),
              child: KeyedSubtree(
                key: ValueKey(_tab),
                child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 16), child: content),
              ),
            ),
          ),
          Container(height: 1, color: AppColors.hairline),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 4,
              children: [
                Wrap(
                  children: [
                    _MiniLink('Duplicate', () => _showStudio(context, duplicate: inv), icon: LucideIcons.copy),
                    if (inv.customerPhone.isNotEmpty && state != 'draft' && state != 'void') _MiniLink('WhatsApp', () => _whatsApp(context, inv, seller), icon: LucideIcons.phone),
                    _MiniLink('Copy number', () => _copy(context, 'Invoice number', inv.number), icon: LucideIcons.hash),
                    if (state != 'void' && state != 'draft') _MiniLink('Void', () => _showVoid(context, inv), icon: LucideIcons.xCircle, color: AppColors.amber),
                  ],
                ),
                if (state == 'draft' || state == 'void') _DeleteInline(onConfirm: () => _delete(inv)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _previewTab(_PaperData data) {
    return LayoutBuilder(builder: (context, c) {
      return Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.4), blurRadius: 30, offset: const Offset(0, 10))]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: FittedBox(fit: BoxFit.fitWidth, alignment: Alignment.topCenter, child: SizedBox(width: _paperW, child: _Paper(d: data))),
        ),
      );
    });
  }

  Widget _paymentsTab(AppInvoice inv, bool payable) {
    final pct = inv.total > 0 ? (inv.amountPaid / inv.total).clamp(0.0, 1.0) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Panel(
          title: 'Collection progress',
          icon: LucideIcons.wallet,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: inv.balance),
                    duration: const Duration(milliseconds: 700),
                    curve: _ease,
                    builder: (_, v, __) => Text(Fmt.egp(v), style: _mono(22, c: inv.balance > 0 ? AppColors.amber : AppColors.jade, w: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  Text(inv.balance > 0 ? 'left to collect' : 'fully collected', style: _inter(11.5, c: AppColors.textTertiary)),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: SizedBox(
                  height: 8,
                  child: Stack(
                    children: [
                      Container(color: Colors.white.withValues(alpha: 0.07)),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(begin: 0, end: pct),
                        duration: const Duration(milliseconds: 800),
                        curve: _ease,
                        builder: (_, t, __) => FractionallySizedBox(alignment: AlignmentDirectional.centerStart, widthFactor: t, child: Container(decoration: BoxDecoration(color: AppColors.jade, boxShadow: [BoxShadow(color: AppColors.jade.withValues(alpha: 0.5), blurRadius: 8)]))),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text('Paid ${Fmt.egp(inv.amountPaid)}', style: _mono(10, c: AppColors.jade)),
                  const Spacer(),
                  Text('Total ${Fmt.egp(inv.total)}', style: _mono(10, c: AppColors.textTertiary)),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (payable)
          _Panel(
            title: 'Record payment',
            icon: LucideIcons.plus,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _Field(
                  controller: _amount,
                  hint: '0',
                  prefix: 'EGP  ',
                  keyboard: const TextInputType.numberWithOptions(decimal: true),
                  formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  onChanged: (_) => setState(() => _payErr = null),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _PickChip(label: 'Full balance', icon: LucideIcons.checkCircle2, selected: false, onTap: () => setState(() => _amount.text = _num(inv.balance))),
                    if (inv.balance > 1) _PickChip(label: 'Half', selected: false, onTap: () => setState(() => _amount.text = _num((inv.balance / 2).roundToDouble()))),
                  ],
                ),
                const SizedBox(height: 12),
                const _Label('Method'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [for (final m in _methods) _PickChip(label: _mLabel(m), icon: _mIcon(m), selected: _method == m, onTap: () => setState(() => _method = m))],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _DateTile(
                        label: 'Date',
                        value: Fmt.date(_payDate),
                        onTap: () async {
                          final d = await showDatePicker(context: context, initialDate: _payDate, firstDate: DateTime(2020), lastDate: DateTime.now());
                          if (d != null && mounted) setState(() => _payDate = d);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const _Label('Reference'), _Field(controller: _ref, hint: 'Receipt / transfer no.', icon: LucideIcons.hash)])),
                  ],
                ),
                const SizedBox(height: 10),
                _Field(controller: _note, hint: 'Note (optional)', icon: LucideIcons.fileText),
                AnimatedSize(
                  duration: _med,
                  curve: _ease,
                  alignment: Alignment.topCenter,
                  child: _payErr == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 10), child: Text(_payErr!, style: _inter(11.5, c: AppColors.crimson))),
                ),
                const SizedBox(height: 12),
                Align(alignment: AlignmentDirectional.centerEnd, child: _Btn(label: 'Record payment', icon: LucideIcons.check, filled: true, color: AppColors.jade, onTap: () => _pay(inv))),
              ],
            ),
          )
        else
          _MiniNote(
            icon: inv.status == 'draft' ? LucideIcons.edit2 : (inv.status == 'void' ? LucideIcons.xCircle : LucideIcons.checkCircle2),
            text: inv.status == 'draft' ? 'Issue the invoice to start recording payments.' : (inv.status == 'void' ? 'This invoice is void.' : 'This invoice is fully paid.'),
          ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Payment history',
          icon: LucideIcons.clock,
          child: inv.payments.isEmpty
              ? Text(inv.status == 'paid' ? 'Marked as paid without individual payments.' : 'No payments recorded yet.', style: _inter(11.5, c: AppColors.textTertiary))
              : Column(
            children: [
              for (final p in inv.payments.reversed)
                Padding(
                  key: ValueKey(p.id),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.025), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.hairline)),
                    child: Row(
                      children: [
                        Container(width: 32, height: 32, decoration: BoxDecoration(color: AppColors.jade.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(10)), child: Icon(_mIcon(p.method), size: 14, color: AppColors.jade)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(_mLabel(p.method), style: _inter(12, c: AppColors.textPrimary, w: FontWeight.w500)),
                              const SizedBox(height: 2),
                              Text(
                                [if (p.at > 0) '${Fmt.date(_dt(p.at))} · ${_hm(_dt(p.at))}', if (p.reference.isNotEmpty) p.reference, if (p.note.isNotEmpty) p.note].join('  ·  '),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: _inter(10.5, c: AppColors.textTertiary),
                              ),
                            ],
                          ),
                        ),
                        Text(Fmt.egp(p.amount), style: _mono(12.5, c: AppColors.jade, w: FontWeight.w600)),
                        _Tap(radius: 8, onTap: () => _removePay(inv, p), child: const SizedBox(width: 30, height: 30, child: Icon(LucideIcons.x, size: 13, color: AppColors.textDisabled))),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _infoTab(AppInvoice inv) {
    Widget row(IconData icon, String label, String value, {bool mono = false, VoidCallback? onCopy}) {
      if (value.trim().isEmpty) return const SizedBox.shrink();
      return _Tap(
        radius: 12,
        onTap: onCopy,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
          child: Row(
            children: [
              Icon(icon, size: 14, color: AppColors.textTertiary),
              const SizedBox(width: 12),
              SizedBox(width: 92, child: Text(label, style: _inter(12, c: AppColors.textTertiary))),
              Expanded(child: Text(value, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis, style: mono ? _mono(12) : _inter(12.5, c: AppColors.textPrimary, w: FontWeight.w500))),
              if (onCopy != null) ...[const SizedBox(width: 8), const Icon(LucideIcons.copy, size: 12, color: AppColors.textDisabled)],
            ],
          ),
        ),
      );
    }

    final events = <_Ev>[
      _Ev(inv.createdAt > 0 ? inv.createdAt : inv.issuedAt.millisecondsSinceEpoch, 'Invoice created', LucideIcons.fileText, AppColors.textSecondary),
      if (inv.sentAt > 0) _Ev(inv.sentAt, 'Issued to customer', LucideIcons.check, _red),
      for (final p in inv.payments) _Ev(p.at, 'Payment ${Fmt.egp(p.amount)} · ${_mLabel(p.method)}', _mIcon(p.method), AppColors.jade),
      if (inv.paidAt > 0 && inv.status == 'paid') _Ev(inv.paidAt, 'Fully paid', LucideIcons.checkCircle2, AppColors.jade),
      if (inv.voidedAt > 0) _Ev(inv.voidedAt, 'Voided${inv.voidReason.isEmpty ? '' : ' · ${inv.voidReason}'}', LucideIcons.xCircle, AppColors.crimson),
    ]..sort((a, b) => a.at.compareTo(b.at));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Panel(
          title: 'Customer',
          icon: LucideIcons.user,
          child: Column(
            children: [
              row(LucideIcons.user, 'Name', inv.customerName),
              row(LucideIcons.phone, 'Phone', inv.customerPhone, mono: true, onCopy: inv.customerPhone.isEmpty ? null : () => _copy(context, 'Phone', inv.customerPhone)),
              row(LucideIcons.mail, 'Email', inv.customerEmail, onCopy: inv.customerEmail.isEmpty ? null : () => _copy(context, 'Email', inv.customerEmail)),
              row(LucideIcons.mapPin, 'Address', inv.customerAddress),
              row(LucideIcons.hash, 'Tax ID', inv.customerTaxId, mono: true),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Vehicle & links',
          icon: LucideIcons.car,
          child: Column(
            children: [
              row(LucideIcons.car, 'Vehicle', inv.vehicleLabel),
              row(LucideIcons.shieldCheck, 'Plate', inv.plate, mono: true),
              row(LucideIcons.gauge, 'Odometer', inv.mileage > 0 ? '${inv.mileage} km' : ''),
              row(LucideIcons.wrench, 'Job order', inv.jobOrderCode),
              row(LucideIcons.building2, 'Branch', inv.branch),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Dates',
          icon: LucideIcons.calendar,
          child: Column(
            children: [
              row(LucideIcons.calendar, 'Issued', Fmt.date(inv.issuedAt)),
              row(LucideIcons.clock, 'Due', inv.dueAt > 0 ? Fmt.date(_dt(inv.dueAt)) : ''),
              row(LucideIcons.checkCircle2, 'Paid on', inv.paidAt > 0 && inv.status == 'paid' ? Fmt.date(_dt(inv.paidAt)) : ''),
              row(LucideIcons.package, 'Stock', inv.deductStock ? (inv.stockDeducted ? 'Deducted from inventory' : 'Will deduct when issued') : 'Not tracked'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Activity',
          icon: LucideIcons.clock,
          child: Column(
            children: [
              for (var i = 0; i < events.length; i++)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 32,
                        child: Column(
                          children: [
                            Container(width: 28, height: 28, decoration: BoxDecoration(color: events[i].color.withValues(alpha: 0.13), shape: BoxShape.circle), child: Icon(events[i].icon, size: 12, color: events[i].color)),
                            if (i != events.length - 1) Expanded(child: Container(width: 1, margin: const EdgeInsets.symmetric(vertical: 4), color: AppColors.hairline)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(bottom: i == events.length - 1 ? 0 : 14, top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(events[i].label, style: _inter(12, c: AppColors.textPrimary, w: FontWeight.w500)),
                              const SizedBox(height: 2),
                              Text(events[i].at > 0 ? '${Fmt.date(_dt(events[i].at))} · ${_hm(_dt(events[i].at))}' : '—', style: _mono(10, c: AppColors.textTertiary)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Ev {
  _Ev(this.at, this.label, this.icon, this.color);
  final int at;
  final String label;
  final IconData icon;
  final Color color;
}

// ───────────────────────── Void dialog ─────────────────────────
class _VoidDialog extends ConsumerStatefulWidget {
  const _VoidDialog({required this.invoice});
  final AppInvoice invoice;

  @override
  ConsumerState<_VoidDialog> createState() => _VoidDialogState();
}

class _VoidDialogState extends ConsumerState<_VoidDialog> {
  String _reason = '';
  bool _returnStock = true;
  String? _error;
  bool _busy = false;

  static const _reasons = ['Wrong amount', 'Wrong customer', 'Duplicate invoice', 'Service cancelled', 'Customer request', 'Other'];

  Future<void> _submit() async {
    if (_busy) return;
    _busy = true;
    final inv = widget.invoice;
    final loyalty = _LoyaltySync(ref);
    try {
      await loyalty.baseline(inv.id);
      final voided = await ref.read(invoiceActionsProvider).voidInvoice(inv, _reason);
      if (!voided) {
        // Fatura zaten iptal edilmiş (çift tıklama / başka oturum): stok ve harcama ikinci kez iade edilmez.
        if (mounted) Navigator.of(context).pop();
        return;
      }
      // Bu faturadan kazanılmış puanlar geri alınır (idempotent: ikinci iptal denemesi bir şey yapmaz).
      final pts = await loyalty.run(inv.id);
      if (!mounted) return;
      if (inv.stockDeducted && _returnStock) await _returnStock_(inv);
      if (!mounted) return;
      Toast.show(context, title: 'Invoice voided', message: '${inv.number} was cancelled.${_pointsNote(pts)}', tone: StatusTone.warning);
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not void: $e');
    } finally {
      _busy = false;
    }
  }

  Future<void> _returnStock_(AppInvoice inv) => _returnStock_impl(ref, inv);

  @override
  Widget build(BuildContext context) {
    final inv = widget.invoice;
    return _DialogShell(
      maxWidth: 500,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(width: 44, height: 44, decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(14)), child: const Icon(LucideIcons.xCircle, size: 19, color: AppColors.amber)),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Void ${inv.number}?', style: _outfit(19)), Text('The invoice stays on file but no longer counts as revenue.', style: _inter(11.5, c: AppColors.textTertiary))])),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 18),
            if (inv.amountPaid > 0)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.amber.withValues(alpha: 0.28))),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(LucideIcons.alertTriangle, size: 14, color: AppColors.amber),
                    const SizedBox(width: 10),
                    Expanded(child: Text('${Fmt.egp(inv.amountPaid)} was already collected. Remember to refund the customer if needed.', style: _inter(11.5, c: AppColors.textSecondary, h: 1.4))),
                  ],
                ),
              ),
            const _Label('Reason (optional)'),
            Wrap(spacing: 8, runSpacing: 8, children: [for (final r in _reasons) _PickChip(label: r, selected: _reason == r, color: AppColors.amber, onTap: () => setState(() => _reason = _reason == r ? '' : r))]),
            if (inv.stockDeducted) ...[
              const SizedBox(height: 16),
              _SwitchRow(icon: LucideIcons.package, title: 'Return stock to inventory', subtitle: 'Put the deducted parts back on the shelf', color: AppColors.jade, value: _returnStock, onChanged: (v) => setState(() => _returnStock = v)),
            ],
            if (inv.jobOrderCode.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('${inv.jobOrderCode} will be free to invoice again.', style: _inter(11, c: AppColors.textTertiary)),
            ],
            AnimatedSize(duration: _med, curve: _ease, alignment: Alignment.topCenter, child: _error == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: _inter(11.5, c: AppColors.crimson)))),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _Btn(label: 'Keep invoice', color: AppColors.textTertiary, onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _Btn(label: 'Void invoice', icon: LucideIcons.xCircle, filled: true, color: AppColors.amber, onTap: _submit),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _returnStock_impl(WidgetRef ref, AppInvoice inv) => _returnStock(ref, inv);

// ───────────────────────── Settings dialog ─────────────────────────
class _SettingsDialog extends ConsumerStatefulWidget {
  const _SettingsDialog();

  @override
  ConsumerState<_SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<_SettingsDialog> {
  final Map<String, TextEditingController> _c = {};
  TextEditingController c(String k) => _c.putIfAbsent(k, () => TextEditingController());
  Color _accent = const Color(0xFF1F2937);
  bool _showLogo = true;
  bool _showSig = true;
  String? _err;

  @override
  void initState() {
    super.initState();
    final st = ref.read(invoiceSettingsProvider).asData?.value ?? const AppInvoiceSettings();
    final m = ref.read(merchantProvider).asData?.value;
    c('name').text = st.name.isNotEmpty ? st.name : (m?.name ?? '');
    c('tagline').text = st.tagline;
    c('address').text = st.address;
    c('phone').text = st.phone;
    c('email').text = st.email;
    c('website').text = st.website;
    c('taxId').text = st.taxId;
    c('reg').text = st.commercialReg;
    c('prefix').text = st.prefix;
    c('tax').text = _num(st.taxRate);
    c('due').text = '${st.dueDays}';
    c('notes').text = st.notes;
    c('terms').text = st.terms;
    c('pay').text = st.paymentInstructions;
    c('footer').text = st.footer;
    _accent = _accentOf('', st);
    _showLogo = st.showLogo;
    _showSig = st.showSignatures;
  }

  @override
  void dispose() {
    for (final x in _c.values) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (c('name').text.trim().isEmpty) {
      setState(() => _err = 'Enter your business name — it appears on every invoice.');
      return;
    }
    if (c('prefix').text.trim().isEmpty) {
      setState(() => _err = 'Enter a numbering prefix, e.g. INV.');
      return;
    }
    try {
      await ref.read(invoiceActionsProvider).saveSettings(<String, Object?>{
        'name': c('name').text.trim(),
        'tagline': c('tagline').text.trim(),
        'address': c('address').text.trim(),
        'phone': c('phone').text.trim(),
        'email': c('email').text.trim(),
        'website': c('website').text.trim(),
        'taxId': c('taxId').text.trim(),
        'commercialReg': c('reg').text.trim(),
        'prefix': c('prefix').text.trim().toUpperCase(),
        'taxRate': _parseD(c('tax').text),
        'dueDays': int.tryParse(c('due').text.trim()) ?? 14,
        'notes': c('notes').text.trim(),
        'terms': c('terms').text.trim(),
        'paymentInstructions': c('pay').text.trim(),
        'footer': c('footer').text.trim(),
        'accent': _hex(_accent),
        'showLogo': _showLogo,
        'showSignatures': _showSig,
      });
      if (!mounted) return;
      Toast.show(context, title: 'Invoice settings saved', message: 'New invoices will use these details.');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _err = 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final merchant = ref.watch(merchantProvider).asData?.value;
    Widget two(Widget a, Widget b) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: a), const SizedBox(width: 10), Expanded(child: b)]);
    Widget f(String label, String key, String hint, {IconData? icon, int lines = 1, TextInputType? kb, List<TextInputFormatter>? fmt}) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [_Label(label), _Field(controller: c(key), hint: hint, icon: icon, maxLines: lines, keyboard: kb, formatters: fmt, onChanged: (_) => setState(() {}))]);

    final name = c('name').text.trim();
    final initials = name.isEmpty ? '?' : name.split(RegExp(r'\s+')).take(2).map((w) => w[0].toUpperCase()).join();

    return _DialogShell(
      maxWidth: 720,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(width: 44, height: 44, decoration: BoxDecoration(color: _red.withValues(alpha: 0.13), borderRadius: BorderRadius.circular(14)), child: const Icon(LucideIcons.settings, size: 19, color: _red)),
                const SizedBox(width: 14),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('Invoice settings', style: _outfit(19)), Text('Your center details printed on every invoice.', style: _inter(11.5, c: AppColors.textTertiary))])),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 16),
            AnimatedContainer(
              duration: _med,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: _accent.withValues(alpha: 0.5)), color: Colors.white.withValues(alpha: 0.03)),
              child: Row(
                children: [
                  if (_showLogo)
                    Container(
                      width: 46,
                      height: 46,
                      margin: const EdgeInsets.only(right: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: _accent, borderRadius: BorderRadius.circular(12)),
                      child: (merchant?.logoUrl.isNotEmpty ?? false)
                          ? ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.network(merchant!.logoUrl, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Text(initials, style: _outfit(17, c: Colors.white))))
                          : Text(initials, style: _outfit(17, c: Colors.white)),
                    ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name.isEmpty ? 'Your business name' : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _outfit(17)),
                        Text([c('address').text.trim(), c('phone').text.trim()].where((e) => e.isNotEmpty).join('  ·  ').isEmpty ? 'Address · phone' : [c('address').text.trim(), c('phone').text.trim()].where((e) => e.isNotEmpty).join('  ·  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11, c: AppColors.textTertiary)),
                      ],
                    ),
                  ),
                  Text('INVOICE', style: _outfit(18, c: _accent, ls: 1.5)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const _Label('Business details'),
            f('Business name', 'name', 'e.g. Smouha Auto Care', icon: LucideIcons.building2),
            const SizedBox(height: 10),
            f('Tagline (optional)', 'tagline', 'e.g. Premium car care'),
            const SizedBox(height: 10),
            f('Address', 'address', 'Street, district, city', icon: LucideIcons.mapPin, lines: 2),
            const SizedBox(height: 10),
            two(f('Phone', 'phone', '+20…', icon: LucideIcons.phone), f('Email', 'email', 'billing@center.com', icon: LucideIcons.mail)),
            const SizedBox(height: 10),
            two(f('Website', 'website', 'www.center.com'), f('Tax registration no.', 'taxId', 'Tax ID', icon: LucideIcons.hash)),
            const SizedBox(height: 10),
            f('Commercial register no.', 'reg', 'Optional'),
            const SizedBox(height: 20),
            const _Label('Numbering & defaults'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: f('Number prefix', 'prefix', 'INV', icon: LucideIcons.hash)),
                const SizedBox(width: 10),
                Expanded(child: f('Default VAT %', 'tax', '14', kb: const TextInputType.numberWithOptions(decimal: true), fmt: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))])),
                const SizedBox(width: 10),
                Expanded(child: f('Due after (days)', 'due', '14', kb: TextInputType.number, fmt: [FilteringTextInputFormatter.digitsOnly])),
              ],
            ),
            const SizedBox(height: 10),
            f('Payment instructions', 'pay', 'Bank account, InstaPay address, wallet…', lines: 3),
            const SizedBox(height: 10),
            f('Default notes', 'notes', 'Shown on every invoice', lines: 2),
            const SizedBox(height: 10),
            f('Terms & conditions', 'terms', 'Payment terms, warranty…', lines: 3),
            const SizedBox(height: 10),
            f('Footer', 'footer', 'Thank you for your business.'),
            const SizedBox(height: 20),
            const _Label('Appearance'),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final v in _accentChoices)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => _accent = Color(v)),
                    child: AnimatedContainer(
                      duration: _fast,
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(color: Color(v), shape: BoxShape.circle, border: Border.all(color: _accent.toARGB32Safe() == v ? Colors.white : Colors.transparent, width: 2.5)),
                      child: _accent.toARGB32Safe() == v ? const Icon(LucideIcons.check, size: 14, color: Colors.white) : null,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            _SwitchRow(icon: LucideIcons.star, title: 'Show logo', subtitle: 'Uses your center logo from your profile', color: _red, value: _showLogo, onChanged: (v) => setState(() => _showLogo = v)),
            const SizedBox(height: 8),
            _SwitchRow(icon: LucideIcons.edit2, title: 'Signature lines', subtitle: 'Authorized and customer signatures', color: AppColors.plasma, value: _showSig, onChanged: (v) => setState(() => _showSig = v)),
            AnimatedSize(duration: _med, curve: _ease, alignment: Alignment.topCenter, child: _err == null ? const SizedBox(width: double.infinity) : Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: _inter(11.5, c: AppColors.crimson)))),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _Btn(label: 'Cancel', color: AppColors.textTertiary, onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _Btn(label: 'Save settings', icon: LucideIcons.check, filled: true, onTap: _save),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Shared UI ─────────────────────────
class _DrawerShell extends StatelessWidget {
  const _DrawerShell({required this.child, this.maxWidth = 560});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = math.min(maxWidth, mq.size.width - 24);
    return AnimatedPadding(
      duration: _fast,
      curve: _ease,
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: SizedBox(
            width: w,
            height: double.infinity,
            child: Material(
              color: _surface,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: const BorderSide(color: AppColors.hairline)),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

class _DialogShell extends StatelessWidget {
  const _DialogShell({required this.child, required this.maxWidth});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.of(context).viewInsets;
    return AnimatedPadding(
      duration: _fast,
      curve: _ease,
      padding: EdgeInsets.fromLTRB(16, 24, 16, 24 + insets.bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Material(
            color: _surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26), side: const BorderSide(color: AppColors.hairline)),
            child: SingleChildScrollView(child: child),
          ),
        ),
      ),
    );
  }
}

class _CloseX extends StatelessWidget {
  const _CloseX();

  @override
  Widget build(BuildContext context) {
    return _Tap(radius: 12, onTap: () => Navigator.of(context).pop(), child: const SizedBox(width: 34, height: 34, child: Icon(LucideIcons.x, size: 16, color: AppColors.textTertiary)));
  }
}

class _Tap extends StatelessWidget {
  const _Tap({required this.child, this.onTap, this.onHover, this.radius = 12});
  final Widget child;
  final VoidCallback? onTap;
  final ValueChanged<bool>? onHover;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        hoverColor: Colors.white.withValues(alpha: 0.03),
        splashColor: Colors.white.withValues(alpha: 0.05),
        highlightColor: Colors.transparent,
        onTap: onTap,
        onHover: onHover,
        child: child,
      ),
    );
  }
}

class _FadeSlide extends StatelessWidget {
  const _FadeSlide({required this.child, this.delay = Duration.zero, this.dy = 14});
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  Widget build(BuildContext context) {
    final total = 480 + delay.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(delay.inMilliseconds / total, 1, curve: _ease),
      builder: (_, t, c) => Opacity(
        opacity: t,
        child: Transform.translate(offset: Offset(0, (1 - t) * dy), child: c),
      ),
      child: child,
    );
  }
}

class _Segmented extends StatelessWidget {
  const _Segmented({required this.items, required this.labels, required this.value, required this.onChanged, this.counts, this.itemWidth = 108});
  final List<String> items;
  final Map<String, String> labels;
  final String value;
  final ValueChanged<String> onChanged;
  final Map<String, int>? counts;
  final double itemWidth;

  @override
  Widget build(BuildContext context) {
    final idx = math.max(0, items.indexOf(value));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(13), border: Border.all(color: AppColors.hairline)),
        child: SizedBox(
          width: itemWidth * items.length,
          height: 34,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: _med,
                curve: Curves.easeOutBack,
                left: idx * itemWidth,
                top: 0,
                bottom: 0,
                width: itemWidth,
                child: DecoratedBox(decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(10), border: Border.all(color: Colors.white.withValues(alpha: 0.06)))),
              ),
              Row(
                children: [
                  for (final it in items)
                    SizedBox(
                      width: itemWidth,
                      height: 34,
                      child: _Tap(
                        radius: 10,
                        onTap: () => onChanged(it),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedDefaultTextStyle(duration: _fast, style: _inter(12, c: it == value ? AppColors.textPrimary : AppColors.textTertiary, w: it == value ? FontWeight.w600 : FontWeight.w400), child: Text(labels[it] ?? it)),
                              if (counts != null && counts!.containsKey(it)) ...[
                                const SizedBox(width: 6),
                                AnimatedDefaultTextStyle(duration: _fast, style: _mono(9.5, c: it == value ? _red : AppColors.textDisabled), child: Text('${counts![it]}')),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.label, required this.color, required this.icon});
  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20), border: Border.all(color: color.withValues(alpha: 0.3))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 10, color: color), const SizedBox(width: 4), Text(label, style: _inter(10, c: color, w: FontWeight.w500))]),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.icon, required this.child});
  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.hairline)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [Icon(icon, size: 14, color: AppColors.textTertiary), const SizedBox(width: 8), Expanded(child: Text(title.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10, c: AppColors.textTertiary, ls: 1.2, w: FontWeight.w500)))]),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(14), border: Border.all(color: color.withValues(alpha: 0.2))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(9, c: AppColors.textTertiary, ls: 1)),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: AnimatedSwitcher(duration: _fast, child: Text(value, key: ValueKey(value), style: _mono(14.5, c: color, w: FontWeight.w600)))),
        ],
      ),
    );
  }
}

class _MiniNote extends StatelessWidget {
  const _MiniNote({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.025), borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.hairline)),
      child: Row(children: [Icon(icon, size: 16, color: AppColors.textTertiary), const SizedBox(width: 12), Expanded(child: Text(text, style: _inter(12, c: AppColors.textTertiary, h: 1.4)))]),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({required this.icon, required this.title, required this.subtitle, required this.color, required this.value, required this.onChanged});
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      decoration: BoxDecoration(
        color: value ? color.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: value ? color.withValues(alpha: 0.35) : AppColors.hairline),
      ),
      child: _Tap(
        radius: 14,
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 15, color: value ? color : AppColors.textTertiary),
              const SizedBox(width: 11),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: _inter(12.5, c: AppColors.textPrimary, w: FontWeight.w500)), Text(subtitle, style: _inter(10.5, c: AppColors.textTertiary, h: 1.3))])),
              const SizedBox(width: 8),
              AnimatedContainer(
                duration: _med,
                curve: _ease,
                width: 46,
                height: 27,
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(color: value ? color : Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                child: AnimatedAlign(
                  duration: _med,
                  curve: Curves.easeOutBack,
                  alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(width: 22, height: 22, decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 4)])),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeleteInline extends StatefulWidget {
  const _DeleteInline({required this.onConfirm});
  final Future<void> Function() onConfirm;

  @override
  State<_DeleteInline> createState() => _DeleteInlineState();
}

class _DeleteInlineState extends State<_DeleteInline> {
  bool _ask = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: _fast,
      child: _ask
          ? Row(
        key: const ValueKey('ask'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Delete permanently?', style: _inter(11.5, c: AppColors.crimson)),
          const SizedBox(width: 6),
          _MiniLink('Keep', () => setState(() => _ask = false)),
          _MiniLink('Delete', () => widget.onConfirm(), color: AppColors.crimson),
        ],
      )
          : _MiniLink('Delete invoice', () => setState(() => _ask = true), key: const ValueKey('del'), icon: LucideIcons.trash2),
    );
  }
}

class _MiniLink extends StatelessWidget {
  const _MiniLink(this.label, this.onTap, {super.key, this.color, this.icon});
  final String label;
  final VoidCallback onTap;
  final Color? color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = color ?? AppColors.textTertiary;
    return _Tap(
      radius: 8,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        child: Row(mainAxisSize: MainAxisSize.min, children: [if (icon != null) ...[Icon(icon, size: 13, color: c), const SizedBox(width: 6)], Text(label, style: _inter(11.5, c: c, w: FontWeight.w500))]),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({required this.icon, required this.tooltip, required this.color, required this.onTap});
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(tooltip),
      child: Material(
        color: color.withValues(alpha: 0.1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: InkWell(borderRadius: BorderRadius.circular(12), hoverColor: color.withValues(alpha: 0.2), onTap: onTap, child: SizedBox(width: 34, height: 34, child: Icon(icon, size: 15, color: color))),
      ),
    );
  }
}

class _Btn extends StatefulWidget {
  const _Btn({super.key, required this.label, required this.onTap, this.icon, this.color, this.filled = false});
  final String label;
  final FutureOr<void> Function()? onTap;
  final IconData? icon;
  final Color? color;
  final bool filled;

  @override
  State<_Btn> createState() => _BtnState();
}

class _BtnState extends State<_Btn> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.color ?? _red;
    final fg = widget.filled ? Colors.white : c;
    final enabled = widget.onTap != null && !_busy;
    return AnimatedOpacity(
      duration: _fast,
      opacity: widget.onTap == null ? 0.4 : 1,
      child: Material(
        color: widget.filled ? c : c.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13), side: BorderSide(color: widget.filled ? Colors.transparent : c.withValues(alpha: 0.35))),
        child: InkWell(
          borderRadius: BorderRadius.circular(13),
          hoverColor: Colors.white.withValues(alpha: widget.filled ? 0.12 : 0.04),
          splashColor: Colors.white.withValues(alpha: 0.12),
          onTap: enabled
              ? () async {
            setState(() => _busy = true);
            try {
              await widget.onTap!();
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          }
              : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: _fast,
                  child: _busy
                      ? SizedBox(key: const ValueKey('b'), width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
                      : (widget.icon != null ? Icon(widget.icon, key: const ValueKey('i'), size: 14, color: fg) : const SizedBox.shrink(key: ValueKey('n'))),
                ),
                if (widget.icon != null || _busy) const SizedBox(width: 7),
                Flexible(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12.5, c: fg, w: FontWeight.w600))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(bottom: 7), child: Text(text.toUpperCase(), style: _inter(9.5, c: AppColors.textTertiary, ls: 1, w: FontWeight.w500)));
}

OutlineInputBorder _ob(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide(color: c));

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.hint, this.icon, this.prefix, this.suffix, this.maxLines = 1, this.keyboard, this.formatters, this.onChanged});
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final String? prefix;
  final String? suffix;
  final int maxLines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboard,
      inputFormatters: formatters,
      onChanged: onChanged,
      cursorColor: _red,
      style: _inter(13, c: AppColors.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        hintText: tr(hint),
        hintStyle: _inter(13, c: AppColors.textDisabled),
        prefixIcon: icon == null ? null : Icon(icon, size: 16, color: AppColors.textTertiary),
        prefixIconConstraints: const BoxConstraints(minWidth: 42),
        prefixText: tr(prefix),
        prefixStyle: _mono(12, c: AppColors.textTertiary),
        suffixText: tr(suffix),
        suffixStyle: _inter(11.5, c: AppColors.textTertiary),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.03),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: _ob(AppColors.hairline),
        enabledBorder: _ob(AppColors.hairline),
        focusedBorder: _ob(_red.withValues(alpha: 0.6)),
      ),
    );
  }
}

class _PickChip extends StatelessWidget {
  const _PickChip({required this.label, required this.selected, required this.onTap, this.icon, this.color});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? _red;
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      decoration: BoxDecoration(
        color: selected ? c.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? c.withValues(alpha: 0.5) : AppColors.hairline),
      ),
      child: _Tap(
        radius: 20,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 12, color: selected ? c : AppColors.textTertiary), const SizedBox(width: 6)],
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11.5, c: selected ? AppColors.textPrimary : AppColors.textSecondary, w: selected ? FontWeight.w500 : FontWeight.w400))),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.hasAny});
  final bool hasAny;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 24,
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [_red.withValues(alpha: 0.30), _red.withValues(alpha: 0.10)]),
              ),
              child: const Icon(LucideIcons.fileText, size: 22, color: _redHi),
            ),
            const SizedBox(height: 16),
            Text(hasAny ? 'No invoices match those filters' : 'No invoices yet', style: _pj(15, c: Colors.white, w: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(
              hasAny ? 'Try another status, period or clear the search.' : 'Create your first invoice from a job order, an appointment or from scratch.',
              textAlign: TextAlign.center,
              style: _pj(12, c: Colors.white.withValues(alpha: 0.5), w: FontWeight.w400),
            ),
            if (!hasAny) ...[
              const SizedBox(height: 18),
              _PrimaryButton(icon: LucideIcons.plus, label: 'New invoice', onTap: () => _showStudio(context)),
            ],
          ],
        ),
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return _Glass(
      radius: 20,
      tint: _down,
      padding: const EdgeInsets.all(18),
      child: SizedBox(
        width: double.infinity,
        child: Text('Could not load invoices.\n$message', style: _pj(12, c: const Color(0xFFFF8CA2), w: FontWeight.w500, h: 1.45)),
      ),
    );
  }
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, __) {
        final o = 0.03 + 0.045 * Curves.easeInOut.transform(_c.value);
        Widget box(double h, double r) => Container(height: h, decoration: BoxDecoration(color: Colors.white.withValues(alpha: o), borderRadius: BorderRadius.circular(r)));
        return Column(
          children: [
            box(108, 22),
            const SizedBox(height: 22),
            box(36, 18),
            const SizedBox(height: 12),
            box(36, 18),
            const SizedBox(height: 18),
            for (var i = 0; i < 5; i++) ...[box(64, 22), const SizedBox(height: 8)],
          ],
        );
      },
    );
  }
}
