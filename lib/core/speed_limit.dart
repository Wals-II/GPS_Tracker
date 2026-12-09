/// Limitation de vitesse de la route empruntée.
///
/// **Donnée indicative, jamais une autorité.** Elle vient du tag `maxspeed`
/// d'OpenStreetMap, dont la couverture est inégale : mesurée à 84 % des
/// tronçons sur Paris → Versailles, dont 6 tronçons d'autoroute sur 6, mais
/// nulle sur certaines voies de desserte. Un panneau physique prime toujours.
///
/// Deux conséquences tenues dans le code :
///
/// - « inconnu » et « pas de limite » sont deux choses différentes. Afficher
///   0 ou rien du tout quand la donnée manque ferait croire à une route sans
///   limite ;
/// - rien ici ne localise un dispositif de contrôle. C'est une comparaison
///   entre sa propre vitesse et une donnée cartographique, ce que fait
///   n'importe quel tableau de bord.
///
/// Pur : aucune requête, aucun Flutter.
library;

/// Limitation en vigueur sur un tronçon.
class SpeedLimit {
  const SpeedLimit({required this.kmh, this.roadName, this.estimated = false});

  final int kmh;

  /// Nom du tronçon, pour savoir quand la donnée devient caduque.
  final String? roadName;

  /// Vrai quand la valeur ne vient pas d'un `maxspeed` relevé mais d'une
  /// **estimation** : la limite par défaut du pays pour ce type de route, faute
  /// de donnée. À signaler à l'écran pour ne pas la faire passer pour une
  /// certitude.
  final bool estimated;

  @override
  bool operator ==(Object other) =>
      other is SpeedLimit &&
      other.kmh == kmh &&
      other.roadName == roadName &&
      other.estimated == estimated;

  @override
  int get hashCode => Object.hash(kmh, roadName, estimated);

  @override
  String toString() =>
      'SpeedLimit($kmh km/h${roadName == null ? '' : ' $roadName'}'
      '${estimated ? ' ~estimée' : ''})';
}

/// Marge avant de signaler un dépassement.
///
/// 5 %, l'ordre de grandeur de l'erreur d'un compteur de véhicule, qui sur-
/// estime légèrement par construction réglementaire. Sans marge, rouler à la
/// limite exacte déclencherait l'alerte en permanence et on cesserait de la
/// regarder.
const kSpeedToleranceRatio = 0.05;

/// Vrai si l'on dépasse [limit] au-delà de la marge.
bool isOverLimit(double speedMps, SpeedLimit? limit,
    {double tolerance = kSpeedToleranceRatio}) {
  if (limit == null) return false;
  return speedMps * 3.6 > limit.kmh * (1 + tolerance);
}

/// Décide quand redemander la limitation au serveur.
///
/// Le serveur public FOSSGIS est limité à environ une requête par seconde et
/// n'est pas destiné à la production : interroger à chaque position serait
/// abusif et inutile, une limitation ne changeant qu'en changeant de route.
class SpeedLimitPolicy {
  SpeedLimitPolicy({
    this.minDistanceM = 150,
    this.minInterval = const Duration(seconds: 20),
    this.staleAfterM = 600,
  });

  /// Distance parcourue au-delà de laquelle une limitation non reconfirmée
  /// cesse d'être crédible.
  ///
  /// Sans cela, la dernière valeur trouvée reste affichée indéfiniment : on
  /// relève 30 km/h sur un quai, puis plus rien pendant vingt kilomètres
  /// d'autoroute, et le panneau continue d'annoncer 30. Un chiffre faux est
  /// pire qu'un panneau vide, parce qu'on le croit.
  final double staleAfterM;

  /// Distance parcourue au-delà de laquelle on a pu changer de route.
  final double minDistanceM;

  /// Délai plancher entre deux interrogations, même à l'arrêt.
  final Duration minInterval;

  DateTime? _lastAt;
  double _distanceSinceM = 0;

  /// Comptabilise un déplacement depuis la dernière interrogation.
  void advance(double metres) => _distanceSinceM += metres;

  /// Vrai s'il faut redemander maintenant.
  bool shouldRefresh(DateTime now) {
    final last = _lastAt;
    if (last == null) return true;
    if (now.difference(last) < minInterval) return false;
    return _distanceSinceM >= minDistanceM;
  }

  /// À appeler quand une interrogation part.
  void markRequested(DateTime now) {
    _lastAt = now;
    _distanceSinceM = 0;
  }

  /// À appeler quand une réponse **utile** arrive.
  void markConfirmed() => _distanceSinceConfirmM = 0;

  /// Comptabilise le déplacement depuis la dernière confirmation.
  void advanceSinceConfirm(double metres) => _distanceSinceConfirmM += metres;

  /// Vrai si la limitation affichée n'est plus crédible.
  bool get isStale => _distanceSinceConfirmM >= staleAfterM;

  double _distanceSinceConfirmM = 0;

  void reset() {
    _lastAt = null;
    _distanceSinceM = 0;
    _distanceSinceConfirmM = 0;
  }
}
