import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/dashboard_models.dart';
import '../data/models/admin_calcs.dart' show mainRootBookingInBranchView;
import '../data/models/model1.dart' as model show kCustomerArchivedKey;
import 'provider1.dart' as branch_scope;

/* ==========================================================================
 * Infrastructure (izole — ana providers.dart'a dokunmuyoruz)
 * ======================================================================== */
final _authProvider = Provider<FirebaseAuth>((_) => FirebaseAuth.instance);
final _dbProvider = Provider<FirebaseDatabase>((_) => FirebaseDatabase.instance);

final _authStateProvider = StreamProvider<User?>((ref) {
  return ref.watch(_authProvider).authStateChanges();
});

/// `asData?.value` — Riverpod 2.x ve 3.x'te güvenli; `valueOrNull`
/// deprecated olduğu için kullanılmıyor.
final _midProvider = Provider<String?>((ref) {
  return ref.watch(_authStateProvider).asData?.value?.uid;
});

/* ==========================================================================
 * Raw streams
 * ======================================================================== */

/// merchants/{mid} — header bilgisi
final dashboardMerchantProvider = StreamProvider<MerchantMeta?>((ref) {
  final mid = ref.watch(_midProvider);
  if (mid == null) return Stream<MerchantMeta?>.value(null);
  return ref
      .watch(_dbProvider)
      .ref('merchants/$mid')
      .onValue
      .map<MerchantMeta?>((e) {
    final d = e.snapshot.value;
    if (d is! Map) return null;
    return MerchantMeta.fromMap(Map<String, dynamic>.from(d), mid);
  });
});

/// Bookings — merchantId'ye göre filtre.
///
/// `orderByChild('merchantId').equalTo(mid)` hızlı yol; ancak Realtime DB'de
/// `.indexOn: "merchantId"` tanımlı değilse Firebase uyarı basar. Index
/// olduğunu varsayıyoruz (spec gereği). Değilse alttaki `fallback`'i aç:
final dashboardBookingsProvider =
StreamProvider<List<DashboardAppointment>>((ref) {
  final mid = ref.watch(_midProvider);
  if (mid == null) return Stream<List<DashboardAppointment>>.value(const []);
  final root = ref.watch(branch_scope.dataRootProvider);
  final bid = ref.watch(branch_scope.activeBranchIdProvider) ?? '';
  final scopeMid = ref.watch(branch_scope.currentMerchantIdProvider);

  Stream<List<DashboardAppointment>> read(String path, bool Function(Map raw) keep) {
    return ref.watch(_dbProvider).ref(path).child('bookings').onValue.map<List<DashboardAppointment>>((e) {
      final d = e.snapshot.value;
      if (d is! Map) return <DashboardAppointment>[];
      return d.entries
          .where((x) => x.value is Map && keep(x.value as Map))
          .map((x) => DashboardAppointment.fromMap(
              Map<String, dynamic>.from(x.value as Map), x.key.toString()))
          .toList();
    });
  }

  List<DashboardAppointment> sorted(List<DashboardAppointment> l) =>
      l..sort((a, b) => b.start.compareTo(a.start));

  final own = read(root, (_) => true);
  if (bid.isEmpty || scopeMid.isEmpty) return own.map(sorted);
  // M-14: şube görünümünde, müşteri uygulamasının ana köke branchId ile yazdığı randevular da
  // (Appointments sayfasıyla aynı kural: mainRootBookingInBranchView).
  final fromMain = read('merchants/$scopeMid',
      (m) => mainRootBookingInBranchView(m['branchId']?.toString() ?? '', bid));
  return branch_scope.combineListStreams(own, fromMain).map(sorted);

  // ---- Fallback (index yoksa) — burayı aç, üstteki `return`'u sil -------
  // return ref
  //     .watch(_dbProvider)
  //     .ref('Bookings')
  //     .onValue
  //     .map<List<DashboardAppointment>>((e) {
  //   final d = e.snapshot.value;
  //   if (d is! Map) return <DashboardAppointment>[];
  //   final list = d.entries
  //       .where((x) =>
  //           x.value is Map &&
  //           (x.value as Map)['merchantId'] == mid)
  //       .map((x) => DashboardAppointment.fromMap(
  //           Map<String, dynamic>.from(x.value as Map), x.key))
  //       .toList()
  //     ..sort((a, b) => b.start.compareTo(a.start));
  //   return list;
  // });
});

