import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/trip_stats.dart';

GeoSample s(
  double lat,
  double lon, {
  double accuracy = 5,
  int second = 0,
  double? speed,
}) =>
    GeoSample(
      lat: lat,
      lon: lon,
      accuracyM: accuracy,
      recordedAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: second)),
      speedMps: speed,
    );

void main() {
  group('haversineM', () {
    test('distance nulle pour un point sur lui-même', () {
      expect(haversineM(48.85, 2.29, 48.85, 2.29), 0);
    });

    test('un degré de latitude fait ~111 km', () {
      final d = haversineM(0, 0, 1, 0);
      expect(d, closeTo(111195, 50));
    });

    test('Tour Eiffel -> Arc de Triomphe ~ 2,1 km', () {
      final d = haversineM(48.8584, 2.2945, 48.8738, 2.2950);
      expect(d, closeTo(1713, 40));
    });
  });

  group('computeStats', () {
    test('moins de deux points : stats vides', () {
      expect(computeStats([]).distanceM, 0);
      expect(computeStats([s(48.85, 2.29)]).distanceM, 0);
    });

    test('additionne les segments successifs', () {
      final track = [
        s(48.8584, 2.2945, second: 0),
        s(48.8594, 2.2945, second: 30),
        s(48.8604, 2.2945, second: 60),
      ];
      final stats = computeStats(track);
      expect(stats.distanceM, closeTo(222, 5));
      expect(stats.duration, const Duration(seconds: 60));
      expect(stats.avgSpeedMps, closeTo(3.7, 0.2));
    });

    test('ignore les points trop imprécis', () {
      final withNoise = [
        s(48.8584, 2.2945, second: 0),
        s(48.9000, 2.2945, second: 10, accuracy: 400), // saut GPS
        s(48.8594, 2.2945, second: 20),
      ];
      // Sans le filtre, la distance dépasserait 9 km.
      expect(computeStats(withNoise).distanceM, closeTo(111, 5));
    });

    test('ignore les micro-déplacements sous le bruit', () {
      final stationary = [
        for (var i = 0; i < 10; i++)
          s(48.8584 + i * 0.000002, 2.2945, second: i),
      ];
      expect(computeStats(stationary).distanceM, 0);
    });

    test('la vitesse max ignore les points trop imprécis', () {
      // geolocator renvoie des vitesses aberrantes sur les fixes Wi-Fi très
      // imprécis : elles s affichaient en « Max 180 km/h ».
      final track = [
        s(48.8584, 2.2945, second: 0, speed: 3),
        s(48.9000, 2.2945, second: 10, accuracy: 3000, speed: 50),
        s(48.8594, 2.2945, second: 20, speed: 4),
      ];
      expect(computeStats(track).maxSpeedMps, 4);
    });

    test('vitesse max lue sur les échantillons, pas recalculée', () {
      final track = [
        s(48.8584, 2.2945, second: 0, speed: 2),
        s(48.8594, 2.2945, second: 30, speed: 11.5),
      ];
      expect(computeStats(track).maxSpeedMps, 11.5);
    });

    test('durée nulle ne divise pas par zéro', () {
      final track = [
        s(48.8584, 2.2945, second: 0),
        s(48.8594, 2.2945, second: 0),
      ];
      expect(computeStats(track).avgSpeedMps, 0);
    });
  });

  group('libellés', () {
    test('sous 1 km en mètres, au-delà en kilomètres', () {
      expect(const TripStats(
        distanceM: 850,
        duration: Duration(minutes: 5),
        avgSpeedMps: 2,
        maxSpeedMps: 3,
      ).distanceLabel, '850 m');

      // Une seule décimale depuis l'unification du format : la seconde
      // suggérait une précision que le GPS n'a pas.
      expect(const TripStats(
        distanceM: 4321,
        duration: Duration(minutes: 5),
        avgSpeedMps: 2,
        maxSpeedMps: 3,
      ).distanceLabel, '4.3 km');
    });
  });
}
