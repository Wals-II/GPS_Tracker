import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/road_sign_style.dart';

void main() {
  group('France', () {
    test('les grandes familles de route sont reconnues', () {
      expect(paletteForRoad('A 4'), SignPalette.motorway);
      expect(paletteForRoad('N 12'), SignPalette.trunk);
      expect(paletteForRoad('D 970'), SignPalette.local);
    });

    test('avec ou sans espace, majuscules ou non', () {
      expect(paletteForRoad('a4'), SignPalette.motorway);
      expect(paletteForRoad('A4'), SignPalette.motorway);
      expect(paletteForRoad('  A 4 '), SignPalette.motorway);
    });

    test('les routes metropolitaines suivent les departementales', () {
      // Depuis la loi 3DS, certaines departementales sont devenues M.
      expect(paletteForRoad('M 6'), SignPalette.local);
    });
  });

  group('on n invente pas de couleur', () {
    test('sans numero, rien', () {
      expect(paletteForRoad(null), SignPalette.neutral);
      expect(paletteForRoad(''), SignPalette.neutral);
      expect(paletteForRoad('   '), SignPalette.neutral);
    });

    test('un nom de rue n est pas un numero de route', () {
      expect(paletteForRoad('Avenue de Suffren'), SignPalette.neutral);
      expect(paletteForRoad('Rambouillet'), SignPalette.neutral);
    });

    test('une lettre inconnue reste neutre', () {
      expect(paletteForRoad('Z 9'), SignPalette.neutral);
    });

    test('un pays non couvert ne recoit aucune couleur', () {
      // En Italie le bleu et le vert sont inverses par rapport a la France :
      // peindre faux tromperait plus surement que ne rien peindre.
      expect(paletteForRoad('A 4', country: 'IT'), SignPalette.neutral);
      expect(paletteForRoad('A 4', country: 'US'), SignPalette.neutral);
    });
  });

  group('autres pays couverts', () {
    test('Belgique et Luxembourg', () {
      expect(paletteForRoad('A 10', country: 'BE'), SignPalette.motorway);
      expect(paletteForRoad('E 40', country: 'BE'), SignPalette.motorway);
      expect(paletteForRoad('N 4', country: 'LU'), SignPalette.trunk);
    });

    test('Suisse', () {
      expect(paletteForRoad('A 1', country: 'CH'), SignPalette.motorway);
      expect(paletteForRoad('H 20', country: 'CH'), SignPalette.trunk);
      // La Suisse n a pas de departementales : pas de couleur inventee.
      expect(paletteForRoad('D 70', country: 'CH'), SignPalette.neutral);
    });
  });

  group('panneau complet', () {
    test('la premiere route reconnue donne la couleur', () {
      expect(paletteForSign(['Rambouillet', 'N 12']), SignPalette.trunk);
    });

    test('sans aucune route reconnue, neutre', () {
      expect(paletteForSign(['Rambouillet', 'Dreux']), SignPalette.neutral);
      expect(paletteForSign([]), SignPalette.neutral);
    });

    test('une deviation prime sur le numero de route', () {
      expect(
        paletteForSign(['A 4'], detour: true),
        SignPalette.detour,
      );
    });
  });
}
