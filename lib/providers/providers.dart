import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/models.dart';
import '../data/repositories/repositories.dart';

/* ==========================================================================
 * Infrastructure
 * ======================================================================== */

final storeProvider = Provider<DemoStore>((ref) => DemoStore());

final authRepositoryProvider = Provider((ref) => AuthRepository());
final subscriptionRepositoryProvider = Provider((ref) => SubscriptionRepository(ref.watch(storeProvider)));
final customersRepositoryProvider = Provider((ref) => CustomersRepository(ref.watch(storeProvider)));
final vehiclesRepositoryProvider = Provider((ref) => VehiclesRepository(ref.watch(storeProvider)));
final appointmentsRepositoryProvider = Provider((ref) => AppointmentsRepository(ref.watch(storeProvider)));
final jobOrdersRepositoryProvider = Provider((ref) => JobOrdersRepository(ref.watch(storeProvider)));
final invoicesRepositoryProvider = Provider((ref) => InvoicesRepository(ref.watch(storeProvider)));
final inventoryRepositoryProvider = Provider((ref) => InventoryRepository(ref.watch(storeProvider)));
final suppliersRepositoryProvider = Provider((ref) => SuppliersRepository(ref.watch(storeProvider)));
final branchesRepositoryProvider = Provider((ref) => BranchesRepository(ref.watch(storeProvider)));
final growthRepositoryProvider = Provider((ref) => GrowthRepository(ref.watch(storeProvider)));

/* ==========================================================================
 * Session
 * ======================================================================== */

class Session {
  const Session({this.signedIn = false, this.name = '', this.email = ''});

  final bool signedIn;
  final String name;
  final String email;

  Session copyWith({bool? signedIn, String? name, String? email}) =>
      Session(signedIn: signedIn ?? this.signedIn, name: name ?? this.name, email: email ?? this.email);
}

class SessionNotifier extends Notifier<Session> {
  @override
  Session build() => const Session();

  Future<void> signIn(String email, String password) async {
    final name = await ref.read(authRepositoryProvider).signIn(email: email, password: password);
    state = Session(signedIn: true, name: name, email: email);
  }

  void signOut() => state = const Session();

  /// Used after registration, when the account already exists.
  void signInAs({required String name, required String email}) =>
      state = Session(signedIn: true, name: name, email: email);
}

final sessionProvider = NotifierProvider<SessionNotifier, Session>(SessionNotifier.new);

/* ==========================================================================
 * Subscription — the heart of the product
 * ======================================================================== */

class SubscriptionNotifier extends Notifier<CenterSubscription> {
  @override
  CenterSubscription build() => ref.watch(subscriptionRepositoryProvider).current;

  SubscriptionRepository get _repo => ref.read(subscriptionRepositoryProvider);

  Future<void> changePlan(PlanTier tier, BillingPeriod period) async {
    state = await _repo.changePlan(tier, period);
  }

  Future<void> setAutoRenew(bool v) async => state = await _repo.setAutoRenew(v);
  Future<void> toggleCode(bool v) async => state = await _repo.toggleCode(v);
  Future<void> cancel() async => state = await _repo.cancel();

  /// Prorated upgrade maths shown in the change-plan sheet.
  num proratedCost(PlanTier target, BillingPeriod period) {
    final plan = planFor(target);
    final current = planFor(state.plan);
    final daysLeft = state.daysLeft;
    final ratio = (daysLeft / 30).clamp(0, 1);
    final diff = plan.priceFor(period) - current.priceFor(period);
    return (diff * ratio).clamp(0, double.infinity).round();
  }

  SubscriptionPlan planFor(PlanTier tier) =>
      _repo.plans.firstWhere((p) => p.tier == tier, orElse: () => _repo.plans.first);
}

final subscriptionProvider = NotifierProvider<SubscriptionNotifier, CenterSubscription>(SubscriptionNotifier.new);

final plansProvider = Provider<List<SubscriptionPlan>>((ref) => ref.watch(subscriptionRepositoryProvider).plans);
final billingHistoryProvider = Provider<List<BillingRecord>>((ref) => ref.watch(subscriptionRepositoryProvider).history);

/* ==========================================================================
 * Operations
 * ======================================================================== */

class CustomersNotifier extends Notifier<List<Customer>> {
  @override
  List<Customer> build() => ref.watch(storeProvider).customers;

  Future<void> adjustPoints(String id, int delta) async {
    await ref.read(customersRepositoryProvider).adjustPoints(id, delta);
    state = List.of(ref.read(storeProvider).customers);
  }
}

final customersProvider = NotifierProvider<CustomersNotifier, List<Customer>>(CustomersNotifier.new);

class VehiclesNotifier extends Notifier<List<Vehicle>> {
  @override
  List<Vehicle> build() => ref.watch(storeProvider).vehicles;
}

final vehiclesProvider = NotifierProvider<VehiclesNotifier, List<Vehicle>>(VehiclesNotifier.new);

class AppointmentsNotifier extends Notifier<List<Appointment>> {
  @override
  List<Appointment> build() => ref.watch(storeProvider).appointments;

