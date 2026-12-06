import 'dart:math' as math;

import '../models/models.dart';

/// The demo dataset.
///
/// Everything is generated from a fixed seed, so hot reload never reshuffles
/// the table you are looking at, and screenshots stay reproducible. Dates are
/// relative to "now", which keeps the last six months of charts alive.
abstract final class MockData {
  static final rnd = math.Random(20260214);
  static final DateTime now = DateTime.now();

  static DateTime daysAgo(int d, [int hour = 9, int minute = 0]) =>
      DateTime(now.year, now.month, now.day, hour, minute).subtract(Duration(days: d));

  static DateTime daysAhead(int d, [int hour = 9]) =>
      DateTime(now.year, now.month, now.day, hour).add(Duration(days: d));

  /* --------------------------------------------------------------------- */
  /* pools                                                                  */
  /* --------------------------------------------------------------------- */

  static const _firstNames = [
    'Karim', 'Youssef', 'Ahmed', 'Mostafa', 'Omar', 'Hassan', 'Tarek', 'Sherif',
    'Mahmoud', 'Amr', 'Khaled', 'Hesham', 'Sameh', 'Ramy', 'Adham', 'Ziad',
    'Nour', 'Salma', 'Mariam', 'Yasmin', 'Farida', 'Dina', 'Rana', 'Hana',
    'Heba', 'Aya', 'Nada', 'Menna', 'Sara', 'Layla', 'Ola', 'Reem',
  ];

  static const _lastNames = [
    'El-Sayed', 'Hassan', 'Abdel-Rahman', 'Fahmy', 'Mansour', 'El-Masry',
    'Naguib', 'Shawky', 'Zaki', 'Rashed', 'El-Shazly', 'Fouad', 'Gaber',
    'Kamal', 'Helmy', 'Sorour', 'Bassiouny', 'Tawfik', 'Ramzy', 'Othman',
  ];

  static const _makes = [
    ('BMW', ['320i', '520i', 'X3', 'X5', '420i Gran Coupé']),
    ('Mercedes-Benz', ['C180', 'E200', 'GLC 300', 'A200', 'CLA 250']),
    ('Toyota', ['Corolla', 'Camry', 'RAV4', 'Fortuner']),
    ('Hyundai', ['Elantra', 'Tucson', 'Santa Fe', 'i20']),
    ('Kia', ['Cerato', 'Sportage', 'Sorento']),
    ('Audi', ['A4', 'A5', 'Q5', 'A6']),
    ('Volkswagen', ['Passat', 'Tiguan', 'Golf GTI']),
    ('Nissan', ['Sunny', 'X-Trail', 'Qashqai']),
    ('Skoda', ['Octavia', 'Superb', 'Kodiaq']),
    ('Chevrolet', ['Cruze', 'Captiva']),
    ('Peugeot', ['3008', '508']),
    ('MG', ['ZS', 'HS', '5']),
  ];

  static const _colors = [
    'Obsidian Black', 'Glacier White', 'Nardo Grey', 'Deep Blue', 'Titanium Silver',
    'Burgundy', 'Desert Sand', 'Midnight Green',
  ];

  static const _services = [
    'Full periodic service', 'Oil & filter change', 'Brake pads + discs',
    'AC recharge & cabin filter', 'Suspension inspection', 'Transmission service',
    'Timing belt replacement', 'Wheel alignment & balancing', 'Battery replacement',
    'Turbo diagnostics', 'Coolant flush', 'Full detailing & ceramic coat',
  ];

  static const _technicians = [
    'Hassan Fathy', 'Sherif Adel', 'Mahmoud Nabil', 'Amr Zaki', 'Tarek Sami',
    'Islam Gamal', 'Wael Rashad', 'Omar Helal', 'Hany Mostafa', 'Ramy Anwar',
  ];

  static const _plateLetters = ['A', 'B', 'D', 'L', 'M', 'N', 'R', 'S', 'T', 'X'];

  static String _phone() => '01${[0, 1, 2, 5][rnd.nextInt(4)]} ${100 + rnd.nextInt(899)} ${1000 + rnd.nextInt(8999)}';

  static String _plate() {
    final letters = List.generate(3, (_) => _plateLetters[rnd.nextInt(_plateLetters.length)]).join();
    final digits = 1000 + rnd.nextInt(8999);
    return '$letters $digits';
  }

