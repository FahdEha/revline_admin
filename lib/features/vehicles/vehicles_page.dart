// lib/features/vehicles/vehicles_page.dart

import 'dart:ui';
import 'package:flutter/cupertino.dart' hide Text;
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils.dart';
import '../../data/models/model1.dart';
import '../../providers/provider1.dart';
import '../../providers/access_guard.dart';
import '../../data/models/finance_models.dart' show Perms;
import '../../shared/animations/scroll_reveal.dart';
import '../../shared/widgets/glow_badge.dart';
import '../../shared/widgets/kit.dart';
import '../../shared/widgets/premium_button.dart';
import '../../shared/widgets/premium_card.dart';
import '../../shared/widgets/toast.dart';
import '../shell/app_shell.dart';
import 'vehicle_media_resolver.dart';
import '../../core/i18n/i18n.dart';

/* ========================================================================== */
/* Asset Constants                                                            */
/* ========================================================================== */

const _kAdminBgAsset = 'assets/images/admin_bg.png';
const _kCarModelAsset = 'assets/images/car_model.png';
const _kCarLogoAsset = 'assets/images/car_logo.jpg';

/* ========================================================================== */
/* Dynamic Vehicle Artwork & Brand Logo Widgets                               */
/* ========================================================================== */

class _DynamicBrandLogo extends StatefulWidget {
  const _DynamicBrandLogo({
    required this.brand,
    required this.model,
    required this.year,
    required this.size,
  });

  final String brand;
  final String model;
  final int year;
  final double size;

  @override
  State<_DynamicBrandLogo> createState() => _DynamicBrandLogoState();
}

class _DynamicBrandLogoState extends State<_DynamicBrandLogo> {
  ResolvedVehicleMedia? _resolved;

  @override
  void initState() {
    super.initState();
    _syncResolution();
  }

  @override
  void didUpdateWidget(covariant _DynamicBrandLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.brand != widget.brand ||
        oldWidget.model != widget.model ||
        oldWidget.year != widget.year ||
        oldWidget.size != widget.size) {
      _syncResolution();
    }
  }

  void _syncResolution() {
    final cached = VehicleMediaResolver.instance.peekCached(
      brand: widget.brand,
      model: widget.model,
      year: widget.year,
      size: VehicleImageSize.medium,
    );
    final immediateUrl =
    VehicleMediaResolver.instance.resolveBrandLogoSvgUrl(widget.brand);
    _resolved = cached ??
        ResolvedVehicleMedia(
          normalizedBrand:
          VehicleMediaResolver.instance.normalizeBrand(widget.brand),
          normalizedModel: VehicleMediaResolver.instance.normalizeModelSlug(
            widget.model,
            normalizedBrand:
            VehicleMediaResolver.instance.normalizeBrand(widget.brand),
          ),
          logoSvgUrl: immediateUrl,
        );

    VehicleMediaResolver.instance
        .resolve(
      brand: widget.brand,
      model: widget.model,
      year: widget.year,
      size: VehicleImageSize.medium,
    )
        .then((res) {
      if (mounted && res != _resolved) {
        setState(() => _resolved = res);
      }
    });
  }

  Widget _fallbackAsset() {
    return Image.asset(
      _kCarLogoAsset,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.cover,
      alignment: Alignment.center,
      errorBuilder: (_, _, _) => SizedBox(width: widget.size, height: widget.size),
    );
  }

  @override
  Widget build(BuildContext context) {
    final logoUrl = _resolved?.logoSvgUrl;
    final innerSize = widget.size * 0.56;

    return ClipOval(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: (logoUrl != null && logoUrl.isNotEmpty)
            ? Container(
          color: Colors.white.withValues(alpha: 0.08),
          alignment: Alignment.center,
          child: SvgPicture.network(
            logoUrl,
            width: innerSize,
            height: innerSize,
            fit: BoxFit.contain,
            colorFilter: const ColorFilter.mode(
              Colors.white,
              BlendMode.srcIn,
            ),
            placeholderBuilder: (_) => _fallbackAsset(),
            errorBuilder: (_, _, _) {
              VehicleMediaResolver.instance.markLogoUrlFailed(logoUrl);
              return _fallbackAsset();
            },
          ),
        )
            : _fallbackAsset(),
      ),
    );
  }
}

// class _DynamicVehicleArtwork extends StatefulWidget {
//   const _DynamicVehicleArtwork({
//     required this.brand,
//     required this.model,
//     required this.year,
//     required this.width,
//     required this.height,
//     required this.sizeTier,
//     this.alignment = Alignment.centerRight,
//   });
//
//   final String brand;
//   final String model;
//   final int year;
//   final double width;
//   final double height;
//   final VehicleImageSize sizeTier;
//   final AlignmentGeometry alignment;
//
//   @override
//   State<_DynamicVehicleArtwork> createState() => _DynamicVehicleArtworkState();
// }
//
// class _DynamicVehicleArtworkState extends State<_DynamicVehicleArtwork> {
//   /// null  => still resolving (show a neutral placeholder, NOT the stock car)
//   /// set   => resolution finished (image url or definitive "no image")
//   ResolvedVehicleMedia? _resolved;
//   int _requestId = 0;
//   int _errorRetries = 0;
//
//   @override
//   void initState() {
//     super.initState();
//     _syncResolution();
//   }
//
//   @override
//   void didUpdateWidget(covariant _DynamicVehicleArtwork oldWidget) {
//     super.didUpdateWidget(oldWidget);
//     if (oldWidget.brand != widget.brand ||
//         oldWidget.model != widget.model ||
//         oldWidget.year != widget.year ||
//         oldWidget.sizeTier != widget.sizeTier) {
//       _syncResolution();
//     }
//   }
//
//   void _syncResolution({bool resetRetries = true}) {
//     if (resetRetries) _errorRetries = 0;
//
//     // Always start from the cache of THIS vehicle (or nothing). Keeping the
//     // previous vehicle's media here would show the wrong car while loading.
//     _resolved = VehicleMediaResolver.instance.peekCached(
//       brand: widget.brand,
//       model: widget.model,
//       year: widget.year,
//       size: widget.sizeTier,
//     );
//
//     final requestId = ++_requestId;
//     VehicleMediaResolver.instance
//         .resolve(
//       brand: widget.brand,
//       model: widget.model,
//       year: widget.year,
//       size: widget.sizeTier,
//     )
//         .then((res) {
//       if (!mounted || requestId != _requestId) return;
//       if (res != _resolved) setState(() => _resolved = res);
//     }).catchError((Object _) {
//       if (!mounted || requestId != _requestId) return;
//       setState(() {
//         _resolved = const ResolvedVehicleMedia(
//           normalizedBrand: '',
//           normalizedModel: '',
//         );
//       });
//     });
//   }
//
//   /// Returns true when a retry was scheduled (keep showing the placeholder),
//   /// false when retries are exhausted (show the stock car as last resort).
//   bool _retryAfterImageError(String failedUrl) {
//     VehicleMediaResolver.instance.markImageUrlFailed(failedUrl);
//     // One automatic retry: the resolver skips the failed URL and tries the
//     // next source (catalog -> Wikipedia) instead of dropping to the stock car.
//     if (_errorRetries >= 1) return false;
//     _errorRetries++;
//     WidgetsBinding.instance.addPostFrameCallback((_) {
//       if (!mounted) return;
//       setState(() => _syncResolution(resetRetries: false));
//     });
//     return true;
//   }
//
//   Widget _fallbackVehicleAsset() {
//     return Image.asset(
//       _kCarModelAsset,
//       width: widget.width,
//       height: widget.height,
//       fit: BoxFit.contain,
//       alignment: widget.alignment,
//       errorBuilder: (_, _, _) =>
//           SizedBox(width: widget.width, height: widget.height),
//     );
//   }
//
//   Widget _loadingPlaceholder() {
//     return SizedBox(
//       width: widget.width,
//       height: widget.height,
//       child: const Center(
//         child: SizedBox(
//           width: 18,
//           height: 18,
//           child: CircularProgressIndicator(
//             strokeWidth: 1.6,
//             color: Color(0x66FFFFFF),
//           ),
//         ),
//       ),
//     );
//   }
//
//   @override
//   Widget build(BuildContext context) {
//     final resolved = _resolved;
//     final imageUrl = resolved?.imageUrl;
//
//     Widget child;
//     if (resolved == null) {
//       child = _loadingPlaceholder();
//     } else if (imageUrl != null && imageUrl.isNotEmpty) {
//       child = Image.network(
//         imageUrl,
//         key: ValueKey<String>(imageUrl),
//         width: widget.width,
//         height: widget.height,
//         fit: BoxFit.contain,
//         alignment: widget.alignment,
//         loadingBuilder: (context, img, progress) {
//           if (progress == null) return img;
//           return _loadingPlaceholder();
//         },
//         errorBuilder: (_, _, _) => _retryAfterImageError(imageUrl)
//             ? _loadingPlaceholder()
//             : _fallbackVehicleAsset(),
//       );
//     } else {
//       child = _fallbackVehicleAsset();
//     }
//
//     return SizedBox(
//       width: widget.width,
//       height: widget.height,
//       child: child,
//     );
//   }
// }

