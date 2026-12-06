
import '../../core/theme/app_colors.dart';

/* ==========================================================================
 * Shared enums
 * ======================================================================== */

enum AppointmentStatus { pending, confirmed, completed, cancelled }

enum VehicleStatus { inService, onRoad, ready, awaitingParts }

enum InvoiceStatus { paid, pending, overdue, draft }

enum JobStage { received, diagnosis, repairing, washing, ready }

enum PlanTier { standard, premium, enterprise }

enum BillingPeriod { monthly, yearly }

enum PaymentMethod { card, bankTransfer, instaPay, vodafoneCash }

enum SubscriptionStatus { trial, active, grace, restricted, codeDisabled, frozen, cancelled }

enum StaffRole { superAdmin, manager, receptionist, technician }

enum CampaignStatus { active, scheduled, paused, completed }

extension ToneX on Object {
  StatusTone get tone {
    if (this is AppointmentStatus) {
      return switch (this as AppointmentStatus) {
        AppointmentStatus.pending => StatusTone.warning,
        AppointmentStatus.confirmed => StatusTone.info,
        AppointmentStatus.completed => StatusTone.positive,
        AppointmentStatus.cancelled => StatusTone.danger,
      };
    }
    if (this is VehicleStatus) {
      return switch (this as VehicleStatus) {
        VehicleStatus.inService => StatusTone.accent,
        VehicleStatus.onRoad => StatusTone.info,
        VehicleStatus.ready => StatusTone.positive,
        VehicleStatus.awaitingParts => StatusTone.warning,
      };
    }
    if (this is InvoiceStatus) {
      return switch (this as InvoiceStatus) {
        InvoiceStatus.paid => StatusTone.positive,
        InvoiceStatus.pending => StatusTone.warning,
        InvoiceStatus.overdue => StatusTone.danger,
        InvoiceStatus.draft => StatusTone.neutral,
      };
    }
    if (this is SubscriptionStatus) {
      return switch (this as SubscriptionStatus) {
        SubscriptionStatus.trial => StatusTone.accent,
        SubscriptionStatus.active => StatusTone.positive,
        SubscriptionStatus.grace => StatusTone.warning,
        SubscriptionStatus.restricted => StatusTone.warning,
        SubscriptionStatus.codeDisabled => StatusTone.danger,
        SubscriptionStatus.frozen => StatusTone.danger,
        SubscriptionStatus.cancelled => StatusTone.neutral,
      };
    }
    return StatusTone.neutral;
  }

  String get label {
    final n = toString().split('.').last;
    final spaced = n.replaceAllMapped(RegExp(r'([A-Z])'), (m) => ' ${m[1]}').trim();
    return spaced[0].toUpperCase() + spaced.substring(1);
  }
}

/* ==========================================================================
 * Customer
 * ======================================================================== */

class Customer {
  const Customer({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.joinedAt,
    required this.vehicleCount,
    required this.totalSpend,
    required this.points,
    required this.tier,
    required this.lastVisit,
    required this.visits,
    this.notes = '',
  });

  final String id;
  final String name;
  final String phone;
  final String email;
  final DateTime joinedAt;
  final int vehicleCount;
  final num totalSpend;
  final int points;
  final String tier; // Bronze · Silver · Gold · Platinum
  final DateTime lastVisit;
  final int visits;
  final String notes;

  double get loyaltyProgress => switch (tier) {
        'Platinum' => 1,
        'Gold' => (points % 4000) / 4000,
        'Silver' => (points % 2500) / 2500,
        _ => (points % 1200) / 1200,
      };

  Customer copyWith({int? points, String? tier, int? visits, num? totalSpend, DateTime? lastVisit}) => Customer(
        id: id,
        name: name,
        phone: phone,
        email: email,
        joinedAt: joinedAt,
        vehicleCount: vehicleCount,
        totalSpend: totalSpend ?? this.totalSpend,
        points: points ?? this.points,
        tier: tier ?? this.tier,
        lastVisit: lastVisit ?? this.lastVisit,
        visits: visits ?? this.visits,
        notes: notes,
      );
}

/* ==========================================================================
 * Vehicle
 * ======================================================================== */

class Vehicle {
  const Vehicle({
    required this.id,
    required this.ownerId,
    required this.ownerName,
    required this.make,
    required this.model,
    required this.year,
    required this.plate,
    required this.color,
    required this.mileage,
    required this.status,
    required this.technician,
    required this.branch,
    required this.lastService,
    required this.nextServiceKm,
    this.vin = '',
  });

