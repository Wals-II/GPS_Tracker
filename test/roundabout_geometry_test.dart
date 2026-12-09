import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/roundabout_geometry.dart';

void main() {
  // On approche toujours du sud vers le nord (cap 0). L'anneau est resserré
  // autour de (48.000, 3.000) ; seule change la branche par laquelle on sort.
  const enter = 2; // point d'entrée dans l'anneau
  const exit = 5; // point où la branche de sortie commence

  List<RoutePoint> around(List<double> exitLonLatDelta) => [
        const RoutePoint(47.9980, 3.0000), // 0 approche
        const RoutePoint(47.9990, 3.0000), // 1 approche
        const RoutePoint(48.0000, 3.0000), // 2 entrée (cap nord)
        const RoutePoint(48.00055, 3.00035), // 3 sur l'anneau
        const RoutePoint(48.00070, 3.00070), // 4 sur l'anneau
        RoutePoint(48.0006 + exitLonLatDelta[1], 3.0009 + exitLonLatDelta[0]), // 5
        RoutePoint(48.0006 + exitLonLatDelta[3], 3.0009 + exitLonLatDelta[2]), // 6
      ];

  group('angle de sortie du rond-point', () {
    test('sortie à droite → angle positif proche de +90 (1re sortie type FR)',
        () {
      // Branche partant vers l'est.
      final pts = around([0.0000, 0.0000, 0.0010, 0.0000]);
      final a = roundaboutExitAngle(pts, enter, exit);
      expect(a, isNotNull);
      expect(a!, greaterThan(45), reason: 'sortie clairement à droite');
      expect(a, lessThan(135));
    });

    test('sortie à gauche → angle négatif', () {
      // Branche partant vers l'ouest.
      final pts = around([0.0000, 0.0000, -0.0010, 0.0000]);
      final a = roundaboutExitAngle(pts, enter, exit);
      expect(a, isNotNull);
      expect(a!, lessThan(-45));
      expect(a, greaterThan(-135));
    });

    test('sortie tout droit → angle proche de 0', () {
      // Branche continuant vers le nord.
      final pts = around([0.0000, 0.0000, 0.0000, 0.0010]);
      final a = roundaboutExitAngle(pts, enter, exit);
      expect(a, isNotNull);
      expect(a!.abs(), lessThan(45));
    });

    test('géométrie insuffisante → null, pas de faux angle', () {
      expect(roundaboutExitAngle(const [], 2, 5), isNull);
      // Points confondus : aucun cap déductible.
      final flat = List.filled(7, const RoutePoint(48.0, 3.0));
      expect(roundaboutExitAngle(flat, enter, exit), isNull);
    });
  });
}
