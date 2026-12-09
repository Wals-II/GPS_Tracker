/// Conduit un véhicule fictif le long d'un itinéraire calculé.
///
/// Rejouer une trace fixe, comme le faisait la démo précédente, ne prouve
/// rien : la trace ne suit pas l'itinéraire, donc ni le guidage vocal, ni la
/// sortie de route, ni l'arrivée ne se déclenchent jamais. Ici la voiture
/// roule sur le tracé qui vient d'être calculé, et tout le reste de l'app
/// réagit comme en conditions réelles.
///
/// Pur : aucun Flutter, aucun temps réel. On avance d'un `dt` explicite, ce
/// qui rend chaque comportement vérifiable en test.
library;

import 'dart:math' as math;

import 'route.dart';

/// Position instantanée du véhicule fictif.
class SimFix {
  const SimFix({
    required this.lat,
    required this.lon,
    required this.speedMps,
    required this.headingDeg,
    required this.distanceAlongM,
  });

  final double lat;
  final double lon;
  final double speedMps;
  final double headingDeg;
  final double distanceAlongM;
}

/// Véhicule fictif qui suit [points], en respectant les durées que le moteur
/// de routage a prévues pour chaque manœuvre.
class RouteSimulator {
  RouteSimulator({
    required this.points,
    this.maneuvers = const [],
    this.speedFactor = 1.0,
  }) : _cum = _cumulative(points);

  final List<RoutePoint> points;

  /// Sert à deux choses : la vitesse de croisière de chaque tronçon, et le
  /// repérage des virages où il faut ralentir.
  final List<Maneuver> maneuvers;

  /// Accélère le déroulé sans déformer la physique : à 4, on parcourt le
  /// trajet quatre fois plus vite, mais on freine toujours avant les virages.
  final double speedFactor;

  final List<double> _cum;

  double _d = 0;
  double _v = 0;

  /// Accélération d'une voiture ordinaire, pas d'une voiture de sport : la
  /// jauge de vitesse doit monter progressivement, pas sauter.
  static const _accelMps2 = 1.8;

  /// Freinage confortable. Sert aussi à calculer, à l'envers, à quelle
  /// distance d'un virage il faut commencer à lever le pied.
  static const _decelMps2 = 3.0;

  /// Vitesse de passage d'un virage : ~14 km/h.
  static const _turnSpeedMps = 4.0;

  /// Bornes de la vitesse de croisière déduite du routage. Une manœuvre très
  /// courte donne un quotient absurde ; sans bornes, la démo ferait des
  /// pointes à 300 km/h ou resterait immobile.
  static const _minCruiseMps = 2.0;
  static const _maxCruiseMps = 36.0;

  double get totalM => _cum.isEmpty ? 0 : _cum.last;
  double get distanceAlongM => _d;
  double get speedMps => _v;
  bool get finished => totalM > 0 && _d >= totalM;

  /// Avance de [dtSeconds] et rend la nouvelle position.
  ///
  /// Rend `null` si l'itinéraire est trop court pour être parcouru.
  SimFix? advance(double dtSeconds, {double? speedLimitMps}) {
    if (points.length < 2 || totalM <= 0) return null;

    // En démo, si la limite du tronçon est connue, on roule à la limite (et
    // on la dépasse par vagues) au lieu de l'allure lissée du routage : c'est
    // la seule façon d'éprouver, sans bouger, le passage au rouge du
    // compteur. Le freinage avant virage reste prioritaire.
    final cruise = (speedLimitMps != null && speedLimitMps > 0)
        ? demoSpeedTargetMps(speedLimitMps, _d)
        : _cruiseAt(_d);
    final target = math.min(cruise, _brakingLimitAt(_d));
    // Rampe : on ne téléporte pas la vitesse à sa cible, sinon la jauge
    // clignote et le cap calculé par l'app saute.
    if (_v < target) {
      _v = math.min(target, _v + _accelMps2 * dtSeconds);
    } else {
      _v = math.max(target, _v - _decelMps2 * dtSeconds);
    }

    _d = math.min(totalM, _d + _v * dtSeconds * speedFactor);
    if (_d >= totalM) _v = 0;

    return _fixAt(_d);
  }

