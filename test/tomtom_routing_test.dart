import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/routing/tomtom_routing_service.dart';
import 'package:gps_tracker/routing/routing_service.dart';

/// Réponse TomTom réduite, mais de **forme réelle** : capturée depuis un vrai
/// appel à `calculateRoute` (un itinéraire, deux instructions, une section de
/// trafic, une de péage), puis élaguée à six points pour rester lisible.
const _fixture = '''
{
  "formatVersion": "0.0.12",
  "routes": [
    {
      "summary": {
        "lengthInMeters": 1200,
        "travelTimeInSeconds": 180,
        "trafficDelayInSeconds": 45,
        "departureTime": "2026-10-01T22:03:54+02:00",
        "arrivalTime": "2026-10-01T22:06:54+02:00",
        "noTrafficTravelTimeInSeconds": 135
      },
      "legs": [
        {
          "summary": {"lengthInMeters": 1200, "travelTimeInSeconds": 180},
          "points": [
            {"latitude": 48.85634, "longitude": 2.3532},
            {"latitude": 48.85654, "longitude": 2.35355},
            {"latitude": 48.857, "longitude": 2.354},
            {"latitude": 48.858, "longitude": 2.355},
            {"latitude": 48.859, "longitude": 2.356},
            {"latitude": 48.86, "longitude": 2.357}
          ]
        }
      ],
      "sections": [
        {
          "startPointIndex": 1,
          "endPointIndex": 3,
          "sectionType": "TRAFFIC",
          "simpleCategory": "JAM",
          "effectiveSpeedInKmh": 20,
          "delayInSeconds": 45,
          "magnitudeOfDelay": 3
        },
        {
          "startPointIndex": 2,
          "endPointIndex": 5,
          "sectionType": "TOLL_ROAD"
        }
      ],
      "guidance": {
        "instructions": [
          {
            "routeOffsetInMeters": 0,
            "travelTimeInSeconds": 0,
            "point": {"latitude": 48.85634, "longitude": 2.3532},
            "pointIndex": 0,
            "instructionType": "LOCATION_DEPARTURE",
            "street": "Rue de Lobau",
            "maneuver": "DEPART",
            "message": "Partir de Rue de Lobau"
          },
          {
            "routeOffsetInMeters": 400,
            "travelTimeInSeconds": 60,
            "point": {"latitude": 48.858, "longitude": 2.355},
            "pointIndex": 3,
            "instructionType": "TURN",
            "street": "Rue de Rivoli",
            "maneuver": "TURN_LEFT",
            "message": "Tournez a gauche sur Rue de Rivoli"
          }
        ]
      }
    }
  ]
}
''';

void main() {
  group('parseTomTom', () {
    test('lit distance, durée, retard trafic et géométrie', () {
      final route = TomTomRoutingService.parseTomTom(_fixture).first;

      expect(route.distanceM, 1200);
      expect(route.duration, const Duration(seconds: 180));
      expect(route.trafficDelay, const Duration(seconds: 45));

      expect(route.points.length, 6);
      expect(route.points.first.lat, 48.85634);
      expect(route.points.first.lon, 2.3532);
      expect(route.points.last.lat, 48.86);
      expect(route.points.last.lon, 2.357);
    });

    test('déduit les manœuvres des instructions', () {
      final route = TomTomRoutingService.parseTomTom(_fixture).first;

      expect(route.maneuvers.length, 2);
      final depart = route.maneuvers.first;
      expect(depart.instruction, 'Partir de Rue de Lobau');
      expect(depart.beginPointIndex, 0);
      // Distance = écart d'offset jusqu'à l'instruction suivante.
      expect(depart.distanceM, 400);
      expect(depart.duration, const Duration(seconds: 60));

      final turn = route.maneuvers.last;
      expect(turn.instruction, 'Tournez a gauche sur Rue de Rivoli');
      expect(turn.beginPointIndex, 3);
      expect(turn.streetNames, ['Rue de Rivoli']);
      // Dernière manœuvre : distance = longueur totale - son offset.
      expect(turn.distanceM, 800);
    });

    test('repère péage et sections de trafic', () {
      final route = TomTomRoutingService.parseTomTom(_fixture).first;

      expect(route.hasTolls, isTrue);
      expect(route.hasFerries, isFalse);

      expect(route.congestion.length, 1);
      final jam = route.congestion.single;
      expect(jam.startIndex, 1);
      expect(jam.endIndex, 3);
      expect(jam.severity, 3);
    });

    test('réponse sans itinéraire → RoutingFailure.noRoute', () {
      expect(
        () => TomTomRoutingService.parseTomTom('{"routes": []}'),
        throwsA(
          isA<RoutingFailure>()
              .having((e) => e.kind, 'kind', RoutingFailureKind.noRoute),
        ),
      );
    });
  });
}
