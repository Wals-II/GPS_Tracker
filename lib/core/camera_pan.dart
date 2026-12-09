/// Détection d'un déplacement de carte à la main — pur, testable sans moteur.
///
/// Le plugin MapLibre ne dit pas *qui* a bougé la caméra : nos propres
/// recentrages et le glissement du doigt arrivent par le même événement, et
/// le seul signal prévu (`onCameraTrackingDismissed`) ne se déclenche qu'avec
/// le mode de suivi natif, qu'on n'utilise pas — on dessine notre propre
/// marqueur. Résultat : la carte se recentrait sans cesse, impossible de
/// regarder ailleurs.
///
/// On distingue donc géométriquement : si la caméra s'est éloignée de la
/// position qu'on lui a **commandée** de plus de quelques dizaines de pixels,
/// c'est un geste de l'utilisateur, pas un recentrage à nous.
library;

import 'dart:math' as math;

import 'route.dart';

/// Mètres couverts par un pixel écran, en projection Web Mercator, à ce
/// [zoom] et cette latitude. La circonférence équatoriale (~40 075 km) tient
/// sur 256 px au zoom 0 ; chaque niveau double la résolution.
double metersPerPixel(double zoom, double latDeg) =>
    156543.03392804097 *
    math.cos(latDeg * math.pi / 180) /
    math.pow(2, zoom);

/// Vrai si l'écart entre la cible commandée et la position réelle de la caméra
/// dépasse [thresholdPx] pixels — signe d'un déplacement à la main.
///
/// Le seuil est en **pixels**, pas en mètres : un même glissement du doigt
/// couvre la même distance à l'écran quel que soit le zoom, alors qu'en mètres
/// il vaudrait des kilomètres en vue large et quelques mètres en vue serrée.
bool cameraMovedByUser({
  required double commandedLat,
  required double commandedLon,
  required double actualLat,
  required double actualLon,
  required double zoom,
  double thresholdPx = 50,
}) {
  final metres = distanceBetween(
    RoutePoint(commandedLat, commandedLon),
    RoutePoint(actualLat, actualLon),
  );
  return metres > thresholdPx * metersPerPixel(zoom, actualLat);
}
