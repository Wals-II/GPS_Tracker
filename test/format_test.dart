import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/format.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/trip_stats.dart';

void main() {
  group('distance', () {
    test('sous le kilomètre, on parle en mètres', () {
      // C'était l'incohérence : la liste des trajets écrivait « 0.35 km »
      // là où le détail du même trajet disait « 350 m ».
      expect(formatDistance(350), '350 m');
      expect(formatDistance(0), '0 m');
      expect(formatDistance(999), '999 m');
    });

    test('au-dessus, en kilomètres avec une décimale utile', () {
      expect(formatDistance(1000), '1.0 km');
      expect(formatDistance(1500), '1.5 km');
      expect(formatDistance(9990), '10.0 km');
    });

    test('au-delà de 10 km, la décimale ne veut plus rien dire', () {
      expect(formatDistance(12300), '12 km');
      expect(formatDistance(142900), '143 km');
    });

    test('une valeur absurde ne produit pas de texte absurde', () {
      expect(formatDistance(-5), '—');
      expect(formatDistance(double.nan), '—');
      expect(formatDistance(double.infinity), '—');
    });
  });

  group('distance d approche', () {
    test('arrondie à la précision réellement connue', () {
      // « 247 m » est faux : la position n'est pas connue au mètre.
      expect(formatApproachDistance(247), '250 m');
      expect(formatApproachDistance(312), '310 m');
      expect(formatApproachDistance(743), '700 m');
    });

    test('tout près, on dit maintenant', () {
      expect(formatApproachDistance(19), 'Maintenant');
      expect(formatApproachDistance(0), 'Maintenant');
    });

    test('au-delà du kilomètre', () {
      expect(formatApproachDistance(1200), '1.2 km');
      expect(formatApproachDistance(5400), '5.4 km');
    });
  });

  group('durée', () {
    test('compacte pour un itinéraire', () {
      expect(formatDuration(const Duration(minutes: 5)), '5 min');
      expect(formatDuration(const Duration(hours: 1, minutes: 5)), '1 h 05');
      expect(formatDuration(const Duration(hours: 2, minutes: 7)), '2 h 07');
      expect(formatDuration(const Duration(seconds: 45)), '45 s');
    });

    test('détaillée pour un trajet enregistré', () {
      // Les secondes comptent sur un trajet court, pas sur un itinéraire.
      expect(formatTripDuration(const Duration(minutes: 3, seconds: 7)),
          '3 min 07 s');
      expect(formatTripDuration(const Duration(hours: 1, minutes: 5)),
          '1 h 05');
    });

    test('une durée négative ne s affiche pas', () {
      expect(formatDuration(const Duration(seconds: -10)), '—');
      expect(formatTripDuration(const Duration(seconds: -10)), '—');
    });
  });

  group('vitesse', () {
    test('une décimale à basse vitesse, aucune au-dessus', () {
      // À pied, l'écart entre 4,2 et 4,8 km/h compte. En voiture, non.
      expect(formatSpeed(1.2), '4.3 km/h');
      expect(formatSpeed(25), '90 km/h');
      expect(formatSpeed(0), '0.0 km/h');
    });

    test('une valeur absurde ne produit pas de texte absurde', () {
      expect(formatSpeed(-3), '—');
      expect(formatSpeed(double.nan), '—');
    });
  });

  group('allure', () {
    test('minutes et secondes par kilomètre', () {
      expect(formatPace(300), '5:00 /km');
      expect(formatPace(365), '6:05 /km');
    });

    test('une allure nulle ou infinie ne s affiche pas', () {
      expect(formatPace(0), '—');
      expect(formatPace(-1), '—');
      expect(formatPace(double.infinity), '—');
    });
  });

  group('cohérence entre les écrans', () {
    test('un trajet et un itinéraire formatent pareil', () {
      const stats = TripStats(
        distanceM: 350,
        duration: Duration(minutes: 5),
        avgSpeedMps: 1.2,
        maxSpeedMps: 25,
      );
      const route = NavRoute(
        points: [RoutePoint(48.85, 2.29), RoutePoint(48.86, 2.30)],
        distanceM: 350,
        duration: Duration(minutes: 5),
      );

      // Même distance, même texte : c'est tout l'intérêt du module.
      expect(stats.distanceLabel, route.distanceLabel);
      expect(stats.distanceLabel, '350 m');
      expect(stats.maxSpeedLabel, '90 km/h');
    });
  });
}
