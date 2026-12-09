import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/place.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/routing/geocoding_service.dart';

/// Réponse Photon réduite mais structurellement fidèle (GeoJSON).
String photonJson(List<Map<String, dynamic>> features) => jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        for (final f in features)
          {
            'type': 'Feature',
            'geometry': {
              'type': 'Point',
              // GeoJSON : [lon, lat], dans cet ordre.
              'coordinates': f['coords'],
            },
            'properties': f['props'],
          },
      ],
    });

void main() {
  group('décodage Photon', () {
    test('l ordre GeoJSON lon/lat est respecté', () {
      final places = PhotonGeocodingService.parseResponse(
        photonJson([
          {
            'coords': [2.2945, 48.8584],
            'props': {'name': 'Tour Eiffel', 'city': 'Paris'},
          },
        ]),
      );

      expect(places, hasLength(1));
      // L inversion lon/lat est l erreur classique : elle place le résultat
      // au large de la Somalie au lieu de Paris.
      expect(places.single.point.lat, 48.8584);
      expect(places.single.point.lon, 2.2945);
    });

    test('un lieu nommé garde son nom, la ville passe en contexte', () {
      final place = PhotonGeocodingService.parseResponse(
        photonJson([
          {
            'coords': [2.2945, 48.8584],
            'props': {
              'name': 'Tour Eiffel',
              'postcode': '75007',
              'city': 'Paris',
              'country': 'France',
              'osm_value': 'attraction',
            },
          },
        ]),
      ).single;

      expect(place.name, 'Tour Eiffel');
      expect(place.context, '75007, Paris, France');
      expect(place.label, 'Tour Eiffel, 75007, Paris, France');
      expect(place.kind, 'attraction');
    });

    test('sans nom, l adresse est reconstituée', () {
      final place = PhotonGeocodingService.parseResponse(
        photonJson([
          {
            'coords': [2.33, 48.86],
            'props': {
              'housenumber': '12',
              'street': 'Rue de la Paix',
              'city': 'Paris',
            },
          },
        ]),
      ).single;

      expect(place.name, '12 Rue de la Paix');
      expect(place.context, 'Paris');
    });

    test('sans numéro, la rue seule suffit', () {
      final place = PhotonGeocodingService.parseResponse(
        photonJson([
          {
            'coords': [2.33, 48.86],
            'props': {'street': 'Rue de la Paix', 'city': 'Paris'},
          },
        ]),
      ).single;
      expect(place.name, 'Rue de la Paix');
    });

    test('une ville ne se répète pas dans son propre contexte', () {
      final place = PhotonGeocodingService.parseResponse(
        photonJson([
          {
            'coords': [4.83, 45.76],
            'props': {'name': 'Lyon', 'city': 'Lyon', 'country': 'France'},
          },
        ]),
      ).single;

      expect(place.name, 'Lyon');
      // Surtout pas « Lyon, Lyon, France ».
      expect(place.context, 'France');
    });

    test('les entrées inexploitables sont ignorées, pas fatales', () {
      final places = PhotonGeocodingService.parseResponse(
        jsonEncode({
          'features': [
            // Géométrie absente.
            {'properties': {'name': 'Sans géométrie'}},
            // Coordonnées incomplètes.
            {
              'geometry': {'coordinates': [2.0]},
              'properties': {'name': 'Tronqué'},
            },
            // Aucun nom exploitable.
            {
              'geometry': {'coordinates': [2.0, 48.0]},
              'properties': <String, dynamic>{},
            },
            // Valide : doit survivre au milieu des cassés.
            {
              'geometry': {'coordinates': [2.2945, 48.8584]},
              'properties': {'name': 'Valide'},
            },
          ],
        }),
      );

      expect(places, hasLength(1));
      expect(places.single.name, 'Valide');
    });

    test('une réponse malformée rend une liste vide sans lever', () {
      expect(PhotonGeocodingService.parseResponse('{}'), isEmpty);
      expect(PhotonGeocodingService.parseResponse('[]'), isEmpty);
      expect(
        PhotonGeocodingService.parseResponse(jsonEncode({'features': 'oups'})),
        isEmpty,
      );
    });
  });

  group('service factice', () {
    test('une requête trop courte ne part pas', () async {
      final fake = FakeGeocodingService(results: [_paris]);
      expect(await fake.search('a'), isEmpty);
      expect(await fake.search('  '), isEmpty);
      expect(await fake.search('pa'), hasLength(1));
    });

    test('la position courante est transmise pour biaiser les résultats',
        () async {
      final fake = FakeGeocodingService(results: [_paris]);
      await fake.search('gare', near: const RoutePoint(48.85, 2.29));

      // Sans ce biais, « gare » renvoie des gares à l autre bout du monde.
      expect(fake.lastNear?.lat, 48.85);
      expect(fake.lastQuery, 'gare');
    });

    test('la limite est respectée', () async {
      final fake = FakeGeocodingService(
        results: List.generate(
          10,
          (i) => Place(point: const RoutePoint(0, 0), name: 'lieu $i'),
        ),
      );
      expect(await fake.search('lieu', limit: 3), hasLength(3));
    });
  });

  group('panne distincte de l absence de résultat', () {
    test('une recherche qui échoue le dit', () async {
      final fake = FakeGeocodingService(results: [_paris])..failing = true;
      final outcome = await fake.searchDetailed('Lyon');

      expect(outcome.failed, isTrue);
      expect(outcome.places, isEmpty);
      // `isEmpty` ne doit PAS être vrai en cas de panne : c'est ce qui
      // distingue « rien trouvé » de « impossible de chercher », et c'est
      // cette confusion qui affichait « Aucun résultat » sur une coupure.
      expect(outcome.isEmpty, isFalse);
    });

    test('une recherche sans résultat n est pas une panne', () async {
      final fake = FakeGeocodingService();
      final outcome = await fake.searchDetailed('zzzzz');

      expect(outcome.failed, isFalse);
      expect(outcome.isEmpty, isTrue);
    });

    test('search rend simplement la liste, panne ou non', () async {
      final fake = FakeGeocodingService(results: [_paris]);
      expect(await fake.search('paris'), hasLength(1));

      fake.failing = true;
      expect(await fake.search('paris'), isEmpty);
    });
  });
}

const _paris = Place(point: RoutePoint(48.8584, 2.2945), name: 'Paris');
