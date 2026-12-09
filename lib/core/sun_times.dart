/// Lever et coucher du soleil — pur, testable, sans réseau.
///
/// Le mode nuit se calait sur une plage fixe 20 h–7 h, fausse selon la saison :
/// en juin il fait jour à 21 h, en décembre nuit à 17 h. On calcule ici l'heure
/// réelle du crépuscule pour la position et la date, par l'algorithme standard
/// du lever/coucher (équation du temps + déclinaison solaire). Aucune position
/// n'est envoyée nulle part : tout est local.
library;

import 'dart:math' as math;

const _deg = math.pi / 180.0;

/// Lever et coucher du soleil, en UTC, pour la date de [nowUtc] à ([lat],
/// [lon]). Rend `(null, null)` en cas de jour ou nuit polaire, où la notion
/// n'a pas de sens.
({DateTime? sunrise, DateTime? sunset}) sunriseSunsetUtc(
  DateTime nowUtc,
  double lat,
  double lon,
) {
  // Jour julien du midi précédent (l'algorithme raisonne en jours depuis 2000).
  final jd = _julianDay(nowUtc);
  final n = (jd - 2451545.0 + 0.0008).roundToDouble();

  final jStar = n - lon / 360.0; // midi solaire moyen
  final m = (357.5291 + 0.98560028 * jStar) % 360.0; // anomalie moyenne
  final mRad = m * _deg;
  final c = 1.9148 * math.sin(mRad) +
      0.02 * math.sin(2 * mRad) +
      0.0003 * math.sin(3 * mRad); // équation du centre
  final lambda = (m + c + 180.0 + 102.9372) % 360.0; // longitude écliptique
  final lambdaRad = lambda * _deg;
  final jTransit = 2451545.0 +
      jStar +
      0.0053 * math.sin(mRad) -
      0.0069 * math.sin(2 * lambdaRad); // midi solaire vrai

  final delta = math.asin(math.sin(lambdaRad) * math.sin(23.44 * _deg));
  final latRad = lat * _deg;
  // −0,833° : réfraction atmosphérique + rayon du disque solaire.
  final cosOmega = (math.sin(-0.833 * _deg) - math.sin(latRad) * math.sin(delta)) /
      (math.cos(latRad) * math.cos(delta));
  if (cosOmega >= 1) return (sunrise: null, sunset: null); // nuit polaire
  if (cosOmega <= -1) return (sunrise: null, sunset: null); // jour polaire

  final omega = math.acos(cosOmega) / _deg; // en degrés
  final jRise = jTransit - omega / 360.0;
  final jSet = jTransit + omega / 360.0;
  return (sunrise: _fromJulian(jRise), sunset: _fromJulian(jSet));
}

/// Vrai s'il fait nuit à [nowUtc] à ([lat], [lon]) : avant le lever ou après
/// le coucher. En jour polaire, jamais nuit ; en nuit polaire, toujours nuit.
bool isNight(DateTime nowUtc, double lat, double lon) {
  final t = sunriseSunsetUtc(nowUtc, lat, lon);
  final rise = t.sunrise;
  final set = t.sunset;
  if (rise == null || set == null) {
    // Cas polaire : on retombe sur la latitude du soleil. cosOmega ≥ 1 était
    // « nuit polaire », ≤ −1 « jour polaire ». Recalcul du signe pour trancher.
    final jd = _julianDay(nowUtc);
    final n = (jd - 2451545.0 + 0.0008).roundToDouble();
    final m = ((357.5291 + 0.98560028 * (n - lon / 360.0)) % 360.0) * _deg;
    final lambda = ((m / _deg + (1.9148 * math.sin(m)) + 180.0 + 102.9372) %
            360.0) *
        _deg;
    final delta = math.asin(math.sin(lambda) * math.sin(23.44 * _deg));
    final cosOmega =
        (math.sin(-0.833 * _deg) - math.sin(lat * _deg) * math.sin(delta)) /
            (math.cos(lat * _deg) * math.cos(delta));
    return cosOmega >= 1; // ≥1 : le soleil ne se lève pas → nuit
  }
  return nowUtc.isBefore(rise) || nowUtc.isAfter(set);
}

double _julianDay(DateTime utc) =>
    utc.millisecondsSinceEpoch / 86400000.0 + 2440587.5;

DateTime _fromJulian(double jd) => DateTime.fromMillisecondsSinceEpoch(
      ((jd - 2440587.5) * 86400000.0).round(),
      isUtc: true,
    );
