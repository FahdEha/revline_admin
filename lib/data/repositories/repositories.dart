import '../mock/mock_data.dart';
import '../models/models.dart';

/// In-memory mutable store.
///
/// One instance lives for the lifetime of the app (see `storeProvider`). Every
/// repository reads and writes through it, which is what lets a change made on
/// the Kanban board show up on the dashboard without a backend.
class DemoStore {
  DemoStore()
      : customers = List.of(MockData.customers),
        vehicles = List.of(MockData.vehicles),
        appointments = List.of(MockData.appointments),
        jobOrders = List.of(MockData.jobOrders),
        invoices = List.of(MockData.invoices),
        inventory = List.of(MockData.inventory),
        suppliers = List.of(MockData.suppliers),
        branches = List.of(MockData.branches),
        users = List.of(MockData.users),
        campaigns = List.of(MockData.campaigns),
        notifications = List.of(MockData.notifications),
        loyaltyRules = List.of(MockData.loyaltyRules),
        subscription = MockData.subscription;

  final List<Customer> customers;
  final List<Vehicle> vehicles;
  final List<Appointment> appointments;
  final List<JobOrder> jobOrders;
  final List<Invoice> invoices;
  final List<InventoryItem> inventory;
  final List<Supplier> suppliers;
  final List<Branch> branches;
  final List<AppUser> users;
  final List<Campaign> campaigns;
  final List<AppNotification> notifications;
  final List<LoyaltyRule> loyaltyRules;
  CenterSubscription subscription;
}

/// Simulated network latency so loading states are visible and honest.
const _latency = Duration(milliseconds: 220);

/* ==========================================================================
 * Auth
 * ======================================================================== */

class AuthRepository {
  /// Replace with `FirebaseAuth.instance.signInWithEmailAndPassword`.
  Future<String> signIn({required String email, required String password}) async {
    await Future<void>.delayed(_latency);
    if (email.trim().isEmpty || password.length < 4) {
      throw const AuthFailure('Enter your email and a password of at least 4 characters.');
    }
    return 'Karim El-Sayed';
  }

  Future<void> register({
    required String centerName,
    required String ownerName,
    required String phone,
    required String email,
    required String password,
    required int branches,
  }) async {
    await Future<void>.delayed(_latency);
  }

  Future<void> signOut() async => Future<void>.delayed(const Duration(milliseconds: 90));
}

class AuthFailure implements Exception {
  const AuthFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/* ==========================================================================
 * Subscription + billing
 * ======================================================================== */

class SubscriptionRepository {
  SubscriptionRepository(this._store);
  final DemoStore _store;

  CenterSubscription get current => _store.subscription;

  Future<CenterSubscription> fetch() async {
    await Future<void>.delayed(_latency);
    return _store.subscription;
  }

  Future<CenterSubscription> changePlan(PlanTier tier, BillingPeriod period) async {
    await Future<void>.delayed(const Duration(milliseconds: 420));
    _store.subscription = _store.subscription.copyWith(
      plan: tier,
      period: period,
      status: SubscriptionStatus.active,
      renewsAt: DateTime.now().add(period == BillingPeriod.monthly ? const Duration(days: 30) : const Duration(days: 365)),
    );
    return _store.subscription;
  }

  Future<CenterSubscription> setAutoRenew(bool value) async {
    _store.subscription = _store.subscription.copyWith(autoRenew: value);
    return _store.subscription;
  }

  Future<CenterSubscription> toggleCode(bool value) async {
    _store.subscription = _store.subscription.copyWith(codeActive: value);
    return _store.subscription;
  }

  Future<CenterSubscription> cancel() async {
    await Future<void>.delayed(_latency);
    _store.subscription = _store.subscription.copyWith(cancelledAt: DateTime.now());
    return _store.subscription;
  }

  List<BillingRecord> get history => MockData.billingHistory;
  List<SubscriptionPlan> get plans => MockData.plans;
}

/* ==========================================================================
 * Customers
 * ======================================================================== */

class CustomersRepository {
  CustomersRepository(this._store);
  final DemoStore _store;

  Future<List<Customer>> fetch() async {
    await Future<void>.delayed(_latency);
    return List.unmodifiable(_store.customers);
  }

  Future<Customer> adjustPoints(String id, int delta) async {
    final i = _store.customers.indexWhere((c) => c.id == id);
    final updated = _store.customers[i].copyWith(points: (_store.customers[i].points + delta).clamp(0, 99999));
    _store.customers[i] = updated;
    return updated;
  }
}

/* ==========================================================================
 * Vehicles
 * ======================================================================== */

class VehiclesRepository {
  VehiclesRepository(this._store);
  final DemoStore _store;

  Future<List<Vehicle>> fetch() async {
    await Future<void>.delayed(_latency);
    return List.unmodifiable(_store.vehicles);
  }
}

/* ==========================================================================
 * Appointments
 * ======================================================================== */

class AppointmentsRepository {
  AppointmentsRepository(this._store);
  final DemoStore _store;

  Future<List<Appointment>> fetch() async => List.unmodifiable(_store.appointments);

  Future<void> setStatus(String id, AppointmentStatus status) async {
    final i = _store.appointments.indexWhere((a) => a.id == id);
    if (i >= 0) _store.appointments[i] = _store.appointments[i].copyWith(status: status);
  }

