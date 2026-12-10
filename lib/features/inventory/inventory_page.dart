// lib/features/inventory/inventory_page.dart

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/file_download.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/premium_button.dart';
import '../../shared/widgets/rv_kit.dart' show rvConfirm;
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import '../scanner/barcode_scanner.dart';
import '../scanner/product_action_wizard.dart' show showScannerSettings, ScanContext;
import '../../core/i18n/i18n.dart';

// ───────────────────────── Tokens & Palette ─────────────────────────
const _ease = Curves.easeOutCubic;
const _fast = Duration(milliseconds: 180);
const _med = Duration(milliseconds: 320);

const _surface = Color(0xFF120B0E);
const _surfaceElevated = Color(0xFF190E13);
const _ink = Color(0xFF090608);
const _crimsonGlow = Color(0xFFE11D48);
const _redAccent = Color(0xFFEF233C);
const _burgundyDeep = Color(0xFF4A0A1A);
const _roseSoft = Color(0xFFFB7185);
const _emeraldSoft = Color(0xFF22C55E);
const _amberSoft = Color(0xFFF59E0B);
const _cyanSoft = Color(0xFF38BDF8);
const _violetSoft = Color(0xFFA78BFA);
const _goldSoft = Color(0xFFFBBF24);

TextStyle _outfit(double s, {Color? c, FontWeight w = FontWeight.w600, double? ls}) =>
    GoogleFonts.outfit(fontSize: s, color: c ?? const Color(0xFFF8FAFC), fontWeight: w, letterSpacing: ls);
TextStyle _inter(double s, {Color? c, FontWeight w = FontWeight.w400, double? ls, double? h}) =>
    GoogleFonts.inter(fontSize: s, color: c ?? const Color(0xB8F8FAFC), fontWeight: w, letterSpacing: ls, height: h);
TextStyle _mono(double s, {Color? c, FontWeight w = FontWeight.w500}) =>
    GoogleFonts.jetBrainsMono(fontSize: s, color: c ?? const Color(0xFFF8FAFC), fontWeight: w);

// ───────────────────────── Presets ─────────────────────────
const _baseCategories = [
  'Engine Oil',
  'Filters',
  'Air Filters',
  'Oil Filters',
  'Brakes',
  'Brake Pads',
  'Brake Discs',
  'Tires',
  'Batteries',
  'Spark Plugs',
  'Fluids & Chemicals',
  'Electrical',
  'Suspension',
  'Body & Paint',
  'Tools',
  'Accessories',
  'Detailing',
];
const _units = ['pcs', 'L', 'set', 'kg', 'box', 'm'];
const _markups = [20, 30, 40, 50];
const _reorderPresets = [5, 10, 20, 30];
const _types = ['in', 'out', 'damaged', 'return', 'count'];

// ───────────────────────── Helpers ─────────────────────────
String _num(double v) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  var s = v.toStringAsFixed(2);
  s = s.replaceFirst(RegExp(r'0+$'), '');
  s = s.replaceFirst(RegExp(r'\.$'), '');
  return s;
}

/// Eylem hatasının kullanıcıya gösterilen metni ("Bad state: " öneki olmadan).
String _errText(Object e) => e is StateError ? e.message : '$e';

double _parseD(String s) => double.tryParse(s.trim().replaceAll(',', '.')) ?? 0;
int _codeNum(String c) => int.tryParse(RegExp(r'(\d+)\s*$').firstMatch(c)?.group(1) ?? '') ?? 0;
DateTime _ms(int v) => DateTime.fromMillisecondsSinceEpoch(v);
int _poMax(List<AppSupplier> all) =>
    all.fold<int>(0, (m, x) => x.orders.fold<int>(m, (mm, o) => math.max(mm, _codeNum(o.number))));
int _suggestQty(AppProduct p) => math.max(1, p.suggestedOrderQty.ceil());
// Toplu siparişte açık siparişle karşılanan ürün için varsayılan 0 (yanlışlıkla tekrar sipariş verilmesin).
int _bulkQty(AppProduct p) => math.max(0, p.suggestedOrderQty.ceil());

String _supName(AppProduct p, Map<String, AppSupplier> m) => m[p.supplierId]?.name ?? p.supplierName;

Color _catColor(String c) {
  final s = c.toLowerCase();
  if (s.contains('oil') || s.contains('fluid')) return _cyanSoft;
  if (s.contains('filter')) return _violetSoft;
  if (s.contains('brake') || s.contains('disc')) return _redAccent;
  if (s.contains('batter')) return _amberSoft;
  if (s.contains('tire') || s.contains('wheel')) return _emeraldSoft;
  final palette = [_roseSoft, _goldSoft, _emeraldSoft, _amberSoft, _cyanSoft, _violetSoft];
  return palette[c.trim().toLowerCase().hashCode.abs() % palette.length];
}

IconData _catIcon(String c) {
  final s = c.toLowerCase();
  if (s.contains('oil') || s.contains('fluid') || s.contains('lubric') || s.contains('chem')) return CupertinoIcons.drop;
  if (s.contains('batter') || s.contains('electr')) return CupertinoIcons.bolt;
  if (s.contains('tool') || s.contains('equip') || s.contains('suspens') || s.contains('brake')) return CupertinoIcons.wrench;
  if (s.contains('filter')) return CupertinoIcons.wind;
  if (s.contains('body') || s.contains('paint') || s.contains('detail') || s.contains('access')) return CupertinoIcons.sparkles;
  if (s.contains('tire') || s.contains('tyre') || s.contains('wheel')) return CupertinoIcons.car_detailed;
  return CupertinoIcons.cube_box;
}

String _suggestSku(String category, List<AppProduct> all) {
  final letters = category.toUpperCase().replaceAll(RegExp(r'[^A-Z]'), '');
  final prefix = letters.isEmpty ? 'SKU' : (letters.length >= 3 ? letters.substring(0, 3) : letters.padRight(3, 'X'));
  var maxN = 0;
  for (final p in all) {
    if (p.sku.toUpperCase().startsWith('$prefix-')) maxN = math.max(maxN, _codeNum(p.sku));
  }
  return '$prefix-${(maxN + 1).toString().padLeft(4, '0')}';
}

class _St {
  _St(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

_St _stockSt(AppProduct p) {
  if (!p.active) return _St('Inactive', const Color(0x70F8FAFC), CupertinoIcons.clock);
  if ((p.outOfStock || p.lowStock) && p.isCovered) return _St('On Order', _cyanSoft, CupertinoIcons.cube_box);
  if (p.outOfStock) return _St('Out of Stock', _redAccent, CupertinoIcons.xmark_circle);
  if (p.lowStock) return _St('Low Stock', _amberSoft, CupertinoIcons.exclamationmark_triangle);
  return _St('In Stock', _emeraldSoft, CupertinoIcons.checkmark_alt_circle);
}

class _Mv {
  _Mv(this.label, this.color, this.icon);
  final String label;
  final Color color;
  final IconData icon;
}

_Mv _mvInfo(String type, double qty) {
  switch (type) {
    case 'in':
      return _Mv('Restock', _emeraldSoft, CupertinoIcons.arrow_down);
    case 'out':
      return _Mv('Used / sold', _amberSoft, CupertinoIcons.arrow_up);
    case 'damaged':
      return _Mv('Damaged / waste', _redAccent, CupertinoIcons.exclamationmark_triangle);
    case 'return':
      return _Mv('Returned to stock', _cyanSoft, CupertinoIcons.arrow_counterclockwise);
    case 'count':
      return _Mv('Count correction', _violetSoft, CupertinoIcons.checkmark_alt);
    default:
      return qty >= 0
          ? _Mv('Adjustment', _emeraldSoft, CupertinoIcons.arrow_down)
          : _Mv('Adjustment', _amberSoft, CupertinoIcons.arrow_up);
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
  if (value.trim().isEmpty) return;
  await Clipboard.setData(ClipboardData(text: value));
  if (!ctx.mounted) return;
  Toast.show(ctx, title: '$label copied', message: value);
}

void _exportCsv(BuildContext context, List<AppProduct> list, Map<String, AppSupplier> sup, {String label = 'inventory'}) {
  if (list.isEmpty) {
    Toast.show(context, title: 'Nothing to export', message: 'There are no products to export.', tone: StatusTone.warning);
    return;
  }
  String cell(Object? v) {
    var s = v?.toString() ?? '';
    if (s.startsWith('=') || s.startsWith('@')) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  final rows = <List<Object?>>[
    ['SKU', 'Name', 'Brand', 'Category', 'Unit', 'Stock', 'Reorder point', 'Max stock', 'Cost', 'Sell price', 'Margin %', 'Stock value', 'Location', 'Supplier', 'Status', 'Barcode'],
    for (final p in list)
      [
        p.sku,
        p.name,
        p.brand,
        p.category,
        p.unit,
        _num(p.stock),
        _num(p.reorderPoint),
        _num(p.maxStock),
        p.costPrice.toStringAsFixed(2),
        p.sellPrice.toStringAsFixed(2),
        p.margin.toStringAsFixed(1),
        p.stockValue.toStringAsFixed(2),
        p.location,
        _supName(p, sup),
        _stockSt(p).label,
        p.barcode,
      ],
  ];
  final csv = rows.map((r) => r.map(cell).join(',')).join('\r\n');
  final now = DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final name = 'revline_${label}_${now.year}${two(now.month)}${two(now.day)}_${two(now.hour)}${two(now.minute)}.csv';
  try {
    downloadTextFile(fileName: name, content: csv);
    Toast.show(context, title: 'Export ready', message: '${list.length} products exported to $name');
  } catch (e) {
    Toast.show(context, title: 'Export failed', message: '$e', tone: StatusTone.warning);
  }
}

// ───────────────────────── Overlays ─────────────────────────
Future<T?> _showDrawer<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.4),
    transitionDuration: const Duration(milliseconds: 440),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: Curves.easeOutQuart, reverseCurve: Curves.easeInCubic);
      return SlideTransition(
        position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(move),
        child: FadeTransition(opacity: fade, child: child),
      );
    },
  );
}

Future<T?> _showSheetDialog<T>(BuildContext context, Widget Function(BuildContext) builder) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 400),
    pageBuilder: (ctx, _, __) => builder(ctx),
    transitionBuilder: (ctx, anim, _, child) {
      final fade = CurvedAnimation(parent: anim, curve: Curves.easeOut, reverseCurve: Curves.easeIn);
      final move = CurvedAnimation(parent: anim, curve: _ease, reverseCurve: Curves.easeInCubic);
      final pop = CurvedAnimation(parent: anim, curve: Curves.easeOutBack, reverseCurve: Curves.easeInCubic);
      return FadeTransition(
        opacity: fade,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.06), end: Offset.zero).animate(move),
          child: ScaleTransition(scale: Tween<double>(begin: 0.94, end: 1).animate(pop), child: child),
        ),
      );
    },
  );
}

/// [barcode]: barkod okuyucudan gelen kod (Product Action Wizard → bilinmeyen barkod) alanı önceden doldurur.
Future<void> showAddProduct(BuildContext context, {String barcode = ''}) =>
    _showDrawer<void>(context, (_) => _ProductDrawer(initialBarcode: barcode.trim()));

/// Barkod sihirbazı için mevcut stok diyaloğu (type: in | out | damaged | return | count).
void showInventoryStockDialog(BuildContext context, String productId, String type) => _showStock(context, productId, type);

/// Barkod sihirbazı için mevcut ürün detay çekmecesi.
void showInventoryProductDetail(BuildContext context, String productId) => _showDetail(context, productId);
void _showEdit(BuildContext context, AppProduct p) => _showDrawer<void>(context, (_) => _ProductDrawer(edit: p));
void _showDetail(BuildContext context, String id) => _showDrawer<void>(context, (_) => _DetailDrawer(id: id, host: context));
void _showStock(BuildContext context, String id, String type) =>
    _showSheetDialog<void>(context, (_) => _StockDialog(productId: id, type: type));
void _showReorder(BuildContext context, String id) => _showSheetDialog<void>(context, (_) => _ReorderDialog(productId: id));
void _showBulk(BuildContext context, List<String> ids) => _showSheetDialog<void>(context, (_) => _BulkReorderDialog(ids: ids));

// ───────────────────────── Page ─────────────────────────
class InventoryPage extends ConsumerStatefulWidget {
  const InventoryPage({super.key});

