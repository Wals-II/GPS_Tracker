import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:google_polyline_algorithm/google_polyline_algorithm.dart';
import 'package:gps_tracker/core/lane_guidance.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/routing/routing_service.dart';

/// Réponse Valhalla réduite mais structurellement fidèle.
///
/// La forme (`trip.legs[].shape`, `maneuvers[].length` en kilomètres,
/// `summary.time` en secondes) vient de la documentation de l'API ; c'est
/// elle qu'on doit décoder correctement.
String fakeValhallaJson({bool toll = false}) => jsonEncode({
      'trip': {
        'legs': [
          {
            // polyline6 encodant 3 points proches de la Tour Eiffel.
            'shape': _shape,
            'maneuvers': [
              {
                'instruction': 'Prenez la rue de Rivoli.',
                'verbal_pre_transition_instruction':
                    'Prenez la rue de Rivoli sur 200 mètres.',
                'street_names': ['Rue de Rivoli'],
                'length': 0.2,
                'time': 45,
                'begin_shape_index': 0,
                'type': 15,
                'toll': toll,
                // Deux voies : la gauche est la meilleure (active), la voie
                // gauche+tout-droit reste utilisable (valid).
                'lanes': [
                  {'directions': 8, 'active': 8},
                  {'directions': 10, 'valid': 8},
                ],
              },
              {
                'instruction': 'Vous êtes arrivé.',
                'length': 0.0,
                'time': 0,
                'begin_shape_index': 2,
              },
            ],
          },
        ],
        'summary': {'length': 1.5, 'time': 300},
      },
    });

/// Encodée par le paquet lui-même plutôt qu'écrite à la main : une chaîne
/// polyline forgée à la main est invérifiable et fausse silencieusement.
final _shape = encodePolyline(
  const [
    [48.8584, 2.2945],
    [48.8594, 2.2950],
    [48.8604, 2.2955],
  ],
  accuracyExponent: 6,
);

