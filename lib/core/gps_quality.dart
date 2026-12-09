/// Qualité du positionnement telle qu'on peut la dire au conducteur — pur.
///
/// Défaut réel : quand la position devient imprécise — tunnel, rue étroite,
/// parking couvert — le pointeur se met à sauter et l'écran ne dit rien.
/// L'utilisateur ne peut pas distinguer « le signal est mauvais » de
/// « l'application est en panne », et c'est la seconde conclusion qu'il tire.
/// Les trois grandes applications affichent toutes un état de signal dégradé.
///
/// L'âge du dernier point, déjà montré par la tuile de vitesse, ne suffit
/// pas : un fix peut être frais **et** faux de cinquante mètres.
library;

/// État du signal, tel qu'il est communiqué.
enum GpsQuality {
  /// Précision inconnue : aucun fix, ou valeur non exploitable. Ne rien
  /// afficher plutôt qu'un verdict inventé.
  unknown,

  /// Utilisable sans réserve pour du guidage.
  good,

  /// Dégradé mais suivi : la position peut sauter d'une rue à l'autre.
  fair,

  /// Position à ne pas croire au carrefour près.
  poor,
}

/// Seuils, en mètres de précision annoncée par le système.
///
/// 15 m : au-delà, en ville, la position peut basculer sur la rue parallèle,
/// donc sur la mauvaise instruction de guidage.
/// 40 m : au-delà, on dépasse le seuil de sortie d'itinéraire lui-même
/// (`offRouteThresholdM`, base 40 m), et plus rien n'est fiable.
const kGpsGoodM = 15.0;
const kGpsFairM = 40.0;

/// Classe une précision annoncée.
///
/// `null`, non finie ou négative valent `unknown` : certains systèmes
/// rendent -1 pour « je ne sais pas », et le prendre pour une précision
/// parfaite serait exactement le mensonge à éviter.
GpsQuality gpsQuality(double? accuracyM) {
  if (accuracyM == null || !accuracyM.isFinite || accuracyM < 0) {
    return GpsQuality.unknown;
  }
  if (accuracyM <= kGpsGoodM) return GpsQuality.good;
  if (accuracyM <= kGpsFairM) return GpsQuality.fair;
  return GpsQuality.poor;
}

/// Vrai s'il faut prévenir le conducteur.
///
/// Un signal correct ne mérite aucun pictogramme : un bandeau permanent
/// cesse d'être lu, et c'est alors l'alerte utile qu'on rate.
bool shouldWarnAboutGps(GpsQuality quality) =>
    quality == GpsQuality.fair || quality == GpsQuality.poor;

/// Texte court, au présent, sans jargon.
String? gpsQualityLabel(GpsQuality quality) => switch (quality) {
      GpsQuality.unknown => null,
      GpsQuality.good => null,
      GpsQuality.fair => 'signal moyen',
      GpsQuality.poor => 'position imprécise',
    };
