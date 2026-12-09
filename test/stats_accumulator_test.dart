import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/trip_stats.dart';

TripStats accumulate(List<GeoSample> samples) {
  final acc = TripStatsAccumulator();
  for (final s in samples) {
    acc.add(s);
  }
  return acc.stats;
}

void expectSame(List<GeoSample> samples, {String? reason}) {
  final incremental = accumulate(samples);
  final full = computeStats(samples);
  expect(incremental.distanceM, closeTo(full.distanceM, 1e-6), reason: reason);
  expect(incremental.duration, full.duration, reason: reason);
  expect(incremental.avgSpeedMps, closeTo(full.avgSpeedMps, 1e-9),
      reason: reason);
  expect(incremental.maxSpeedMps, full.maxSpeedMps, reason: reason);
}

void main() {
  GeoSample p(double lat, double lon,
          {double accuracy = 8, int second = 0, double? speed}) =>
      GeoSample(
        lat: lat,
        lon: lon,
        accuracyM: accuracy,
        recordedAt: DateTime.utc(2026, 1, 1).add(Duration(seconds: second)),
        speedMps: speed,
      );

  test('équivalent au calcul complet sur les cas limites', () {
    expectSame([], reason: 'trace vide');
    expectSame([p(48.85, 2.29)], reason: 'un seul point');
    expectSame([p(48.85, 2.29), p(48.85, 2.29, second: 1)],
        reason: 'deux points identiques');
    expectSame(
      [p(48.85, 2.29), p(48.86, 2.29, second: 60)],
      reason: 'deux points éloignés',
    );
    expectSame(
      [
        p(48.85, 2.29, accuracy: 3000),
        p(48.86, 2.29, second: 10, accuracy: 3000),
      ],
      reason: 'tous les points imprécis',
    );
  });

  test('équivalent sur 500 traces pseudo-aléatoires', () {
    // Graine fixe : un échec doit être reproductible.
    final rng = Random(20260911);

    for (var trace = 0; trace < 500; trace++) {
      final n = rng.nextInt(40);
      var lat = 48.85;
      var lon = 2.29;
      final samples = <GeoSample>[];

      for (var i = 0; i < n; i++) {
        // Mélange volontaire : micro-déplacements sous le seuil de bruit,
        // vrais segments, et fixes trop imprécis à écarter.
        lat += (rng.nextDouble() - 0.5) * 0.0004;
        lon += (rng.nextDouble() - 0.5) * 0.0004;
        samples.add(p(
          lat,
          lon,
          accuracy: rng.nextInt(10) == 0 ? 500.0 : rng.nextDouble() * 40,
          second: i * (1 + rng.nextInt(3)),
          speed: rng.nextInt(5) == 0 ? null : rng.nextDouble() * 20,
        ));
      }

      expectSame(samples, reason: 'trace $trace (n=$n)');
    }
  });

  test('reset remet l accumulateur à zéro', () {
    final acc = TripStatsAccumulator()
      ..add(p(48.85, 2.29))
      ..add(p(48.86, 2.29, second: 60));
    expect(acc.stats.distanceM, greaterThan(0));

    acc.reset();
    expect(acc.stats.distanceM, 0);
    expect(acc.stats.duration, Duration.zero);
  });
}
