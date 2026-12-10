// lib/features/invoices/job_invoice_flow.dart
// Job Order → Delivery → Invoice → Payment akışının ortak katmanı.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/toast.dart';
import '../../core/i18n/i18n.dart';

/// Router'daki fatura sayfası yolu. Farklıysa sadece burayı değiştir.
const kInvoicesRoute = '/app/invoices';

// ───────────────────────── Tokens ─────────────────────────
const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 320);
const _surface = Color(0xFF12151B);
const _ink = Color(0xFF0A0C10);

TextStyle _outfit(double s, {Color? c, FontWeight w = FontWeight.w600, double? ls}) =>
    GoogleFonts.outfit(fontSize: s, color: c ?? AppColors.textPrimary, fontWeight: w, letterSpacing: ls);
TextStyle _inter(double s, {Color? c, FontWeight w = FontWeight.w400, double? ls, double? h}) =>
    GoogleFonts.inter(fontSize: s, color: c ?? AppColors.textSecondary, fontWeight: w, letterSpacing: ls, height: h);
TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? AppColors.textPrimary, fontWeight: w);

double _r2(double v) => (v * 100).roundToDouble() / 100;
double _parseD(String s) => double.tryParse(s.trim().replaceAll(',', '.')) ?? 0;
int _codeNum(String c) => int.tryParse(RegExp(r'(\d+)\s*$').firstMatch(c)?.group(1) ?? '') ?? 0;

// ───────────────────────── Yönlendirme (deep link) ─────────────────────────
class InvoiceIntent {
  const InvoiceIntent({this.jobId, this.invoiceId});

  /// Bu iş emrinden dolu bir fatura aç (varsa mevcut faturayı gösterir)
  final String? jobId;

  /// Bu faturanın detayını aç
  final String? invoiceId;
}

/// InvoicesPage bu bildirimi dinler ve tüketir.
final ValueNotifier<InvoiceIntent?> invoiceIntent = ValueNotifier<InvoiceIntent?>(null);

/// Açık tüm pencereleri kapatır, Invoices sayfasına gider ve niyeti iletir.
void goToInvoice(BuildContext context, {String? jobId, String? invoiceId}) {
  final router = GoRouter.of(context);
  Navigator.of(context).popUntil((r) => r is! PopupRoute);
  invoiceIntent.value = InvoiceIntent(jobId: jobId, invoiceId: invoiceId);
  router.go(kInvoicesRoute);
}

// ───────────────────────── Yardımcılar ─────────────────────────
({String label, Color color, IconData icon}) invoiceTone(String state) {
  switch (state) {
    case 'draft':
      return (label: 'Draft', color: AppColors.textTertiary, icon: LucideIcons.edit2);
    case 'pending':
      return (label: 'Unpaid', color: AppColors.amber, icon: LucideIcons.clock);
    case 'partial':
      return (label: 'Partially paid', color: AppColors.cyan, icon: LucideIcons.wallet);
    case 'paid':
      return (label: 'Paid', color: AppColors.jade, icon: LucideIcons.checkCircle2);
    case 'overdue':
      return (label: 'Overdue', color: AppColors.crimson, icon: LucideIcons.alertTriangle);
    default:
      return (label: 'Void', color: AppColors.textDisabled, icon: LucideIcons.xCircle);
  }
}

/// Bir iş emrinin aktif (void olmayan) faturası
AppInvoice? invoiceForJob(List<AppInvoice> list, String jobId) {
  AppInvoice? best;
  for (final i in list) {
    if (i.jobOrderId != jobId || i.status == 'void') continue;
    if (best == null || i.createdAt > best.createdAt) best = i;
  }
  return best;
}

// ───────────────────────── Fatura planı (iş emrinden) ─────────────────────────
class JobInvoicePlan {
  JobInvoicePlan({
    required this.job,
    required this.settings,
    required this.merchant,
    required this.customer,
    required this.lines,
  });

  final AppJobOrder job;
  final AppInvoiceSettings settings;
  final AppMerchant? merchant;
  final AppCustomer? customer;
  final List<AppInvoiceLine> lines;

  String get customerName => (customer?.name.isNotEmpty ?? false) ? customer!.name : job.customerName;
  String get customerPhone => (customer?.phone.isNotEmpty ?? false) ? customer!.phone : job.customerPhone;
  String get customerEmail => customer?.email ?? '';

  double get subtotal => _r2(lines.fold<double>(0, (s, l) => s + l.amount));
  double get taxRate => settings.taxRate;
  double get tax => _r2(subtotal * taxRate / 100);
  double get total => _r2(subtotal + tax);

  Map<String, String> get seller => <String, String>{
    'name': settings.name.isNotEmpty ? settings.name : (merchant?.name ?? ''),
    'tagline': settings.tagline,
    'address': settings.address,
    'phone': settings.phone,
    'email': settings.email,
    'website': settings.website,
    'taxId': settings.taxId,
    'regNo': settings.commercialReg,
  };