  Future<void> setStatus(String id, AppointmentStatus status) async {
    await ref.read(appointmentsRepositoryProvider).setStatus(id, status);
    state = List.of(ref.read(storeProvider).appointments);
  }

  Future<void> add(Appointment a) async {
    await ref.read(appointmentsRepositoryProvider).create(a);
    state = List.of(ref.read(storeProvider).appointments);
  }
}

final appointmentsProvider = NotifierProvider<AppointmentsNotifier, List<Appointment>>(AppointmentsNotifier.new);

class JobOrdersNotifier extends Notifier<List<JobOrder>> {
  @override
  List<JobOrder> build() => ref.watch(storeProvider).jobOrders;

  Future<void> move(String id, JobStage stage) async {
    await ref.read(jobOrdersRepositoryProvider).move(id, stage);
    state = List.of(ref.read(storeProvider).jobOrders);
  }

  Future<void> assign(String id, String technician) async {
    await ref.read(jobOrdersRepositoryProvider).assign(id, technician);
    state = List.of(ref.read(storeProvider).jobOrders);
  }
}

final jobOrdersProvider = NotifierProvider<JobOrdersNotifier, List<JobOrder>>(JobOrdersNotifier.new);

class InvoicesNotifier extends Notifier<List<Invoice>> {
  @override
  List<Invoice> build() => ref.watch(storeProvider).invoices;

  Future<void> markPaid(String id) async {
    await ref.read(invoicesRepositoryProvider).markPaid(id);
    state = List.of(ref.read(storeProvider).invoices);
  }

  Future<void> add(Invoice invoice) async {
    await ref.read(invoicesRepositoryProvider).create(invoice);
    state = List.of(ref.read(storeProvider).invoices);
  }
}

final invoicesProvider = NotifierProvider<InvoicesNotifier, List<Invoice>>(InvoicesNotifier.new);

class InventoryNotifier extends Notifier<List<InventoryItem>> {
  @override
  List<InventoryItem> build() => ref.watch(storeProvider).inventory;

  Future<void> restock(String id, int amount) async {
    await ref.read(inventoryRepositoryProvider).restock(id, amount);
    state = List.of(ref.read(storeProvider).inventory);
  }
}

final inventoryProvider = NotifierProvider<InventoryNotifier, List<InventoryItem>>(InventoryNotifier.new);

final suppliersProvider = Provider<List<Supplier>>((ref) => ref.watch(storeProvider).suppliers);

/* ==========================================================================
 * Organisation
 * ======================================================================== */

class BranchesNotifier extends Notifier<List<Branch>> {
  @override
  List<Branch> build() => ref.watch(storeProvider).branches;

  Future<void> add(Branch b) async {
    await ref.read(branchesRepositoryProvider).add(b);
    state = List.of(ref.read(storeProvider).branches);
  }

  Future<void> remove(String id) async {
    await ref.read(branchesRepositoryProvider).remove(id);
    state = List.of(ref.read(storeProvider).branches);
  }
}

final branchesProvider = NotifierProvider<BranchesNotifier, List<Branch>>(BranchesNotifier.new);

/* ==========================================================================
 * Growth
 * ======================================================================== */

final loyaltyRulesProvider = Provider<List<LoyaltyRule>>((ref) => ref.watch(storeProvider).loyaltyRules);

class NotificationsNotifier extends Notifier<List<AppNotification>> {
  @override
  List<AppNotification> build() => ref.watch(storeProvider).notifications;

  Future<void> send(AppNotification n) async {
    await ref.read(growthRepositoryProvider).sendNotification(n);
    state = List.of(ref.read(storeProvider).notifications);
  }
}

final notificationsProvider = NotifierProvider<NotificationsNotifier, List<AppNotification>>(NotificationsNotifier.new);

/* ==========================================================================
 * UI shell state
 * ======================================================================== */

class ShellState {
  const ShellState({this.sidebarExpanded = true, this.paletteOpen = false});

  final bool sidebarExpanded;
  final bool paletteOpen;

  ShellState copyWith({bool? sidebarExpanded, bool? paletteOpen}) =>
      ShellState(sidebarExpanded: sidebarExpanded ?? this.sidebarExpanded, paletteOpen: paletteOpen ?? this.paletteOpen);
}

class ShellNotifier extends Notifier<ShellState> {
  @override
  ShellState build() => const ShellState();

  void toggleSidebar() => state = state.copyWith(sidebarExpanded: !state.sidebarExpanded);
  void setPalette(bool open) => state = state.copyWith(paletteOpen: open);
  void togglePalette() => state = state.copyWith(paletteOpen: !state.paletteOpen);
}

final shellProvider = NotifierProvider<ShellNotifier, ShellState>(ShellNotifier.new);

/// Live clock, ticking once a second for the topbar and the Kanban board.
class ClockNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final timer = Stream<DateTime>.periodic(const Duration(seconds: 1), (_) => DateTime.now());
    final sub = timer.listen((now) => state = now);
    ref.onDispose(sub.cancel);
    return DateTime.now();
  }
}

final clockProvider = NotifierProvider<ClockNotifier, DateTime>(ClockNotifier.new);
