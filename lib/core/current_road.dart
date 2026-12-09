/// Nom de la voie sur laquelle on roule — pur, testable.
///
/// Waze l'affiche en bas de l'écran : savoir « je suis sur le boulevard
/// Voltaire » confirme d'un coup d'œil qu'on suit bien l'itinéraire, sans
/// attendre la prochaine manœuvre.
library;

import 'route.dart';

/// Nom de la voie courante, déduit des manœuvres et de la prochaine.
///
/// Chez Valhalla, une manœuvre couvre la route qu'elle fait emprunter,
/// jusqu'à la manœuvre suivante. La prochaine manœuvre ([next]) étant le
/// prochain virage, la voie actuelle est celle de la manœuvre **précédente** —
/// celle qu'on est en train de parcourir.
///
/// Rend `null` quand le nom manque (voie sans nom, ou manœuvre d'arrivée) :
/// mieux vaut ne rien afficher qu'un bandeau vide.
String? currentRoadName(List<Maneuver> maneuvers, Maneuver? next) {
  if (maneuvers.isEmpty) return null;

  final nextIndex = next == null ? -1 : maneuvers.indexOf(next);
  // Avant la première manœuvre, ou prochaine introuvable : on est sur la voie
  // de départ (manœuvre 0). Sinon, sur celle de la manœuvre précédente.
  final currentIndex = nextIndex <= 0 ? 0 : nextIndex - 1;

  final names = maneuvers[currentIndex].streetNames;
  return names.isEmpty ? null : names.first;
}
