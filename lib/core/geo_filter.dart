/// Filtre géographique pur : ne garde que les éléments proches de la position
/// courante OU du trajet actif. Sans Flutter ni réseau — testable tel quel.
///
/// Sert à n'afficher sur la carte que ce qui compte autour de soi (radars,
/// alertes communautaires) : dessiner ~80 000 points gèlerait le rendu, et un
/// radar à 600 km n'intéresse personne.
library;

import 'dart:math' as math;

import 'route.dart';

/// Garde les éléments de [items] situés à moins de [radiusM] mètres de
/// [position] OU d'un point du [route] (le trajet actif).
///
/// Performance, pour tenir ~80 000 points sans gel :
///  1. le trajet est sous-échantillonné à ~1 point par [radiusM] mètres, pour
///     qu'un trajet de 400 km ne coûte pas un calcul par segment et par radar ;
///  2. un premier tri par boîte englobante (O(n)) rejette sans trigonométrie
///     tout ce qui est manifestement trop loin ;
///  3. la distance orthodromique précise n'est calculée que sur les survivants.
List<T> nearPositionOrRoute<T>(
  Iterable<T> items, {
  required double Function(T) lat,
  required double Function(T) lon,
  RoutePoint? position,
  List<RoutePoint> route = const [],
  double radiusM = 2000,
}) {
  // Points d'ancrage : la position et le trajet sous-échantillonné.
  final anchors = <RoutePoint>[
    if (position != null) position,
    ..._downsample(route, radiusM),
  ];
  // Ni position ni trajet : rien n'est « proche », on ne garde rien.
  if (anchors.isEmpty) return const [];

  // Boîte englobante des ancrages, élargie du rayon. Le degré de longitude
  // rétrécit vers les pôles : on prend le cas le plus défavorable (la latitude
  // de plus grande valeur absolue de la boîte) pour ne jamais rejeter à tort.
  var minLat = anchors.first.lat, maxLat = anchors.first.lat;
  var minLon = anchors.first.lon, maxLon = anchors.first.lon;
  for (final a in anchors) {
    if (a.lat < minLat) minLat = a.lat;
    if (a.lat > maxLat) maxLat = a.lat;
    if (a.lon < minLon) minLon = a.lon;
    if (a.lon > maxLon) maxLon = a.lon;
  }
  const degPerMeterLat = 1 / 111320.0;
  final latPad = radiusM * degPerMeterLat;
  final maxAbsLat = math.max(minLat.abs(), maxLat.abs());
  // Plancher sur cos pour ne pas diverger près des pôles (où un mètre vaut
  // d'innombrables degrés de longitude).
  final cosLat = math.max(math.cos(maxAbsLat * math.pi / 180.0), 0.01);
  final lonPad = radiusM * degPerMeterLat / cosLat;
  minLat -= latPad;
  maxLat += latPad;
  minLon -= lonPad;
  maxLon += lonPad;

  final out = <T>[];
  for (final item in items) {
    final iLat = lat(item);
    final iLon = lon(item);
    // 1) Rejet grossier par boîte, sans calcul de distance.
    if (iLat < minLat || iLat > maxLat || iLon < minLon || iLon > maxLon) {
      continue;
    }
    // 2) Distance précise contre chaque ancrage ; on s'arrête au premier qui
    //    qualifie.
    final p = RoutePoint(iLat, iLon);
    for (final a in anchors) {
      if (distanceBetween(p, a) <= radiusM) {
        out.add(item);
        break;
      }
    }
  }
  return out;
}

/// Sous-échantillonne un trajet à ~1 point tous les [spacingM] mètres, en
/// gardant toujours le premier et le dernier point. Un trajet de deux points ou
/// moins est renvoyé tel quel.
List<RoutePoint> _downsample(List<RoutePoint> route, double spacingM) {
  if (route.length <= 2) return route;
  final kept = <RoutePoint>[route.first];
  var acc = 0.0;
  for (var i = 1; i < route.length; i++) {
    acc += distanceBetween(route[i - 1], route[i]);
    if (acc >= spacingM) {
      kept.add(route[i]);
      acc = 0.0;
    }
  }
  if (!identical(kept.last, route.last)) kept.add(route.last);
  return kept;
}