  final String id;
  final String ownerId;
  final String ownerName;
  final String make;
  final String model;
  final int year;
  final String plate; // Egyptian style: ABC 1234
  final String color;
  final int mileage;
  final VehicleStatus status;
  final String technician;
  final String branch;
  final DateTime lastService;
  final int nextServiceKm;
  final String vin;

  String get title => '$make $model';
  double get serviceProgress => (mileage / nextServiceKm).clamp(0, 1);
  String get initialsPlate => plate;
}

/* ==========================================================================
 * Appointment
 * ======================================================================== */

class Appointment {
  const Appointment({
    required this.id,
    required this.customerId,
    required this.customerName,
    required this.vehicleId,
    required this.vehicleLabel,
    required this.plate,
    required this.service,
    required this.start,
    required this.durationMinutes,
    required this.status,
    required this.technician,
    required this.branch,
    required this.price,
    this.notes = '',
  });

  final String id;
  final String customerId;
  final String customerName;
  final String vehicleId;
  final String vehicleLabel;
  final String plate;
  final String service;
  final DateTime start;
  final int durationMinutes;
  final AppointmentStatus status;
  final String technician;
  final String branch;
  final num price;
  final String notes;

  DateTime get end => start.add(Duration(minutes: durationMinutes));

  Appointment copyWith({AppointmentStatus? status}) => Appointment(
        id: id,
        customerId: customerId,
        customerName: customerName,
        vehicleId: vehicleId,
        vehicleLabel: vehicleLabel,
        plate: plate,
        service: service,
        start: start,
        durationMinutes: durationMinutes,
        status: status ?? this.status,
        technician: technician,
        branch: branch,
        price: price,
        notes: notes,
      );
}

/* ==========================================================================
 * Job order / live stage
 * ======================================================================== */

class PartLine {
  const PartLine(this.name, this.qty, this.unitPrice, {this.supplied = true});

  final String name;
  final int qty;
  final num unitPrice;
  final bool supplied;

  num get total => qty * unitPrice;
}

class JobOrder {
  const JobOrder({
    required this.id,
    required this.code,
    required this.vehicleId,
    required this.plate,
    required this.vehicleLabel,
    required this.customerName,
    required this.stage,
    required this.technician,
    required this.openedAt,
    required this.estimateHours,
    required this.elapsedMinutes,
    required this.parts,
    required this.branch,
    this.priority = false,
  });

  final String id;
  final String code; // JO-2481
  final String vehicleId;
  final String plate;
  final String vehicleLabel;
  final String customerName;
  final JobStage stage;
  final String technician;
  final DateTime openedAt;
  final double estimateHours;
  final int elapsedMinutes;
  final List<PartLine> parts;
  final String branch;
  final bool priority;

  double get progress => (elapsedMinutes / (estimateHours * 60)).clamp(0, 1);
  num get partsTotal => parts.fold<num>(0, (a, p) => a + p.total);

  JobOrder copyWith({JobStage? stage, String? technician, int? elapsedMinutes}) => JobOrder(
        id: id,
        code: code,
        vehicleId: vehicleId,
        plate: plate,
        vehicleLabel: vehicleLabel,
        customerName: customerName,
        stage: stage ?? this.stage,
        technician: technician ?? this.technician,
        openedAt: openedAt,
        estimateHours: estimateHours,
        elapsedMinutes: elapsedMinutes ?? this.elapsedMinutes,
        parts: parts,
        branch: branch,
        priority: priority,
      );
}

/* ==========================================================================
 * Invoice
 * ======================================================================== */

class InvoiceLine {
  const InvoiceLine(this.description, this.qty, this.unitPrice);

  final String description;
  final int qty;
  final num unitPrice;
  num get total => qty * unitPrice;
}

class Invoice {
  const Invoice({
    required this.id,
    required this.number,
    required this.customerId,
    required this.customerName,
    required this.plate,
    required this.issuedAt,
    required this.dueAt,
    required this.status,
    required this.lines,
    required this.branch,
    this.taxRate = 0.14,
    this.discount = 0,
  });

  final String id;
  final String number; // INV-2026-0142
  final String customerId;
  final String customerName;
  final String plate;
  final DateTime issuedAt;
  final DateTime dueAt;
  final InvoiceStatus status;
  final List<InvoiceLine> lines;
  final String branch;
  final double taxRate;
  final num discount;

  num get subtotal => lines.fold<num>(0, (a, l) => a + l.total);
  num get tax => (subtotal - discount) * taxRate;
  num get total => subtotal - discount + tax;