  static String _name(int i) {
    final f = _firstNames[i % _firstNames.length];
    final l = _lastNames[(i * 7 + 3) % _lastNames.length];
    return '$f $l';
  }

  /* --------------------------------------------------------------------- */
  /* branches                                                               */
  /* --------------------------------------------------------------------- */

  static final branches = <Branch>[
    const Branch(
      id: 'br-1',
      name: 'Smouha Flagship',
      code: 'SMOUHA',
      address: '14 Victor Emanuel Sq, Smouha',
      city: 'Alexandria',
      phone: '03 420 1188',
      manager: 'Karim El-Sayed',
      technicians: 12,
      bays: 9,
      monthRevenue: 842000,
      monthJobs: 214,
      utilisation: 0.86,
    ),
    const Branch(
      id: 'br-2',
      name: 'New Cairo',
      code: 'NEWCAIRO',
      address: 'Waterway Plaza, 90th St',
      city: 'Cairo',
      phone: '02 254 7710',
      manager: 'Yasmine Fahmy',
      technicians: 9,
      bays: 7,
      monthRevenue: 617000,
      monthJobs: 178,
      utilisation: 0.74,
    ),
    const Branch(
      id: 'br-3',
      name: 'Sheikh Zayed',
      code: 'ZAYED',
      address: 'Beverly Hills Gate 3',
      city: 'Giza',
      phone: '02 385 9021',
      manager: 'Omar Naguib',
      technicians: 7,
      bays: 5,
      monthRevenue: 431000,
      monthJobs: 122,
      utilisation: 0.68,
    ),
    const Branch(
      id: 'br-4',
      name: 'Sidi Gaber Express',
      code: 'SIDIGABER',
      address: 'Port Said St, Sidi Gaber',
      city: 'Alexandria',
      phone: '03 545 3300',
      manager: 'Hala Mansour',
      technicians: 5,
      bays: 4,
      monthRevenue: 268000,
      monthJobs: 84,
      utilisation: 0.55,
    ),
  ];

  /* --------------------------------------------------------------------- */
  /* customers + vehicles                                                   */
  /* --------------------------------------------------------------------- */

  static final customers = List<Customer>.generate(50, (i) {
    final vehiclesOwned = 1 + ((i * 13) % 3);
    final spend = 4200 + ((i * 7531) % 96000);
    final points = 240 + ((i * 977) % 8600);
    final tier = points > 6000
        ? 'Platinum'
        : points > 3600
            ? 'Gold'
            : points > 1600
                ? 'Silver'
                : 'Bronze';
    return Customer(
      id: 'cus-${i + 1}',
      name: _name(i),
      phone: _phone(),
      email: '${_firstNames[i % _firstNames.length].toLowerCase()}.${_lastNames[(i * 7 + 3) % _lastNames.length].toLowerCase().replaceAll("-", "")}@mail.com',
      joinedAt: daysAgo(30 + (i * 11) % 400),
      vehicleCount: vehiclesOwned,
      totalSpend: spend,
      points: points,
      tier: tier,
      lastVisit: daysAgo((i * 3) % 48),
      visits: 2 + (i * 5) % 26,
      notes: i % 9 == 0 ? 'Prefers WhatsApp. Corporate fleet account.' : '',
    );
  });

  static final vehicles = List<Vehicle>.generate(80, (i) {
    final make = _makes[i % _makes.length];
    final owner = customers[(i * 3) % customers.length];
    final status = VehicleStatus.values[(i * 5) % VehicleStatus.values.length];
    final km = 12000 + ((i * 4231) % 148000);
    return Vehicle(
      id: 'veh-${i + 1}',
      ownerId: owner.id,
      ownerName: owner.name,
      make: make.$1,
      model: make.$2[i % make.$2.length],
      year: 2016 + (i % 9),
      plate: _plate(),
      color: _colors[i % _colors.length],
      mileage: km,
      status: status,
      technician: _technicians[i % _technicians.length],
      branch: branches[i % branches.length].name,
      lastService: daysAgo((i * 4) % 180),
      nextServiceKm: km + 5000 + (i % 5) * 1000,
      vin: 'WBA${100000 + i * 37}${(i * 991) % 99999}',
    );
  });

