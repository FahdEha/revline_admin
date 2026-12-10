import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/premium_button.dart';
import '../../shared/widgets/premium_card.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../scanner/barcode_lookup.dart';
import '../scanner/barcode_scanner.dart';
import '../../core/i18n/i18n.dart';

// ───────────────────────── Tokens & Typography ─────────────────────────
const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 320);

const Color _burgundyMain = Color(0xFFC80A2A);
const Color _burgundyDark = Color(0xFF4A000A);
const Color _burgundyGlow = Color(0xFFFF1E46);

TextStyle _outfit(double s, {Color? c, FontWeight w = FontWeight.w600, double? ls}) =>
    GoogleFonts.outfit(fontSize: s, color: c ?? AppColors.textPrimary, fontWeight: w, letterSpacing: ls);
TextStyle _inter(double s, {Color? c, FontWeight w = FontWeight.w400, double? ls, double? h}) =>
    GoogleFonts.inter(fontSize: s, color: c ?? AppColors.textSecondary, fontWeight: w, letterSpacing: ls, height: h);
TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? AppColors.textPrimary, fontWeight: w);

// ───────────────────────── Presets ─────────────────────────
const _categories = [
  'Auto Parts',
  'Lubricants & Fluids',
  'Tires',
  'Batteries',
  'Body & Paint',
  'Electronics',
  'Tools & Equipment',
  'Detailing',
  'Accessories',
];
const _productIdeas = [
  'Engine oil',
  'Oil filters',
  'Air filters',
  'Brake pads',
  'Brake discs',
  'Spark plugs',
  'Coolant',
  'Batteries',
  'Tires',
  'Wipers',
  'Belts & hoses',
  'Suspension',
  'Lighting',
  'AC parts',
  'Body panels',
  'Paint',
  'Detailing supplies',
  'Workshop tools',
];
const _terms = [0, 15, 30, 45, 60];
const _leads = [1, 2, 3, 5, 7, 14];
const _methods = ['Cash', 'Bank transfer', 'Cheque', 'InstaPay'];

// ───────────────────────── Helpers ─────────────────────────
String _initials(String n) {
  final p = n.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (p.isEmpty) return '?';
  if (p.length == 1) return p[0][0].toUpperCase();
  return (p[0][0] + p[1][0]).toUpperCase();
}

String _termsLabel(int d) => d == 0 ? 'Cash on delivery' : 'Net $d';
String _num(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2);
double _parseD(String s) => double.tryParse(s.trim().replaceAll(',', '.')) ?? 0;
int _codeNum(String c) => int.tryParse(RegExp(r'(\d+)\s*$').firstMatch(c)?.group(1) ?? '') ?? 0;
DateTime _ms(int v) => DateTime.fromMillisecondsSinceEpoch(v);

Color _catColor(String c) {
  final palette = [AppColors.plasma, AppColors.aurum, AppColors.jade, AppColors.amber, AppColors.cyan, _burgundyMain];
  return palette[c.trim().toLowerCase().hashCode.abs() % palette.length];
}

// ───────────────────────── Otomatik Tedarikçi Görsel / İkon Çözümleyici ─────────────────────────
enum _SupplyKind {
  brakes,
  tires,
  batteryIgnition,
  lubricantsFilters,
  toolsSuspension,
  bodyPaintDetail,
  electronicsLighting,
  accessories,
  general,
}

_SupplyKind _detectSupplyKind({
  required String category,
  List<String> products = const [],
  String name = '',
  String notes = '',
}) {
  final combined = [
    category,
    ...products,
    name,
    notes,
  ].join(' ').toLowerCase();

  bool hasAny(List<String> keys) => keys.any((k) => combined.contains(k));

  if (hasAny(['brake', 'disc', 'pad', 'rotor', 'caliper', 'fren', 'balata', 'disk'])) {
    return _SupplyKind.brakes;
  }
  if (hasAny(['tire', 'tyre', 'wheel', 'rim', 'lastik', 'jant'])) {
    return _SupplyKind.tires;
  }
  if (hasAny(['batter', 'spark', 'ignition', 'alternator', 'starter', 'akü', 'aku', 'buji'])) {
    return _SupplyKind.batteryIgnition;
  }
  if (hasAny(['oil', 'filter', 'fluid', 'coolant', 'lubricant', 'grease', 'yağ', 'yag', 'filtre', 'sıvı', 'sivi', 'antifriz'])) {
    return _SupplyKind.lubricantsFilters;
  }
  if (hasAny(['tool', 'equipment', 'suspension', 'shock', 'strut', 'belt', 'hose', 'wrench', 'takım', 'takim', 'ekipman', 'süspansiyon', 'amortisör', 'kayış'])) {
    return _SupplyKind.toolsSuspension;
  }
  if (hasAny(['paint', 'body', 'panel', 'detail', 'polish', 'wax', 'coat', 'boya', 'kaporta', 'pasta', 'cila', 'detay'])) {
    return _SupplyKind.bodyPaintDetail;
  }
  if (hasAny(['electr', 'light', 'lamp', 'led', 'xenon', 'sensor', 'ecu', 'far', 'aydınlatma', 'elektronik'])) {
    return _SupplyKind.electronicsLighting;
  }
  if (hasAny(['accessor', 'wiper', 'mat', 'cover', 'seat', 'aksesuar', 'silecek'])) {
    return _SupplyKind.accessories;
  }
  return _SupplyKind.general;
}

String? _resolveSupplySvgAsset({
  required String category,
  List<String> products = const [],
  String name = '',
  String notes = '',
}) {
  switch (_detectSupplyKind(category: category, products: products, name: name, notes: notes)) {
    case _SupplyKind.brakes:
      return 'assets/icons/brake_disc.svg';
    case _SupplyKind.tires:
      return 'assets/icons/tire.svg';
    case _SupplyKind.batteryIgnition:
      return 'assets/icons/battery.svg';
    case _SupplyKind.lubricantsFilters:
      return 'assets/icons/oil.svg';
    case _SupplyKind.toolsSuspension:
      return 'assets/icons/tools.svg';
    case _SupplyKind.bodyPaintDetail:
      return 'assets/icons/paint.svg';
    case _SupplyKind.electronicsLighting:
      return 'assets/icons/electronics.svg';
    case _SupplyKind.accessories:
      return 'assets/icons/accessories.svg';
    case _SupplyKind.general:
      return null;
  }
}

IconData _resolveSupplyFallbackIcon({
  required String category,
  List<String> products = const [],
  String name = '',
  String notes = '',
}) {
  switch (_detectSupplyKind(category: category, products: products, name: name, notes: notes)) {
    case _SupplyKind.brakes:
      return CupertinoIcons.stop_circle_fill;
    case _SupplyKind.tires:
      return CupertinoIcons.slowmo;
    case _SupplyKind.batteryIgnition:
      return CupertinoIcons.bolt_fill;
    case _SupplyKind.lubricantsFilters:
      return CupertinoIcons.drop_fill;
    case _SupplyKind.toolsSuspension:
      return CupertinoIcons.wrench_fill;
    case _SupplyKind.bodyPaintDetail:
      return CupertinoIcons.paintbrush_fill;
    case _SupplyKind.electronicsLighting:
      return CupertinoIcons.lightbulb_fill;
    case _SupplyKind.accessories:
      return CupertinoIcons.sparkles;
    case _SupplyKind.general:
      return CupertinoIcons.cube_box_fill;
  }
}

Widget _SupplyVisual({
  required String category,
  List<String> products = const [],
  String name = '',
  String notes = '',
  double size = 20,
  Color color = Colors.white,
}) {
  final fallback = Icon(
    _resolveSupplyFallbackIcon(category: category, products: products, name: name, notes: notes),
    size: size,
    color: color,
  );
  final svgAsset = _resolveSupplySvgAsset(category: category, products: products, name: name, notes: notes);
  if (svgAsset == null) return fallback;

  return SvgPicture.asset(
    svgAsset,
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    placeholderBuilder: (_) => fallback,
    errorBuilder: (_, __, ___) => fallback,
  );
}

class _OSt {
  const _OSt(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

_OSt _orderSt(String s) {
  switch (s) {
    case 'shipped':
      return const _OSt('Shipped', AppColors.cyan, CupertinoIcons.bus);
    case 'partial':
      return const _OSt('Partial', AppColors.aurum, CupertinoIcons.chart_pie_fill);
    case 'received':
      return const _OSt('Received', AppColors.jade, CupertinoIcons.checkmark_circle_fill);
    case 'cancelled':
      return const _OSt('Cancelled', AppColors.crimson, CupertinoIcons.xmark_circle_fill);
    default:
      return const _OSt('Placed', AppColors.amber, CupertinoIcons.clock_fill);
  }
}

Future<void> _try(BuildContext ctx, Future<void> Function() f, {String? title, String message = ''}) async {
  try {
    await f();
    if (!ctx.mounted) return;
    if (title != null) Toast.show(ctx, title: title, message: message);
  } catch (e) {
    if (!ctx.mounted) return;
    Toast.show(ctx, title: 'Could not update', message: '$e', tone: StatusTone.warning);
  }
}

Future<void> _copy(BuildContext ctx, String label, String value) async {
  await Clipboard.setData(ClipboardData(text: value));
  if (!ctx.mounted) return;
  Toast.show(ctx, title: '$label copied', message: value);
}

// ───────────────────────── Drawers & Modals ─────────────────────────
Future<T?> _showDrawer<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.6),
    transitionDuration: const Duration(milliseconds: 440),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8 * fade.value, sigmaY: 8 * fade.value),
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

Future<T?> _showSheetDialog<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.65),
    transitionDuration: const Duration(milliseconds: 400),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: _ease, reverseCurve: Curves.easeInCubic);
      final pop = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return Stack(
        children: [
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10 * fade.value, sigmaY: 10 * fade.value),
              child: const SizedBox.expand(),
            ),
          ),
          FadeTransition(
            opacity: fade,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(move),
              child: ScaleTransition(scale: Tween<double>(begin: 0.92, end: 1).animate(pop), child: child),
            ),
          ),
        ],
      );
    },
  );
}

Future<void> showAddSupplier(BuildContext context) => _showDrawer<void>(context, (_) => const _SupplierDrawer());
void _showEdit(BuildContext context, AppSupplier s) => _showDrawer<void>(context, (_) => _SupplierDrawer(edit: s));
void _showDetail(BuildContext context, String id) => _showDrawer<void>(context, (_) => _DetailDrawer(id: id, host: context));
void _showOrder(BuildContext context, String id) => _showSheetDialog<void>(context, (_) => _OrderDialog(supplierId: id));
void _showReceive(BuildContext context, String supplierId, String orderId) =>
    _showSheetDialog<void>(context, (_) => _ReceiveDialog(supplierId: supplierId, orderId: orderId));

// ───────────────────────── Main Page ─────────────────────────
class SuppliersPage extends ConsumerStatefulWidget {
  const SuppliersPage({super.key});

  @override
  ConsumerState<SuppliersPage> createState() => _SuppliersPageState();
}

class _SuppliersPageState extends ConsumerState<SuppliersPage> {
  String _query = '';
  String _cat = 'All';
  String _sort = 'name';
  bool _owedOnly = false;
  bool _favOnly = false;
  bool _gridMode = true;

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(suppliersProvider);
    final all = async.asData?.value;

