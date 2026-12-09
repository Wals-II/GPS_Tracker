import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/routing/routing_service.dart';

/// Forme reelle d une reponse Valhalla, reduite a ce qui est lu.
Map<String, Object?> trip({
  required double km,
  required int seconds,
  bool toll = false,
  String shape = '_ibE_seK_seK_seK',
}) =>
    {
      'legs': [
        {'shape': shape, 'maneuvers': <Object?>[]},
      ],
      'summary': {'length': km, 'time': seconds, 'has_toll': toll},
    };

String body(Map<String, Object?> main, [List<Map<String, Object?>>? alts]) =>
    jsonEncode({
      'trip': main,
      if (alts != null) 'alternates': [for (final a in alts) {'trip': a}],
    });

void main() {
  _tagTests();
  group('lecture des alternatives', () {
    test('sans alternative, un seul itineraire', () {
      final routes = ValhallaRoutingService.parseResponses(
        body(trip(km: 18, seconds: 3400)),
      );
      expect(routes, hasLength(1));
      expect(routes.first.distanceM, closeTo(18000, 1));
    });

    test('le principal vient en tete, les alternatives derriere', () {
      final routes = ValhallaRoutingService.parseResponses(
        body(trip(km: 18, seconds: 3400), [
          trip(km: 24, seconds: 3900),
          trip(km: 21, seconds: 4200, toll: true),
        ]),
      );
      expect(routes, hasLength(3));
      expect(routes[0].distanceM, closeTo(18000, 1));
      expect(routes[1].distanceM, closeTo(24000, 1));
      expect(routes[2].hasTolls, isTrue);
    });

    test('une alternative illisible ne fait pas perdre le principal', () {
      // Le principal est ce qui compte : une alternative cassee ne doit pas
      // empecher de partir.
      final json = jsonEncode({
        'trip': trip(km: 18, seconds: 3400),
        'alternates': [
          {'trip': {'legs': <Object?>[]}},
          {'pas_de_trip': true},
          'bizarre',
        ],
      });
      final routes = ValhallaRoutingService.parseResponses(json);
      expect(routes, hasLength(1));
    });

    test('parseResponse rend toujours le principal', () {
      final route = ValhallaRoutingService.parseResponse(
        body(trip(km: 18, seconds: 3400), [trip(km: 30, seconds: 5000)]),
      );
      expect(route.distanceM, closeTo(18000, 1));
    });

    test('sans trip du tout, on echoue clairement', () {
      expect(
        () => ValhallaRoutingService.parseResponses('{}'),
        throwsA(isA<RoutingFailure>()),
      );
    });
  });

  group('repli de l interface', () {
    test('une source sans alternatives en rend une seule', () async {
      final fake = FakeRoutingService();
      final routes = await fake.routes(
        from: const RoutePointStub().point,
        to: const RoutePointStub().other,
      );
      expect(routes, hasLength(1));
    });
  });
}

/// Petit porteur de points, pour ne pas repeter les coordonnees.
class RoutePointStub {
  const RoutePointStub();
  RoutePoint get point => const RoutePoint(48.85, 2.29);
  RoutePoint get other => const RoutePoint(48.87, 2.30);
}

NavRoute _r({required double km, required int min, bool toll = false}) => NavRoute(
      points: const [RoutePoint(0, 0), RoutePoint(1, 1)],
      distanceM: km * 1000,
      duration: Duration(minutes: min),
      hasTolls: toll,
    );

void _tagTests() {
  group('étiquette de trajet', () {
    test('le plus rapide est « Rapide », le plus court « Court »', () {
      final rapide = _r(km: 60, min: 40, toll: true); // vite mais long
      final court = _r(km: 45, min: 55); // court mais lent
      final all = [rapide, court];
      expect(NavRoute.tag(rapide, all), 'Rapide');
      expect(NavRoute.tag(court, all), 'Court');
    });

    test('un troisième chemin à péage est « Péage »', () {
      final rapide = _r(km: 50, min: 40);
      final court = _r(km: 45, min: 50);
      final peage = _r(km: 55, min: 45, toll: true);
      final all = [rapide, court, peage];
      expect(NavRoute.tag(peage, all), 'Péage');
    });

    test('un seul itinéraire n’est pas étiqueté', () {
      final seul = _r(km: 50, min: 40);
      expect(NavRoute.tag(seul, [seul]), 'Itinéraire');
    });
  });
}