  /* --------------------------------------------------------------------- */
  /* appointments                                                           */
  /* --------------------------------------------------------------------- */

  static final appointments = List<Appointment>.generate(100, (i) {
    final customer = customers[(i * 5) % customers.length];
    final vehicle = vehicles[(i * 7) % vehicles.length];
    // 18 in the future, the rest spread across the last 45 days.
    final offset = i < 18 ? -(i % 9) - 1 : (i * 3) % 45;
    final start = daysAgo(offset, 8 + (i % 9), (i % 4) * 15);
    final status = i < 18
        ? (i.isEven ? AppointmentStatus.pending : AppointmentStatus.confirmed)
        : (i % 7 == 0 ? AppointmentStatus.cancelled : AppointmentStatus.completed);
    return Appointment(
      id: 'apt-${i + 1}',
      customerId: customer.id,
      customerName: customer.name,
      vehicleId: vehicle.id,
      vehicleLabel: vehicle.title,
      plate: vehicle.plate,
      service: _services[i % _services.length],
      start: start,
      durationMinutes: [45, 60, 90, 120][i % 4],
      status: status,
      technician: _technicians[(i * 3) % _technicians.length],
      branch: branches[i % branches.length].name,
      price: 1400 + (i * 373) % 9000,
      notes: i % 11 == 0 ? 'Customer waiting on site — prioritise.' : '',
    );
  });

  /* --------------------------------------------------------------------- */
  /* job orders                                                             */
  /* --------------------------------------------------------------------- */

  static const _partNames = [
    'Oil filter 06A115561B', 'Brake pad set (front)', 'Cabin filter', 'Spark plugs ×4',
    'Wiper blade pair', 'Air filter', 'Brake disc 320mm', 'Coolant G13 5L',
    'Engine mount', 'Tie rod end', 'Battery 80Ah AGM', 'DSG oil kit',
  ];

  static final jobOrders = List<JobOrder>.generate(20, (i) {
    final vehicle = vehicles[(i * 11) % vehicles.length];
    final stage = JobStage.values[i % JobStage.values.length];
    final parts = List.generate(
      1 + (i % 3),
      (k) => PartLine(
        _partNames[(i + k * 3) % _partNames.length],
        1 + (k % 2),
        450 + ((i * 137 + k * 91) % 4200),
      ),
    );
    return JobOrder(
      id: 'jo-${i + 1}',
      code: 'JO-${2400 + i * 7}',
      vehicleId: vehicle.id,
      plate: vehicle.plate,
      vehicleLabel: vehicle.title,
      customerName: customers[(i * 3) % customers.length].name,
      stage: stage,
      technician: _technicians[(i * 5) % _technicians.length],
      openedAt: daysAgo(0, 8 + (i % 8), (i % 3) * 20),
      estimateHours: [1.5, 2.0, 3.0, 4.5][i % 4],
      elapsedMinutes: 20 + (i * 37) % 260,
      parts: parts,
      branch: branches[i % branches.length].name,
      priority: i % 6 == 0,
    );
  });

  /* --------------------------------------------------------------------- */
  /* invoices                                                               */
  /* --------------------------------------------------------------------- */

  static final invoices = List<Invoice>.generate(60, (i) {
    final customer = customers[(i * 7) % customers.length];
    final vehicle = vehicles[(i * 5) % vehicles.length];
    final issued = daysAgo((i * 5) % 170);
    final status = i % 9 == 0
        ? InvoiceStatus.overdue
        : i % 4 == 0
            ? InvoiceStatus.pending
            : i % 13 == 0
                ? InvoiceStatus.draft
                : InvoiceStatus.paid;
    return Invoice(
      id: 'inv-${i + 1}',
      number: 'INV-2026-${(140 + i).toString().padLeft(4, '0')}',
      customerId: customer.id,
      customerName: customer.name,
      plate: vehicle.plate,
      issuedAt: issued,
      dueAt: issued.add(const Duration(days: 14)),
      status: status,
      lines: List.generate(
        1 + (i % 3),
        (k) => InvoiceLine(
          _services[(i + k * 2) % _services.length],
          1 + (k % 2),
          650 + ((i * 431 + k * 220) % 6400),
        ),
      ),
      branch: branches[i % branches.length].name,
      discount: i % 8 == 0 ? 250 : 0,
    );
  });