/* ========================================================================== */
/* Helpers                                                                    */
/* ========================================================================== */

const _statuses = ['Ready', 'In Service', 'Awaiting Parts', 'On Road'];

const _brandSuggestions = [
  'Audi',
  'BMW',
  'Mercedes',
  'Toyota',
  'Hyundai',
  'Kia',
  'Nissan',
  'Chevrolet',
  'Skoda',
  'Peugeot',
];

StatusTone _statusTone(String s) => switch (s.toLowerCase()) {
  'in service' => StatusTone.accent,
  'awaiting parts' => StatusTone.warning,
  'on road' => StatusTone.neutral,
  _ => StatusTone.info,
};

IconData _statusIcon(String s) => switch (s.toLowerCase()) {
  'in service' => CupertinoIcons.wrench_fill,
  'awaiting parts' => CupertinoIcons.cube_box_fill,
  'on road' => CupertinoIcons.location_fill,
  _ => CupertinoIcons.checkmark_alt,
};

int _statusRank(String s) => switch (s.toLowerCase()) {
  'in service' => 0,
  'awaiting parts' => 1,
  'on road' => 2,
  'ready' => 3,
  _ => 4,
};

String _statusLabel(String s) => s.trim().isEmpty ? 'Ready' : s;

int _countStatus(List<AppVehicle> list, String s) =>
    list.where((v) => v.status.toLowerCase() == s.toLowerCase()).length;

double _serviceProgress(AppVehicle v) =>
    v.nextServiceKm <= 0 ? 0.0 : (v.mileage / v.nextServiceKm).clamp(0.0, 1.0);

bool _serviceDue(AppVehicle v) =>
    v.nextServiceKm > 0 && v.mileage >= v.nextServiceKm * 0.9;

Color _progressColor(double p) {
  if (p >= 1.0) return const Color(0xFFE11D48);
  if (p >= 0.9) return const Color(0xFFF59E0B);
  return const Color(0xFFE11D48);
}

AppVehicle _findVehicle(List<AppVehicle> all, AppVehicle fallback) {
  for (final x in all) {
    if (x.id == fallback.id && x.ownerId == fallback.ownerId) return x;
  }
  return fallback;
}

void _copyText(BuildContext context, String label, String value) {
  if (value.trim().isEmpty) return;
  Clipboard.setData(ClipboardData(text: value));
  Toast.show(context, title: 'Copied', message: '$label copied to clipboard.');
}

/// Aracın sahibinin kayıt kökü. S-04: şube görünümünde müşterinin bağlı (customers/{uid}) mı yoksa
/// şubeye özel mi olduğu, yüklenmemiş olabilecek customersProvider önbelleğinden değil doğrudan
/// veritabanından (branchData/{bid}/customers/{uid}/linked) belirlenir.
Future<String> _customerRootFor(ProviderContainer container, String ownerId) async {
  final root = container.read(dataRootProvider);
  final bid = container.read(activeBranchIdProvider);
  if (bid == null || bid.isEmpty) return 'customers/$ownerId';
  final linked = await isLinkedBranchCustomer(root, ownerId);
  return linked ? 'customers/$ownerId' : '$root/customers/$ownerId';
}

Future<DatabaseReference> _vehicleRef(BuildContext context, AppVehicle v) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final base = await _customerRootFor(container, v.ownerId);
  return FirebaseDatabase.instance.ref('$base/vehicles/${v.id}');
}

/// M-04: customers/{uid} altındaki araç müşterinin kendi kaydıdır; müşteri başka bir merkeze de
/// bağlıysa araç o merkezlerde de görünür. Böyle bir aracı bu panelden silmek diğer merkezlerin
/// verisini de siler — engellenir.
Future<bool> _isSharedWithOtherCenter(String mid, String ownerId) async {
  if (ownerId.isEmpty) return false;
  final c = FirebaseDatabase.instance.ref('customers/$ownerId');
  final res = await Future.wait([c.child('connectedMerchants').get(), c.child('merchants').get()]);
  for (final s in res) {
    final v = s.value;
    if (v is Map && v.keys.any((k) => k.toString() != mid)) return true;
  }
  return false;
}

Future<void> _updateVehicleStatus(
    BuildContext context, AppVehicle v, String status) async {
  if (v.status.toLowerCase() == status.toLowerCase()) return;
  try {
    AccessGuard.require(Perms.vehiclesEdit);
    await (await _vehicleRef(context, v)).update({
      'status': status,
      'updatedAt': ServerValue.timestamp,
    });
    if (context.mounted) {
      Toast.show(
          context, title: 'Status updated', message: '${v.name} is now "$status".');
    }
  } catch (e) {
    if (context.mounted) {
      Toast.show(context, title: 'Update failed', message: e.toString());
    }
  }
}