  /// InvoiceActions.create için veri. status: draft | pending
  Map<String, Object?> data(String status) {
    final now = DateTime.now();
    final issue = DateTime(now.year, now.month, now.day);
    final due = issue.add(Duration(days: settings.dueDays));
    return <String, Object?>{
      'status': status,
      'title': 'INVOICE',
      'customerId': job.ownerId,
      'customerName': customerName,
      'customerPhone': customerPhone,
      'customerEmail': customerEmail,
      'customerAddress': '',
      'customerTaxId': '',
      'vehicleId': job.vehicleId,
      'vehicleLabel': job.vehicleLabel,
      'plate': job.plate,
      'mileage': job.mileageIn,
      'jobOrderId': job.id,
      'jobOrderCode': job.code,
      'bookingId': job.bookingId,
      'branch': job.branch,
      'issuedAt': issue.millisecondsSinceEpoch,
      'dueAt': due.millisecondsSinceEpoch,
      'lines': [for (final l in lines) l.toMap()],
      'discountType': 'percent',
      'discountValue': 0,
      'taxRate': taxRate,
      'subtotal': subtotal,
      'discountAmount': 0,
      'tax': tax,
      'total': total,
      // İç notlar (job.notes) müşteri faturasına KOPYALANMAZ
      'notes': settings.notes,
      'terms': settings.terms,
      'paymentInstructions': settings.paymentInstructions,
      'footer': settings.footer,
      'seller': seller,
      'accent': settings.accent.isNotEmpty ? settings.accent : '#1F2937',
      'showLogo': settings.showLogo,
      'showVehicle': true,
      'showSignatures': settings.showSignatures,
      // Parçalar iş emrine eklenirken stoktan zaten düşüldü: tekrar düşme
      'deductStock': false,
      'source': 'job',
      if (status == 'pending') 'sentAt': now.millisecondsSinceEpoch,
    };
  }
}

JobInvoicePlan buildJobInvoicePlan({
  required AppJobOrder job,
  required AppInvoiceSettings settings,
  AppMerchant? merchant,
  List<AppCustomer> customers = const [],
  List<AppProduct> products = const [],
}) {
  AppCustomer? cu;
  for (final c in customers) {
    if (c.id == job.ownerId) cu = c;
  }

  final lines = <AppInvoiceLine>[];
  final labor = job.laborCost > 0 ? job.laborCost : math.max(0.0, job.price - job.partsTotal);
  final done = job.tasks.where((t) => t.done && t.title.trim().isNotEmpty).map((t) => t.title.trim()).toList();
  final performed = done.take(6).join(' · ') + (done.length > 6 ? ' · +${done.length - 6} more' : '');

  if (job.service.trim().isNotEmpty || labor > 0) {
    lines.add(AppInvoiceLine(
      title: job.service.trim().isEmpty ? 'Labor' : job.service.trim(),
      description: performed,
      qty: 1,
      unitPrice: labor,
      kind: 'labor',
    ));
  }
  for (final p in job.parts) {
    // L-06: parça stoktan eklendiyse ürün kimliğiyle eşleştir; ad eşleşmesi yalnızca kimliği
    // olmayan (elle girilmiş) parçalar için ve tek bir ürün eşleşiyorsa kullanılır.
    AppProduct? prod;
    if (p.productId.isNotEmpty) {
      for (final x in products) {
        if (x.id == p.productId) prod = x;
      }
    } else {
      final byName = products.where((x) => x.name.trim().toLowerCase() == p.name.trim().toLowerCase()).toList();
      if (byName.length == 1) prod = byName.first;
    }
    lines.add(AppInvoiceLine(
      title: p.name,
      description: prod?.sku ?? '',
      qty: p.qty.toDouble(),
      unitPrice: p.unitPrice,
      kind: 'part',
      productId: prod?.id ?? p.productId,
      unit: prod?.unit ?? '',
    ));
  }
  if (lines.isEmpty) {
    lines.add(AppInvoiceLine(title: job.service.trim().isEmpty ? 'Service' : job.service.trim(), unitPrice: job.price));
  }
  return JobInvoicePlan(job: job, settings: settings, merchant: merchant, customer: cu, lines: lines);
}

