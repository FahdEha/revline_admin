import 'package:flutter/widgets.dart';
import 'package:lucide_icons/lucide_icons.dart';

import '../data/models/models.dart';

abstract final class AppInfo {
  static const name = 'Revline';
  static const product = 'Driven by Precision';
  static const domain = 'admin.revline.com';
  static const supportEmail = 'revline.console@gmail.com';
  static const currency = 'EGP';
  static const trialDays = 3;
}

class NavItem {
  const NavItem({
    required this.label,
    required this.path,
    required this.icon,
    this.badge,
    this.hint,
  });

  final String label;
  final String path;
  final IconData icon;
  final String? badge;
  final String? hint;

  String get id => path.split('/').last;
}

class NavGroup {
  const NavGroup(this.title, this.items);
  final String title;
  final List<NavItem> items;
}

/// The single source of truth for the sidebar, the command palette and the
/// breadcrumb. Adding a page means adding one entry here and one route.
const navGroups = <NavGroup>[
  NavGroup('Overview', [
    NavItem(label: 'Dashboard', path: '/app/dashboard', icon: LucideIcons.layoutDashboard, hint: 'KPIs, revenue, activity'),
    NavItem(label: 'Live status', path: '/app/live', icon: LucideIcons.activity, hint: 'Kanban board'),
  ]),
  NavGroup('Operations', [
    NavItem(label: 'Appointments', path: '/app/appointments', icon: LucideIcons.calendarClock, hint: 'Approve, reschedule'),
    NavItem(label: 'Customers', path: '/app/customers', icon: LucideIcons.users, hint: 'Directory & loyalty'),
    NavItem(label: 'Vehicles', path: '/app/vehicles', icon: LucideIcons.car, hint: 'Fleet & status'),
    NavItem(label: 'Job orders', path: '/app/job-orders', icon: LucideIcons.clipboardList, hint: 'Work in progress'),
    NavItem(label: 'Inventory', path: '/app/inventory', icon: LucideIcons.package, hint: 'Parts & stock'),
    NavItem(label: 'Suppliers', path: '/app/suppliers', icon: LucideIcons.truck, hint: 'Vendors & payments'),
    NavItem(label: 'Staff', path: '/app/staff', icon: LucideIcons.userCog, hint: 'Team, payroll & access'),
  ]),
  NavGroup('Revenue', [
    NavItem(label: 'Invoices', path: '/app/invoices', icon: LucideIcons.receipt, hint: 'Billing & VAT'),
    NavItem(label: 'Expenses', path: '/app/expenses', icon: LucideIcons.wallet, hint: 'Costs & payables'),
    NavItem(label: 'Loyalty', path: '/app/loyalty', icon: LucideIcons.gift, hint: 'Points engine'),
    NavItem(label: 'Notifications', path: '/app/notifications', icon: LucideIcons.bell, hint: 'Push & SMS'),
  ]),
  NavGroup('Intelligence', [
    NavItem(label: 'Reports', path: '/app/reports', icon: LucideIcons.barChart3, hint: 'Exports & analytics'),
  ]),
  NavGroup('Account', [
    NavItem(label: 'Subscription', path: '/app/subscription', icon: LucideIcons.creditCard, hint: 'Plans & billing'),
    NavItem(label: 'Service code', path: '/app/code', icon: LucideIcons.qrCode, hint: 'Customer connect'),
    NavItem(label: 'Branches', path: '/app/branches', icon: LucideIcons.building2, hint: 'Locations'),
    NavItem(label: 'Settings', path: '/app/settings', icon: LucideIcons.settings, hint: 'Workspace'),
  ]),
];

final allNavItems = [for (final g in navGroups) ...g.items];

NavItem? navItemForPath(String path) {
  for (final item in allNavItems) {
    if (path == item.path || path.startsWith('${item.path}/')) return item;
  }
  return null;
}

/// Message templates offered by the notification composer.
const notificationTemplates = <String, String>{
  'Service reminder': 'Your {vehicle} is {km} km from its next scheduled service. Book a slot in the app.',
  'Ready for pickup': 'Good news — {plate} has passed final quality control and is ready at {branch}.',
  'Appointment confirmed': 'Your appointment is confirmed for {date} at {time} with {technician}.',
  'Invoice due': 'Invoice {number} for {amount} is due on {date}. Pay instantly from the app.',
  'Seasonal offer': '{offer} — valid until {date}. Tap to book.',
};

const serviceCatalogue = [
  'Full periodic service',
  'Oil & filter change',
  'Brake pads + discs',
  'AC recharge & cabin filter',
  'Suspension inspection',
  'Transmission service',
  'Timing belt replacement',
  'Wheel alignment & balancing',
  'Battery replacement',
  'Turbo diagnostics',
  'Coolant flush',
  'Full detailing & ceramic coat',
];