    return Stack(
      children: [
        Positioned.fill(
          child: RtlMirror(child: Image.asset(
            'assets/images/admin_bg.png',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(color: const Color(0xFF090A0F)),
          )),
        ),
        Positioned.fill(
          child: PageBody(
            child: SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 20),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      runSpacing: 12,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('OPERATIONS', style: _inter(10, c: Colors.white54, ls: 1.8, w: FontWeight.w600)),
                                const SizedBox(width: 8),
                                Container(width: 28, height: 1.5, color: _burgundyMain),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text('Suppliers', style: _outfit(30, w: FontWeight.w700, c: Colors.white)),
                            const SizedBox(height: 2),
                            Text('Vendors, purchase orders and payables, all in one place.', style: _inter(11.5, c: Colors.white60)),
                          ],
                        ),
                        Container(
                          height: 38,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            gradient: const LinearGradient(
                              colors: [_burgundyMain, _burgundyDark],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                            boxShadow: [
                              BoxShadow(color: _burgundyMain.withValues(alpha: 0.4), blurRadius: 14, offset: const Offset(0, 4)),
                            ],
                          ),
                          child: Material(
                            color: Colors.transparent,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(20),
                              onTap: () => showAddSupplier(context),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(CupertinoIcons.add, size: 14, color: Colors.white),
                                    const SizedBox(width: 6),
                                    Text('Add supplier', style: _inter(11.5, c: Colors.white, w: FontWeight.w600)),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (all == null)
                    (async.hasError ? _ErrorBox(message: '${async.error}') : const _Skeleton())
                  else
                    ..._content(context, all),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _content(BuildContext context, List<AppSupplier> all) {
    final q = _query.trim().toLowerCase();
    final cats = <String>{...all.map((s) => s.category).where((c) => c.trim().isNotEmpty)}.toList()..sort();
    if (_cat != 'All' && !cats.contains(_cat)) _cat = 'All';

    final filtered = all.where((s) {
      if (_cat != 'All' && s.category != _cat) return false;
      if (_owedOnly && s.outstanding <= 0) return false;
      if (_favOnly && !s.favorite) return false;
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          s.category.toLowerCase().contains(q) ||
          s.contactName.toLowerCase().contains(q) ||
          s.city.toLowerCase().contains(q) ||
          s.phone.contains(q) ||
          s.products.any((p) => p.toLowerCase().contains(q));
    }).toList()
      ..sort((a, b) {
        if (a.active != b.active) return a.active ? -1 : 1;
        switch (_sort) {
          case 'balance':
            return b.outstanding.compareTo(a.outstanding);
          case 'recent':
            return (b.lastOrder?.millisecondsSinceEpoch ?? 0).compareTo(a.lastOrder?.millisecondsSinceEpoch ?? 0);
          case 'rating':
            return b.rating.compareTo(a.rating);
          default:
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        }
      });

    return [
      _FadeSlide(child: _StatStrip(all: all)),
      const SizedBox(height: 18),
      _FadeSlide(
        delay: const Duration(milliseconds: 60),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: [
              _PickChip(label: 'All Categories', icon: CupertinoIcons.square_grid_2x2_fill, selected: _cat == 'All', onTap: () => setState(() => _cat = 'All')),
              const SizedBox(width: 8),
              _PickChip(label: 'Batteries & Ignition', icon: CupertinoIcons.bolt_fill, selected: _cat == 'Batteries', onTap: () => setState(() => _cat = 'Batteries')),
              const SizedBox(width: 8),
              _PickChip(label: 'Brakes', icon: CupertinoIcons.stop_circle_fill, selected: _cat == 'Brakes', onTap: () => setState(() => _cat = 'Brakes')),
              const SizedBox(width: 8),
              _PickChip(label: 'Filters & Oils', icon: CupertinoIcons.drop_fill, selected: _cat == 'Lubricants & Fluids', onTap: () => setState(() => _cat = 'Lubricants & Fluids')),
              const SizedBox(width: 8),
              _PickChip(label: 'Tires', icon: CupertinoIcons.slowmo, selected: _cat == 'Tires', onTap: () => setState(() => _cat = 'Tires')),
              const SizedBox(width: 8),
              _PickChip(label: 'Owes Balance', icon: CupertinoIcons.creditcard_fill, selected: _owedOnly, onTap: () => setState(() => _owedOnly = !_owedOnly)),
              const SizedBox(width: 8),
              _PickChip(label: 'Favorites', icon: CupertinoIcons.heart_fill, selected: _favOnly, onTap: () => setState(() => _favOnly = !_favOnly)),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      _FadeSlide(
        delay: const Duration(milliseconds: 90),
        child: Row(
          children: [
            Expanded(
              child: Container(
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    const Icon(CupertinoIcons.search, size: 15, color: Colors.white38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        onChanged: (v) => setState(() => _query = v),
                        style: _inter(12, c: Colors.white),
                        cursorColor: _burgundyGlow,
                        decoration: InputDecoration(
                          hintText: tr('Search name, product, city, contact...'),
                          hintStyle: _inter(11.5, c: Colors.white38),
                          border: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              height: 40,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ViewPillBtn(
                    active: _gridMode,
                    icon: CupertinoIcons.square_grid_2x2_fill,
                    onTap: () => setState(() => _gridMode = true),
                  ),
                  const SizedBox(width: 4),
                  _ViewPillBtn(
                    active: !_gridMode,
                    icon: CupertinoIcons.list_bullet,
                    onTap: () => setState(() => _gridMode = false),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 340),
        switchInCurve: _ease,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, anim) {
          return FadeTransition(
            opacity: anim,
            child: SlideTransition(
              position: Tween<Offset>(begin: const Offset(0, 0.03), end: Offset.zero).animate(anim),
              child: child,
            ),
          );
        },
        child: KeyedSubtree(
          key: ValueKey('$_cat|$q|$_sort|$_owedOnly|$_favOnly|$_gridMode'),
          child: filtered.isEmpty
              ? _Empty(hasAny: all.isNotEmpty)
              : LayoutBuilder(builder: (context, c) {
            final columns = (_gridMode && c.maxWidth >= 820) ? 2 : 1;
            final width = (c.maxWidth - 16 * (columns - 1)) / columns;

            return ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: (filtered.length / columns).ceil(),
              itemBuilder: (context, rowIndex) {
                final startIndex = rowIndex * columns;
                final rowItems = filtered.skip(startIndex).take(columns).toList();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var i = 0; i < rowItems.length; i++) ...[
                        SizedBox(
                          width: width,
                          child: _SupplierCard(
                            key: ValueKey('${_gridMode ? 'g' : 'l'}_${rowItems[i].id}'),
                            s: rowItems[i],
                            index: startIndex + i,
                            compactList: !_gridMode,
                          ),
                        ),
                        if (i < rowItems.length - 1) const SizedBox(width: 16),
                      ],
                    ],
                  ),
                );
              },
            );
          }),
        ),
      ),
      const SizedBox(height: 20),
    ];
  }
}

class _ViewPillBtn extends StatelessWidget {
  const _ViewPillBtn({required this.active, required this.icon, required this.onTap});
  final bool active;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: _fast,
        curve: _ease,
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          gradient: active ? const LinearGradient(colors: [_burgundyMain, _burgundyDark]) : null,
          color: active ? null : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          boxShadow: active ? [BoxShadow(color: _burgundyMain.withValues(alpha: 0.4), blurRadius: 6)] : const [],
        ),
        child: Icon(icon, size: 14, color: active ? Colors.white : Colors.white38),
      ),
    );
  }
}

// ───────────────────────── KPI STATS STRIP ─────────────────────────
class _StatStrip extends StatelessWidget {
  const _StatStrip({required this.all});
  final List<AppSupplier> all;

  @override
  Widget build(BuildContext context) {
    final active = all.where((s) => s.active).toList();
    final outstanding = all.fold<double>(0, (a, s) => a + s.outstanding);
    final owed = all.where((s) => s.outstanding > 0).length;
    final open = all.fold<int>(0, (a, s) => a + s.openOrders);
    final avgLead = active.isEmpty ? 0.0 : active.fold<double>(0, (a, s) => a + s.leadTimeDays) / active.length;
    final rated = active.where((s) => s.rating > 0).toList();
    final avgRating = rated.isEmpty ? 0.0 : rated.fold<double>(0, (a, s) => a + s.rating) / rated.length;

    final tiles = [
      _StatTile(
        icon: CupertinoIcons.person_2_fill,
        label: 'Active Suppliers',
        value: active.length.toDouble(),
        color: _burgundyGlow,
        fmt: (v) => '${v.round()}',
        hint: '↑ ${all.where((s) => s.favorite).length} favorites',
        isUp: true,
      ),
      _StatTile(
        icon: CupertinoIcons.creditcard_fill,
        label: 'Outstanding',
        value: outstanding,
        color: AppColors.amber,
        fmt: (v) => Fmt.egp(v),
        hint: '↑ $owed suppliers owed',
        isUp: true,
      ),
      _StatTile(
        icon: CupertinoIcons.cube_box_fill,
        label: 'Open Orders',
        value: open.toDouble(),
        color: AppColors.cyan,
        fmt: (v) => '${v.round()}',
        hint: 'Awaiting delivery',
        isUp: false,
      ),
      _StatTile(
        icon: CupertinoIcons.clock_fill,
        label: 'Avg Lead Time',
        value: avgLead,
        color: AppColors.jade,
        fmt: (v) => '${v.round()}d',
        hint: avgRating > 0 ? '↓ Avg rating ${avgRating.toStringAsFixed(1)}' : 'No ratings yet',
        isUp: false,
      ),
    ];

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 860) {
        return Row(children: [
          for (var i = 0; i < tiles.length; i++) ...[
            Expanded(child: tiles[i]),
            if (i != tiles.length - 1) const SizedBox(width: 12),
          ],
        ]);
      }
      return Column(children: [
        Row(children: [Expanded(child: tiles[0]), const SizedBox(width: 12), Expanded(child: tiles[1])]),
        const SizedBox(height: 12),
        Row(children: [Expanded(child: tiles[2]), const SizedBox(width: 12), Expanded(child: tiles[3])]),
      ]);
    });
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.fmt,
    required this.hint,
    required this.isUp,
  });
  final IconData icon;
  final String label;
  final double value;
  final Color color;
  final String Function(double) fmt;
  final String hint;
  final bool isUp;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
        child: Container(
          height: 90,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: Stack(
            children: [
              PositionedDirectional(
                end: -10,
                bottom: -5,
                width: 100,
                height: 45,
                child: CustomPaint(
                  painter: _KpiSparklinePainter(color: isUp ? _burgundyGlow : AppColors.jade),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 16, color: color),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10, c: Colors.white54)),
                        const SizedBox(height: 2),
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0, end: value),
                          duration: const Duration(milliseconds: 800),
                          curve: _ease,
                          builder: (_, v, __) => Text(
                            fmt(v),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _outfit(17, w: FontWeight.w700, c: Colors.white),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          hint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _inter(9.5, c: isUp ? AppColors.jade : Colors.white38, w: FontWeight.w500),
                        ),
                      ],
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

// ───────────────────────── SUPPLIER CARD ─────────────────────────
class _SupplierCard extends ConsumerStatefulWidget {
  const _SupplierCard({super.key, required this.s, required this.index, this.compactList = false});
  final AppSupplier s;
  final int index;
  final bool compactList;

