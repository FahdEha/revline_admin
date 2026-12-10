import 'package:firebase_auth/firebase_auth.dart';
import 'registration_flow.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/appointments/appointments_page.dart';
import '../../features/auth/login_page.dart';
import '../../features/auth/register_page.dart';
import '../../features/branches/branches_page.dart';
import '../../features/code/center_code_page.dart';
import '../../features/customers/customers_page.dart';
import '../../features/dashboard/dashboard_page.dart';
import '../../features/expenses/expenses_page.dart';
import '../../features/inventory/inventory_page.dart';
import '../../features/invoices/invoices_page.dart';
import '../../features/job_orders/job_orders_page.dart';
import '../../features/live_status/live_status_page.dart';
import '../../features/loyalty/loyalty_page.dart';
import '../../features/notifications/notifications_page.dart';
import '../../features/reports/reports_page.dart';
import '../../features/settings/settings_page.dart';
import '../../features/shell/app_shell.dart';
import '../../features/staff/staff_page.dart';
import '../../features/subscription/subscription_page.dart';
import '../../features/subscription/checkout/payment_result_page.dart';
import '../../features/subscription/checkout/xpay_checkout_page.dart';
import '../../features/suppliers/suppliers_page.dart';
import '../../features/vehicles/vehicles_page.dart';
import '../animations.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../i18n/i18n.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// Auth durumunu GoRouter'ın dinleyebilmesi için Stream'e bağlıyoruz.
final _authStateProvider = StreamProvider<User?>((ref) {
  return FirebaseAuth.instance.authStateChanges();
});

/// Hafif sayfa geçişi: kısa fade + çok hafif yukarı kayma.
/// - Ölçekleme (scale) ve gereksiz ikinci fade kaldırıldı.
/// - Sayfa RepaintBoundary içinde: geçiş sırasında sayfa her karede yeniden
///   boyanmaz, tek katman olarak kompozitlenir.
CustomTransitionPage<T> premiumPage<T>({
  required LocalKey key,
  required Widget child,
  bool slide = true,
}) {
  return CustomTransitionPage<T>(
    key: key,
    child: RepaintBoundary(child: child),
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 160),
    transitionsBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(parent: animation, curve: Motion.out, reverseCurve: Motion.inCurve);
      final content = slide
          ? SlideTransition(
              position: Tween(begin: const Offset(0, 0.012), end: Offset.zero).animate(curved),
              child: child,
            )
          : child;
      return FadeTransition(opacity: curved, child: content);
    },
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  XPayReturn.capture();

  final refresh = ValueNotifier<int>(0);
  ref.onDispose(refresh.dispose);

  // Auth state değiştiğinde router'ı yenile
  ref.listen(_authStateProvider, (_, __) => refresh.value++);

  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/login',
    debugLogDiagnostics: false,
    refreshListenable: refresh,
    redirect: (context, state) {
      final authState = ref.read(_authStateProvider);

      // Riverpod 3+ uyumlu loading kontrolü
      if (authState.isLoading) return null;

      // Riverpod 3+ uyumlu veri okuma
      final signedIn = authState.asData?.value != null;
      final loc = state.matchedLocation;

      final inApp = loc.startsWith('/app');
      final inAuth = loc == '/login' || loc == '/register' || loc == '/';

      if (inApp && !signedIn) {
        return '/login?next=${Uri.encodeComponent(state.uri.toString())}';
      }
      // Kayıt tamamlandı, "deneme başladı" ekranı gösteriliyor: panele yönlendirme bekler.
      if (RegistrationFlow.pending && loc == '/register') {
        return null;
      }
      if (inAuth && signedIn) {
        return '/app/dashboard';
      }
      if (loc == '/') {
        return signedIn ? '/app/dashboard' : '/login';
      }

      // Returning from an XPay redirect (`?xpay_session=` before the hash): verify it.
      if (signedIn && loc != '/app/subscription/payment') {
        final sid = XPayReturn.takePending();
        if (sid != null) return '/app/subscription/payment?session_id=${Uri.encodeQueryComponent(sid)}';
      }

      return null;
    },
    errorBuilder: (context, state) => _NotFound(uri: state.uri.toString()),
    routes: [
      GoRoute(
        path: '/',
        redirect: (context, state) => '/login',
        pageBuilder: (context, state) => premiumPage(key: state.pageKey, child: const LoginPage(), slide: false),
      ),
      GoRoute(
        path: '/login',
        pageBuilder: (context, state) => premiumPage(
          key: state.pageKey,
          child: LoginPage(next: state.uri.queryParameters['next']),
          slide: false,
        ),
      ),
      GoRoute(
        path: '/register',
        pageBuilder: (context, state) => premiumPage(key: state.pageKey, child: const RegisterPage(), slide: false),
      ),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.uri.toString(), child: child),
        routes: [
          GoRoute(path: '/app/dashboard', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const DashboardPage())),
          GoRoute(path: '/app/live', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const LiveStatusPage())),
          GoRoute(path: '/app/appointments', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const AppointmentsPage())),
          GoRoute(path: '/app/customers', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const CustomersPage())),
          GoRoute(path: '/app/vehicles', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const VehiclesPage())),
          GoRoute(path: '/app/job-orders', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const JobOrdersPage())),
          GoRoute(path: '/app/inventory', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const InventoryPage())),
          GoRoute(path: '/app/suppliers', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const SuppliersPage())),
          GoRoute(path: '/app/invoices', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const InvoicesPage())),
          GoRoute(path: '/app/expenses', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const ExpensesPage())),
          GoRoute(path: '/app/staff', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: buildStaffPage(s))),
          GoRoute(path: '/app/loyalty', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const LoyaltyPage())),
          GoRoute(path: '/app/campaigns', redirect: (c, s) => '/app/notifications'),
          GoRoute(path: '/app/notifications', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const NotificationsPage())),
          GoRoute(path: '/app/reports', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const ReportsPage())),
          GoRoute(path: '/app/subscription', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const SubscriptionPage())),
          GoRoute(
            path: '/app/subscription/checkout',
            pageBuilder: (c, s) => premiumPage(
              key: s.pageKey,
              child: XPayCheckoutPage(
                plan: s.uri.queryParameters['plan'] ?? 'premium',
                method: s.uri.queryParameters['method'] ?? 'xpay',
                period: s.uri.queryParameters['period'] == 'yearly' ? 'yearly' : 'monthly',
              ),
            ),
          ),
          GoRoute(
            path: '/app/subscription/payment',
            pageBuilder: (c, s) => premiumPage(
              key: s.pageKey,
              child: XPayPaymentResultPage(sessionId: s.uri.queryParameters['session_id'] ?? ''),
            ),
          ),
          GoRoute(path: '/app/code', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const CenterCodePage())),
          GoRoute(path: '/app/branches', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const BranchesPage())),
          GoRoute(path: '/app/users', redirect: (c, s) => '/app/dashboard'),
          GoRoute(path: '/app/settings', pageBuilder: (c, s) => premiumPage(key: s.pageKey, child: const SettingsPage())),
        ],
      ),
    ],
  );
});

class _NotFound extends StatelessWidget {
  const _NotFound({required this.uri});

  final String uri;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.voidBlack,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('404', style: AppTextStyles.mega.copyWith(color: AppColors.textDisabled)),
            const SizedBox(height: 12),
            Text(uri, style: AppTextStyles.mono.copyWith(color: AppColors.textTertiary)),
          ],
        ),
      ),
    );
  }
}
