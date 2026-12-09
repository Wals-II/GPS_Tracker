import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/route_progress.dart';

/// Tracé partant de Paris vers le cap voulu, en points espacés de ~20 m.
List<RoutePoint> line(double bearingDeg, {int count = 10}) {
  const lat0 = 48.8566, lon0 = 2.3522;
  const stepM = 20.0;
  final rad = bearingDeg * math.pi / 180;
  return [
    for (var i = 0; i < count; i++)
      RoutePoint(
        lat0 + (i * stepM * math.cos(rad)) / 111195,
        lon0 + (i * stepM * math.sin(rad)) / (111195 * 0.6585),
      ),
  ];
}


void main() {
  group('cap de l itinéraire', () {
    test('un tracé plein nord donne 0°', () {
      final b = routeBearing(line(0), 0);
      expect(b, isNotNull);
      expect(b!, closeTo(0, 2));
    });

    test('un tracé plein est donne 90°', () {
      expect(routeBearing(line(90), 0)!, closeTo(90, 2));
    });

    test('un tracé plein sud donne 180°', () {
      expect(routeBearing(line(180), 0)!, closeTo(180, 2));
    });

    test('un tracé plein ouest donne 270°', () {
      expect(routeBearing(line(270), 0)!, closeTo(270, 2));
    });
  });

  group('robustesse', () {
    test('un tracé trop court pour être orienté rend null', () {
      expect(routeBearing(const [], 0), isNull);
      expect(routeBearing([const RoutePoint(48.85, 2.35)], 0), isNull);
    });

    test('deux points confondus rendent null plutôt qu un cap arbitraire', () {
      expect(
        routeBearing(const [RoutePoint(48.85, 2.35), RoutePoint(48.85, 2.35)], 0),
        isNull,
      );
    });

    test('un index hors bornes ne lève pas', () {
      expect(routeBearing(line(90), 999), isNotNull);
      expect(routeBearing(line(90), -5), isNotNull);
    });

    test('le cap suit le segment courant, pas le départ', () {
      // Coude : nord sur 5 points, puis est.
      final north = line(0, count: 5);
      final corner = north.last;
      final east = [
        for (var i = 1; i < 6; i++)
          RoutePoint(corner.lat, corner.lon + (i * 20.0) / (111195 * 0.6585)),
      ];
      final path = [...north, ...east];

      expect(routeBearing(path, 0)!, closeTo(0, 25),
          reason: 'au départ on regarde vers le nord');
      expect(routeBearing(path, 5)!, closeTo(90, 5),
          reason: 'après le coude on regarde vers l est');
    });

    test('la visée saute les micro-segments du tracé OSM', () {
      // Dix points à 2 m : chacun pris seul est dominé par le bruit de
      // numérisation. La visée à 30 m doit les traverser.
      const lat0 = 48.8566, lon0 = 2.3522;
      final tiny = [
        for (var i = 0; i < 40; i++)
          RoutePoint(lat0, lon0 + (i * 2.0) / (111195 * 0.6585)),
      ];
      expect(routeBearing(tiny, 0)!, closeTo(90, 2));
    });

    test('en fin de tracé, le dernier point reste la direction', () {
      // Moins de 30 m devant : il faut quand même une direction, sinon la
      // carte se remettrait au nord à l arrivée.
      final short = line(90, count: 2);
      expect(routeBearing(short, 0)!, closeTo(90, 3));
    });
  });

  group('portion restante du tracé', () {
    test('sans avancement connu, tout le tracé est rendu', () {
      final pts = line(90, count: 10);
      expect(remainingRoute(pts, null), same(pts));
    });

    test('un tracé trop court est rendu tel quel', () {
      const pts = [RoutePoint(48.85, 2.35)];
      expect(remainingRoute(pts, null), same(pts));
    });

    test('la portion parcourue disparaît', () {
      final pts = line(90, count: 10);
      final progress = RouteProgress(
        snapped: pts[4],
        segmentIndex: 4,
        deviationM: 0,
        remainingM: 100,
        traveledM: 80,
      );

      final rest = remainingRoute(pts, progress);
      // Position projetée, puis les points 5 à 9 : 6 au total.
      expect(rest, hasLength(6));
      expect(rest.last, pts.last);
    });

    test('le tracé repart de la position, sans trou devant le véhicule', () {
      final pts = line(90, count: 10);
      // Position au milieu du segment 3-4, pas sur un point du tracé.
      final between = RoutePoint(
        (pts[3].lat + pts[4].lat) / 2,
        (pts[3].lon + pts[4].lon) / 2,
      );
      final progress = RouteProgress(
        snapped: between,
        segmentIndex: 3,
        deviationM: 2,
        remainingM: 120,
        traveledM: 70,
      );

      final rest = remainingRoute(pts, progress);
      expect(rest.first, between,
          reason: 'commencer au point suivant laisserait la ligne détachée '
              'du véhicule');
      expect(rest[1], pts[4]);
    });

    test('en fin de tracé, il reste au moins la position et l arrivée', () {
      final pts = line(90, count: 10);
      final progress = RouteProgress(
        snapped: pts[8],
        segmentIndex: 99,
        deviationM: 0,
        remainingM: 5,
        traveledM: 200,
      );
      final rest = remainingRoute(pts, progress);
      expect(rest.length, greaterThanOrEqualTo(2));
      expect(rest.last, pts.last);
    });
  });
}