  @override
  ConsumerState<_SupplierCard> createState() => _SupplierCardState();
}

class _SupplierCardState extends ConsumerState<_SupplierCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.s;

    return _FadeSlide(
      delay: Duration(milliseconds: math.min((widget.index % 8) * 40, 260)),
      dy: 10,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: AnimatedContainer(
            duration: _fast,
            curve: _ease,
            transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
              boxShadow: [
                BoxShadow(color: _burgundyMain.withValues(alpha: _hover ? 0.2 : 0.05), blurRadius: 18, offset: const Offset(0, 8)),
              ],
            ),
            child: _Tap(
              radius: 20,
              onTap: () => _showDetail(context, s.id),
              onHover: (h) => setState(() => _hover = h),
              child: Opacity(
                opacity: s.active ? 1 : 0.65,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: _SupplierCardWavePainter(),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: widget.compactList ? 12 : 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [_burgundyMain, _burgundyDark],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                                  boxShadow: [
                                    BoxShadow(color: _burgundyMain.withValues(alpha: 0.35), blurRadius: 10),
                                  ],
                                ),
                                child: Center(
                                  child: _SupplyVisual(
                                    category: s.category,
                                    products: s.products,
                                    name: s.name,
                                    notes: s.notes,
                                    size: 22,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _outfit(15, w: FontWeight.w700, c: Colors.white)),
                                    const SizedBox(height: 3),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        _Tag(s.category.isEmpty ? 'Uncategorized' : s.category),
                                        if (!s.active) const _Badge(label: 'Inactive', color: AppColors.textTertiary, icon: CupertinoIcons.clock),
                                        if (s.openOrders > 0) _Badge(label: '${s.openOrders} open', color: AppColors.cyan, icon: CupertinoIcons.cube_box),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              _Tap(
                                radius: 10,
                                onTap: () => _try(context, () => ref.read(supplierActionsProvider).update(s.id, {'favorite': !s.favorite})),
                                child: SizedBox(
                                  width: 32,
                                  height: 32,
                                  child: Icon(
                                    s.favorite ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                                    size: 16,
                                    color: s.favorite ? _burgundyGlow : Colors.white38,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _StarsAnimated(rating: s.rating, size: 12),
                                  const SizedBox(width: 6),
                                  Text(s.rating > 0 ? s.rating.toStringAsFixed(1) : '0.0', style: _mono(11, c: Colors.white, w: FontWeight.w700)),
                                ],
                              ),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(CupertinoIcons.phone, size: 11, color: Colors.white38),
                                  const SizedBox(width: 4),
                                  Text(s.phone.isEmpty ? '—' : s.phone, style: _inter(10, c: Colors.white70)),
                                ],
                              ),
                              if (s.city.isNotEmpty)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(CupertinoIcons.location, size: 11, color: Colors.white38),
                                    const SizedBox(width: 4),
                                    Text(s.city, style: _inter(10, c: Colors.white70)),
                                  ],
                                ),
                              Text('• ${s.leadTimeDays}d lead', style: _inter(10, c: Colors.white38)),
                            ],
                          ),
                          if (s.products.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final p in s.products.take(widget.compactList ? 4 : 2)) _Tag(p),
                                if (s.products.length > (widget.compactList ? 4 : 2))
                                  _Tag('+${s.products.length - (widget.compactList ? 4 : 2)}', muted: true),
                              ],
                            ),
                          ],
                          const SizedBox(height: 14),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('EGP', style: _inter(9, c: Colors.white38, w: FontWeight.w600)),
                                  TweenAnimationBuilder<double>(
                                    tween: Tween<double>(end: s.outstanding),
                                    duration: const Duration(milliseconds: 700),
                                    curve: _ease,
                                    builder: (_, v, __) => Text(
                                      Fmt.egp(v).replaceAll('EGP', '').trim(),
                                      style: _mono(18, c: Colors.white, w: FontWeight.w700),
                                    ),
                                  ),
                                  Text('OUTSTANDING', style: _inter(8, c: Colors.white38, ls: 0.8)),
                                ],
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: SizedBox(
                                  height: 32,
                                  child: CustomPaint(
                                    painter: _CardBottomSparklinePainter(color: _burgundyGlow),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text('Last order', style: _inter(8.5, c: Colors.white38)),
                                  Text(s.lastOrder == null ? 'No orders' : Fmt.ago(s.lastOrder!), style: _inter(9.5, c: Colors.white70, w: FontWeight.w600)),
                                  const SizedBox(height: 6),
                                  Container(
                                    height: 32,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [_burgundyMain, _burgundyDark],
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                                      boxShadow: [
                                        BoxShadow(color: _burgundyMain.withValues(alpha: 0.3), blurRadius: 8),
                                      ],
                                    ),
                                    child: Material(
                                      color: Colors.transparent,
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(12),
                                        onTap: () async => _showOrder(context, s.id),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 12),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(CupertinoIcons.doc_text, size: 11, color: Colors.white),
                                              const SizedBox(width: 6),
                                              Text('New order', style: _inter(10.5, c: Colors.white, w: FontWeight.w600)),
                                              const SizedBox(width: 4),
                                              const Icon(CupertinoIcons.chevron_right, size: 9, color: Colors.white),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── YILDIZ RATING WIDGETLARI ─────────────────────────
class _StarsAnimated extends StatelessWidget {
  const _StarsAnimated({required this.rating, this.size = 12});
  final double rating;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: i <= rating.round() ? 1.0 : 0.0),
            duration: Duration(milliseconds: 200 + (i * 100)),
            curve: _ease,
            builder: (context, val, child) {
              return Padding(
                padding: const EdgeInsetsDirectional.only(end: 2),
                child: Icon(
                  CupertinoIcons.star_fill,
                  size: size,
                  color: Color.lerp(Colors.white24, const Color(0xFFFFB800), val),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _StarsInteractive extends StatelessWidget {
  const _StarsInteractive({required this.rating, required this.onChanged, this.size = 24});
  final double rating;
  final ValueChanged<double> onChanged;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 1; i <= 5; i++)
          _Tap(
            radius: 10,
            onTap: () => onChanged(i.toDouble()),
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: i <= rating.round() ? 1.0 : 0.0),
                duration: Duration(milliseconds: 180 + (i * 80)),
                curve: _ease,
                builder: (_, val, __) {
                  return Transform.scale(
                    scale: 0.9 + (0.12 * val),
                    child: Icon(
                      CupertinoIcons.star_fill,
                      size: size,
                      color: Color.lerp(Colors.white24, const Color(0xFFFFB800), val),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

// ───────────────────────── CUSTOM PAINTERS ─────────────────────────
class _SupplierCardWavePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _burgundyMain.withValues(alpha: 0.18)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);

    final path = Path()
      ..moveTo(size.width * 0.35, 0)
      ..cubicTo(size.width * 0.6, size.height * 0.25, size.width * 0.75, size.height * 0.1, size.width, size.height * 0.5);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _KpiSparklinePainter extends CustomPainter {
  _KpiSparklinePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    final path = Path()
      ..moveTo(0, size.height * 0.75)
      ..cubicTo(size.width * 0.3, size.height * 0.95, size.width * 0.6, size.height * 0.2, size.width, size.height * 0.35);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _CardBottomSparklinePainter extends CustomPainter {
  _CardBottomSparklinePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8;

    final path = Path()
      ..moveTo(0, size.height * 0.8)
      ..cubicTo(size.width * 0.35, size.height * 0.95, size.width * 0.75, size.height * 0.1, size.width * 0.92, size.height * 0.2);

    canvas.drawPath(path, paint);

    final dotPaint = Paint()..color = color;
    canvas.drawCircle(Offset(size.width * 0.92, size.height * 0.2), 3, dotPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

// ───────────────────────── Detail Drawer ─────────────────────────
class _DetailDrawer extends ConsumerStatefulWidget {
  const _DetailDrawer({required this.id, required this.host});
  final String id;
  final BuildContext host;

  @override
  ConsumerState<_DetailDrawer> createState() => _DetailDrawerState();
}

class _DetailDrawerState extends ConsumerState<_DetailDrawer> {
  AppSupplier? _last;
  String _tab = 'overview';
  bool _seeded = false;
  String _method = 'Cash';

  final _notes = TextEditingController();
  final _prod = TextEditingController();
  final _payAmt = TextEditingController();
  final _payNote = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    _prod.dispose();
    _payAmt.dispose();
    _payNote.dispose();
    super.dispose();
  }

  SupplierActions get _a => ref.read(supplierActionsProvider);

  Future<void> _delete(AppSupplier s) async {
    final actions = _a;
    final host = widget.host;
    Navigator.of(context).pop();
    try {
      await actions.delete(s.id);
      if (host.mounted) Toast.show(host, title: 'Supplier deleted', message: s.name, tone: StatusTone.warning);
    } catch (e) {
      if (host.mounted) Toast.show(host, title: 'Could not delete', message: e is StateError ? e.message : '$e', tone: StatusTone.warning);
    }
  }

  Future<void> _addProduct(AppSupplier s, [String? v]) async {
    final p = (v ?? _prod.text).trim();
    if (p.isEmpty || s.products.any((e) => e.toLowerCase() == p.toLowerCase())) {
      _prod.clear();
      return;
    }
    _prod.clear();
    await _try(context, () => _a.update(s.id, {'products': [...s.products, p]}));
  }

  Future<void> _pay(AppSupplier s) async {
    final amount = _parseD(_payAmt.text);
    if (amount <= 0) {
      Toast.show(context, title: 'Enter an amount', message: 'Payment must be greater than zero.', tone: StatusTone.warning);
      return;
    }
    final note = _payNote.text.trim();
    _payAmt.clear();
    _payNote.clear();
    await _try(context, () => _a.recordPayment(s.id, amount: amount, method: _method, note: note),
        title: 'Payment recorded', message: '${s.name} · ${Fmt.egp(amount)}');
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[];
    for (final e in list) {
      if (e.id == widget.id) {
        _last = e;
        break;
      }
    }
    final s = _last;
    if (s == null) return const SizedBox.shrink();

    if (!_seeded) {
      _seeded = true;
      _notes.text = s.notes;
    }
    final color = _catColor(s.category);

    Widget content;
    switch (_tab) {
      case 'orders':
        content = _ordersTab(s);
        break;
      case 'payments':
        content = _paymentsTab(s);
        break;
      default:
        content = _overviewTab(s);
    }

    return _DrawerShell(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: color.withValues(alpha: 0.3)),
                  ),
                  child: Center(
                    child: _SupplyVisual(
                      category: s.category,
                      products: s.products,
                      name: s.name,
                      notes: s.notes,
                      size: 22,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _outfit(19)),
                      Text(
                        [if (s.category.isNotEmpty) s.category, if (s.city.isNotEmpty) s.city].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _inter(11.5, c: color),
                      ),
                    ],
                  ),
                ),
                _Tap(
                  radius: 10,
                  onTap: () => _try(context, () => _a.update(s.id, {'favorite': !s.favorite})),
                  child: SizedBox(
                    width: 34,
                    height: 34,
                    child: Icon(s.favorite ? CupertinoIcons.heart_fill : CupertinoIcons.heart, size: 16, color: s.favorite ? _burgundyGlow : Colors.white38),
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
                Expanded(child: _Metric(label: 'Outstanding', value: Fmt.egp(s.outstanding), color: s.outstanding > 0 ? AppColors.amber : AppColors.jade)),
                const SizedBox(width: 8),
                Expanded(child: _Metric(label: 'Orders', value: '${s.orders.length}', color: AppColors.cyan)),
                const SizedBox(width: 8),
                Expanded(child: _Metric(label: 'Lead time', value: '${s.leadTimeDays}d', color: AppColors.aurum)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _Segmented(
                items: const ['overview', 'orders', 'payments'],
                labels: const {'overview': 'Overview', 'orders': 'Orders', 'payments': 'Payments'},
                counts: {'orders': s.orders.length, 'payments': s.payments.length},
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
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                fit: StackFit.expand,
                children: [...previous, if (current != null) current],
              ),
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween<Offset>(begin: const Offset(0.03, 0), end: Offset.zero).animate(a), child: c),
              ),
              child: KeyedSubtree(
                key: ValueKey(_tab),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: content,
                ),
              ),
            ),
          ),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              children: [
                _DeleteInline(onConfirm: () => _delete(s)),
                Wrap(
                  spacing: 8,
                  children: [
                    _Btn(label: 'Edit', icon: CupertinoIcons.pencil, color: AppColors.textSecondary, onTap: () async => _showEdit(context, s)),
                    _Btn(label: 'New order', icon: CupertinoIcons.doc_text, filled: true, onTap: () async => _showOrder(context, s.id)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _staggered(List<Widget> items) => [
    for (var i = 0; i < items.length; i++) ...[
      _FadeSlide(delay: Duration(milliseconds: 45 * i), dy: 10, child: items[i]),
      if (i != items.length - 1) const SizedBox(height: 12),
    ],
  ];

  Widget _overviewTab(AppSupplier s) {
    final dirty = _notes.text.trim() != s.notes.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _staggered([
        _Panel(
          title: 'Contact',
          icon: CupertinoIcons.person_fill,
          child: Column(
            children: [
              _contactRow(CupertinoIcons.person, 'Contact', s.contactName),
              _contactRow(CupertinoIcons.phone, 'Phone', s.phone, mono: true, copy: true),
              _contactRow(CupertinoIcons.mail, 'Email', s.email, copy: true),
              _contactRow(CupertinoIcons.location, 'Address', [if (s.address.isNotEmpty) s.address, if (s.city.isNotEmpty) s.city].join(', ')),
            ],
          ),
        ),
        _Panel(
          title: 'Terms & rating',
          icon: CupertinoIcons.doc_text,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 16,
                runSpacing: 12,
                children: [
                  _KV('Payment', _termsLabel(s.paymentTerms)),
                  _KV('Lead time', '${s.leadTimeDays} days', mono: true),
                  _KV('Opening balance', Fmt.egp(s.openingBalance), mono: true),
                  _KV('Supplier since', s.createdAt > 0 ? Fmt.date(_ms(s.createdAt)) : '—'),
                ],
              ),
              const SizedBox(height: 14),
              const _Label('Your rating'),
              _StarsInteractive(
                rating: s.rating,
                size: 22,
                onChanged: (v) => _try(
                  context,
                      () => _a.update(s.id, {'rating': s.rating == v ? 0.0 : v}),
                  title: 'Rating updated',
                  message: '${s.name} · ${s.rating == v ? 0 : v.toInt()}/5',
                ),
              ),
            ],
          ),
        ),
        _Panel(
          title: 'Supplies',
          icon: CupertinoIcons.cube_box,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSize(
                duration: _med,
                curve: _ease,
                alignment: Alignment.topCenter,
                child: s.products.isEmpty
                    ? Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('No products listed yet.', style: _inter(11.5, c: AppColors.textTertiary)))
                    : Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final p in s.products)
                        _Tag(p, onRemove: () => _try(context, () => _a.update(s.id, {'products': s.products.where((e) => e != p).toList()}))),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(child: _Field(controller: _prod, hint: 'Add a product', icon: CupertinoIcons.add, onSubmitted: (_) => _addProduct(s))),
                  const SizedBox(width: 8),
                  _Btn(label: 'Add', onTap: () => _addProduct(s)),
                ],
              ),
            ],
          ),
        ),
        _Panel(
          title: 'Account',
          icon: CupertinoIcons.gear,
          child: Column(
            children: [
              _SwitchRow(
                icon: CupertinoIcons.bus,
                title: 'Active supplier',
                subtitle: 'Inactive vendors stay on file but fade out',
                color: AppColors.jade,
                value: s.active,
                onChanged: (v) => _try(context, () => _a.update(s.id, {'active': v})),
              ),
            ],
          ),
        ),
        _Panel(
          title: 'Notes',
          icon: CupertinoIcons.doc_text,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Field(controller: _notes, hint: 'Negotiated discounts, delivery quirks, account manager…', maxLines: 3, onChanged: (_) => setState(() {})),
              AnimatedSize(
                duration: _med,
                curve: _ease,
                alignment: Alignment.topCenter,
                child: dirty
                    ? Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _Btn(label: 'Save notes', icon: CupertinoIcons.checkmark, filled: true, onTap: () => _try(context, () => _a.update(s.id, {'notes': _notes.text.trim()}), title: 'Notes saved', message: s.name)),
                  ),
                )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _contactRow(IconData icon, String label, String value, {bool mono = false, bool copy = false}) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return _Tap(
      radius: 10,
      onTap: copy ? () => _copy(context, label, value) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.04), borderRadius: BorderRadius.circular(9)),
              child: Icon(icon, size: 14, color: AppColors.textTertiary),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label.toUpperCase(), style: _inter(9, c: AppColors.textTertiary, ls: 1)),
                  const SizedBox(height: 2),
                  Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: mono ? _mono(12.5) : _inter(12.5, c: AppColors.textPrimary)),
                ],
              ),
            ),
            if (copy) const Icon(CupertinoIcons.doc_on_doc, size: 13, color: Colors.white38),
          ],
        ),
      ),
    );
  }

  Widget _ordersTab(AppSupplier s) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('${s.orders.length} order${s.orders.length == 1 ? '' : 's'} · ${s.openOrders} open', style: _inter(11.5, c: AppColors.textTertiary)),
            const Spacer(),
            _Btn(label: 'New order', icon: CupertinoIcons.add, onTap: () async => _showOrder(context, s.id)),
          ],
        ),
        const SizedBox(height: 12),
        if (s.orders.isEmpty)
          _MiniEmpty(icon: CupertinoIcons.cube_box, title: 'No purchase orders yet', text: 'Place the first order to start tracking deliveries and payables.')
        else
          ..._staggered([for (final o in s.orders) _OrderTile(key: ValueKey(o.id), s: s, o: o, actions: _a)]),
      ],
    );
  }

  Widget _paymentsTab(AppSupplier s) {
    final billed = s.billedTotal;
    final progress = billed > 0 ? (s.paidTotal / billed).clamp(0.0, 1.0) : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _staggered([
        _Panel(
          title: 'Balance',
          icon: CupertinoIcons.creditcard,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: s.outstanding),
                    duration: const Duration(milliseconds: 700),
                    curve: _ease,
                    builder: (_, v, __) => Text(Fmt.egp(v), style: _mono(22, c: s.outstanding > 0 ? AppColors.amber : AppColors.jade, w: FontWeight.w600)),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(s.outstanding > 0 ? 'outstanding' : 'settled', style: _inter(11, c: AppColors.textTertiary)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _ProgressBar(value: progress, color: AppColors.jade),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text('Paid ${Fmt.egp(s.paidTotal)}', style: _mono(10, c: AppColors.jade)),
                  const Spacer(),
                  Text('Invoiced ${Fmt.egp(billed)}', style: _mono(10, c: AppColors.textTertiary)),
                ],
              ),
              if (s.pendingDeliveryTotal > 0) ...[
                const SizedBox(height: 4),
                Text('${Fmt.egp(s.pendingDeliveryTotal)} on open orders — added to the balance once delivered', style: _inter(10.5, c: AppColors.cyan)),
              ],
              if (s.openingBalance > 0) ...[
                const SizedBox(height: 4),
                Text('Includes ${Fmt.egp(s.openingBalance)} opening balance', style: _inter(10.5, c: AppColors.textDisabled)),
              ],
            ],
          ),
        ),
        _Panel(
          title: 'Record payment',
          icon: CupertinoIcons.add,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Field(
                controller: _payAmt,
                hint: '0',
                prefix: 'EGP  ',
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                onSubmitted: (_) => _pay(s),
              ),
              if (s.outstanding > 0) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _PickChip(label: 'Pay full balance', icon: CupertinoIcons.checkmark_circle, selected: false, onTap: () => setState(() => _payAmt.text = _num(s.outstanding))),
                    if (s.outstanding > 1)
                      _PickChip(label: 'Half', selected: false, onTap: () => setState(() => _payAmt.text = _num((s.outstanding / 2).roundToDouble()))),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              const _Label('Method'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final m in _methods) _PickChip(label: m, selected: _method == m, onTap: () => setState(() => _method = m))],
              ),
              const SizedBox(height: 12),
              _Field(controller: _payNote, hint: 'Reference or note (optional)', icon: CupertinoIcons.doc_text),
              const SizedBox(height: 12),
              Align(alignment: AlignmentDirectional.centerEnd, child: _Btn(label: 'Record payment', icon: CupertinoIcons.checkmark, filled: true, color: AppColors.jade, onTap: () => _pay(s))),
            ],
          ),
        ),
        _Panel(
          title: 'History',
          icon: CupertinoIcons.clock,
          child: s.payments.isEmpty
              ? Text('No payments recorded yet.', style: _inter(11.5, c: AppColors.textTertiary))
              : Column(
            children: [
              for (final p in s.payments)
                Padding(
                  key: ValueKey(p.id),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.025),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(p.createdAt > 0 ? Fmt.dateTime(_ms(p.createdAt)) : '—', style: _mono(10.5)),
                              const SizedBox(height: 2),
                              Text([p.method, if (p.note.isNotEmpty) p.note].join('  ·  '), maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10.5, c: AppColors.textTertiary)),
                            ],
                          ),
                        ),
                        Text(Fmt.egp(p.amount), style: _mono(12, c: AppColors.jade, w: FontWeight.w600)),
                        _Tap(
                          radius: 8,
                          onTap: () => _try(context, () => _a.deletePayment(s.id, p.id), title: 'Payment removed', message: Fmt.egp(p.amount)),
                          child: const SizedBox(width: 30, height: 30, child: Icon(CupertinoIcons.xmark, size: 13, color: Colors.white38)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

class _OrderTile extends StatefulWidget {
  const _OrderTile({super.key, required this.s, required this.o, required this.actions});
  final AppSupplier s;
  final AppSupplierOrder o;
  final SupplierActions actions;

  @override
  State<_OrderTile> createState() => _OrderTileState();
}

class _OrderTileState extends State<_OrderTile> {
  bool _open = false;

  Future<void> _status(String st, String title) =>
      _try(context, () => widget.actions.setOrderStatus(widget.s.id, widget.o.id, st), title: title, message: '${widget.o.number} · ${widget.s.name}');

  @override
  Widget build(BuildContext context) {
    final o = widget.o;
    final st = _orderSt(o.status);
    final overdue = o.isOpen && o.expectedAt > 0 && _ms(o.expectedAt).isBefore(DateTime.now());
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: _open ? 0.045 : 0.025),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _open ? st.color.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        children: [
          _Tap(
            radius: 14,
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  AnimatedRotation(
                    turns: _open ? 0.25 : 0,
                    duration: _fast,
                    child: const Icon(CupertinoIcons.chevron_right, size: 14, color: Colors.white38),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(o.number, style: _mono(11.5, c: AppColors.aurum, w: FontWeight.w600)),
                            const SizedBox(width: 8),
                            _OrderChip(st),
                            if (overdue) ...[const SizedBox(width: 6), const _Badge(label: 'Overdue', color: AppColors.crimson, icon: CupertinoIcons.exclamationmark_triangle)],
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (o.createdAt > 0) Fmt.date(_ms(o.createdAt)),
                            '${o.items.length} item${o.items.length == 1 ? '' : 's'}',
                            if (o.isOpen && o.expectedAt > 0) 'ETA ${Fmt.date(_ms(o.expectedAt))}',
                          ].join('  ·  '),
                          style: _inter(10.5, c: Colors.white38),
                        ),
                      ],
                    ),
                  ),
                  Text(Fmt.egp(o.total), style: _mono(12, w: FontWeight.w600)),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: _med,
            curve: _ease,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
                  const SizedBox(height: 10),
                  for (final i in o.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          const Icon(CupertinoIcons.cube_box, size: 11, color: Colors.white38),
                          const SizedBox(width: 8),
                          Expanded(child: Text(i.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11.5, c: AppColors.textPrimary))),
                          if (o.receivedQty > 0) ...[
                            Text('${i.received}/${i.qty}', style: _mono(10, c: i.fullyReceived ? AppColors.jade : AppColors.aurum, w: FontWeight.w600)),
                          ] else
                            Text('×${i.qty}', style: _mono(10, c: AppColors.textTertiary)),
                          const SizedBox(width: 10),
                          Text(Fmt.egp(i.total), style: _mono(10.5)),
                        ],
                      ),
                    ),
                  if (o.receivedQty > 0 && o.status != 'received') ...[
                    const SizedBox(height: 2),
                    _ProgressBar(value: o.progress, color: AppColors.aurum),
                    const SizedBox(height: 6),
                    Text('${o.receivedQty} of ${o.orderedQty} units received · ${Fmt.egp(o.pendingValue)} still pending', style: _inter(10.5, c: AppColors.textTertiary)),
                  ],
                  if (o.receipts.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('DELIVERIES', style: _inter(9, c: AppColors.textTertiary, ls: 1, w: FontWeight.w500)),
                    const SizedBox(height: 4),
                    for (final r in o.receipts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                [
                                  if (r.at > 0) Fmt.dateTime(_ms(r.at)),
                                  '${r.lines.fold<int>(0, (a, l) => a + l.qty)} units',
                                  if (r.invoiceNo.isNotEmpty) 'Inv ${r.invoiceNo}',
                                  if (r.lines.any((l) => !l.stocked && l.index >= 0 && l.index < o.items.length && o.items[l.index].awaitingStock > 0)) 'waiting to be added to inventory',
                                ].join('  ·  '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _inter(10, c: AppColors.textTertiary),
                              ),
                            ),
                            Text(Fmt.egp(r.billed), style: _mono(10, c: AppColors.jade)),
                          ],
                        ),
                      ),
                  ],
                  if (o.notes.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(o.notes, style: _inter(11, c: AppColors.textTertiary, h: 1.4)),
                  ],
                  if (o.status == 'received' && o.receivedAt > 0) ...[
                    const SizedBox(height: 4),
                    Text('Received ${Fmt.dateTime(_ms(o.receivedAt))}', style: _mono(10, c: AppColors.jade)),
                  ],
                  if (o.isOpen) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        _Btn(label: o.isPartial ? 'Close remaining' : 'Cancel', icon: CupertinoIcons.xmark_circle, color: AppColors.crimson, onTap: () => _status('cancelled', o.isPartial ? 'Remaining items cancelled' : 'Order cancelled')),
                        if (o.status == 'placed') _Btn(label: 'Mark shipped', icon: CupertinoIcons.bus, color: AppColors.cyan, onTap: () => _status('shipped', 'Order shipped')),
                        _Btn(label: 'Receive items', icon: CupertinoIcons.checkmark_circle, color: AppColors.jade, filled: true, onTap: () async => _showReceive(context, widget.s.id, o.id)),
                      ],
                    ),
                  ],
                  if (o.status == 'cancelled') ...[
                    const SizedBox(height: 10),
                    Align(alignment: AlignmentDirectional.centerEnd, child: _Btn(label: 'Reopen', icon: CupertinoIcons.refresh, color: AppColors.amber, onTap: () => _status('placed', 'Order reopened'))),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderChip extends StatelessWidget {
  const _OrderChip(this.st);
  final _OSt st;

  @override
  Widget build(BuildContext context) => _Badge(label: st.label, color: st.color, icon: st.icon);
}

// ───────────────────────── Add / Edit Supplier Drawer Wizard ─────────────────────────
class _SupplierDrawer extends ConsumerStatefulWidget {
  const _SupplierDrawer({this.edit});
  final AppSupplier? edit;

  @override
  ConsumerState<_SupplierDrawer> createState() => _SupplierDrawerState();
}

class _SupplierDrawerState extends ConsumerState<_SupplierDrawer> {
  final _name = TextEditingController();
  final _category = TextEditingController();
  final _city = TextEditingController();
  final _address = TextEditingController();
  final _contact = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _balance = TextEditingController();
  final _notes = TextEditingController();
  final _prodC = TextEditingController();

  int _step = 0;
  int _dir = 1;
  String? _error;
  List<String> _products = [];
  int _termsDays = 30;
  int _lead = 3;
  double _rating = 0;
  bool _favorite = false;

  bool get _editing => widget.edit != null;

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _name.text = e.name;
      _category.text = e.category;
      _city.text = e.city;
      _address.text = e.address;
      _contact.text = e.contactName;
      _phone.text = e.phone;
      _email.text = e.email;
      _balance.text = e.openingBalance > 0 ? _num(e.openingBalance) : '';
      _notes.text = e.notes;
      _products = [...e.products];
      _termsDays = e.paymentTerms;
      _lead = e.leadTimeDays;
      _rating = e.rating;
      _favorite = e.favorite;
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _category, _city, _address, _contact, _phone, _email, _balance, _notes, _prodC]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _validate(int step) {
    if (step == 0) {
      if (_name.text.trim().isEmpty) return 'Enter the supplier name.';
      if (_category.text.trim().isEmpty) return 'Pick or type a category.';
      if (!_editing) {
        final all = ref.read(suppliersProvider).asData?.value ?? const <AppSupplier>[];
        final n = _name.text.trim().toLowerCase();
        if (all.any((s) => s.name.trim().toLowerCase() == n)) return 'A supplier with this name already exists.';
      }
    }
    if (step == 1) {
      if (_contact.text.trim().isEmpty) return 'Add a contact person.';
      if (_phone.text.replaceAll(RegExp(r'\D'), '').length < 7) return 'Enter a valid phone number.';
      final em = _email.text.trim();
      if (em.isNotEmpty && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(em)) return 'That email does not look right.';
    }
    return null;
  }

  void _go(int delta) {
    final err = delta > 0 ? _validate(_step) : null;
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() {
      _dir = delta;
      _step = (_step + delta).clamp(0, 2);
      _error = null;
    });
  }

  void _addProduct([String? v]) {
    final p = (v ?? _prodC.text).trim();
    if (p.isEmpty) return;
    setState(() {
      if (!_products.any((e) => e.toLowerCase() == p.toLowerCase())) _products.add(p);
      _prodC.clear();
    });
  }

  Future<void> _submit() async {
    for (var i = 0; i < 2; i++) {
      final err = _validate(i);
      if (err != null) {
        setState(() {
          _step = i;
          _dir = -1;
          _error = err;
        });
        return;
      }
    }
    if (_prodC.text.trim().isNotEmpty) _addProduct();

    final actions = ref.read(supplierActionsProvider);
    final balance = _parseD(_balance.text);
    try {
      if (_editing) {
        await actions.update(widget.edit!.id, <String, Object?>{
          'name': _name.text.trim(),
          'category': _category.text.trim(),
          'city': _city.text.trim(),
          'address': _address.text.trim(),
          'contactName': _contact.text.trim(),
          'phone': _phone.text.trim(),
          'email': _email.text.trim(),
          'products': _products,
          'paymentTerms': _termsDays,
          'leadTimeDays': _lead,
          'openingBalance': balance,
          'rating': _rating,
          'notes': _notes.text.trim(),
          'favorite': _favorite,
        });
      } else {
        await actions.create(
          name: _name.text.trim(),
          category: _category.text.trim(),
          city: _city.text.trim(),
          address: _address.text.trim(),
          contactName: _contact.text.trim(),
          phone: _phone.text.trim(),
          email: _email.text.trim(),
          products: _products,
          paymentTerms: _termsDays,
          leadTimeDays: _lead,
          openingBalance: balance,
          rating: _rating,
          notes: _notes.text.trim(),
          favorite: _favorite,
        );
      }
      if (!mounted) return;
      Toast.show(context, title: _editing ? 'Supplier updated' : 'Supplier added', message: _name.text.trim());
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    const stepTitles = ['Company', 'Contact', 'Terms'];
    const stepHints = ['Who they are and what they supply', 'Who you deal with day to day', 'Payment, delivery and your notes'];
    final color = _catColor(_category.text);

    Widget body;
    switch (_step) {
      case 0:
        body = _stepCompany();
        break;
      case 1:
        body = _stepContact();
        break;
      default:
        body = _stepTerms();
    }

    return _DrawerShell(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 0),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: _burgundyMain.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(13)),
                  child: Center(
                    child: _SupplyVisual(
                      category: _category.text,
                      products: _products,
                      name: _name.text,
                      notes: _notes.text,
                      size: 20,
                      color: _burgundyGlow,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_editing ? 'Edit supplier' : 'Add supplier', style: _outfit(18)),
                      AnimatedSwitcher(
                        duration: _med,
                        switchInCurve: _ease,
                        switchOutCurve: Curves.easeIn,
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(begin: Offset(0, 0.2 * _dir), end: Offset.zero).animate(anim),
                            child: child,
                          ),
                        ),
                        child: Text(stepHints[_step], key: ValueKey(_step), style: _inter(11, c: AppColors.textTertiary)),
                      ),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _StepBar(step: _step, labels: stepTitles),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: _Preview(
              name: _name.text.trim(),
              category: _category.text.trim(),
              products: _products,
              notes: _notes.text.trim(),
              sub: [if (_city.text.trim().isNotEmpty) _city.text.trim(), if (_phone.text.trim().isNotEmpty) _phone.text.trim()].join('  ·  '),
              color: color,
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 340),
              switchInCurve: _ease,
              switchOutCurve: Curves.easeInCubic,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                fit: StackFit.expand,
                children: [...previous, if (current != null) current],
              ),
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween<Offset>(begin: Offset(0.08 * _dir, 0), end: Offset.zero).animate(a), child: c),
              ),
              child: KeyedSubtree(
                key: ValueKey(_step),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                  child: body,
                ),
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
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(CupertinoIcons.exclamationmark_triangle, size: 13, color: AppColors.crimson),
                  const SizedBox(width: 7),
                  Expanded(child: Text(_error!, style: _inter(11.5, c: AppColors.crimson))),
                ],
              ),
            ),
          ),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
            child: Row(
              children: [
                AnimatedSwitcher(
                  duration: _fast,
                  transitionBuilder: (c, a) => FadeTransition(opacity: a, child: c),
                  child: _step == 0
                      ? _Btn(key: const ValueKey('cancel'), label: 'Cancel', color: AppColors.textTertiary, onTap: () async => Navigator.of(context).pop())
                      : _Btn(key: const ValueKey('back'), label: 'Back', icon: CupertinoIcons.chevron_left, color: AppColors.textSecondary, onTap: () async => _go(-1)),
                ),
                const Spacer(),
                Text('${_step + 1} / 3', style: _mono(10.5, c: AppColors.textTertiary)),
                const SizedBox(width: 14),
                _step < 2
                    ? _Btn(label: 'Continue', icon: CupertinoIcons.arrow_right, filled: true, onTap: () async => _go(1))
                    : _Btn(label: _editing ? 'Save changes' : 'Add supplier', icon: CupertinoIcons.checkmark, filled: true, onTap: _submit),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stepCompany() {
    final cats = <String>{..._categories, if (_category.text.trim().isNotEmpty) _category.text.trim()}.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Label('Supplier name'),
        _Field(controller: _name, hint: 'e.g. Delta Auto Parts', icon: CupertinoIcons.cube_box, onChanged: (_) => setState(() => _error = null)),
        const SizedBox(height: 16),
        const _Label('Category'),
        _Field(controller: _category, hint: 'Pick below or type your own', icon: CupertinoIcons.tag, onChanged: (_) => setState(() => _error = null)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in cats)
              _PickChip(label: c, selected: _category.text.trim().toLowerCase() == c.toLowerCase(), color: _catColor(c), onTap: () => setState(() => _category.text = c)),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Label('City'),
                  _Field(controller: _city, hint: 'Cairo', icon: CupertinoIcons.location, onChanged: (_) => setState(() {})),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Label('Address (optional)'),
                  _Field(controller: _address, hint: 'Street, district'),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const _Label('What they supply'),
        AnimatedSize(
          duration: _med,
          curve: _ease,
          alignment: Alignment.topCenter,
          child: _products.isEmpty
              ? const SizedBox(width: double.infinity)
              : Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final p in _products) _Tag(p, onRemove: () => setState(() => _products.remove(p)))],
            ),
          ),
        ),
        Row(
          children: [
            Expanded(child: _Field(controller: _prodC, hint: 'Add a product and press enter', icon: CupertinoIcons.cube_box, onSubmitted: (_) => _addProduct())),
            const SizedBox(width: 8),
            _Btn(label: 'Add', onTap: () async => _addProduct()),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in _productIdeas.where((e) => !_products.contains(e)).take(10))
              _PickChip(label: p, icon: CupertinoIcons.add, selected: false, onTap: () => _addProduct(p)),
          ],
        ),
      ],
    );
  }

  Widget _stepContact() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Label('Contact person'),
        _Field(controller: _contact, hint: 'Full name', icon: CupertinoIcons.person, onChanged: (_) => setState(() => _error = null)),
        const SizedBox(height: 16),
        const _Label('Phone'),
        _Field(
          controller: _phone,
          hint: '+20 100 000 0000',
          icon: CupertinoIcons.phone,
          keyboard: TextInputType.phone,
          formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+\s-]'))],
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: 16),
        const _Label('Email (optional)'),
        _Field(controller: _email, hint: 'orders@supplier.com', icon: CupertinoIcons.mail, keyboard: TextInputType.emailAddress, onChanged: (_) => setState(() => _error = null)),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.cyan.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.cyan.withValues(alpha: 0.2)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(CupertinoIcons.doc_on_doc, size: 14, color: AppColors.cyan),
              const SizedBox(width: 10),
              Expanded(child: Text('Phone and email can be copied with one tap from the supplier card and detail panel.', style: _inter(11.5, h: 1.45))),
            ],
          ),
        ),
      ],
    );
  }

  Widget _stepTerms() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Label('Payment terms'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final t in _terms) _PickChip(label: _termsLabel(t), selected: _termsDays == t, onTap: () => setState(() => _termsDays = t))],
        ),
        const SizedBox(height: 16),
        const _Label('Typical lead time'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [for (final d in _leads) _PickChip(label: '${d}d', selected: _lead == d, onTap: () => setState(() => _lead = d))],
        ),
        const SizedBox(height: 16),
        const _Label('Opening balance (what you already owe)'),
        _Field(
          controller: _balance,
          hint: '0',
          prefix: 'EGP  ',
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            const _Label('Your rating'),
            const Spacer(),
            Text(_rating > 0 ? '${_rating.toInt()} / 5' : 'Unrated', style: _mono(10.5, c: AppColors.aurum)),
          ],
        ),
        _StarsInteractive(
          rating: _rating,
          size: 24,
          onChanged: (v) => setState(() => _rating = _rating == v ? 0 : v),
        ),
        const SizedBox(height: 16),
        _SwitchRow(
          icon: CupertinoIcons.heart,
          title: 'Mark as favorite',
          subtitle: 'Pinned for quick access',
          color: AppColors.crimson,
          value: _favorite,
          onChanged: (v) => setState(() => _favorite = v),
        ),
        const SizedBox(height: 16),
        const _Label('Notes (optional)'),
        _Field(controller: _notes, hint: 'Discounts, delivery days, account manager…', maxLines: 3),
      ],
    );
  }
}