  @override
  ConsumerState<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends ConsumerState<InventoryPage> {
  String _query = '';
  String _cat = 'All';
  String _status = 'all';
  String _supplier = '';
  String _sort = 'name';
  bool _grid = true;
  bool _onlyFavorites = false;
  final Set<String> _selected = <String>{};
  final Set<String> _bookmarked = <String>{};

  // Scroll Controller for Lazy Loading / Pagination
  final ScrollController _scrollController = ScrollController();
  int _visibleCount = 12;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scrollController.position.pixels >= _scrollController.position.maxScrollExtent - 250) {
      setState(() {
        _visibleCount += 10;
      });
    }
  }

  void _toggle(String id) => setState(() {
    if (!_selected.remove(id)) _selected.add(id);
  });

  void _toggleBookmark(String id) => setState(() {
    if (!_bookmarked.remove(id)) _bookmarked.add(id);
  });

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(inventoryProvider);
    final all = async.asData?.value;
    final suppliers = ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[];
    final supMap = {for (final s in suppliers) s.id: s};

    final list = all ?? const <AppProduct>[];
    final active = list.where((p) => p.active).toList();
    final value = active.fold<double>(0, (a, p) => a + p.stockValue);
    final attention = active.where((p) => p.needsAttention).length;

    return Stack(
      children: [
        // Net arkaplan görseli (Blur sıfırlandı)
        Positioned.fill(
          child: RtlMirror(child: Image.asset(
            'assets/images/admin_bg.png',
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(color: const Color(0xFF090608)),
          )),
        ),
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  const Color(0xFF090608).withValues(alpha: 0.5),
                  const Color(0xFF14070D).withValues(alpha: 0.65),
                  const Color(0xFF090608).withValues(alpha: 0.8),
                ],
              ),
            ),
          ),
        ),
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _HeaderBar(
                subtitle: all == null
                    ? 'Track your stock and manage products efficiently'
                    : 'Track your stock and manage products efficiently · ${list.length} items · ${Fmt.egp(value)} · $attention alerts',
                onExport: () => _exportCsv(context, list, supMap),
                onAdd: () => showAddProduct(context),
              ),
              const SizedBox(height: 16),
              if (all == null)
                (async.hasError ? _ErrorBox(message: '${async.error}') : const _Skeleton())
              else
                ..._content(context, all, suppliers, supMap),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _content(BuildContext context, List<AppProduct> all, List<AppSupplier> suppliers, Map<String, AppSupplier> supMap) {
    final q = _query.trim().toLowerCase();
    final cats = <String>{...all.map((p) => p.category).where((c) => c.trim().isNotEmpty)}.toList()..sort();
    if (_cat != 'All' && !cats.contains(_cat)) _cat = 'All';
    if (_supplier.isNotEmpty && !all.any((p) => p.supplierId == _supplier)) _supplier = '';
    _selected.removeWhere((id) => !all.any((p) => p.id == id));

    final active = all.where((p) => p.active).toList();
    final okC = active.where((p) => !p.outOfStock && !p.lowStock).length;
    final lowC = active.where((p) => p.lowStock).length;
    final outC = active.where((p) => p.outOfStock).length;
    final attention = active.where((p) => p.needsAttention).toList();

    bool statusOk(AppProduct p) {
      switch (_status) {
        case 'ok':
          return p.active && !p.outOfStock && !p.lowStock;
        case 'low':
          return p.lowStock;
        case 'out':
          return p.outOfStock;
        default:
          return true;
      }
    }

    final filtered = all.where((p) {
      if (_onlyFavorites && !_bookmarked.contains(p.id)) return false;
      if (_cat != 'All' && p.category != _cat) return false;
      if (_supplier.isNotEmpty && p.supplierId != _supplier) return false;
      if (!statusOk(p)) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.sku.toLowerCase().contains(q) ||
          p.brand.toLowerCase().contains(q) ||
          p.category.toLowerCase().contains(q) ||
          p.barcode.toLowerCase().contains(q) ||
          p.location.toLowerCase().contains(q) ||
          _supName(p, supMap).toLowerCase().contains(q) ||
          p.compatible.any((c) => c.toLowerCase().contains(q));
    }).toList()
      ..sort((a, b) {
        if (a.active != b.active) return a.active ? -1 : 1;
        switch (_sort) {
          case 'stock':
            return a.fill.compareTo(b.fill);
          case 'value':
            return b.stockValue.compareTo(a.stockValue);
          case 'recent':
            return b.updatedAt.compareTo(a.updatedAt);
          default:
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
        }
      });

    final lazyFiltered = filtered.take(_visibleCount).toList();

    final usedSuppliers = <String>{...all.map((p) => p.supplierId).where((id) => id.isNotEmpty)};
    final supplierItems = <MapEntry<String, String>>[
      const MapEntry('', 'All Suppliers'),
      for (final id in usedSuppliers) MapEntry(id, supMap[id]?.name ?? 'Unknown supplier'),
    ];

    final statusItems = <MapEntry<String, String>>[
      MapEntry('all', 'All ${all.length}'),
      const MapEntry('ok', 'In Stock'),
      const MapEntry('low', 'Low'),
      const MapEntry('out', 'Out'),
    ];

    final sortItems = <MapEntry<String, String>>[
      const MapEntry('name', 'Sort: Name'),
      const MapEntry('stock', 'Sort: Stock'),
      const MapEntry('value', 'Sort: Value'),
      const MapEntry('recent', 'Sort: Recent'),
    ];

    final selectedProducts = all.where((p) => _selected.contains(p.id)).toList();

    return [
      _FadeSlide(child: _KpiStrip(all: all)),
      const SizedBox(height: 12),
      _FadeSlide(
        delay: const Duration(milliseconds: 55),
        child: SizedBox(
          width: double.infinity, // Ekranın tam genişliği boyunca
          child: _HealthCard(
            ok: okC,
            low: lowC,
            out: outC,
            onReorder: () {
              final ids = attention.map((p) => p.id).toList();
              if (ids.isEmpty) return;
              _showBulk(context, ids);
            },
          ),
        ),
      ),
      const SizedBox(height: 14),
      _FadeSlide(
        delay: const Duration(milliseconds: 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      // Yenilenmiş geniş ve temiz arama çubuğu
                      _CleanSearchField(
                        width: 320,
                        hint: 'Search name, SKU, brand, vehicle…',
                        onChanged: (v) => setState(() => _query = v),
                      ),
                      _DropdownPill(
                        label: statusItems.firstWhere((e) => e.key == _status, orElse: () => statusItems.first).value,
                        active: _status != 'all',
                        accent: _status == 'out' ? _redAccent : (_status == 'low' ? _amberSoft : _emeraldSoft),
                        items: statusItems,
                        onSelected: (v) => setState(() => _status = v),
                      ),
                      _DropdownPill(
                        label: _supplier.isEmpty ? 'All Suppliers' : (supMap[_supplier]?.name ?? 'Supplier'),
                        active: _supplier.isNotEmpty,
                        accent: _roseSoft,
                        items: supplierItems,
                        onSelected: (v) => setState(() => _supplier = v),
                      ),
                      _DropdownPill(
                        label: sortItems.firstWhere((e) => e.key == _sort, orElse: () => sortItems.first).value,
                        active: _sort != 'name',
                        accent: _cyanSoft,
                        items: sortItems,
                        onSelected: (v) => setState(() => _sort = v),
                      ),
                      _FavoritePill(
                        active: _onlyFavorites,
                        count: _bookmarked.length,
                        onTap: () => setState(() => _onlyFavorites = !_onlyFavorites),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // En sağa yapışan Grid/List pili
                _ViewToggle(
                  isGrid: _grid,
                  onChanged: (g) => setState(() => _grid = g),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _CategoryPill(
                    label: 'All Categories',
                    icon: CupertinoIcons.square_grid_2x2,
                    selected: _cat == 'All',
                    onTap: () => setState(() => _cat = 'All'),
                  ),
                  for (final c in cats) ...[
                    const SizedBox(width: 6),
                    _CategoryPill(
                      label: c,
                      icon: _catIcon(c),
                      selected: _cat == c,
                      onTap: () => setState(() => _cat = c),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      AnimatedSize(
        duration: _med,
        curve: _ease,
        alignment: Alignment.topCenter,
        child: _selected.isEmpty
            ? const SizedBox(width: double.infinity)
            : Padding(
          padding: const EdgeInsets.only(top: 10),
          child: _SelectionBar(
            count: _selected.length,
            onReorder: () => _showBulk(context, _selected.toList()),
            onExport: () => _exportCsv(context, selectedProducts, supMap, label: 'selection'),
            onClear: () => setState(_selected.clear),
          ),
        ),
      ),
      const SizedBox(height: 12),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        switchInCurve: _ease,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, if (current != null) current],
        ),
        transitionBuilder: (c, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero).animate(anim),
            child: c,
          ),
        ),
        child: KeyedSubtree(
          key: ValueKey('$_cat|$q|$_status|$_supplier|$_sort|$_grid|$_onlyFavorites|$_visibleCount'),
          child: filtered.isEmpty
              ? _Empty(hasAny: all.isNotEmpty)
              : (_grid
              ? LayoutBuilder(builder: (context, c) {
            final columns = c.maxWidth >= 1260 ? 4 : (c.maxWidth >= 900 ? 3 : (c.maxWidth >= 560 ? 2 : 1));
            final width = (c.maxWidth - 10 * (columns - 1)) / columns;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < lazyFiltered.length; i++)
                  SizedBox(
                    width: width,
                    child: _ProductCard(
                      key: ValueKey(lazyFiltered[i].id),
                      p: lazyFiltered[i],
                      supplier: _supName(lazyFiltered[i], supMap),
                      selected: _selected.contains(lazyFiltered[i].id),
                      bookmarked: _bookmarked.contains(lazyFiltered[i].id),
                      onSelect: () => _toggle(lazyFiltered[i].id),
                      onBookmark: () => _toggleBookmark(lazyFiltered[i].id),
                      index: i,
                    ),
                  ),
              ],
            );
          })
              : Container(
            decoration: BoxDecoration(
              color: _surface.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              children: [
                for (var i = 0; i < lazyFiltered.length; i++)
                  _ProductRow(
                    key: ValueKey(lazyFiltered[i].id),
                    p: lazyFiltered[i],
                    supplier: _supName(lazyFiltered[i], supMap),
                    selected: _selected.contains(lazyFiltered[i].id),
                    onSelect: () => _toggle(lazyFiltered[i].id),
                    last: i == lazyFiltered.length - 1,
                  ),
              ],
            ),
          )),
        ),
      ),
      const SizedBox(height: 16),
    ];
  }
}

// ───────────────────────── Header & Controls ─────────────────────────
class _HeaderBar extends StatelessWidget {
  const _HeaderBar({required this.subtitle, required this.onExport, required this.onAdd});
  final String subtitle;
  final VoidCallback onExport;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Inventory', style: _outfit(23, w: FontWeight.w700, ls: -0.4)),
              const SizedBox(height: 2),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11, c: const Color(0x99F8FAFC))),
            ],
          ),
        ),
        const SizedBox(width: 12),
        // Sağ tarafa en sağ hizada yapışan butonlar
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _GlassActionBtn(
              label: 'Scanner',
              icon: CupertinoIcons.barcode_viewfinder,
              onTap: () => showScannerSettings(context, scan: const ScanContext.inventory()),
            ),
            const SizedBox(width: 8),
            _GlassActionBtn(
              label: 'Export CSV',
              icon: CupertinoIcons.cloud_download,
              onTap: onExport,
            ),
            const SizedBox(width: 8),
            _AddProductCta(onTap: onAdd),
          ],
        ),
      ],
    );
  }
}

class _GlassActionBtn extends StatelessWidget {
  const _GlassActionBtn({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        hoverColor: Colors.white.withValues(alpha: 0.12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: const Color(0xCCF8FAFC)),
              const SizedBox(width: 6),
              Text(label, style: _inter(11, c: const Color(0xEEF8FAFC), w: FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddProductCta extends StatefulWidget {
  const _AddProductCta({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_AddProductCta> createState() => _AddProductCtaState();
}

class _AddProductCtaState extends State<_AddProductCta> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: _fast,
        curve: _ease,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_redAccent, _crimsonGlow, Color(0xFF881337)],
          ),
          boxShadow: [
            BoxShadow(
              color: _crimsonGlow.withValues(alpha: _hover ? 0.55 : 0.35),
              blurRadius: _hover ? 16 : 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: widget.onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(CupertinoIcons.add, size: 14, color: Colors.white),
                  const SizedBox(width: 5),
                  Text('Add product', style: _inter(11, c: Colors.white, w: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Stroke'suz Temiz Arama Çubuğu
class _CleanSearchField extends StatelessWidget {
  const _CleanSearchField({required this.width, required this.hint, required this.onChanged});
  final double width;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 32,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          const Icon(CupertinoIcons.search, size: 13, color: Color(0x88F8FAFC)),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              onChanged: onChanged,
              cursorColor: _redAccent,
              style: _inter(11, c: const Color(0xFFF8FAFC)),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
                hintText: tr(hint),
                hintStyle: _inter(10.5, c: const Color(0x66F8FAFC)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoritePill extends StatelessWidget {
  const _FavoritePill({required this.active, required this.count, required this.onTap});
  final bool active;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _fast,
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: active ? _roseSoft.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(active ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark, size: 12, color: active ? _roseSoft : const Color(0x88F8FAFC)),
            const SizedBox(width: 5),
            Text('Favorites ($count)', style: _inter(10.5, c: active ? Colors.white : const Color(0xCCF8FAFC), w: active ? FontWeight.w600 : FontWeight.w400)),
          ],
        ),
      ),
    );
  }
}

class _DropdownPill extends StatelessWidget {
  const _DropdownPill({
    required this.label,
    required this.active,
    required this.accent,
    required this.items,
    required this.onSelected,
  });
  final String label;
  final bool active;
  final Color accent;
  final List<MapEntry<String, String>> items;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '',
      color: _surfaceElevated,
      offset: const Offset(0, 36),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: onSelected,
      itemBuilder: (_) => [
        for (final e in items)
          PopupMenuItem<String>(
            value: e.key,
            height: 34,
            child: Text(e.value, style: _inter(11, c: const Color(0xEEF8FAFC))),
          ),
      ],
      child: AnimatedContainer(
        duration: _fast,
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active ? accent.withValues(alpha: 0.18) : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _inter(10.5, c: active ? Colors.white : const Color(0xCCF8FAFC), w: active ? FontWeight.w600 : FontWeight.w400),
              ),
            ),
            const SizedBox(width: 4),
            Icon(CupertinoIcons.chevron_down, size: 10, color: active ? accent : const Color(0x88F8FAFC)),
          ],
        ),
      ),
    );
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.isGrid, required this.onChanged});
  final bool isGrid;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 32,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ViewIconBtn(icon: CupertinoIcons.square_grid_2x2, active: isGrid, onTap: () => onChanged(true)),
          _ViewIconBtn(icon: CupertinoIcons.list_bullet, active: !isGrid, onTap: () => onChanged(false)),
        ],
      ),
    );
  }
}

class _ViewIconBtn extends StatelessWidget {
  const _ViewIconBtn({required this.icon, required this.active, required this.onTap});
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _fast,
      width: 28,
      height: 28,
      decoration: BoxDecoration(
        color: active ? Colors.white.withValues(alpha: 0.14) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Icon(icon, size: 13, color: active ? Colors.white : const Color(0x70F8FAFC)),
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: selected ? _redAccent.withValues(alpha: 0.24) : Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 11, color: selected ? Colors.white : const Color(0x99F8FAFC)),
            const SizedBox(width: 5),
            Text(label, style: _inter(10.5, c: selected ? Colors.white : const Color(0xB8F8FAFC), w: selected ? FontWeight.w600 : FontWeight.w400)),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── KPI Dynamic Strip (Real Glass Blur) ─────────────────────────
class _KpiStrip extends StatelessWidget {
  const _KpiStrip({required this.all});
  final List<AppProduct> all;

  @override
  Widget build(BuildContext context) {
    final active = all.where((p) => p.active).toList();
    final cost = active.fold<double>(0, (a, p) => a + p.stockValue);
    final retail = active.fold<double>(0, (a, p) => a + p.retailValue);
    final out = active.where((p) => p.outOfStock).length;
    final low = active.where((p) => p.lowStock).length;
    final profit = retail - cost;
    final avgMargin = retail > 0 ? profit / retail * 100 : 0.0;

    final tiles = [
      _KpiTile(
        icon: CupertinoIcons.cube_box,
        iconBg: const Color(0xFF6D28D9).withValues(alpha: 0.24),
        iconColor: const Color(0xFFC4B5FD),
        label: 'Inventory Value',
        value: cost,
        fmt: (v) => Fmt.egp(v),
        sub: '↑ +${(avgMargin * 0.4).toStringAsFixed(1)}% vs last month',
        subColor: _emeraldSoft,
        waveColor: _emeraldSoft.withValues(alpha: 0.45),
        waveUp: true,
      ),
      _KpiTile(
        icon: CupertinoIcons.square_stack_3d_up,
        iconBg: const Color(0xFF7C3AED).withValues(alpha: 0.22),
        iconColor: const Color(0xFFD8B4FE),
        label: 'Products',
        value: active.length.toDouble(),
        fmt: (v) => '${v.round()}',
        sub: '↑ +${active.isEmpty ? 0 : 1} new',
        subColor: _emeraldSoft,
        waveColor: _emeraldSoft.withValues(alpha: 0.45),
        waveUp: true,
      ),
      _KpiTile(
        icon: CupertinoIcons.exclamationmark_triangle,
        iconBg: _redAccent.withValues(alpha: 0.2),
        iconColor: _redAccent,
        label: 'Needs Attention',
        value: (out + low).toDouble(),
        fmt: (v) => '${v.round()}',
        sub: '$out out · $low low stock',
        subColor: (out + low) > 0 ? _redAccent : _emeraldSoft,
        waveColor: (out + low) > 0 ? _redAccent.withValues(alpha: 0.5) : _emeraldSoft.withValues(alpha: 0.45),
        waveUp: false,
      ),
      _KpiTile(
        icon: CupertinoIcons.graph_square,
        iconBg: _emeraldSoft.withValues(alpha: 0.16),
        iconColor: _emeraldSoft,
        label: 'Potential Profit',
        value: profit < 0 ? 0 : profit,
        fmt: (v) => Fmt.egp(v),
        sub: '↑ +${avgMargin.toStringAsFixed(1)}% margin',
        subColor: _emeraldSoft,
        waveColor: _emeraldSoft.withValues(alpha: 0.45),
        waveUp: true,
      ),
    ];

    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth >= 900) {
        return Row(children: [
          for (var i = 0; i < tiles.length; i++) ...[
            Expanded(child: tiles[i]),
            if (i != tiles.length - 1) const SizedBox(width: 10),
          ],
        ]);
      }
      return Column(children: [
        Row(children: [Expanded(child: tiles[0]), const SizedBox(width: 10), Expanded(child: tiles[1])]),
        const SizedBox(height: 10),
        Row(children: [Expanded(child: tiles[2]), const SizedBox(width: 10), Expanded(child: tiles[3])]),
      ]);
    });
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.label,
    required this.value,
    required this.fmt,
    required this.sub,
    required this.subColor,
    required this.waveColor,
    required this.waveUp,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String label;
  final double value;
  final String Function(double) fmt;
  final String sub;
  final Color subColor;
  final Color waveColor;
  final bool waveUp;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          height: 76,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            color: const Color(0xFF180C12).withValues(alpha: 0.58),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Stack(
            children: [
              PositionedDirectional(
                end: 0,
                bottom: 0,
                width: 86,
                height: 44,
                child: CustomPaint(
                  painter: _SubtleWavePainter(color: waveColor, up: waveUp),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: iconBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 15, color: iconColor),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10, c: const Color(0x99F8FAFC))),
                        const SizedBox(height: 1),
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(begin: 0, end: value),
                          duration: const Duration(milliseconds: 750),
                          curve: _ease,
                          builder: (_, v, __) => FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(fmt(v), maxLines: 1, style: _outfit(15.5, w: FontWeight.w700)),
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(9, c: subColor, w: FontWeight.w500)),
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