  static List<Invoice> invoicesForReports() => invoices;

  /* --------------------------------------------------------------------- */
  /* inventory                                                              */
  /* --------------------------------------------------------------------- */

  static const _supplierSeeds = [
    ('Nile Auto Parts', 'Parts & consumables', 'Alexandria'),
    ('Delta Motors Supply', 'OEM BMW / Mercedes', 'Cairo'),
    ('Cairo Bearings Co.', 'Drivetrain', 'Cairo'),
    ('Med Lubricants', 'Oils & fluids', 'Alexandria'),
    ('Sahara Tyres', 'Tyres & wheels', 'Giza'),
    ('Pyramids Electronics', 'Diagnostics & ECUs', 'Cairo'),
    ('Alex Glass & Trim', 'Body & glass', 'Alexandria'),
    ('Nile Delta Batteries', 'Electrical', 'Tanta'),
    ('Oriental Filters', 'Filtration', 'Cairo'),
    ('Red Sea Chrome', 'Body trim', 'Hurghada'),
    ('Egypt Brake Systems', 'Braking', 'Cairo'),
    ('Nubia Interiors', 'Cabin & trim', 'Aswan'),
    ('Levant Suspension', 'Suspension', 'Alexandria'),
    ('Giza Paint Works', 'Paint & refinish', 'Giza'),
    ('Cairo Tool Supply', 'Workshop tools', 'Cairo'),
  ];

  static final suppliers = List<Supplier>.generate(15, (i) {
    final seed = _supplierSeeds[i];
    return Supplier(
      id: 'sup-${i + 1}',
      name: seed.$1,
      contactName: _name(i * 2),
      phone: _phone(),
      email: 'orders@${seed.$1.toLowerCase().replaceAll(RegExp('[^a-z]'), '')}.eg',
      category: seed.$2,
      outstanding: (i % 4) * 18500,
      rating: 3.6 + ((i * 17) % 14) / 10,
      leadTimeDays: 1 + (i % 5),
      lastOrder: daysAgo(2 + i * 3),
      city: seed.$3,
      products: [
        _partNames[i % _partNames.length],
        _partNames[(i + 4) % _partNames.length],
        _partNames[(i + 8) % _partNames.length],
      ],
      paymentHistory: List.generate(
        4,
        (k) => SupplierPayment(
          daysAgo(14 + k * 30),
          12000 + ((i * 733 + k * 421) % 48000),
          k == 0 && i % 5 == 0 ? InvoiceStatus.pending : InvoiceStatus.paid,
        ),
      ),
    );
  });

  static const _inventoryNames = [
    'Engine oil 5W-30 (5L)', 'Oil filter kit', 'Cabin air filter', 'Brake pads — front',
    'Brake pads — rear', 'Brake discs 320mm', 'Spark plug set', 'Timing belt kit',
    'Air filter panel', 'Cabin filter carbon', 'Wiper blades 24"', 'Coolant G13',
    'Transmission fluid', 'Power steering fluid', 'Battery 80Ah AGM', 'Alternator belt',
    'AC compressor', 'Radiator hose', 'Thermostat housing', 'Water pump',
    'Suspension arm', 'Shock absorber', 'Coil spring', 'Wheel bearing',
    'Tie rod end', 'Ball joint', 'Anti-roll bar link', 'Engine mount',
    'Headlight LED unit', 'Tail light cluster', 'Side mirror glass', 'Windshield',
    'Body trim clip set', 'Paint — obsidian black', 'Clearcoat 1L', 'Polish compound',
    'Masking tape roll', 'Microfibre towels', 'Ceramic coating kit', 'Interior cleaner',
  ];

  static final inventory = List<InventoryItem>.generate(40, (i) {
    final supplier = suppliers[i % suppliers.length];
    final stock = i % 6 == 0 ? 2 + (i % 4) : 8 + (i * 7) % 60;
    return InventoryItem(
      id: 'sku-${i + 1}',
      sku: 'OTG-${(1000 + i * 13)}',
      name: _inventoryNames[i % _inventoryNames.length],
      category: ['Consumables', 'Braking', 'Filtration', 'Fluids', 'Electrical', 'Body', 'Suspension'][i % 7],
      brand: ['Bosch', 'Mann', 'Brembo', 'Liqui Moly', 'Valeo', 'Sachs', 'NGK'][i % 7],
      stock: stock,
      reorderAt: 4 + (i % 6),
      unitPrice: 180 + ((i * 971) % 9800),
      supplierId: supplier.id,
      supplierName: supplier.name,
      branch: branches[i % branches.length].name,
    );
  });

