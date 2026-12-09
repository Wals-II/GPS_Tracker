/// Géométrie d'un rond-point — pure, testable sans carte.
///
/// Sert à dessiner l'icône de manœuvre à partir de la **forme réelle** du
/// tracé, et non d'un pictogramme figé. Material ne fournit que deux dessins
/// de rond-point (`roundabout_left`, `roundabout_right`) qui ne disent ni la
/// sortie ni son côté : ils affichaient une sortie à gauche là où le tracé
/// partait à droite. Un vrai GPS oriente la flèche sur l'angle mesuré ; c'est
/// ce que reconstitue ce fichier.
library;

import 'dart:math' as math;

import 'route.dart';

/// Angle de la branche de sortie par rapport à l'entrée, en degrés signés.
///
/// 0 = tout droit, +90 = quart de tour à droite, -90 = à gauche, ±180 =
/// demi-tour. C'est l'angle dont il faut faire pivoter la flèche de sortie
/// depuis le haut de l'icône.
///
/// Mesuré sur la géométrie (cap juste avant l'entrée contre cap juste après
/// la sortie), jamais déduit du numéro de sortie : deux ronds-points « 2e
/// sortie » ne pointent pas au même endroit si leurs branches sont
/// irrégulières.
///
/// [enterIndex] est le premier point de la manœuvre d'entrée, [exitIndex]
/// celui de la manœuvre qui suit (là où l'on a quitté l'anneau). Rend `null`
/// si la géométrie ne permet pas de conclure — le rendu retombe alors sur
/// une icône générique plutôt que d'inventer un angle.
double? roundaboutExitAngle(
  List<RoutePoint> points,
  int enterIndex,
  int exitIndex,
) {
  final entry = _headingInto(points, enterIndex);
  final exit = _headingOutOf(points, exitIndex);
  if (entry == null || exit == null) return null;
  return _signedDelta(entry, exit);
}

/// Cap du dernier segment distinct arrivant en [idx], en degrés depuis le
/// nord. Remonte tant que les points sont confondus : sur un anneau, les
/// sommets sont serrés et deux points identiques ne définissent aucun cap.
double? _headingInto(List<RoutePoint> points, int idx) {
  if (idx <= 0 || idx >= points.length) return null;
  final to = points[idx];
  for (var j = idx - 1; j >= 0; j--) {
    if (distanceBetween(points[j], to) > 1) return _bearing(points[j], to);
  }
  return null;
}

/// Cap du premier segment distinct partant de [idx].
double? _headingOutOf(List<RoutePoint> points, int idx) {
  if (idx < 0 || idx >= points.length - 1) return null;
  final from = points[idx];
  for (var j = idx + 1; j < points.length; j++) {
    if (distanceBetween(from, points[j]) > 1) return _bearing(from, points[j]);
  }
  return null;
}

double _bearing(RoutePoint a, RoutePoint b) {
  final la1 = a.lat * math.pi / 180;
  final la2 = b.lat * math.pi / 180;
  final dLon = (b.lon - a.lon) * math.pi / 180;
  final y = math.sin(dLon) * math.cos(la2);
  final x = math.cos(la1) * math.sin(la2) -
      math.sin(la1) * math.cos(la2) * math.cos(dLon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

/// Écart signé de [from] vers [to], ramené dans [-180, 180]. Positif à
/// droite (sens horaire), négatif à gauche.
double _signedDelta(double from, double to) => (to - from + 540) % 360 - 180;