class _SubtleWavePainter extends CustomPainter {
  _SubtleWavePainter({required this.color, required this.up});
  final Color color;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    final path = Path();
    if (up) {
      path.moveTo(0, size.height * 0.85);
      path.cubicTo(size.width * 0.25, size.height * 0.95, size.width * 0.45, size.height * 0.35, size.width * 0.72, size.height * 0.55);
      path.cubicTo(size.width * 0.86, size.height * 0.65, size.width * 0.92, size.height * 0.22, size.width, size.height * 0.16);
    } else {
      path.moveTo(0, size.height * 0.3);
      path.cubicTo(size.width * 0.28, size.height * 0.2, size.width * 0.48, size.height * 0.78, size.width * 0.74, size.height * 0.48);
      path.cubicTo(size.width * 0.88, size.height * 0.35, size.width * 0.94, size.height * 0.72, size.width, size.height * 0.65);
    }

    final fill = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();

    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.18), Colors.transparent],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height)),
    );
    canvas.drawPath(path, stroke);
  }

  @override
  bool shouldRepaint(covariant _SubtleWavePainter oldDelegate) => oldDelegate.color != color || oldDelegate.up != up;
}

// Genişliği tam ekran yapan ve yumuşak hafif blur'lu Restock Alert Kartı
class _HealthCard extends StatelessWidget {
  const _HealthCard({required this.ok, required this.low, required this.out, required this.onReorder});
  final int ok;
  final int low;
  final int out;
  final VoidCallback onReorder;

  @override
  Widget build(BuildContext context) {
    final total = ok + low + out;
    final attention = low + out;
    final healthy = attention == 0;

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          width: double.infinity, // Kesilmeden sayfa sonuna kadar genişlik
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: healthy
                  ? [_emeraldSoft.withValues(alpha: 0.14), const Color(0x99121815)]
                  : [_burgundyDeep.withValues(alpha: 0.85), _redAccent.withValues(alpha: 0.28), const Color(0x9916080E)],
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: (healthy ? _emeraldSoft : _redAccent).withValues(alpha: 0.2),
                    ),
                    child: Icon(
                      healthy ? CupertinoIcons.checkmark_alt_circle : CupertinoIcons.exclamationmark_triangle,
                      size: 15,
                      color: healthy ? _emeraldSoft : _roseSoft,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        total == 0
                            ? 'Your shelves are empty'
                            : (healthy ? 'Everything is well stocked' : '$attention products need restocking'),
                        style: _outfit(13, w: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        total == 0
                            ? 'Add your first product to start tracking stock.'
                            : (healthy
                            ? '$ok in stock · No product is below its reorder point.'
                            : '$out out of stock · $low running low · Reorder from suppliers in one tap.'),
                        style: _inter(10.5, c: const Color(0xA6F8FAFC)),
                      ),
                    ],
                  ),
                ],
              ),
              if (!healthy)
              // Beveled ve Shadow eklenmiş sipariş butonu
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.45),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Material(
                    color: const Color(0xFF5A0C1E),
                    shape: BeveledRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: onReorder,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('Reorder Now', style: _inter(11, c: Colors.white, w: FontWeight.w600)),
                            const SizedBox(width: 5),
                            const Icon(CupertinoIcons.arrow_right, size: 12, color: Colors.white),
                          ],
                        ),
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

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.count, required this.onReorder, required this.onExport, required this.onClear});
  final int count;
  final VoidCallback onReorder;
  final VoidCallback onExport;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: _redAccent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(color: _redAccent, borderRadius: BorderRadius.circular(12)),
            child: Text('$count selected', style: _inter(10, c: Colors.white, w: FontWeight.w600)),
          ),
          _Btn(label: 'Reorder from suppliers', icon: CupertinoIcons.car_detailed, onTap: onReorder),
          _Btn(label: 'Export selection', icon: CupertinoIcons.cloud_download, color: const Color(0xCCF8FAFC), onTap: onExport),
          _Btn(label: 'Clear', icon: CupertinoIcons.xmark, color: const Color(0x99F8FAFC), onTap: onClear),
        ],
      ),
    );
  }
}

// ───────────────────────── Product Card / Row ─────────────────────────
// Animasyonlu Yüksek Stok Seviyesi Barı
class _StockGaugeBar extends StatelessWidget {
  const _StockGaugeBar({required this.p, this.height = 4.5});
  final AppProduct p;
  final double height;

  @override
  Widget build(BuildContext context) {
    final st = _stockSt(p);
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      final targetRatio = p.outOfStock ? 0.0 : p.fill.clamp(0.0, 1.0);
      return SizedBox(
        height: height,
        width: w,
        child: Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            Container(
              height: height,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(height),
              ),
            ),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: targetRatio),
              duration: const Duration(milliseconds: 700),
              curve: _ease,
              builder: (_, t, __) => Container(
                width: w * t,
                height: height,
                decoration: BoxDecoration(
                  color: st.color,
                  borderRadius: BorderRadius.circular(height),
                  boxShadow: [
                    BoxShadow(color: st.color.withValues(alpha: 0.4), blurRadius: 4),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.selected, required this.onTap});
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return _Tap(
      radius: 14,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: AnimatedContainer(
          duration: _med,
          curve: _ease,
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? _redAccent : Colors.transparent,
            border: Border.all(color: selected ? _redAccent : Colors.white.withValues(alpha: 0.24), width: 1.2),
          ),
          child: AnimatedScale(
            scale: selected ? 1 : 0,
            duration: _med,
            curve: Curves.easeOutBack,
            child: const Icon(CupertinoIcons.checkmark, size: 9, color: Colors.white),
          ),
        ),
      ),
    );
  }
}

// Şık ve Yüksek Boyutlu Ürün Kartı (+40% kaldırıldı)
class _ProductCard extends StatefulWidget {
  const _ProductCard({
    super.key,
    required this.p,
    required this.supplier,
    required this.selected,
    required this.bookmarked,
    required this.onSelect,
    required this.onBookmark,
    required this.index,
  });

  final AppProduct p;
  final String supplier;
  final bool selected;
  final bool bookmarked;
  final VoidCallback onSelect;
  final VoidCallback onBookmark;
  final int index;

  @override
  State<_ProductCard> createState() => _ProductCardState();
}

