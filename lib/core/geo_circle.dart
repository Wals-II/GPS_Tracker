/// Cercles géodésiques en GeoJSON — pur, testable sans carte.
///
/// Nécessaire parce que MapLibre n'a pas d'équivalent au
/// `CircleMarker(useRadiusInMeter: true)` de flutter_map : le rayon d'un
/// `CircleLayer` y est en **pixels**, donc faux dès qu'on zoome. Le cercle
/// de précision doit donc être un polygone calculé.
library;

import 'dart:math' as math;

/// Rayon équatorial WGS84.
const double _earthRadiusM = 6378137.0;

/// Anneau GeoJSON `[lon, lat]` approximant un cercle de [radiusM] mètres.
///
/// Le dernier point répète le premier : GeoJSON exige un anneau fermé.
///
/// La correction par `cos(latitude)` n'est pas un détail. Un degré de
/// longitude vaut 111 320 m à l'équateur mais seulement ~73 300 m à Paris.
/// Sans elle, le cercle serait une ellipse **1,5 fois trop large** en
/// est-ouest sous nos latitudes.
List<List<double>> accuracyRing(
  double lat,
  double lon,
  double radiusM, {
  int steps = 64,
}) {
  final dLat = radiusM / _earthRadiusM * 180 / math.pi;
  // Aux pôles, cos tend vers 0 : borner évite une division explosive.
  final cosLat = math.cos(lat * math.pi / 180).abs().clamp(1e-6, 1.0);
  final dLon = dLat / cosLat;

  return [
    for (var i = 0; i <= steps; i++)
      [
        lon + dLon * math.cos(2 * math.pi * i / steps),
        lat + dLat * math.sin(2 * math.pi * i / steps),
      ],
  ];
}

/// Enveloppe le cercle dans une `FeatureCollection` GeoJSON prête à être
/// poussée dans une source MapLibre.
Map<String, dynamic> accuracyCircleGeoJson(
  double lat,
  double lon,
  double radiusM, {
  int steps = 64,
}) =>
    {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': <String, dynamic>{'radius_m': radiusM},
          'geometry': {
            'type': 'Polygon',
            'coordinates': [accuracyRing(lat, lon, radiusM, steps: steps)],
          },
        },
      ],
    };
