import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/trip_series.dart';
import 'package:gps_tracker/core/trip_stats.dart';

GeoSample p(
  double lat,
  double lon, {
  double accuracy = 8,
  int second = 0,
  double? altitude,
}) =>
    GeoSample(
      lat: lat,
      lon: lon,
      accuracyM: accuracy,
      recordedAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: second)),
      altitudeM: altitude,
    );

/// Trace rectiligne vers le nord, un point toutes les [stepM] mètres.
List<GeoSample> northTrack(int count, {double stepM = 20, double? altitude}) => [
      for (var i = 0; i < count; i++)
        p(
          48.85 + i * stepM / 111195,
          2.29,
          second: i * 10,
          altitude: altitude == null ? null : altitude + i,
        ),
    ];

void main() {
  group('cohérence avec la distance affichée', () {
    test('le cumul des tranches ne dépasse pas la distance du trajet', () {
      // 150 points espacés de 20 m : 2 980 m environ.
      final track = northTrack(150);
      final total = computeStats(track).distanceM;
      final sum = splits(track).fold<double>(0, (a, s) => a + s.distanceM);

      // C'était le bug : sans le seuil de bruit dans `splits`, la somme
      // dépassait la distance affichée juste au-dessus, sur le même écran.
      expect(sum, closeTo(total, 1));
    });

    test('le profil d altitude finit à la distance du trajet', () {
      final track = northTrack(100, altitude: 35);
      final total = computeStats(track).distanceM;
      final profile = elevationProfile(track);

      expect(profile.last.distanceM, closeTo(total, 1));
    });

    test('un bruit stationnaire ne gonfle ni les tranches ni le profil', () {
      // Cent points dans un rayon de 2 m : l app est posée sur une table.
      final rng = Random(20260911);
      final still = [
        for (var i = 0; i < 100; i++)
          p(
            48.85 + (rng.nextDouble() - 0.5) * 0.00002,
            2.29 + (rng.nextDouble() - 0.5) * 0.00002,
            second: i,
            altitude: 35 + (rng.nextDouble() - 0.5) * 6,
          ),
      ];

      expect(computeStats(still).distanceM, 0);
      expect(splits(still).fold<double>(0, (a, s) => a + s.distanceM), 0);
      expect(elevationProfile(still).last.distanceM, 0);
    });

    test('les points trop imprécis sont écartés partout de la même façon', () {
      final track = [
        p(48.8500, 2.29, second: 0),
        // Saut GPS de 11 km, à ±3 km de précision.
        p(48.9500, 2.29, second: 10, accuracy: 3000),
        p(48.8510, 2.29, second: 20),
      ];

      final total = computeStats(track).distanceM;
      expect(total, closeTo(111, 5));
      expect(
        splits(track).fold<double>(0, (a, s) => a + s.distanceM),
        closeTo(total, 1),
      );
    });
  });

  group('tranches', () {
    test('une tranche par kilomètre, la dernière incomplète', () {
      // 2 500 m : deux kilomètres pleins, plus un reste.
      final track = northTrack(126, stepM: 20);
      final result = splits(track);

      expect(result.length, 3);
      expect(result[0].distanceM, closeTo(1000, 25));
      expect(result[1].distanceM, closeTo(1000, 25));
      // La dernière est le reste : la présenter comme un kilomètre plein
      // fausserait l allure affichée.
      expect(result[2].distanceM, lessThan(1000));
      expect(result[2].index, 3);
    });

    test('moins de deux points ne donne aucune tranche', () {
      expect(splits(const []), isEmpty);
      expect(splits([p(48.85, 2.29)]), isEmpty);
    });

    test('allure et vitesse se déduisent de la durée', () {
      const split = TripSplit(
        index: 1,
        distanceM: 1000,
        duration: Duration(minutes: 5),
      );
      expect(split.secondsPerKm, 300);
      expect(split.paceLabel, '5:00 /km');
      expect(split.speedMps, closeTo(3.33, 0.01));
    });

    test('une durée nulle ne divise pas par zéro', () {
      const split = TripSplit(
        index: 1,
        distanceM: 1000,
        duration: Duration.zero,
      );
      expect(split.speedMps, 0);
      expect(split.paceLabel, '—');
    });
  });

  group('dénivelé', () {
    test('une montée régulière est comptée une fois', () {
      // 50 points, +1 m chacun : 49 m de montée réelle.
      final profile = elevationProfile(northTrack(50, altitude: 100));
      final change = elevationChange(profile);

      // Le filtre valide par paliers de 8 m : la fin du dernier palier est
      // perdue. C'est le prix assumé pour ne pas inventer de dénivelé.
      expect(change.gain, inInclusiveRange(40, 49));
      expect(change.loss, closeTo(0, 1));
    });

    test('le bruit d altitude sous le seuil est ignoré', () {
      // Altitude oscillant de ±2 m autour de 100, soit 4 m crête à crête :
      // sous le seuil de 8 m, donc du bruit, pas du dénivelé.
      final track = [
        for (var i = 0; i < 60; i++)
          p(
            48.85 + i * 20 / 111195,
            2.29,
            second: i * 10,
            altitude: 100 + (i.isEven ? 2 : -2),
          ),
      ];

      final change = elevationChange(elevationProfile(track));
      // Sans seuil, 60 oscillations de 4 m donneraient ~120 m de dénivelé
      // imaginaire sur un parcours plat.
      expect(change.gain, lessThan(10));
      expect(change.loss, lessThan(10));
    });

    test('une descente est comptée en perte', () {
      final track = [
        for (var i = 0; i < 30; i++)
          p(48.85 + i * 20 / 111195, 2.29, second: i * 10, altitude: 200 - i * 2),
      ];
      final change = elevationChange(elevationProfile(track));

      expect(change.loss, inInclusiveRange(48, 58));
      expect(change.gain, closeTo(0, 1));
    });

    test('sans altitude, le profil est vide', () {
      expect(elevationProfile(northTrack(20)), isEmpty);
      expect(elevationChange(const []).gain, 0);
    });
  });
}