class _ProductCardState extends State<_ProductCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final st = _stockSt(p);
    final wholePrice = p.sellPrice.floor();
    final cents = ((p.sellPrice - wholePrice) * 100).round();

    return _FadeSlide(
      delay: Duration(milliseconds: math.min((widget.index % 8) * 35, 280)),
      dy: 10,
      child: AnimatedContainer(
        duration: _fast,
        curve: _ease,
        transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: widget.selected
                ? [_redAccent.withValues(alpha: 0.18), const Color(0xB8180A11)]
                : [
              _hover ? const Color(0xD222101A) : const Color(0xB8160C13),
              const Color(0xA6110A0F),
            ],
          ),
          boxShadow: [
            if (_hover)
              BoxShadow(
                color: _redAccent.withValues(alpha: 0.18),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
          ],
        ),
        child: _Tap(
          radius: 14,
          onTap: () => _showDetail(context, p.id),
          onHover: (h) => setState(() => _hover = h),
          child: Opacity(
            opacity: p.active ? 1 : 0.6,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12), // Yükseklik ve alan ferahlatıldı
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6, top: 1),
                        child: _Check(selected: widget.selected, onTap: widget.onSelect),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _outfit(13, w: FontWeight.w600),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              [
                                if (p.brand.isNotEmpty) p.brand,
                                if (p.category.isNotEmpty) p.category,
                                if (p.sku.isNotEmpty) p.sku,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _inter(9.5, c: const Color(0x88F8FAFC)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      _Tap(
                        radius: 8,
                        onTap: widget.onBookmark,
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            widget.bookmarked ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark,
                            size: 13,
                            color: widget.bookmarked ? _roseSoft : const Color(0x88F8FAFC),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Fiyat alanı (+40% kaldırıldı)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text('EGP ', style: _outfit(11.5, w: FontWeight.w700)),
                      Text(_num(wholePrice.toDouble()), style: _outfit(15, w: FontWeight.w700)),
                      Text(cents.toString().padLeft(2, '0'), style: _outfit(9.5, w: FontWeight.w600, c: const Color(0xCCF8FAFC))),
                      const Spacer(),
                      if (widget.supplier.isNotEmpty)
                        Flexible(
                          child: Text(
                            widget.supplier,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: _inter(9, c: const Color(0x70F8FAFC)),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  _StockGaugeBar(p: p, height: 4.5),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Container(
                        width: 5.5,
                        height: 5.5,
                        decoration: BoxDecoration(color: st.color, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '${st.label} ${_num(p.stock)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _inter(9.5, c: st.color, w: FontWeight.w500),
                        ),
                      ),
                      const Icon(CupertinoIcons.location_solid, size: 9.5, color: Color(0x70F8FAFC)),
                      const SizedBox(width: 3),
                      Text(
                        p.location.isNotEmpty ? p.location : '—',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _inter(9, c: const Color(0x70F8FAFC)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        flex: 6,
                        child: Material(
                          color: const Color(0xFF4A0A1A).withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            hoverColor: _redAccent.withValues(alpha: 0.35),
                            onTap: () => _showStock(context, p.id, 'in'),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: Center(
                                child: Text('+ Restock', style: _inter(10, c: Colors.white, w: FontWeight.w600)),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        flex: 4,
                        child: Material(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            hoverColor: Colors.white.withValues(alpha: 0.1),
                            onTap: () => _showStock(context, p.id, 'out'),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text('Use', style: _inter(10, c: const Color(0xCCF8FAFC), w: FontWeight.w500)),
                                  const SizedBox(width: 2),
                                  const Icon(CupertinoIcons.chevron_down, size: 9, color: Color(0x99F8FAFC)),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (p.needsAttention) ...[
                        const SizedBox(width: 5),
                        _IconAction(
                          icon: CupertinoIcons.car_detailed,
                          tooltip: tr('Reorder from supplier'),
                          color: _cyanSoft,
                          size: 28,
                          onTap: () => _showReorder(context, p.id),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductRow extends StatelessWidget {
  const _ProductRow({super.key, required this.p, required this.supplier, required this.selected, required this.onSelect, required this.last});
  final AppProduct p;
  final String supplier;
  final bool selected;
  final VoidCallback onSelect;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final color = _catColor(p.category);
    final st = _stockSt(p);
    return AnimatedContainer(
      duration: _fast,
      decoration: BoxDecoration(
        color: selected ? _redAccent.withValues(alpha: 0.09) : Colors.transparent,
        border: last ? null : Border(bottom: BorderSide(color: Colors.white.withValues(alpha: 0.05))),
      ),
      child: _Tap(
        radius: 0,
        onTap: () => _showDetail(context, p.id),
        child: Opacity(
          opacity: p.active ? 1 : 0.6,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                _Check(selected: selected, onTap: onSelect),
                const SizedBox(width: 6),
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(9)),
                  child: Icon(_catIcon(p.category), size: 13, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 4,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _outfit(12)),
                      Text(
                        [if (p.brand.isNotEmpty) p.brand, if (p.category.isNotEmpty) p.category].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _inter(9.5, c: const Color(0x80F8FAFC)),
                      ),
                    ],
                  ),
                ),
                Expanded(flex: 2, child: Text(p.sku.isEmpty ? '—' : p.sku, maxLines: 1, overflow: TextOverflow.ellipsis, style: _mono(10, c: const Color(0xB8F8FAFC)))),
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${_num(p.stock)} ${p.unit}', style: _mono(10.5, c: st.color == _emeraldSoft ? Colors.white : st.color, w: FontWeight.w600)),
                        const SizedBox(height: 3),
                        _StockGaugeBar(p: p, height: 3),
                      ],
                    ),
                  ),
                ),
                Expanded(flex: 2, child: Text(Fmt.egp(p.sellPrice), style: _mono(10.5))),
                Expanded(
                  flex: 2,
                  child: Text(supplier.isEmpty ? '—' : supplier, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10, c: const Color(0x88F8FAFC))),
                ),
                SizedBox(width: 96, child: Align(alignment: AlignmentDirectional.centerEnd, child: _Badge(label: st.label, color: st.color, icon: st.icon))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── Detail drawer ─────────────────────────
class _Usage {
  const _Usage(this.job, this.part);
  final AppJobOrder job;
  final AppJobPart part;
}

class _DetailDrawer extends ConsumerStatefulWidget {
  const _DetailDrawer({required this.id, required this.host});
  final String id;
  final BuildContext host;

  @override
  ConsumerState<_DetailDrawer> createState() => _DetailDrawerState();
}

class _DetailDrawerState extends ConsumerState<_DetailDrawer> {
  AppProduct? _last;
  String _tab = 'overview';
  bool _seeded = false;
  final _notes = TextEditingController();
  final _tag = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    _tag.dispose();
    super.dispose();
  }

  InventoryActions get _a => ref.read(inventoryActionsProvider);

  Future<void> _delete(AppProduct p) async {
    final actions = _a;
    final host = widget.host;
    Navigator.of(context).pop();
    try {
      await actions.delete(p.id);
      if (host.mounted) Toast.show(host, title: 'Product deleted', message: p.name, tone: StatusTone.warning);
    } catch (e) {
      if (host.mounted) Toast.show(host, title: 'Could not delete', message: '$e', tone: StatusTone.warning);
    }
  }

  Future<void> _addTag(AppProduct p, [String? v]) async {
    final t = (v ?? _tag.text).trim();
    _tag.clear();
    if (t.isEmpty || p.compatible.any((e) => e.toLowerCase() == t.toLowerCase())) return;
    await _try(context, () => _a.update(p.id, {'compatible': [...p.compatible, t]}));
  }

  List<_Usage> _usage(AppProduct p, List<AppJobOrder> jobs) {
    final key = p.name.trim().toLowerCase();
    final out = <_Usage>[];
    for (final j in jobs) {
      for (final part in j.parts) {
        if (part.name.trim().toLowerCase() == key) out.add(_Usage(j, part));
      }
    }
    out.sort((a, b) => b.job.createdAt.compareTo(a.job.createdAt));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final list = ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[];
    for (final e in list) {
      if (e.id == widget.id) {
        _last = e;
        break;
      }
    }
    final p = _last;
    if (p == null) return const SizedBox.shrink();

    final suppliers = ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[];
    AppSupplier? sup;
    for (final s in suppliers) {
      if (s.id == p.supplierId) {
        sup = s;
        break;
      }
    }
    final jobs = ref.watch(liveJobsProvider).asData?.value ?? const <AppJobOrder>[];
    final usage = _usage(p, jobs);

    if (!_seeded) {
      _seeded = true;
      _notes.text = p.notes;
    }

    final color = _catColor(p.category);
    final st = _stockSt(p);

    Widget content;
    switch (_tab) {
      case 'stock':
        content = _stockTab(p);
        break;
      case 'jobs':
        content = _jobsTab(p, usage);
        break;
      default:
        content = _overviewTab(p, sup);
    }

    return _DrawerShell(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 0),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(_catIcon(p.category), size: 18, color: color),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: _outfit(16)),
                      Text(
                        [if (p.brand.isNotEmpty) p.brand, if (p.category.isNotEmpty) p.category].join('  ·  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _inter(10.5, c: color),
                      ),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (p.sku.isNotEmpty) _Tag(p.sku, mono: true, icon: CupertinoIcons.doc_on_doc, onTap: () => _copy(context, 'SKU', p.sku)),
                  _Badge(label: st.label, color: st.color, icon: st.icon),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                Expanded(child: _Metric(label: 'In stock', value: '${_num(p.stock)} ${p.unit}', color: st.color)),
                const SizedBox(width: 8),
                Expanded(child: _Metric(label: 'Stock value', value: Fmt.egp(p.stockValue), color: _goldSoft)),
                const SizedBox(width: 8),
                Expanded(child: _Metric(label: 'Margin', value: p.sellPrice > 0 ? '${p.margin.toStringAsFixed(0)}%' : '—', color: p.margin >= 0 ? _emeraldSoft : _redAccent)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _Segmented(
                items: const ['overview', 'stock', 'jobs'],
                labels: const {'overview': 'Overview', 'stock': 'Stock', 'jobs': 'Jobs'},
                counts: {'stock': p.movements.length, 'jobs': usage.length},
                value: _tab,
                itemWidth: 104,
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
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
                  child: content,
                ),
              ),
            ),
          ),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              children: [
                _DeleteInline(onConfirm: () => _delete(p)),
                Wrap(
                  spacing: 8,
                  children: [
                    _Btn(label: 'Edit', icon: CupertinoIcons.pencil, color: const Color(0xCCF8FAFC), onTap: () => _showEdit(context, p)),
                    _Btn(label: 'Reorder', icon: CupertinoIcons.car_detailed, filled: true, onTap: () => _showReorder(context, p.id)),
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
      _FadeSlide(delay: Duration(milliseconds: 45 * i), dy: 8, child: items[i]),
      if (i != items.length - 1) const SizedBox(height: 10),
    ],
  ];

  Widget _overviewTab(AppProduct p, AppSupplier? sup) {
    final st = _stockSt(p);
    final dirty = _notes.text.trim() != p.notes.trim();
    final idea = p.needsAttention ? _suggestQty(p) : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _staggered([
        _Panel(
          title: 'Stock level',
          icon: CupertinoIcons.cube_box,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: p.stock),
                    duration: const Duration(milliseconds: 700),
                    curve: _ease,
                    builder: (_, v, __) => Text(_num(double.parse(v.toStringAsFixed(2))), style: _outfit(26, c: st.color == _emeraldSoft ? Colors.white : st.color)),
                  ),
                  const SizedBox(width: 6),
                  Padding(padding: const EdgeInsets.only(bottom: 5), child: Text(p.unit, style: _inter(11, c: const Color(0x88F8FAFC)))),
                  const Spacer(),
                  _Badge(label: st.label, color: st.color, icon: st.icon),
                ],
              ),
              const SizedBox(height: 10),
              _StockGaugeBar(p: p, height: 6),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text(p.reorderPoint > 0 ? 'Reorder at ${_num(p.reorderPoint)}' : 'No reorder point set', style: _inter(10, c: const Color(0x88F8FAFC))),
                  const Spacer(),
                  Text('Target ${_num(p.capacity)}', style: _inter(10, c: const Color(0x88F8FAFC))),
                ],
              ),
              if (p.onOrder > 0) ...[
                const SizedBox(height: 8),
                Text(
                  '${_num(p.onOrder)} ${p.unit} on open purchase orders — stock will reach ${_num(p.projectedStock)} ${p.unit} once delivered.',
                  style: _inter(10.5, c: _cyanSoft, h: 1.4),
                ),
              ],
              if (idea > 0) ...[
                const SizedBox(height: 8),
                Text('Suggested reorder: $idea ${p.unit} to reach the target level.', style: _inter(10.5, c: _amberSoft)),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Btn(label: 'Restock', icon: CupertinoIcons.add, filled: true, onTap: () => _showStock(context, p.id, 'in')),
                  _Btn(label: 'Use', icon: CupertinoIcons.minus, color: const Color(0xCCF8FAFC), onTap: () => _showStock(context, p.id, 'out')),
                  _Btn(label: 'Count', icon: CupertinoIcons.checkmark_alt, color: _violetSoft, onTap: () => _showStock(context, p.id, 'count')),
                ],
              ),
            ],
          ),
        ),
        _Group(
          title: 'Pricing',
          children: [
            _InfoRow(icon: CupertinoIcons.money_dollar_circle, label: 'Cost price', value: Fmt.egp(p.costPrice), mono: true),
            _InfoRow(icon: CupertinoIcons.creditcard, label: 'Sell price', value: Fmt.egp(p.sellPrice), mono: true),
            _InfoRow(icon: CupertinoIcons.arrow_up_right, label: 'Margin', value: p.sellPrice > 0 ? '${p.margin.toStringAsFixed(1)}%  ·  ${Fmt.egp(p.sellPrice - p.costPrice)} / ${p.unit}' : '—', valueColor: p.margin >= 0 ? _emeraldSoft : _redAccent),
            _InfoRow(icon: CupertinoIcons.cube_box, label: 'Stock value', value: Fmt.egp(p.stockValue), mono: true),
            _InfoRow(icon: CupertinoIcons.tag, label: 'Retail value', value: Fmt.egp(p.retailValue), mono: true),
          ],
        ),
        _Group(
          title: 'Details',
          children: [
            _InfoRow(icon: CupertinoIcons.tag, label: 'Brand', value: p.brand.isEmpty ? '—' : p.brand),
            _InfoRow(icon: CupertinoIcons.cube_box, label: 'Category', value: p.category.isEmpty ? '—' : p.category),
            _InfoRow(icon: CupertinoIcons.doc_text, label: 'Unit', value: p.unit),
            _InfoRow(icon: CupertinoIcons.number, label: 'SKU', value: p.sku.isEmpty ? '—' : p.sku, mono: true, onCopy: p.sku.isEmpty ? null : () => _copy(context, 'SKU', p.sku)),
            _InfoRow(icon: CupertinoIcons.barcode, label: 'Barcode', value: p.barcode.isEmpty ? '—' : p.barcode, mono: true, onCopy: p.barcode.isEmpty ? null : () => _copy(context, 'Barcode', p.barcode)),
            _InfoRow(icon: CupertinoIcons.location_solid, label: 'Location', value: p.location.isEmpty ? '—' : p.location),
            _InfoRow(icon: CupertinoIcons.clock, label: 'Last restocked', value: p.lastRestockedAt > 0 ? Fmt.dateTime(_ms(p.lastRestockedAt)) : 'Never'),
          ],
        ),
        _Panel(
          title: 'Supplier',
          icon: CupertinoIcons.car_detailed,
          child: sup == null
              ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                p.supplierName.isNotEmpty ? '${p.supplierName} is no longer in your suppliers list.' : 'No supplier linked yet. Link one to reorder in a single tap.',
                style: _inter(11, c: const Color(0x88F8FAFC), h: 1.4),
              ),
              const SizedBox(height: 8),
              _Btn(label: 'Link a supplier', icon: CupertinoIcons.car_detailed, onTap: () => _showEdit(context, p)),
            ],
          )
              : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(color: _catColor(sup.category).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                    child: Icon(CupertinoIcons.car_detailed, size: 15, color: _catColor(sup.category)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(sup.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _outfit(13)),
                        Text('${sup.leadTimeDays}-day lead time  ·  ${sup.paymentTerms == 0 ? 'Cash on delivery' : 'Net ${sup.paymentTerms}'}', style: _inter(10, c: const Color(0x88F8FAFC))),
                      ],
                    ),
                  ),
                  if (sup.phone.isNotEmpty) _IconAction(icon: CupertinoIcons.phone, tooltip: 'Copy phone', color: const Color(0x99F8FAFC), size: 32, onTap: () => _copy(context, 'Phone', sup!.phone)),
                ],
              ),
              if (sup.openOrders > 0) ...[
                const SizedBox(height: 8),
                Text('${sup.openOrders} open purchase order${sup.openOrders == 1 ? '' : 's'} with this supplier.', style: _inter(10.5, c: _cyanSoft)),
              ],
            ],
          ),
        ),
        _Panel(
          title: 'Fits vehicles',
          icon: CupertinoIcons.car_detailed,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSize(
                duration: _med,
                curve: _ease,
                alignment: Alignment.topCenter,
                child: p.compatible.isEmpty
                    ? Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('No compatibility listed yet.', style: _inter(11, c: const Color(0x88F8FAFC))))
                    : Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final c in p.compatible)
                        _Tag(c, onRemove: () => _try(context, () => _a.update(p.id, {'compatible': p.compatible.where((e) => e != c).toList()}))),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(child: _Field(controller: _tag, hint: 'Add a vehicle, e.g. Audi A5', icon: CupertinoIcons.add, onSubmitted: (_) => _addTag(p))),
                  const SizedBox(width: 8),
                  _Btn(label: 'Add', onTap: () => _addTag(p)),
                ],
              ),
            ],
          ),
        ),
        _Panel(
          title: 'Account',
          icon: CupertinoIcons.gear,
          child: _SwitchRow(
            icon: CupertinoIcons.cube_box,
            title: 'Active product',
            subtitle: 'Inactive products stay on file but leave the alerts',
            color: _emeraldSoft,
            value: p.active,
            onChanged: (v) => _try(context, () => _a.update(p.id, {'active': v})),
          ),
        ),
        _Panel(
          title: 'Notes',
          icon: CupertinoIcons.doc_text,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _Field(controller: _notes, hint: 'Storage tips, alternatives, supplier remarks…', maxLines: 3, onChanged: (_) => setState(() {})),
              AnimatedSize(
                duration: _med,
                curve: _ease,
                alignment: Alignment.topCenter,
                child: dirty
                    ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: _Btn(label: 'Save notes', icon: CupertinoIcons.checkmark_alt, filled: true, onTap: () => _try(context, () => _a.update(p.id, {'notes': _notes.text.trim()}), title: 'Notes saved', message: p.name)),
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

  Widget _stockTab(AppProduct p) {
    var run = p.stock;
    final tiles = <Widget>[];
    for (final m in p.movements) {
      tiles.add(_moveTile(m, run, p.unit));
      run -= m.qty;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _staggered([
        _Panel(
          title: 'Update stock',
          icon: CupertinoIcons.cube_box,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Every change is logged, so you always know where a part went.', style: _inter(11, c: const Color(0x88F8FAFC), h: 1.4)),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in _types)
                    _PickChip(
                      label: _mvInfo(t, 0).label,
                      icon: _mvInfo(t, 0).icon,
                      selected: false,
                      color: _mvInfo(t, 0).color,
                      onTap: () => _showStock(context, p.id, t),
                    ),
                ],
              ),
            ],
          ),
        ),
        _Panel(
          title: 'History',
          icon: CupertinoIcons.clock,
          child: tiles.isEmpty
              ? Text('No stock movements recorded yet.', style: _inter(11, c: const Color(0x88F8FAFC)))
              : Column(children: tiles),
        ),
      ]),
    );
  }

  Widget _moveTile(AppStockMove m, double balance, String unit) {
    final info = _mvInfo(m.type, m.qty);
    final positive = m.qty >= 0;
    return Padding(
      key: ValueKey(m.id),
      padding: const EdgeInsets.only(bottom: 7),
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(color: info.color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(9)),
              child: Icon(info.icon, size: 13, color: info.color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(info.label, style: _inter(11, c: Colors.white, w: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (m.at > 0) Fmt.dateTime(_ms(m.at)),
                      if (m.reference.isNotEmpty) m.reference,
                      if (m.note.isNotEmpty) m.note,
                    ].join('  ·  '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _inter(9.5, c: const Color(0x88F8FAFC)),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('${positive ? '+' : ''}${_num(m.qty)}', style: _mono(12, c: positive ? _emeraldSoft : _amberSoft, w: FontWeight.w600)),
                Text('→ ${_num(balance)} $unit', style: _mono(9, c: const Color(0x70F8FAFC))),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _jobsTab(AppProduct p, List<_Usage> usage) {
    final totalQty = usage.fold<int>(0, (a, u) => a + u.part.qty);
    final revenue = usage.fold<double>(0, (a, u) => a + u.part.total);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _staggered([
        Row(
          children: [
            Expanded(child: _Metric(label: 'Used in jobs', value: '$totalQty ${p.unit}', color: _cyanSoft)),
            const SizedBox(width: 8),
            Expanded(child: _Metric(label: 'Billed', value: Fmt.egp(revenue), color: _emeraldSoft)),
          ],
        ),
        if (usage.isEmpty)
          _MiniEmpty(
            icon: CupertinoIcons.wrench,
            title: 'Not used in any job yet',
            text: 'When a job order lists a part named "${p.name}", it shows up here automatically.',
          )
        else
          _Panel(
            title: 'Job orders',
            icon: CupertinoIcons.wrench,
            child: Column(
              children: [
                for (final u in usage)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.03),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(u.job.code.isEmpty ? 'Job' : u.job.code, style: _mono(10.5, c: _goldSoft, w: FontWeight.w600)),
                                    const SizedBox(width: 6),
                                    if (u.job.plate.isNotEmpty) _Tag(u.job.plate, mono: true),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  [if (u.job.vehicleLabel.isNotEmpty) u.job.vehicleLabel, if (u.job.createdAt > 0) Fmt.date(_ms(u.job.createdAt))].join('  ·  '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: _inter(9.5, c: const Color(0x88F8FAFC)),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('×${u.part.qty}', style: _mono(11, w: FontWeight.w600)),
                              Text(Fmt.egp(u.part.total), style: _mono(9.5, c: const Color(0x88F8FAFC))),
                            ],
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

// ───────────────────────── Stock dialog ─────────────────────────
class _StockDialog extends ConsumerStatefulWidget {
  const _StockDialog({required this.productId, required this.type});
  final String productId;
  final String type;

  @override
  ConsumerState<_StockDialog> createState() => _StockDialogState();
}

class _StockDialogState extends ConsumerState<_StockDialog> {
  late String _type = widget.type;
  final _qty = TextEditingController();
  final _note = TextEditingController();
  final _ref = TextEditingController();
  String? _poId;
  int _poIdx = -1;
  int _poLeft = 0;
  bool _received = false;
  String? _error;

  // Siparişsiz satın alma: stok girişiyle birlikte gider yazılır. Düzeltmeler için kapatılır.
  final _cost = TextEditingController();
  bool _purchase = true;
  bool _paid = true;

  /// Bu diyalogdaki kaydın kimliği: çift gönderim / yeniden deneme ikinci kayıt üretmez.
  late final String _opId = ref.read(inventoryActionsProvider).newOpId();

  /// Kayıt sürerken (ve başarıyla kapanırken) ikinci tıklama yok sayılır.
  bool _saving = false;

  bool get _records => _type == 'in' && _poId == null && _purchase;

  @override
  void initState() {
    super.initState();
    final p = _current();
    _qty.text = _type == 'count' ? _num(p?.stock ?? 0) : '1';
    if (p != null && p.costPrice > 0) _cost.text = _num(p.costPrice);
  }

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    _ref.dispose();
    _cost.dispose();
    super.dispose();
  }

  AppProduct? _current() {
    final all = ref.read(inventoryProvider).asData?.value ?? const <AppProduct>[];
    for (final p in all) {
      if (p.id == widget.productId) return p;
    }
    return null;
  }

  void _setType(String t, AppProduct p) {
    setState(() {
      _type = t;
      _qty.text = t == 'count' ? _num(p.stock) : '1';
      _poId = null;
      _poIdx = -1;
      _poLeft = 0;
      _received = false;
      _error = null;
    });
  }

  double _delta(AppProduct p) {
    final q = _parseD(_qty.text);
    switch (_type) {
      case 'in':
      case 'return':
        return q;
      case 'count':
        return q - p.stock;
      default:
        return -q;
    }
  }

  Future<void> _submit(AppProduct p, AppSupplier? sup) async {
    if (_saving) return;
    final q = _parseD(_qty.text);
    if (_type != 'count' && q <= 0) {
      setState(() => _error = 'Enter a quantity greater than zero.');
      return;
    }
    if (_type == 'count' && q < 0) {
      setState(() => _error = 'The counted quantity cannot be negative.');
      return;
    }
    if ((_type == 'out' || _type == 'damaged') && q > p.stock) {
      setState(() => _error = 'Only ${_num(p.stock)} ${p.unit} in stock.');
      return;
    }
    final delta = _delta(p);
    if (delta == 0) {
      setState(() => _error = 'Nothing to change — the quantity is already correct.');
      return;
    }
    if (_records && q * _parseD(_cost.text) < 0.005) {
      setState(() => _error = 'Enter the unit purchase cost, or turn off the purchase expense.');
      return;
    }
    final cost = _parseD(_cost.text);
    _saving = true;
    try {
      if (_type == 'in' && _received && _poId != null && _poIdx >= 0 && sup != null) {
        // Sipariş teslimi: stok + PO kalemi + borç TEK atomik işlemde (stok iki kez artmaz).
        if (q != q.roundToDouble() || q.toInt() > _poLeft) {
          _saving = false;
          setState(() => _error = 'This order line has only $_poLeft ${p.unit} left to receive.');
          return;
        }
        final products = ref.read(inventoryProvider).asData?.value ?? const <AppProduct>[];
        await ref.read(supplierActionsProvider).receive(
              sup.id,
              _poId!,
              qtyByItem: {_poIdx: q.toInt()},
              products: products,
              receiptId: _opId,
              note: _note.text.trim(),
            );
      } else if (_records) {
        await ref.read(inventoryActionsProvider).receivePurchase(
              p,
              qty: q,
              unitCost: cost,
              opId: _opId,
              paid: _paid,
              method: 'cash',
              note: _note.text.trim(),
              reference: _ref.text.trim(),
            );
      } else {
        await ref.read(inventoryActionsProvider).adjust(p, delta, type: _type, note: _note.text.trim(), reference: _ref.text.trim(), opId: _opId);
      }
      if (!mounted) return;
      Toast.show(
        context,
        title: _records ? 'Stock and expense recorded' : 'Stock updated',
        message: '${p.name} · ${delta > 0 ? '+' : ''}${_num(delta)} ${p.unit}${_records ? ' · EGP ${_num(q * cost)}' : ''}',
      );
      Navigator.of(context).pop();
    } catch (e) {
      _saving = false;
      if (mounted) setState(() => _error = 'Could not update stock: ${_errText(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[];
    AppProduct? p;
    for (final e in all) {
      if (e.id == widget.productId) {
        p = e;
        break;
      }
    }
    if (p == null) return const SizedBox.shrink();

    final suppliers = ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[];
    AppSupplier? sup;
    for (final s in suppliers) {
      if (s.id == p.supplierId) {
        sup = s;
        break;
      }
    }

    final info = _mvInfo(_type, 0);
    final delta = _delta(p);
    final after = p.stock + delta;
    final openPos = <AppOpenPoLine>[];
    if (sup != null && _type == 'in') {
      final supOnly = suppliers.where((x) => x.id == sup!.id).toList();
      openPos.addAll(StockPlanner.openLines(supOnly, all, productId: p.id));
    }

    return _DialogShell(
      maxWidth: 540,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AnimatedContainer(
                  duration: _med,
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: info.color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(11)),
                  child: Icon(info.icon, size: 16, color: info.color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Update stock', style: _outfit(16)),
                      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10.5, c: _catColor(p.category))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in _types)
                  _PickChip(label: _mvInfo(t, 0).label, icon: _mvInfo(t, 0).icon, selected: _type == t, color: _mvInfo(t, 0).color, onTap: () => _setType(t, p!)),
              ],
            ),
            const SizedBox(height: 14),
            _Label(_type == 'count' ? 'Counted quantity (${p.unit})' : 'Quantity (${p.unit})'),
            _Stepper(controller: _qty, onChanged: () => setState(() => _error = null)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: info.color.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Text('${_num(p.stock)} ${p.unit}', style: _mono(11.5, c: const Color(0x88F8FAFC))),
                  const SizedBox(width: 8),
                  Icon(CupertinoIcons.arrow_right, size: 12, color: info.color),
                  const SizedBox(width: 8),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: after < 0 ? 0 : after),
                    duration: const Duration(milliseconds: 400),
                    curve: _ease,
                    builder: (_, v, __) => Text('${_num(double.parse(v.toStringAsFixed(2)))} ${p!.unit}', style: _mono(13.5, c: info.color, w: FontWeight.w600)),
                  ),
                  const Spacer(),
                  Text(delta == 0 ? 'No change' : '${delta > 0 ? '+' : ''}${_num(delta)}', style: _mono(11, c: delta >= 0 ? _emeraldSoft : _amberSoft)),
                ],
              ),
            ),
            if (openPos.isNotEmpty) ...[
              const SizedBox(height: 14),
              const _Label('Matching open purchase orders'),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in openPos)
                    _PickChip(
                      label: '${e.order.number} · ${e.item.remaining} ${p.unit} left',
                      icon: CupertinoIcons.car_detailed,
                      selected: _poId == e.order.id && _poIdx == e.index,
                      color: _cyanSoft,
                      onTap: () => setState(() {
                        if (_poId == e.order.id && _poIdx == e.index) {
                          _poId = null;
                          _poIdx = -1;
                          _poLeft = 0;
                          _received = false;
                          _ref.clear();
                        } else {
                          _poId = e.order.id;
                          _poIdx = e.index;
                          _poLeft = e.item.remaining;
                          _qty.text = '${e.item.remaining}';
                          _ref.text = e.order.number;
                          _received = true;
                        }
                      }),
                    ),
                ],
              ),
              AnimatedSize(
                duration: _med,
                curve: _ease,
                alignment: Alignment.topCenter,
                child: _poId == null
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: _SwitchRow(
                    icon: CupertinoIcons.checkmark_alt_circle,
                    title: 'Receive against this order',
                    subtitle: 'Books only this quantity on ${_ref.text} and adds it to supplier payables; the rest stays open',
                    color: _emeraldSoft,
                    value: _received,
                    onChanged: (v) => setState(() => _received = v),
                  ),
                ),
              ),
            ],
            if (_type == 'in' && _poId == null) ...[
              const SizedBox(height: 14),
              _SwitchRow(
                icon: CupertinoIcons.money_dollar_circle,
                title: 'Record purchase expense',
                subtitle: 'Turn off for corrections or stock that was already paid for',
                color: _emeraldSoft,
                value: _purchase,
                onChanged: (v) => setState(() {
                  _purchase = v;
                  _error = null;
                }),
              ),
              if (_purchase) ...[
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _Label('Unit purchase cost'),
                          _Field(
                            controller: _cost,
                            hint: '0',
                            prefix: 'EGP  ',
                            keyboard: const TextInputType.numberWithOptions(decimal: true),
                            formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                            onChanged: (_) => setState(() => _error = null),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Wrap(
                        spacing: 6,
                        children: [
                          _PickChip(label: 'Paid', selected: _paid, color: _emeraldSoft, onTap: () => setState(() => _paid = true)),
                          _PickChip(label: 'Unpaid', selected: !_paid, color: _amberSoft, onTap: () => setState(() => _paid = false)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('Expense total: EGP ${_num(math.max(0, _parseD(_qty.text)) * _parseD(_cost.text))}', style: _mono(11, c: _emeraldSoft)),
              ],
            ],
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 2,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Reference'),
                      _Field(controller: _ref, hint: 'JO-0001, PO-0003…', icon: CupertinoIcons.number),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Note (optional)'),
                      _Field(controller: _note, hint: 'Reason or remark', icon: CupertinoIcons.doc_text),
                    ],
                  ),
                ),
              ],
            ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(padding: const EdgeInsets.only(top: 10), child: Text(_error!, style: _inter(11, c: _redAccent))),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _Btn(label: 'Cancel', color: const Color(0x88F8FAFC), onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _Btn(label: 'Save', icon: CupertinoIcons.checkmark_alt, filled: true, color: info.color, onTap: () => _submit(p!, sup)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Reorder dialog ─────────────────────────
class _ReorderDialog extends ConsumerStatefulWidget {
  const _ReorderDialog({required this.productId});
  final String productId;

  @override
  ConsumerState<_ReorderDialog> createState() => _ReorderDialogState();
}

class _ReorderDialogState extends ConsumerState<_ReorderDialog> {
  final _qty = TextEditingController();
  final _price = TextEditingController();
  final _notes = TextEditingController();
  String _supId = '';
  DateTime? _expected;
  String? _error;
  bool _seeded = false;

  @override
  void dispose() {
    _qty.dispose();
    _price.dispose();
    _notes.dispose();
    super.dispose();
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

  Future<void> _submit(AppProduct p, AppSupplier sup, int existingMax, DateTime expected) async {
    final q = int.tryParse(_qty.text.trim()) ?? 0;
    if (q < 1) {
      setState(() => _error = 'Order at least 1 ${p.unit}.');
      return;
    }
    final price = _parseD(_price.text);
    try {
      final number = await ref.read(supplierActionsProvider).placeOrder(
        sup.id,
        items: [AppSupplierItem(productId: p.id, sku: p.sku, name: p.name, qty: q, unitPrice: price)],
        expectedAt: expected.millisecondsSinceEpoch,
        notes: _notes.text.trim().isEmpty ? 'Reorder from inventory · ${p.sku}' : _notes.text.trim(),
        existingMax: existingMax,
      );
      if (p.supplierId != sup.id) {
        await ref.read(inventoryActionsProvider).update(p.id, {'supplierId': sup.id, 'supplierName': sup.name});
      }
      if (!mounted) return;
      Toast.show(context, title: 'Order $number placed', message: '${sup.name} · ${Fmt.egp(q * price)}');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not place order: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[];
    AppProduct? p;
    for (final e in all) {
      if (e.id == widget.productId) {
        p = e;
        break;
      }
    }
    if (p == null) return const SizedBox.shrink();

    final suppliers = ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[];
    if (!_seeded) {
      _seeded = true;
      _supId = p.supplierId;
      _qty.text = '${_suggestQty(p)}';
      _price.text = p.costPrice > 0 ? _num(p.costPrice) : '';
    }

    AppSupplier? sup;
    for (final s in suppliers) {
      if (s.id == _supId) {
        sup = s;
        break;
      }
    }

    final q = int.tryParse(_qty.text.trim()) ?? 0;
    final price = _parseD(_price.text);
    final expected = _expected ?? DateTime.now().add(Duration(days: sup?.leadTimeDays ?? 3));
    final dueText = sup == null
        ? ''
        : (sup.paymentTerms == 0 ? 'Cash on delivery' : 'Payment due ${Fmt.date(expected.add(Duration(days: sup.paymentTerms)))}');

    return _DialogShell(
      maxWidth: 560,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: _cyanSoft.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(11)),
                  child: const Icon(CupertinoIcons.car_detailed, size: 16, color: _cyanSoft),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Reorder from supplier', style: _outfit(16)),
                      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10.5, c: _catColor(p.category))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 14),
            const _Label('Supplier'),
            if (suppliers.isEmpty)
              _MiniEmpty(icon: CupertinoIcons.car_detailed, title: 'No suppliers yet', text: 'Add a supplier first, then you can order stock from here.')
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final s in suppliers.where((s) => s.active))
                    _PickChip(label: s.name, icon: CupertinoIcons.car_detailed, selected: _supId == s.id, color: _catColor(s.category), onTap: () => setState(() => _supId = s.id)),
                ],
              ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Label('Quantity (${p.unit})'),
                      _Stepper(controller: _qty, decimal: false, compact: true, min: 1, onChanged: () => setState(() => _error = null)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const _Label('Unit cost'),
                      _Field(
                        controller: _price,
                        hint: '0',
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
            const SizedBox(height: 8),
            Text(
              p.suggestedOrderQty <= 0
                  ? '${_num(p.stock)} in stock + ${_num(p.onOrder)} on order — already covers the target.'
                  : '${_num(p.stock)} in stock${p.onOrder > 0 ? ' + ${_num(p.onOrder)} on order' : ''} · suggested ${_suggestQty(p)} ${p.unit}'
                      '${p.leadDemand >= 1 ? ' (incl. ~${_num(p.leadDemand.ceilToDouble())} expected use during the ${p.leadTimeDays}-day lead time)' : ''}.',
              style: _inter(10, c: const Color(0x88F8FAFC)),
            ),
            if (p.onOrder > 0) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: _amberSoft.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(11)),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(CupertinoIcons.exclamationmark_triangle, size: 13, color: _amberSoft),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${_num(p.onOrder)} ${p.unit} of ${p.name} are already on open purchase orders'
                        '${StockPlanner.openLines(suppliers, all, productId: p.id).map((l) => l.order.number).toSet().isEmpty ? '' : ' (${StockPlanner.openLines(suppliers, all, productId: p.id).map((l) => l.order.number).toSet().join(', ')})'}. Order again only if you need more.',
                        style: _inter(10.5, c: const Color(0xCCF8FAFC), h: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            _PickTile(label: 'Expected delivery', value: Fmt.date(expected), icon: CupertinoIcons.calendar, onTap: () => _pickDate(expected)),
            if (sup != null) ...[
              const SizedBox(height: 5),
              Text('${sup.leadTimeDays}-day lead time · $dueText', style: _inter(10, c: const Color(0x88F8FAFC))),
            ],
            const SizedBox(height: 12),
            const _Label('Notes (optional)'),
            _Field(controller: _notes, hint: 'Delivery instructions, discount agreed…', maxLines: 2),
            const SizedBox(height: 14),
            Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
            const SizedBox(height: 10),
            Row(
              children: [
                Text('ORDER TOTAL', style: _inter(9.5, c: const Color(0x88F8FAFC), ls: 1.1, w: FontWeight.w500)),
                const Spacer(),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: q * price),
                  duration: const Duration(milliseconds: 500),
                  curve: _ease,
                  builder: (_, v, __) => Text(Fmt.egp(v), style: _mono(15.5, c: _goldSoft, w: FontWeight.w600)),
                ),
              ],
            ),
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: _inter(11, c: _redAccent))),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _Btn(label: 'Cancel', color: const Color(0x88F8FAFC), onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _Btn(
                  label: 'Place order',
                  icon: CupertinoIcons.checkmark_alt,
                  filled: true,
                  onTap: sup == null ? null : () => _submit(p!, sup!, _poMax(suppliers), expected),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Bulk reorder ─────────────────────────
class _BulkReorderDialog extends ConsumerStatefulWidget {
  const _BulkReorderDialog({required this.ids});
  final List<String> ids;

  @override
  ConsumerState<_BulkReorderDialog> createState() => _BulkReorderDialogState();
}

class _BulkReorderDialogState extends ConsumerState<_BulkReorderDialog> {
  final Map<String, TextEditingController> _qty = {};
  String? _error;

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit(Map<String, List<AppProduct>> groups, Map<String, AppSupplier> supMap, int existingMax) async {
    final actions = ref.read(supplierActionsProvider);
    final numbers = <String>[];
    try {
      for (final e in groups.entries) {
        final sup = supMap[e.key]!;
        final items = <AppSupplierItem>[];
        for (final p in e.value) {
          final q = int.tryParse(_qty[p.id]?.text.trim() ?? '') ?? 0;
          if (q >= 1) items.add(AppSupplierItem(productId: p.id, sku: p.sku, name: p.name, qty: q, unitPrice: p.costPrice));
        }
        if (items.isEmpty) continue;
        final n = await actions.placeOrder(
          sup.id,
          items: items,
          expectedAt: DateTime.now().add(Duration(days: sup.leadTimeDays)).millisecondsSinceEpoch,
          notes: 'Auto reorder from inventory',
          existingMax: existingMax,
        );
        numbers.add(n);
      }
      if (!mounted) return;
      if (numbers.isEmpty) {
        setState(() => _error = 'Set a quantity for at least one product.');
        return;
      }
      Toast.show(context, title: '${numbers.length} order${numbers.length == 1 ? '' : 's'} placed', message: numbers.join(', '));
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not place orders: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[];
    final suppliers = ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[];
    final supMap = {for (final s in suppliers) s.id: s};

    final products = all.where((p) => widget.ids.contains(p.id)).toList();
    final groups = <String, List<AppProduct>>{};
    final skipped = <AppProduct>[];
    for (final p in products) {
      if (p.supplierId.isNotEmpty && supMap.containsKey(p.supplierId)) {
        groups.putIfAbsent(p.supplierId, () => []).add(p);
        _qty.putIfAbsent(p.id, () => TextEditingController(text: '${_bulkQty(p)}'));
      } else {
        skipped.add(p);
      }
    }

    double total = 0;
    for (final g in groups.values) {
      for (final p in g) {
        total += (int.tryParse(_qty[p.id]?.text.trim() ?? '') ?? 0) * p.costPrice;
      }
    }

    return _DialogShell(
      maxWidth: 620,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: _cyanSoft.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(11)),
                  child: const Icon(CupertinoIcons.car_detailed, size: 16, color: _cyanSoft),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Reorder from suppliers', style: _outfit(16)),
                      Text('One purchase order per supplier, created for you.', style: _inter(10.5, c: const Color(0x88F8FAFC))),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
            const SizedBox(height: 14),
            if (groups.isEmpty)
              _MiniEmpty(
                icon: CupertinoIcons.car_detailed,
                title: 'No supplier linked',
                text: 'None of the selected products has a supplier. Edit a product and link one to enable reordering.',
              )
            else
              for (final e in groups.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _Panel(
                    title: supMap[e.key]!.name,
                    icon: CupertinoIcons.car_detailed,
                    child: Column(
                      children: [
                        for (final p in e.value)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11.5, c: Colors.white, w: FontWeight.w500)),
                                      Text(
                                        '${_num(p.stock)} in stock${p.onOrder > 0 ? ' · ${_num(p.onOrder)} on order' : ''} · ${Fmt.egp(p.costPrice)} each${p.isCovered ? ' · covered by open order' : ''}',
                                        style: _inter(10, c: p.isCovered ? _cyanSoft : const Color(0x88F8FAFC)),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(
                                  width: 140,
                                  child: _Stepper(controller: _qty[p.id]!, decimal: false, compact: true, min: 0, onChanged: () => setState(() => _error = null)),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            if (skipped.isNotEmpty) ...[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: _amberSoft.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(CupertinoIcons.exclamationmark_triangle, size: 13, color: _amberSoft),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${skipped.length} product${skipped.length == 1 ? '' : 's'} skipped (no supplier linked): ${skipped.take(4).map((e) => e.name).join(', ')}${skipped.length > 4 ? '…' : ''}',
                        style: _inter(10.5, c: const Color(0xCCF8FAFC), h: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (groups.isNotEmpty) ...[
              Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Text('${groups.length} ORDER${groups.length == 1 ? '' : 'S'} · TOTAL', style: _inter(9.5, c: const Color(0x88F8FAFC), ls: 1.1, w: FontWeight.w500)),
                  const Spacer(),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: total),
                    duration: const Duration(milliseconds: 500),
                    curve: _ease,
                    builder: (_, v, __) => Text(Fmt.egp(v), style: _mono(15.5, c: _goldSoft, w: FontWeight.w600)),
                  ),
                ],
              ),
            ],
            AnimatedSize(
              duration: _med,
              curve: _ease,
              alignment: Alignment.topCenter,
              child: _error == null
                  ? const SizedBox(width: double.infinity)
                  : Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: _inter(11, c: _redAccent))),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                _Btn(label: 'Cancel', color: const Color(0x88F8FAFC), onTap: () => Navigator.of(context).pop()),
                const SizedBox(width: 8),
                _Btn(
                  label: 'Place ${groups.length} order${groups.length == 1 ? '' : 's'}',
                  icon: CupertinoIcons.checkmark_alt,
                  filled: true,
                  onTap: groups.isEmpty ? null : () => _submit(groups, supMap, _poMax(suppliers)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── Add / Edit product drawer (wizard) ─────────────────────────
class _ProductDrawer extends ConsumerStatefulWidget {
  const _ProductDrawer({this.edit, this.initialBarcode = ''});
  final AppProduct? edit;

  /// Yeni ürün: barkod okuyucudan gelen kod.
  final String initialBarcode;

  @override
  ConsumerState<_ProductDrawer> createState() => _ProductDrawerState();
}

class _ProductDrawerState extends ConsumerState<_ProductDrawer> {
  final _name = TextEditingController();
  final _brand = TextEditingController();
  final _category = TextEditingController();
  final _sku = TextEditingController();
  final _barcode = TextEditingController();
  final _desc = TextEditingController();
  final _cost = TextEditingController();
  final _sell = TextEditingController();
  final _stock = TextEditingController();
  final _reorder = TextEditingController();
  final _max = TextEditingController();
  final _location = TextEditingController();
  final _notes = TextEditingController();
  final _compatInput = TextEditingController();
  final _supSearch = TextEditingController();

  int _step = 0;
  int _dir = 1;
  String? _error;
  String _unit = 'pcs';
  String _supplierId = '';
  List<String> _compat = [];
  bool _active = true;
  bool _skuTouched = false;

  /// Ürünün eklendiği teslim alınmış sipariş kalemi (seçildiyse).
  AppReceivedLine? _from;

  /// Bu formdan oluşacak kaydın kimliği: çift gönderim ikinci ürün üretmez.
  late String _opId = ref.read(inventoryActionsProvider).newOpId();

  bool get _editing => widget.edit != null;

  /// Kayıt sürerken (ve başarıyla kapanırken) ikinci tıklama yok sayılır.
  bool _saving = false;

  /// Teslim alınan kalemi forma uygular; aynı kaleme ikinci dokunuş seçimi kaldırır.
  void _pickReceived(AppReceivedLine l) {
    final off = _from?.key == l.key;
    setState(() {
      _error = null;
      _from = off ? null : l;
      _name.text = off ? '' : l.item.name;
      _cost.text = off || l.item.unitPrice <= 0 ? '' : _num(l.item.unitPrice);
      _stock.text = off ? '' : '${l.qty}';
      _supplierId = off ? '' : l.supplier.id;
      if (!off && l.item.sku.isNotEmpty && !_all.any((p) => p.sku.trim().toLowerCase() == l.item.sku.trim().toLowerCase())) {
        _sku.text = l.item.sku;
        _skuTouched = true;
      }
    });
  }

  /// Kalemin ürünü envanterde zaten var: gelen miktar o ürünün stoğuna eklenir.
  Future<void> _addToExisting(AppReceivedLine l) async {
    final p = l.match!;
    final ok = await rvConfirm(
      context,
      title: 'Add to existing stock?',
      message: '${p.name} is already in inventory. ${l.qty} received on ${l.order.number} will be added to its stock. No new expense is created.',
      confirmLabel: 'Add to stock',
      danger: false,
      icon: CupertinoIcons.cube_box,
    );
    if (!ok || !mounted || _saving) return;
    _saving = true;
    try {
      await ref.read(inventoryActionsProvider).addReceived(l, p, opId: _opId);
      if (!mounted) return;
      Toast.show(context, title: 'Stock updated', message: '${p.name} · +${l.qty} ${p.unit}');
      setState(() {
        _opId = ref.read(inventoryActionsProvider).newOpId();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = _errText(e));
    } finally {
      _saving = false;
    }
  }

  @override
  void initState() {
    super.initState();
    final e = widget.edit;
    if (e != null) {
      _name.text = e.name;
      _brand.text = e.brand;
      _category.text = e.category;
      _sku.text = e.sku;
      _barcode.text = e.barcode;
      _desc.text = e.description;
      _cost.text = e.costPrice > 0 ? _num(e.costPrice) : '';
      _sell.text = e.sellPrice > 0 ? _num(e.sellPrice) : '';
      _stock.text = _num(e.stock);
      _reorder.text = e.reorderPoint > 0 ? _num(e.reorderPoint) : '';
      _max.text = e.maxStock > 0 ? _num(e.maxStock) : '';
      _location.text = e.location;
      _notes.text = e.notes;
      _unit = e.unit;
      _supplierId = e.supplierId;
      _compat = [...e.compatible];
      _active = e.active;
      _skuTouched = true;
    } else if (widget.initialBarcode.isNotEmpty) {
      _barcode.text = widget.initialBarcode;
    }
  }

  /// Çekmece açıkken okutulan barkod mevcut Barcode alanına yazılır (başka işlem yapılmaz).
  void _onScan(String code) {
    final used = _all.where((p) => p.id != widget.edit?.id && p.barcode.trim().isNotEmpty && p.barcode.trim().toUpperCase() == code.trim().toUpperCase()).toList();
    setState(() => _barcode.text = code);
    Toast.show(
      context,
      title: used.isEmpty ? 'Barcode captured' : 'Barcode already in use',
      message: used.isEmpty ? code : '$code · ${used.first.name}',
      tone: used.isEmpty ? StatusTone.accent : StatusTone.warning,
      icon: CupertinoIcons.barcode,
    );
  }

  @override
  void dispose() {
    for (final c in [_name, _brand, _category, _sku, _barcode, _desc, _cost, _sell, _stock, _reorder, _max, _location, _notes, _compatInput, _supSearch]) {
      c.dispose();
    }
    super.dispose();
  }

  List<AppProduct> get _all => ref.read(inventoryProvider).asData?.value ?? const <AppProduct>[];

  void _autoSku() {
    if (_editing || _skuTouched) return;
    final c = _category.text.trim();
    if (c.isEmpty) return;
    _sku.text = _suggestSku(c, _all);
  }

  String? _validate(int step) {
    if (step == 0) {
      if (_name.text.trim().isEmpty) return 'Enter the product name.';
      if (_category.text.trim().isEmpty) return 'Pick or type a category.';
      final sku = _sku.text.trim().toLowerCase();
      if (sku.isNotEmpty && _all.any((p) => p.sku.trim().toLowerCase() == sku && p.id != widget.edit?.id)) {
        return 'This SKU is already used by another product.';
      }
    }
    if (step == 1) {
      final re = _parseD(_reorder.text);
      final mx = _parseD(_max.text);
      if (mx > 0 && re > mx) return 'The reorder point cannot be higher than the target stock.';
      if (!_editing && _parseD(_stock.text) < 0) return 'Opening stock cannot be negative.';
      final from = _from;
      if (from != null) {
        final q = _parseD(_stock.text);
        if (q < 1 || q != q.roundToDouble() || q > from.qty) return 'Enter a whole quantity between 1 and ${from.qty} (received on ${from.order.number}).';
      }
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

  void _addCompat([String? v]) {
    final t = (v ?? _compatInput.text).trim();
    if (t.isEmpty) return;
    setState(() {
      if (!_compat.any((e) => e.toLowerCase() == t.toLowerCase())) _compat.add(t);
      _compatInput.clear();
    });
  }

  Future<void> _submit() async {
    if (_saving) return;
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
    if (_compatInput.text.trim().isNotEmpty) _addCompat();

    final suppliers = ref.read(suppliersProvider).asData?.value ?? const <AppSupplier>[];
    var supName = '';
    for (final s in suppliers) {
      if (s.id == _supplierId) supName = s.name;
    }

    final actions = ref.read(inventoryActionsProvider);
    _saving = true;
    try {
      if (_editing) {
        await actions.update(widget.edit!.id, <String, Object?>{
          'name': _name.text.trim(),
          'sku': _sku.text.trim().toUpperCase(),
          'barcode': _barcode.text.trim(),
          'brand': _brand.text.trim(),
          'category': _category.text.trim(),
          'unit': _unit,
          'description': _desc.text.trim(),
          'reorderPoint': _parseD(_reorder.text),
          'maxStock': _parseD(_max.text),
          'costPrice': _parseD(_cost.text),
          'sellPrice': _parseD(_sell.text),
          'location': _location.text.trim(),
          'supplierId': _supplierId,
          'supplierName': supName,
          'compatible': _compat,
          'notes': _notes.text.trim(),
          'active': _active,
        });
      } else {
        await actions.create(
          name: _name.text.trim(),
          sku: _sku.text.trim().toUpperCase(),
          barcode: _barcode.text.trim(),
          brand: _brand.text.trim(),
          category: _category.text.trim(),
          unit: _unit,
          description: _desc.text.trim(),
          stock: _parseD(_stock.text),
          reorderPoint: _parseD(_reorder.text),
          maxStock: _parseD(_max.text),
          costPrice: _parseD(_cost.text),
          sellPrice: _parseD(_sell.text),
          location: _location.text.trim(),
          supplierId: _supplierId,
          supplierName: supName,
          compatible: _compat,
          notes: _notes.text.trim(),
          active: _active,
          from: _from,
          opId: _opId,
        );
      }
      if (!mounted) return;
      Toast.show(context, title: _editing ? 'Product updated' : 'Product added', message: _from == null ? _name.text.trim() : '${_name.text.trim()} · ${_from!.order.number}');
      Navigator.of(context).pop();
    } catch (e) {
      _saving = false;
      if (mounted) setState(() => _error = 'Could not save: ${_errText(e)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    const stepTitles = ['Basics', 'Pricing', 'Sourcing'];
    const stepHints = ['What it is and how you find it', 'Cost, price and stock levels', 'Who supplies it and what it fits'];
    final color = _catColor(_category.text);

    Widget body;
    switch (_step) {
      case 0:
        body = _stepBasics();
        break;
      case 1:
        body = _stepPricing();
        break;
      default:
        body = _stepSourcing();
    }

    return BarcodeScanScope(
      captureWhileTyping: true,
      onScan: _onScan,
      child: _DrawerShell(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 12, 0),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: _redAccent.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(11)),
                  child: Icon(_editing ? CupertinoIcons.pencil : CupertinoIcons.cube_box, size: 16, color: _roseSoft),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_editing ? 'Edit product' : 'Add product', style: _outfit(16)),
                      AnimatedSwitcher(
                        duration: _fast,
                        child: Text(stepHints[_step], key: ValueKey(_step), style: _inter(10.5, c: const Color(0x88F8FAFC))),
                      ),
                    ],
                  ),
                ),
                const _CloseX(),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: _StepBar(step: _step, labels: stepTitles),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: _Preview(
              name: _name.text.trim(),
              category: _category.text.trim(),
              brand: _brand.text.trim(),
              sku: _sku.text.trim(),
              sell: _parseD(_sell.text),
              unit: _unit,
              color: color,
            ),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              switchInCurve: _ease,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.topCenter,
                fit: StackFit.expand,
                children: [...previous, if (current != null) current],
              ),
              transitionBuilder: (c, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween<Offset>(begin: Offset(0.07 * _dir, 0), end: Offset.zero).animate(a), child: c),
              ),
              child: KeyedSubtree(
                key: ValueKey(_step),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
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
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(CupertinoIcons.exclamationmark_triangle, size: 12, color: _redAccent),
                  const SizedBox(width: 6),
                  Expanded(child: Text(_error!, style: _inter(11, c: _redAccent))),
                ],
              ),
            ),
          ),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.06)),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
            child: Row(
              children: [
                AnimatedSwitcher(
                  duration: _fast,
                  child: _step == 0
                      ? _Btn(key: const ValueKey('cancel'), label: 'Cancel', color: const Color(0x88F8FAFC), onTap: () => Navigator.of(context).pop())
                      : _Btn(key: const ValueKey('back'), label: 'Back', icon: CupertinoIcons.back, color: const Color(0xCCF8FAFC), onTap: () => _go(-1)),
                ),
                const Spacer(),
                Text('${_step + 1} / 3', style: _mono(10, c: const Color(0x88F8FAFC))),
                const SizedBox(width: 12),
                _step < 2
                    ? _Btn(label: 'Continue', icon: CupertinoIcons.arrow_right, filled: true, onTap: () => _go(1))
                    : _Btn(label: _editing ? 'Save changes' : 'Add product', icon: CupertinoIcons.checkmark_alt, filled: true, onTap: _submit),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _stepBasics() {
    final existing = <String>{..._baseCategories, ..._all.map((p) => p.category).where((c) => c.trim().isNotEmpty)}.toList();
    if (_category.text.trim().isNotEmpty && !existing.any((c) => c.toLowerCase() == _category.text.trim().toLowerCase())) {
      existing.add(_category.text.trim());
    }
    final received = _editing
        ? const <AppReceivedLine>[]
        : StockPlanner.receivedLines(
            ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[],
            ref.watch(inventoryProvider).asData?.value ?? const <AppProduct>[],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (received.isNotEmpty) ...[
          _Label('Received supplier orders (${received.length})'),
          Text('Pick an item that already arrived to fill in its supplier, name, cost and quantity.', style: _inter(10, c: const Color(0x88F8FAFC), h: 1.4)),
          const SizedBox(height: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 236),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final l in received)
                    _SupplierTile(
                      key: ValueKey(l.key),
                      title: l.item.name,
                      subtitle: '${l.order.number}  ·  ${l.qty} received  ·  EGP ${_num(l.item.unitPrice)}  ·  ${l.supplier.name}',
                      icon: l.match == null ? CupertinoIcons.cube_box : CupertinoIcons.plus_circle,
                      color: l.match == null ? _emeraldSoft : _cyanSoft,
                      selected: _from?.key == l.key,
                      onTap: () => l.match == null ? _pickReceived(l) : _addToExisting(l),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        const _Label('Product name'),
        _Field(controller: _name, hint: 'e.g. Mobil 1 5W-30 Synthetic', icon: CupertinoIcons.cube_box, onChanged: (_) => setState(() => _error = null)),
        const SizedBox(height: 14),
        const _Label('Brand'),
        _Field(controller: _brand, hint: 'e.g. Mobil', icon: CupertinoIcons.tag, onChanged: (_) => setState(() {})),
        const SizedBox(height: 14),
        const _Label('Category'),
        _Field(
          controller: _category,
          hint: 'Pick below or type your own',
          icon: CupertinoIcons.tag,
          onChanged: (_) => setState(() {
            _error = null;
            _autoSku();
          }),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final c in existing)
              _PickChip(
                label: c,
                icon: _catIcon(c),
                selected: _category.text.trim().toLowerCase() == c.toLowerCase(),
                color: _catColor(c),
                onTap: () => setState(() {
                  _category.text = c;
                  _error = null;
                  _autoSku();
                }),
              ),
          ],
        ),
        const SizedBox(height: 14),
        const _Label('Unit of measure'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [for (final u in _units) _PickChip(label: u, selected: _unit == u, onTap: () => setState(() => _unit = u))],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const _Label('SKU'),
                      const Spacer(),
                      if (!_editing)
                        _MiniLink('Auto', () => setState(() {
                          _skuTouched = false;
                          _autoSku();
                        }), icon: CupertinoIcons.arrow_counterclockwise),
                    ],
                  ),
                  _Field(
                    controller: _sku,
                    hint: 'OIL-0001',
                    icon: CupertinoIcons.number,
                    onChanged: (_) => setState(() {
                      _skuTouched = true;
                      _error = null;
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Label('Barcode (optional)'),
                  _Field(controller: _barcode, hint: 'Scan or type', icon: CupertinoIcons.barcode),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const _Label('Description (optional)'),
        _Field(controller: _desc, hint: 'Specification, viscosity, size…', maxLines: 2),
      ],
    );
  }

  Widget _stepPricing() {
    final cost = _parseD(_cost.text);
    final sell = _parseD(_sell.text);
    final locations = <String>{..._all.map((p) => p.location).where((l) => l.trim().isNotEmpty)}.take(8).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Label('Cost price'),
                  _Field(
                    controller: _cost,
                    hint: '0',
                    prefix: 'EGP  ',
                    keyboard: const TextInputType.numberWithOptions(decimal: true),
                    formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Label('Sell price'),
                  _Field(
                    controller: _sell,
                    hint: '0',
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
        if (cost > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in _markups)
                _PickChip(
                  label: '+$m%',
                  icon: CupertinoIcons.arrow_up_right,
                  selected: sell > 0 && ((sell - cost) / cost * 100).round() == m,
                  color: _emeraldSoft,
                  onTap: () => setState(() => _sell.text = _num((cost * (1 + m / 100)).roundToDouble())),
                ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        _MarginCard(cost: cost, sell: sell, unit: _unit),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Label(_editing ? 'Current stock' : (_from != null ? 'Received quantity' : 'Opening stock')),
                  _Field(
                    controller: _stock,
                    hint: '0',
                    suffix: _unit,
                    readOnly: _editing,
                    keyboard: const TextInputType.numberWithOptions(decimal: true),
                    formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    onChanged: (_) => setState(() => _error = null),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const _Label('Reorder point'),
                  _Field(
                    controller: _reorder,
                    hint: '0',
                    suffix: _unit,
                    keyboard: const TextInputType.numberWithOptions(decimal: true),
                    formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    onChanged: (_) => setState(() => _error = null),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (_from != null) ...[
          const SizedBox(height: 5),
          Text('${_from!.qty} received on ${_from!.order.number}. Adding it here does not create another expense.', style: _inter(10, c: const Color(0x88F8FAFC))),
        ] else if (!_editing) ...[
          const SizedBox(height: 5),
          Text('Opening stock is not recorded as an expense.', style: _inter(10, c: const Color(0x88F8FAFC))),
        ],
        if (_editing) ...[
          const SizedBox(height: 5),
          Text('Change stock from the Stock tab so every movement is logged.', style: _inter(10, c: const Color(0x88F8FAFC))),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final r in _reorderPresets)
              _PickChip(label: 'Alert at $r', selected: _parseD(_reorder.text) == r.toDouble(), onTap: () => setState(() => _reorder.text = '$r')),
          ],
        ),
        const SizedBox(height: 14),
        const _Label('Target stock (shelf capacity)'),
        _Field(
          controller: _max,
          hint: 'Used for the level bar and suggested orders',
          suffix: _unit,
          keyboard: const TextInputType.numberWithOptions(decimal: true),
          formatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: 14),
        const _Label('Shelf / bin location'),
        _Field(controller: _location, hint: 'e.g. Rack A-4', icon: CupertinoIcons.location_solid),
        if (locations.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final l in locations) _PickChip(label: l, icon: CupertinoIcons.location_solid, selected: _location.text.trim() == l, onTap: () => setState(() => _location.text = l)),
            ],
          ),
        ],
      ],
    );
  }

  int _score(AppSupplier s) {
    final cat = _category.text.trim().toLowerCase();
    final name = _name.text.trim().toLowerCase();
    final brand = _brand.text.trim().toLowerCase();
    var sc = 0;
    if (cat.isNotEmpty && (s.category.toLowerCase() == cat || s.category.toLowerCase().contains(cat) || cat.contains(s.category.toLowerCase()) && s.category.isNotEmpty)) sc += 2;
    for (final p in s.products) {
      final pl = p.toLowerCase();
      if ((cat.isNotEmpty && (pl.contains(cat) || cat.contains(pl))) || (name.isNotEmpty && name.contains(pl)) || (brand.isNotEmpty && pl.contains(brand))) {
        sc += 1;
        break;
      }
    }
    return sc;
  }

  Widget _stepSourcing() {
    final suppliers = (ref.watch(suppliersProvider).asData?.value ?? const <AppSupplier>[]).where((s) => s.active || s.id == _supplierId).toList();
    final q = _supSearch.text.trim().toLowerCase();
    final list = suppliers.where((s) => q.isEmpty || s.name.toLowerCase().contains(q) || s.category.toLowerCase().contains(q)).toList()
      ..sort((a, b) {
        final c = _score(b).compareTo(_score(a));
        return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    final vehicles = ref.watch(vehiclesProvider).asData?.value ?? const <AppVehicle>[];
    final ideas = <String>{
      for (final v in vehicles)
        if (v.name.trim().isNotEmpty) v.name.trim(),
    }.where((v) => !_compat.any((c) => c.toLowerCase() == v.toLowerCase())).take(8).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Label('Supplier'),
        if (suppliers.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _cyanSoft.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('No suppliers yet. Add your vendors first so you can reorder stock from here.', style: _inter(11, h: 1.4)),
                const SizedBox(height: 8),
                _Btn(
                  label: 'Open suppliers',
                  icon: CupertinoIcons.car_detailed,
                  onTap: () {
                    Navigator.of(context).pop();
                    context.go('/app/suppliers');
                  },
                ),
              ],
            ),
          )
        else ...[
          if (suppliers.length > 5) ...[
            _Field(controller: _supSearch, hint: 'Search suppliers', icon: CupertinoIcons.search, onChanged: (_) => setState(() {})),
            const SizedBox(height: 8),
          ],
          _SupplierTile(
            title: 'No supplier',
            subtitle: 'Link one later',
            icon: CupertinoIcons.xmark,
            color: const Color(0x88F8FAFC),
            selected: _supplierId.isEmpty,
            onTap: () => setState(() => _supplierId = ''),
          ),
          for (final s in list)
            _SupplierTile(
              key: ValueKey(s.id),
              title: s.name,
              subtitle: '${s.category.isEmpty ? 'Uncategorized' : s.category}  ·  ${s.leadTimeDays}d lead  ·  ${s.paymentTerms == 0 ? 'COD' : 'Net ${s.paymentTerms}'}',
              icon: CupertinoIcons.car_detailed,
              color: _catColor(s.category),
              selected: _supplierId == s.id,
              suggested: _score(s) >= 2,
              onTap: () => setState(() => _supplierId = s.id),
            ),
        ],
        const SizedBox(height: 14),
        const _Label('Fits vehicles'),
        AnimatedSize(
          duration: _med,
          curve: _ease,
          alignment: Alignment.topCenter,
          child: _compat.isEmpty
              ? const SizedBox(width: double.infinity)
              : Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final c in _compat) _Tag(c, onRemove: () => setState(() => _compat.remove(c)))],
            ),
          ),
        ),
        Row(
          children: [
            Expanded(child: _Field(controller: _compatInput, hint: 'Add a vehicle and press enter', icon: CupertinoIcons.car_detailed, onSubmitted: (_) => _addCompat())),
            const SizedBox(width: 8),
            _Btn(label: 'Add', onTap: () => _addCompat()),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            if (!_compat.any((c) => c.toLowerCase() == 'universal fit')) _PickChip(label: 'Universal fit', icon: CupertinoIcons.add, selected: false, onTap: () => _addCompat('Universal fit')),
            for (final v in ideas) _PickChip(label: v, icon: CupertinoIcons.add, selected: false, onTap: () => _addCompat(v)),
          ],
        ),
        const SizedBox(height: 14),
        const _Label('Notes (optional)'),
        _Field(controller: _notes, hint: 'Alternatives, storage tips, warranty…', maxLines: 3),
        const SizedBox(height: 14),
        _SwitchRow(
          icon: CupertinoIcons.cube_box,
          title: 'Active product',
          subtitle: 'Inactive products leave stock alerts',
          color: _emeraldSoft,
          value: _active,
          onChanged: (v) => setState(() => _active = v),
        ),
      ],
    );
  }
}

