import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_polyline_algorithm/google_polyline_algorithm.dart';
import 'package:gps_tracker/routing/osrm_routing_service.dart';
import 'package:gps_tracker/routing/routing_service.dart';

/// Géométrie polyline6 encodée par le paquet lui-même : une chaîne forgée à
/// la main serait invérifiable.
final _geometry = encodePolyline(
  const [
    [48.8584, 2.2945],
    [48.8594, 2.2950],
    [48.8604, 2.2955],
  ],
  accuracyExponent: 6,
);

/// Réponse OSRM réduite mais structurellement fidèle : `routes[].geometry`
/// en polyline6, `distance` en mètres, `duration` en secondes, et des
/// `legs[].steps[]` avec `maneuver.type`/`modifier` et `name`.
String fakeOsrmJson() => jsonEncode({
      'code': 'Ok',
      'routes': [
        {
          'geometry': _geometry,
          'distance': 1234.5,
          'duration': 300.0,
          'legs': [
            {
              'steps': [
                {
                  'name': 'Rue de Rivoli',
                  'distance': 200.0,
                  'duration': 45.0,
                  'maneuver': {'type': 'depart', 'modifier': null},
                },
                {
                  'name': 'Avenue des Champs',
                  'distance': 1034.5,
                  'duration': 255.0,
                  'maneuver': {'type': 'turn', 'modifier': 'right'},
                },
                {
                  'name': '',
                  'distance': 0.0,
                  'duration': 0.0,
                  'maneuver': {'type': 'arrive', 'modifier': null},
                },
              ],
            },
          ],
        },
      ],
    });

void main() {
  group('parseOsrm', () {
    test('décode distance, durée et points', () {
      final routes = OsrmRoutingService.parseOsrm(fakeOsrmJson());
      expect(routes, hasLength(1));
      final r = routes.first;

      expect(r.distanceM, 1234.5);
      expect(r.duration, const Duration(seconds: 300));
      expect(r.points, hasLength(3));
      // Les coordonnées reviennent bien en lat,lon.
      expect(r.points.first.lat, closeTo(48.8584, 1e-5));
      expect(r.points.first.lon, closeTo(2.2945, 1e-5));
    });

    test('OSRM ne rapporte ni péage ni ferry', () {
      final r = OsrmRoutingService.parseOsrm(fakeOsrmJson()).first;
      expect(r.hasTolls, isFalse);
      expect(r.hasFerries, isFalse);
    });

    test('construit une manœuvre par étape, en français', () {
      final r = OsrmRoutingService.parseOsrm(fakeOsrmJson()).first;
      expect(r.maneuvers, hasLength(3));
      expect(r.maneuvers[0].instruction, contains('Rue de Rivoli'));
      expect(r.maneuvers[1].instruction, 'Tourner à droite sur Avenue des Champs');
      expect(r.maneuvers[1].distanceM, 1034.5);
      expect(r.maneuvers[1].duration, const Duration(seconds: 255));
      expect(r.maneuvers[2].instruction, 'Vous êtes arrivé');
    });

    test('un code autre que Ok devient noRoute', () {
      final body = jsonEncode({'code': 'NoRoute', 'routes': []});
      expect(
        () => OsrmRoutingService.parseOsrm(body),
        throwsA(
          isA<RoutingFailure>().having(
            (e) => e.kind,
            'kind',
            RoutingFailureKind.noRoute,
          ),
        ),
      );
    });
  });
}
