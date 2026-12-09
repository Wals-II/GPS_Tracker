/// Emprise d'un itinéraire — pur, testable.
///
/// Sert au pré-cache des tuiles : dès qu'un itinéraire est calculé, on
/// télécharge les tuiles de son emprise pendant que la radio est déjà chaude,
/// pour que la carte reste dessinée hors-ligne (tunnel, zone blanche) et que
/// le modem dorme ensuite. On borne l'emprise : pré-charger un trajet de mille
/// kilomètres remplirait le disque et la batterie pour rien.
library;

import 'route.dart';

/// Rectangle englobant, en degrés.
class GeoBounds {
  const GeoBounds({
    required this.south,
    required this.west,
    required this.north,
    required this.east,
  });

  final double south;
  final double west;
  final double north;
  final double east;

  /// Diagonale approximative de l'emprise, en mètres.
  double get diagonalM =>
      distanceBetween(RoutePoint(south, west), RoutePoint(north, east));
}

/// Emprise de [points], ou `null` s'il n'y en a pas.
GeoBounds? routeBounds(List<RoutePoint> points) {
  if (points.isEmpty) return null;
  var south = points.first.lat, north = points.first.lat;
  var west = points.first.lon, east = points.first.lon;
  for (final p in points) {
    if (p.lat < south) south = p.lat;
    if (p.lat > north) north = p.lat;
    if (p.lon < west) west = p.lon;
    if (p.lon > east) east = p.lon;
  }
  return GeoBounds(south: south, west: west, north: north, east: east);
}

/// Vrai si l'itinéraire est assez court pour être pré-caché sans excès.
///
/// Au-delà de [maxDiagonalM] (60 km par défaut), le nombre de tuiles explose ;
/// on s'abstient plutôt que de saturer disque, réseau et batterie. Ce n'est
/// pas silencieux : l'appelant journalise ce qu'il renonce à pré-charger.
bool worthPrefetching(GeoBounds bounds, {double maxDiagonalM = 60000}) =>
    bounds.diagonalM > 0 && bounds.diagonalM <= maxDiagonalM;