class _SupplierTile extends StatelessWidget {
  const _SupplierTile({super.key, required this.title, required this.subtitle, required this.icon, required this.color, required this.selected, required this.onTap, this.suggested = false});
  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
  final bool selected;
  final bool suggested;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: AnimatedContainer(
        duration: _med,
        curve: _ease,
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.03),
          borderRadius: BorderRadius.circular(12),
        ),
        child: _Tap(
          radius: 12,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(9)),
                  child: Icon(icon, size: 13, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11.5, c: Colors.white, w: FontWeight.w500))),
                          if (suggested) ...[const SizedBox(width: 6), const _Badge(label: 'Suggested', color: _emeraldSoft, icon: CupertinoIcons.checkmark_alt)],
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10, c: const Color(0x88F8FAFC))),
                    ],
                  ),
                ),
                AnimatedScale(
                  scale: selected ? 1 : 0.4,
                  duration: _med,
                  curve: Curves.easeOutBack,
                  child: AnimatedOpacity(
                    opacity: selected ? 1 : 0,
                    duration: _fast,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                      child: const Icon(CupertinoIcons.checkmark, size: 10, color: _ink),
                    ),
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

class _MarginCard extends StatelessWidget {
  const _MarginCard({required this.cost, required this.sell, required this.unit});
  final double cost;
  final double sell;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final profit = sell - cost;
    final margin = sell > 0 ? profit / sell * 100 : 0.0;
    final below = sell > 0 && cost > 0 && sell < cost;
    final color = sell <= 0 ? const Color(0x88F8FAFC) : (below ? _redAccent : (margin < 15 ? _amberSoft : _emeraldSoft));
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('MARGIN', style: _inter(9, c: const Color(0x88F8FAFC), ls: 1)),
              const Spacer(),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(end: sell > 0 ? margin : 0),
                duration: const Duration(milliseconds: 400),
                curve: _ease,
                builder: (_, v, __) => Text('${v.toStringAsFixed(1)}%', style: _mono(14, c: color, w: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 4,
              child: Stack(
                children: [
                  Container(color: Colors.white.withValues(alpha: 0.08)),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(end: (margin / 60).clamp(0.0, 1.0)),
                    duration: const Duration(milliseconds: 500),
                    curve: _ease,
                    builder: (_, t, __) => FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: t,
                      child: Container(color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            sell <= 0
                ? 'Enter a sell price to see your profit.'
                : (below ? 'Selling below cost: you lose ${Fmt.egp(-profit)} per $unit.' : 'You earn ${Fmt.egp(profit)} per $unit.'),
            style: _inter(10.5, c: below ? _redAccent : const Color(0xCCF8FAFC)),
          ),
        ],
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.name, required this.category, required this.brand, required this.sku, required this.sell, required this.unit, required this.color});
  final String name;
  final String category;
  final String brand;
  final String sku;
  final double sell;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final sub = [if (brand.isNotEmpty) brand, if (category.isNotEmpty) category, if (sku.isNotEmpty) sku].join('  ·  ');
    return AnimatedContainer(
      duration: _med,
      curve: _ease,
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          AnimatedContainer(
            duration: _med,
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(10)),
            child: Center(child: Icon(category.isEmpty ? CupertinoIcons.cube_box : _catIcon(category), size: 15, color: color)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name.isEmpty ? 'New product' : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(12, c: name.isEmpty ? const Color(0x70F8FAFC) : Colors.white, w: FontWeight.w500)),
                Text(sub.isEmpty ? 'Live preview' : sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(10, c: const Color(0x88F8FAFC))),
              ],
            ),
          ),
          if (sell > 0) Text('${Fmt.egp(sell)} / $unit', style: _mono(10.5, c: const Color(0xCCF8FAFC))),
        ],
      ),
    );
  }
}

