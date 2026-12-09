import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_circle.dart';
import 'package:gps_tracker/core/trip_stats.dart';

void main() {
  group('anneau géodésique', () {
    test('l anneau est fermé, comme l exige GeoJSON', () {
      final ring = accuracyRing(48.8584, 2.2945, 100, steps: 64);
      expect(ring, hasLength(65));
      expect(ring.first, ring.last);
    });

    test('chaque sommet est à la bonne distance du centre', () {
      const lat = 48.8584;
      const lon = 2.2945;
      const radius = 150.0;

      for (final point in accuracyRing(lat, lon, radius)) {
        final d = haversineM(lat, lon, point[1], point[0]);
        // 0,5 % de tolérance : l anneau est un polygone, pas un cercle.
        expect(d, closeTo(radius, radius * 0.005));
      }
    });

    test('l ordre GeoJSON est [lon, lat]', () {
      final ring = accuracyRing(48.8584, 2.2945, 100);
      for (final p in ring) {
        // Une inversion placerait le cercle au large de la Somalie.
        expect(p[0], closeTo(2.2945, 0.01), reason: 'longitude en premier');
        expect(p[1], closeTo(48.8584, 0.01), reason: 'latitude en second');
      }
    });

    test('la correction de latitude évite une ellipse', () {
      const lat = 48.8584;
      final ring = accuracyRing(lat, 2.2945, 1000, steps: 4);

      // steps=4 : est, nord, ouest, sud, puis retour à l est.
      final east = ring[0];
      final north = ring[1];

      final dLon = (east[0] - 2.2945).abs();
      final dLat = (north[1] - lat).abs();

      // Sans la correction, dLon vaudrait dLat et le cercle serait 1,5 fois
      // trop large en est-ouest sous nos latitudes.
      expect(dLon / dLat, closeTo(1 / 0.6587, 0.02));

      // Et la preuve par la distance : les deux doivent valoir 1000 m.
      expect(haversineM(lat, 2.2945, east[1], east[0]), closeTo(1000, 5));
      expect(haversineM(lat, 2.2945, north[1], north[0]), closeTo(1000, 5));
    });

    test('correct à l équateur comme en haute latitude', () {
      for (final lat in [0.0, 45.0, 70.0, -33.0]) {
        for (final point in accuracyRing(lat, 10, 500, steps: 16)) {
          expect(
            haversineM(lat, 10, point[1], point[0]),
            closeTo(500, 3),
            reason: 'latitude $lat',
          );
        }
      }
    });

    test('un pôle ne fait pas exploser le calcul', () {
      final ring = accuracyRing(89.999, 0, 100);
      expect(ring, hasLength(65));
      for (final p in ring) {
        expect(p[0].isFinite, isTrue);
        expect(p[1].isFinite, isTrue);
      }
    });

    test('plus de côtés, plus proche du vrai cercle', () {
      // Les sommets sont par construction exactement sur le cercle, quel que
      // soit le nombre de côtés. Ce qui s améliore, c est le MILIEU des
      // arêtes, qui coupe à l intérieur : c est lui qu il faut mesurer.
      double midpointError(int steps) {
        final ring = accuracyRing(48.85, 2.29, 200, steps: steps);
        var worst = 0.0;
        for (var i = 0; i < ring.length - 1; i++) {
          final midLon = (ring[i][0] + ring[i + 1][0]) / 2;
          final midLat = (ring[i][1] + ring[i + 1][1]) / 2;
          final e = (haversineM(48.85, 2.29, midLat, midLon) - 200).abs();
          if (e > worst) worst = e;
        }
        return worst;
      }

      expect(midpointError(64), lessThan(midpointError(8)));
      // À 64 côtés, l écart maximal mesuré est de 0,47 m sur 200 m,
      // soit 0,23 % — très en dessous de l incertitude GPS qu on dessine.
      expect(midpointError(64), lessThan(200 * 0.003));
    });
  });

  group('enveloppe GeoJSON', () {
    test('structure conforme, prête pour une source MapLibre', () {
      final json = accuracyCircleGeoJson(48.8584, 2.2945, 75);

      expect(json['type'], 'FeatureCollection');
      final features = json['features'] as List;
      expect(features, hasLength(1));

      final feature = features.single as Map<String, dynamic>;
      expect(feature['type'], 'Feature');
      expect((feature['properties'] as Map)['radius_m'], 75);

      final geometry = feature['geometry'] as Map<String, dynamic>;
      expect(geometry['type'], 'Polygon');
      // Un polygone GeoJSON est une LISTE d anneaux, pas un anneau.
      final rings = geometry['coordinates'] as List;
      expect(rings, hasLength(1));
      expect((rings.single as List), hasLength(65));
    });
  });
}