/// customers/{uid} — sadece bu merchant'a bağlı olanlar
final dashboardCustomersProvider =
StreamProvider<List<DashboardCustomer>>((ref) {
  final mid = ref.watch(_midProvider);
  if (mid == null) return Stream<List<DashboardCustomer>>.value(const []);
  final branchId = ref.watch(branch_scope.activeBranchIdProvider);
  final isBranch = branchId != null && branchId.isNotEmpty;
  if (isBranch) {
    return branch_scope.branchCustomersStream(ref).map<List<DashboardCustomer>>((root) {
      final out = <DashboardCustomer>[];
      root.forEach((uid, c) {
        if (c[model.kCustomerArchivedKey] == true) return;
        out.add(DashboardCustomer.fromMap(Map<String, dynamic>.from(c.map((k, v) => MapEntry(k.toString(), v))), uid));
      });
      return out;
    });
  }
  // C-01: tüm `customers` düğümü yerine merkezin üye indeksi (bkz. mainMembersStream).
  return branch_scope.mainMembersStream(ref).map<List<DashboardCustomer>>((root) {
    final out = <DashboardCustomer>[];
    root.forEach((uid, c) {
      if (c[model.kCustomerArchivedKey] == true) return;
      out.add(DashboardCustomer.fromMap(Map<String, dynamic>.from(c.map((k, v) => MapEntry(k.toString(), v))), uid));
    });
    return out;
  });
});

/* ==========================================================================
 * Derived — bugün / aktif / hazır
 * ======================================================================== */

final dashboardTodayProvider = Provider<List<DashboardAppointment>>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final now = DateTime.now();
  return list
      .where((b) =>
  b.start.year == now.year &&
      b.start.month == now.month &&
      b.start.day == now.day)
      .toList();
});

final dashboardYesterdayCountProvider = Provider<int>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final y = DateTime.now().subtract(const Duration(days: 1));
  return list
      .where((b) =>
  b.start.year == y.year &&
      b.start.month == y.month &&
      b.start.day == y.day)
      .length;
});

final dashboardActiveProvider = Provider<List<DashboardAppointment>>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  return list.where((b) => b.inService).toList();
});

final dashboardReadyProvider = Provider<List<DashboardAppointment>>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  return list.where((b) => b.isReady).toList();
});

/* ==========================================================================
 * Derived — revenue / customers
 * ======================================================================== */

final dashboardMonthlyRevenueProvider = Provider<double>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final now = DateTime.now();
  return list
      .where((b) =>
  b.isCompleted &&
      b.start.year == now.year &&
      b.start.month == now.month)
      .fold<double>(0, (s, b) => s + b.price);
});

final dashboardLastMonthRevenueProvider = Provider<double>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final now = DateTime.now();
  final prev = DateTime(now.year, now.month - 1, 1);
  return list
      .where((b) =>
  b.isCompleted &&
      b.start.year == prev.year &&
      b.start.month == prev.month)
      .fold<double>(0, (s, b) => s + b.price);
});

final dashboardNewCustomersProvider = Provider<int>((ref) {
  final list = ref.watch(dashboardCustomersProvider).asData?.value ?? const [];
  final now = DateTime.now();
  return list
      .where((c) =>
  c.joinedAt.year == now.year && c.joinedAt.month == now.month)
      .length;
});

final dashboardNewCustomersPrevMonthProvider = Provider<int>((ref) {
  final list = ref.watch(dashboardCustomersProvider).asData?.value ?? const [];
  final now = DateTime.now();
  final prev = DateTime(now.year, now.month - 1, 1);
  return list
      .where((c) =>
  c.joinedAt.year == prev.year && c.joinedAt.month == prev.month)
      .length;
});

/* ==========================================================================
 * Derived — chart'lar
 * ======================================================================== */

final dashboardRevenueChartProvider = Provider<List<RevenuePoint>>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final now = DateTime.now();
  const labels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return List.generate(7, (i) {
    final day =
    DateTime(now.year, now.month, now.day).subtract(Duration(days: 6 - i));
    final onDay = list.where((b) =>
    b.isCompleted &&
        b.start.year == day.year &&
        b.start.month == day.month &&
        b.start.day == day.day);
    return RevenuePoint(
      labels[day.weekday - 1],
      onDay.fold<double>(0, (s, b) => s + b.price),
      onDay.length,
    );
  }).toList();
});

final dashboardServiceMixProvider = Provider<List<ServiceSlice>>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final now = DateTime.now();
  final map = <String, double>{};
  for (final b in list) {
    if (b.start.year != now.year || b.start.month != now.month) continue;
    map[b.service] = (map[b.service] ?? 0) + 1;
  }
  final sorted = map.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  if (sorted.length <= 6) {
    return sorted.map((e) => ServiceSlice(e.key, e.value)).toList();
  }
  final top = sorted.take(5).toList();
  final other = sorted.skip(5).fold<double>(0, (s, e) => s + e.value);
  return [
    ...top.map((e) => ServiceSlice(e.key, e.value)),
    ServiceSlice('Other', other),
  ];
});

