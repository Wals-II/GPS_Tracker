/// Avancement sur un itinéraire — pur, sans réseau ni Flutter.
///
/// Aucun moteur de routage ne fait ce calcul : projeter la position sur le
/// tracé, savoir ce qu'il reste, et décider qu'on s'en est écarté est
/// entièrement à la charge du client.
library;

import 'dart:math' as math;

import 'maneuver_type.dart';
import 'route.dart';

/// Où l'on en est sur un itinéraire.
class RouteProgress {
  const RouteProgress({
    required this.snapped,
    required this.segmentIndex,
    required this.deviationM,
    required this.remainingM,
    required this.traveledM,
    this.nextManeuver,
    this.distanceToManeuverM = 0,
  });

  /// Position projetée sur le tracé — pas la position brute.
  final RoutePoint snapped;

  /// Index du segment porteur : `points[segmentIndex]` → `[segmentIndex + 1]`.
  final int segmentIndex;

  /// Écart perpendiculaire entre la position réelle et le tracé, en mètres.
  final double deviationM;

  final double remainingM;
  final double traveledM;

  final Maneuver? nextManeuver;
  final double distanceToManeuverM;

  double get progressRatio {
    final total = traveledM + remainingM;
    return total <= 0 ? 0 : (traveledM / total).clamp(0.0, 1.0);
  }

  /// Heure d'arrivée réestimée à partir de la vitesse observée.
  ///
  /// Sous 1 m/s on garde l'estimation du moteur : à l'arrêt, la division
  /// donnerait une arrivée dans plusieurs jours.
  Duration? remainingTime(double speedMps) =>
      speedMps < 1.0 ? null : Duration(seconds: (remainingM / speedMps).round());
}

/// Projette [position] sur [route] et calcule l'avancement.
///
/// [fromSegment] borne la recherche vers l'avant : sur un itinéraire qui
/// repasse près de lui-même (boucle, aller-retour), chercher le segment le
/// plus proche dans tout le tracé ferait sauter l'avancement en arrière.
RouteProgress? projectOnRoute(
  NavRoute route,
  RoutePoint position, {
  int fromSegment = 0,
  int lookAhead = 200,
}) {
  final points = route.points;
  if (points.length < 2) return null;

  final start = fromSegment.clamp(0, points.length - 2);
  final end = math.min(points.length - 1, start + lookAhead);

  var bestIndex = start;
  var bestDistance = double.infinity;
  var bestPoint = points[start];

  for (var i = start; i < end; i++) {
    final projected = _projectOnSegment(points[i], points[i + 1], position);
    final d = distanceBetween(position, projected);
    if (d < bestDistance) {
      bestDistance = d;
      bestIndex = i;
      bestPoint = projected;
    }
  }

  // Distance parcourue = longueur cumulée jusqu'au segment porteur + le
  // morceau entamé ; le reste = total − parcouru.
  //
  // Les longueurs cumulées sont mémoïsées par itinéraire (voir [_cumulative]) :
  // sans ça, on reparcourait tout le tracé à chaque fix — deux boucles O(N),
  // soit des milliers de haversine par seconde sur un long trajet. Ici c'est
  // O(1) par fix.
  final cum = _cumulative(route, points);
  final partial = distanceBetween(points[bestIndex], bestPoint);
  final traveled = cum[bestIndex] + partial;
  final remaining = (cum.last - traveled).clamp(0.0, double.infinity);

  final (maneuver, toManeuver) =
      _nextManeuver(route, bestIndex, bestPoint, points);

  return RouteProgress(
    snapped: bestPoint,
    segmentIndex: bestIndex,
    deviationM: bestDistance,
    remainingM: remaining,
    traveledM: traveled,
    nextManeuver: maneuver,
    distanceToManeuverM: toManeuver,
  );
}

(Maneuver?, double) _nextManeuver(
  NavRoute route,
  int segmentIndex,
  RoutePoint snapped,
  List<RoutePoint> points,
) {
  Maneuver? next;
  for (final m in route.maneuvers) {
    if (m.beginPointIndex > segmentIndex) {
      next = m;
      break;
    }
  }
  if (next == null) return (null, 0);

  final target = next.beginPointIndex.clamp(0, points.length - 1);
  var distance = distanceBetween(snapped, points[segmentIndex + 1]);
  for (var i = segmentIndex + 1; i < target; i++) {
    distance += distanceBetween(points[i], points[i + 1]);
  }
  return (next, distance);
}

