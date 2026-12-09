// Preuve que le filtre géographique ne garde que le proche — position et
// trajet — sans Flutter ni réseau. Dart pur, identique sur toutes les
// plateformes.
//   flutter test test/geo_filter_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_filter.dart';
import 'package:gps_tracker/core/route.dart';

/// Un point quelconque à filtrer (comme un radar ou une alerte).
typedef Pt = ({double lat, double lon, String id});

void main() {
  double lat(Pt p) => p.lat;
  double lon(Pt p) => p.lon;

  group('nearPositionOrRoute — autour de la position', () {
    test('garde le proche, rejette le lointain', () {
      const here = RoutePoint(48.85, 2.35);
      final items = <Pt>[
        (lat: 48.855, lon: 2.35, id: 'proche'), // ~560 m
        (lat: 48.90, lon: 2.35, id: 'loin'), // ~5,5 km
      ];

      final kept = nearPositionOrRoute(items,
          lat: lat, lon: lon, position: here, radiusM: 2000);

      expect(kept.map((p) => p.id), ['proche']);
    });

    test('juste au-delà du rayon est rejeté', () {
      const here = RoutePoint(48.85, 2.35);
      // ~0,03° de latitude ≈ 3,3 km, nettement au-delà de 2 km.
      final items = <Pt>[(lat: 48.88, lon: 2.35, id: 'juste-loin')];

      final kept = nearPositionOrRoute(items,
          lat: lat, lon: lon, position: here, radiusM: 2000);

      expect(kept, isEmpty);
    });
  });

  group('nearPositionOrRoute — le long du trajet', () {
    // Trajet d'environ 11 km, plein nord, sans position courante. Dense (un
    // point tous les ~110 m), comme les tracés réels renvoyés par le moteur.
    final route = [
      for (var i = 0; i <= 100; i++) RoutePoint(48.85 + i * 0.001, 2.35),
    ];

    test('garde un point sur le couloir du trajet, loin de la position', () {
      final items = <Pt>[
        (lat: 48.90, lon: 2.3505, id: 'sur-le-trajet'), // sur la ligne
        (lat: 48.90, lon: 2.40, id: 'a-cote'), // ~3,6 km de côté
      ];

      final kept = nearPositionOrRoute(items,
          lat: lat, lon: lon, route: route, radiusM: 2000);

      expect(kept.map((p) => p.id), ['sur-le-trajet']);
    });

    test('un trajet très long et dense reste filtré correctement', () {
      // 4000 points sur ~440 km : prouve que le sous-échantillonnage évite
      // l'explosion combinatoire tout en gardant le bon point.
      final longRoute = [
        for (var i = 0; i < 4000; i++) RoutePoint(45.0 + i * 0.001, 5.0),
      ];
      final items = <Pt>[
        (lat: 46.5, lon: 5.0005, id: 'milieu-du-trajet'),
        (lat: 46.5, lon: 6.0, id: 'tres-a-cote'),
      ];

      final kept = nearPositionOrRoute(items,
          lat: lat, lon: lon, route: longRoute, radiusM: 2000);

      expect(kept.map((p) => p.id), ['milieu-du-trajet']);
    });
  });

  test('position ET trajet : l\'union des deux couloirs est gardée', () {
    const here = RoutePoint(48.85, 2.35);
    const route = [
      RoutePoint(45.76, 4.83), // Lyon, loin de Paris
      RoutePoint(45.77, 4.83),
    ];
    final items = <Pt>[
      (lat: 48.853, lon: 2.35, id: 'pres-de-paris'),
      (lat: 45.765, lon: 4.83, id: 'pres-du-trajet'),
      (lat: 47.0, lon: 3.0, id: 'entre-les-deux'),
    ];

    final kept = nearPositionOrRoute(items,
        lat: lat, lon: lon, position: here, route: route, radiusM: 2000);

    expect(kept.map((p) => p.id).toSet(), {'pres-de-paris', 'pres-du-trajet'});
  });

  test('ni position ni trajet : rien n\'est gardé', () {
    final items = <Pt>[(lat: 48.85, lon: 2.35, id: 'x')];
    expect(nearPositionOrRoute(items, lat: lat, lon: lon), isEmpty);
  });
}