class _StepBar extends StatelessWidget {
  const _StepBar({required this.step, required this.labels});
  final int step;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          _node(i),
          if (i != labels.length - 1)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: SizedBox(
                  height: 3,
                  child: Stack(
                    children: [
                      Container(color: Colors.white.withValues(alpha: 0.07)),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: i < step ? 1 : 0),
                        duration: const Duration(milliseconds: 500),
                        curve: _ease,
                        builder: (_, t, __) => Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(widthFactor: t, child: Container(height: 3, color: _burgundyMain)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  Widget _node(int i) {
    final done = i < step;
    final cur = i == step;
    final reached = i <= step;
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
            color: reached ? _burgundyMain.withValues(alpha: cur ? 0.22 : 0.14) : const Color(0xFF181C24),
            border: Border.all(color: reached ? _burgundyMain.withValues(alpha: cur ? 1 : 0.5) : Colors.white.withValues(alpha: 0.1), width: cur ? 1.5 : 1),
            boxShadow: [BoxShadow(color: _burgundyMain.withValues(alpha: cur ? 0.35 : 0), blurRadius: 12)],
          ),
          child: AnimatedSwitcher(
            duration: _fast,
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: done
                ? const Icon(CupertinoIcons.checkmark, key: ValueKey('c'), size: 13, color: Colors.white)
                : Text('${i + 1}', key: ValueKey('n$i'), style: _mono(10.5, c: reached ? Colors.white : AppColors.textDisabled, w: FontWeight.w600)),
          ),
        ),
        const SizedBox(width: 8),
        AnimatedDefaultTextStyle(
          duration: _fast,
          style: _inter(11.5, c: cur ? AppColors.textPrimary : (reached ? AppColors.textSecondary : AppColors.textDisabled), w: cur ? FontWeight.w600 : FontWeight.w400),
          child: Text(labels[i]),
        ),
      ],
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    required this.name,
    required this.category,
    required this.products,
    this.notes = '',
    required this.sub,
    required this.color,
  });
  final String name;
  final String category;
  final List<String> products;
  final String notes;
  final String sub;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final infoParts = [
      if (category.isNotEmpty) category,
      if (products.isNotEmpty) products.take(2).join(', '),
      if (sub.isNotEmpty) sub,
    ].join('  ·  ');

    final hasSpecificSupply = _detectSupplyKind(
      category: category,
      products: products,
      name: name,
      notes: notes,
    ) !=
        _SupplyKind.general;

    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          AnimatedContainer(
            duration: _med,
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
            child: Center(
              child: hasSpecificSupply
                  ? _SupplyVisual(
                category: category,
                products: products,
                name: name,
                notes: notes,
                size: 17,
                color: color,
              )
                  : (name.isEmpty
                  ? Icon(CupertinoIcons.cube_box, size: 16, color: color)
                  : Text(_initials(name), style: _outfit(13, c: color))),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'New supplier' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _inter(13, c: name.isEmpty ? AppColors.textDisabled : AppColors.textPrimary, w: FontWeight.w500),
                ),
                Text(
                  infoParts.isEmpty ? 'Live preview' : infoParts,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _inter(10.5, c: AppColors.textTertiary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── Order Dialog ─────────────────────────
class _OrderDialog extends ConsumerStatefulWidget {
  const _OrderDialog({required this.supplierId});
  final String supplierId;

  @override
  ConsumerState<_OrderDialog> createState() => _OrderDialogState();
}

class _OrderDialogState extends ConsumerState<_OrderDialog> {
  final _name = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _price = TextEditingController();
  final _notes = TextEditingController();
  final List<AppSupplierItem> _items = [];
  DateTime? _expected;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _qty.dispose();
    _price.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _addItem() {
    final n = _name.text.trim();
    if (n.isEmpty) {
      setState(() => _error = 'Enter the item name.');
      return;
    }
    final q = math.max(1, int.tryParse(_qty.text.trim()) ?? 1);
    final p = _parseD(_price.text);
    // Ürün adı envanterde TEK bir ürünle eşleşiyorsa kalemi productId/SKU ile bağla.
    final inv = ref.read(inventoryProvider).asData?.value ?? const <AppProduct>[];
    final hit = StockPlanner.matchProduct(AppSupplierItem(name: n, qty: q, unitPrice: p), inv);
    setState(() {
      _items.add(AppSupplierItem(productId: hit?.id ?? '', sku: hit?.sku ?? '', name: n, qty: q, unitPrice: p));
      _name.clear();
      _qty.text = '1';
      _price.clear();
      _error = null;
    });
  }

  void _addProduct(AppProduct p) {
    final sq = p.suggestedOrderQty.ceil();
    setState(() {
      _items.add(AppSupplierItem(
        productId: p.id,
        sku: p.sku,
        name: p.name,
        qty: math.max(1, sq),
        unitPrice: p.costPrice,
      ));
      _error = null;
    });
  }

  Future<void> _pickDate(DateTime initial) async {
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (d != null && mounted) setState(() => _expected = d);
  }

  Future<void> _submit(AppSupplier s, int existingMax, DateTime expected) async {
    if (_name.text.trim().isNotEmpty) _addItem();
    if (_items.isEmpty) {
      setState(() => _error = 'Add at least one item to the order.');
      return;
    }
    try {
      final number = await ref.read(supplierActionsProvider).placeOrder(
        s.id,
        items: _items,
        expectedAt: expected.millisecondsSinceEpoch,
        notes: _notes.text.trim(),
        existingMax: existingMax,
      );
      if (!mounted) return;
      final total = _items.fold<double>(0, (a, i) => a + i.total);
      Toast.show(context, title: 'Order $number placed', message: '${s.name} · ${Fmt.egp(total)}');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not place order: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[];
    AppSupplier? s;
    for (final e in all) {
      if (e.id == widget.supplierId) {
        s = e;
        break;
      }
    }
    if (s == null) return const SizedBox.shrink();

    final existingMax = all.fold<int>(0, (m, x) => x.orders.fold<int>(m, (mm, o) => math.max(mm, _codeNum(o.number))));
    final expected = _expected ?? DateTime.now().add(Duration(days: s.leadTimeDays));
    final total = _items.fold<double>(0, (a, i) => a + i.total);
    final dueText = s.paymentTerms == 0 ? 'Cash on delivery' : 'Payment due ${Fmt.date(expected.add(Duration(days: s.paymentTerms)))}';
    final ideas = s.products.where((p) => !_items.any((i) => i.name == p)).take(8).toList();
    final inv = ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[];
    final linked = inv.where((p) => p.active && p.supplierId == s!.id && !_items.any((i) => i.productId == p.id)).take(12).toList();

    return _DialogShell(
      maxWidth: 580,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: AppColors.cyan.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(CupertinoIcons.cube_box, size: 18, color: AppColors.cyan),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('New purchase order', style: _outfit(18)),
                      Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11.5, c: _catColor(s.category))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 18),
            const _Label('Items'),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _items.isEmpty
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  children: [
                    for (var i = 0; i < _items.length; i++)
                      Padding(
                        key: ValueKey('${_items[i].name}$i'),
                        padding: const EdgeInsets.only(bottom: 6),
                        child: _FadeSlide(
                          dy: 8,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.03),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
                            ),
                            child: Row(
                              children: [
                                Tooltip(
                                  message: _items[i].productId.isEmpty ? 'New item — after delivery, add it from Inventory → Add product' : 'Linked to inventory',
                                  child: Icon(_items[i].productId.isEmpty ? CupertinoIcons.exclamationmark_circle : CupertinoIcons.link, size: 12, color: _items[i].productId.isEmpty ? AppColors.amber : AppColors.jade),
                                ),
                                const SizedBox(width: 8),
                                Expanded(child: Text(_items[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12, c: AppColors.textPrimary))),
                                Text('×${_items[i].qty}', style: _mono(10, c: AppColors.textTertiary)),
                                const SizedBox(width: 10),
                                Text(Fmt.egp(_items[i].total), style: _mono(11)),
                                _Tap(
                                  radius: 8,
                                  onTap: () => setState(() => _items.removeAt(i)),
                                  child: const SizedBox(width: 30, height: 30, child: Icon(CupertinoIcons.xmark, size: 13, color: Colors.white38)),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Row(
              children: [
                Expanded(flex: 5, child: _Field(controller: _name, hint: 'Item name', icon: CupertinoIcons.cube_box, onSubmitted: (_) => _addItem())),
                const SizedBox(width: 6),
                SizedBox(width: 56, child: _Field(controller: _qty, hint: 'Qty', keyboard: TextInputType.number, formatters: [FilteringTextInputFormatter.digitsOnly])),
                const SizedBox(width: 6),
                SizedBox(
                  width: 96,
                  child: _Field(
                    controller: _price,
                    hint: 'Unit price',
                    keyboard: const TextInputType.numberWithOptions(decimal: true),
                    formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    onSubmitted: (_) => _addItem(),
                  ),
                ),
                const SizedBox(width: 6),
                _IconAction(icon: CupertinoIcons.add, tooltip: 'Add item', color: _burgundyMain, size: 42, onTap: _addItem),
              ],
            ),
            if (linked.isNotEmpty) ...[
              const SizedBox(height: 10),
              const _Label('From inventory (linked to this supplier)'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in linked)
                    _PickChip(
                      label: p.onOrder > 0 ? '${p.name} · ${p.onOrder.ceil()} on order' : p.name,
                      icon: CupertinoIcons.add,
                      selected: false,
                      color: p.onOrder > 0 ? AppColors.cyan : null,
                      onTap: () => _addProduct(p),
                    ),
                ],
              ),
            ],
            if (ideas.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final p in ideas) _PickChip(label: p, icon: CupertinoIcons.add, selected: false, onTap: () => setState(() => _name.text = p))],
              ),
            ],
            const SizedBox(height: 16),
            _PickTile(
              label: 'Expected delivery',
              value: Fmt.date(expected),
              icon: CupertinoIcons.calendar,
              onTap: () => _pickDate(expected),
            ),
            const SizedBox(height: 6),
            Text('${s.leadTimeDays}-day lead time · $dueText', style: _inter(10.5, c: AppColors.textTertiary)),
            const SizedBox(height: 14),
            const _Label('Notes (optional)'),
            _Field(controller: _notes, hint: 'Delivery instructions, discount agreed…', maxLines: 2),
            const SizedBox(height: 16),
            Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
            const SizedBox(height: 12),
            Row(
              children: [
                Text('ORDER TOTAL', style: _inter(10, c: AppColors.textTertiary, ls: 1.2, w: FontWeight.w500)),
                const Spacer(),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: total),
                  duration: const Duration(milliseconds: 500),
                  curve: _ease,
                  builder: (_, v, __) => Text(Fmt.egp(v), style: _mono(18, c: _burgundyMain, w: FontWeight.w600)),
                ),
              ],
            ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: _inter(11.5, c: AppColors.crimson))),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _Btn(label: 'Cancel', color: AppColors.textTertiary, onTap: () async => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _Btn(label: 'Place order', icon: CupertinoIcons.checkmark, filled: true, onTap: () => _submit(s!, existingMax, expected)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Receive Dialog (partial receiving) ─────────────────────────
class _ReceiveDialog extends ConsumerStatefulWidget {
  const _ReceiveDialog({required this.supplierId, required this.orderId});
  final String supplierId;
  final String orderId;

  @override
  ConsumerState<_ReceiveDialog> createState() => _ReceiveDialogState();
}

class _ReceiveDialogState extends ConsumerState<_ReceiveDialog> {
  final Map<int, TextEditingController> _qty = {};
  final _invNo = TextEditingController();
  final _invAmt = TextEditingController();
  final _note = TextEditingController();
  String? _error;

  /// Bu teslimatın kimliği: çift gönderim / yeniden deneme ikinci teslimat ve gider üretmez.
  late final String _receiptId = ref.read(supplierActionsProvider).newReceiptId();

  /// Kayıt sürerken (ve başarıyla kapanırken) ikinci tıklama yok sayılır.
  bool _saving = false;

  /// Barkod okuyucuyla bulunan kalem (vurgulanır). Miktarlar değiştirilmez.
  int? _scanHit;

  void _onScan(String code, AppSupplierOrder o, List<AppProduct> products) {
    final look = lookupBarcode(products, code);
    if (!look.found) {
      Toast.show(context, title: 'Unknown barcode', message: '$code is not in inventory.', tone: StatusTone.warning, icon: CupertinoIcons.barcode);
      return;
    }
    final ids = {for (final p in look.matches) p.id};
    for (var i = 0; i < o.items.length; i++) {
      final it = o.items[i];
      if (it.remaining <= 0) continue;
      final m = StockPlanner.matchProduct(it, products);
      if (m != null && ids.contains(m.id)) {
        setState(() => _scanHit = i);
        Toast.show(context, title: 'On this order', message: '${it.name} — ${it.remaining} of ${it.qty} still to receive', tone: StatusTone.positive, icon: CupertinoIcons.barcode);
        return;
      }
    }
    Toast.show(context, title: 'Not on this order', message: '${look.matches.first.name} has nothing left to receive on ${o.number}.', tone: StatusTone.warning, icon: CupertinoIcons.barcode);
  }

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    _invNo.dispose();
    _invAmt.dispose();
    _note.dispose();
    super.dispose();
  }

  int _q(int i) => int.tryParse(_qty[i]?.text.trim() ?? '') ?? 0;

  Future<void> _submit(AppSupplier s, AppSupplierOrder o, List<AppProduct> products) async {
    if (_saving) return;
    final lines = <int, int>{};
    for (var i = 0; i < o.items.length; i++) {
      final q = _q(i);
      if (q <= 0) continue;
      if (q > o.items[i].remaining) {
        setState(() => _error = '${o.items[i].name}: only ${o.items[i].remaining} left to receive.');
        return;
      }
      lines[i] = q;
    }
    if (lines.isEmpty) {
      setState(() => _error = 'Enter a received quantity for at least one item.');
      return;
    }
    _saving = true;
    try {
      final r = await ref.read(supplierActionsProvider).receive(
            s.id,
            o.id,
            qtyByItem: lines,
            products: products,
            receiptId: _receiptId,
            invoiceNo: _invNo.text.trim(),
            invoiceAmount: _parseD(_invAmt.text),
            note: _note.text.trim(),
          );
      if (!mounted) return;
      final msg = [
        r.status == 'received' ? 'Fully received' : 'Partially received',
        r.billed > 0 ? '${Fmt.egp(r.billed)} added to payables and expenses' : 'No cost entered, so no expense was recorded',
        if (r.unmatched.isNotEmpty) '${r.unmatched.length} new item(s) ready in Inventory → Add product',
      ].join(' · ');
      Toast.show(context, title: r.duplicate ? '${r.number} · already recorded' : (r.stockedLines > 0 ? '${r.number} · stock updated' : '${r.number} · delivery recorded'), message: msg, tone: r.unmatched.isEmpty ? StatusTone.accent : StatusTone.warning);
      Navigator.of(context).pop();
    } catch (e) {
      _saving = false;
      if (mounted) setState(() => _error = e is StateError ? e.message : '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[];
    final products = ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[];
    AppSupplier? s;
    for (final e in all) {
      if (e.id == widget.supplierId) s = e;
    }
    AppSupplierOrder? o;
    if (s != null) {
      for (final e in s.orders) {
        if (e.id == widget.orderId) o = e;
      }
    }
    if (s == null || o == null) return const SizedBox.shrink();
    final order = o;
    for (var i = 0; i < order.items.length; i++) {
      _qty.putIfAbsent(i, () => TextEditingController(text: '${order.items[i].remaining}'));
    }

    var value = 0.0;
    for (var i = 0; i < order.items.length; i++) {
      value += _q(i).clamp(0, order.items[i].remaining) * order.items[i].unitPrice;
    }
    final invoiceAmt = _parseD(_invAmt.text);

    return BarcodeScanScope(
      captureWhileTyping: true,
      onScan: (code) => _onScan(code, order, products),
      child: _DialogShell(
      maxWidth: 600,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: AppColors.jade.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(CupertinoIcons.checkmark_circle, size: 18, color: AppColors.jade),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Receive ${order.number}', style: _outfit(18)),
                      Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11.5, c: _catColor(s.category))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Expanded(child: _Label('Items — enter what actually arrived')),
                _Tap(
                  radius: 8,
                  onTap: () => setState(() {
                    for (var i = 0; i < order.items.length; i++) {
                      _qty[i]!.text = '${order.items[i].remaining}';
                    }
                    _error = null;
                  }),
                  child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4), child: Text('Fill all', style: _inter(11, c: _burgundyGlow, w: FontWeight.w500))),
                ),
              ],
            ),
            for (var i = 0; i < order.items.length; i++)
              if (order.items[i].remaining > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AnimatedContainer(
                    duration: _med,
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                    decoration: BoxDecoration(
                      color: _scanHit == i ? AppColors.jade.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: _scanHit == i ? AppColors.jade.withValues(alpha: 0.55) : Colors.white.withValues(alpha: 0.05)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(order.items[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12, c: AppColors.textPrimary, w: FontWeight.w500)),
                              const SizedBox(height: 2),
                              Text(
                                '${order.items[i].remaining} left of ${order.items[i].qty} · ${Fmt.egp(order.items[i].unitPrice)} each · ${StockPlanner.matchProduct(order.items[i], products) != null ? 'stock will be added' : 'new item, add it to inventory after receiving'}',
                                style: _inter(10, c: StockPlanner.matchProduct(order.items[i], products) != null ? AppColors.textTertiary : AppColors.amber),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 72,
                          child: _Field(
                            controller: _qty[i]!,
                            hint: '0',
                            keyboard: TextInputType.number,
                            formatters: [FilteringTextInputFormatter.digitsOnly],
                            onChanged: (_) => setState(() => _error = null),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Supplier invoice no. (optional)'),
                      _Field(controller: _invNo, hint: 'INV-1042', icon: CupertinoIcons.number),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Invoice amount (optional)'),
                      _Field(
                        controller: _invAmt,
                        hint: _num(value),
                        prefix: 'EGP  ',
                        keyboard: const TextInputType.numberWithOptions(decimal: true),
                        formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const _Label('Note (optional)'),
            _Field(controller: _note, hint: 'Damaged box, short shipment…', maxLines: 2),
            const SizedBox(height: 14),
            Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
            const SizedBox(height: 10),
            Row(
              children: [
                Text('ADDED TO PAYABLES', style: _inter(10, c: AppColors.textTertiary, ls: 1.2, w: FontWeight.w500)),
                const Spacer(),
                Text(Fmt.egp(invoiceAmt > 0 ? invoiceAmt : value), style: _mono(18, c: _burgundyMain, w: FontWeight.w600)),
              ],
            ),
            if (invoiceAmt > 0 && (invoiceAmt - value).abs() > 0.5)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Invoice differs from PO value (${Fmt.egp(value)}) — the invoice amount is used.', style: _inter(10.5, c: AppColors.amber)),
              ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: _inter(11.5, c: AppColors.crimson))),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _Btn(label: 'Cancel', color: AppColors.textTertiary, onTap: () async => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _Btn(label: 'Confirm receipt', icon: CupertinoIcons.checkmark, filled: true, color: AppColors.jade, onTap: () => _submit(s!, order, products)),
              ],
            ),
          ],
        ),
      ),
    ),
    );
  }
}