/// İş emrinden fatura kaydı oluşturur (draft | pending). İş emri başına tek aktif fatura.
Future<InvoiceCreated> createInvoiceFromJob(WidgetRef ref, AppJobOrder job, {required String status}) async {
  final invoices = ref.read(invoicesProvider).asData?.value ?? const <AppInvoice>[];
  final existing = invoiceForJob(invoices, job.id);
  if (existing != null) {
    throw StateError('${job.code} already has invoice ${existing.number}.');
  }
  final settings = ref.read(invoiceSettingsProvider).asData?.value ?? const AppInvoiceSettings();
  final plan = buildJobInvoicePlan(
    job: job,
    settings: settings,
    merchant: ref.read(merchantProvider).asData?.value,
    customers: ref.read(allCustomersProvider).asData?.value ?? const <AppCustomer>[],
    products: ref.read(inventoryProvider).asData?.value ?? const <AppProduct>[],
  );
  var mx = 0;
  for (final i in invoices) {
    mx = math.max(mx, _codeNum(i.number));
  }
  return ref.read(invoiceActionsProvider).create(plan.data(status), prefix: settings.prefix, existingMax: mx);
}

// ───────────────────────── İş emri kartı rozeti ─────────────────────────
class JobInvoiceBadge extends ConsumerWidget {
  const JobInvoiceBadge({super.key, required this.job});
  final AppJobOrder job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(invoicesProvider).asData?.value ?? const <AppInvoice>[];
    final inv = invoiceForJob(list, job.id);
    if (inv == null) return const _Badge(label: 'Needs invoice', color: AppColors.amber, icon: LucideIcons.receipt);
    final t = invoiceTone(inv.state);
    return _Badge(label: '${inv.number} · ${t.label}', color: t.color, icon: t.icon);
  }
}

// ───────────────────────── İş emri detayı: Billing paneli ─────────────────────────
class JobBillingPanel extends ConsumerWidget {
  const JobBillingPanel({super.key, required this.job});
  final AppJobOrder job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(invoicesProvider).asData?.value ?? const <AppInvoice>[];
    final inv = invoiceForJob(list, job.id);
    final closed = job.stage.trim().toLowerCase() == 'delivered';

    Widget body;
    if (inv != null) {
      final t = invoiceTone(inv.state);
      final pct = inv.total > 0 ? (inv.amountPaid / inv.total).clamp(0.0, 1.0) : 0.0;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(inv.number, style: _mono(13, c: AppColors.aurum, w: FontWeight.w600)),
              const SizedBox(width: 10),
              _Badge(label: t.label, color: t.color, icon: t.icon),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _Mini('Total', Fmt.egp(inv.total), AppColors.aurum)),
              const SizedBox(width: 8),
              Expanded(child: _Mini('Paid', Fmt.egp(inv.amountPaid), AppColors.jade)),
              const SizedBox(width: 8),
              Expanded(child: _Mini('Balance', Fmt.egp(inv.balance), inv.balance > 0 ? AppColors.amber : AppColors.textTertiary)),
            ],
          ),
          const SizedBox(height: 10),
          _Bar(value: pct, color: AppColors.jade),
          const SizedBox(height: 12),
          _Btn(
            label: inv.balance > 0 && inv.state != 'draft' ? 'Open & record payment' : 'Open invoice',
            icon: LucideIcons.receipt,
            filled: true,
            onTap: () => goToInvoice(context, invoiceId: inv.id),
          ),
        ],
      );
    } else if (closed) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.amber.withValues(alpha: 0.28))),
            child: Row(
              children: [
                const Icon(LucideIcons.alertTriangle, size: 14, color: AppColors.amber),
                const SizedBox(width: 10),
                Expanded(child: Text('Delivered but not invoiced yet. Work value ${Fmt.egp(job.price)} is waiting to be billed.', style: _inter(11.5, h: 1.4))),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Btn(label: 'Create invoice', icon: LucideIcons.receipt, filled: true, onTap: () => goToInvoice(context, jobId: job.id)),
              _Btn(
                label: 'Save as draft',
                icon: LucideIcons.edit2,
                color: AppColors.textSecondary,
                onTap: () async {
                  try {
                    final c = await createInvoiceFromJob(ref, job, status: 'draft');
                    if (context.mounted) Toast.show(context, title: 'Draft saved', message: '${c.number} · ${job.code}');
                  } catch (e) {
                    if (context.mounted) Toast.show(context, title: 'Could not create', message: e.toString().replaceFirst('Bad state: ', ''), tone: StatusTone.warning);
                  }
                },
              ),
            ],
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('The invoice is prepared automatically when the vehicle is delivered. Current work value: ${Fmt.egp(job.price)}.', style: _inter(11.5, c: AppColors.textTertiary, h: 1.45)),
          const SizedBox(height: 10),
          _Btn(label: 'Invoice now', icon: LucideIcons.receipt, color: AppColors.textSecondary, onTap: () => goToInvoice(context, jobId: job.id)),
        ],
      );
    }

    return _Panel(title: 'Billing', icon: LucideIcons.receipt, child: body);
  }
}

// ───────────────────────── Teslimat sihirbazı ─────────────────────────
Future<void> showDeliveryWizard(BuildContext context, AppJobOrder job) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.6),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (ctx, _, __) => _DeliveryWizard(job: job),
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

