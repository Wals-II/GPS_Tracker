/// Mise en forme des grandeurs — un seul endroit pour toute l'application.
///
/// Existe parce que six façons différentes d'écrire une distance et quatre
/// de formater une durée avaient proliféré : la liste des trajets affichait
/// « 0.35 km » là où le détail du même trajet disait « 350 m ».
library;

/// Distance en mètres ou kilomètres, selon l'échelle.
///
/// Sous 1 km on parle en mètres : « 0.35 km » est plus difficile à lire que
/// « 350 m », et donne une fausse impression de précision.
String formatDistance(double meters) {
  if (!meters.isFinite || meters < 0) return '—';
  if (meters < 1000) return '${meters.round()} m';
  if (meters < 10000) return '${(meters / 1000).toStringAsFixed(1)} km';
  // Au-delà de 10 km, la décimale n'apporte rien.
  return '${(meters / 1000).round()} km';
}

/// Distance à annoncer ou à afficher en conduite.
///
/// Arrondie à la précision utile : « 247 m » est faux — la position n'est
/// pas connue au mètre — et illisible d'un coup d'œil.
String formatApproachDistance(double meters) {
  if (!meters.isFinite || meters < 0) return '—';
  if (meters < 20) return 'Maintenant';
  if (meters < 500) return '${(meters / 10).round() * 10} m';
  if (meters < 1000) return '${(meters / 100).round() * 100} m';
  return '${(meters / 100).round() / 10} km';
}

/// Durée compacte : « 5 min », « 1 h 05 ».
String formatDuration(Duration d) {
  if (d.isNegative) return '—';
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  if (hours > 0) return '$hours h ${minutes.toString().padLeft(2, '0')}';
  if (d.inMinutes > 0) return '$minutes min';
  return '${d.inSeconds} s';
}

/// Durée détaillée d'un trajet, secondes comprises sous l'heure.
String formatTripDuration(Duration d) {
  if (d.isNegative) return '—';
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60);
  if (hours > 0) return '$hours h ${minutes.toString().padLeft(2, '0')}';
  return '$minutes min ${seconds.toString().padLeft(2, '0')} s';
}

/// Vitesse en km/h.
///
/// Une décimale sous 20 km/h — à pied, l'écart entre 4,2 et 4,8 compte —
/// aucune au-delà, où elle serait du bruit.
String formatSpeed(double metersPerSecond) {
  if (!metersPerSecond.isFinite || metersPerSecond < 0) return '—';
  final kmh = metersPerSecond * 3.6;
  return kmh < 20
      ? '${kmh.toStringAsFixed(1)} km/h'
      : '${kmh.round()} km/h';
}

/// Allure en minutes par kilomètre, pour la marche et la course.
String formatPace(double secondsPerKm) {
  if (!secondsPerKm.isFinite || secondsPerKm <= 0) return '—';
  final total = secondsPerKm.round();
  return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')} /km';
}
