/// Construction des sources GeoJSON de la carte — pur, testable.
///
/// Séparé du widget parce que c'est là que se cachent les fautes coûteuses :
/// un ordre lon/lat inversé place le tracé dans l'océan Indien, et une
/// géométrie à un seul point est rejetée en silence par le moteur.
library;

import 'dart:convert';

import '../../core/geo_circle.dart';
import '../../core/geo_sample.dart';
import '../../core/route.dart';

/// Un repère tel que la carte le dessine.
typedef MapMarker = ({int id, double lat, double lon, String kind});

const _empty = {'type': 'FeatureCollection', 'features': <dynamic>[]};

String emptyGeoJson() => jsonEncode(_empty);

/// Encode une suite de points en `LineString`.
///
/// GeoJSON ordonne **[lon, lat]**, l'inverse de l'intuition. Une ligne d'un
/// seul point n'est pas une ligne : le moteur la rejette, on rend vide.
String lineGeoJson(List<List<double>> lonLat) {
  if (lonLat.length < 2) return emptyGeoJson();
  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': <String, dynamic>{},
        'geometry': {'type': 'LineString', 'coordinates': lonLat},
      },
    ],
  });
}

String trackGeoJson(List<GeoSample> track) =>
    lineGeoJson([for (final s in track) [s.lon, s.lat]]);

String routeGeoJson(List<RoutePoint> route) =>
    lineGeoJson([for (final p in route) [p.lon, p.lat]]);

/// Portions encombrées du tracé, chacune en `LineString` avec sa sévérité
/// (`sev`, 1 à 4) en propriété : c'est elle qui pilote la couleur côté couche.
///
/// Les index des sections renvoient aux mêmes points que [route]. On les borne
/// à l'intervalle valide et on écarte les sections dégénérées (moins de deux
/// points) : une section hors plage ou réduite à un point n'est pas une ligne,
/// le moteur la rejetterait en silence.
String congestionGeoJson(
  List<RoutePoint> route,
  List<CongestionSection> sections,
) {
  if (route.length < 2) return emptyGeoJson();
  final features = <Map<String, dynamic>>[];
  for (final s in sections) {
    final start = s.startIndex.clamp(0, route.length - 1);
    final end = s.endIndex.clamp(0, route.length - 1);
    if (end <= start) continue;
    features.add({
      'type': 'Feature',
      'properties': {'sev': s.severity},
      'geometry': {
        'type': 'LineString',
        'coordinates': [
          for (var i = start; i <= end; i++) [route[i].lon, route[i].lat],
        ],
      },
    });
  }
  return jsonEncode({'type': 'FeatureCollection', 'features': features});
}

/// Itinéraires alternatifs, chacun avec son index (`alt`) en propriété : c'est
/// lui qu'on relit au tap pour savoir quel trajet a été touché.
String altRoutesGeoJson(List<List<RoutePoint>> routes) => jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        for (var i = 0; i < routes.length; i++)
          {
            'type': 'Feature',
            'properties': {'alt': i},
            'geometry': {
              'type': 'LineString',
              'coordinates': [
                for (final p in routes[i]) [p.lon, p.lat],
              ],
            },
          },
      ],
    });

/// Radars (zones de danger) à dessiner sur la carte, avec leur index (`cam`) et
/// leur origine (`w` = 1 pour le monde/OSM, 0 pour la France officielle) en
/// propriétés : `cam` sert au tap, `w` à la couleur.
String camerasGeoJson(List<({double lat, double lon, bool world})> cameras) =>
    jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        for (var i = 0; i < cameras.length; i++)
          {
            'type': 'Feature',
            'properties': {'cam': i, 'w': cameras[i].world ? 1 : 0},
            'geometry': {
              'type': 'Point',
              'coordinates': [cameras[i].lon, cameras[i].lat],
            },
          },
      ],
    });

/// Stations-service à dessiner, avec leur index (`stn`) en propriété : c'est
/// lui qu'on relit au tap pour retrouver la station et ses prix.
String stationsGeoJson(List<({double lat, double lon})> stations) =>
    jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        for (var i = 0; i < stations.length; i++)
          {
            'type': 'Feature',
            'properties': {'stn': i},
            'geometry': {
              'type': 'Point',
              'coordinates': [stations[i].lon, stations[i].lat],
            },
          },
      ],
    });

/// Index de station depuis une feature rendue par le moteur. `null` si absent.
int? stationIndexOf(dynamic feature) {
  if (feature is! Map) return null;
  final props = feature['properties'];
  final raw = props is Map ? props['stn'] : feature['stn'];
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw);
  return null;
}

/// Index de radar depuis une feature rendue par le moteur. `null` si absent.
int? cameraIndexOf(dynamic feature) {
  if (feature is! Map) return null;
  final props = feature['properties'];
  final raw = props is Map ? props['cam'] : feature['cam'];
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw);
  return null;
}

/// Index d'alternative depuis une feature rendue par le moteur. `null` si
/// absent. Tolère les propriétés imbriquées (mobile) ou aplaties (web), comme
/// [markerIdOf].
int? altIndexOf(dynamic feature) {
  if (feature is! Map) return null;
  final props = feature['properties'];
  final raw = props is Map ? props['alt'] : feature['alt'];
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw);
  return null;
}

/// Cercle d'incertitude, en polygone géodésique.
///
/// Un `CircleLayer` MapLibre a un rayon en **pixels** : il serait faux à tous
/// les zooms. Le cercle doit donc être une vraie géométrie.
String accuracyGeoJson(GeoSample? user, double? accuracyM) {
  if (user == null || accuracyM == null || accuracyM <= 0) {
    return emptyGeoJson();
  }
  return jsonEncode(accuracyCircleGeoJson(user.lat, user.lon, accuracyM));
}

/// Repères personnels, avec leur identifiant en propriété.
///
/// L'identifiant est ce qu'on relira au tap pour retrouver le repère en
/// base : sans lui, un repère touché n'est plus identifiable.
String markersGeoJson(List<MapMarker> markers) => jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        for (final m in markers)
          {
            'type': 'Feature',
            'properties': {'id': m.id, 'kind': m.kind},
            'geometry': {
              'type': 'Point',
              'coordinates': [m.lon, m.lat],
            },
          },
      ],
    });

/// Extrait l'identifiant d'une feature rendue par le moteur.
///
/// La forme diffère selon la plateforme : le mobile rend une `Map` avec des
/// `properties` imbriquées, le web peut rendre un objet déjà aplati. On
/// tolère les deux plutôt que de parier sur l'une.
int? markerIdOf(dynamic feature) {
  if (feature is! Map) return null;
  final properties = feature['properties'];
  final raw = properties is Map ? properties['id'] : feature['id'];
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw);
  return null;
}

/// Un point unique, ou une collection vide si la position est inconnue.
///
/// Vider la source plutôt que de la laisser telle quelle : sinon le marqueur
/// resterait figé à sa dernière position connue, ce qui est pire que rien.
String pointGeoJson(double? lat, double? lon, {double bearing = 0}) {
  if (lat == null || lon == null) return emptyGeoJson();
  return jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        // Le cap voyage dans la feature : la couche du chevron l'y lit avec
        // `iconRotate: ['get', 'bearing']` pour orienter la pointe vers
        // l'avant, comme la flèche de Waze.
        'properties': <String, dynamic>{'bearing': bearing},
        'geometry': {
          'type': 'Point',
          'coordinates': [lon, lat],
        },
      },
    ],
  });
}