// ───────────────────────── Shared UI Pieces ─────────────────────────
class _DrawerShell extends StatelessWidget {
  const _DrawerShell({required this.child, this.maxWidth = 540});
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
              color: const Color(0xFF101217),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
                side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
              ),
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
            color: const Color(0xFF101217),
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
            ),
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
    return _Tap(
      radius: 10,
      onTap: () => Navigator.of(context).pop(),
      child: const SizedBox(width: 34, height: 34, child: Icon(CupertinoIcons.xmark, size: 16, color: Colors.white38)),
    );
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
  const _Segmented({
    required this.items,
    required this.labels,
    required this.value,
    required this.onChanged,
    this.counts,
    this.itemWidth = 112,
  });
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
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
        ),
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
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: _burgundyMain.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final it in items)
                    SizedBox(
                      width: itemWidth,
                      height: 34,
                      child: _Tap(
                        radius: 9,
                        onTap: () => onChanged(it),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedDefaultTextStyle(
                                duration: _fast,
                                style: _inter(12,
                                    c: it == value ? Colors.white : Colors.white38,
                                    w: it == value ? FontWeight.w600 : FontWeight.w400),
                                child: Text(labels[it] ?? it),
                              ),
                              if (counts != null && counts!.containsKey(it)) ...[
                                const SizedBox(width: 6),
                                AnimatedDefaultTextStyle(
                                  duration: _fast,
                                  style: _mono(9.5, c: it == value ? _burgundyMain : Colors.white24),
                                  child: Text('${counts![it]}'),
                                ),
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 10, color: color),
          const SizedBox(width: 4),
          Text(label, style: _inter(10, c: color, w: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, {this.onRemove, this.muted = false});
  final String label;
  final VoidCallback? onRemove;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _fast,
      padding: EdgeInsets.fromLTRB(9, 4, onRemove == null ? 9 : 4, 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: muted ? 0.02 : 0.05),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.transparent),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: _inter(10.5, c: muted ? Colors.white38 : Colors.white70)),
          if (onRemove != null) ...[
            const SizedBox(width: 2),
            _Tap(
              radius: 6,
              onTap: onRemove,
              child: const SizedBox(width: 20, height: 20, child: Icon(CupertinoIcons.xmark, size: 11, color: Colors.white38)),
            ),
          ],
        ],
      ),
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: AppColors.textTertiary),
              const SizedBox(width: 8),
              Text(title.toUpperCase(), style: _inter(10, c: AppColors.textTertiary, ls: 1.2, w: FontWeight.w500)),
            ],
          ),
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
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(9, c: AppColors.textTertiary, ls: 1)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: AnimatedSwitcher(
              duration: _fast,
              child: Text(value, key: ValueKey(value), style: _mono(15, c: color, w: FontWeight.w600)),
            ),
          ),
        ],
      ),
    );
  }
}

