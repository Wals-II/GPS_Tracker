import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/camera_pan.dart';

void main() {
  group('mètres par pixel', () {
    test('double de résolution à chaque niveau de zoom', () {
      final z10 = metersPerPixel(10, 48.85);
      final z11 = metersPerPixel(11, 48.85);
      expect(z11, closeTo(z10 / 2, z10 / 100));
    });

    test('à zoom 16, sous nos latitudes, ~1,6 m par pixel', () {
      expect(metersPerPixel(16, 48.85), closeTo(1.6, 0.3));
    });
  });

  group('déplacement à la main', () {
    // Zoom de navigation serré : chaque pixel vaut peu, un petit écart en
    // mètres suffit à trahir un geste.
    const zoom = 18.0;

    test('caméra pile sur la cible : pas un geste', () {
      expect(
        cameraMovedByUser(
          commandedLat: 48.8566,
          commandedLon: 2.3522,
          actualLat: 48.8566,
          actualLon: 2.3522,
          zoom: zoom,
        ),
        isFalse,
      );
    });

    test('petit décalage sous le seuil : pas encore un geste', () {
      // ~10 px au zoom 18 (~0,6 m/px) ≈ 6 m.
      final mpp = metersPerPixel(zoom, 48.8566);
      final tenPx = 10 * mpp; // mètres
      final dLat = tenPx / 111195; // ~degrés de latitude
      expect(
        cameraMovedByUser(
          commandedLat: 48.8566,
          commandedLon: 2.3522,
          actualLat: 48.8566 + dLat,
          actualLon: 2.3522,
          zoom: zoom,
        ),
        isFalse,
      );
    });

    test('glissement franc au-delà du seuil : c est un geste', () {
      // ~150 px, bien au-delà des 50 px du seuil.
      final mpp = metersPerPixel(zoom, 48.8566);
      final dLat = (150 * mpp) / 111195;
      expect(
        cameraMovedByUser(
          commandedLat: 48.8566,
          commandedLon: 2.3522,
          actualLat: 48.8566 + dLat,
          actualLon: 2.3522,
          zoom: zoom,
        ),
        isTrue,
      );
    });

    test('même écart écran détecté aussi bien en vue large qu en vue serrée',
        () {
      // 100 px de glissement, converti en mètres à deux zooms opposés :
      // le seuil étant en pixels, les deux doivent être détectés.
      for (final z in [12.0, 18.0]) {
        final dLat = (100 * metersPerPixel(z, 48.8566)) / 111195;
        expect(
          cameraMovedByUser(
            commandedLat: 48.8566,
            commandedLon: 2.3522,
            actualLat: 48.8566 + dLat,
            actualLon: 2.3522,
            zoom: z,
          ),
          isTrue,
          reason: 'geste de 100 px détecté au zoom $z',
        );
      }
    });
  });
}
