/// Filtre les sauts de position physiquement impossibles.
///
/// `TrackingController._accepts` ne regardait que la précision annoncée :
/// un rebond urbain de 200 m — réflexion sur une façade, bascule d'antenne —
/// arrive avec une précision parfaitement crédible et passait donc pour une
/// vraie position, faisant sauter le marqueur d'une rue à l'autre.
library;

import 'geo_sample.dart';
import 'trip_stats.dart';

/// Vitesse au-delà de laquelle un déplacement n'est plus crédible pour un
/// véhicule de tourisme : 55 m/s, soit environ 200 km/h.
const double kMaxPlausibleSpeedMps = 55;

/// `true` si [next] est atteignable depuis [previous] sans dépasser
/// [maxSpeedMps].
///
/// Rend `true` sans [previous] : le tout premier fix n'a rien à contredire,
/// et le refuser laisserait l'application sans position pour toujours.
///
/// Rend `true` aussi quand les horodatages sont identiques ou inversés :
/// l'intervalle est alors inconnu (ou le fix arrive dans le désordre), et on
/// ne peut rien conclure. Refuser sur cette base écarterait des positions
/// légitimes dès que l'OS répète une date.
bool isPlausibleJump(
  GeoSample? previous,
  GeoSample next, {
  double maxSpeedMps = kMaxPlausibleSpeedMps,
}) {
  if (previous == null) return true;

  final seconds =
      next.recordedAt.difference(previous.recordedAt).inMicroseconds / 1e6;
  if (seconds <= 0) return true;

  final meters =
      haversineM(previous.lat, previous.lon, next.lat, next.lon);
  return meters / seconds <= maxSpeedMps;
}