final dashboardBranchPerfProvider = StreamProvider<List<BranchSlice>>((ref) {
  final mid = ref.watch(_midProvider);
  if (mid == null || mid.isEmpty) return Stream.value(const <BranchSlice>[]);
  return ref.watch(_dbProvider).ref('merchants/$mid').onValue.map((event) {
    final root = event.snapshot.value;
    if (root is! Map) return <BranchSlice>[];
    final now = DateTime.now();
    double revenueFor(dynamic bookings) {
      if (bookings is! Map) return 0;
      var total = 0.0;
      for (final entry in bookings.entries) {
        if (entry.value is! Map) continue;
        try {
          final b = DashboardAppointment.fromMap(Map<String, dynamic>.from(entry.value as Map), entry.key.toString());
          if (b.isCompleted && b.start.year == now.year && b.start.month == now.month) total += b.price;
        } catch (_) {}
      }
      return total;
    }
    final out = <BranchSlice>[];
    final mainRevenue = revenueFor(root['bookings']);
    out.add(BranchSlice('Main branch', mainRevenue, id: null));
    final branchData = root['branchData'];
    final branches = root['branches'];
    if (branchData is Map) {
      for (final entry in branchData.entries) {
        final bid = entry.key.toString();
        final node = entry.value;
        if (node is! Map) continue;
        String name = bid;
        if (branches is Map && branches[bid] is Map) {
          name = (branches[bid] as Map)['name']?.toString() ?? bid;
        }
        out.add(BranchSlice(name, revenueFor(node['bookings']), id: bid));
      }
    }
    out.sort((a, b) => b.revenue.compareTo(a.revenue));
    return out;
  });
});

/* ==========================================================================
 * Derived — on the floor + activity
 * ======================================================================== */

final dashboardStageCountsProvider = Provider<List<StageCount>>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final live = list.where((b) => !b.isCancelled && !b.isCompleted).toList();
  int cnt(DashboardStage s) => live.where((b) => b.stage == s).length;
  return [
    StageCount(DashboardStage.received, cnt(DashboardStage.received)),
    StageCount(DashboardStage.diagnosis, cnt(DashboardStage.diagnosis)),
    StageCount(DashboardStage.repairing, cnt(DashboardStage.repairing)),
    StageCount(DashboardStage.washing, cnt(DashboardStage.washing)),
    StageCount(DashboardStage.ready, cnt(DashboardStage.ready)),
  ];
});

final dashboardActivityProvider = Provider<List<ActivityEvent>>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final sorted = List<DashboardAppointment>.from(list)
    ..sort((a, b) => b.start.compareTo(a.start));
  return sorted.take(8).map((b) {
    final tone = b.isCancelled
        ? 'crimson'
        : switch (b.stage) {
      DashboardStage.received => 'cyan',
      DashboardStage.diagnosis => 'plasma',
      DashboardStage.repairing => 'aurum',
      DashboardStage.washing => 'jade',
      DashboardStage.ready => 'jade',
    };
    return ActivityEvent(
      at: b.start,
      title: '${b.service} · ${b.plate}',
      subtitle: '${b.customerName} · ${b.statusLabel}',
      tone: tone,
    );
  }).toList();
});

/* ==========================================================================
 * Sparkline serileri — son 7 gün
 * ======================================================================== */

final dashboardSparkApptProvider = Provider<List<double>>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final now = DateTime.now();
  return List.generate(7, (i) {
    final d =
    DateTime(now.year, now.month, now.day).subtract(Duration(days: 6 - i));
    return list
        .where((b) =>
    b.start.year == d.year &&
        b.start.month == d.month &&
        b.start.day == d.day)
        .length
        .toDouble();
  });
});

final dashboardSparkActiveProvider = Provider<List<double>>((ref) {
  final list = ref.watch(dashboardBookingsProvider).asData?.value ?? const [];
  final now = DateTime.now();
  return List.generate(7, (i) {
    final d =
    DateTime(now.year, now.month, now.day).subtract(Duration(days: 6 - i));
    return list
        .where((b) =>
    b.inService &&
        b.start.year == d.year &&
        b.start.month == d.month &&
        b.start.day == d.day)
        .length
        .toDouble();
  });
});

final dashboardSparkCustomersProvider = Provider<List<double>>((ref) {
  final list = ref.watch(dashboardCustomersProvider).asData?.value ?? const [];
  final now = DateTime.now();
  return List.generate(7, (i) {
    final d =
    DateTime(now.year, now.month, now.day).subtract(Duration(days: 6 - i));
    return list
        .where((c) =>
    c.joinedAt.year == d.year &&
        c.joinedAt.month == d.month &&
        c.joinedAt.day == d.day)
        .length
        .toDouble();
  });
});

final dashboardSparkRevenueProvider = Provider<List<double>>((ref) {
  return ref.watch(dashboardRevenueChartProvider).map((p) => p.revenue).toList();
});

/* ==========================================================================
 * Dashboard clock — header'da saniyelik güncelleme
 * ======================================================================== */
class DashboardClockNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final timer =
    Stream<DateTime>.periodic(const Duration(seconds: 1), (_) => DateTime.now());
    final sub = timer.listen((now) => state = now);
    ref.onDispose(sub.cancel);
    return DateTime.now();
  }
}

final dashboardClockProvider =
NotifierProvider<DashboardClockNotifier, DateTime>(DashboardClockNotifier.new);