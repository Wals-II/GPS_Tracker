import 'dart:math' as math;

import 'geo_sample.dart';
import 'format.dart';

const double _earthRadiusM = 6371000.0;

/// Distance orthodromique entre deux points, en mètres (formule de haversine).
///
/// Précision suffisante ici : l'erreur du modèle sphérique (~0,3 %) est
/// très en dessous de l'incertitude du GPS lui-même.
double haversineM(double lat1, double lon1, double lat2, double lon2) {
  final dLat = _rad(lat2 - lat1);
  final dLon = _rad(lon2 - lon1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(lat1)) *
          math.cos(_rad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * _earthRadiusM * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

double _rad(double deg) => deg * math.pi / 180.0;

/// Statistiques agrégées d'un trajet.
class TripStats {
  const TripStats({
    required this.distanceM,
    required this.duration,
    required this.avgSpeedMps,
    required this.maxSpeedMps,
  });

  final double distanceM;
  final Duration duration;
  final double avgSpeedMps;
  final double maxSpeedMps;

  static const empty = TripStats(
    distanceM: 0,
    duration: Duration.zero,
    avgSpeedMps: 0,
    maxSpeedMps: 0,
  );

  String get distanceLabel => formatDistance(distanceM);

  String get durationLabel => formatTripDuration(duration);

  String get avgSpeedLabel => formatSpeed(avgSpeedMps);

  String get maxSpeedLabel => formatSpeed(maxSpeedMps);
}

/// Rejette les points trop imprécis pour contribuer à la distance.
///
/// Sans ce filtre, un point à ±500 m fait bondir la distance de centaines de
/// mètres alors que l'utilisateur n'a pas bougé.
const double kMaxUsableAccuracyM = 50.0;

/// Ignore les micro-déplacements sous le bruit de mesure.
const double kMinSegmentM = 5.0;

/// Calcule les mêmes statistiques que [computeStats], mais point par point.
///
/// Un trajet de 3 h à 1 fix/s fait ~10 800 points. Recalculer tout le trajet
/// à chaque échantillon — et à chaque frame, puisque l'écran lit `stats` —
/// coûtait des dizaines de millions de haversine. Ici : un seul par point.
///
/// Invariant garanti par les tests : à tout instant, `stats` est égal à
/// `computeStats(points ajoutés jusqu'ici)`.
class TripStatsAccumulator {
  double _distanceM = 0;
  double _maxSpeedMps = 0;
  GeoSample? _first;
  GeoSample? _last;

  /// Dernier point retenu comme origine de segment.
  GeoSample? _anchor;

  void add(GeoSample s) {
    _first ??= s;
    _last = s;

    if (s.accuracyM > kMaxUsableAccuracyM) return;
    if (s.speedMps != null && s.speedMps! > _maxSpeedMps) {
      _maxSpeedMps = s.speedMps!;
    }

    final anchor = _anchor;
    if (anchor == null) {
      _anchor = s;
      return;
    }
    final d = haversineM(anchor.lat, anchor.lon, s.lat, s.lon);
    if (d >= kMinSegmentM) {
      _distanceM += d;
      _anchor = s;
    }
  }

  void reset() {
    _distanceM = 0;
    _maxSpeedMps = 0;
    _first = null;
    _last = null;
    _anchor = null;
  }

  TripStats get stats {
    final first = _first;
    final last = _last;
    if (first == null || last == null || identical(first, last)) {
      return TripStats.empty;
    }
    final duration = last.recordedAt.difference(first.recordedAt);
    final seconds = duration.inMilliseconds / 1000.0;
    return TripStats(
      distanceM: _distanceM,
      duration: duration,
      avgSpeedMps: seconds > 0 ? _distanceM / seconds : 0.0,
      maxSpeedMps: _maxSpeedMps,
    );
  }
}

TripStats computeStats(List<GeoSample> samples) {
  if (samples.length < 2) return TripStats.empty;

  var distance = 0.0;
  var maxSpeed = 0.0;
  GeoSample? previous;

  for (final s in samples) {
    // Le filtre de précision d'abord : geolocator renvoie des vitesses
    // aberrantes sur les fixes très imprécis, et elles s'affichaient en
    // « Max 180 km/h » alors que le point est exclu de la distance.
    if (s.accuracyM > kMaxUsableAccuracyM) continue;
    if (s.speedMps != null && s.speedMps! > maxSpeed) maxSpeed = s.speedMps!;

    if (previous != null) {
      final d = haversineM(previous.lat, previous.lon, s.lat, s.lon);
      if (d >= kMinSegmentM) {
        distance += d;
        previous = s;
      }
    } else {
      previous = s;
    }
  }

  final duration = samples.last.recordedAt.difference(samples.first.recordedAt);
  final seconds = duration.inMilliseconds / 1000.0;
  final avg = seconds > 0 ? distance / seconds : 0.0;

  return TripStats(
    distanceM: distance,
    duration: duration,
    avgSpeedMps: avg,
    maxSpeedMps: maxSpeed,
  );
}
