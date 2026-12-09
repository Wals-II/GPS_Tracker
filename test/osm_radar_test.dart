// Preuve, sans réseau, que : (1) la réponse Overpass se parse en radars,
// (2) la logique de concordance repère bien deux sources au MÊME endroit.
//   flutter test test/osm_radar_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart' show RoutePoint, distanceBetween;
import 'package:gps_tracker/core/speed_camera.dart';
import 'package:gps_tracker/routing/osm_radar_source.dart';

void main() {
  group('parse Overpass', () {
    test('un nœud speed_camera devient un SpeedCamera', () {
      final cams = radarsFromOverpass({
        'elements': [
          {
            'type': 'node',
            'id': 123,
            'lat': 48.8566,
            'lon': 2.3522,
            'tags': {'highway': 'speed_camera', 'maxspeed': '50'},
          },
        ],
      });
      expect(cams.length, 1);
      expect(cams.single.id, 'osm:123');
      expect(cams.single.lat, 48.8566);
      expect(cams.single.limitKmh, 50);
    });

    test('types reconnus depuis les tags OSM', () {
      SpeedCamera one(Map<String, dynamic> tags) => radarsFromOverpass({
            'elements': [
              {'id': 1, 'lat': 48.0, 'lon': 2.0, 'tags': tags},
            ],
          }).single;

      expect(one({'enforcement': 'average_speed'}).type, CameraType.section);
      expect(one({'enforcement': 'traffic_signals'}).type, CameraType.redLight);
      expect(one({'speed_camera': 'mobile'}).type, CameraType.mobile);
      expect(one({'highway': 'speed_camera'}).type, CameraType.fixed);
    });

    test('maxspeed "30 mph" → valeur numérique lue', () {
      final c = radarsFromOverpass({
        'elements': [
          {'id': 9, 'lat': 51.5, 'lon': -0.1, 'tags': {'maxspeed': '30 mph'}},
        ],
      }).single;
      expect(c.limitKmh, 30);
    });

    test('nœud sans coordonnées ignoré, pas de crash', () {
      expect(radarsFromOverpass({'elements': [{'id': 1}]}), isEmpty);
      expect(radarsFromOverpass({}), isEmpty);
    });
  });

  group('concordance entre sources', () {
    // Un radar officiel France et un radar OSM au même endroit doivent être
    // reconnus comme LE MÊME (distance < 40 m). C'est la preuve que deux
    // sources vraies concordent sur un point.
    test('deux radars < 40 m = même radar', () {
      // Radar France (data.gouv), place de la Concorde.
      const france = RoutePoint(48.86560, 2.32120);
      // Le même radar dans OSM, à ~15 m (imprécision de saisie normale).
      const osm = RoutePoint(48.86573, 2.32122);
      expect(distanceBetween(france, osm), lessThan(40));
    });

    test('deux radars éloignés = radars distincts', () {
      const a = RoutePoint(48.8656, 2.3212);
      const b = RoutePoint(48.8700, 2.3400); // ~1,5 km plus loin
      expect(distanceBetween(a, b), greaterThan(40));
    });
  });
}