class _Result {
  const _Result({this.invoiceId = '', this.invoiceNumber = '', this.status = '', this.warning = ''});
  final String invoiceId;
  final String invoiceNumber;
  final String status;
  final String warning;
}

class _DeliveryWizard extends ConsumerStatefulWidget {
  const _DeliveryWizard({required this.job});
  final AppJobOrder job;

  @override
  ConsumerState<_DeliveryWizard> createState() => _DeliveryWizardState();
}

class _DeliveryWizardState extends ConsumerState<_DeliveryWizard> {
  int _step = 0;
  bool _fwd = true;
  bool _ready = false;
  String _option = 'review'; // review | draft | issue | later
  bool _busy = false;
  String? _error;
  _Result? _result;
  final _odo = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _odo.dispose();
    _note.dispose();
    super.dispose();
  }

  AppJobOrder _live(List<AppJobOrder> list) {
    for (final j in list) {
      if (j.id == widget.job.id) return j;
    }
    return widget.job;
  }

  JobOrderActions get _actions => ref.read(jobOrderActionsProvider);

  Future<void> _guarded(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) Toast.show(context, title: 'Could not update', message: '$e', tone: StatusTone.warning);
    }
  }

  void _go(int to) => setState(() {
    _fwd = to > _step;
    _step = to;
    _error = null;
  });

  String _primaryLabel(AppInvoice? existing) {
    if (existing != null) return 'Deliver vehicle';
    switch (_option) {
      case 'review':
        return 'Deliver & open invoice';
      case 'draft':
        return 'Deliver & save draft';
      case 'issue':
        return 'Deliver & issue invoice';
      default:
        return 'Deliver only';
    }
  }

  Future<void> _finish(AppJobOrder job, AppInvoice? existing) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _actions.deliver(job, mileageOut: int.tryParse(_odo.text.trim()) ?? 0, note: _note.text.trim());
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not deliver the vehicle: ${e.toString().replaceFirst('Bad state: ', '')}';
        });
      }
      return;
    }

    var res = _Result(invoiceId: existing?.id ?? '', invoiceNumber: existing?.number ?? '', status: existing?.state ?? '');
    if (existing == null && (_option == 'draft' || _option == 'issue')) {
      try {
        final c = await createInvoiceFromJob(ref, job, status: _option == 'issue' ? 'pending' : 'draft');
        res = _Result(invoiceId: c.id, invoiceNumber: c.number, status: _option == 'issue' ? 'pending' : 'draft');
      } catch (e) {
        res = _Result(warning: 'The vehicle was delivered, but the invoice could not be created: ${e.toString().replaceFirst('Bad state: ', '')}. You can create it from the job order.');
      }
    }
    if (!mounted) return;

    if (_option == 'review' && existing == null) {
      Toast.show(context, title: 'Vehicle delivered', message: '${job.code} · preparing the invoice…');
      goToInvoice(context, jobId: job.id);
      return;
    }
    setState(() {
      _busy = false;
      _result = res;
    });
  }

  @override
  Widget build(BuildContext context) {
    final jobs = ref.watch(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];
    final job = _live(jobs);
    final invoices = ref.watch(invoicesProvider).asData?.value ?? const <AppInvoice>[];
    final settings = ref.watch(invoiceSettingsProvider).asData?.value ?? const AppInvoiceSettings();
    final merchant = ref.watch(merchantProvider).asData?.value;
    final customers = ref.watch(allCustomersProvider).asData?.value ?? const <AppCustomer>[];
    final products = ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[];
    final existing = invoiceForJob(invoices, job.id);
    final plan = buildJobInvoicePlan(job: job, settings: settings, merchant: merchant, customers: customers, products: products);

    if (_result != null) {
      return _DialogShell(maxWidth: 560, child: _success(job, _result!));
    }

    return _DialogShell(
      maxWidth: 700,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: AppColors.jade.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.jade.withValues(alpha: 0.3))),
                  child: const Icon(LucideIcons.flag, size: 19, color: AppColors.jade),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Deliver vehicle', style: _outfit(20, ls: -0.3)),
                      Text(
                        [if (job.code.isNotEmpty) job.code, if (job.plate.isNotEmpty) job.plate, if (job.customerName.isNotEmpty) job.customerName].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _inter(11.5, c: AppColors.textTertiary),
                      ),
                    ],
                  ),
                ),
                _Tap(radius: 12, onTap: _busy ? null : () => Navigator.of(context).pop(), child: const SizedBox(width: 34, height: 34, child: Icon(LucideIcons.x, size: 16, color: AppColors.textTertiary))),
              ],
            ),
            const SizedBox(height: 18),
            _Steps(step: _step),
            const SizedBox(height: 18),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: _med,
                switchInCurve: _ease,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (current, previous) => Stack(alignment: AlignmentDirectional.topStart, children: [...previous, if (current != null) current]),
                transitionBuilder: (child, anim) {
                  final incoming = child.key == ValueKey<int>(_step);
                  final dx = (_fwd ? 0.05 : -0.05) * (incoming ? 1 : -1);
                  return FadeTransition(opacity: anim, child: SlideTransition(position: Tween<Offset>(begin: Offset(dx, 0), end: Offset.zero).animate(anim), child: child));
                },
                child: KeyedSubtree(
                  key: ValueKey<int>(_step),
                  child: _step == 0 ? _checkStep(job) : _invoiceStep(job, plan, existing, settings),
                ),
              ),
            ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(LucideIcons.alertTriangle, size: 13, color: AppColors.crimson),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_error!, style: _inter(12, c: AppColors.crimson, h: 1.4))),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                if (_step > 0)
                  _Btn(label: 'Back', icon: LucideIcons.chevronLeft, color: AppColors.textSecondary, onTap: _busy ? null : () => _go(0))
                else
                  _Btn(label: 'Cancel', color: AppColors.textTertiary, onTap: () => Navigator.of(context).pop()),
                const Spacer(),
                if (_step == 0)
                  _Btn(label: 'Continue', icon: LucideIcons.arrowRight, filled: true, color: AppColors.jade, onTap: _ready ? () => _go(1) : null)
                else
                  _Btn(label: _primaryLabel(existing), icon: LucideIcons.check, filled: true, color: AppColors.jade, onTap: () => _finish(job, existing)),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Adım 1: teslim kontrolü ──
  Widget _checkStep(AppJobOrder job) {
    final tasks = job.tasks;
    final undone = tasks.where((t) => !t.done).toList();
    final shown = tasks.take(7).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: _Mini('Tasks', tasks.isEmpty ? '—' : '${job.doneTasks}/${tasks.length}', undone.isEmpty ? AppColors.jade : AppColors.amber)),
            const SizedBox(width: 10),
            Expanded(child: _Mini('Parts used', '${job.parts.length}', AppColors.cyan)),
            const SizedBox(width: 10),
            Expanded(child: _Mini('Work value', Fmt.egp(job.price), AppColors.aurum)),
          ],
        ),
        const SizedBox(height: 12),
        _Panel(
          title: 'Checklist',
          icon: LucideIcons.clipboardList,
          trailing: undone.isEmpty
              ? null
              : _Btn(
            label: 'Mark all done',
            icon: LucideIcons.check,
            color: AppColors.jade,
            onTap: () => _guarded(() async {
              for (final t in undone) {
                await _actions.toggleTask(job.id, t.id, true);
              }
            }),
          ),
          child: tasks.isEmpty
              ? Text('No checklist on this job order.', style: _inter(11.5, c: AppColors.textTertiary))
              : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Bar(value: job.taskProgress, color: job.taskProgress >= 1 ? AppColors.jade : AppColors.amber),
              const SizedBox(height: 10),
              for (final t in shown)
                _Tap(
                  radius: 10,
                  onTap: () => _guarded(() => _actions.toggleTask(job.id, t.id, !t.done)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                    child: Row(
                      children: [
                        AnimatedContainer(
                          duration: _fast,
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: t.done ? AppColors.jade : Colors.transparent, border: Border.all(color: t.done ? AppColors.jade : AppColors.hairlineStrong, width: 1.4)),
                          child: AnimatedScale(scale: t.done ? 1 : 0, duration: _fast, curve: Curves.easeOutBack, child: const Icon(LucideIcons.check, size: 12, color: _ink)),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _inter(12.5, c: t.done ? AppColors.textDisabled : AppColors.textPrimary).copyWith(decoration: t.done ? TextDecoration.lineThrough : TextDecoration.none, decorationColor: AppColors.textDisabled),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (tasks.length > shown.length)
                Padding(padding: const EdgeInsetsDirectional.only(start: 6, top: 4), child: Text('+${tasks.length - shown.length} more tasks', style: _inter(11, c: AppColors.textTertiary))),
              if (undone.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text('${undone.length} task${undone.length == 1 ? '' : 's'} not completed. You can still deliver, but double-check first.', style: _inter(11.5, c: AppColors.amber, h: 1.4)),
                ),
            ],
          ),
        ),
        if (job.waitingParts) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.amber.withValues(alpha: 0.28))),
            child: Row(
              children: [
                const Icon(LucideIcons.package, size: 15, color: AppColors.amber),
                const SizedBox(width: 10),
                Expanded(child: Text('This job is still flagged as waiting for parts.', style: _inter(12, h: 1.4))),
                const SizedBox(width: 10),
                _Btn(label: 'Clear flag', color: AppColors.amber, onTap: () => _guarded(() => _actions.setWaitingParts(job.id, false))),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        _Panel(
          title: 'Hand-over',
          icon: LucideIcons.car,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const _Label('Odometer out (optional)'),
              _Field(controller: _odo, hint: job.mileageIn > 0 ? 'In: ${job.mileageIn} km' : '0', icon: LucideIcons.gauge, keyboard: TextInputType.number, formatters: [FilteringTextInputFormatter.digitsOnly]),
              const SizedBox(height: 10),
              const _Label('Hand-over note (internal)'),
              _Field(controller: _note, hint: 'Who collected the car, remarks, advice given…', icon: LucideIcons.fileText, maxLines: 2),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _SwitchRow(
          icon: LucideIcons.checkCircle2,
          title: 'Vehicle checked and ready for hand-over',
          subtitle: 'Required to continue',
          color: AppColors.jade,
          value: _ready,
          onChanged: (v) => setState(() => _ready = v),
        ),
      ],
    );
  }

  // ── Adım 2: fatura ──
  Widget _invoiceStep(AppJobOrder job, JobInvoicePlan plan, AppInvoice? existing, AppInvoiceSettings settings) {
    if (existing != null) {
      final t = invoiceTone(existing.state);
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: t.color.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(18), border: Border.all(color: t.color.withValues(alpha: 0.3))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(LucideIcons.receipt, size: 18, color: t.color),
                const SizedBox(width: 10),
                Expanded(child: Text('${job.code} already has an invoice', style: _outfit(15))),
                _Badge(label: t.label, color: t.color, icon: t.icon),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(child: _Mini('Invoice', existing.number, AppColors.aurum)),
                const SizedBox(width: 8),
                Expanded(child: _Mini('Total', Fmt.egp(existing.total), AppColors.textPrimary)),
                const SizedBox(width: 8),
                Expanded(child: _Mini('Balance', Fmt.egp(existing.balance), existing.balance > 0 ? AppColors.amber : AppColors.jade)),
              ],
            ),
            const SizedBox(height: 10),
            Text('Delivering will not create another invoice.', style: _inter(11.5, c: AppColors.textTertiary)),
          ],
        ),
      );
    }

    Widget option(String key, IconData icon, Color color, String title, String text, {String? tag}) {
      final sel = _option == key;
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: AnimatedContainer(
          duration: _med,
          curve: _ease,
          decoration: BoxDecoration(
            color: sel ? color.withValues(alpha: 0.09) : Colors.white.withValues(alpha: 0.025),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: sel ? color : AppColors.hairline, width: sel ? 1.4 : 1),
          ),
          child: _Tap(
            radius: 16,
            onTap: () => setState(() => _option = key),
            child: Padding(
              padding: const EdgeInsets.all(13),
              child: Row(
                children: [
                  Container(width: 38, height: 38, decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)), child: Icon(icon, size: 16, color: color)),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [Text(title, style: _outfit(14.5)), if (tag != null) _Badge(label: tag, color: AppColors.jade, icon: LucideIcons.check)],
                        ),
                        const SizedBox(height: 3),
                        Text(text, style: _inter(11.5, c: AppColors.textTertiary, h: 1.4)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedContainer(
                    duration: _med,
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: sel ? color : Colors.transparent, border: Border.all(color: sel ? color : AppColors.hairlineStrong, width: 1.5)),
                    child: AnimatedScale(scale: sel ? 1 : 0, duration: _med, curve: Curves.easeOutBack, child: const Icon(LucideIcons.check, size: 13, color: _ink)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final lines = plan.lines.take(6).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Panel(
          title: 'Invoice preview',
          icon: LucideIcons.receipt,
          trailing: Text(plan.customerName, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11, c: AppColors.textTertiary)),
          child: Column(
            children: [
              for (final l in lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(l.kind == 'part' ? LucideIcons.package : LucideIcons.wrench, size: 13, color: AppColors.textTertiary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(l.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12.5, c: AppColors.textPrimary, w: FontWeight.w500)),
                            if (l.description.isNotEmpty) Text(l.description, maxLines: 2, overflow: TextOverflow.ellipsis, style: _inter(10.5, c: AppColors.textTertiary, h: 1.35)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('×${l.qty == l.qty.roundToDouble() ? l.qty.toInt() : l.qty}', style: _mono(10, c: AppColors.textTertiary)),
                      const SizedBox(width: 10),
                      Text(Fmt.egp(l.amount), style: _mono(11.5)),
                    ],
                  ),
                ),
              if (plan.lines.length > lines.length) Align(alignment: AlignmentDirectional.centerStart, child: Text('+${plan.lines.length - lines.length} more lines', style: _inter(11, c: AppColors.textTertiary))),
              Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 8), color: AppColors.hairline),
              _tr('Subtotal', Fmt.egp(plan.subtotal)),
              if (plan.taxRate > 0) _tr('VAT ${plan.taxRate == plan.taxRate.roundToDouble() ? plan.taxRate.toInt() : plan.taxRate}%', Fmt.egp(plan.tax)),
              _tr('Total', Fmt.egp(plan.total), strong: true),
            ],
          ),
        ),
        if (plan.total <= 0) ...[
          const SizedBox(height: 8),
          Text('This job has no labor or parts value yet. You can still deliver and add the items on the invoice.', style: _inter(11.5, c: AppColors.amber, h: 1.4)),
        ],
        if (settings.address.isEmpty && settings.phone.isEmpty) ...[
          const SizedBox(height: 8),
          Text('Tip: add your address, phone and tax ID in Invoice settings so they print on the invoice.', style: _inter(11, c: AppColors.textTertiary, h: 1.4)),
        ],
        const SizedBox(height: 14),
        const _Label('What should happen with the invoice?'),
        option('review', LucideIcons.receipt, AppColors.aurum, 'Review invoice now', 'Opens the invoice, pre-filled from this job. Adjust anything, then save.', tag: 'Recommended'),
        option('draft', LucideIcons.edit2, AppColors.cyan, 'Save as draft', 'Creates a draft invoice automatically. Finish it later from Invoices.'),
        option('issue', LucideIcons.zap, AppColors.jade, 'Issue invoice now', 'Creates the invoice as unpaid with the default due date, ready to collect.'),
        option('later', LucideIcons.clock, AppColors.textTertiary, 'Not now', 'Only deliver. The job stays under "Needs invoice" so it is never forgotten.'),
      ],
    );
  }

  Widget _tr(String k, String v, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Text(k, style: _inter(12, c: strong ? AppColors.textPrimary : AppColors.textTertiary, w: strong ? FontWeight.w600 : FontWeight.w400)),
        const Spacer(),
        Text(v, style: _mono(strong ? 14 : 12, c: strong ? AppColors.aurum : AppColors.textPrimary, w: strong ? FontWeight.w600 : FontWeight.w500)),
      ],
    ),
  );

  // ── Başarı ekranı ──
  Widget _success(AppJobOrder job, _Result r) {
    final t = r.status.isEmpty ? null : invoiceTone(r.status);
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 30, 28, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 1200),
            curve: Curves.easeInOutCubic,
            builder: (_, v, __) => Container(
              width: 96,
              height: 96,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.jade.withValues(alpha: 0.08 * v), boxShadow: [BoxShadow(color: AppColors.jade.withValues(alpha: 0.25 * v), blurRadius: 40)]),
              child: CustomPaint(painter: _CheckPainter(v, AppColors.jade)),
            ),
          ),
          const SizedBox(height: 18),
          Text('Vehicle delivered', style: _outfit(25, ls: -0.5)),
          const SizedBox(height: 6),
          Text('${job.code}${job.plate.isEmpty ? '' : ' · ${job.plate}'} is closed.', textAlign: TextAlign.center, style: _inter(13, c: AppColors.textSecondary)),
          const SizedBox(height: 16),
          if (r.invoiceNumber.isNotEmpty && t != null)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.03), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.hairline)),
              child: Row(
                children: [
                  const Icon(LucideIcons.receipt, size: 18, color: AppColors.aurum),
                  const SizedBox(width: 12),
                  Expanded(child: Text(r.invoiceNumber, style: _mono(13, c: AppColors.aurum, w: FontWeight.w600))),
                  _Badge(label: t.label, color: t.color, icon: t.icon),
                ],
              ),
            )
          else if (r.warning.isEmpty)
            Text('No invoice yet. This job now shows under "Needs invoice".', textAlign: TextAlign.center, style: _inter(12, c: AppColors.textTertiary, h: 1.45)),
          if (r.warning.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.amber.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14), border: Border.all(color: AppColors.amber.withValues(alpha: 0.3))),
              child: Text(r.warning, style: _inter(12, c: AppColors.amber, h: 1.45)),
            ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.center,
            children: [
              if (r.invoiceId.isNotEmpty) _Btn(label: 'Open invoice', icon: LucideIcons.receipt, color: AppColors.aurum, onTap: () => goToInvoice(context, invoiceId: r.invoiceId)),
              _Btn(label: 'Done', icon: LucideIcons.check, filled: true, color: AppColors.jade, onTap: () => Navigator.of(context).pop()),
            ],
          ),
        ],
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter(this.t, this.color);
  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 4;
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * (t / 0.6).clamp(0.0, 1.0), false, stroke);
    final p = ((t - 0.55) / 0.45).clamp(0.0, 1.0);
    if (p > 0) {
      final path = Path()
        ..moveTo(size.width * 0.29, size.height * 0.52)
        ..lineTo(size.width * 0.45, size.height * 0.68)
        ..lineTo(size.width * 0.73, size.height * 0.36);
      final m = path.computeMetrics().first;
      canvas.drawPath(m.extractPath(0, m.length * p), stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _CheckPainter old) => old.t != t || old.color != color;
}