  Invoice copyWith({InvoiceStatus? status}) => Invoice(
        id: id,
        number: number,
        customerId: customerId,
        customerName: customerName,
        plate: plate,
        issuedAt: issuedAt,
        dueAt: dueAt,
        status: status ?? this.status,
        lines: lines,
        branch: branch,
        taxRate: taxRate,
        discount: discount,
      );
}

/* ==========================================================================
 * Inventory + suppliers
 * ======================================================================== */

class InventoryItem {
  const InventoryItem({
    required this.id,
    required this.sku,
    required this.name,
    required this.category,
    required this.brand,
    required this.stock,
    required this.reorderAt,
    required this.unitPrice,
    required this.supplierId,
    required this.supplierName,
    required this.branch,
  });

  final String id;
  final String sku;
  final String name;
  final String category;
  final String brand;
  final int stock;
  final int reorderAt;
  final num unitPrice;
  final String supplierId;
  final String supplierName;
  final String branch;

  bool get lowStock => stock <= reorderAt;
  double get fill => (stock / (reorderAt * 3)).clamp(0, 1);
  num get value => stock * unitPrice;
}

class Supplier {
  const Supplier({
    required this.id,
    required this.name,
    required this.contactName,
    required this.phone,
    required this.email,
    required this.category,
    required this.outstanding,
    required this.rating,
    required this.leadTimeDays,
    required this.lastOrder,
    required this.products,
    required this.paymentHistory,
    this.city = 'Alexandria',
  });

  final String id;
  final String name;
  final String contactName;
  final String phone;
  final String email;
  final String category;
  final num outstanding;
  final double rating;
  final int leadTimeDays;
  final DateTime lastOrder;
  final List<String> products;
  final List<SupplierPayment> paymentHistory;
  final String city;
}

class SupplierPayment {
  const SupplierPayment(this.date, this.amount, this.status);

  final DateTime date;
  final num amount;
  final InvoiceStatus status;
}

/* ==========================================================================
 * Branch
 * ======================================================================== */

class Branch {
  const Branch({
    required this.id,
    required this.name,
    required this.code,
    required this.address,
    required this.city,
    required this.phone,
    required this.manager,
    required this.technicians,
    required this.bays,
    required this.monthRevenue,
    required this.monthJobs,
    required this.utilisation,
    this.open = true,
  });

  final String id;
  final String name;
  final String code;
  final String address;
  final String city;
  final String phone;
  final String manager;
  final int technicians;
  final int bays;
  final num monthRevenue;
  final int monthJobs;
  final double utilisation;
  final bool open;
}

/* ==========================================================================
 * Subscription
 * ======================================================================== */

class SubscriptionPlan {
  const SubscriptionPlan({
    required this.tier,
    required this.name,
    required this.tagline,
    required this.monthly,
    required this.yearly,
    required this.features,
    required this.appIdentity,
    this.highlight = false,
    this.customFeatures = const [],
  });

  final PlanTier tier;
  final String name;
  final String tagline;
  final num monthly;
  final num yearly;
  final List<String> features;
  final String appIdentity;
  final bool highlight;
  final List<String> customFeatures;

  num priceFor(BillingPeriod p) => p == BillingPeriod.monthly ? monthly : yearly;
  int get yearlySaving => (monthly * 12 - yearly).round();
}

class BillingRecord {
  const BillingRecord({
    required this.id,
    required this.date,
    required this.amount,
    required this.plan,
    required this.period,
    required this.method,
    required this.paid,
    this.invoiceNumber = '',
  });

  final String id;
  final DateTime date;
  final num amount;
  final String plan;
  final BillingPeriod period;
  final PaymentMethod method;
  final bool paid;
  final String invoiceNumber;
}

class PaymentCard {
  const PaymentCard({
    required this.brand,
    required this.last4,
    required this.expiry,
    required this.primary,
  });

  final String brand;
  final String last4;
  final String expiry;
  final bool primary;
}

class CenterSubscription {
  const CenterSubscription({
    required this.centerName,
    required this.ownerName,
    required this.centerCode,
    required this.plan,
    required this.period,
    required this.status,
    required this.startedAt,
    required this.renewsAt,
    required this.trialEndsAt,
    required this.autoRenew,
    required this.card,
    required this.seats,
    required this.branches,
    required this.customers,
    required this.vehicles,
    required this.codeActive,
    required this.paymentHealthy,
    this.cancelledAt,
    this.email = '',
    this.phone = '',
  });

