/// Guidage de voies — pur, testable sans réseau ni Flutter.
///
/// Sur une approche à plusieurs voies, savoir laquelle prendre vaut dix mots
/// de consigne vocale. La donnée vient d'OpenStreetMap (`turn:lanes`), relevée
/// par Valhalla quand on lui demande `turn_lanes:true` : chaque manœuvre porte
/// alors un tableau `lanes`, une entrée par voie.
///
/// Chaque voie expose trois choses (vérifiées sur les sources Valhalla,
/// `baldr/turnlanes.h` et le sérialiseur JSON) :
/// - `directions` : masque de toutes les flèches peintes sur la voie ;
/// - `active` (facultatif) : la voie est la **meilleure**, aucun changement
///   de file à prévoir ;
/// - `valid` (facultatif) : la voie est **utilisable** au début de la manœuvre,
///   quitte à changer de file ensuite.
///
/// `active` et `valid` s'excluent ; leur absence signifie voie **inutilisable**
/// pour cette manœuvre. Leur valeur est elle-même un masque, sous-ensemble de
/// `directions`.
library;

/// Une indication de direction peinte sur une voie. Le bit est celui de
/// Valhalla (`kTurnLane*`), lui-même dérivé de la valeur OSM `turn:lanes`.
enum LaneArrow {
  none(1 << 0), // 1
  through(1 << 1), // 2
  sharpLeft(1 << 2), // 4
  left(1 << 3), // 8
  slightLeft(1 << 4), // 16
  slightRight(1 << 5), // 32
  right(1 << 6), // 64
  sharpRight(1 << 7), // 128
  reverse(1 << 8), // 256 (demi-tour)
  mergeToLeft(1 << 9), // 512
  mergeToRight(1 << 10); // 1024

  const LaneArrow(this.bit);

  final int bit;
}

/// Utilité d'une voie pour la manœuvre en cours. Reflète l'état Valhalla
/// (`kInvalid` / `kValid` / `kActive`).
enum LaneUsage {
  /// Voie qui ne mène pas à la manœuvre : à griser.
  invalid,

  /// Voie utilisable, mais qui peut demander un changement de file ensuite.
  valid,

  /// Meilleure voie : on peut y rester tel quel.
  active,
}

/// Une voie de l'approche.
class Lane {
  const Lane({
    required this.arrows,
    required this.usage,
    this.serves = const {},
  });

  /// Toutes les flèches peintes sur la voie.
  final Set<LaneArrow> arrows;

  final LaneUsage usage;

  /// La ou les directions qui rendent la voie utilisable, à mettre en avant
  /// parmi [arrows]. Vide pour une voie inutilisable.
  final Set<LaneArrow> serves;

  bool get isUsable => usage != LaneUsage.invalid;
}

/// Décode un masque de bits Valhalla en jeu de flèches.
Set<LaneArrow> decodeLaneMask(int mask) => {
      for (final a in LaneArrow.values)
        if (mask & a.bit != 0) a,
    };

/// Convertit le tableau `lanes` d'une manœuvre Valhalla.
///
/// Tolérant : une entrée mal formée est ignorée plutôt que de faire échouer
/// tout le guidage. Rend une liste vide si la donnée manque — la plupart des
/// manœuvres n'ont pas de voies renseignées dans OSM, et c'est normal.
List<Lane> parseLanes(dynamic raw) {
  if (raw is! List) return const [];
  final lanes = <Lane>[];
  for (final entry in raw) {
    if (entry is! Map) continue;
    final arrows = decodeLaneMask((entry['directions'] as num?)?.toInt() ?? 0);
    // `active` et `valid` s'excluent ; ni l'un ni l'autre = voie inutilisable.
    if (entry.containsKey('active')) {
      lanes.add(Lane(
        arrows: arrows,
        usage: LaneUsage.active,
        serves: decodeLaneMask((entry['active'] as num).toInt()),
      ));
    } else if (entry.containsKey('valid')) {
      lanes.add(Lane(
        arrows: arrows,
        usage: LaneUsage.valid,
        serves: decodeLaneMask((entry['valid'] as num).toInt()),
      ));
    } else {
      lanes.add(Lane(arrows: arrows, usage: LaneUsage.invalid));
    }
  }
  return lanes;
}

/// Ordre d'affichage des flèches d'une même voie, de la gauche vers la droite.
///
/// L'ordre des bits n'est pas géométrique — `slightLeft` (16) est numériquement
/// au-dessus de `left` (8) — alors qu'à l'écran une voie qui tourne franchement
/// à gauche doit montrer sa flèche à gauche de celle qui tourne légèrement.
const laneRenderOrder = <LaneArrow>[
  LaneArrow.reverse,
  LaneArrow.sharpLeft,
  LaneArrow.left,
  LaneArrow.slightLeft,
  LaneArrow.mergeToLeft,
  LaneArrow.through,
  LaneArrow.mergeToRight,
  LaneArrow.slightRight,
  LaneArrow.right,
  LaneArrow.sharpRight,
  LaneArrow.none,
];