// ───────────────────────── Shared UI pieces ─────────────────────────
class _DrawerShell extends StatelessWidget {
  const _DrawerShell({required this.child, this.maxWidth = 540});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final w = math.min(maxWidth, mq.size.width - 20);
    return AnimatedPadding(
      duration: _fast,
      curve: _ease,
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: SizedBox(
            width: w,
            height: double.infinity,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(22),
              child: Material(
                color: _surface.withValues(alpha: 0.95),
                clipBehavior: Clip.antiAlias,
                child: child,
              ),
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
      padding: EdgeInsets.fromLTRB(16, 20, 16, 20 + insets.bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Material(
              color: _surface.withValues(alpha: 0.95),
              clipBehavior: Clip.antiAlias,
              child: SingleChildScrollView(child: child),
            ),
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
      child: const SizedBox(width: 30, height: 30, child: Icon(CupertinoIcons.xmark, size: 14, color: Color(0x99F8FAFC))),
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
  const _FadeSlide({required this.child, this.delay = Duration.zero, this.dy = 12});
  final Widget child;
  final Duration delay;
  final double dy;

  @override
  Widget build(BuildContext context) {
    final total = 440 + delay.inMilliseconds;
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
    this.itemWidth = 104,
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
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(11),
        ),
        child: SizedBox(
          width: itemWidth * items.length,
          height: 30,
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
                    color: _redAccent.withValues(alpha: 0.24),
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
              ),
              Row(
                children: [
                  for (final it in items)
                    SizedBox(
                      width: itemWidth,
                      height: 30,
                      child: _Tap(
                        radius: 9,
                        onTap: () => onChanged(it),
                        child: Center(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AnimatedDefaultTextStyle(
                                duration: _fast,
                                style: _inter(10.5, c: it == value ? Colors.white : const Color(0x88F8FAFC), w: it == value ? FontWeight.w600 : FontWeight.w400),
                                child: Text(labels[it] ?? it),
                              ),
                              if (counts != null && counts!.containsKey(it)) ...[
                                const SizedBox(width: 5),
                                AnimatedDefaultTextStyle(
                                  duration: _fast,
                                  style: _mono(9, c: it == value ? _roseSoft : const Color(0x70F8FAFC)),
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
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 9.5, color: color),
          const SizedBox(width: 4),
          Text(label, style: _inter(9.5, c: color, w: FontWeight.w500)),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.label, {this.onRemove, this.onTap, this.mono = false, this.icon});
  final String label;
  final VoidCallback? onRemove;
  final VoidCallback? onTap;
  final bool mono;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final inner = Container(
      padding: EdgeInsets.fromLTRB(8, 3.5, onRemove == null ? 8 : 4, 3.5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 9.5, color: const Color(0x88F8FAFC)), const SizedBox(width: 4)],
          Text(label, style: mono ? _mono(9.5, c: const Color(0xCCF8FAFC)) : _inter(10, c: const Color(0xCCF8FAFC))),
          if (onRemove != null) ...[
            const SizedBox(width: 2),
            _Tap(
              radius: 5,
              onTap: onRemove,
              child: const SizedBox(width: 18, height: 18, child: Icon(CupertinoIcons.xmark, size: 9.5, color: Color(0x88F8FAFC))),
            ),
          ],
        ],
      ),
    );
    if (onTap == null) return inner;
    return _Tap(radius: 7, onTap: onTap, child: inner);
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
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 12, color: const Color(0x88F8FAFC)),
              const SizedBox(width: 6),
              Expanded(child: Text(title.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(9, c: const Color(0x88F8FAFC), ls: 1.1, w: FontWeight.w500))),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, bottom: 6),
          child: Text(title.toUpperCase(), style: _inter(9, c: const Color(0x88F8FAFC), ls: 1.1, w: FontWeight.w500)),
        ),
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.03),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Column(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i != children.length - 1)
                  Container(height: 1, margin: const EdgeInsets.only(left: 40), color: Colors.white.withValues(alpha: 0.04)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, required this.value, this.mono = false, this.onCopy, this.valueColor});
  final IconData icon;
  final String label;
  final String value;
  final bool mono;
  final VoidCallback? onCopy;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final style = mono ? _mono(11, c: valueColor) : _inter(11, c: valueColor ?? Colors.white, w: FontWeight.w500);
    return _Tap(
      radius: 14,
      onTap: onCopy,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 12.5, color: const Color(0x88F8FAFC)),
            const SizedBox(width: 11),
            Text(label, style: _inter(11, c: const Color(0x88F8FAFC))),
            const SizedBox(width: 10),
            Expanded(child: Text(value, textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis, style: style)),
            if (onCopy != null) ...[const SizedBox(width: 6), const Icon(CupertinoIcons.doc_on_doc, size: 11, color: Color(0x70F8FAFC))],
          ],
        ),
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(8.5, c: const Color(0x88F8FAFC), ls: 0.9)),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: AnimatedSwitcher(
              duration: _fast,
              child: Text(value, key: ValueKey(value), style: _mono(13, c: color, w: FontWeight.w600)),
            ),
          ),
        ],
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
        color: value ? color.withValues(alpha: 0.1) : Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(12),
      ),
      child: _Tap(
        radius: 12,
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          child: Row(
            children: [
              Icon(icon, size: 13.5, color: value ? color : const Color(0x88F8FAFC)),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _inter(11, c: Colors.white, w: FontWeight.w500)),
                    Text(subtitle, style: _inter(9.5, c: const Color(0x88F8FAFC))),
                  ],
                ),
              ),
              AnimatedContainer(
                duration: _med,
                curve: _ease,
                width: 40,
                height: 23,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: value ? color : Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(16)),
                child: AnimatedAlign(
                  duration: _med,
                  curve: Curves.easeOutBack,
                  alignment: value ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    width: 19,
                    height: 19,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 3)],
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
          Text('Delete permanently?', style: _inter(10.5, c: _redAccent)),
          const SizedBox(width: 4),
          _MiniLink('Keep', () => setState(() => _ask = false)),
          _MiniLink('Delete', () => widget.onConfirm(), color: _redAccent),
        ],
      )
          : _MiniLink('Delete product', () => setState(() => _ask = true), key: const ValueKey('del'), icon: CupertinoIcons.trash),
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
    final c = color ?? const Color(0x88F8FAFC);
    return _Tap(
      radius: 7,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[Icon(icon, size: 11.5, color: c), const SizedBox(width: 4)],
            Text(label, style: _inter(10.5, c: c, w: FontWeight.w500)),
          ],
        ),
      ),
    );
  }
}

