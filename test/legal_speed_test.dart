import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/legal_speed.dart';

void main() {
  group('limites légales par défaut', () {
    test('France : les valeurs usuelles', () {
      expect(legalDefaultSpeedKmh('FR', RoadCategory.urban), 50);
      expect(legalDefaultSpeedKmh('FR', RoadCategory.rural), 80);
      expect(legalDefaultSpeedKmh('FR', RoadCategory.motorway), 130);
      expect(legalDefaultSpeedKmh('FR', RoadCategory.living), 20);
    });

    test('code pays insensible à la casse', () {
      expect(legalDefaultSpeedKmh('fr', RoadCategory.urban), 50);
    });

    test('autoroute allemande : pas de limite générale → null', () {
      // Distinct d'un pays inconnu : la donnée existe, la limite non.
      final de = legalDefaultSpeedKmh('DE', RoadCategory.motorway);
      expect(de, isNull);
      // Mais l'urbain allemand est bien renseigné.
      expect(legalDefaultSpeedKmh('DE', RoadCategory.urban), 50);
    });

    test('pays absent de la table → null, jamais la valeur d un voisin', () {
      expect(legalDefaultSpeedKmh('JP', RoadCategory.urban), isNull);
      expect(legalDefaultSpeedKmh(null, RoadCategory.urban), isNull);
    });
  });

  group('classe de route → catégorie', () {
    test('les classes principales', () {
      expect(roadCategoryFromClass('motorway'), RoadCategory.motorway);
      expect(roadCategoryFromClass('trunk'), RoadCategory.trunk);
      expect(roadCategoryFromClass('primary'), RoadCategory.rural);
      expect(roadCategoryFromClass('residential'), RoadCategory.urban);
      expect(roadCategoryFromClass('living_street'), RoadCategory.living);
    });

    test('classe inconnue → null', () {
      expect(roadCategoryFromClass('service'), isNull);
      expect(roadCategoryFromClass(null), isNull);
    });
  });
}
