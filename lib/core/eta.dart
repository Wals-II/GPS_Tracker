/// Heure d'arrivée estimée en cours de route — pur, sans Flutter.
///
/// Défaut réel : l'heure d'arrivée n'était visible **qu'avant** de partir,
/// dans `RoutePanel`. Dès le guidage lancé, ce panneau est remplacé par la
/// bande « restant / durée / parcouru », et l'heure d'arrivée disparaît.
/// Or c'est l'information qu'un conducteur consulte le plus souvent — c'est
/// elle qu'il communique, pas une durée restante qu'il faudrait additionner
/// à l'heure courante de tête.
///
/// Waze, Google Maps et Plans l'affichent tous les trois en permanence.
library;

/// Durée restante déduite de la part du trajet qui reste à parcourir.
///
/// Volontairement indépendante de la vitesse instantanée : celle-ci tombe à
/// zéro à chaque feu rouge, et l'estimation ferait alors un bond de plusieurs
/// heures avant de revenir. Le moteur a déjà pondéré le trajet par le type de
/// route ; on ne fait qu'en garder la fraction restante.
///
/// Rend `null` si le trajet n'a pas de longueur exploitable : mieux vaut ne
/// rien annoncer qu'une heure fabriquée.
Duration? remainingByDistance(
  Duration total,
  double totalM,
  double remainingM,
) {
  if (!totalM.isFinite || totalM <= 0) return null;
  if (!remainingM.isFinite || remainingM < 0) return null;
  final ratio = (remainingM / totalM).clamp(0.0, 1.0);
  return Duration(seconds: (total.inSeconds * ratio).round());
}

/// Heure d'arrivée : instant courant + durée restante.
///
/// L'instant est un paramètre, jamais `DateTime.now()`, pour que la fonction
/// reste testable.
DateTime etaAt(DateTime now, Duration remaining) => now.add(remaining);

/// Heure sur 24 h, « 07:05 ».
///
/// Zéro en tête tenu : « 7:5 » se lit de travers d'un coup d'œil.
String formatClock(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
