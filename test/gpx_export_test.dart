import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/gpx_export.dart';

void main() {
  final samples = [
    GeoSample(
      lat: 48.8584,
      lon: 2.2945,
      accuracyM: 5,
      altitudeM: 33,
      recordedAt: DateTime.utc(2026, 3, 14, 9, 30),
    ),
    GeoSample(
      lat: 48.8594,
      lon: 2.2950,
      accuracyM: 6,
      recordedAt: DateTime.utc(2026, 3, 14, 9, 31),
    ),
  ];

  test('structure GPX 1.1 valide', () {
    final gpx = buildGpx(trackName: 'Balade', samples: samples);
    expect(gpx, startsWith('<?xml version="1.0" encoding="UTF-8"?>'));
    expect(gpx, contains('version="1.1"'));
    expect(gpx, contains('xmlns="http://www.topografix.com/GPX/1/1"'));
    expect(gpx, contains('<name>Balade</name>'));
    expect(gpx.trim(), endsWith('</gpx>'));
  });

  test('un trkpt par échantillon', () {
    final gpx = buildGpx(trackName: 't', samples: samples);
    expect('<trkpt'.allMatches(gpx).length, 2);
  });

  test('altitude émise seulement si connue', () {
    final gpx = buildGpx(trackName: 't', samples: samples);
    expect('<ele>'.allMatches(gpx).length, 1);
    expect(gpx, contains('<ele>33.0000000</ele>'));
  });

  test('horodatage converti en UTC ISO 8601', () {
    final local = [
      GeoSample(
        lat: 1,
        lon: 2,
        accuracyM: 5,
        recordedAt: DateTime.utc(2026, 3, 14, 9, 30).toLocal(),
      ),
    ];
    final gpx = buildGpx(trackName: 't', samples: local);
    expect(gpx, contains('<time>2026-03-14T09:30:00.000Z</time>'));
  });

  test('les caractères XML du nom sont échappés', () {
    final gpx = buildGpx(trackName: 'Rue <A> & <B>', samples: samples);
    expect(gpx, contains('<name>Rue &lt;A&gt; &amp; &lt;B&gt;</name>'));
  });

  test('trace vide produit un GPX valide mais sans point', () {
    final gpx = buildGpx(trackName: 'vide', samples: []);
    expect(gpx, contains('<trkseg>'));
    expect(gpx, isNot(contains('<trkpt')));
  });
}
