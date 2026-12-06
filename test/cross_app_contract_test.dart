// Cross-app data contract checks (Admin side). Pure parsing only: no Firebase calls.
import 'package:flutter_test/flutter_test.dart';
import 'package:revline_admin/data/models/admin_calcs.dart';
import 'package:revline_admin/data/models/model1.dart';

void main() {
  group('Vehicle odometer (customer app writes km, admin writes mileage)', () {
    test('customer-registered vehicle with only km shows its km', () {
      final v = AppVehicle.fromMap('v1', {'brand': 'Toyota', 'model': 'Corolla', 'km': 15020});
      expect(v.mileage, 15020);
    });

    test('admin mileage only', () {
      expect(AppVehicle.fromMap('v1', {'mileage': 9000}).mileage, 9000);
    });

    test('both present: larger wins (odometer never goes backwards)', () {
      expect(vehicleOdometer({'km': 12000, 'mileage': 15020}), 15020);
      expect(vehicleOdometer({'km': 16000, 'mileage': 15020}), 16000);
    });

    test('string / double / missing values are tolerated', () {
      expect(vehicleOdometer({'km': '1200'}), 1200);
      expect(vehicleOdometer({'mileage': 1500.0}), 1500);
      expect(vehicleOdometer({}), 0);
    });
  });

  group('Stage push customer fallback by phone', () {
    test('local and international Egyptian formats map to the same key', () {
      expect(phoneMatchKey('01001234567'), phoneMatchKey('+20 100 123 4567'));
    });

    test('short or partial numbers are never matched', () {
      expect(phoneMatchKey('1234567'), '');
      expect(phoneMatchKey(''), '');
    });

    test('numbers that only share a suffix do not match', () {
      expect(phoneMatchKey('01001234567') == phoneMatchKey('01111234567'), isFalse);
    });
  });

  group('Status vocabularies shared with the customer app', () {
    test('appointment statuses written by the customer app normalise correctly', () {
      for (final s in ['pending', 'confirmed', 'completed', 'cancelled']) {
        expect(AppAppointment.normalizeStatus(s), s);
      }
      expect(AppAppointment.normalizeStatus('Canceled'), 'cancelled');
    });

    test('invoice partial payment state', () {
      final inv = AppInvoice.fromMap('i1', {
        'status': 'pending',
        'number': 'INV-0001',
        'lines': [
          {'title': 'Labour', 'qty': 1, 'unitPrice': 1000},
        ],
        'taxRate': 0,
        'payments': {
          'p1': {'amount': 400, 'method': 'cash', 'at': 1700000000000},
        },
      });
      expect(inv.total, 1000);
      expect(inv.amountPaid, 400);
      expect(inv.state, 'partial');
    });
  });
}