class _Steps extends StatelessWidget {
  const _Steps({required this.step});
  final int step;

  @override
  Widget build(BuildContext context) {
    const labels = ['Hand-over check', 'Invoice'];
    Widget node(int i) {
      final done = i < step;
      final cur = i == step;
      return Row(
        children: [
          AnimatedContainer(
            duration: _med,
            curve: _ease,
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: (done || cur) ? AppColors.jade.withValues(alpha: cur ? 0.22 : 0.14) : const Color(0xFF181C24),
              border: Border.all(color: (done || cur) ? AppColors.jade.withValues(alpha: cur ? 1 : 0.5) : AppColors.hairline, width: cur ? 1.5 : 1),
              boxShadow: [BoxShadow(color: AppColors.jade.withValues(alpha: cur ? 0.35 : 0), blurRadius: 12)],
            ),
            child: AnimatedSwitcher(
              duration: _fast,
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: done ? const Icon(LucideIcons.check, key: ValueKey('c'), size: 13, color: AppColors.jade) : Text('${i + 1}', key: ValueKey('n$i'), style: _mono(10.5, c: cur ? AppColors.jade : AppColors.textDisabled, w: FontWeight.w600)),
            ),
          ),
          const SizedBox(width: 8),
          AnimatedDefaultTextStyle(duration: _fast, style: _inter(11.5, c: cur ? AppColors.textPrimary : (done ? AppColors.textSecondary : AppColors.textDisabled), w: cur ? FontWeight.w600 : FontWeight.w400), child: Text(labels[i])),
        ],
      );
    }

