import 'geo_sample.dart';

/// Sérialise un trajet au format GPX 1.1 (topografix).
///
/// Le résultat s'ouvre tel quel dans Garmin Connect, Strava, GPX Studio,
/// QGIS. Les horodatages sont en UTC, comme l'exige la spec.
String buildGpx({
  required String trackName,
  required List<GeoSample> samples,
}) {
  final b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<gpx version="1.1" creator="GPS Tracker"')
    ..writeln('     xmlns="http://www.topografix.com/GPX/1/1"')
    ..writeln('     xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"')
    ..writeln('     xsi:schemaLocation="http://www.topografix.com/GPX/1/1 '
        'http://www.topografix.com/GPX/1/1/gpx.xsd">')
    ..writeln('  <trk>')
    ..writeln('    <name>${_escape(trackName)}</name>')
    ..writeln('    <trkseg>');

  for (final s in samples) {
    b.writeln('      <trkpt lat="${_num(s.lat)}" lon="${_num(s.lon)}">');
    if (s.altitudeM != null) {
      b.writeln('        <ele>${_num(s.altitudeM!)}</ele>');
    }
    b.writeln('        <time>${s.recordedAt.toUtc().toIso8601String()}</time>');
    b.writeln('      </trkpt>');
  }

  b
    ..writeln('    </trkseg>')
    ..writeln('  </trk>')
    ..writeln('</gpx>');
  return b.toString();
}

/// 7 décimales ~ 1 cm : au-delà on encode du bruit.
String _num(double v) => v.toStringAsFixed(7);

String _escape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');