class _KV extends StatelessWidget {
  const _KV(this.label, this.value, {this.mono = false});
  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: _inter(9.5, c: AppColors.textTertiary, ls: 1)),
          const SizedBox(height: 4),
          Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: mono ? _mono(12.5) : _inter(12.5, c: AppColors.textPrimary)),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value, required this.color});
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
              tween: Tween<double>(end: value.clamp(0.0, 1.0)),
              duration: const Duration(milliseconds: 650),
              curve: _ease,
              builder: (_, t, __) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: t,
                child: Container(
                  decoration: BoxDecoration(color: color, boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 8)]),
                ),
              ),
            ),
          ],
        ),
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
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: value ? color.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.05)),
      ),
      child: _Tap(
        radius: 12,
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 15, color: value ? color : AppColors.textTertiary),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _inter(12.5, c: AppColors.textPrimary, w: FontWeight.w500)),
                    Text(subtitle, style: _inter(10.5, c: AppColors.textTertiary)),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: _med,
                curve: _ease,
                width: 42,
                height: 25,
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(color: value ? color : Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                child: AnimatedAlign(
                  duration: _med,
                  curve: Curves.easeOutBack,
                  alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 4)],
                    ),
                  ),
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
          : _MiniLink('Delete supplier', () => setState(() => _ask = true), key: const ValueKey('del'), icon: CupertinoIcons.trash),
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 13, color: c), const SizedBox(width: 6)],
            Text(label, style: _inter(11.5, c: c, w: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({required this.icon, required this.tooltip, required this.color, required this.onTap, this.size = 32});
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tr(tooltip),
      child: Material(
        color: color.withValues(alpha: 0.1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
          hoverColor: color.withValues(alpha: 0.2),
          splashColor: color.withValues(alpha: 0.2),
          onTap: onTap,
          child: SizedBox(width: size, height: size, child: Icon(icon, size: 15, color: color)),
        ),
      ),
    );
  }
}

