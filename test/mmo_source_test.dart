// Preuve que la traduction du flux communautaire est correcte, sans réseau.
// Dart pur : tourne à l'identique sur toutes les plateformes.
//   flutter test test/mmo_source_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/marker_kind.dart';
import 'package:gps_tracker/routing/mmo_source.dart';

void main() {
  group('kindForAlert — types → catégories de l\'app', () {
    CommunityAlert a(String type, [String sub = '']) => CommunityAlert(
          uuid: 'x',
          type: type,
          subtype: sub,
          lat: 48.8,
          lon: 2.3,
          reportedAt: DateTime(2026),
        );

    test('police', () => expect(kindForAlert(a('POLICE')), MarkerKind.police));
    test('accident',
        () => expect(kindForAlert(a('ACCIDENT')), MarkerKind.accident));
    test('route fermée → travaux',
        () => expect(kindForAlert(a('ROAD_CLOSED')), MarkerKind.roadwork));
    test('animaux', () {
      expect(kindForAlert(a('HAZARD', 'HAZARD_ON_ROAD_ANIMALS')),
          MarkerKind.animals);
    });
    test('verglas → glissant', () {
      expect(kindForAlert(a('HAZARD', 'HAZARD_WEATHER_HAIL')),
          MarkerKind.slippery);
    });
    test('nid-de-poule → obstacle', () {
      expect(kindForAlert(a('HAZARD', 'HAZARD_ON_ROAD_POT_HOLE')),
          MarkerKind.obstacle);
    });
    test('danger générique',
        () => expect(kindForAlert(a('HAZARD')), MarkerKind.hazard));
    test('embouteillage ignoré (pour la suite)',
        () => expect(kindForAlert(a('JAM')), isNull));
    test('bavardage ignoré',
        () => expect(kindForAlert(a('CHIT_CHAT')), isNull));
  });

  group('tryParse — robuste aux champs manquants', () {
    test('objet complet', () {
      final a = CommunityAlert.tryParse({
        'uuid': 'abc',
        'type': 'POLICE',
        'subtype': 'POLICE_VISIBLE',
        'location': {'x': 2.35, 'y': 48.86},
        'pubMillis': 1757000000000,
        'street': 'A13',
      });
      expect(a, isNotNull);
      expect(a!.lat, 48.86);
      expect(a.lon, 2.35);
      expect(a.reportedAt.millisecondsSinceEpoch, 1757000000000);
    });

    test('coordonnées manquantes → null, pas de crash',
        () => expect(
            CommunityAlert.tryParse({'uuid': 'x', 'type': 'POLICE'}), isNull));
    test('uuid manquant → null', () {
      expect(
        CommunityAlert.tryParse({
          'type': 'POLICE',
          'location': {'x': 2.0, 'y': 48.0},
        }),
        isNull,
      );
    });
  });

  group('intentsFromFeed — filtre et convertit', () {
    test('ne garde que les alertes exploitables et catégorisées', () {
      final out = intentsFromFeed({
        'alerts': [
          {
            'uuid': '1',
            'type': 'POLICE',
            'location': {'x': 2.3, 'y': 48.8},
            'pubMillis': 1757000000000,
          },
          {
            'uuid': '2',
            'type': 'JAM',
            'location': {'x': 2.3, 'y': 48.8},
          },
          {'uuid': '3', 'type': 'ACCIDENT'},
        ],
      });
      expect(out.length, 1);
      expect(out.single.kind, MarkerKind.police);
      expect(out.single.externalKey, 'mmo:1');
    });

    test('réponse vide ou malformée → liste vide, jamais d\'exception', () {
      expect(intentsFromFeed({}), isEmpty);
      expect(intentsFromFeed({'alerts': 'pas une liste'}), isEmpty);
    });
  });

  group('externalUuidOf — distingue repère externe et perso', () {
    test('note du flux', () => expect(externalUuidOf('mmo:42'), '42'));
    test('note perso', () => expect(externalUuidOf('Radar chez maman'), isNull));
    test('note nulle', () => expect(externalUuidOf(null), isNull));
  });
}
