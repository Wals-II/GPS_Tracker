import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/fuel_station.dart';

void main() {
  group('parseStationsOds', () {
    test('lit position, ville, prix (sans nuls) et date la plus récente', () {
      final json = {
        'records': [
          {
            'fields': {
              'geom': [48.8584, 2.2945],
              'ville': 'Paris',
              'adresse': '1 rue de Rivoli',
              'cp': '75001',
              'gazole_prix': 1.86,
              'gazole_maj': '2026-09-15 08:00:00',
              'sp95_prix': 1.95,
              'sp95_maj': '2026-09-17 06:30:00',
              'sp98_prix': null, // absent → ignoré
              'e85_prix': 0, // non distribué → ignoré
              // enseigne volontairement présente, ne doit PAS être lue
              'enseigne': 'MarqueX',
            },
          },
        ],
      };

      final stations = parseStationsOds(json);
      expect(stations, hasLength(1));

      final s = stations.first;
      expect(s.lat, closeTo(48.8584, 1e-9));
      expect(s.lon, closeTo(2.2945, 1e-9));
      expect(s.city, 'Paris');
      // Deux prix seulement : sp98 (nul) et e85 (0) écartés.
      expect(s.prices.keys.toSet(), {'gazole', 'sp95'});
      expect(s.prices['gazole'], closeTo(1.86, 1e-9));
      expect(s.prices['sp95'], closeTo(1.95, 1e-9));
      // La plus récente des deux mises à jour.
      expect(s.updatedAt, DateTime.parse('2026-09-17 06:30:00'));
    });

    test('entrée sans geom ignorée, aucune exception', () {
      final json = {
        'records': [
          {
            'fields': {'ville': 'Nulle part', 'gazole_prix': 1.5},
          },
          {
            'fields': {
              'geom': [43.6, 1.44],
              'e10_prix': '1,80', // chaîne à virgule
            },
          },
        ],
      };

      final stations = parseStationsOds(json);
      expect(stations, hasLength(1));
      expect(stations.first.prices['e10'], closeTo(1.80, 1e-9));
      expect(stations.first.city, isNull);
      expect(stations.first.updatedAt, isNull);
    });

    test('JSON sans records → liste vide', () {
      expect(parseStationsOds(const {}), isEmpty);
      expect(parseStationsOds(const {'records': 'oops'}), isEmpty);
    });
  });
}
