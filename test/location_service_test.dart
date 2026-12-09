import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/trip_stats.dart';
import 'package:gps_tracker/location/location_service.dart';

void main() {
  test('la trace de démo est exploitable', () {
    final route = FakeLocationService.demoRoute();
    expect(route.length, 60);
    expect(route.every((s) => s.accuracyM <= kMaxUsableAccuracyM), isTrue);

    // Boucle fermée : le dernier point revient près du premier.
    final loop = haversineM(
      route.first.lat,
      route.first.lon,
      route.last.lat,
      route.last.lon,
    );
    expect(loop, lessThan(120));

    // Périmètre plausible pour une boucle urbaine.
    expect(computeStats(route).distanceM, inInclusiveRange(1000, 5000));
  });

  test('le flux émet en boucle, ré-horodaté à maintenant', () async {
    final service = FakeLocationService(
      route: FakeLocationService.demoRoute().take(2).toList(),
      tick: const Duration(milliseconds: 5),
    );

    final before = DateTime.now();
    final emitted = await service.watch().take(3).toList();

    expect(emitted.length, 3);
    // La boucle repasse par le premier point au 3e tick.
    expect(emitted[2].lat, emitted[0].lat);
    expect(emitted[1].lat, isNot(emitted[0].lat));
    for (final s in emitted) {
      expect(s.recordedAt.isBefore(before), isFalse);
    }
  });

  test("l'abonnement annulé arrête le flux", () async {
    final service = FakeLocationService(tick: const Duration(milliseconds: 5));
    var count = 0;
    final sub = service.watch().listen((_) => count++);

    await Future<void>.delayed(const Duration(milliseconds: 30));
    await sub.cancel();
    final atCancel = count;

    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(count, atCancel);
  });

  test('current() rend un point immédiatement, sans attendre un tick', () async {
    final service = FakeLocationService(tick: const Duration(seconds: 30));
    final p = await service.current().timeout(const Duration(seconds: 1));
    expect(p, isA<GeoSample>());
  });
}
