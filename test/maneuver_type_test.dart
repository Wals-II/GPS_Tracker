import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/maneuver_type.dart';
import 'package:gps_tracker/core/route.dart';

void main() {
  group('correspondance Valhalla', () {
    test('les codes observés en conditions réelles sont tous couverts', () {
      // Relevés sur le serveur FOSSGIS pour Paris-Lyon, vélo et piéton.
      const observed = [1, 2, 4, 6, 8, 9, 10, 15, 16, 17, 18, 19, 20, 21,
        23, 24, 26, 27, 40];

      for (final code in observed) {
        expect(
          ManeuverType.fromValhalla(code),
          isNot(ManeuverType.none),
          reason: 'le code $code est renvoyé par le serveur et doit être '
              'reconnu, sinon la flèche affichée est générique',
        );
      }
    });

    test('gauche et droite ne sont pas inversées', () {
      // L'erreur la plus coûteuse possible : envoyer le conducteur du
      // mauvais côté à un carrefour.
      expect(ManeuverType.fromValhalla(10), ManeuverType.right);
      expect(ManeuverType.fromValhalla(15), ManeuverType.left);
      expect(ManeuverType.fromValhalla(9), ManeuverType.slightRight);
      expect(ManeuverType.fromValhalla(16), ManeuverType.slightLeft);
      expect(ManeuverType.fromValhalla(11), ManeuverType.sharpRight);
      expect(ManeuverType.fromValhalla(14), ManeuverType.sharpLeft);
      expect(ManeuverType.fromValhalla(23), ManeuverType.keepRight);
      expect(ManeuverType.fromValhalla(24), ManeuverType.keepLeft);
      expect(ManeuverType.fromValhalla(20), ManeuverType.exitRight);
      expect(ManeuverType.fromValhalla(21), ManeuverType.exitLeft);
    });

    test('départ et arrivée', () {
      for (final code in [1, 2, 3]) {
        expect(ManeuverType.fromValhalla(code), ManeuverType.start);
      }
      for (final code in [4, 5, 6]) {
        expect(ManeuverType.fromValhalla(code), ManeuverType.destination);
        expect(ManeuverType.fromValhalla(code).isArrival, isTrue);
      }
    });

    test('un code inconnu ne fait pas planter la navigation', () {
      expect(ManeuverType.fromValhalla(null), ManeuverType.none);
      expect(ManeuverType.fromValhalla(999), ManeuverType.none);
      expect(ManeuverType.fromValhalla(-1), ManeuverType.none);
    });

    test('chaque code de 0 à 43 donne un type défini', () {
      // Aucun trou dans la plage documentée : un trou produirait une flèche
      // générique là où Valhalla sait exactement quoi faire.
      for (var code = 1; code <= 43; code++) {
        expect(
          ManeuverType.fromValhalla(code),
          isNot(ManeuverType.none),
          reason: 'code $code non traité',
        );
      }
    });
  });

  group('classement des manœuvres', () {
    test('celles qui changent de direction', () {
      expect(ManeuverType.left.turns, isTrue);
      expect(ManeuverType.roundaboutEnter.turns, isTrue);
      expect(ManeuverType.uTurnRight.turns, isTrue);
      expect(ManeuverType.exitLeft.turns, isTrue);
    });

    test('celles qui ne font que confirmer la route', () {
      expect(ManeuverType.continueStraight.turns, isFalse);
      expect(ManeuverType.keepStraight.turns, isFalse);
      expect(ManeuverType.start.turns, isFalse);
      expect(ManeuverType.destination.turns, isFalse);
      expect(ManeuverType.merge.turns, isFalse);
    });
  });

  group('intégration au modèle', () {
    test('une manœuvre expose son type depuis son code', () {
      const m = Maneuver(
        instruction: 'Tournez à gauche.',
        distanceM: 100,
        duration: Duration(seconds: 20),
        typeCode: 15,
      );
      expect(m.type, ManeuverType.left);
    });

    test('sans code, le type reste indéterminé plutôt que deviné', () {
      const m = Maneuver(
        instruction: 'Tournez à gauche.',
        distanceM: 100,
        duration: Duration(seconds: 20),
      );
      // Volontaire : deviner à partir du texte est précisément ce qu'on
      // cherche à supprimer.
      expect(m.type, ManeuverType.none);
    });
  });
}
