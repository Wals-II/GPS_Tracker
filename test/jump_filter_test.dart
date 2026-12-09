import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/jump_filter.dart';

GeoSample at(double lat, double lon, {int second = 0, double accuracy = 8}) =>
    GeoSample(
      lat: lat,
      lon: lon,
      accuracyM: accuracy,
      recordedAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: second)),
    );

void main() {
  group('filtre de sauts impossibles', () {
    test('un rebond urbain de 200 m en une seconde est rejeté', () {
      // Défaut réel : ce rebond arrive avec une précision annoncée correcte,
      // donc le seul garde-fou de précision le laissait passer pour une
      // vraie position et le marqueur sautait d une rue à l autre.
      final previous = at(48.8500, 2.2900);
      final bounce = at(48.8518, 2.2900, second: 1);
      expect(isPlausibleJump(previous, bounce), isFalse);
    });

    test('rouler à 130 km/h reste plausible', () {
      // 36 m/s : une autoroute ne doit pas être prise pour du bruit.
      final previous = at(48.8500, 2.2900);
      final next = at(48.8503, 2.2900, second: 1);
      expect(isPlausibleJump(previous, next), isTrue);
    });

    test('le tout premier fix est toujours accepté', () {
      // Sans référence, rien à contredire : le refuser laisserait
      // l application sans position pour toujours.
      expect(isPlausibleJump(null, at(48.85, 2.29)), isTrue);
    });

    test('deux horodatages identiques ne permettent aucune conclusion', () {
      final previous = at(48.8500, 2.2900);
      final same = at(48.9000, 2.2900);
      expect(isPlausibleJump(previous, same), isTrue);
    });

    test('un fix arrivé dans le désordre ne fait pas rejeter', () {
      // Horodatage antérieur : la vitesse calculée serait négative.
      final previous = at(48.8500, 2.2900, second: 10);
      final older = at(48.9000, 2.2900, second: 2);
      expect(isPlausibleJump(previous, older), isTrue);
    });

    test('un long trou de couverture autorise une grande distance', () {
      // 10 minutes à 55 m/s font 33 km : parcourus, ils restent crédibles.
      final previous = at(48.8500, 2.2900);
      final next = at(48.9000, 2.2900, second: 600);
      expect(isPlausibleJump(previous, next), isTrue);
    });
  });
}
