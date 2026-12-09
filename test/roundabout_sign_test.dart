import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/maneuver_label.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/voice_cue.dart';
import 'package:gps_tracker/routing/routing_service.dart';

/// Reponse reduite, aux formes reellement observees sur le serveur FOSSGIS.
String tripWith(List<Map<String, Object?>> maneuvers) => jsonEncode({
      'trip': {
        'legs': [
          {'shape': '_ibE_seK_seK_seK', 'maneuvers': maneuvers},
        ],
        'summary': {'length': 10.0, 'time': 600},
      },
    });

void main() {
  group('lecture du rond-point', () {
    test('le compte de sorties est lu', () {
      // Releve tel quel : « Entrez dans le rond-point et prenez la 3eme
      // sortie dans Boulevard Henri Barbusse. »
      final route = ValhallaRoutingService.parseResponse(tripWith([
        {
          'type': 26,
          'instruction': 'Entrez dans le rond-point.',
          'roundabout_exit_count': 3,
          'street_names': ['Boulevard Henri Barbusse'],
          'length': 0.2,
          'time': 20,
        },
      ]));
      expect(route.maneuvers.single.roundaboutExit, 3);
    });

    test('une manoeuvre ordinaire n a pas de sortie de rond-point', () {
      final route = ValhallaRoutingService.parseResponse(tripWith([
        {'type': 15, 'instruction': 'Tournez a gauche.', 'length': 0.2, 'time': 20},
      ]));
      expect(route.maneuvers.single.roundaboutExit, isNull);
    });
  });

  group('lecture des panneaux', () {
    test('numero, route et destination sont lus', () {
      // Releve tel quel sur une sortie de voie rapide.
      final route = ValhallaRoutingService.parseResponse(tripWith([
        {
          'type': 20,
          'instruction': 'Prenez la sortie.',
          'length': 0.5,
          'time': 30,
          'sign': {
            'exit_number_elements': [
              {'text': '5'},
            ],
            'exit_branch_elements': [
              {'text': 'N 12', 'consecutive_count': 1},
            ],
            'exit_toward_elements': [
              {'text': 'Saint-Cyr-l’École'},
              {'text': 'Rambouillet'},
            ],
          },
        },
      ]));
      final sign = route.maneuvers.single.sign!;
      expect(sign.exitNumber, '5');
      expect(sign.branches, ['N 12']);
      expect(sign.towards, ['Saint-Cyr-l’École', 'Rambouillet']);
      expect(sign.firstToward, 'Saint-Cyr-l’École');
    });

    test('un panneau vide ne compte pas pour un panneau', () {
      // Le serveur renvoie `sign: {}` pour presque chaque manoeuvre : le
      // garder ferait croire a un panneau la ou il n y en a pas.
      final route = ValhallaRoutingService.parseResponse(tripWith([
        {'type': 15, 'instruction': 'Tournez.', 'length': 0.2, 'time': 20, 'sign': <String, Object?>{}},
      ]));
      expect(route.maneuvers.single.sign, isNull);
    });
  });

  group('ce qui est dit et affiche', () {
    Maneuver roundabout(int exit, {List<String> streets = const []}) => Maneuver(
          instruction: 'Entrez dans le rond-point.',
          distanceM: 200,
          duration: const Duration(seconds: 20),
          typeCode: 26,
          roundaboutExit: exit,
          streetNames: streets,
        );

    test('la voix dit quelle sortie prendre', () {
      final phrase = VoiceGuide.phraseFor(roundabout(3), CueDistance.near, 300);
      expect(phrase, contains('3'));
      expect(phrase, contains('sortie'));
    });

    test('la premiere sortie se dit en toutes lettres', () {
      final phrase = VoiceGuide.phraseFor(roundabout(1), CueDistance.near, 300);
      expect(phrase, contains('première'));
    });

    test('la carte affiche la sortie, pas le rond-point', () {
      final label = maneuverLabel(roundabout(3, streets: ['Bd Henri Barbusse']));
      expect(label.action, '3e sortie');
      expect(label.street, 'Bd Henri Barbusse');
    });

    test('sans compte de sorties, on ne l invente pas', () {
      const plain = Maneuver(
        instruction: 'Entrez dans le rond-point.',
        distanceM: 200,
        duration: Duration(seconds: 20),
        typeCode: 26,
      );
      expect(maneuverLabel(plain).action, 'Prendre le rond-point');
      expect(VoiceGuide.phraseFor(plain, CueDistance.near, 300),
          isNot(contains('sortie')));
    });

    test('la sortie de voie rapide dit son numero et sa destination', () {
      const exit = Maneuver(
        instruction: 'Prenez la sortie.',
        distanceM: 500,
        duration: Duration(seconds: 30),
        typeCode: 20,
        sign: ManeuverSign(
          exitNumber: '5',
          branches: ['N 12'],
          towards: ['Rambouillet'],
        ),
      );
      final label = maneuverLabel(exit);
      expect(label.action, 'Sortie 5');
      expect(label.street, 'Rambouillet');

      final phrase = VoiceGuide.phraseFor(exit, CueDistance.near, 300);
      expect(phrase, contains('sortie 5'));
      expect(phrase, contains('Rambouillet'));
    });
  });
}