  final String centerName;
  final String ownerName;
  final String centerCode;
  final PlanTier plan;
  final BillingPeriod period;
  final SubscriptionStatus status;
  final DateTime startedAt;
  final DateTime renewsAt;
  final DateTime trialEndsAt;
  final bool autoRenew;
  final PaymentCard? card;
  final int seats;
  final int branches;
  final int customers;
  final int vehicles;
  final bool codeActive;
  final bool paymentHealthy;
  final DateTime? cancelledAt;
  final String email;
  final String phone;

  int get daysLeft {
    final end = status == SubscriptionStatus.trial ? trialEndsAt : renewsAt;
    return end.difference(DateTime.now()).inDays.clamp(0, 400);
  }

  int get trialDay => 14 - trialEndsAt.difference(DateTime.now()).inDays.clamp(0, 14);

  CenterSubscription copyWith({
    PlanTier? plan,
    BillingPeriod? period,
    SubscriptionStatus? status,
    bool? autoRenew,
    bool? codeActive,
    DateTime? renewsAt,
    DateTime? trialEndsAt,
    PaymentCard? card,
    DateTime? cancelledAt,
    int? customers,
    int? vehicles,
    int? branches,
  }) =>
      CenterSubscription(
        centerName: centerName,
        ownerName: ownerName,
        centerCode: centerCode,
        plan: plan ?? this.plan,
        period: period ?? this.period,
        status: status ?? this.status,
        startedAt: startedAt,
        renewsAt: renewsAt ?? this.renewsAt,
        trialEndsAt: trialEndsAt ?? this.trialEndsAt,
        autoRenew: autoRenew ?? this.autoRenew,
        card: card ?? this.card,
        seats: seats,
        branches: branches ?? this.branches,
        customers: customers ?? this.customers,
        vehicles: vehicles ?? this.vehicles,
        codeActive: codeActive ?? this.codeActive,
        paymentHealthy: paymentHealthy,
        cancelledAt: cancelledAt ?? this.cancelledAt,
        email: email,
        phone: phone,
      );
}

/* ==========================================================================
 * Staff
 * ======================================================================== */

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    required this.branch,
    required this.active,
    required this.lastSeen,
    required this.jobsThisMonth,
    this.rating = 4.6,
  });

  final String id;
  final String name;
  final String email;
  final String phone;
  final StaffRole role;
  final String branch;
  final bool active;
  final DateTime lastSeen;
  final int jobsThisMonth;
  final double rating;
}

/* ==========================================================================
 * Growth: campaigns, loyalty, notifications
 * ======================================================================== */

class Campaign {
  const Campaign({
    required this.id,
    required this.name,
    required this.channel,
    required this.status,
    required this.audience,
    required this.sent,
    required this.opened,
    required this.converted,
    required this.revenue,
    required this.startsAt,
    required this.endsAt,
    this.description = '',
    this.budget = 0,
  });

  final String id;
  final String name;
  final String channel; // Push · SMS · WhatsApp · Email
  final CampaignStatus status;
  final int audience;
  final int sent;
  final int opened;
  final int converted;
  final num revenue;
  final DateTime startsAt;
  final DateTime endsAt;
  final String description;
  final num budget;

  double get openRate => sent == 0 ? 0 : opened / sent;
  double get conversionRate => sent == 0 ? 0 : converted / sent;
  double get roi => budget == 0 ? 0 : (revenue - budget) / budget;
}

class AppNotification {
  const AppNotification({
    required this.id,
    required this.title,
    required this.body,
    required this.channel,
    required this.audience,
    required this.sentAt,
    required this.delivered,
    required this.opened,
    this.template = '',
  });

  final String id;
  final String title;
  final String body;
  final String channel;
  final String audience;
  final DateTime sentAt;
  final int delivered;
  final int opened;
  final String template;
}

class LoyaltyRule {
  const LoyaltyRule({required this.label, required this.description, required this.egpPerPoint, required this.value, this.enabled = true});

  final String label;
  final String description;
  final double egpPerPoint;
  final int value;
  final bool enabled;

  LoyaltyRule copyWith({int? value, bool? enabled}) =>
      LoyaltyRule(label: label, description: description, egpPerPoint: egpPerPoint, value: value ?? this.value, enabled: enabled ?? this.enabled);
}

/* ==========================================================================
 * Charts / reports
 * ======================================================================== */

class MonthPoint {
  const MonthPoint(this.label, this.value, {this.secondary = 0});

  final String label;
  final double value;
  final double secondary;
}

class Kpi {
  const Kpi({
    required this.label,
    required this.value,
    required this.delta,
    required this.suffix,
    this.unit,
    this.inverse = false,
  });

  final String label;
  final num value;
  final double delta;
  final String? unit;
  final String suffix;
  final bool inverse;
}