  /// Remet le véhicule au départ, à l'arrêt.
  void reset() {
    _d = 0;
    _v = 0;
  }

  /// Vitesse de croisière prévue par le routage là où l'on se trouve.
  double _cruiseAt(double d) {
    final i = _segmentIndexAt(d);
    for (var k = maneuvers.length - 1; k >= 0; k--) {
      final m = maneuvers[k];
      if (m.beginPointIndex > i) continue;
      final seconds = m.duration.inMilliseconds / 1000;
      if (seconds <= 0 || m.distanceM <= 0) break;
      return (m.distanceM / seconds).clamp(_minCruiseMps, _maxCruiseMps);
    }
    // Sans manœuvre exploitable : allure urbaine, 50 km/h.
    return 13.9;
  }

  /// Vitesse maximale compatible avec le prochain virage.
  ///
  /// v² = u² + 2·a·d, résolu pour la vitesse qu'on peut encore avoir ici tout
  /// en étant à [_turnSpeedMps] au virage. C'est ce qui fait ralentir la
  /// démo avant une sortie, au lieu de pivoter à pleine vitesse.
  double _brakingLimitAt(double d) {
    final ahead = _nextTurnDistance(d);
    if (ahead == null) return double.infinity;
    return math.sqrt(
      _turnSpeedMps * _turnSpeedMps + 2 * _decelMps2 * math.max(0, ahead),
    );
  }

  double? _nextTurnDistance(double d) {
    for (final m in maneuvers) {
      if (!m.type.turns) continue;
      final idx = m.beginPointIndex;
      if (idx < 0 || idx >= _cum.length) continue;
      final at = _cum[idx];
      if (at > d) return at - d;
    }
    return null;
  }

  int _segmentIndexAt(double d) {
    // Les itinéraires longs ont des milliers de points ; une recherche
    // linéaire à chaque pas les reparcourrait en entier.
    var lo = 0;
    var hi = _cum.length - 1;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (_cum[mid] <= d) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return (lo - 1).clamp(0, points.length - 2);
  }

  SimFix _fixAt(double d) {
    final i = _segmentIndexAt(d);
    final a = points[i];
    final b = points[i + 1];
    final segment = _cum[i + 1] - _cum[i];
    final t = segment <= 0 ? 0.0 : ((d - _cum[i]) / segment).clamp(0.0, 1.0);

    return SimFix(
      lat: a.lat + (b.lat - a.lat) * t,
      lon: a.lon + (b.lon - a.lon) * t,
      speedMps: _v,
      headingDeg: _bearing(a, b),
      distanceAlongM: d,
    );
  }

  static List<double> _cumulative(List<RoutePoint> pts) {
    if (pts.isEmpty) return const [];
    final out = List<double>.filled(pts.length, 0);
    for (var i = 1; i < pts.length; i++) {
      out[i] = out[i - 1] + distanceBetween(pts[i - 1], pts[i]);
    }
    return out;
  }

  static double _bearing(RoutePoint a, RoutePoint b) {
    const toRad = math.pi / 180;
    final lat1 = a.lat * toRad;
    final lat2 = b.lat * toRad;
    final dLon = (b.lon - a.lon) * toRad;
    final y = math.sin(dLon) * math.cos(lat2);
    final x = math.cos(lat1) * math.sin(lat2) -
        math.sin(lat1) * math.cos(lat2) * math.cos(dLon);
    return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
  }
}


/// Vitesse cible d'une démo qui longe une limite connue.
///
/// On tient la limite, puis on la franchit par paliers : sans dépassement, le
/// compteur ne passerait jamais au rouge et la démo ne prouverait rien. Le
/// dépassement est de +12 %, au-delà de la marge de tolérance de 5 %, donc
/// franchement dans le rouge.
///
/// Fonction de la seule distance parcourue — ni horloge, ni hasard — pour
/// rester déterministe et testable.
double demoSpeedTargetMps(double limitMps, double distanceM) {
  // Cycle d'un kilomètre : 700 m à la limite, 300 m au-dessus.
  final phase = distanceM % 1000;
  return phase >= 700 ? limitMps * 1.12 : limitMps;
}