void main() {
  group('construction de la requête', () {
    Map<String, dynamic> costingOf(Map<String, dynamic> req) =>
        (req['costing_options'] as Map<String, dynamic>)[req['costing']]
            as Map<String, dynamic>;

    test('valeurs neutres par défaut', () {
      final req = ValhallaRoutingService.buildRequest(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.30),
        options: const RouteOptions(),
      );

      expect(req['costing'], 'auto');
      final c = costingOf(req);
      // 0.5 = neutre chez Valhalla. Surtout pas 1.0, qui provoquerait des
      // détours pour emprunter une autoroute à tout prix.
      expect(c['use_tolls'], 0.5);
      expect(c['use_highways'], 0.5);
      expect(c['use_ferry'], 0.5);
      expect(c.containsKey('shortest'), isFalse);
      expect(req['shape_format'], 'polyline6');
      expect(req['turn_lanes'], isTrue, reason: 'sans ce drapeau, pas de voies');
      expect((req['directions_options'] as Map)['language'], 'fr-FR');
    });

    test('les étapes intermédiaires s intercalent dans l ordre', () {
      final req = ValhallaRoutingService.buildRequest(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.31),
        options: const RouteOptions(),
        via: const [RoutePoint(48.86, 2.30), RoutePoint(48.865, 2.305)],
      );
      final locs = (req['locations'] as List).cast<Map>();
      expect(locs, hasLength(4), reason: 'départ + 2 étapes + destination');
      expect(locs.first['lat'], 48.85);
      expect(locs[1]['lat'], 48.86);
      expect(locs[2]['lat'], 48.865);
      expect(locs.last['lat'], 48.87);
    });

    test('sans étape, deux points seulement', () {
      final req = ValhallaRoutingService.buildRequest(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.31),
        options: const RouteOptions(),
      );
      expect((req['locations'] as List), hasLength(2));
    });

    test('éviter les péages met le curseur à zéro', () {
      final req = ValhallaRoutingService.buildRequest(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.30),
        options: const RouteOptions(avoidTolls: true),
      );
      expect(costingOf(req)['use_tolls'], 0.0);
      expect(costingOf(req)['use_highways'], 0.5, reason: 'ne pas déborder');
    });

    test('éviter autoroutes et ferries, indépendamment', () {
      final req = ValhallaRoutingService.buildRequest(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.30),
        options: const RouteOptions(avoidHighways: true, avoidFerries: true),
      );
      expect(costingOf(req)['use_highways'], 0.0);
      expect(costingOf(req)['use_ferry'], 0.0);
      expect(costingOf(req)['use_tolls'], 0.5);
    });

    test('le plus court ajoute shortest', () {
      final req = ValhallaRoutingService.buildRequest(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.30),
        options: const RouteOptions(preferShortest: true),
      );
      expect(costingOf(req)['shortest'], true);
    });

    test('le profil change le costing ET la clé des options', () {
      for (final profile in RouteProfile.values) {
        final req = ValhallaRoutingService.buildRequest(
          from: const RoutePoint(48.85, 2.29),
          to: const RoutePoint(48.87, 2.30),
          options: RouteOptions(profile: profile),
        );
        expect(req['costing'], profile.costing);
        // Le piège : Valhalla ignore silencieusement des options rangées
        // sous une clé qui ne correspond pas au costing demandé.
        expect(
          (req['costing_options'] as Map).keys.single,
          profile.costing,
          reason: 'options ignorées si la clé ne correspond pas',
        );
      }
    });

    test('les alternatives ne sont demandées que si > 0', () {
      final sans = ValhallaRoutingService.buildRequest(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.30),
        options: const RouteOptions(),
      );
      expect(sans.containsKey('alternates'), isFalse);

      final avec = ValhallaRoutingService.buildRequest(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.30),
        options: const RouteOptions(alternatives: 2),
      );
      expect(avec['alternates'], 2);
    });

    test('les deux extrémités sont envoyées dans l ordre', () {
      final req = ValhallaRoutingService.buildRequest(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.30),
        options: const RouteOptions(),
      );
      final locations = req['locations'] as List;
      expect(locations, hasLength(2));
      expect((locations.first as Map)['lat'], 48.85);
      expect((locations.last as Map)['lat'], 48.87);
    });
  });

  group('décodage de la réponse', () {
    test('polyligne, distances et durées', () {
      final route = ValhallaRoutingService.parseResponse(fakeValhallaJson());

      expect(route.points.length, 3);
      expect(route.points.first.lat, closeTo(48.8584, 0.0001));
      expect(route.points.first.lon, closeTo(2.2945, 0.0001));

      // Valhalla rend des kilomètres : sans conversion on afficherait 1,5 m.
      expect(route.distanceM, 1500);
      expect(route.duration, const Duration(minutes: 5));
      expect(route.distanceLabel, '1.5 km');
      expect(route.durationLabel, '5 min');
    });

    test('manœuvres, texte affiché et phrase vocale distincts', () {
      final route = ValhallaRoutingService.parseResponse(fakeValhallaJson());

      expect(route.maneuvers, hasLength(2));
      final first = route.maneuvers.first;
      expect(first.instruction, 'Prenez la rue de Rivoli.');
      expect(first.verbalInstruction, contains('200 mètres'));
      expect(first.streetNames, ['Rue de Rivoli']);
      expect(first.distanceM, closeTo(200, 0.01));
      expect(first.duration, const Duration(seconds: 45));
      // Le code de manœuvre est conservé : déduire l icône du texte français
      // casserait à la première reformulation côté serveur.
      expect(first.typeCode, 15);
    });

    test('une manœuvre sans code ne casse pas le décodage', () {
      final route = ValhallaRoutingService.parseResponse(fakeValhallaJson());
      // La seconde manœuvre du gabarit n a pas de champ `type`.
      expect(route.maneuvers.last.typeCode, isNull);
    });

    test('les voies de la manœuvre sont décodées', () {
      final lanes = ValhallaRoutingService.parseResponse(fakeValhallaJson())
          .maneuvers
          .first
          .lanes;
      expect(lanes, hasLength(2));
      expect(lanes[0].usage, LaneUsage.active);
      expect(lanes[0].serves, {LaneArrow.left});
      expect(lanes[1].usage, LaneUsage.valid);
      expect(lanes[1].arrows, {LaneArrow.left, LaneArrow.through});
    });

    test('une manœuvre sans voies renvoie une liste vide', () {
      expect(
        ValhallaRoutingService.parseResponse(fakeValhallaJson())
            .maneuvers
            .last
            .lanes,
        isEmpty,
      );
    });

    test('le péage est détecté sur les manœuvres', () {
      expect(
        ValhallaRoutingService.parseResponse(fakeValhallaJson()).hasTolls,
        isFalse,
      );
      expect(
        ValhallaRoutingService.parseResponse(fakeValhallaJson(toll: true))
            .hasTolls,
        isTrue,
      );
    });

    test('une réponse sans trajet lève noRoute, pas une erreur de format', () {
      expect(
        () => ValhallaRoutingService.parseResponse('{}'),
        throwsA(
          isA<RoutingFailure>().having(
            (e) => e.kind,
            'kind',
            RoutingFailureKind.noRoute,
          ),
        ),
      );
      expect(
        () => ValhallaRoutingService.parseResponse(
          jsonEncode({
            'trip': {'legs': []}
          }),
        ),
        throwsA(isA<RoutingFailure>()),
      );
    });
  });

  group('modèle pur', () {
    test('ETA calculée depuis un instant fourni, pas depuis now()', () {
      const route = NavRoute(
        points: [RoutePoint(48.85, 2.29), RoutePoint(48.87, 2.30)],
        distanceM: 1500,
        duration: Duration(minutes: 25),
      );
      final start = DateTime.utc(2026, 3, 14, 9, 30);
      expect(route.etaFrom(start), DateTime.utc(2026, 3, 14, 9, 55));
    });

    test('libellé de durée au-delà d une heure', () {
      const route = NavRoute(
        points: [RoutePoint(0, 0), RoutePoint(1, 1)],
        distanceM: 100000,
        duration: Duration(hours: 2, minutes: 7),
      );
      expect(route.durationLabel, '2 h 07');
    });

    test('la ligne droite reste un itinéraire valide', () {
      final route = NavRoute.straightLine(
        const RoutePoint(48.8584, 2.2945),
        const RoutePoint(48.8738, 2.2950),
      );
      expect(route.isEmpty, isFalse);
      expect(route.distanceM, closeTo(1713, 40));
      expect(route.maneuvers, hasLength(1));
    });
  });

  group('service factice', () {
    test('compte les appels et retient les dernières options', () async {
      final fake = FakeRoutingService();
      await fake.route(
        from: const RoutePoint(48.85, 2.29),
        to: const RoutePoint(48.87, 2.30),
        options: const RouteOptions(avoidTolls: true),
      );
      expect(fake.calls, 1);
      expect(fake.lastOptions?.avoidTolls, isTrue);
    });

    test('propage l erreur demandée', () {
      final fake = FakeRoutingService(
        error: const RoutingFailure(RoutingFailureKind.offline),
      );
      expect(
        () => fake.route(
          from: const RoutePoint(48.85, 2.29),
          to: const RoutePoint(48.87, 2.30),
        ),
        throwsA(isA<RoutingFailure>()),
      );
    });
  });
}
