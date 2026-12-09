import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/maneuver_label.dart';
import 'package:gps_tracker/core/maneuver_type.dart';
import 'package:gps_tracker/core/route.dart';

Maneuver m(String text, {int? code, List<String> streets = const []}) => Maneuver(
      instruction: text,
      distanceM: 100,
      duration: const Duration(seconds: 20),
      typeCode: code,
      streetNames: streets,
    );

void main() {
  group('libelle court', () {
    test('la phrase interminable du serveur est remplacee', () {
      // Relevee telle quelle en navigation, et tronquee en plein mot sur
      // un ecran de telephone.
      final label = maneuverLabel(m(
        'Faites demi-tour à gauche à Quai Jacques Chirac pour rester sur '
        'Quai Jacques Chirac.',
        code: 13,
        streets: ['Quai Jacques Chirac'],
      ));
      expect(label.action, 'Faire demi-tour');
      expect(label.street, isNull, reason: 'un demi-tour ne nomme pas la voie');
    });

    test('action et lieu sont separes', () {
      final label = maneuverLabel(
          m('Tournez à gauche.', code: 15, streets: ['Rue des Caves', 'D 70']));
      expect(label.action, 'Tourner à gauche');
      expect(label.street, 'Rue des Caves');
    });

    test('un seul nom de voie, pas tous', () {
      final label = maneuverLabel(
          m('Peu importe.', code: 10, streets: ['Avenue de Suffren', 'D 7']));
      expect(label.street, 'Avenue de Suffren');
    });

    test('sans nom de voie, seule l action reste', () {
      expect(maneuverLabel(m('Peu importe.', code: 10)).street, isNull);
    });

    test('on ne nomme pas la voie a l arrivee', () {
      final label =
          maneuverLabel(m('Vous etes arrive.', code: 4, streets: ['Rue X']));
      expect(label.action, 'Arrivée');
      expect(label.street, isNull);
    });

    test('sans code, la phrase du serveur sert de repli', () {
      final label = maneuverLabel(m('Prenez la sortie 12.'));
      expect(label.action, 'Prenez la sortie 12');
      expect(label.street, isNull);
    });

    test('le point final est retire du titre', () {
      expect(maneuverLabel(m('Continuez.')).action, isNot(endsWith('.')));
    });
  });

  group('couverture', () {
    test('chaque type a un libelle non vide et sans point final', () {
      for (final type in ManeuverType.values) {
        final text = actionLabel(type);
        expect(text, isNotEmpty, reason: '$type');
        expect(text, isNot(endsWith('.')), reason: '$type');
      }
    });

    test('gauche et droite ne sont pas inversees', () {
      expect(actionLabel(ManeuverType.left), contains('gauche'));
      expect(actionLabel(ManeuverType.right), contains('droite'));
      expect(actionLabel(ManeuverType.exitLeft), contains('gauche'));
      expect(actionLabel(ManeuverType.exitRight), contains('droite'));
    });

    test('les libelles restent courts', () {
      // Une carte de guidage se lit en moins de deux secondes.
      for (final type in ManeuverType.values) {
        expect(actionLabel(type).length, lessThan(32), reason: '$type');
      }
    });
  });
}