/// Manœuvre qui fait vraiment diverger le tracé, par opposition à celles qui
/// longent la route suivie.
///
/// Sert à resserrer le seuil de sortie de route : à un échangeur, deux
/// branches distantes de 15 m ne franchissaient jamais une base de 40 m, donc
/// prendre la mauvaise bretelle n'était jamais détecté. On exclut
/// volontairement continueStraight, keepLeft/Right et rampStraight : là, une
/// voie parallèle longe le tracé sur des kilomètres et un seuil fin
/// produirait un faux positif permanent.
bool maneuverDiverges(ManeuverType type) =>
    type.turns || type == ManeuverType.rampLeft ||
    type == ManeuverType.rampRight;

/// Seuil d'écart au-delà duquel on se considère hors itinéraire.
///
/// Élargi par l'incertitude de la position : sans ça, un fix à ±50 m en ville
/// dense déclencherait des recalculs fantômes en permanence.
///
/// Resserré à [nearManeuverBase] à l'approche d'une manœuvre divergente : voir
/// [maneuverDiverges]. L'incertitude s'ajoute dans les deux cas.
double offRouteThresholdM(
  double accuracyM, {
  double base = 40,
  ManeuverType? nextManeuver,
  double distanceToManeuverM = double.infinity,
  double nearManeuverM = 80,
  double nearManeuverBase = 15,
}) {
  final tight = nextManeuver != null &&
      maneuverDiverges(nextManeuver) &&
      distanceToManeuverM <= nearManeuverM;
  return (tight ? math.min(base, nearManeuverBase) : base) + accuracyM;
}

/// Détecteur de sortie d'itinéraire à hystérésis.
///
/// Un seul point écarté ne suffit pas : le bruit GPS en produit
/// régulièrement. Il faut [consecutiveNeeded] points consécutifs au-delà du
/// seuil, ce qui évite de recalculer pour un rebond isolé.
class OffRouteDetector {
  OffRouteDetector({
    this.consecutiveNeeded = 3,
    this.base = 40,
    this.graceDelay = const Duration(seconds: 15),
  });

  final int consecutiveNeeded;
  final double base;

  /// Durée pendant laquelle un nouveau déclenchement est retenu après le
  /// précédent, sauf écart énorme (plus de trois fois le seuil).
  final Duration graceDelay;

  int _strikes = 0;

  /// Date du dernier déclenchement, survivant à [reset].
  DateTime? _lastFire;

  /// Un recalcul a déjà été demandé pour cette sortie de route.
  ///
  /// Sépare « on est hors itinéraire » de « on vient de le découvrir ».
  /// Sans ce drapeau, il fallait écrire `_strikes == consecutiveNeeded`, et
  /// une seule position comptée deux fois — ce qui arrive dès qu'un flux est
  /// écouté par deux abonnés — faisait passer le compteur de 2 à 4 : le
  /// recalcul n'était alors **jamais** déclenché, et le conducteur restait
  /// guidé sur une route qu'il avait quittée.
  bool _fired = false;

  int get strikes => _strikes;
  bool get isOffRoute => _strikes >= consecutiveNeeded;

  /// Enregistre un point. Retourne `true` au moment précis où l'on bascule
  /// hors itinéraire — une seule fois, pour ne déclencher qu'un recalcul.
  bool update(RouteProgress progress, double accuracyM, {DateTime? now}) {
    final threshold = offRouteThresholdM(
      accuracyM,
      base: base,
      nextManeuver: progress.nextManeuver?.type,
      distanceToManeuverM: progress.distanceToManeuverM,
    );
    if (progress.deviationM <= threshold) {
      _strikes = 0;
      _fired = false;
      return false;
    }
    _strikes++;
    if (_strikes < consecutiveNeeded || _fired) return false;

    // Délai de grâce après un déclenchement : le recalcul remet le détecteur
    // à zéro, donc rien n'empêchait d'en relancer un quelques secondes plus
    // tard dès que le GPS oscillait entre deux rues en ville dense.
    // L'échappatoire : un écart énorme signifie que le recalcul lui-même
    // s'est trompé, et là il faut recommencer tout de suite.
    final at = now ?? DateTime.now();
    final since = _lastFire;
    final farBeyond = progress.deviationM > threshold * 3;
    if (since != null && at.difference(since) < graceDelay && !farBeyond) {
      return false;
    }

    _fired = true;
    _lastFire = at;
    return true;
  }

  /// Reprend la détection à zéro, **sans** oublier la date du dernier
  /// déclenchement : c'est justement cet oubli qui ouvrait la boucle de
  /// recalculs, puisque `goTo` appelle `reset()` à chaque tentative.
  void reset() {
    _strikes = 0;
    _fired = false;
  }

