import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/danger_zone_alert.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/speed_camera.dart';

void main() {
  group('lecture du CSV data.gouv', () {
    const csv = '''
id,latitude,longitude,type,route,longueur_troncon_km,vitesse_vehicules_legers_kmh
r1,48.8566,2.3522,Radar fixe,A6,,130
r2,48.8600,2.3600,Radar tronçon,N7,3.5,110
r3,pasunnombre,2.0,Radar fixe,,,50
''';

    test('décode les radars valides, ignore les lignes cassées', () {
      final cams = parseRadarsCsv(csv);
      expect(cams, hasLength(2), reason: 'la 3e ligne a une latitude invalide');
      expect(cams[0].id, 'r1');
      expect(cams[0].type, CameraType.fixed);
      expect(cams[0].limitKmh, 130);
      expect(cams[1].type, CameraType.section);
      expect(cams[1].sectionLengthM, 3500);
    });

    test('CSV vide ou sans colonnes géo : liste vide', () {
      expect(parseRadarsCsv(''), isEmpty);
      expect(parseRadarsCsv('a,b,c\n1,2,3'), isEmpty);
    });
  });

  group('longueur de zone de danger (barème FR)', () {
    SpeedCamera cam(int? limit, {int? section, CameraType type = CameraType.fixed}) =>
        SpeedCamera(id: 'c', lat: 0, lon: 0, type: type, limitKmh: limit, sectionLengthM: section);

    test('agglo 500 m, rase-campagne 2 km, autoroute 4 km', () {
      expect(dangerZoneLengthM(cam(50)), 500);
      expect(dangerZoneLengthM(cam(80)), 2000);
      expect(dangerZoneLengthM(cam(130)), 4000);
    });

    test('un radar tronçon garde sa vraie longueur', () {
      expect(
        dangerZoneLengthM(cam(110, section: 3500, type: CameraType.section)),
        3500,
      );
    });
  });

  group('phrase d entrée en zone', () {
    const radar = SpeedCamera(id: 'c', lat: 0, lon: 0, type: CameraType.fixed, limitKmh: 90);

    test('France : zone de danger, jamais « radar dans X m »', () {
      final p = zoneEntryPhrase(radar, LegalProfile.franceDangerZone);
      expect(p.toLowerCase(), contains('zone de danger'));
      expect(p, isNot(contains('mètres')));
      expect(p.toLowerCase(), isNot(contains('radar')));
    });

    test('hors France : annonce « Police » (jamais « radar »)', () {
      final p = zoneEntryPhrase(radar, LegalProfile.open);
      expect(p.toLowerCase(), contains('police'));
      expect(p.toLowerCase(), isNot(contains('radar')));
    });

    test('tronçon : contrôle de vitesse moyenne', () {
      const section = SpeedCamera(id: 's', lat: 0, lon: 0, type: CameraType.section, limitKmh: 110);
      expect(
        zoneEntryPhrase(section, LegalProfile.franceDangerZone).toLowerCase(),
        contains('vitesse moyenne'),
      );
    });
  });

  group('surveillance des zones', () {
    // Radar à (48.86, 2.35), limite 50 → zone 500 m.
    const radar = SpeedCamera(id: 'r1', lat: 48.8600, lon: 2.3500, type: CameraType.fixed, limitKmh: 50);

    GeoSample at(double lat, double lon, {double? speed, double? heading}) => GeoSample(
          lat: lat,
          lon: lon,
          accuracyM: 5,
          recordedAt: DateTime.utc(2026, 1, 1),
          speedMps: speed,
          headingDeg: heading,
        );

    test('entrée en zone annoncée une seule fois', () {
      final w = DangerZoneWatcher();
      // ~200 m au sud du radar (dans les 500 m), cap nord vers lui.
      final near = at(48.8582, 2.3500, speed: 12, heading: 0);
      final first = w.check(near, [radar]);
      expect(first, hasLength(1));
      expect(first.single.kind, DangerAlertKind.enterZone);
      // Fix suivant, toujours dans la zone, dans les clous : plus d'entrée.
      final again = w.check(near, [radar]);
      expect(again.where((a) => a.kind == DangerAlertKind.enterZone), isEmpty);
    });

    test('dépassement dans la zone : alerte de vitesse excessive', () {
      final w = DangerZoneWatcher();
      final near = at(48.8582, 2.3500, speed: 12, heading: 0); // entrée
      w.check(near, [radar]);
      // 90 km/h = 25 m/s, bien au-delà des 50 : alerte de dépassement.
      final over = w.check(at(48.8585, 2.3500, speed: 25, heading: 0), [radar]);
      expect(over.single.kind, DangerAlertKind.overSpeed);
    });

    test('un radar derrière soi (cap opposé) ne déclenche rien', () {
      final w = DangerZoneWatcher();
      // Au sud du radar mais roulant vers le sud (cap 180) : radar derrière.
      final r = w.check(at(48.8582, 2.3500, speed: 12, heading: 180), [radar]);
      expect(r, isEmpty);
    });

    test('sortie de zone puis retour réarme l annonce', () {
      final w = DangerZoneWatcher();
      w.check(at(48.8582, 2.3500, speed: 12, heading: 0), [radar]); // entré
      // Très loin (> zone × 1,2) : réarmement.
      w.check(at(48.9000, 2.3500, speed: 12, heading: 0), [radar]);
      final back = w.check(at(48.8582, 2.3500, speed: 12, heading: 0), [radar]);
      expect(back.single.kind, DangerAlertKind.enterZone);
    });
  });
}
