import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/then_maneuver.dart';

Maneuver _m(String instruction, double distanceM, int begin) => Maneuver(
      instruction: instruction,
      distanceM: distanceM,
      duration: Duration(seconds: distanceM.isFinite ? distanceM ~/ 10 : 0),
      beginPointIndex: begin,
    );

void main() {
  group('manœuvre enchaînée', () {
    test('deux virages rapprochés s annoncent ensemble', () {
      final sortie = _m('Prenez la sortie', 60, 4);
      final rond = _m('Au rond-point, deuxième sortie', 900, 9);
      expect(chainedManeuver([sortie, rond], sortie), same(rond));
    });

    test('une manœuvre lointaine n encombre pas l écran', () {
      final toutDroit = _m('Continuez', 2500, 4);
      final droite = _m('Tournez à droite', 300, 40);
      expect(chainedManeuver([toutDroit, droite], toutDroit), isNull);
    });

    test('le seuil se règle, et se teste à sa borne', () {
      final a = _m('Continuez', kChainedManeuverM, 0);
      final b = _m('Tournez', 100, 5);
      expect(chainedManeuver([a, b], a), same(b));

      final c = _m('Continuez', kChainedManeuverM + 1, 0);
      expect(chainedManeuver([c, b], c), isNull);
    });

    test('la dernière manœuvre n a pas de suite', () {
      final arrivee = _m('Vous êtes arrivé', 0, 12);
      expect(chainedManeuver([_m('Tournez', 50, 3), arrivee], arrivee), isNull);
    });

    test('sans manœuvre courante, rien à enchaîner', () {
      expect(chainedManeuver([_m('Tournez', 50, 3)], null), isNull);
    });

    test('une manœuvre étrangère à la liste ne rend rien', () {
      expect(chainedManeuver([_m('Tournez', 50, 3)], _m('Ailleurs', 50, 99)),
          isNull);
    });

    test('une copie équivalente est retrouvée par son index de départ', () {
      // L avancement peut rendre une instance reconstruite : la retrouver
      // par identité seule laisserait le « puis » disparaître.
      final premier = _m('Tournez', 80, 3);
      final second = _m('Puis à droite', 500, 7);
      final copie = _m('Tournez', 80, 3);
      expect(chainedManeuver([premier, second], copie), same(second));
    });

    test('une distance non finie ne déclenche pas d enchaînement', () {
      final bancal = _m('Continuez', double.nan, 0);
      final suite = _m('Tournez', 100, 5);
      expect(chainedManeuver([bancal, suite], bancal), isNull);
    });
  });
}