Future<bool> _deleteVehicle(BuildContext context, AppVehicle v) async {
  if (!AccessGuard.can(Perms.vehiclesDelete)) {
    Toast.show(context, title: 'Access restricted', message: 'You do not have permission to perform this action.', tone: StatusTone.danger);
    return false;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: _FadeSlide(
        dy: 14,
        child: Container(
          width: 420,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF0F141C),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.hairlineStrong),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: 0.5),
                  blurRadius: 30,
                  spreadRadius: 4),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.crimson.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                  border: Border.all(
                      color: AppColors.crimson.withValues(alpha: 0.3)),
                ),
                child: const Icon(CupertinoIcons.trash,
                    size: 18, color: AppColors.crimson),
              ),
              const SizedBox(height: 18),
              Text(
                'Delete this vehicle?',
                style: GoogleFonts.plusJakartaSans(
                  color: AppColors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${v.name} (${v.plate.isEmpty ? 'no plate' : v.plate}) will be permanently removed from ${v.ownerName.isEmpty ? 'the customer' : v.ownerName}\'s profile. This action cannot be undone.',
                style: GoogleFonts.inter(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  PremiumButton(
                    label: 'Cancel',
                    kind: ButtonKind.ghost,
                    dense: true,
                    onTap: () => Navigator.of(ctx).pop(false),
                  ),
                  const SizedBox(width: 10),
                  PremiumButton(
                    label: 'Delete vehicle',
                    dense: true,
                    icon: CupertinoIcons.trash,
                    onTap: () => Navigator.of(ctx).pop(true),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  if (confirmed != true) return false;

  try {
    final ref = await _vehicleRef(context, v);
    if (ref.path.startsWith('customers/')) {
      final mid = ProviderScope.containerOf(context, listen: false).read(currentMerchantIdProvider);
      if (await _isSharedWithOtherCenter(mid, v.ownerId)) {
        if (context.mounted) {
          Toast.show(context,
              title: 'Vehicle not deleted',
              message: 'This vehicle belongs to a customer who is also registered with another center, so it cannot be deleted here.',
              tone: StatusTone.danger);
        }
        return false;
      }
    }
    await ref.remove();
    if (context.mounted) {
      Toast.show(context,
          title: 'Vehicle deleted', message: '${v.name} was removed.');
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      Toast.show(context, title: 'Delete failed', message: e.toString());
    }
    return false;
  }
}

/* ========================================================================== */
/* Page                                                                       */
/* ========================================================================== */

class VehiclesPage extends ConsumerStatefulWidget {
  const VehiclesPage({super.key});

  @override
  ConsumerState<VehiclesPage> createState() => _VehiclesPageState();
}

class _VehiclesPageState extends ConsumerState<VehiclesPage> {
  String _status = 'All';
  String _query = '';
  bool _grid = true;

  @override
  Widget build(BuildContext context) {
    final vehiclesAsync = ref.watch(vehiclesProvider);
    final vehicles = vehiclesAsync.asData?.value ?? <AppVehicle>[];

    final q = _query.trim().toLowerCase();
    final filtered = vehicles.where((v) {
      final matches = q.isEmpty ||
          v.plate.toLowerCase().contains(q) ||
          v.name.toLowerCase().contains(q) ||
          v.ownerName.toLowerCase().contains(q) ||
          v.vin.toLowerCase().contains(q);
      final statusOk =
          _status == 'All' || v.status.toLowerCase() == _status.toLowerCase();
      return matches && statusOk;
    }).toList()
      ..sort((a, b) {
        final p = _statusRank(a.status).compareTo(_statusRank(b.status));
        return p != 0 ? p : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });

    final inService = _countStatus(vehicles, 'In Service');
    final awaiting = _countStatus(vehicles, 'Awaiting Parts');
    final due = vehicles.where(_serviceDue).length;

    return Stack(
      fit: StackFit.expand,
      children: [
        // 1. Background image + smooth non-dark blur & subtle crimson tint
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RtlMirror(child: Image.asset(
                    _kAdminBgAsset,
                    fit: BoxFit.cover,
                    // Physical (LTR) alignment: RtlMirror flips the painted
                    // result, so RTL shows the exact mirror of the LTR crop.
                    alignment: Alignment.centerRight,
                  )),

                ],
              ),
            ),
          ),
        ),

        // 2. Main scrollable content
        PageBody(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ReferenceHeader(
                total: vehicles.length,
                inService: inService,
                onLiveBoard: () => context.go('/app/live'),
                onAddVehicle: () => _showVehicleWizard(context),
              ),
              const SizedBox(height: 18),
              _FadeSlide(
                dy: 10,
                child: _ReferenceKpiStrip(
                  total: vehicles.length,
                  inService: inService,
                  awaiting: awaiting,
                  due: due,
                ),
              ),
              const SizedBox(height: 14),
              _FadeSlide(
                dy: 10,
                delay: const Duration(milliseconds: 60),
                child: _ReferenceFilterBar(
                  query: _query,
                  selectedStatus: _status,
                  allCount: vehicles.length,
                  statusCounts: {
                    for (final s in _statuses) s: _countStatus(vehicles, s),
                  },
                  isGrid: _grid,
                  onQueryChanged: (v) => setState(() => _query = v),
                  onStatusChanged: (s) => setState(() => _status = s),
                  onViewChanged: (g) => setState(() => _grid = g),
                ),
              ),
              const SizedBox(height: 14),
              if (vehiclesAsync.isLoading && vehicles.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 56),
                  child: Center(
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFFE11D48),
                    ),
                  ),
                )
              else if (vehiclesAsync.hasError && vehicles.isEmpty)
                _buildErrorState(vehiclesAsync.error)
              else if (filtered.isEmpty)
                  _buildEmptyState(hasData: vehicles.isNotEmpty)
                else if (_grid)
                    LayoutBuilder(
                      builder: (context, c) {
                        final columns = c.maxWidth > 1360
                            ? 3
                            : (c.maxWidth > 860 ? 2 : 1);
                        const gap = 12.0;
                        final cardWidth =
                            (c.maxWidth - gap * (columns - 1)) / columns;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            for (var i = 0; i < filtered.length; i++)
                              SizedBox(
                                width: cardWidth,
                                child: ScrollReveal(
                                  delay: Duration(milliseconds: (i % 8) * 35),
                                  child: _ReferenceVehicleCard(
                                    vehicle: filtered[i],
                                    onTap: () =>
                                        _showVehicleDrawer(context, filtered[i]),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    )
                  else
                    _SmoothGlassPanel(
                      borderRadius: 16,
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (var i = 0; i < filtered.length; i++)
                            _VehicleRow(
                              vehicle: filtered[i],
                              last: i == filtered.length - 1,
                              onTap: () =>
                                  _showVehicleDrawer(context, filtered[i]),
                            ),
                        ],
                      ),
                    ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState({required bool hasData}) {
    return _SmoothGlassPanel(
      borderRadius: 16,
      padding: const EdgeInsets.symmetric(vertical: 52, horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            const Icon(CupertinoIcons.car_detailed,
                size: 38, color: Color(0xFF9CA3AF)),
            const SizedBox(height: 12),
            Text(
              hasData ? 'No Matching Vehicles' : 'No Vehicles Yet',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              hasData
                  ? 'No vehicle matches your search or status filter.'
                  : 'Click "Add vehicle" to register the first vehicle for one of your customers.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                  color: const Color(0xFF9CA3AF), fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(Object? error) {
    return _SmoothGlassPanel(
      borderRadius: 16,
      padding: const EdgeInsets.symmetric(vertical: 44, horizontal: 20),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            const Icon(CupertinoIcons.exclamationmark_triangle,
                size: 34, color: Color(0xFFFB7185)),
            const SizedBox(height: 12),
            Text(
              'Could not load vehicles',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                  color: const Color(0xFF9CA3AF), fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Smooth Blur Surface (No Stroke, Non-Dark, GPU Friendly)                    */
/* ========================================================================== */

class _SmoothGlassPanel extends StatelessWidget {
  const _SmoothGlassPanel({
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderRadius = 16,
    this.sigma = 16,
    this.tintAlpha = 0.24,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double sigma;
  final double tintAlpha;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(borderRadius),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFF422530).withValues(alpha: tintAlpha + 0.05),
                  const Color(0xFF2F1F28).withValues(alpha: tintAlpha),
                ],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Header, KPI Strip & Filter Bar (Reference Style)                           */
/* ========================================================================== */

class _ReferenceHeader extends StatelessWidget {
  const _ReferenceHeader({
    required this.total,
    required this.inService,
    required this.onLiveBoard,
    required this.onAddVehicle,
  });

  final int total;
  final int inService;
  final VoidCallback onLiveBoard;
  final VoidCallback onAddVehicle;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final compact = c.maxWidth < 680;
        final titleBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF3A121C).withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 5,
                    height: 5,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFF3355),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    'Operations',
                    style: GoogleFonts.inter(
                      color: const Color(0xFFFF6B81),
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Vehicles',
              style: GoogleFonts.plusJakartaSans(
                color: Colors.white,
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
                height: 1.1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Manage and track all your vehicles in one place',
              style: GoogleFonts.inter(
                color: const Color(0xFFB8B2B6),
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        );

        final actions = Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _HeaderPillButton(
              label: 'Live board',
              icon: CupertinoIcons.waveform_path_ecg,
              filled: false,
              onTap: onLiveBoard,
            ),
            _HeaderPillButton(
              label: 'Add vehicle',
              icon: CupertinoIcons.add,
              filled: true,
              onTap: onAddVehicle,
            ),
          ],
        );

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              titleBlock,
              const SizedBox(height: 12),
              actions,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: titleBlock),
            const SizedBox(width: 16),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: actions,
            ),
          ],
        );
      },
    );
  }
}

class _HeaderPillButton extends StatefulWidget {
  const _HeaderPillButton({
    required this.label,
    required this.icon,
    required this.filled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool filled;
  final VoidCallback onTap;

  @override
  State<_HeaderPillButton> createState() => _HeaderPillButtonState();
}

class _HeaderPillButtonState extends State<_HeaderPillButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? 1.02 : 1.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: widget.filled
                    ? (_hovered
                    ? const Color(0xFFFF3355)
                    : const Color(0xFFE11D48))
                    : const Color(0xFF1F1217).withValues(
                    alpha: _hovered ? 0.72 : 0.52),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.icon,
                    size: 13,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    widget.label,
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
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

class _ReferenceKpiStrip extends StatelessWidget {
  const _ReferenceKpiStrip({
    required this.total,
    required this.inService,
    required this.awaiting,
    required this.due,
  });

  final int total;
  final int inService;
  final int awaiting;
  final int due;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 900 ? 4 : 2;
        const gap = 12.0;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            _ReferenceKpiCard(
              width: w,
              icon: CupertinoIcons.car_detailed,
              label: 'Total Vehicles',
              value: total,
              delta: '',
              deltaPositive: null,
            ),
            _ReferenceKpiCard(
              width: w,
              icon: CupertinoIcons.wrench_fill,
              label: 'In Service',
              value: inService,
              delta: '',
              deltaPositive: null,
            ),
            _ReferenceKpiCard(
              width: w,
              icon: CupertinoIcons.cube_box_fill,
              label: 'Awaiting Parts',
              value: awaiting,
              delta: '',
              deltaPositive: null,
            ),
            _ReferenceKpiCard(
              width: w,
              icon: CupertinoIcons.speedometer,
              label: 'Service Due Soon',
              value: due,
              delta: '',
              deltaPositive: null,
            ),
          ],
        );
      },
    );
  }
}

class _ReferenceKpiCard extends StatefulWidget {
  const _ReferenceKpiCard({
    required this.width,
    required this.icon,
    required this.label,
    required this.value,
    required this.delta,
    required this.deltaPositive,
  });

  final double width;
  final IconData icon;
  final String label;
  final int value;
  final String delta;
  final bool? deltaPositive;

  @override
  State<_ReferenceKpiCard> createState() => _ReferenceKpiCardState();
}

