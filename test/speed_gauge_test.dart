import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/speed_gauge.dart';
import 'package:gps_tracker/core/speed_limit.dart';

void main() {
  const ville = SpeedLimit(kmh: 50);

  group('remplissage de l anneau de vitesse', () {
    test('sans limitation connue, aucun anneau — on n invente pas', () {
      expect(speedGaugeFill(13.9, null), isNull);
      expect(hasSpeedGauge(null), isFalse);
    });

    test('une limitation aberrante vaut inconnue', () {
      expect(speedGaugeFill(13.9, const SpeedLimit(kmh: 0)), isNull);
      expect(speedGaugeFill(13.9, const SpeedLimit(kmh: -50)), isNull);
      expect(hasSpeedGauge(const SpeedLimit(kmh: 0)), isFalse);
    });

    test('à la limite exacte, le tour est complet', () {
      // 50 km/h = 13,888… m/s
      expect(speedGaugeFill(50 / 3.6, ville), closeTo(1.0, 1e-9));
    });

    test('à mi-limite, l anneau est à moitié', () {
      expect(speedGaugeFill(25 / 3.6, ville), closeTo(0.5, 1e-9));
    });

    test('au-delà de la limite, la fraction sature à 1', () {
      // C est la couleur de la tuile qui porte le dépassement, pas un
      // anneau qui ferait plus d un tour.
      expect(speedGaugeFill(90 / 3.6, ville), 1.0);
      expect(speedGaugeFill(300 / 3.6, ville), 1.0);
    });

    test('à l arrêt, anneau vide mais présent : la limite, elle, est connue', () {
      expect(speedGaugeFill(0, ville), 0);
      expect(hasSpeedGauge(ville), isTrue);
    });

    test('une vitesse négative ou non finie ne remplit rien', () {
      expect(speedGaugeFill(-3, ville), 0);
      expect(speedGaugeFill(double.nan, ville), isNull);
      expect(speedGaugeFill(double.infinity, ville), isNull);
    });

    test('le résultat reste toujours dans [0, 1]', () {
      for (final kmh in [1, 30, 50, 80, 130]) {
        for (final speed in [0.0, 5.0, 20.0, 80.0]) {
          final fill = speedGaugeFill(speed, SpeedLimit(kmh: kmh));
          expect(fill, isNotNull);
          expect(fill! >= 0 && fill <= 1, isTrue);
        }
      }
    });
  });
}