  Future<void> create(Appointment appointment) async {
    _store.appointments.insert(0, appointment);
  }
}

/* ==========================================================================
 * Job orders (live board)
 * ======================================================================== */

class JobOrdersRepository {
  JobOrdersRepository(this._store);
  final DemoStore _store;

  Future<List<JobOrder>> fetch() async {
    await Future<void>.delayed(_latency);
    return List.unmodifiable(_store.jobOrders);
  }

  Future<void> move(String id, JobStage stage) async {
    final i = _store.jobOrders.indexWhere((j) => j.id == id);
    if (i >= 0) _store.jobOrders[i] = _store.jobOrders[i].copyWith(stage: stage);
  }

  Future<void> assign(String id, String technician) async {
    final i = _store.jobOrders.indexWhere((j) => j.id == id);
    if (i >= 0) _store.jobOrders[i] = _store.jobOrders[i].copyWith(technician: technician);
  }
}

/* ==========================================================================
 * Finance: invoices + reports
 * ======================================================================== */

class InvoicesRepository {
  InvoicesRepository(this._store);
  final DemoStore _store;

  Future<List<Invoice>> fetch() async {
    await Future<void>.delayed(_latency);
    return List.unmodifiable(_store.invoices);
  }

  Future<void> markPaid(String id) async {
    final i = _store.invoices.indexWhere((v) => v.id == id);
    if (i >= 0) _store.invoices[i] = _store.invoices[i].copyWith(status: InvoiceStatus.paid);
  }

  Future<void> create(Invoice invoice) async => _store.invoices.insert(0, invoice);
}

/* ==========================================================================
 * Inventory + suppliers
 * ======================================================================== */

class InventoryRepository {
  InventoryRepository(this._store);
  final DemoStore _store;

  Future<List<InventoryItem>> fetch() async => List.unmodifiable(_store.inventory);

  Future<void> restock(String id, int amount) async {
    final i = _store.inventory.indexWhere((s) => s.id == id);
    if (i < 0) return;
    final item = _store.inventory[i];
    _store.inventory[i] = InventoryItem(
      id: item.id,
      sku: item.sku,
      name: item.name,
      category: item.category,
      brand: item.brand,
      stock: item.stock + amount,
      reorderAt: item.reorderAt,
      unitPrice: item.unitPrice,
      supplierId: item.supplierId,
      supplierName: item.supplierName,
      branch: item.branch,
    );
  }
}

class SuppliersRepository {
  SuppliersRepository(this._store);
  final DemoStore _store;

  Future<List<Supplier>> fetch() async => List.unmodifiable(_store.suppliers);
}

/* ==========================================================================
 * Organisation: branches, staff
 * ======================================================================== */

class BranchesRepository {
  BranchesRepository(this._store);
  final DemoStore _store;

  Future<List<Branch>> fetch() async {
    await Future<void>.delayed(_latency);
    return List.unmodifiable(_store.branches);
  }

  Future<void> add(Branch branch) async => _store.branches.add(branch);

  Future<void> remove(String id) async => _store.branches.removeWhere((b) => b.id == id);
}

class UsersRepository {
  UsersRepository(this._store);
  final DemoStore _store;

  Future<List<AppUser>> fetch() async {
    await Future<void>.delayed(_latency);
    return List.unmodifiable(_store.users);
  }

  Future<void> setActive(String id, bool active) async {
    final i = _store.users.indexWhere((u) => u.id == id);
    if (i < 0) return;
    final u = _store.users[i];
    _store.users[i] = AppUser(
      id: u.id,
      name: u.name,
      email: u.email,
      phone: u.phone,
      role: u.role,
      branch: u.branch,
      active: active,
      lastSeen: u.lastSeen,
      jobsThisMonth: u.jobsThisMonth,
      rating: u.rating,
    );
  }
}

/* ==========================================================================
 * Growth: loyalty, campaigns, notifications
 * ======================================================================== */

class GrowthRepository {
  GrowthRepository(this._store);
  final DemoStore _store;

  Future<List<LoyaltyRule>> rules() async => List.unmodifiable(_store.loyaltyRules);
  Future<List<Campaign>> campaigns() async => List.unmodifiable(_store.campaigns);
  Future<List<AppNotification>> notifications() async => List.unmodifiable(_store.notifications);

  Future<void> addCampaign(Campaign c) async => _store.campaigns.insert(0, c);
  Future<void> toggleCampaign(String id) async {
    final i = _store.campaigns.indexWhere((c) => c.id == id);
    if (i < 0) return;
    final c = _store.campaigns[i];
    _store.campaigns[i] = Campaign(
      id: c.id,
      name: c.name,
      channel: c.channel,
      status: c.status == CampaignStatus.active ? CampaignStatus.paused : CampaignStatus.active,
      audience: c.audience,
      sent: c.sent,
      opened: c.opened,
      converted: c.converted,
      revenue: c.revenue,
      startsAt: c.startsAt,
      endsAt: c.endsAt,
      description: c.description,
      budget: c.budget,
    );
  }

  Future<void> sendNotification(AppNotification n) async => _store.notifications.insert(0, n);
  Future<void> updateRule(LoyaltyRule rule) async {
    final i = _store.loyaltyRules.indexWhere((r) => r.label == rule.label);
    if (i >= 0) _store.loyaltyRules[i] = rule;
  }
}
