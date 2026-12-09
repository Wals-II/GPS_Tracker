import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/features/map/map_geojson.dart';

GeoSample sample(double lat, double lon, {double accuracy = 8}) => GeoSample(
      lat: lat,
      lon: lon,
      accuracyM: accuracy,
      recordedAt: DateTime.utc(2026, 1, 1),
    );

Map<String, dynamic> decode(String s) =>
    jsonDecode(s) as Map<String, dynamic>;

List<dynamic> featuresOf(String s) => decode(s)['features'] as List<dynamic>;

void main() {
  group('lignes', () {
    test('l ordre GeoJSON est [lon, lat]', () {
      final json = trackGeoJson([sample(48.8584, 2.2945), sample(48.86, 2.30)]);
      final coords = ((featuresOf(json).first as Map)['geometry']
          as Map)['coordinates'] as List;

      // L inversion enverrait le tracé au large de la Somalie.
      expect((coords.first as List)[0], 2.2945, reason: 'longitude en premier');
      expect((coords.first as List)[1], 48.8584, reason: 'latitude en second');
    });

    test('moins de deux points ne fait pas une ligne', () {
      expect(featuresOf(trackGeoJson([])), isEmpty);
      expect(featuresOf(trackGeoJson([sample(48.85, 2.29)])), isEmpty);
      expect(featuresOf(routeGeoJson([const RoutePoint(48.85, 2.29)])), isEmpty);
    });

    test('deux points suffisent', () {
      final json = routeGeoJson(const [
        RoutePoint(48.85, 2.29),
        RoutePoint(48.86, 2.30),
      ]);
      expect(featuresOf(json), hasLength(1));
      final geometry = (featuresOf(json).first as Map)['geometry'] as Map;
      expect(geometry['type'], 'LineString');
      expect((geometry['coordinates'] as List), hasLength(2));
    });

    test('l ordre des points est préservé', () {
      final json = trackGeoJson([
        sample(48.80, 2.20),
        sample(48.85, 2.25),
        sample(48.90, 2.30),
      ]);
      final coords = ((featuresOf(json).first as Map)['geometry']
          as Map)['coordinates'] as List;
      expect((coords[0] as List)[1], 48.80);
      expect((coords[2] as List)[1], 48.90);
    });
  });

  group('cercle d incertitude', () {
    test('sans position ou sans précision, rien à dessiner', () {
      expect(featuresOf(accuracyGeoJson(null, 50)), isEmpty);
      expect(featuresOf(accuracyGeoJson(sample(48.85, 2.29), null)), isEmpty);
      expect(featuresOf(accuracyGeoJson(sample(48.85, 2.29), 0)), isEmpty);
      // Une précision négative est absurde : ne rien dessiner plutôt que
      // produire une géométrie retournée.
      expect(featuresOf(accuracyGeoJson(sample(48.85, 2.29), -5)), isEmpty);
    });

    test('un polygone fermé de 64 côtés', () {
      final json = accuracyGeoJson(sample(48.8584, 2.2945), 120);
      final geometry = (featuresOf(json).first as Map)['geometry'] as Map;

      expect(geometry['type'], 'Polygon');
      // Un polygone est une LISTE d anneaux, pas un anneau.
      final rings = geometry['coordinates'] as List;
      expect(rings, hasLength(1));
      expect(rings.first as List, hasLength(65));
    });
  });

  group('repères', () {
    test('chaque repère porte son identifiant', () {
      final json = markersGeoJson(const [
        (id: 7, lat: 48.85, lon: 2.29, kind: 'danger'),
        (id: 12, lat: 48.86, lon: 2.30, kind: 'ecole'),
      ]);

      final features = featuresOf(json);
      expect(features, hasLength(2));
      expect(((features.first as Map)['properties'] as Map)['id'], 7);
      expect(((features.last as Map)['properties'] as Map)['kind'], 'ecole');
    });

    test('liste vide donne une collection vide, pas une erreur', () {
      expect(featuresOf(markersGeoJson(const [])), isEmpty);
    });

    test('les coordonnées des repères suivent aussi l ordre lon/lat', () {
      final json = markersGeoJson(const [
        (id: 1, lat: 48.8584, lon: 2.2945, kind: 'danger'),
      ]);
      final coords = ((featuresOf(json).first as Map)['geometry']
          as Map)['coordinates'] as List;
      expect(coords[0], 2.2945);
      expect(coords[1], 48.8584);
    });
  });

  group('identifiant d une feature touchée', () {
    test('forme mobile : propriétés imbriquées', () {
      expect(markerIdOf({'properties': {'id': 42}}), 42);
    });

    test('forme web : identifiant à plat', () {
      expect(markerIdOf({'id': 42}), 42);
    });

    test('un identifiant numérique ou textuel est accepté', () {
      expect(markerIdOf({'properties': {'id': 42.0}}), 42);
      expect(markerIdOf({'properties': {'id': '42'}}), 42);
    });

    test('une feature inexploitable ne fait pas planter', () {
      expect(markerIdOf(null), isNull);
      expect(markerIdOf('pas une feature'), isNull);
      expect(markerIdOf(const {}), isNull);
      expect(markerIdOf({'properties': {'id': 'abc'}}), isNull);
      expect(markerIdOf({'properties': 'cassé'}), isNull);
    });

    test('aller-retour : ce qu on encode est ce qu on relit', () {
      final json = markersGeoJson(const [
        (id: 99, lat: 48.85, lon: 2.29, kind: 'travaux'),
      ]);
      expect(markerIdOf(featuresOf(json).first), 99);
    });
  });

  group('point unique', () {
    test('sans coordonnées, rien à dessiner', () {
      // Laisser la source telle quelle figerait le marqueur à sa dernière
      // position connue — pire que de ne rien montrer.
      expect(featuresOf(pointGeoJson(null, null)), isEmpty);
      expect(featuresOf(pointGeoJson(48.85, null)), isEmpty);
      expect(featuresOf(pointGeoJson(null, 2.29)), isEmpty);
    });

    test('une seule feature, en ordre lon/lat', () {
      final features = featuresOf(pointGeoJson(48.8584, 2.2945));
      expect(features, hasLength(1));

      final coords = ((features.single as Map)['geometry']
          as Map)['coordinates'] as List;
      expect(coords[0], 2.2945);
      expect(coords[1], 48.8584);
    });
  });

  group('encombrements', () {
    const route = [
      RoutePoint(48.8500, 2.2900),
      RoutePoint(48.8510, 2.2900),
      RoutePoint(48.8520, 2.2900),
      RoutePoint(48.8530, 2.2900),
    ];

    test('une section devient une ligne portant sa sévérité', () {
      final features = featuresOf(
        congestionGeoJson(route, const [
          CongestionSection(startIndex: 1, endIndex: 3, severity: 2),
        ]),
      );
      expect(features, hasLength(1));
      final f = features.single as Map;
      expect((f['properties'] as Map)['sev'], 2);
      final coords = (f['geometry'] as Map)['coordinates'] as List;
      // sublist(1, 3+1) → 3 points, en ordre lon/lat.
      expect(coords, hasLength(3));
      expect(coords.first[0], 2.2900);
      expect(coords.first[1], 48.8510);
    });

    test('index hors plage bornés, sections dégénérées écartées', () {
      final features = featuresOf(
        congestionGeoJson(route, const [
          // endIndex au-delà du tracé : borné au dernier point.
          CongestionSection(startIndex: 2, endIndex: 99, severity: 4),
          // Réduite à un point : pas une ligne, écartée.
          CongestionSection(startIndex: 1, endIndex: 1, severity: 1),
        ]),
      );
      expect(features, hasLength(1));
      final coords =
          ((features.single as Map)['geometry'] as Map)['coordinates'] as List;
      // 2 → 3 (dernier index), soit 2 points.
      expect(coords, hasLength(2));
    });

    test('tracé trop court : rien à dessiner', () {
      expect(
        featuresOf(congestionGeoJson(const [RoutePoint(48.85, 2.29)],
            const [CongestionSection(startIndex: 0, endIndex: 1, severity: 1)])),
        isEmpty,
      );
    });
  });
}
