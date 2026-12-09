// Preuve, sans réseau, de la requête « TOUS les radars du trajet » :
//   - couvre toute la polyline (couloir), pas seulement un point ;
//   - sous-échantillonne une polyline dense pour ne pas exploser Overpass ;
//   - garde toujours le premier et le dernier point ;
//   - retombe sur une requête ponctuelle si < 2 points.
//   flutter test test/osm_radar_route_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart' show RoutePoint;
import 'package:gps_tracker/routing/osm_radar_source.dart';

/// Nombre de coordonnées dans la clause `around:R,lat,lon,lat,lon,...`.
int coordCount(String query) {
  final m = RegExp(r'around:\d+,([-0-9.,]+)\)').firstMatch(query);
  if (m == null) return 0;
  return m.group(1)!.split(',').length ~/ 2;
}

void main() {
  group('requête radars le long du trajet', () {
    test('interroge un couloir autour de toute la polyline', () {
      final q = overpassQueryAlongRoute(
        const [RoutePoint(48.85, 2.29), RoutePoint(48.87, 2.35)],
        corridorM: 300,
      );
      expect(q, contains('node(around:300,'));
      expect(q, contains('[highway=speed_camera]'));
      expect(q, contains('48.85,2.29'));
      expect(q, contains('48.87,2.35'));
    });

    test('sous-échantillonne une polyline dense', () {
      // 200 points espacés d'environ 11 m (~2,2 km au total). Sans
      // sous-échantillonnage, 200 coords partiraient dans la requête.
      final dense = <RoutePoint>[
        for (var i = 0; i < 200; i++) RoutePoint(48.85 + i * 0.0001, 2.29),
      ];
      final q = overpassQueryAlongRoute(dense, minSpacingM: 400);
      final n = coordCount(q);
      expect(n, lessThan(20), reason: 'espacement ~400 m sur 2,2 km ≈ 6 points');
      expect(n, greaterThanOrEqualTo(2));
    });

    test('garde toujours le premier et le dernier point', () {
      final dense = <RoutePoint>[
        for (var i = 0; i < 200; i++) RoutePoint(48.85 + i * 0.0001, 2.29),
      ];
      final q = overpassQueryAlongRoute(dense, minSpacingM: 400);
      expect(q, contains('48.85,2.29')); // premier
      expect(q, contains('48.8699')); // dernier (48.85 + 199*0.0001)
    });

    test('plafonne le nombre de points', () {
      // 5 000 points très espacés : sans plafond, requête énorme.
      final huge = <RoutePoint>[
        for (var i = 0; i < 5000; i++) RoutePoint(48.0 + i * 0.01, 2.0),
      ];
      final q = overpassQueryAlongRoute(huge, maxPoints: 300);
      expect(coordCount(q), lessThanOrEqualTo(301));
    });

    test('moins de deux points : requête ponctuelle', () {
      final q = overpassQueryAlongRoute(const [RoutePoint(48.85, 2.29)]);
      expect(coordCount(q), 1);
      expect(q, contains('48.85,2.29'));
    });
  });

  group('requête radars sur TOUS les trajets', () {
    test('couvre actif + alternatives en une requête', () {
      final q = overpassQueryAlongRoutes(const [
        [RoutePoint(48.85, 2.29), RoutePoint(48.87, 2.35)], // actif
        [RoutePoint(48.80, 2.20), RoutePoint(48.90, 2.40)], // alternative
      ]);
      expect(q, contains('[highway=speed_camera]'));
      expect(q, contains('48.85,2.29'));
      expect(q, contains('48.87,2.35'));
      expect(q, contains('48.8,2.2'));
      expect(q, contains('48.9,2.4'));
    });

    test('plafonne le total de points sur plusieurs trajets', () {
      final routes = [
        for (var r = 0; r < 5; r++)
          [for (var i = 0; i < 500; i++) RoutePoint(48.0 + r + i * 0.01, 2.0)],
      ];
      final q = overpassQueryAlongRoutes(routes, maxTotal: 400);
      expect(coordCount(q), lessThanOrEqualTo(400));
    });

    test('ignore les trajets à moins de deux points', () {
      final q = overpassQueryAlongRoutes(const [
        [RoutePoint(48.85, 2.29)], // ignoré
        [RoutePoint(48.80, 2.20), RoutePoint(48.90, 2.40)],
      ]);
      expect(q, contains('48.8,2.2'));
      expect(q, contains('48.9,2.4'));
    });
  });
}
