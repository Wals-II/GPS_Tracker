import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/speed_limit.dart';
import 'package:gps_tracker/routing/speed_limit_service.dart';

void main() {
  group('dépassement', () {
    test('sans limitation connue, aucun dépassement n est signalé', () {
      // « Inconnu » n est pas « pas de limite » : on ne peut rien conclure.
      expect(isOverLimit(50, null), isFalse);
      expect(isOverLimit(0, null), isFalse);
    });

    test('rouler à la limite exacte ne déclenche pas', () {
      // 50 km/h = 13,89 m/s. Sans marge, l alerte serait permanente et on
      // cesserait de la regarder.
      expect(isOverLimit(13.88, const SpeedLimit(kmh: 50)), isFalse);
    });

    test('la marge de 5 % absorbe l erreur du compteur', () {
      // 52 km/h sur une route à 50 : dans la marge.
      expect(isOverLimit(52 / 3.6, const SpeedLimit(kmh: 50)), isFalse);
      // 55 km/h : au-delà.
      expect(isOverLimit(55 / 3.6, const SpeedLimit(kmh: 50)), isTrue);
    });

    test('un net dépassement est signalé', () {
      expect(isOverLimit(40, const SpeedLimit(kmh: 90)), isTrue);
    });

    test('la marge est réglable', () {
      expect(
        isOverLimit(55 / 3.6, const SpeedLimit(kmh: 50), tolerance: 0.2),
        isFalse,
      );
    });
  });

  group('cadence d interrogation', () {
    final t0 = DateTime.utc(2026, 1, 1, 12);

    test('la première interrogation part tout de suite', () {
      expect(SpeedLimitPolicy().shouldRefresh(t0), isTrue);
    });

    test('on ne réinterroge pas avant le délai plancher', () {
      // Le serveur public est limité à environ une requête par seconde.
      final p = SpeedLimitPolicy()..markRequested(t0);
      p.advance(5000);
      expect(p.shouldRefresh(t0.add(const Duration(seconds: 5))), isFalse);
    });

    test('ni avant d avoir parcouru assez de route', () {
      // Une limitation ne change qu en changeant de route : rester sur place
      // ne justifie aucune requête.
      final p = SpeedLimitPolicy()..markRequested(t0);
      p.advance(20);
      expect(p.shouldRefresh(t0.add(const Duration(minutes: 5))), isFalse);
    });

    test('délai et distance atteints : on redemande', () {
      final p = SpeedLimitPolicy()..markRequested(t0);
      p.advance(200);
      expect(p.shouldRefresh(t0.add(const Duration(seconds: 25))), isTrue);
    });

    test('une interrogation remet le compteur de distance à zéro', () {
      final p = SpeedLimitPolicy()..markRequested(t0);
      p.advance(200);
      p.markRequested(t0.add(const Duration(seconds: 25)));
      expect(p.shouldRefresh(t0.add(const Duration(minutes: 2))), isFalse);
    });

    test('reset réarme tout', () {
      final p = SpeedLimitPolicy()..markRequested(t0);
      p.reset();
      expect(p.shouldRefresh(t0), isTrue);
    });
  });

  group('lecture de la réponse Valhalla', () {
    /// Forme réellement observée sur le serveur FOSSGIS.
    String body(List<Map<String, Object?>> edges) =>
        jsonEncode({'edges': edges});

    test('la limitation du dernier tronçon est retenue', () {
      // La trace est ordonnée dans le sens de la marche : sa fin est la
      // position actuelle, donc la route sur laquelle on se trouve.
      final limit = ValhallaSpeedLimitService.parseTraceAttributes(body([
        {'speed_limit': 30, 'names': ['Rue Varet']},
        {'speed_limit': 50, 'names': ['Avenue de Versailles']},
      ]));
      expect(limit?.kmh, 50);
      expect(limit?.roadName, 'Avenue de Versailles');
    });

    test('tronçon courant non tagué sur une AUTRE route : ne devine pas', () {
      // Le dernier tronçon (position actuelle) est une autre route, sans
      // maxspeed. On NE reprend PAS la limite du tronçon précédent, qui est
      // une route différente : afficher « 30 » ici trompait le conducteur.
      final limit = ValhallaSpeedLimitService.parseTraceAttributes(body([
        {'speed_limit': 30, 'names': ['Rue Varet']},
        {'names': ['chemin de service']},
      ]));
      expect(limit, isNull);
    });

    test('tronçon courant non tagué mais MÊME route : reprend la limite', () {
      // Même voie, simplement découpée en plusieurs arêtes dont l'une n'a pas
      // de tag : on garde la limite de la même route.
      final limit = ValhallaSpeedLimitService.parseTraceAttributes(body([
        {'speed_limit': 50, 'names': ['Avenue de Versailles']},
        {'names': ['Avenue de Versailles']},
      ]));
      expect(limit?.kmh, 50);
      expect(limit?.roadName, 'Avenue de Versailles');
    });

    test('aucune limitation connue rend null, pas zéro', () {
      // Relevé sur le serveur : les voies de desserte n ont pas de maxspeed.
      expect(
        ValhallaSpeedLimitService.parseTraceAttributes(body([
          {'speed_limit': null, 'names': null},
        ])),
        isNull,
      );
      expect(
        ValhallaSpeedLimitService.parseTraceAttributes(body([
          {'speed_limit': 0},
        ])),
        isNull,
      );
    });

    test('une réponse vide ou malformée ne fait pas planter', () {
      expect(ValhallaSpeedLimitService.parseTraceAttributes('{}'), isNull);
      expect(ValhallaSpeedLimitService.parseTraceAttributes('[]'), isNull);
      expect(
        ValhallaSpeedLimitService.parseTraceAttributes('{"edges":"bizarre"}'),
        isNull,
      );
    });

    test('un tronçon sans nom garde quand même sa limitation', () {
      final limit = ValhallaSpeedLimitService.parseTraceAttributes(body([
        {'speed_limit': 110},
      ]));
      expect(limit?.kmh, 110);
      expect(limit?.roadName, isNull);
    });
  });

  group('aucune supposition : seul un vrai maxspeed compte', () {
    String body(List<Map<String, Object?>> edges) =>
        jsonEncode({'edges': edges});

    test('sans maxspeed, on ne devine RIEN (pas de 50 sur autoroute)', () {
      // Le défaut dangereux corrigé : on affichait une limite estimée d'après
      // le type de route et le pays, fausse à trop d'endroits. Désormais :
      // pas de maxspeed relevé → rien.
      expect(
        ValhallaSpeedLimitService.parseTraceAttributes(
          body([
            {'road_class': 'motorway'},
            {'road_class': 'residential'},
          ]),
          countryCode: 'FR',
        ),
        isNull,
      );
    });

    test('un maxspeed relevé est bien retourné, jamais marqué estimé', () {
      final limit = ValhallaSpeedLimitService.parseTraceAttributes(
        body([
          {'speed_limit': 130, 'names': ['A6']},
        ]),
        countryCode: 'FR',
      );
      expect(limit?.kmh, 130);
      expect(limit?.estimated, isFalse);
    });
  });
}