class _ReferenceKpiCardState extends State<_ReferenceKpiCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final deltaColor = widget.deltaPositive == null
        ? const Color(0xFF9CA3AF)
        : (widget.deltaPositive!
        ? const Color(0xFFFF4D6D)
        : const Color(0xFF34D399));

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? 1.012 : 1.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: SizedBox(
          width: widget.width,
          child: _SmoothGlassPanel(
            borderRadius: 15,
            sigma: 16,
            tintAlpha: _hovered ? 0.30 : 0.23,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: const Color(0xFF4C1120).withValues(alpha: 0.58),
                      ),
                      child: Icon(
                        widget.icon,
                        size: 13,
                        color: const Color(0xFFFF4D6D),
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          color: const Color(0xFFD1CBD0),
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    _CountUp(
                      value: widget.value.toDouble(),
                      format: (v) => '${v.round()}',
                      style: GoogleFonts.plusJakartaSans(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.delta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          color: deltaColor,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReferenceFilterBar extends StatelessWidget {
  const _ReferenceFilterBar({
    required this.query,
    required this.selectedStatus,
    required this.allCount,
    required this.statusCounts,
    required this.isGrid,
    required this.onQueryChanged,
    required this.onStatusChanged,
    required this.onViewChanged,
  });

  final String query;
  final String selectedStatus;
  final int allCount;
  final Map<String, int> statusCounts;
  final bool isGrid;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<String> onStatusChanged;
  final ValueChanged<bool> onViewChanged;

  @override
  Widget build(BuildContext context) {
    final tabs = <({String key, String label})>[
      (key: 'All', label: 'All ($allCount)'),
      (key: 'Ready', label: 'Ready (${statusCounts['Ready'] ?? 0})'),
      (key: 'In Service', label: 'In Service (${statusCounts['In Service'] ?? 0})'),
      (key: 'Awaiting Parts', label: 'Awaiting Parts (${statusCounts['Awaiting Parts'] ?? 0})'),
      (key: 'On Road', label: 'On Road (${statusCounts['On Road'] ?? 0})'),
    ];

    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 980;
        final searchBox = SizedBox(
          width: wide ? 310 : double.infinity,
          child: _SmoothGlassPanel(
            borderRadius: 11,
            sigma: 14,
            tintAlpha: 0.22,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 2),
            child: Row(
              children: [
                const Icon(CupertinoIcons.search,
                    size: 13, color: Color(0xFF9CA3AF)),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    onChanged: onQueryChanged,
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 11,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: tr('Plate, model, owner or VIN...'),
                      hintStyle: GoogleFonts.inter(
                        color: const Color(0xFF8E888D),
                        fontSize: 10.5,
                      ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

        final statusAndToggle = Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _SmoothGlassPanel(
              borderRadius: 11,
              sigma: 14,
              tintAlpha: 0.22,
              padding: const EdgeInsets.all(3),
              child: Wrap(
                spacing: 2,
                runSpacing: 2,
                children: [
                  for (final t in tabs)
                    _FilterTabPill(
                      label: t.label,
                      selected: selectedStatus == t.key,
                      onTap: () => onStatusChanged(t.key),
                    ),
                ],
              ),
            ),
            _SmoothGlassPanel(
              borderRadius: 11,
              sigma: 14,
              tintAlpha: 0.22,
              padding: const EdgeInsets.all(3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _ViewIconButton(
                    icon: CupertinoIcons.square_grid_2x2,
                    selected: isGrid,
                    onTap: () => onViewChanged(true),
                  ),
                  const SizedBox(width: 2),
                  _ViewIconButton(
                    icon: CupertinoIcons.list_bullet,
                    selected: !isGrid,
                    onTap: () => onViewChanged(false),
                  ),
                ],
              ),
            ),
          ],
        );

        if (wide) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              searchBox,
              const SizedBox(width: 12),
              Flexible(child: statusAndToggle),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            searchBox,
            const SizedBox(height: 10),
            statusAndToggle,
          ],
        );
      },
    );
  }
}

class _FilterTabPill extends StatelessWidget {
  const _FilterTabPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: selected
                ? const Color(0xFFE11D48)
                : Colors.transparent,
          ),
          child: Text(
            label,
            style: GoogleFonts.inter(
              color: selected ? Colors.white : const Color(0xFFB8B2B6),
              fontSize: 10,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

class _ViewIconButton extends StatelessWidget {
  const _ViewIconButton({
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            color: selected
                ? const Color(0xFF4C1120).withValues(alpha: 0.72)
                : Colors.transparent,
          ),
          child: Icon(
            icon,
            size: 13,
            color: selected ? const Color(0xFFFF4D6D) : const Color(0xFF9CA3AF),
          ),
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Wide, Horizontal, Thin Vehicle Card (Reference Match)                      */
/* ========================================================================== */

class _ReferenceVehicleCard extends StatefulWidget {
  const _ReferenceVehicleCard({required this.vehicle, required this.onTap});

  final AppVehicle vehicle;
  final VoidCallback onTap;

  @override
  State<_ReferenceVehicleCard> createState() => _ReferenceVehicleCardState();
}

class _ReferenceVehicleCardState extends State<_ReferenceVehicleCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final v = widget.vehicle;
    final progress = _serviceProgress(v);
    final hasSchedule = v.nextServiceKm > 0;
    final isInService = v.status.toLowerCase() == 'in service';
    final isReady = v.status.toLowerCase() == 'ready';

    final dotColor = isInService
        ? const Color(0xFF22C55E)
        : (isReady ? const Color(0xFF60A5FA) : const Color(0xFFF59E0B));
    final badgeTextColor = isInService
        ? const Color(0xFF4ADE80)
        : (isReady ? const Color(0xFF93C5FD) : const Color(0xFFFBBF24));
    final badgeBgColor = isInService
        ? const Color(0xFF0E291A).withValues(alpha: 0.78)
        : (isReady
        ? const Color(0xFF10223A).withValues(alpha: 0.78)
        : const Color(0xFF2E200B).withValues(alpha: 0.78));

    final metaLine = [
      if (v.year > 0) '${v.year}',
      if (v.color.isNotEmpty) v.color,
      '${Fmt.number(v.mileage)} km',
    ].join(' • ');

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? 1.01 : 1.0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: widget.onTap,
            child: _SmoothGlassPanel(
              borderRadius: 16,
              sigma: 16,
              tintAlpha: _hovered ? 0.30 : 0.23,
              padding: const EdgeInsets.fromLTRB(13, 11, 13, 11),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Top row: Plate + Status pill
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          v.plate.isEmpty ? 'NO PLATE' : v.plate,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: Colors.white,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: badgeBgColor,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                color: dotColor,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _statusLabel(v.status),
                              style: GoogleFonts.inter(
                                color: badgeTextColor,
                                fontSize: 9,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),

                  // Middle row: Round brand logo + Title/Meta + Car image
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _DynamicBrandLogo(
                        brand: v.brand,
                        model: v.model,
                        year: v.year,
                        size: 50,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              v.name.isEmpty ? 'Unnamed vehicle' : v.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.plusJakartaSans(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              metaLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                color: const Color(0xFF9CA3AF),
                                fontSize: 12,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // _DynamicVehicleArtwork(
                      //   brand: v.brand,
                      //   model: v.model,
                      //   year: v.year,
                      //   width: 158,
                      //   height: 100,
                      //   sizeTier: VehicleImageSize.medium,
                      //   alignment: AlignmentDirectional.centerEnd,
                      // ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Owner row
                  Row(
                    children: [
                      const Icon(CupertinoIcons.person,
                          size: 10, color: Color(0xFF9CA3AF)),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          v.ownerName.isEmpty ? 'Unknown owner' : v.ownerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: const Color(0xFFD1CBD0),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),

                  // Next Service label + km ratio + thin progress bar
                  if (hasSchedule) ...[
                    Row(
                      children: [
                        const Icon(CupertinoIcons.calendar,
                            size: 9.5, color: Color(0xFF9CA3AF)),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            'Next Service',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              color: const Color(0xFF9CA3AF),
                              fontSize: 9,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${Fmt.number(v.mileage)} / ${Fmt.number(v.nextServiceKm)} km',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: const Color(0xFFD1CBD0),
                            fontSize: 9,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        height: 3.5,
                        width: double.infinity,
                        color: Colors.white.withValues(alpha: 0.12),
                        alignment: AlignmentDirectional.centerStart,
                        child: FractionallySizedBox(
                          widthFactor: progress.clamp(0.0, 1.0),
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFFBE123C),
                                  Color(0xFFFF3355),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ] else
                    Row(
                      children: [
                        const Icon(CupertinoIcons.speedometer,
                            size: 10, color: Color(0xFF9CA3AF)),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Service interval not set',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                                color: const Color(0xFF9CA3AF), fontSize: 9),
                          ),
                        ),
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

/* ========================================================================== */
/* Shared Animated Primitives & List Row                                      */
/* ========================================================================== */

class _FadeSlide extends StatefulWidget {
  const _FadeSlide(
      {required this.child, this.delay = Duration.zero, this.dy = 18});

  final Widget child;
  final Duration delay;
  final double dy;

  @override
  State<_FadeSlide> createState() => _FadeSlideState();
}

class _FadeSlideState extends State<_FadeSlide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 520));
  late final Animation<double> _a =
  CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);

  @override
  void initState() {
    super.initState();
    Future.delayed(widget.delay, () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _a,
      builder: (context, child) => Opacity(
        opacity: _a.value,
        child: Transform.translate(
          offset: Offset(0, (1 - _a.value) * widget.dy),
          child: child,
        ),
      ),
      child: widget.child,
    );
  }
}

class _CountUp extends StatelessWidget {
  const _CountUp(
      {required this.value, required this.format, required this.style});

  final double value;
  final String Function(double) format;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(format(v), style: style),
    );
  }
}

class _PlateChip extends StatelessWidget {
  const _PlateChip({required this.plate, this.large = false});

  final String plate;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: large ? 14 : 9, vertical: large ? 8 : 4),
      decoration: BoxDecoration(
        color: const Color(0xFF140D11).withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(large ? 9 : 6),
      ),
      child: Text(
        plate.isEmpty ? 'NO PLATE' : plate,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.plusJakartaSans(
          color: plate.isEmpty ? AppColors.textDisabled : AppColors.textPrimary,
          fontSize: large ? 12 : 9.5,
          fontWeight: FontWeight.w600,
          letterSpacing: large ? 1.2 : 0.5,
        ),
      ),
    );
  }
}

class _StatusChips extends StatelessWidget {
  const _StatusChips({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final current = _statuses.firstWhere(
          (s) => s.toLowerCase() == value.toLowerCase(),
      orElse: () => value,
    );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final s in _statuses)
          Builder(builder: (context) {
            final selected = s == current;
            final color = _statusTone(s).color;
            return Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                hoverColor: Colors.white.withValues(alpha: 0.04),
                onTap: () => onChanged(s),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: selected
                        ? color.withValues(alpha: 0.16)
                        : Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _statusIcon(s),
                        size: 12,
                        color: selected ? color : AppColors.textTertiary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        s,
                        style: GoogleFonts.inter(
                          color: selected
                              ? AppColors.textPrimary
                              : AppColors.textTertiary,
                          fontSize: 11,
                          fontWeight:
                          selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _VehicleRow extends StatelessWidget {
  const _VehicleRow(
      {required this.vehicle, required this.last, required this.onTap});

  final AppVehicle vehicle;
  final bool last;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final v = vehicle;
    final progress = _serviceProgress(v);
    return InkWell(
      onTap: onTap,
      hoverColor: Colors.white.withValues(alpha: 0.04),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        decoration: BoxDecoration(
          border: last
              ? null
              : Border(
              bottom:
              BorderSide(color: Colors.white.withValues(alpha: 0.06))),
        ),
        child: Row(
          children: [
            _DynamicBrandLogo(
              brand: v.brand,
              model: v.model,
              year: v.year,
              size: 26,
            ),
            const SizedBox(width: 10),
            SizedBox(
                width: 105,
                child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _PlateChip(plate: v.plate))),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    v.name.isEmpty ? 'Unnamed vehicle' : v.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.plusJakartaSans(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (v.year > 0) '${v.year}',
                      if (v.color.isNotEmpty) v.color
                    ].join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                        color: AppColors.textTertiary, fontSize: 9.5),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                v.ownerName.isEmpty ? '—' : v.ownerName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                    color: AppColors.textSecondary, fontSize: 10.5),
              ),
            ),
            Expanded(
              flex: 2,
              child: Text(
                '${Fmt.number(v.mileage)} km',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                    color: AppColors.textTertiary, fontSize: 10),
              ),
            ),
            SizedBox(
              width: 82,
              child: v.nextServiceKm > 0
                  ? MeterBar(
                  value: progress,
                  height: 3,
                  animate: false,
                  color: _progressColor(progress))
                  : Text('—',
                  style: GoogleFonts.inter(
                      color: AppColors.textDisabled, fontSize: 11)),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 108,
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: GlowBadge(
                  label: _statusLabel(v.status),
                  tone: _statusTone(v.status),
                  dense: true,
                  pulse: v.status.toLowerCase() == 'in service',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/* ========================================================================== */
/* Detail Drawer (Preserved Smooth Blur & Backend Logic)                      */
/* ========================================================================== */

Future<void> _showVehicleDrawer(BuildContext context, AppVehicle vehicle) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: 0.48),
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (context, _, _) => const SizedBox.shrink(),
    transitionBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return BackdropFilter(
        filter: ImageFilter.blur(
            sigmaX: 14 * curved.value, sigmaY: 14 * curved.value),
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FractionalTranslation(
            translation: Offset(1 - curved.value, 0),
            child: _VehicleDrawer(initial: vehicle),
          ),
        ),
      );
    },
  );
}

class _ActivityItem {
  const _ActivityItem({
    required this.icon,
    required this.title,
    required this.date,
    required this.amount,
    required this.isInvoice,
  });

  final IconData icon;
  final String title;
  final DateTime date;
  final double amount;
  final bool isInvoice;
}

class _VehicleDrawer extends ConsumerWidget {
  const _VehicleDrawer({required this.initial});

  final AppVehicle initial;

  static const _bg = Color(0xFF140D11);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(vehiclesProvider).asData?.value ?? <AppVehicle>[];
    final v = _findVehicle(all, initial);

    final customers =
        ref.watch(allCustomersProvider).asData?.value ?? <AppCustomer>[];
    AppCustomer? owner;
    for (final c in customers) {
      if (c.id == v.ownerId) {
        owner = c;
        break;
      }
    }

    final appointments =
    (ref.watch(appointmentsProvider).asData?.value ?? <AppAppointment>[])
        .where((a) => a.customerId == v.ownerId)
        .toList();
    final invoices =
    (ref.watch(invoicesProvider).asData?.value ?? <AppInvoice>[])
        .where((i) => i.customerId == v.ownerId)
        .toList();

    final activity = <_ActivityItem>[
      for (final a in appointments)
        _ActivityItem(
          icon: CupertinoIcons.calendar,
          title: a.service,
          date: a.start,
          amount: a.price,
          isInvoice: false,
        ),
      for (final i in invoices)
        _ActivityItem(
          icon: CupertinoIcons.doc_text,
          title: 'Invoice #${i.number}',
          date: i.issuedAt,
          amount: i.total,
          isInvoice: true,
        ),
    ]..sort((a, b) => b.date.compareTo(a.date));
    final recent = activity.take(4).toList();

    final accent = _statusTone(v.status).color;
    final progress = _serviceProgress(v);
    final remaining = v.nextServiceKm - v.mileage;
    final screenW = MediaQuery.sizeOf(context).width;
    final drawerW = screenW < 500 ? screenW : 500.0;

    final ownerName =
        owner?.name ?? (v.ownerName.isEmpty ? 'Unknown owner' : v.ownerName);
    final ownerPhone = owner?.phone ?? '';
    final ownerEmail = owner?.email ?? '';

    return Material(
      color: Colors.transparent,
      child: ClipRRect(
        borderRadius: const BorderRadius.horizontal(left: Radius.circular(24)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            width: drawerW,
            height: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: _bg.withValues(alpha: 0.78),
              borderRadius:
              const BorderRadius.horizontal(left: Radius.circular(24)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 40,
                  offset: const Offset(-10, 0),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ---------------------------------------------------------- HEADER
                Container(
                  padding: const EdgeInsets.fromLTRB(22, 18, 16, 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        accent.withValues(alpha: 0.14),
                        Colors.transparent
                      ],
                    ),
                  ),
                  child: _FadeSlide(
                    dy: 10,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'VEHICLE PROFILE',
                              style: GoogleFonts.inter(
                                color: AppColors.textTertiary,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.4,
                              ),
                            ),
                            const Spacer(),
                            Material(
                              color: Colors.white.withValues(alpha: 0.06),
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => Navigator.of(context).pop(),
                                child: const Padding(
                                  padding: EdgeInsets.all(8),
                                  child: Icon(CupertinoIcons.xmark,
                                      size: 14,
                                      color: AppColors.textSecondary),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            _DynamicBrandLogo(
                              brand: v.brand,
                              model: v.model,
                              year: v.year,
                              size: 32,
                            ),
                            const SizedBox(width: 10),
                            Flexible(child: _PlateChip(plate: v.plate, large: true)),
                            const SizedBox(width: 10),
                            GlowBadge(
                              label: _statusLabel(v.status),
                              tone: _statusTone(v.status),
                              dense: true,
                              pulse: v.status.toLowerCase() == 'in service',
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    v.name.isEmpty ? 'Unnamed vehicle' : v.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.plusJakartaSans(
                                      color: AppColors.textPrimary,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    [
                                      if (v.year > 0) '${v.year}',
                                      if (v.color.isNotEmpty) v.color,
                                      'Owned by $ownerName',
                                    ].join(' • '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                        color: AppColors.textTertiary,
                                        fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            // _DynamicVehicleArtwork(
                            //   brand: v.brand,
                            //   model: v.model,
                            //   year: v.year,
                            //   width: 132,
                            //   height: 82,
                            //   sizeTier: VehicleImageSize.full,
                            //   alignment: AlignmentDirectional.centerEnd,
                            // ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),

                // ----------------------------------------------------------- BODY
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(22, 16, 22, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _FadeSlide(
                          delay: const Duration(milliseconds: 80),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const _SectionTitle(title: 'Status'),
                              const SizedBox(height: 10),
                              _StatusChips(
                                value: v.status,
                                onChanged: (s) =>
                                    _updateVehicleStatus(context, v, s),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        _FadeSlide(
                          delay: const Duration(milliseconds: 150),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: _StatTile(
                                      icon: CupertinoIcons.speedometer,
                                      label: 'MILEAGE',
                                      accent: accent,
                                      value: _CountUp(
                                        value: v.mileage.toDouble(),
                                        format: (x) =>
                                        '${Fmt.number(x.round())} km',
                                        style: _statValueStyle,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _StatTile(
                                      icon: CupertinoIcons.calendar,
                                      label: 'MODEL YEAR',
                                      accent: accent,
                                      value: Text(
                                          v.year > 0 ? '${v.year}' : '—',
                                          style: _statValueStyle),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Row(
                                children: [
                                  Expanded(
                                    child: _StatTile(
                                      icon: CupertinoIcons.wrench,
                                      label: 'LAST SERVICE',
                                      accent: accent,
                                      value: Text(
                                        v.lastService == null
                                            ? '—'
                                            : Fmt.date(v.lastService!),
                                        style: _statValueStyle,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: _StatTile(
                                      icon: CupertinoIcons.clock,
                                      label: 'NEXT SERVICE',
                                      accent: accent,
                                      value: Text(
                                        v.nextServiceKm > 0
                                            ? '${Fmt.number(v.nextServiceKm)} km'
                                            : '—',
                                        style: _statValueStyle,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        _FadeSlide(
                          delay: const Duration(milliseconds: 220),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: _cardDecoration(),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Service progress',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: GoogleFonts.plusJakartaSans(
                                          color: AppColors.textPrimary,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (v.nextServiceKm > 0)
                                      Text(
                                        '${Fmt.number(v.mileage)} / ${Fmt.number(v.nextServiceKm)} km',
                                        style: GoogleFonts.inter(
                                          color: _progressColor(progress),
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Container(
                                    height: 6,
                                    color: Colors.white.withValues(alpha: 0.08),
                                    alignment: AlignmentDirectional.centerStart,
                                    child: TweenAnimationBuilder<double>(
                                      tween: Tween<double>(begin: 0, end: progress),
                                      duration:
                                      const Duration(milliseconds: 1100),
                                      curve: Curves.easeOutCubic,
                                      builder: (context, p, _) =>
                                          FractionallySizedBox(
                                            widthFactor: p.clamp(0.0, 1.0),
                                            child: Container(
                                              decoration: BoxDecoration(
                                                borderRadius:
                                                BorderRadius.circular(6),
                                                gradient: LinearGradient(
                                                  colors: [
                                                    _progressColor(progress)
                                                        .withValues(alpha: 0.65),
                                                    _progressColor(progress),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  v.nextServiceKm <= 0
                                      ? 'No service interval set. Edit the vehicle to add one.'
                                      : (remaining <= 0
                                      ? 'Service overdue by ${Fmt.number(-remaining)} km'
                                      : '${Fmt.number(remaining)} km remaining until next service'),
                                  style: GoogleFonts.inter(
                                    color: v.nextServiceKm > 0 && remaining <= 0
                                        ? AppColors.crimson
                                        : AppColors.textTertiary,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        _FadeSlide(
                          delay: const Duration(milliseconds: 290),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const _SectionTitle(title: 'Vehicle details'),
                              const SizedBox(height: 10),
                              Container(
                                padding:
                                const EdgeInsets.symmetric(horizontal: 14),
                                decoration: _cardDecoration(),
                                child: Column(
                                  children: [
                                    _InfoRow(
                                        icon: CupertinoIcons.car_detailed,
                                        label: 'Brand',
                                        value:
                                        v.brand.isEmpty ? '—' : v.brand),
                                    _InfoRow(
                                        icon: CupertinoIcons.tag,
                                        label: 'Model',
                                        value:
                                        v.model.isEmpty ? '—' : v.model),
                                    _InfoRow(
                                        icon: CupertinoIcons.paintbrush,
                                        label: 'Color',
                                        value:
                                        v.color.isEmpty ? '—' : v.color),
                                    _InfoRow(
                                      icon: CupertinoIcons.shield,
                                      label: 'Plate',
                                      value: v.plate.isEmpty ? '—' : v.plate,
                                      mono: true,
                                      onCopy: v.plate.isEmpty
                                          ? null
                                          : () => _copyText(
                                          context, 'Plate number', v.plate),
                                    ),
                                    _InfoRow(
                                      icon: CupertinoIcons.number,
                                      label: 'VIN',
                                      value: v.vin.isEmpty ? '—' : v.vin,
                                      mono: true,
                                      last: true,
                                      onCopy: v.vin.isEmpty
                                          ? null
                                          : () =>
                                          _copyText(context, 'VIN', v.vin),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        _FadeSlide(
                          delay: const Duration(milliseconds: 360),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const _SectionTitle(title: 'Owner'),
                              const SizedBox(height: 10),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: _cardDecoration(),
                                child: Column(
                                  children: [
                                    Row(
                                      children: [
                                        Avatar(name: ownerName, size: 38),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                ownerName,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style:
                                                GoogleFonts.plusJakartaSans(
                                                  color: AppColors.textPrimary,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                ownerPhone.isEmpty
                                                    ? 'No phone registered'
                                                    : prettyPhone(ownerPhone),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: GoogleFonts.inter(
                                                  color: AppColors.textTertiary,
                                                  fontSize: 10.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (owner != null)
                                          GlowBadge(
                                              label: owner.tier,
                                              tone: _ownerTierTone(owner.tier),
                                              dense: true),
                                      ],
                                    ),
                                    if (ownerPhone.isNotEmpty ||
                                        ownerEmail.isNotEmpty) ...[
                                      const SizedBox(height: 12),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          _PillAction(
                                            icon: CupertinoIcons.phone,
                                            label: 'Copy phone',
                                            enabled: ownerPhone.isNotEmpty,
                                            onTap: () => _copyText(context,
                                                'Phone number', ownerPhone),
                                          ),
                                          _PillAction(
                                            icon: CupertinoIcons.mail,
                                            label: 'Copy email',
                                            enabled: ownerEmail.isNotEmpty,
                                            onTap: () => _copyText(context,
                                                'Email address', ownerEmail),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 22),
                        _FadeSlide(
                          delay: const Duration(milliseconds: 430),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _SectionTitle(
                                  title: 'Owner activity',
                                  count: activity.length),
                              const SizedBox(height: 12),
                              if (recent.isEmpty)
                                const _EmptyHint(
                                  icon: CupertinoIcons.waveform_path_ecg,
                                  text:
                                  'No appointments or invoices recorded for this owner.',
                                )
                              else
                                for (var i = 0; i < recent.length; i++)
                                  _timelineRow(recent[i],
                                      last: i == recent.length - 1),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // ---------------------------------------------------------- FOOTER
                Container(
                  padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
                  color: Colors.white.withValues(alpha: 0.02),
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      PremiumButton(
                        label: 'Edit vehicle',
                        dense: true,
                        magnetic: false,
                        icon: CupertinoIcons.pencil,
                        onTap: () => _showVehicleWizard(context, vehicle: v),
                      ),
                      PremiumButton(
                        label: 'Delete',
                        kind: ButtonKind.outline,
                        dense: true,
                        magnetic: false,
                        icon: CupertinoIcons.trash,
                        onTap: () async {
                          final ok = await _deleteVehicle(context, v);
                          if (ok && context.mounted) Navigator.of(context).pop();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static TextStyle get _statValueStyle => GoogleFonts.plusJakartaSans(
    color: AppColors.textPrimary,
    fontSize: 15,
    fontWeight: FontWeight.w700,
  );

  static StatusTone _ownerTierTone(String tier) => switch (tier.toLowerCase()) {
    'platinum' => StatusTone.info,
    'gold' => StatusTone.accent,
    'silver' => StatusTone.neutral,
    _ => StatusTone.warning,
  };

  BoxDecoration _cardDecoration() => BoxDecoration(
    color: Colors.white.withValues(alpha: 0.04),
    borderRadius: BorderRadius.circular(14),
  );

  Widget _timelineRow(_ActivityItem it, {required bool last}) {
    final tone = it.isInvoice ? StatusTone.accent : StatusTone.info;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: tone.color.withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(it.icon, size: 12, color: tone.color),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          it.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: AppColors.textPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          Fmt.date(it.date),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            color: AppColors.textTertiary,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    Fmt.egp(it.amount),
                    style: GoogleFonts.inter(
                      color: AppColors.textPrimary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.count});

  final String title;
  final int? count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: GoogleFonts.plusJakartaSans(
            color: AppColors.textPrimary,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
        if (count != null) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '$count',
              style: GoogleFonts.inter(
                color: AppColors.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
        const SizedBox(width: 10),
        Expanded(
            child: Container(
                height: 1, color: Colors.white.withValues(alpha: 0.08))),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Widget value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 12, color: accent),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    color: AppColors.textDisabled,
                    fontSize: 9,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: value,
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.mono = false,
    this.last = false,
    this.onCopy,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool mono;
  final bool last;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: last
            ? null
            : Border(
            bottom:
            BorderSide(color: Colors.white.withValues(alpha: 0.06))),
      ),
      child: Row(
        children: [
          Icon(icon, size: 13, color: AppColors.textTertiary),
          const SizedBox(width: 10),
          SizedBox(
            width: 64,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
              GoogleFonts.inter(color: AppColors.textTertiary, fontSize: 11),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                color: AppColors.textPrimary,
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (onCopy != null)
            Material(
              color: Colors.transparent,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onCopy,
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(CupertinoIcons.doc_on_doc,
                      size: 13, color: AppColors.textTertiary),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PillAction extends StatelessWidget {
  const _PillAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.enabled = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final color = enabled ? AppColors.textSecondary : AppColors.textDisabled;
    return Material(
      color: Colors.white.withValues(alpha: enabled ? 0.06 : 0.03),
      borderRadius: BorderRadius.circular(30),
      child: InkWell(
        borderRadius: BorderRadius.circular(30),
        onTap: enabled ? onTap : null,
        hoverColor: Colors.white.withValues(alpha: 0.06),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(30),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 12, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: GoogleFonts.inter(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Column(
        children: [
          Icon(icon, size: 20, color: AppColors.textDisabled),
          const SizedBox(height: 8),
          Text(
            text,
            textAlign: TextAlign.center,
            style:
            GoogleFonts.inter(color: AppColors.textTertiary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/* ========================================================================== */
/* Add / Edit Vehicle Wizard (Preserved Smooth Animations & Backend)          */
/* ========================================================================== */

void _showVehicleWizard(BuildContext context, {AppVehicle? vehicle}) {
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (_) =>
        _VehicleWizardDialog(hostContext: context, vehicle: vehicle),
  );
}

class _VehicleWizardDialog extends ConsumerStatefulWidget {
  const _VehicleWizardDialog({required this.hostContext, this.vehicle});

  final BuildContext hostContext;
  final AppVehicle? vehicle;

  @override
  ConsumerState<_VehicleWizardDialog> createState() =>
      _VehicleWizardDialogState();
}

class _VehicleWizardDialogState extends ConsumerState<_VehicleWizardDialog> {
  late int _step;
  bool _forward = true;
  bool _saving = false;

  // Step 1: Owner
  String? _ownerId;
  String _ownerName = '';
  String _ownerQuery = '';

  // Step 2: Vehicle
  final _brandController = TextEditingController();
  final _modelController = TextEditingController();
  final _yearController =
  TextEditingController(text: DateTime.now().year.toString());
  final _colorController = TextEditingController();
  final _plateController = TextEditingController();
  final _vinController = TextEditingController();
  final _mileageController = TextEditingController(text: '0');

  // Step 3: Service
  String _status = 'Ready';
  final _nextKmController = TextEditingController();
  DateTime? _lastService;

  bool get _isEdit => widget.vehicle != null;
  int get _firstStep => _isEdit ? 2 : 1;
  int get _totalSteps => 3 - _firstStep + 1;
  int get _displayStep => _step - _firstStep + 1;

  @override
  void initState() {
    super.initState();
    final v = widget.vehicle;
    _step = _firstStep;
    if (v != null) {
      _ownerId = v.ownerId;
      _ownerName = v.ownerName;
      _brandController.text = v.brand;
      _modelController.text = v.model;
      _yearController.text = v.year > 0 ? '${v.year}' : '';
      _colorController.text = v.color;
      _plateController.text = v.plate;
      _vinController.text = v.vin;
      _mileageController.text = '${v.mileage}';
      _status = _statuses.firstWhere(
            (s) => s.toLowerCase() == v.status.toLowerCase(),
        orElse: () => 'Ready',
      );
      _nextKmController.text = v.nextServiceKm > 0 ? '${v.nextServiceKm}' : '';
      _lastService = v.lastService;
    }
  }

  @override
  void dispose() {
    _brandController.dispose();
    _modelController.dispose();
    _yearController.dispose();
    _colorController.dispose();
    _plateController.dispose();
    _vinController.dispose();
    _mileageController.dispose();
    _nextKmController.dispose();
    super.dispose();
  }

  String _stepTitle() => switch (_step) {
    1 => 'Select Owner',
    2 => 'Vehicle Details',
    _ => 'Service & Status',
  };

  void _toast(String title, String message) =>
      Toast.show(context, title: title, message: message);

  void _next() {
    if (_step == 1) {
      if (_ownerId == null) {
        _toast('Validation Error', 'Please select the vehicle owner.');
        return;
      }
    } else if (_step == 2) {
      if (_brandController.text.trim().isEmpty ||
          _modelController.text.trim().isEmpty) {
        _toast('Validation Error', 'Vehicle brand and model are required.');
        return;
      }
      if (_plateController.text.trim().isEmpty) {
        _toast('Validation Error', 'Plate number is required.');
        return;
      }
      final year = int.tryParse(_yearController.text.trim());
      if (year == null || year < 1950 || year > DateTime.now().year + 1) {
        _toast('Validation Error', 'Please enter a valid manufacturing year.');
        return;
      }
    }
    setState(() {
      _forward = true;
      _step++;
    });
  }

  void _back() {
    if (_step > _firstStep) {
      setState(() {
        _forward = false;
        _step--;
      });
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _lastService ?? now,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (picked != null) setState(() => _lastService = picked);
  }

  void _applyInterval(int km) {
    final mileage = int.tryParse(_mileageController.text.trim()) ?? 0;
    setState(() => _nextKmController.text = '${mileage + km}');
  }

  Future<void> _save() async {
    if (_saving) return;
    final ownerId = _ownerId;
    if (ownerId == null) return;
    if (!AccessGuard.can(Perms.vehiclesEdit) && !AccessGuard.can(Perms.vehiclesCreate)) {
      Toast.show(context, title: 'Access restricted', message: 'You do not have permission to perform this action.', tone: StatusTone.danger);
      return;
    }

    setState(() => _saving = true);
    try {
      final customerRoot =
          await _customerRootFor(ProviderScope.containerOf(context, listen: false), ownerId);
      final vehiclesRef = FirebaseDatabase.instance.ref('$customerRoot/vehicles');
      final id = widget.vehicle?.id ?? vehiclesRef.push().key!;
      final brand = _brandController.text.trim();
      final nextKm = int.tryParse(_nextKmController.text.trim()) ?? 0;

      final data = <String, Object?>{
        'id': id,
        'ownerId': ownerId,
        'ownerName': _ownerName,
        'brand': brand,
        'make': brand,
        'model': _modelController.text.trim(),
        'year': int.tryParse(_yearController.text.trim()) ?? DateTime.now().year,
        'color': _colorController.text.trim(),
        'plate': _plateController.text.trim(),
        'vin': _vinController.text.trim(),
        'mileage': int.tryParse(_mileageController.text.trim()) ?? 0,
        'status': _status,
        'nextServiceKm': nextKm,
        'lastService': _lastService?.millisecondsSinceEpoch,
        'updatedAt': ServerValue.timestamp,
        if (!_isEdit) 'createdAt': ServerValue.timestamp,
      };

      await vehiclesRef.child(id).update(data);

      final name = '$brand ${_modelController.text.trim()}'.trim();
      final wasEdit = _isEdit;
      final host = widget.hostContext;

      if (!mounted) return;
      Navigator.of(context).pop();
      if (host.mounted) {
        Toast.show(
          host,
          title: wasEdit ? 'Vehicle Updated' : 'Vehicle Added',
          message: wasEdit
              ? '$name was updated successfully.'
              : '$name was added to $_ownerName.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      _toast('Save Failed', e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(20),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
              offset: Offset(0, (1 - t) * 16), child: child),
        ),
        child: Container(
          width: 560,
          decoration: BoxDecoration(
            color: const Color(0xFF0F141C),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.hairlineStrong),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 36,
                spreadRadius: 4,
              ),
            ],
          ),
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isEdit ? 'Edit Vehicle' : 'Add New Vehicle',
                              style: GoogleFonts.plusJakartaSans(
                                color: AppColors.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Step $_displayStep of $_totalSteps · ${_stepTitle()}',
                              style: GoogleFonts.inter(
                                color: AppColors.aurum,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Material(
                        color: Colors.white.withValues(alpha: 0.05),
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: _saving ? null : () => Navigator.of(context).pop(),
                          child: const Padding(
                            padding: EdgeInsets.all(9),
                            child: Icon(CupertinoIcons.xmark,
                                size: 15, color: AppColors.textSecondary),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      for (int i = 1; i <= _totalSteps; i++)
                        Expanded(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 400),
                            curve: Curves.easeOutCubic,
                            height: 4,
                            margin: EdgeInsets.only(
                                right: i == _totalSteps ? 0 : 8),
                            decoration: BoxDecoration(
                              color: i <= _displayStep
                                  ? AppColors.aurum
                                  : AppColors.hairline,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 320),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 320),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      layoutBuilder: (current, previous) => Stack(
                        alignment: AlignmentDirectional.topStart,
                        children: [...previous, if (current != null) current],
                      ),
                      transitionBuilder: (child, anim) {
                        final incoming = child.key == ValueKey<int>(_step);
                        final dx =
                            (_forward ? 0.06 : -0.06) * (incoming ? 1 : -1);
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                                begin: Offset(dx, 0), end: Offset.zero)
                                .animate(anim),
                            child: child,
                          ),
                        );
                      },
                      child: KeyedSubtree(
                        key: ValueKey<int>(_step),
                        child: switch (_step) {
                          1 => _buildOwnerStep(),
                          2 => _buildVehicleStep(),
                          _ => _buildServiceStep(),
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      if (_step > _firstStep)
                        PremiumButton(
                          label: 'Back',
                          kind: ButtonKind.outline,
                          dense: true,
                          icon: CupertinoIcons.arrow_left,
                          onTap: _saving ? () {} : _back,
                        )
                      else
                        const SizedBox.shrink(),
                      Row(
                        children: [
                          PremiumButton(
                            label: 'Cancel',
                            kind: ButtonKind.ghost,
                            dense: true,
                            onTap: _saving
                                ? () {}
                                : () => Navigator.of(context).pop(),
                          ),
                          const SizedBox(width: 10),
                          if (_step < 3)
                            PremiumButton(
                              label: 'Next Step',
                              dense: true,
                              trailingIcon: CupertinoIcons.arrow_right,
                              onTap: _next,
                            )
                          else
                            PremiumButton(
                              label: _saving
                                  ? 'Saving...'
                                  : (_isEdit ? 'Save Changes' : 'Add Vehicle'),
                              dense: true,
                              onTap: _saving ? () {} : _save,
                            ),
                        ],
                      ),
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

  Widget _buildOwnerStep() {
    final customers =
        ref.watch(customersProvider).asData?.value ?? <AppCustomer>[];
    final q = _ownerQuery.trim().toLowerCase();
    final list = customers.where((c) {
      return q.isEmpty ||
          c.name.toLowerCase().contains(q) ||
          c.phone.contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel('VEHICLE OWNER *'),
        const SizedBox(height: 6),
        _inputField(
          null,
          'Search customer by name or phone',
          CupertinoIcons.search,
          onChanged: (v) => setState(() => _ownerQuery = v),
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 280,
          child: customers.isEmpty
              ? const _EmptyHint(
            icon: CupertinoIcons.person_2,
            text:
            'No customers yet. Add a customer first, then register their vehicle.',
          )
              : list.isEmpty
              ? const _EmptyHint(
            icon: CupertinoIcons.search,
            text: 'No customer matches your search.',
          )
              : ListView.builder(
            itemCount: list.length,
            itemBuilder: (context, i) => _ownerTile(list[i]),
          ),
        ),
      ],
    );
  }

  Widget _ownerTile(AppCustomer c) {
    final selected = _ownerId == c.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected
              ? AppColors.aurum.withValues(alpha: 0.08)
              : Colors.white.withValues(alpha: 0.025),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected
                ? AppColors.aurum.withValues(alpha: 0.5)
                : AppColors.hairline,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            hoverColor: Colors.white.withValues(alpha: 0.03),
            onTap: () => setState(() {
              _ownerId = c.id;
              _ownerName = c.name;
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Row(
                children: [
                  Avatar(name: c.name, size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.name,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            color: AppColors.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          c.phone.isEmpty ? 'No phone' : prettyPhone(c.phone),
                          style: GoogleFonts.inter(
                            color: AppColors.textTertiary,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedScale(
                    scale: selected ? 1 : 0.4,
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutBack,
                    child: AnimatedOpacity(
                      opacity: selected ? 1 : 0,
                      duration: const Duration(milliseconds: 200),
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: const BoxDecoration(
                            color: AppColors.aurum, shape: BoxShape.circle),
                        child: const Icon(CupertinoIcons.checkmark_alt,
                            size: 12, color: Color(0xFF0B0E12)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVehicleStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel('QUICK BRAND'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final b in _brandSuggestions)
              Builder(builder: (context) {
                final selected =
                    _brandController.text.trim().toLowerCase() == b.toLowerCase();
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () => setState(() => _brandController.text = b),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.aurum.withValues(alpha: 0.14)
                            : Colors.white.withValues(alpha: 0.03),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: selected
                              ? AppColors.aurum.withValues(alpha: 0.5)
                              : AppColors.hairline,
                        ),
                      ),
                      child: Text(
                        b,
                        style: GoogleFonts.inter(
                          color: selected
                              ? AppColors.textPrimary
                              : AppColors.textTertiary,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
                child: _labeled(
                    'BRAND *',
                    _inputField(_brandController, 'e.g. Audi',
                        CupertinoIcons.car_detailed,
                        onChanged: (_) => setState(() {}), capitalize: true))),
            const SizedBox(width: 14),
            Expanded(
                child: _labeled(
                    'MODEL *',
                    _inputField(_modelController, 'e.g. A5',
                        CupertinoIcons.tag,
                        capitalize: true))),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
                child: _labeled(
                    'MANUFACTURING YEAR *',
                    _inputField(_yearController, '2025',
                        CupertinoIcons.calendar,
                        keyboardType: TextInputType.number,
                        digitsOnly: true,
                        maxLength: 4))),
            const SizedBox(width: 14),
            Expanded(
                child: _labeled(
                    'COLOR',
                    _inputField(_colorController, 'e.g. Black',
                        CupertinoIcons.paintbrush,
                        capitalize: true))),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
                child: _labeled(
                    'PLATE NUMBER *',
                    _inputField(_plateController, 'e.g. EGY 9999',
                        CupertinoIcons.shield))),
            const SizedBox(width: 14),
            Expanded(
                child: _labeled(
                    'CURRENT MILEAGE (KM)',
                    _inputField(_mileageController, '0',
                        CupertinoIcons.speedometer,
                        keyboardType: TextInputType.number,
                        digitsOnly: true))),
          ],
        ),
        const SizedBox(height: 16),
        _labeled(
            'VIN / CHASSIS NUMBER',
            _inputField(_vinController, 'e.g. WAUZZZ8T0AA000000',
                CupertinoIcons.number)),
      ],
    );
  }

  Widget _buildServiceStep() {
    final brand = _brandController.text.trim();
    final model = _modelController.text.trim();
    final plate = _plateController.text.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.025),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Row(
            children: [
              _PlateChip(plate: plate),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$brand $model'.trim().isEmpty
                          ? 'New vehicle'
                          : '$brand $model'.trim(),
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        color: AppColors.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Owner: ${_ownerName.isEmpty ? '—' : _ownerName}',
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                          color: AppColors.textTertiary, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        _fieldLabel('CURRENT STATUS'),
        const SizedBox(height: 8),
        _StatusChips(
          value: _status,
          onChanged: (s) => setState(() => _status = s),
        ),
        const SizedBox(height: 20),
        _fieldLabel('NEXT SERVICE AT (KM)'),
        const SizedBox(height: 6),
        _inputField(_nextKmController, 'e.g. 15000',
            CupertinoIcons.speedometer,
            keyboardType: TextInputType.number, digitsOnly: true),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final km in const [5000, 10000, 15000])
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => _applyInterval(km),
                  child: Container(
                    padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.03),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppColors.hairline),
                    ),
                    child: Text(
                      '+${Fmt.number(km)} km',
                      style: GoogleFonts.inter(
                        color: AppColors.textSecondary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        _fieldLabel('LAST SERVICE DATE'),
        const SizedBox(height: 6),
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: _pickDate,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.03),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Row(
                children: [
                  const Icon(CupertinoIcons.calendar,
                      size: 15, color: AppColors.textTertiary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _lastService == null
                          ? 'Not set — tap to choose a date'
                          : Fmt.date(_lastService!),
                      style: GoogleFonts.inter(
                        color: _lastService == null
                            ? AppColors.textDisabled
                            : AppColors.textPrimary,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  if (_lastService != null)
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => setState(() => _lastService = null),
                      child: const Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(CupertinoIcons.xmark,
                            size: 13, color: AppColors.textTertiary),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _labeled(String label, Widget field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldLabel(label),
        const SizedBox(height: 6),
        field,
      ],
    );
  }

  Widget _fieldLabel(String label) {
    return Text(
      label,
      style: GoogleFonts.inter(
        color: AppColors.textTertiary,
        fontSize: 9.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.8,
      ),
    );
  }

  Widget _inputField(
      TextEditingController? controller,
      String hint,
      IconData icon, {
        TextInputType keyboardType = TextInputType.text,
        bool digitsOnly = false,
        bool capitalize = false,
        int? maxLength,
        ValueChanged<String>? onChanged,
      }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.hairline),
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        onChanged: onChanged,
        maxLength: maxLength,
        textCapitalization:
        capitalize ? TextCapitalization.words : TextCapitalization.none,
        inputFormatters:
        digitsOnly ? [FilteringTextInputFormatter.digitsOnly] : null,
        style: GoogleFonts.inter(color: AppColors.textPrimary, fontSize: 12.5),
        decoration: InputDecoration(
          counterText: '',
          prefixIcon: Icon(icon, size: 15, color: AppColors.textTertiary),
          hintText: tr(hint),
          hintStyle:
          GoogleFonts.inter(color: AppColors.textDisabled, fontSize: 12),
          border: InputBorder.none,
          contentPadding:
          const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      ),
    );
  }
}