  /// Réarme tout, délai de grâce compris. Pour un itinéraire réellement
  /// nouveau, où l'historique précédent n'a plus de sens.
  void resetAll() {
    reset();
    _lastFire = null;
  }
}

/// Projette un point sur un segment, en plan local.
///
/// À l'échelle d'un segment d'itinéraire (quelques dizaines de mètres), la
/// courbure terrestre est négligeable ; on corrige seulement la longitude par
/// le cosinus de la latitude, sans quoi les distances est-ouest seraient
/// surestimées de 33 % à Paris.
RoutePoint _projectOnSegment(RoutePoint a, RoutePoint b, RoutePoint p) {
  final latScale = math.cos(a.lat * math.pi / 180.0);

  final ax = a.lon * latScale;
  final ay = a.lat;
  final bx = b.lon * latScale;
  final by = b.lat;
  final px = p.lon * latScale;
  final py = p.lat;

  final dx = bx - ax;
  final dy = by - ay;
  final lengthSquared = dx * dx + dy * dy;
  if (lengthSquared == 0) return a;

  // t borné à [0, 1] : la projection reste sur le segment, elle ne part pas
  // sur son prolongement.
  final t = (((px - ax) * dx + (py - ay) * dy) / lengthSquared).clamp(0.0, 1.0);
  return RoutePoint(ay + t * dy, (ax + t * dx) / latScale);
}

/// Détecteur d'arrivée à destination.
///
/// Deux conditions, pas une : être proche **et** ne plus avancer. La seule
/// distance déclencherait en traversant un rond-point adjacent à l'arrivée ;
/// la seule vitesse déclencherait à chaque feu rouge.
///
/// Seconde voie d'entrée : être entré dans le rayon d'arrivée puis voir la
/// distance restante repartir à la hausse. Sans elle, passer devant chez soi
/// à 40 km/h ne déclenchait jamais l'annonce.
class ArrivalDetector {
  ArrivalDetector({
    this.radiusM = 40,
    this.maxSpeedMps = 2.5,
    this.consecutiveNeeded = 2,
    this.passedMarginM = 5,
  });

  /// Rayon d'arrivée. 40 m couvre l'imprécision urbaine sans déclencher
  /// dans la rue voisine.
  final double radiusM;

  /// Au-dessus, on ne fait que passer devant.
  final double maxSpeedMps;

  final int consecutiveNeeded;

  /// Croissance de la distance restante à partir de laquelle on considère
  /// que la destination est derrière soi. Quelques mètres de marge : dans le
  /// rayon d'arrivée, le bruit GPS fait osciller la distance restante.
  final double passedMarginM;

  int _strikes = 0;
  bool _fired = false;

  /// On est déjà entré dans le rayon d'arrivée, et distance minimale atteinte.
  bool _wasInside = false;
  double _closest = double.infinity;

  bool get hasArrived => _fired;

  /// Retourne `true` au moment précis de l'arrivée — une seule fois.
  bool update(RouteProgress progress, double speedMps) {
    if (_fired) return false;

    final close = progress.remainingM <= radiusM;
    if (close) {
      _wasInside = true;
      _closest = math.min(_closest, progress.remainingM);
    }

    // Seconde voie : on est passé devant sans ralentir. Exiger la lenteur
    // faisait qu'un passage à 40 km/h devant la destination n'était jamais
    // confirmé — c'est la détection de sortie de route qui prenait la main
    // et lançait un recalcul, parfois un demi-tour.
    if (_wasInside && progress.remainingM > _closest + passedMarginM) {
      _fired = true;
      return true;
    }

    final slow = speedMps <= maxSpeedMps;
    if (!close || !slow) {
      _strikes = 0;
      return false;
    }

    _strikes++;
    if (_strikes < consecutiveNeeded) return false;
    _fired = true;
    return true;
  }

  void reset() {
    _strikes = 0;
    _fired = false;
    _wasInside = false;
    _closest = double.infinity;
  }
}