    return Row(
      children: [
        node(0),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: SizedBox(
              height: 3,
              child: Stack(
                children: [
                  Container(color: Colors.white.withValues(alpha: 0.07)),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: step > 0 ? 1 : 0),
                    duration: const Duration(milliseconds: 500),
                    curve: _ease,
                    builder: (_, t, __) => Align(alignment: AlignmentDirectional.centerStart, child: FractionallySizedBox(widthFactor: t, child: Container(height: 3, color: AppColors.jade))),
                  ),
                ],
              ),
            ),
          ),
        ),
        node(1),
      ],
    );
  }
}

// ───────────────────────── Ortak UI ─────────────────────────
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

class _Tap extends StatelessWidget {
  const _Tap({required this.child, this.onTap, this.radius = 12});
  final Widget child;
  final VoidCallback? onTap;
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
        child: child,
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.icon, required this.child, this.trailing});
  final String title;
  final IconData icon;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.025), borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.hairline)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: AppColors.textTertiary),
              const SizedBox(width: 8),
              Text(title.toUpperCase(), style: _inter(10, c: AppColors.textTertiary, ls: 1.2, w: FontWeight.w500)),
              const Spacer(),
              if (trailing != null) Flexible(child: trailing!),
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  const _Mini(this.label, this.value, this.color);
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
          FittedBox(fit: BoxFit.scaleDown, alignment: AlignmentDirectional.centerStart, child: Text(value, maxLines: 1, style: _mono(14, c: color, w: FontWeight.w600))),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: SizedBox(
        height: 6,
        child: Stack(
          children: [
            Container(color: Colors.white.withValues(alpha: 0.07)),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: value.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 700),
              curve: _ease,
              builder: (_, t, __) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: t,
                child: Container(decoration: BoxDecoration(color: color, boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 8)])),
              ),
            ),
          ],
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
      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 10, color: color), const SizedBox(width: 4), Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10, c: color, w: FontWeight.w500)))]),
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
  const _Field({required this.controller, required this.hint, this.icon, this.maxLines = 1, this.keyboard, this.formatters});
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final int maxLines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboard,
      inputFormatters: formatters,
      cursorColor: AppColors.aurum,
      style: _inter(13, c: AppColors.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        hintText: tr(hint),
        hintStyle: _inter(13, c: AppColors.textDisabled),
        prefixIcon: icon == null ? null : Icon(icon, size: 16, color: AppColors.textTertiary),
        prefixIconConstraints: const BoxConstraints(minWidth: 42),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.03),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: _ob(AppColors.hairline),
        enabledBorder: _ob(AppColors.hairline),
        focusedBorder: _ob(AppColors.aurum.withValues(alpha: 0.6)),
      ),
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Icon(icon, size: 16, color: value ? color : AppColors.textTertiary),
              const SizedBox(width: 11),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: _inter(12.5, c: AppColors.textPrimary, w: FontWeight.w500)), Text(subtitle, style: _inter(10.5, c: AppColors.textTertiary))])),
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

class _Btn extends StatefulWidget {
  const _Btn({required this.label, required this.onTap, this.icon, this.color, this.filled = false});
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
    final c = widget.color ?? AppColors.aurum;
    final fg = widget.filled ? _ink : c;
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