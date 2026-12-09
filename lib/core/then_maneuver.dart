/// Manœuvre enchaînée — le « puis à droite » — pur, sans Flutter.
///
/// Défaut réel : l'écran n'annonce qu'une manœuvre à la fois. Sur deux
/// virages séparés de trente mètres — sortie d'autoroute puis rond-point,
/// ou deux rues consécutives — le conducteur découvre le second alors qu'il
/// est déjà dedans. Waze, Google Maps et Plans affichent tous les trois un
/// second pictogramme précédé de « puis » dans ce cas précis.
///
/// La règle n'est pas « toujours montrer la suivante » : à deux kilomètres,
/// la manœuvre suivante n'est qu'un encombrement de plus à l'écran.
library;

import 'route.dart';

/// Distance au-delà de laquelle l'enchaînement n'est plus annoncé.
///
/// 400 m : à 50 km/h c'est une demi-minute, le temps d'oublier ; en dessous,
/// les deux manœuvres se préparent ensemble et doivent se voir ensemble.
const kChainedManeuverM = 400.0;

/// Manœuvre qui suit immédiatement [current], si elle mérite d'être annoncée.
///
/// `current.distanceM` est la longueur du tronçon couvert par la manœuvre
/// courante, c'est-à-dire exactement l'écart jusqu'à la suivante : c'est
/// cette distance, et non celle qui nous sépare du premier virage, qui
/// décide d'un enchaînement.
///
/// Rend `null` si [current] est introuvable, si c'est la dernière, ou si la
/// suivante est trop loin pour être préparée maintenant.
Maneuver? chainedManeuver(
  List<Maneuver> maneuvers,
  Maneuver? current, {
  double maxGapM = kChainedManeuverM,
}) {
  if (current == null) return null;

  // Repérage par identité d'abord : deux manœuvres peuvent partager le même
  // index de départ sur un tracé dégénéré.
  var index = maneuvers.indexWhere((m) => identical(m, current));
  if (index < 0) {
    index = maneuvers.indexWhere(
      (m) => m.beginPointIndex == current.beginPointIndex,
    );
  }
  if (index < 0 || index + 1 >= maneuvers.length) return null;

  if (!current.distanceM.isFinite || current.distanceM > maxGapM) return null;
  return maneuvers[index + 1];
}
