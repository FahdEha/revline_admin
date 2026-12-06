import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/core/theme/app_theme.dart';
import 'package:revline_admin/features/appointments/appointments_page.dart';
import 'package:revline_admin/features/auth/login_page.dart';
import 'package:revline_admin/features/auth/register_page.dart';
import 'package:revline_admin/features/branches/branches_page.dart';
import 'package:revline_admin/features/code/center_code_page.dart';
import 'package:revline_admin/features/customers/customers_page.dart';
import 'package:revline_admin/features/dashboard/dashboard_page.dart';
import 'package:revline_admin/features/inventory/inventory_page.dart';
import 'package:revline_admin/features/invoices/invoices_page.dart';
import 'package:revline_admin/features/job_orders/job_orders_page.dart';
import 'package:revline_admin/features/landing/landing_page.dart';
import 'package:revline_admin/features/live_status/live_status_page.dart';
import 'package:revline_admin/features/loyalty/loyalty_page.dart';
import 'package:revline_admin/features/notifications/notifications_page.dart';
import 'package:revline_admin/features/reports/reports_page.dart';
import 'package:revline_admin/features/settings/settings_page.dart';
import 'package:revline_admin/features/shell/app_shell.dart';
import 'package:revline_admin/features/subscription/subscription_page.dart';
import 'package:revline_admin/features/suppliers/suppliers_page.dart';
import 'package:revline_admin/features/vehicles/vehicles_page.dart';

final _pages = <String, Widget>{
  'landing': const LandingPage(),
  'login': const LoginPage(),
  'register': const RegisterPage(),
  'dashboard': const DashboardPage(),
  'live': const LiveStatusPage(),
  'appointments': const AppointmentsPage(),
  'customers': const CustomersPage(),
  'vehicles': const VehiclesPage(),
  'job-orders': const JobOrdersPage(),
  'inventory': const InventoryPage(),
  'suppliers': const SuppliersPage(),
  'invoices': const InvoicesPage(),
  'loyalty': const LoyaltyPage(),
  'notifications': const NotificationsPage(),
  'reports': const ReportsPage(),
  'subscription': const SubscriptionPage(),
  'code': const CenterCodePage(),
  'branches': const BranchesPage(),
  'settings': const SettingsPage(),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final entry in _pages.entries) {
    testWidgets('page ${entry.key} renders', (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final errors = <String>[];
      final previous = FlutterError.onError;
      FlutterError.onError = (details) => errors.add(details.exceptionAsString());

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.build(),
            home: AppShell(location: '/app/${entry.key}', child: entry.value),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));

      FlutterError.onError = previous;
      expect(errors, isEmpty, reason: '${entry.key}: ${errors.join('\n')}');
    });
  }
}