class _IconAction extends StatelessWidget {
  const _IconAction({required this.icon, required this.tooltip, required this.color, required this.onTap, this.size = 28});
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
        color: color.withValues(alpha: 0.12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: color.withValues(alpha: 0.22),
          splashColor: color.withValues(alpha: 0.22),
          onTap: onTap,
          child: SizedBox(width: size, height: size, child: Icon(icon, size: size * 0.48, color: color)),
        ),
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
    final c = widget.color ?? _redAccent;
    final fg = widget.filled ? Colors.white : c;
    final enabled = widget.onTap != null && !_busy;
    return AnimatedOpacity(
      duration: _fast,
      opacity: widget.onTap == null ? 0.4 : 1,
      child: Material(
        color: widget.filled ? c.withValues(alpha: 0.88) : c.withValues(alpha: 0.1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.white.withValues(alpha: widget.filled ? 0.12 : 0.05),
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
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8.5),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: _fast,
                  child: _busy
                      ? SizedBox(key: const ValueKey('b'), width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.8, color: fg))
                      : (widget.icon != null ? Icon(widget.icon, key: const ValueKey('i'), size: 12.5, color: fg) : const SizedBox.shrink(key: ValueKey('n'))),
                ),
                if (widget.icon != null || _busy) const SizedBox(width: 5),
                Flexible(child: Text(widget.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11, c: fg, w: FontWeight.w600))),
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
    padding: const EdgeInsets.only(bottom: 5),
    child: Text(text.toUpperCase(), style: _inter(8.5, c: const Color(0x88F8FAFC), ls: 0.95, w: FontWeight.w500)),
  );
}

