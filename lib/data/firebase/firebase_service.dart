/* ============================================================================
 * FirebaseService — the only file that should need to change when you go live.
 * ============================================================================
 *
 * The app never talks to Firebase directly. Every screen consumes a repository
 * (see `lib/data/repositories/repositories.dart`) through a Riverpod provider.
 * To go live:
 *
 *   1. flutter pub add firebase_core firebase_auth cloud_firestore \
 *        firebase_messaging cloud_functions
 *   2. flutterfire configure
 *   3. Implement `initialize()` and call it from `main()` before runApp.
 *   4. Implement the methods below and swap the bodies of the `...Repository`
 *      classes to call them instead of `MockData`.
 *
 * Nothing else in the app changes.
 *
 * Suggested Firestore layout
 * --------------------------
 *   centers/{centerId}
 *      name, ownerName, phone, email, centerCode, plan, period,
 *      status, trialEndsAt, renewsAt, autoRenew, codeActive
 *      branches/{branchId}
 *      customers/{customerId}          (top-level alternative: centers/customers)
 *      vehicles/{vehicleId}
 *      appointments/{appointmentId}
 *      jobOrders/{jobOrderId}
 *      invoices/{invoiceId}
 *      inventory/{sku}
 *      suppliers/{supplierId}
 *      staff/{uid}
 *      campaigns/{campaignId}
 *      notifications/{notificationId}
 *      billing/{paymentId}
 *
 *   serviceCodes/{centerCode}  -> { centerId, active, subscriptionStatus }
 *      A customer app reads exactly one document to answer:
 *      "can this code connect right now?"
 *
 * Counters are denormalised onto the center document (customerCount,
 * vehicleCount) so the plan-usage widgets never need aggregation queries.
 * ========================================================================== */

import '../models/models.dart';

/// Result of validating a customer's service code in the mobile app.
class CodeValidation {
  const CodeValidation({required this.valid, this.reason, this.centerName, this.plan});

  final bool valid;
  final String? reason;
  final String? centerName;
  final PlanTier? plan;

  static const unavailable = CodeValidation(
    valid: false,
    reason: 'This service is currently unavailable',
  );
}

abstract final class FirebaseService {
  static bool get isConfigured => false;

  /// `Firebase.initializeApp(DefaultFirebaseOptions.currentPlatform)`
  static Future<void> initialize() async {
    // Intentionally empty — mock mode.
  }

  // ---- auth ---------------------------------------------------------------
  static Future<String> signIn(String email, String password) async {
    throw UnimplementedError('Connect Firebase Auth: signInWithEmailAndPassword');
  }

  static Future<void> registerCenter({
    required String centerName,
    required String ownerName,
    required String phone,
    required String email,
    required String password,
    required int branches,
  }) async {
    throw UnimplementedError('Connect Firebase Auth + create center document');
  }

  static Future<void> signOut() async {
    throw UnimplementedError('Connect Firebase Auth: signOut');
  }

  // ---- subscription -------------------------------------------------------
  // static Future<CenterSubscription> currentSubscription(String centerId) async {
  //   throw UnimplementedError('Read centers/{id}');
  // }

  static Future<void> changePlan(String centerId, PlanTier tier, BillingPeriod period) async {
    throw UnimplementedError('Call the changePlan Cloud Function (proration server-side)');
  }

  /// Server-side only — a client must never be trusted to unlock its own code.
  static Future<CodeValidation> validateServiceCode(String code) async {
    throw UnimplementedError('Callable function: validateServiceCode');
  }

  /// Payment intents are created server-side so card data never touches the web app.
  static Future<String> createPaymentIntent(String centerId, PlanTier tier, BillingPeriod period) async {
    throw UnimplementedError('Callable function: createPaymentIntent');
  }

  // ---- collections --------------------------------------------------------
  static Future<List<Customer>> customers(String centerId) async {
    throw UnimplementedError('Query centers/{id}/customers');
  }

  static Future<List<Vehicle>> vehicles(String centerId) async {
    throw UnimplementedError('Query centers/{id}/vehicles');
  }

  static Future<List<Appointment>> appointments(String centerId) async {
    throw UnimplementedError('Query centers/{id}/appointments ordered by start');
  }

  static Future<List<JobOrder>> jobOrders(String centerId) async {
    throw UnimplementedError('Query centers/{id}/jobOrders where stage != ready');
  }

  static Future<List<Invoice>> invoices(String centerId) async {
    throw UnimplementedError('Query centers/{id}/invoices ordered by issuedAt desc');
  }

  static Future<List<InventoryItem>> inventory(String centerId) async {
    throw UnimplementedError('Query centers/{id}/inventory');
  }

  // ---- realtime -----------------------------------------------------------
  /// Suggested: `snapshots()` on the jobOrders query to drive the Kanban board.
  static Stream<List<JobOrder>> watchJobOrders(String centerId) async* {
    throw UnimplementedError('Return a Firestore snapshot stream');
  }

  // ---- push ---------------------------------------------------------------
  static Future<void> sendPush({required String centerId, required String title, required String body, required String audience}) async {
    throw UnimplementedError('Callable function: sendPush (FCM multicast)');
  }

  static Future<void> registerDeviceToken(String token) async {
    throw UnimplementedError('Write to staff/{uid}/tokens');
  }
}