/// Cap de l'itinéraire à partir du segment [segmentIndex].
///
/// **Pourquoi pas le cap GPS.** Le cap route (course over ground) n'existe
/// qu'en mouvement : sous 1,5 m/s il oscille au hasard, et à l'arrêt il
/// n'existe pas du tout. Or c'est précisément à l'arrêt — au départ, à un
/// feu, dans un bouchon — qu'une carte mal orientée désoriente le plus.
/// Le tracé, lui, connaît la direction de la route à tout instant.
///
/// Un magnétomètre ne résout pas ce cas : il donne l'orientation du
/// **boîtier**, pas celle du véhicule. Téléphone posé de travers sur son
/// support, la carte partirait à 90° de la route.
///
/// On regarde [lookaheadM] mètres devant plutôt que le seul segment porteur :
/// un tracé OSM enchaîne des segments de quelques mètres dont l'orientation
/// individuelle est dominée par le bruit de numérisation.
///
/// Rend `null` si le tracé est trop court pour porter une direction.
double? routeBearing(
  List<RoutePoint> points,
  int segmentIndex, {
  double lookaheadM = 30,
}) {
  if (points.length < 2) return null;

  final from = segmentIndex.clamp(0, points.length - 2);
  final origin = points[from];

  for (var i = from + 1; i < points.length; i++) {
    if (distanceBetween(origin, points[i]) >= lookaheadM) {
      return _bearing(origin, points[i]);
    }
  }

  // Fin de tracé avant d'atteindre la distance de visée : le dernier point
  // reste la meilleure direction disponible.
  final last = points.last;
  return distanceBetween(origin, last) > 0 ? _bearing(origin, last) : null;
}

/// Cap de `a` vers `b`, en degrés depuis le nord géographique.
double _bearing(RoutePoint a, RoutePoint b) {
  final lat1 = _rad(a.lat);
  final lat2 = _rad(b.lat);
  final dLon = _rad(b.lon - a.lon);
  final y = math.sin(dLon) * math.cos(lat2);
  final x = math.cos(lat1) * math.sin(lat2) -
      math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

double _rad(double deg) => deg * math.pi / 180.0;

/// Portion d'itinéraire qui reste à parcourir.
///
/// Le tracé déjà passé n'aide plus : en ville il double la rue d'à côté, et
/// dans un échangeur il se superpose à celui qu'on suit — on ne sait plus
/// quelle branche prendre. Les apps de navigation l'effacent au fur et à
/// mesure pour cette raison.
///
/// Le premier point rendu est la position **projetée**, pas le point de
/// tracé suivant : sans cela la ligne repartirait devant le véhicule, avec
/// un trou entre lui et sa route.
///
/// Rend [points] tel quel si l'avancement est inconnu : mieux vaut tout
/// montrer que rien.
List<RoutePoint> remainingRoute(
  List<RoutePoint> points,
  RouteProgress? progress,
) {
  if (progress == null || points.length < 2) return points;

  final from = progress.segmentIndex.clamp(0, points.length - 2);
  return [progress.snapped, ...points.sublist(from + 1)];
}

/// Projette des sections d'encombrement sur la portion d'itinéraire qui reste.
///
/// Les index des sections renvoient aux points **complets** de l'itinéraire,
/// mais la carte ne dessine que le tracé restant (voir [remainingRoute]) :
/// `[progress.snapped, ...points.sublist(from + 1)]`. On réaligne donc chaque
/// section sur ce tracé tronqué — l'index complet `i` devient `i - from`, et
/// tout ce qui commence derrière nous est ramené à 0 (la position projetée).
/// Les sections entièrement passées sont écartées.
///
/// Sans avancement connu (aperçu avant départ), le tracé restant est le tracé
/// complet : on rend les sections telles quelles.
List<CongestionSection> remainingCongestion(
  List<CongestionSection> sections,
  RouteProgress? progress,
) {
  if (progress == null || sections.isEmpty) return sections;
  final from = progress.segmentIndex;
  final out = <CongestionSection>[];
  for (final s in sections) {
    if (s.endIndex <= from) continue; // entièrement derrière nous
    out.add(
      CongestionSection(
        startIndex: s.startIndex <= from ? 0 : s.startIndex - from,
        endIndex: s.endIndex - from,
        severity: s.severity,
      ),
    );
  }
  return out;
}

/// Longueurs cumulées d'un itinéraire, mémoïsées par instance de [NavRoute].
///
/// `cum[i]` = distance du départ jusqu'à `points[i]` ; `cum.last` = longueur
/// totale. Calculé une seule fois par itinéraire, puis réutilisé à chaque fix.
/// L'`Expando` est une référence faible : l'entrée s'efface quand
/// l'itinéraire est oublié, sans fuite mémoire.
final _cumCache = Expando<List<double>>('routeCumulative');

List<double> _cumulative(NavRoute route, List<RoutePoint> points) {
  final cached = _cumCache[route];
  if (cached != null && cached.length == points.length) return cached;
  final out = List<double>.filled(points.length, 0);
  for (var i = 1; i < points.length; i++) {
    out[i] = out[i - 1] + distanceBetween(points[i - 1], points[i]);
  }
  _cumCache[route] = out;
  return out;
}