OutlineInputBorder _ob(Color c) => OutlineInputBorder(borderRadius: BorderRadius.circular(11), borderSide: BorderSide(color: c));

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.hint,
    this.icon,
    this.prefix,
    this.suffix,
    this.maxLines = 1,
    this.keyboard,
    this.formatters,
    this.onChanged,
    this.onSubmitted,
    this.readOnly = false,
  });
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final String? prefix;
  final String? suffix;
  final int maxLines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      readOnly: readOnly,
      keyboardType: keyboard,
      inputFormatters: formatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      cursorColor: _redAccent,
      style: _inter(11.5, c: readOnly ? const Color(0x88F8FAFC) : Colors.white),
      decoration: InputDecoration(
        isDense: true,
        hintText: tr(hint),
        hintStyle: _inter(11, c: const Color(0x66F8FAFC)),
        prefixIcon: icon == null ? null : Icon(icon, size: 13.5, color: const Color(0x88F8FAFC)),
        prefixIconConstraints: const BoxConstraints(minWidth: 36),
        prefixText: tr(prefix),
        prefixStyle: _mono(10.5, c: const Color(0x88F8FAFC)),
        suffixText: tr(suffix),
        suffixStyle: _inter(10.5, c: const Color(0x88F8FAFC)),
        filled: true,
        fillColor: Colors.white.withValues(alpha: readOnly ? 0.02 : 0.04),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10.5),
        border: _ob(Colors.white.withValues(alpha: 0.06)),
        enabledBorder: _ob(Colors.white.withValues(alpha: 0.06)),
        focusedBorder: _ob(_redAccent.withValues(alpha: 0.6)),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.controller, required this.onChanged, this.step = 1, this.min = 0, this.decimal = true, this.compact = false});
  final TextEditingController controller;
  final VoidCallback onChanged;
  final double step;
  final double min;
  final bool decimal;
  final bool compact;

  void _bump(double d) {
    final v = math.max(min, _parseD(controller.text) + d);
    controller.text = _num(v);
    controller.selection = TextSelection.collapsed(offset: controller.text.length);
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final size = compact ? 30.0 : 38.0;
    return Container(
      padding: EdgeInsets.all(compact ? 2.5 : 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(compact ? 11 : 14),
      ),
      child: Row(
        children: [
          _RoundBtn(icon: CupertinoIcons.minus, size: size, onTap: () => _bump(-step)),
          Expanded(
            child: TextField(
              controller: controller,
              textAlign: TextAlign.center,
              cursorColor: _redAccent,
              keyboardType: TextInputType.numberWithOptions(decimal: decimal),
              inputFormatters: [FilteringTextInputFormatter.allow(decimal ? RegExp(r'[0-9.,]') : RegExp(r'[0-9]'))],
              onChanged: (_) => onChanged(),
              style: _outfit(compact ? 13.5 : 22),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: '0',
                hintStyle: _outfit(compact ? 13.5 : 22, c: const Color(0x66F8FAFC)),
                contentPadding: EdgeInsets.symmetric(vertical: compact ? 6 : 8),
              ),
            ),
          ),
          _RoundBtn(icon: CupertinoIcons.plus, size: size, onTap: () => _bump(step)),
        ],
      ),
    );
  }
}

class _RoundBtn extends StatelessWidget {
  const _RoundBtn({required this.icon, required this.onTap, required this.size});
  final IconData icon;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.08),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        hoverColor: Colors.white.withValues(alpha: 0.12),
        onTap: onTap,
        child: SizedBox(width: size, height: size, child: Icon(icon, size: size * 0.38, color: Colors.white)),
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
    final c = color ?? _redAccent;
    return AnimatedContainer(
      duration: _fast,
      curve: _ease,
      decoration: BoxDecoration(
        color: selected ? c.withValues(alpha: 0.18) : Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(16),
      ),
      child: _Tap(
        radius: 16,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 10.5, color: selected ? c : const Color(0x88F8FAFC)), const SizedBox(width: 5)],
              Text(label, style: _inter(10.5, c: selected ? Colors.white : const Color(0xCCF8FAFC), w: selected ? FontWeight.w500 : FontWeight.w400)),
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
            color: Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(11),
          ),
          child: _Tap(
            radius: 11,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(icon, size: 13.5, color: const Color(0x88F8FAFC)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: _inter(11.5, c: Colors.white))),
                ],
              ),
            ),
          ),
        ),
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
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: SizedBox(
                  height: 2.5,
                  child: Stack(
                    children: [
                      Container(color: Colors.white.withValues(alpha: 0.08)),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(end: i < step ? 1 : 0),
                        duration: const Duration(milliseconds: 500),
                        curve: _ease,
                        builder: (_, t, __) => Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(widthFactor: t, child: Container(height: 2.5, color: _redAccent)),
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
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: reached ? _redAccent.withValues(alpha: cur ? 0.28 : 0.16) : Colors.white.withValues(alpha: 0.04),
            boxShadow: [BoxShadow(color: _redAccent.withValues(alpha: cur ? 0.35 : 0), blurRadius: 10)],
          ),
          child: AnimatedSwitcher(
            duration: _fast,
            transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
            child: done
                ? const Icon(CupertinoIcons.checkmark, key: ValueKey('c'), size: 11, color: _roseSoft)
                : Text('${i + 1}', key: ValueKey('n$i'), style: _mono(9.5, c: reached ? Colors.white : const Color(0x70F8FAFC), w: FontWeight.w600)),
          ),
        ),
        const SizedBox(width: 6),
        AnimatedDefaultTextStyle(
          duration: _fast,
          style: _inter(10.5, c: cur ? Colors.white : (reached ? const Color(0xCCF8FAFC) : const Color(0x70F8FAFC)), w: cur ? FontWeight.w600 : FontWeight.w400),
          child: Text(labels[i]),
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
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.025),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Icon(icon, size: 20, color: const Color(0x88F8FAFC)),
          const SizedBox(height: 8),
          Text(title, style: _outfit(12.5)),
          const SizedBox(height: 3),
          Text(text, textAlign: TextAlign.center, style: _inter(10.5, c: const Color(0x88F8FAFC), h: 1.35)),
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
      padding: const EdgeInsets.symmetric(vertical: 38, horizontal: 18),
      decoration: BoxDecoration(
        color: const Color(0x99130B10),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(CupertinoIcons.cube_box, size: 26, color: Color(0x88F8FAFC)),
          const SizedBox(height: 10),
          Text(hasAny ? 'No products match those filters' : 'No products yet', style: _outfit(14)),
          const SizedBox(height: 4),
          Text(
            hasAny ? 'Try another category, status or clear the search.' : 'Add the parts, fluids and supplies your workshop uses to track stock and reorder from suppliers.',
            textAlign: TextAlign.center,
            style: _inter(10.5, c: const Color(0x88F8FAFC)),
          ),
          if (!hasAny) ...[
            const SizedBox(height: 12),
            _Btn(label: 'Add product', icon: CupertinoIcons.add, filled: true, onTap: () => showAddProduct(context)),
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
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _redAccent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text('Could not load inventory.\n$message', style: _inter(11, c: _roseSoft)),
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
        final o = 0.03 + 0.04 * _c.value;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < 8; i++)
              Container(
                width: 260,
                height: 175,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: o), borderRadius: BorderRadius.circular(14)),
              ),
          ],
        );
      },
    );
  }
}