class _Btn extends StatefulWidget {
  const _Btn({super.key, required this.label, required this.onTap, this.icon, this.color, this.filled = false});
  final String label;
  final Future<void> Function()? onTap;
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
    final c = widget.color ?? _burgundyMain;
    final fg = widget.filled ? Colors.white : c;
    final enabled = widget.onTap != null && !_busy;
    return AnimatedOpacity(
      duration: _fast,
      opacity: widget.onTap == null ? 0.4 : 1,
      child: Material(
        color: widget.filled ? c : c.withValues(alpha: 0.08),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
          side: BorderSide(color: widget.filled ? Colors.transparent : c.withValues(alpha: 0.35)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(11),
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
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text(text.toUpperCase(), style: _inter(9.5, c: AppColors.textTertiary, ls: 1, w: FontWeight.w500)),
  );
}

OutlineInputBorder _ob(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: c));

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    this.icon,
    this.prefix,
    this.maxLines = 1,
    this.keyboard,
    this.formatters,
    this.onChanged,
    this.onSubmitted,
  });
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final String? prefix;
  final int maxLines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      keyboardType: keyboard,
      inputFormatters: formatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      cursorColor: _burgundyGlow,
      style: _inter(13, c: AppColors.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        hintText: tr(hint),
        hintStyle: _inter(13, c: AppColors.textDisabled),
        prefixIcon: icon == null ? null : Icon(icon, size: 16, color: AppColors.textTertiary),
        prefixIconConstraints: const BoxConstraints(minWidth: 42),
        prefixText: tr(prefix),
        prefixStyle: _mono(12, c: AppColors.textTertiary),
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.03),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: _ob(Colors.transparent),
        enabledBorder: _ob(Colors.transparent),
        focusedBorder: _ob(_burgundyMain.withValues(alpha: 0.6)),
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
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      decoration: BoxDecoration(
        gradient: selected
            ? const LinearGradient(colors: [_burgundyMain, _burgundyDark], begin: Alignment.topCenter, end: Alignment.bottomCenter)
            : null,
        color: selected ? null : Colors.black.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: selected ? Colors.white.withValues(alpha: 0.15) : Colors.white.withValues(alpha: 0.05)),
        boxShadow: selected
            ? [BoxShadow(color: _burgundyMain.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 2))]
            : const [],
      ),
      child: _Tap(
        radius: 20,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 13, color: selected ? Colors.white : Colors.white54), const SizedBox(width: 6)],
              Text(label, style: _inter(11.5, c: selected ? Colors.white : Colors.white70, w: selected ? FontWeight.w600 : FontWeight.w400)),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickTile extends StatelessWidget {
  const _PickTile({required this.label, required this.value, required this.icon, required this.onTap});
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Label(label),
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: _Tap(
            radius: 11,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Icon(icon, size: 15, color: AppColors.textTertiary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(13, c: AppColors.textPrimary))),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniEmpty extends StatelessWidget {
  const _MiniEmpty({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 18),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        children: [
          Icon(icon, size: 24, color: AppColors.textTertiary),
          const SizedBox(height: 10),
          Text(title, style: _outfit(14)),
          const SizedBox(height: 4),
          Text(text, textAlign: TextAlign.center, style: _inter(11.5, c: AppColors.textTertiary, h: 1.4)),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.hasAny});
  final bool hasAny;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.02),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.cube_box, size: 30, color: AppColors.textTertiary),
          const SizedBox(height: 14),
          Text(hasAny ? 'No suppliers match those filters' : 'No suppliers yet', style: _outfit(16)),
          const SizedBox(height: 6),
          Text(
            hasAny ? 'Try another category or clear the search.' : 'Add the vendors you buy parts and supplies from to track orders and balances.',
            textAlign: TextAlign.center,
            style: _inter(12, c: AppColors.textTertiary),
          ),
          if (!hasAny) ...[
            const SizedBox(height: 16),
            _Btn(label: 'Add supplier', icon: CupertinoIcons.add, filled: true, onTap: () => showAddSupplier(context)),
          ],
        ],
      ),
    );
  }
}

class _ErrorBox extends StatelessWidget {
  const _ErrorBox({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.crimson.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.crimson.withValues(alpha: 0.25)),
      ),
      child: Text('Could not load suppliers.\n$message', style: _inter(12, c: AppColors.crimson)),
    );
  }
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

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
        final o = 0.025 + 0.04 * _c.value;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: [
            for (var i = 0; i < 6; i++)
              Container(
                width: 320,
                height: 220,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: o), borderRadius: BorderRadius.circular(16)),
              ),
          ],
        );
      },
    );
  }
}