  /* --------------------------------------------------------------------- */
  /* plans + subscription                                                   */
  /* --------------------------------------------------------------------- */

  static final plans = <SubscriptionPlan>[
    const SubscriptionPlan(
      tier: PlanTier.standard,
      name: 'Standard',
      tagline: 'Everything a single center needs to run daily operations.',
      monthly: 2000,
      yearly: 20000,
      appIdentity: 'Basic custom appearance (logo)',
      features: [
        '1 branch',
        'Unlimited customers',
        'Basic custom appearance (logo)',
        'Standard reports & exports',
        'Email support · 48h response',
      ],
    ),
    const SubscriptionPlan(
      tier: PlanTier.premium,
      name: 'Premium',
      tagline: 'Your own brand, your own colour, your own story.',
      monthly: 3500,
      yearly: 35000,
      highlight: true,
      appIdentity: 'Full custom appearance (logo, colors)',
      features: [
        'Everything in Standard',
        'Up to 2 branches',
        'Unlimited customers',
        'Full custom appearance (logo, colors)',
        'Priority support · 24h response',
      ],
    ),
    const SubscriptionPlan(
      tier: PlanTier.enterprise,
      name: 'Enterprise',
      tagline: 'For groups running multiple centers under one brand.',
      monthly: 5000,
      yearly: 50000,
      appIdentity: 'Full custom appearance + weekly analytics email',
      features: [
        'Everything in Premium',
        'Up to 4 branches',
        'Advanced reports & analytics (weekly email)',
        'Priority feature requests',
        'Quarterly business review',
      ],
    ),
  ];

  static final billingHistory = <BillingRecord>[
    BillingRecord(id: 'bl-1', date: daysAgo(9), amount: 3500, plan: 'Premium', period: BillingPeriod.monthly, method: PaymentMethod.card, paid: true, invoiceNumber: 'SUB-2026-0091'),
    BillingRecord(id: 'bl-2', date: daysAgo(39), amount: 3500, plan: 'Premium', period: BillingPeriod.monthly, method: PaymentMethod.card, paid: true, invoiceNumber: 'SUB-2026-0061'),
    BillingRecord(id: 'bl-3', date: daysAgo(69), amount: 3500, plan: 'Premium', period: BillingPeriod.monthly, method: PaymentMethod.card, paid: true, invoiceNumber: 'SUB-2026-0031'),
    BillingRecord(id: 'bl-4', date: daysAgo(99), amount: 2000, plan: 'Standard', period: BillingPeriod.monthly, method: PaymentMethod.instaPay, paid: true, invoiceNumber: 'SUB-2026-0001'),
    BillingRecord(id: 'bl-5', date: daysAgo(129), amount: 2000, plan: 'Standard', period: BillingPeriod.monthly, method: PaymentMethod.instaPay, paid: true, invoiceNumber: 'SUB-2025-0371'),
  ];

  static final subscription = CenterSubscription(
    centerName: 'Revline Cairo',
    ownerName: 'Karim El-Sayed',
    centerCode: 'CAIROX-7K2P',
    plan: PlanTier.premium,
    period: BillingPeriod.monthly,
    status: SubscriptionStatus.trial,
    startedAt: daysAgo(5),
    renewsAt: daysAhead(9),
    trialEndsAt: daysAhead(9),
    autoRenew: true,
    card: const PaymentCard(brand: 'Visa', last4: '4291', expiry: '09/28', primary: true),
    seats: 18,
    branches: 4,
    customers: 50,
    vehicles: 80,
    codeActive: true,
    paymentHealthy: true,
    email: 'karim@revline.com',
    phone: '0100 442 1188',
  );

  /* --------------------------------------------------------------------- */
  /* staff                                                                  */
  /* --------------------------------------------------------------------- */

