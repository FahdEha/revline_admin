import '../../core/theme/app_colors.dart';

/* ==========================================================================
 * Safe parsers — Firebase'de ne gelirse patlamaz
 * ======================================================================== */
int _pInt(dynamic v, [int f = 0]) {
  if (v == null) return f;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v) ?? f;
  return f;
}

double _pDbl(dynamic v, [double f = 0]) {
  if (v == null) return f;
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? f;
  return f;
}

String _pStr(dynamic v, [String f = '']) {
  if (v == null) return f;
  if (v is String) return v;
  return v.toString();
}

DateTime _pDate(dynamic v) {
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  if (v is double) return DateTime.fromMillisecondsSinceEpoch(v.toInt());
  if (v is String) {
    final p = DateTime.tryParse(v);
    if (p != null) return p;
    final ms = int.tryParse(v);
    if (ms != null) return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  return DateTime.now();
}

/* ==========================================================================
 * DashboardStage — Bookings/{bid}/status ne gelirse gelsin 5 aşamaya indirger
 * ======================================================================== */
enum DashboardStage { received, diagnosis, repairing, washing, ready }

DashboardStage _stageFromStatus(String s) {
  final v = s.toLowerCase().trim().replaceAll('_', '').replaceAll(' ', '');
  switch (v) {
    case 'diagnosis':
    case 'diagnosing':
      return DashboardStage.diagnosis;
    case 'repairing':
    case 'inprogress':
    case 'repair':
      return DashboardStage.repairing;
    case 'washing':
      return DashboardStage.washing;
    case 'ready':
    case 'readyforpickup':
    case 'completed':
    case 'done':
    case 'finished':
      return DashboardStage.ready;
    default:
      return DashboardStage.received;
  }
}

/* ==========================================================================
 * DashboardAppointment — Bookings/{bid}
 * ======================================================================== */
class DashboardAppointment {
  const DashboardAppointment({
    required this.id,
    required this.merchantId,
    required this.customerId,
    required this.customerName,
    required this.vehicleLabel,
    required this.plate,
    required this.service,
    required this.start,
    required this.durationMinutes,
    required this.rawStatus,
    required this.stage,
    required this.technician,
    required this.branch,
    required this.price,
  });

  final String id;
  final String merchantId;
  final String customerId;
  final String customerName;
  final String vehicleLabel;
  final String plate;
  final String service;
  final DateTime start;
  final int durationMinutes;
  final String rawStatus;
  final DashboardStage stage;
  final String technician;
  final String branch;
  final num price;

  /* ---- Kolay okunur durum getter'ları ---------------------------------- */

  bool get isPending {
    final s = rawStatus.toLowerCase();
    return s == 'pending' || s == 'awaiting';
  }

  bool get isConfirmed {
    final s = rawStatus.toLowerCase();
    return s == 'confirmed' || s == 'approved' || s == 'scheduled';
  }

  bool get isCompleted {
    final s = rawStatus.toLowerCase();
    return s == 'completed' || s == 'done' || s == 'finished';
  }

  bool get isCancelled {
    final s = rawStatus.toLowerCase();
    return s == 'cancelled' || s == 'canceled';
  }

  bool get isReady {
    final s = rawStatus.toLowerCase();
    return s == 'ready' || s == 'readyforpickup';
  }

  /// "On the floor" için — diagnosis / repairing / washing aşamasındakiler.
  bool get inService {
    final s = rawStatus.toLowerCase();
    return s == 'diagnosis' || s == 'repairing' || s == 'washing';
  }

  String get statusLabel {
    if (rawStatus.isEmpty) return 'Pending';
    final s = rawStatus.toLowerCase();
    return s[0].toUpperCase() + s.substring(1);
  }

  StatusTone get tone {
    final s = rawStatus.toLowerCase();
    if (s == 'cancelled' || s == 'canceled') return StatusTone.danger;
    if (s == 'completed' || s == 'done' || s == 'finished') return StatusTone.positive;
    if (s == 'ready' || s == 'readyforpickup') return StatusTone.positive;
    if (s == 'pending' || s == 'awaiting') return StatusTone.warning;
    if (s == 'confirmed' || s == 'approved' || s == 'scheduled') return StatusTone.info;
    if (s == 'diagnosis' || s == 'repairing' || s == 'washing') return StatusTone.accent;
    return StatusTone.neutral;
  }

  factory DashboardAppointment.fromMap(Map<String, dynamic> m, String id) {
    final status = _pStr(m['status'], 'pending');
    return DashboardAppointment(
      id: id,
      merchantId: _pStr(m['merchantId']),
      customerId: _pStr(m['userId'] ?? m['customerId']),
      customerName: _pStr(m['customerName'] ?? m['userName'], 'Guest'),
      vehicleLabel: _pStr(m['vehicleLabel'] ?? m['vehicle'], '—'),
      plate: _pStr(m['plate'] ?? m['plateNumber']),
      service: _pStr(m['serviceName'] ?? m['service'], 'Service'),
      start: _pDate(m['timestamp'] ?? m['start'] ?? m['createdAt']),
      durationMinutes: _pInt(m['durationMinutes'] ?? m['duration'], 60),
      rawStatus: status,
      stage: _stageFromStatus(status),
      technician: _pStr(m['technician']),
      branch: _pStr(m['branch'] ?? m['branchName']),
      price: _pDbl(m['price'] ?? m['total']),
    );
  }
}

/* ==========================================================================
 * DashboardCustomer — customers/{uid} (connectedMerchants filtresiyle)
 * ======================================================================== */
class DashboardCustomer {
  const DashboardCustomer({
    required this.id,
    required this.name,
    required this.joinedAt,
  });
  final String id;
  final String name;
  final DateTime joinedAt;

  factory DashboardCustomer.fromMap(Map<String, dynamic> m, String id) {
    final profile = m['profile'] is Map
        ? Map<String, dynamic>.from(m['profile'] as Map)
        : <String, dynamic>{};
    return DashboardCustomer(
      id: id,
      name: _pStr(profile['name'] ?? m['name'], 'Guest'),
      joinedAt: _pDate(m['joinedAt'] ?? profile['joinedAt']),
    );
  }
}

/* ==========================================================================
 * Chart / list değer tipleri
 * ======================================================================== */
class RevenuePoint {
  const RevenuePoint(this.label, this.revenue, this.jobs);
  final String label;
  final double revenue;
  final int jobs;
}

class ServiceSlice {
  const ServiceSlice(this.name, this.count);
  final String name;
  final double count;
}

class BranchSlice {
  const BranchSlice(this.name, this.revenue, {this.id});
  final String name;
  final double revenue;
  final String? id;
}

class StageCount {
  const StageCount(this.stage, this.count);
  final DashboardStage stage;
  final int count;

  String get label => switch (stage) {
    DashboardStage.received => 'Received',
    DashboardStage.diagnosis => 'Diagnosis',
    DashboardStage.repairing => 'Repairing',
    DashboardStage.washing => 'Washing',
    DashboardStage.ready => 'Ready',
  };
}

class ActivityEvent {
  const ActivityEvent({
    required this.at,
    required this.title,
    required this.subtitle,
    required this.tone,
  });
  final DateTime at;
  final String title;
  final String subtitle;
  final String tone; // 'jade' | 'aurum' | 'plasma' | 'cyan' | 'crimson'
}

/* ==========================================================================
 * MerchantMeta — merchants/{mid} (header için hafif görünüm)
 * ======================================================================== */
class MerchantMeta {
  const MerchantMeta({
    required this.id,
    required this.name,
    required this.ownerName,
    required this.serviceCode,
    required this.branchCount,
    required this.trialDaysLeft,
    required this.isTrial,
  });
  final String id;
  final String name;
  final String ownerName;
  final String serviceCode;
  final int branchCount;
  final int trialDaysLeft;
  final bool isTrial;

  factory MerchantMeta.fromMap(Map<String, dynamic> m, String id) {
    final sub = m['subscription'] is Map
        ? Map<String, dynamic>.from(m['subscription'] as Map)
        : <String, dynamic>{};
    final status = _pStr(sub['status'] ?? m['status'], 'trial').toLowerCase();
    final trialRaw = sub['trialEndsAt'];
    DateTime? trialEnd;
    if (trialRaw is int) {
      trialEnd = DateTime.fromMillisecondsSinceEpoch(trialRaw);
    } else if (trialRaw is String) {
      trialEnd = DateTime.tryParse(trialRaw);
    }
    final daysLeft = trialEnd == null
        ? 0
        : trialEnd.difference(DateTime.now()).inDays.clamp(0, 400);
    final branches = m['branches'];
    return MerchantMeta(
      id: id,
      name: _pStr(m['name'] ?? m['centerName'], 'Revline Center'),
      ownerName: _pStr(m['ownerName'] ?? m['owner']),
      serviceCode: _pStr(m['serviceCode'] ?? m['code'], 'REVLINE-0000'),
      branchCount: branches is Map ? branches.length : _pInt(m['branchCount']),
      trialDaysLeft: daysLeft,
      isTrial: status == 'trial',
    );
  }
}