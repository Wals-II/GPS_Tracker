/// Alerte de zone de danger (radars) — pure, testable.
///
/// Réutilise la logique d'approche des repères : en France, on annonce
/// l'**entrée dans une zone de danger**, pas « radar dans 200 m ». Une alerte de
/// **vitesse excessive** s'y ajoute tant qu'on dépasse la limite dans la zone —
/// c'est elle, et non la position, qui aide vraiment.
library;

import 'geo_sample.dart';
import 'marker_proximity.dart' show bearingBetween, angleDifference;
import 'route.dart';
import 'speed_camera.dart';

/// Ce qu'une alerte demande de faire.
enum DangerAlertKind {
  /// On vient d'entrer dans la zone : à annoncer une fois.
  enterZone,

  /// On est dans la zone et l'on dépasse la limite : à répéter avec mesure.
  overSpeed,
}

/// Une alerte de zone à présenter.
class DangerAlert {
  const DangerAlert(this.camera, this.kind, this.spoken);

  final SpeedCamera camera;
  final DangerAlertKind kind;

  /// Phrase à prononcer. En France, sans distance ni direction.
  final String spoken;
}

/// Phrase d'entrée en zone, selon le profil.
///
/// On n'ÉNONCE JAMAIS la vitesse limite : elle est déjà à l'écran (panneau du
/// compteur). La répéter à voix haute est superflu.
String zoneEntryPhrase(SpeedCamera camera, LegalProfile profile) {
  return switch (profile) {
    LegalProfile.franceDangerZone => camera.type == CameraType.section
        ? 'Zone de contrôle de vitesse moyenne.'
        : 'Zone de danger.',
    LegalProfile.open => 'Police.',
  };
}

/// Surveille l'entrée dans les zones de danger et le dépassement.
///
/// Un état par radar : on n'annonce l'entrée qu'une fois, et le dépassement
/// est régulé par l'appelant (qui espace la voix). L'alerte se rearme une fois
/// qu'on s'est éloigné de la zone.
class DangerZoneWatcher {
  DangerZoneWatcher({
    this.profile = LegalProfile.franceDangerZone,
    this.headingToleranceDeg = 90,
    this.overSpeedToleranceRatio = 0.05,
  });

  final LegalProfile profile;
  final double headingToleranceDeg;

  /// Marge avant de crier au dépassement : ~5 %, l'erreur d'un compteur.
  final double overSpeedToleranceRatio;

  /// Vrai quand on est déjà entré dans la zone du radar.
  final Set<String> _entered = {};

  /// Retourne les alertes à présenter maintenant, du radar le plus proche au
  /// plus lointain. [speedMps] sert au dépassement ; [headingDeg] au filtre de
  /// cap (on ne s'alarme pas d'un radar derrière soi).
  List<DangerAlert> check(
    GeoSample position,
    List<SpeedCamera> cameras, {
    double? speedMps,
    double? headingDeg,
  }) {
    final found = <DangerAlert>[];
    final v = speedMps ?? position.speedMps ?? 0;

    for (final camera in cameras) {
      final zone = dangerZoneLengthM(camera);
      final d = distanceBetween(
        RoutePoint(position.lat, position.lon),
        RoutePoint(camera.lat, camera.lon),
      );

      // Sorti de la zone (avec un peu de marge) : on réarme pour un éventuel
      // aller-retour, et on ne dit plus rien.
      if (d > zone * 1.2) {
        _entered.remove(camera.id);
        continue;
      }
      if (d > zone) continue;

      // Filtre de cap : on n'écarte qu'un radar franchement DERRIÈRE (plus de
      // 90° du cap). Un radar en bordure de route, décalé de quelques mètres,
      // reste dans l'hémisphère avant et doit être annoncé — l'ancien cône de
      // 70° en ratait. À moins de 60 m on n'applique plus le filtre : on est
      // pratiquement dessus, le cap importe peu.
      final h = headingDeg ?? position.headingDeg;
      if (h != null && d > 60) {
        final toCamera =
            bearingBetween(position.lat, position.lon, camera.lat, camera.lon);
        if (angleDifference(h, toCamera).abs() > headingToleranceDeg) continue;
      }

      final over = camera.limitKmh != null &&
          v * 3.6 > camera.limitKmh! * (1 + overSpeedToleranceRatio);

      if (!_entered.contains(camera.id)) {
        _entered.add(camera.id);
        found.add(DangerAlert(
          camera,
          DangerAlertKind.enterZone,
          zoneEntryPhrase(camera, profile),
        ));
      } else if (over) {
        found.add(DangerAlert(
          camera,
          DangerAlertKind.overSpeed,
          'Attention, vitesse excessive.',
        ));
      }
    }

    found.sort((a, b) {
      final da = distanceBetween(RoutePoint(position.lat, position.lon),
          RoutePoint(a.camera.lat, a.camera.lon));
      final db = distanceBetween(RoutePoint(position.lat, position.lon),
          RoutePoint(b.camera.lat, b.camera.lon));
      return da.compareTo(db);
    });
    return found;
  }

  void reset() => _entered.clear();
}
