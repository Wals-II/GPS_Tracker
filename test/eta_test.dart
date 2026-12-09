import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/eta.dart';

void main() {
  group('durée restante déduite de la distance', () {
    test('à mi-parcours, il reste la moitié du temps', () {
      expect(
        remainingByDistance(const Duration(minutes: 20), 10000, 5000),
        const Duration(minutes: 10),
      );
    });

    test('au départ, il reste tout', () {
      expect(
        remainingByDistance(const Duration(minutes: 20), 10000, 10000),
        const Duration(minutes: 20),
      );
    });

    test('à l arrivée, il ne reste rien', () {
      expect(
        remainingByDistance(const Duration(minutes: 20), 10000, 0),
        Duration.zero,
      );
    });

    test('un reste supérieur au total ne dépasse pas la durée totale', () {
      // Arrive après un recalcul : la distance restante se rapporte encore à
      // l ancien tracé. Mieux vaut plafonner qu annoncer une arrivée fausse.
      expect(
        remainingByDistance(const Duration(minutes: 20), 10000, 40000),
        const Duration(minutes: 20),
      );
    });

    test('sans longueur exploitable, on n annonce rien', () {
      expect(remainingByDistance(const Duration(minutes: 20), 0, 100), isNull);
      expect(remainingByDistance(const Duration(minutes: 20), -5, 100), isNull);
      expect(
        remainingByDistance(const Duration(minutes: 20), double.nan, 100),
        isNull,
      );
      expect(remainingByDistance(const Duration(minutes: 20), 1000, -1), isNull);
    });
  });

  group('heure d arrivée', () {
    test('ajoute la durée restante à l instant donné', () {
      final now = DateTime.utc(2026, 3, 14, 9, 20);
      expect(
        etaAt(now, const Duration(minutes: 35)),
        DateTime.utc(2026, 3, 14, 9, 55),
      );
    });

    test('le passage de minuit reste correct', () {
      final now = DateTime.utc(2026, 3, 14, 23, 50);
      expect(
        formatClock(etaAt(now, const Duration(minutes: 25))),
        '00:15',
      );
    });

    test('zéro en tête : « 07:05 », jamais « 7:5 »', () {
      expect(formatClock(DateTime.utc(2026, 3, 14, 7, 5)), '07:05');
      expect(formatClock(DateTime.utc(2026, 3, 14, 14, 32)), '14:32');
    });
  });
}
