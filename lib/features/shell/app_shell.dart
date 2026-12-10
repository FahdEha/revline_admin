import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../shared/widgets/command_palette.dart';
import '../../data/models/finance_models.dart';
import '../../providers/finance_providers.dart';
import '../../providers/provider1.dart' as branch_scope;
import '../staff/staff_sign_in_overlay.dart';
import '../scanner/barcode_scanner.dart';
import '../scanner/product_action_wizard.dart' show handleScannedBarcode, ScanContext;
import '../scanner/scanner_links.dart';
import '../inventory/inventory_page.dart' show showAddProduct, showInventoryStockDialog, showInventoryProductDetail;

import '../../core/theme/app_colors.dart';
import '../../providers/providers.dart';
import '../../providers/subscription_gate.dart';
import 'subscription_lock_view.dart';
import '../../shared/animations/gradient_blobs.dart';
import '../../shared/widgets/sidebar.dart';
import '../../shared/widgets/topbar.dart';

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final paletteOpen = ref.watch(shellProvider).paletteOpen;
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 980;

    // Abonelik kilidi: deneme bitti / ücretli abonelik süresi + 3 gün doldu →
    // sadece /app/subscription açık, diğer tüm sayfaların yerine kilit ekranı gelir.
    final gate = ref.watch(subscriptionGateProvider);
    final blocked = !SubscriptionGate.isOpenPath(location);
    final Widget body;
    if (blocked && gate.isLocked) {
      body = SubscriptionLockView(gate: gate);
    } else if (blocked && gate.isChecking) {
      body = const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
    } else {
      body = child;
    }

    // Personel erişimi (uygulama katmanı): sahip modunda her şey açık; personel modunda yalnızca
    // verilen izinlerin sayfaları. Veritabanı kuralları değiştirilmedi (bkz. STAFF_ACCESS_NOTES.md).
    final session = ref.watch(staffSessionProvider);
    final scope = ref.watch(accessScopeProvider);
    final staffMode = session.staffId != null;
    final staffLoaded = !staffMode || ref.watch(staffListProvider).hasValue || ref.watch(staffListProvider).hasError;
    final resolving = !session.loaded || (staffMode && !staffLoaded);
    final forcedSignIn = !resolving && scope.locked;
    final signInOpen = ref.watch(staffSignInOpenProvider) || forcedSignIn;
    final Widget guarded;
    if (resolving) {
      guarded = const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
    } else if (!scope.canRoute(location)) {
      guarded = const NoAccessPage();
    } else {
      guarded = body;
    }
    if (staffMode && !resolving && !scope.locked) _enforceBranch(ref, scope);

    // Global barkod okuyucu: yalnızca sayfa erişilebilirken (kilit / giriş / komut paleti yokken).
    // Sihirbaz, Inventory'nin MEVCUT diyaloglarını bu bağlantılar üzerinden açar.
    ScannerLinks.install(addProduct: showAddProduct, stockDialog: showInventoryStockDialog, productDetail: showInventoryProductDetail);
    final scanReady = !resolving && !signInOpen && !paletteOpen && !(blocked && gate.isLocked) && scope.canRoute(location);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => ref.read(shellProvider.notifier).togglePalette(),
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => ref.read(shellProvider.notifier).togglePalette(),
        const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () => ref.read(shellProvider.notifier).toggleSidebar(),
      },
      child: Focus(
        autofocus: true,
        child: BarcodeScannerHost(
          child: BarcodeScanScope(
            enabled: scanReady,
            onScan: (code) => handleScannedBarcode(context, ref, code, ScanContext.fromLocation(location)),
            child: Scaffold(
          backgroundColor: AppColors.voidBlack,
          body: Stack(
            children: [
              // ambient light behind everything, very low opacity
              const Positioned.fill(
                child: IgnorePointer(child: GradientBlobs(opacity: 0.055, blur: 140)),
              ),
              Row(
                children: [
                  if (!compact) ...[
                    Sidebar(location: location),
                    Container(width: 1, color: AppColors.hairline),
                  ],
                  Expanded(
                    child: Column(
                      children: [
                        ClipRect(
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: IgnorePointer(
                                  child: Image.asset(
                                    'assets/images/topbar_bg.jpeg',
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              Column(
                                children: [
                                  TopBar(location: location),
                                  const SubscriptionBanner(),
                                  const StaffModeBar(),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Expanded(child: guarded),
                      ],
                    ),
                  ),
                ],
              ),
              if (paletteOpen && !forcedSignIn) const CommandPalette(),
              if (signInOpen && !resolving) Positioned.fill(child: StaffSignInOverlay(forced: forcedSignIn, location: location)),
            ],
          ),
        ),
          ),
        ),
      ),
    );
  }

  /// Personel modunda aktif şube izinli değilse ilk izinli şubeye geçer (ana şube öncelikli).
  void _enforceBranch(WidgetRef ref, AccessScope scope) {
    final current = branchKeyFor(ref.read(branch_scope.activeBranchIdProvider));
    if (scope.canBranch(current)) return;
    final branches = ref.read(branch_scope.branchesProvider).asData?.value;
    if (branches == null) return;
    final keys = [kMainBranchKey, for (final b in branches) if (!b.isCenter) b.id];
    final next = allowedBranchFallback(scope, current, keys);
    if (next == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(branch_scope.activeBranchIdProvider.notifier).state = next == kMainBranchKey ? null : next;
    });
  }
}

/// Standard page container: consistent padding and scroll behaviour.
class PageBody extends StatelessWidget {
  const PageBody({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(26, 24, 26, 40),
    this.scrollable = true,
    this.maxWidth = 1560,
  });

  final Widget child;
  final EdgeInsets padding;
  final bool scrollable;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final content = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Padding(padding: padding, child: child),
    );

    if (!scrollable) return Align(alignment: AlignmentDirectional.topStart, child: content);

    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Align(alignment: AlignmentDirectional.topStart, child: content),
    );
  }
}