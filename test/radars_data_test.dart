// Preuve que le jeu de radars officiel (assets/radars.csv, data.gouv.fr) se
// parse correctement avec le pipeline existant. Lit le vrai fichier, sans réseau.
//   flutter test test/radars_data_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/speed_camera.dart';

void main() {
  test('le jeu officiel data.gouv se parse et contient de vrais radars', () {
    final csv = File('assets/radars.csv').readAsStringSync();
    final cams = parseRadarsCsv(csv);

    // Le fichier officiel compte quelques milliers de radars.
    expect(cams.length, greaterThan(3000));

    // Coordonnées géographiquement valides (le jeu inclut les DOM-TOM).
    for (final c in cams) {
      expect(c.lat, inInclusiveRange(-90.0, 90.0));
      expect(c.lon, inInclusiveRange(-180.0, 180.0));
    }
    // La grande majorité est en France métropolitaine.
    final metro = cams
        .where((c) => c.lat >= 41 && c.lat <= 51.5 && c.lon >= -5.5 && c.lon <= 9.8)
        .length;
    expect(metro, greaterThan((cams.length * 0.9).round()));

    // Les grands types sont bien reconnus.
    final types = cams.map((c) => c.type).toSet();
    expect(types.contains(CameraType.fixed), isTrue);
    expect(types.contains(CameraType.redLight), isTrue);
    expect(types.contains(CameraType.section), isTrue);

    // Les radars tronçon portent une longueur exploitable.
    final sections = cams.where((c) => c.type == CameraType.section);
    expect(sections.any((c) => (c.sectionLengthM ?? 0) > 0), isTrue);
  });
}
