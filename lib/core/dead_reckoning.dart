/// Position continue du véhicule entre deux fixes GPS.
///
/// **Le saccadé ne venait pas d'un manque d'interpolation, mais d'une
/// interpolation interrompue.** Chaque fix relançait une animation de
/// caméra de 900 ms ; le fix suivant arrivant vers 1000 ms, le moteur
/// réorientait sa trajectoire en plein vol. Une animation coupée puis
/// relancée ailleurs produit une cassure de vitesse — visible, et d'autant
/// plus gênante qu'elle se répète chaque seconde.
///
/// Ici on calcule nous-mêmes une position continue, et l'on ne pousse à la
/// caméra que de petits incréments dont la durée d'animation ne dépasse
/// jamais l'intervalle avant le suivant. Plus rien n'est interrompu.
///
/// Deux mécanismes, tous deux nécessaires :
///
/// - **l'estime** : entre deux fixes on avance à la vitesse et au cap
///   connus, ce qui supprime le retard d'une seconde du marqueur ;
/// - **la poursuite** : quand le fix réel arrive, on ne s'y recale pas d'un
///   coup — l'estimation converge vers lui. Un recalage brutal ferait
///   sauter le marqueur, parfois en arrière.
///
/// Pur : tout se vérifie avec des `dt` explicites, sans horloge ni carte.
library;

import 'dart:math' as math;

const _earthRadiusM = 6371000.0;

/// Position, cap et vitesse estimés à un instant donné.
class VehicleEstimate {
  const VehicleEstimate({
    required this.lat,
    required this.lon,
    required this.bearingDeg,
    required this.speedMps,
  });

  final double lat;
  final double lon;
  final double bearingDeg;
  final double speedMps;
}

/// Avance [from] de [dtSeconds] à vitesse et cap constants.
///
/// Immobile sous 0,3 m/s : le bruit de vitesse d'un GPS à l'arrêt vaut
/// quelques dixièmes de m/s, et l'intégrer ferait dériver le marqueur en
/// continu sur une voiture garée.
VehicleEstimate deadReckon(VehicleEstimate from, double dtSeconds) {
  if (from.speedMps < 0.3 || dtSeconds <= 0) return from;

  final angular = from.speedMps * dtSeconds / _earthRadiusM;
  final bearing = from.bearingDeg * math.pi / 180;
  final lat1 = from.lat * math.pi / 180;
  final lon1 = from.lon * math.pi / 180;

  final lat2 = math.asin(
    math.sin(lat1) * math.cos(angular) +
        math.cos(lat1) * math.sin(angular) * math.cos(bearing),
  );
  final lon2 = lon1 +
      math.atan2(
        math.sin(bearing) * math.sin(angular) * math.cos(lat1),
        math.cos(angular) - math.sin(lat1) * math.sin(lat2),
      );

  return VehicleEstimate(
    lat: lat2 * 180 / math.pi,
    lon: lon2 * 180 / math.pi,
    bearingDeg: from.bearingDeg,
    speedMps: from.speedMps,
  );
}

/// Rapproche [estimate] de [target] sans jamais sauter.
///
/// Lissage exponentiel : après [tauSeconds] de correction, environ 63 % de
/// l'écart est résorbé ; après cinq fois cette durée, plus de 99 %.
///
/// [tauSeconds] est un compromis assumé. Trop court, on retrouve la cassure
/// qu'on cherche à supprimer. Trop long, l'estimation traîne derrière la
/// trajectoire réelle et coupe les virages serrés.
VehicleEstimate chase(
  VehicleEstimate estimate,
  VehicleEstimate target,
  double dtSeconds, {
  double tauSeconds = 0.45,
}) {
  if (dtSeconds <= 0) return estimate;
  final alpha = 1 - math.exp(-dtSeconds / tauSeconds);

  // Chemin angulaire le plus court : sans cela, corriger 350° vers 10°
  // ferait faire un tour complet à la carte.
  final delta = ((target.bearingDeg - estimate.bearingDeg + 540) % 360) - 180;

  return VehicleEstimate(
    lat: estimate.lat + (target.lat - estimate.lat) * alpha,
    lon: estimate.lon + (target.lon - estimate.lon) * alpha,
    bearingDeg: (estimate.bearingDeg + delta * alpha + 360) % 360,
    speedMps: estimate.speedMps + (target.speedMps - estimate.speedMps) * alpha,
  );
}

/// Un pas de la boucle d'affichage.
///
/// Extrapole d'abord où le véhicule devrait être compte tenu du temps
/// écoulé depuis le dernier fix, puis fait converger l'estimation vers ce
/// point.
VehicleEstimate stepEstimate({
  required VehicleEstimate estimate,
  required VehicleEstimate lastFix,
  required double secondsSinceFix,
  required double dtSeconds,
  double tauSeconds = 0.45,
}) =>
    chase(
      estimate,
      deadReckon(lastFix, secondsSinceFix),
      dtSeconds,
      tauSeconds: tauSeconds,
    );

/// Ce qu'on sait vraiment de la position affichée.
///
/// L'estime permet de continuer à avancer sans fix — un tunnel urbain se
/// traverse sans que personne ne remarque rien. Mais elle ne fait
/// qu'extrapoler : plus le temps passe sans mesure, plus la position montrée
/// est une supposition. La montrer comme certaine finit par mentir.
enum FixConfidence {
  /// Mesure récente. Rien à signaler.
  fresh,

  /// Plus de mesure depuis un moment : la position est extrapolée. On le dit
  /// sans interrompre le guidage, les manœuvres proches restant fiables.
  estimated,

  /// Trop longtemps sans mesure. On ne sait plus où l'on est, et il faut le
  /// dire franchement plutôt que de laisser croire à une position juste.
  lost,
}

/// Au-delà de ce délai sans fix, la position devient une estimation avouée.
///
/// 20 s : la plupart des tunnels urbains et des passages couverts se
/// traversent en moins, sans qu'aucune manœuvre proche soit ratée. Avertir
/// plus tôt ferait clignoter un avertissement à chaque pont.
const kEstimatedAfterS = 20.0;

/// Au-delà de ce délai, on ne prétend plus savoir.
///
/// 45 s : à 90 km/h, cela fait plus d'un kilomètre d'erreur possible si une
/// bretelle a été prise entre-temps. Au-delà, l'estime devient plus
/// dangereuse qu'utile.
const kLostAfterS = 45.0;

/// Confiance accordée à la position, d'après le temps écoulé depuis le
/// dernier fix réel.
FixConfidence confidenceFor(double secondsSinceFix) {
  if (!secondsSinceFix.isFinite || secondsSinceFix < kEstimatedAfterS) {
    return FixConfidence.fresh;
  }
  return secondsSinceFix < kLostAfterS
      ? FixConfidence.estimated
      : FixConfidence.lost;
}

/// Au-delà de ce délai, on ne rattrape plus : on se repose.
///
/// 10 s, très au-dessus du rythme normal d'environ 1 Hz, donc jamais atteint
/// en usage courant. Sert aux reprises : onglet revenu au premier plan,
/// téléphone déverrouillé, appel terminé. Faire converger l'estime depuis une
/// position vieille de plusieurs minutes produirait un glissement absurde à
/// travers la ville.
const kResyncAfterS = 10.0;

/// Vrai s'il faut se replacer d'un coup plutôt que converger.
bool shouldResync(double secondsSinceLastFix) =>
    !secondsSinceLastFix.isFinite || secondsSinceLastFix > kResyncAfterS;
