import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/gps_quality.dart';

void main() {
  group('qualité du signal', () {
    test('sans précision connue, aucun verdict', () {
      expect(gpsQuality(null), GpsQuality.unknown);
      expect(gpsQuality(double.nan), GpsQuality.unknown);
      expect(gpsQuality(double.infinity), GpsQuality.unknown);
    });

    test('une précision négative veut dire « inconnue », pas « parfaite »', () {
      // Certains systèmes rendent -1 pour dire qu ils ne savent pas.
      expect(gpsQuality(-1), GpsQuality.unknown);
    });

    test('sous 15 m, le guidage est fiable', () {
      expect(gpsQuality(3), GpsQuality.good);
      expect(gpsQuality(15), GpsQuality.good);
    });

    test('entre 15 et 40 m, la position peut sauter de rue', () {
      expect(gpsQuality(15.1), GpsQuality.fair);
      expect(gpsQuality(40), GpsQuality.fair);
    });

    test('au-delà du seuil de sortie d itinéraire, rien n est croyable', () {
      expect(gpsQuality(40.1), GpsQuality.poor);
      expect(gpsQuality(200), GpsQuality.poor);
    });
  });

  group('ce qu on dit au conducteur', () {
    test('un bon signal ne mérite aucun pictogramme', () {
      // Un bandeau permanent cesse d être lu.
      expect(shouldWarnAboutGps(GpsQuality.good), isFalse);
      expect(gpsQualityLabel(GpsQuality.good), isNull);
    });

    test('ne rien savoir ne se signale pas non plus', () {
      expect(shouldWarnAboutGps(GpsQuality.unknown), isFalse);
      expect(gpsQualityLabel(GpsQuality.unknown), isNull);
    });

    test('un signal dégradé se dit, en français courant', () {
      expect(shouldWarnAboutGps(GpsQuality.fair), isTrue);
      expect(gpsQualityLabel(GpsQuality.fair), 'signal moyen');
      expect(shouldWarnAboutGps(GpsQuality.poor), isTrue);
      expect(gpsQualityLabel(GpsQuality.poor), 'position imprécise');
    });
  });
}
