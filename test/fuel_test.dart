import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/fuel.dart';
import 'package:gps_tracker/core/route.dart';

NavRoute _route({required double km, bool toll = false}) => NavRoute(
      points: const [RoutePoint(0, 0), RoutePoint(1, 1)],
      distanceM: km * 1000,
      duration: const Duration(minutes: 1),
      hasTolls: toll,
    );

void main() {
  group('coût carburant', () {
    test('essence : km × conso/100 × prix', () {
      const p = FuelProfile(
        type: FuelType.gazole,
        consumptionPer100: 6,
        pricePerUnit: 1.80,
      );
      // 100 km × 6 L/100 × 1,80 €/L = 10,80 €
      expect(fuelCostEuros(100000, p), closeTo(10.80, 1e-9));
    });

    test('électrique : même formule en kWh', () {
      const p = FuelProfile(
        type: FuelType.electric,
        consumptionPer100: 18,
        pricePerUnit: 0.25,
      );
      // 200 km × 18 kWh/100 × 0,25 €/kWh = 9,00 €
      expect(fuelCostEuros(200000, p), closeTo(9.00, 1e-9));
    });

    test('distance nulle = 0', () {
      expect(fuelCostEuros(0, const FuelProfile()), 0);
    });
  });

  group('estimation péage', () {
    test('sans péage = 0', () {
      expect(tollEstimateEuros(_route(km: 50)), 0);
    });

    test('avec péage : distance × tarif moyen', () {
      final e = tollEstimateEuros(_route(km: 100, toll: true));
      expect(e, closeTo(100 * kTollEurPerKm, 1e-9));
      expect(e, greaterThan(0));
    });
  });
}
