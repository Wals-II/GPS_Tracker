/// Libellé court d'une manœuvre, pour la carte de guidage.
///
/// Le serveur renvoie une phrase écrite pour être lue posément : « Faites
/// demi-tour à gauche à Quai Jacques Chirac pour rester sur Quai Jacques
/// Chirac. » Sur un écran de téléphone, elle est tronquée en plein mot — et
/// même entière, elle demande plus d'attention qu'on ne peut en donner au
/// volant.
///
/// On la remplace par deux informations séparées : ce qu'on fait, et où.
/// L'action vient du **code** de manœuvre, stable ; le lieu du premier nom de
/// voie. Un seul nom : Valhalla en joint plusieurs par une barre oblique, et
/// les afficher tous rallonge sans rien apprendre.
///
/// Pur : aucun widget, aucune mise en forme.
library;

import 'maneuver_type.dart';
import 'route.dart';

/// Ce qu'on fait, et où.
///
/// [street] vaut `null` quand aucun nom de voie n'est connu, ou quand le
/// nommer n'aurait pas de sens — on ne dit pas « vous êtes arrivé » *à* une
/// rue.
typedef ManeuverLabel = ({String action, String? street});

/// Découpe une manœuvre en action et lieu.
ManeuverLabel maneuverLabel(Maneuver maneuver) {
  final type = maneuver.type;

  if (type == ManeuverType.none) {
    // Sans code exploitable, la phrase du serveur reste la meilleure source.
    // On retire le point final, qui n'a pas sa place dans un titre.
    return (
      action: maneuver.instruction.replaceAll(RegExp(r'\.$'), ''),
      street: null,
    );
  }

  // Rond-point : afficher la sortie, pas le rond-point. Compter soi-même
  // les branches en tournant est exactement ce qu'un guidage doit éviter.
  final exit = maneuver.roundaboutExit;
  if (type == ManeuverType.roundaboutEnter && exit != null) {
    return (
      action: exit == 1 ? '1re sortie' : '${exit}e sortie',
      street: _firstStreet(maneuver),
    );
  }

  // Panneau de sortie : le conducteur cherche « 5 » et « Rambouillet » des
  // yeux, pas un côté.
  final sign = maneuver.sign;
  if (sign != null && _takesStreet(type)) {
    if (sign.exitNumber != null) {
      return (
        action: 'Sortie ${sign.exitNumber}',
        street: sign.firstToward ?? _firstStreet(maneuver),
      );
    }
    if (sign.firstToward != null) {
      return (action: actionLabel(type), street: sign.firstToward);
    }
  }

  return (
    action: actionLabel(type),
    street: _takesStreet(type) ? _firstStreet(maneuver) : null,
  );
}

/// Action affichée, à l'infinitif court plutôt qu'à l'impératif : sur une
/// carte, « Tourner à gauche » se lit plus vite que « Tournez à gauche ».
String actionLabel(ManeuverType type) => switch (type) {
      ManeuverType.left => 'Tourner à gauche',
      ManeuverType.right => 'Tourner à droite',
      ManeuverType.sharpLeft => 'Tourner franchement à gauche',
      ManeuverType.sharpRight => 'Tourner franchement à droite',
      ManeuverType.slightLeft => 'Serrer à gauche',
      ManeuverType.slightRight => 'Serrer à droite',
      ManeuverType.uTurnLeft || ManeuverType.uTurnRight => 'Faire demi-tour',
      ManeuverType.keepLeft => 'Rester à gauche',
      ManeuverType.keepRight => 'Rester à droite',
      ManeuverType.keepStraight => 'Rester tout droit',
      ManeuverType.rampLeft => 'Prendre la bretelle à gauche',
      ManeuverType.rampRight => 'Prendre la bretelle à droite',
      ManeuverType.rampStraight => 'Prendre la bretelle',
      ManeuverType.exitLeft => 'Sortir à gauche',
      ManeuverType.exitRight => 'Sortir à droite',
      ManeuverType.mergeLeft => 'S’insérer à gauche',
      ManeuverType.mergeRight => 'S’insérer à droite',
      ManeuverType.merge => 'S’insérer',
      ManeuverType.roundaboutEnter => 'Prendre le rond-point',
      ManeuverType.roundaboutExit => 'Sortir du rond-point',
      ManeuverType.destination => 'Arrivée',
      ManeuverType.start => 'Départ',
      ManeuverType.ferryEnter => 'Prendre le bac',
      ManeuverType.ferryExit => 'Quitter le bac',
      ManeuverType.elevator => 'Prendre l’ascenseur',
      ManeuverType.stairs => 'Prendre les escaliers',
      ManeuverType.building => 'Entrer dans le bâtiment',
      ManeuverType.transit => 'Transport en commun',
      _ => 'Continuer tout droit',
    };

/// Manœuvres auxquelles accoler un nom de voie a du sens.
bool _takesStreet(ManeuverType type) => switch (type) {
      ManeuverType.left ||
      ManeuverType.right ||
      ManeuverType.sharpLeft ||
      ManeuverType.sharpRight ||
      ManeuverType.slightLeft ||
      ManeuverType.slightRight ||
      ManeuverType.keepLeft ||
      ManeuverType.keepRight ||
      ManeuverType.rampLeft ||
      ManeuverType.rampRight ||
      ManeuverType.rampStraight ||
      ManeuverType.exitLeft ||
      ManeuverType.exitRight ||
      ManeuverType.mergeLeft ||
      ManeuverType.mergeRight ||
      ManeuverType.merge ||
      ManeuverType.continueStraight =>
        true,
      _ => false,
    };

String? _firstStreet(Maneuver maneuver) {
  for (final name in maneuver.streetNames) {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return null;
}
