/// Séries temporelles d'un trajet : altitude, vitesse, découpage par
/// kilomètre. Pur, sans dépendance graphique.
library;

import 'geo_sample.dart';
import 'format.dart';
import 'trip_stats.dart';

/// Un point de série : distance cumulée en mètres, et la valeur mesurée.
class SeriesPoint {
  const SeriesPoint(this.distanceM, this.value);

  final double distanceM;
  final double value;
}

/// Profil d'altitude en fonction de la distance parcourue.
///
/// Les points imprécis sont écartés comme pour la distance : une altitude
/// GPS accompagnée d'une position à ±3 km ne vaut rien.
List<SeriesPoint> elevationProfile(List<GeoSample> samples) {
  final points = <SeriesPoint>[];
  var distance = 0.0;
  GeoSample? anchor;

  for (final s in samples) {
    if (s.accuracyM > kMaxUsableAccuracyM) continue;

    if (anchor == null) {
      anchor = s;
    } else {
      // Même ancrage que `computeStats` : sans le seuil de bruit, l'axe des
      // distances dépasserait la distance affichée du trajet — deux
      // chiffres contradictoires sur le même écran.
      final d = haversineM(anchor.lat, anchor.lon, s.lat, s.lon);
      if (d >= kMinSegmentM) {
        distance += d;
        anchor = s;
      }
    }

    final altitude = s.altitudeM;
    if (altitude != null) points.add(SeriesPoint(distance, altitude));
  }
  return points;
}

/// Dénivelé positif et négatif cumulés, en mètres.
///
/// Un seuil est indispensable : l'altitude GPS oscille de plusieurs mètres
/// même à l'arrêt, et sans filtre une pause de dix minutes produirait des
/// centaines de mètres de dénivelé imaginaire.
///
/// **Le seuil doit dépasser l'amplitude crête à crête du bruit**, pas sa
/// demi-amplitude. Un bruit de ±2 m fait 4 m d'écart entre deux mesures
/// successives : un seuil de 3 m le compterait intégralement. 8 m couvre
/// le bruit d'une altitude GPS sans baromètre, au prix d'une sous-estimation
/// des toutes petites côtes.
({double gain, double loss}) elevationChange(
  List<SeriesPoint> profile, {
  double thresholdM = 8,
}) {
  var gain = 0.0;
  var loss = 0.0;
  double? reference;

  for (final p in profile) {
    reference ??= p.value;
    final delta = p.value - reference;
    if (delta.abs() < thresholdM) continue;
    if (delta > 0) {
      gain += delta;
    } else {
      loss -= delta;
    }
    reference = p.value;
  }
  return (gain: gain, loss: loss);
}

/// Un kilomètre parcouru, et le temps qu'il a pris.
class TripSplit {
  const TripSplit({
    required this.index,
    required this.distanceM,
    required this.duration,
  });

  /// Numéro du kilomètre, à partir de 1.
  final int index;
  final double distanceM;
  final Duration duration;

  /// Allure en secondes par kilomètre — la mesure qu'utilisent coureurs et
  /// marcheurs, plus lisible qu'une vitesse pour eux.
  double get secondsPerKm =>
      distanceM <= 0 ? 0 : duration.inSeconds * 1000 / distanceM;

  String get paceLabel => formatPace(secondsPerKm);

  double get speedMps =>
      duration.inSeconds <= 0 ? 0 : distanceM / duration.inSeconds;
}

/// Découpe le trajet en tranches d'un kilomètre.
///
/// La dernière tranche est incomplète et le reste : la présenter comme un
/// kilomètre plein fausserait l'allure affichée.
List<TripSplit> splits(List<GeoSample> samples, {double everyM = 1000}) {
  if (samples.length < 2) return const [];

  final result = <TripSplit>[];
  var sliceDistance = 0.0;
  var sliceStart = samples.first.recordedAt;
  GeoSample? anchor;
  GeoSample? last;

  for (final s in samples) {
    if (s.accuracyM > kMaxUsableAccuracyM) continue;
    last = s;

    if (anchor == null) {
      anchor = s;
      sliceStart = s.recordedAt;
      continue;
    }

    // Même seuil de bruit que le calcul de distance : sinon le cumul des
    // tranches dépasse la distance du trajet affichée juste au-dessus.
    final d = haversineM(anchor.lat, anchor.lon, s.lat, s.lon);
    if (d < kMinSegmentM) continue;

    sliceDistance += d;
    anchor = s;

    if (sliceDistance >= everyM) {
      result.add(
        TripSplit(
          index: result.length + 1,
          distanceM: sliceDistance,
          duration: s.recordedAt.difference(sliceStart),
        ),
      );
      sliceDistance = 0;
      sliceStart = s.recordedAt;
    }
  }

  if (sliceDistance > 0 && last != null) {
    result.add(
      TripSplit(
        index: result.length + 1,
        distanceM: sliceDistance,
        duration: last.recordedAt.difference(sliceStart),
      ),
    );
  }
  return result;
}