  static final users = <AppUser>[
    for (var i = 0; i < 14; i++)
      AppUser(
        id: 'usr-${i + 1}',
        name: i == 0 ? 'Karim El-Sayed' : (i < 4 ? _name(i * 3) : _technicians[i % _technicians.length]),
        email: i == 0 ? 'karim@otogaraj.com' : 'staff${i + 1}@otogaraj.com',
        phone: _phone(),
        role: i == 0
            ? StaffRole.superAdmin
            : i < 3
                ? StaffRole.manager
                : i < 5
                    ? StaffRole.receptionist
                    : StaffRole.technician,
        branch: branches[i % branches.length].name,
        active: i % 11 != 0,
        lastSeen: daysAgo(0, 8 + (i % 10), (i * 7) % 60),
        jobsThisMonth: 12 + (i * 7) % 48,
        rating: 3.9 + ((i * 13) % 11) / 10,
      ),
  ];

  /* --------------------------------------------------------------------- */
  /* growth                                                                 */
  /* --------------------------------------------------------------------- */

  static final campaigns = <Campaign>[
    Campaign(id: 'cmp-1', name: 'Winter checkup — 20% off', channel: 'Push', status: CampaignStatus.active, audience: 1240, sent: 1180, opened: 742, converted: 186, revenue: 248000, startsAt: daysAgo(12), endsAt: daysAhead(18), description: 'Seasonal preventive maintenance push to all Gold+ customers.', budget: 18000),
    Campaign(id: 'cmp-2', name: 'Ramadan service nights', channel: 'WhatsApp', status: CampaignStatus.active, audience: 860, sent: 845, opened: 690, converted: 141, revenue: 196500, startsAt: daysAgo(30), endsAt: daysAhead(6), description: 'Late opening until 1am, complimentary iftar box.', budget: 24000),
    Campaign(id: 'cmp-3', name: 'Ceramic coating launch', channel: 'Email', status: CampaignStatus.completed, audience: 2140, sent: 2100, opened: 980, converted: 96, revenue: 312000, startsAt: daysAgo(96), endsAt: daysAgo(40), description: 'Launch sequence for the new ceramic coating bay.', budget: 32000),
    Campaign(id: 'cmp-4', name: 'Refer a friend — 500 pts', channel: 'SMS', status: CampaignStatus.active, audience: 3200, sent: 3180, opened: 1420, converted: 204, revenue: 412000, startsAt: daysAgo(56), endsAt: daysAhead(40), description: 'Double-sided referral incentive.', budget: 15000),
    Campaign(id: 'cmp-5', name: 'Fleet maintenance tender', channel: 'Email', status: CampaignStatus.scheduled, audience: 64, sent: 0, opened: 0, converted: 0, revenue: 0, startsAt: daysAhead(4), endsAt: daysAhead(30), description: 'B2B outreach to local corporate fleets.', budget: 0),
    Campaign(id: 'cmp-6', name: 'Lapsed customers win-back', channel: 'Push', status: CampaignStatus.paused, audience: 480, sent: 470, opened: 168, converted: 38, revenue: 61200, startsAt: daysAgo(20), endsAt: daysAhead(10), description: '90+ days since last visit.', budget: 6000),
  ];

  static final notifications = <AppNotification>[
    AppNotification(id: 'ntf-1', title: 'Your car is ready for pickup', body: 'Plate ALX 4821 has passed final quality control. Bay 4, Smouha Flagship.', channel: 'Push', audience: 'Single customer', sentAt: daysAgo(0, 11, 42), delivered: 1, opened: 1, template: 'ready_for_pickup'),
    AppNotification(id: 'ntf-2', title: 'Winter checkup — 20% off', body: 'Book before the end of the month and save on a full preventive service.', channel: 'Push', audience: '1,180 customers', sentAt: daysAgo(1, 9, 15), delivered: 1164, opened: 742, template: 'seasonal_offer'),
    AppNotification(id: 'ntf-3', title: 'Appointment confirmed', body: 'Sunday 11:30 · Smouha Flagship · Technician Hassan Fathy.', channel: 'SMS', audience: 'Single customer', sentAt: daysAgo(1, 16, 5), delivered: 1, opened: 1, template: 'appointment_confirmed'),
    AppNotification(id: 'ntf-4', title: 'Invoice INV-2026-0181 is due', body: 'EGP 7,420 due in 3 days. Pay instantly from the app.', channel: 'Email', audience: '42 customers', sentAt: daysAgo(2, 10, 0), delivered: 41, opened: 28, template: 'invoice_due'),
    AppNotification(id: 'ntf-5', title: 'Ramadan service nights', body: 'Open until 1am. Complimentary iftar box with every service.', channel: 'WhatsApp', audience: '845 customers', sentAt: daysAgo(3, 19, 30), delivered: 838, opened: 690, template: 'seasonal_offer'),
    AppNotification(id: 'ntf-6', title: 'Your 5,000 points unlocked Gold', body: 'You now get priority booking and free wash on every visit.', channel: 'Push', audience: '18 customers', sentAt: daysAgo(5, 12, 20), delivered: 18, opened: 15, template: 'loyalty_tier'),
    AppNotification(id: 'ntf-7', title: 'Service reminder', body: 'Your BMW 320i is 480 km from its next scheduled service.', channel: 'Push', audience: '124 customers', sentAt: daysAgo(7, 8, 45), delivered: 121, opened: 66, template: 'service_reminder'),
    AppNotification(id: 'ntf-8', title: 'Refer a friend — 500 points', body: 'Both of you get 500 points when they complete their first visit.', channel: 'SMS', audience: '3,180 customers', sentAt: daysAgo(9, 14, 0), delivered: 3122, opened: 1420, template: 'referral'),
  ];

