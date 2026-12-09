/// Taxonomie des manœuvres de navigation.
///
/// Remplace la déduction par le texte français de l'instruction, qui casse à
/// la première reformulation côté serveur ou au premier changement de langue.
/// Le code numéraire, lui, est stable.
///
/// Les valeurs de correspondance viennent de la documentation Valhalla ; les
/// codes 1, 2, 4, 6, 8, 9, 10, 15 à 21, 23, 24, 26, 27 et 40 ont été observés
/// en conditions réelles sur le serveur FOSSGIS.
library;

enum ManeuverType {
  none,
  start,
  destination,
  continueStraight,
  slightLeft,
  left,
  sharpLeft,
  uTurnLeft,
  slightRight,
  right,
  sharpRight,
  uTurnRight,
  keepLeft,
  keepRight,
  keepStraight,
  rampLeft,
  rampRight,
  rampStraight,
  exitLeft,
  exitRight,
  mergeLeft,
  mergeRight,
  merge,
  roundaboutEnter,
  roundaboutExit,
  ferryEnter,
  ferryExit,
  transit,
  stairs,
  elevator,
  building;

  /// Traduit un `maneuver.type` Valhalla.
  ///
  /// Un code inconnu rend [none] plutôt que de lever : un moteur qui ajoute
  /// une manœuvre ne doit pas faire planter la navigation.
  static ManeuverType fromValhalla(int? code) => switch (code) {
        1 || 2 || 3 => start,
        4 || 5 || 6 => destination,
        7 || 8 => continueStraight,
        9 => slightRight,
        10 => right,
        11 => sharpRight,
        12 => uTurnRight,
        13 => uTurnLeft,
        14 => sharpLeft,
        15 => left,
        16 => slightLeft,
        17 => rampStraight,
        18 => rampRight,
        19 => rampLeft,
        20 => exitRight,
        21 => exitLeft,
        22 => keepStraight,
        23 => keepRight,
        24 => keepLeft,
        25 => merge,
        26 => roundaboutEnter,
        27 => roundaboutExit,
        28 => ferryEnter,
        29 => ferryExit,
        30 || 31 || 32 || 33 || 34 || 35 || 36 => transit,
        37 => mergeRight,
        38 => mergeLeft,
        39 => elevator,
        40 || 41 => stairs,
        42 || 43 => building,
        _ => none,
      };

  /// Manœuvre qui termine l'itinéraire.
  bool get isArrival => this == destination;

  /// Manœuvre qui demande de changer de direction, par opposition à celles
  /// qui ne font que confirmer la route suivie.
  bool get turns => switch (this) {
        left ||
        right ||
        sharpLeft ||
        sharpRight ||
        slightLeft ||
        slightRight ||
        uTurnLeft ||
        uTurnRight ||
        roundaboutEnter ||
        roundaboutExit ||
        exitLeft ||
        exitRight =>
          true,
        _ => false,
      };
}