  static final loyaltyRules = <LoyaltyRule>[
    const LoyaltyRule(label: 'Points per EGP', description: '1 point for every 10 EGP spent on services.', egpPerPoint: 10, value: 1),
    const LoyaltyRule(label: 'Welcome bonus', description: 'Awarded after the first completed service.', egpPerPoint: 0, value: 250),
    const LoyaltyRule(label: 'Referral reward', description: 'Both sides receive points on first visit.', egpPerPoint: 0, value: 500),
    const LoyaltyRule(label: 'Review bonus', description: 'For a verified Google review.', egpPerPoint: 0, value: 150),
    const LoyaltyRule(label: 'Birthday credit', description: 'Applied automatically in the birthday month.', egpPerPoint: 0, value: 1000, enabled: false),
  ];

  /* --------------------------------------------------------------------- */
  /* charts                                                                 */
  /* --------------------------------------------------------------------- */

  /// Six months of revenue, newest last.
  static final revenueSeries = <MonthPoint>[
    const MonthPoint('Jun', 486000, secondary: 152),
    const MonthPoint('Jul', 512000, secondary: 164),
    const MonthPoint('Aug', 470000, secondary: 141),
    const MonthPoint('Sep', 604000, secondary: 188),
    const MonthPoint('Oct', 668000, secondary: 201),
    const MonthPoint('Nov', 742000, secondary: 214),
  ];

  /// Service mix for the donut.
  static final serviceMix = <String, double>{
    'Periodic service': 34,
    'Brakes & suspension': 22,
    'Diagnostics': 16,
    'AC & electrical': 14,
    'Body & detailing': 9,
    'Tyres': 5,
  };

  /// Branch comparison for the bar chart.
  static final branchPerformance = <String, double>{
    'Smouha': 842000,
    'New Cairo': 617000,
    'Sheikh Zayed': 431000,
    'Sidi Gaber': 268000,
  };

  static final activity = <(DateTime, String, String, String)>[
    (daysAgo(0, 11, 42), 'Vehicle ready', 'ALX 4821 passed QC and is ready for pickup.', 'jade'),
    (daysAgo(0, 11, 10), 'Invoice paid', 'INV-2026-0199 · EGP 8,240 paid by card.', 'aurum'),
    (daysAgo(0, 10, 35), 'New appointment', 'Mostafa Fahmy booked a full service for Sunday.', 'plasma'),
    (daysAgo(0, 10, 2), 'Low stock', 'Brake pad set (front) dropped below reorder point.', 'crimson'),
    (daysAgo(0, 9, 20), 'Job started', 'JO-2451 moved to Repairing · technician Amr Zaki.', 'plasma'),
    (daysAgo(0, 8, 55), 'New customer', 'Layla Helmy joined with a Mercedes GLC 300.', 'jade'),
    (daysAgo(0, 8, 30), 'Code redeemed', 'SA 7391 used code SMOUHA-7K2P.', 'aurum'),
    (daysAgo(0, 8, 5), 'Shift handover', 'Night shift closed · 6 jobs completed.', 'neutral'),
  ];
}
