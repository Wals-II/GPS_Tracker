/// Détection d'approche d'un repère — pure, testable sans carte ni GPS.
library;

import 'dart:math' as math;

import 'geo_sample.dart';
import 'marker_confidence.dart';
import 'marker_kind.dart';
import 'route.dart';

/// Un repère tel que la couche pure le voit : position, catégorie, rien de
/// plus. La persistance et l'affichage sont ailleurs.
class ProximityMarker {
  const ProximityMarker({
    required this.id,
    required this.lat,
    required this.lon,
    required this.kindId,
    this.createdAt,
  });

  final int id;
  final double lat;
  final double lon;
  final String kindId;

  /// Date de pose, qui sert à juger si le repère est encore d'actualité.
  ///
  /// Facultative : un repère sans date est traité comme frais, faute de
  /// pouvoir conclure autrement.
  final DateTime? createdAt;
}

/// Un repère dont on s'approche.
class MarkerApproach {
  const MarkerApproach(
    this.marker,
    this.distanceM, {
    this.zone = ZoneState.approaching,
    this.zonePercent = 0,
    this.speaks = false,
  });

  final ProximityMarker marker;
  final double distanceM;

  /// Où l'on en est par rapport à la zone du repère.
  final ZoneState zone;

  /// Avancée dans l'approche, de 0 au déclenchement à 100 à l'entrée dans le
  /// cœur. Sert à remplir une jauge plutôt qu'à décider quoi que ce soit.
  final double zonePercent;

  /// Vrai seulement au moment précis où il faut annoncer le repère à voix
  /// haute — sa première entrée dans le rayon.
  ///
  /// Les approches suivantes reviennent à chaque fix pour **rafraîchir la
  /// distance affichée** (« dans 99 m » puis « 50 m »…), mais sans reparler :
  /// répéter à chaque mètre ferait un bavardage, et compter à rebours en
  /// silence est exactement ce qu'on attend d'une carte d'alerte.
  final bool speaks;
}

/// Position relative à la zone d'un repère.
///
/// Un repère n'est pas un point mais une étendue : un accident bloque cent
/// mètres de voie, une sortie d'école cent cinquante. Traiter les deux comme
/// un point unique donne une alerte au mauvais moment — trop tôt pour l'un,
/// déjà dépassée pour l'autre.
enum ZoneState {
  /// Dans le rayon de déclenchement, pas encore dans le cœur du risque.
  approaching,

  /// Dans le cœur : on y est, il est trop tard pour prévenir.
  inside,

  /// On vient d'en sortir.
  left,
}

/// Surveille l'approche des repères.
///
/// Deux règles rendent l'alerte utile plutôt qu'agaçante : on n'alerte que
/// pour ce qui est **devant** (filtre de cap), et on n'alerte **qu'une fois**
/// par repère tant qu'on ne s'en est pas éloigné.
class ProximityWatcher {
  ProximityWatcher({
    this.alertSeconds = 20,
    this.minRadiusM = 150,
    this.maxRadiusM = 800,
    this.rearmM = 400,
    this.headingToleranceDeg = 70,
    this.maxAccuracyM = 100,
  });

  /// Temps d'anticipation. À 90 km/h, 20 s valent 500 m ; en ville, 150 m.
  final double alertSeconds;
  final double minRadiusM;
  final double maxRadiusM;

  /// Distance au-delà de laquelle un repère déjà annoncé redevient
  /// annonçable : sinon un aller-retour ne réalerterait jamais.
  final double rearmM;

  /// Au-delà de cet écart de cap, le repère est derrière ou sur une autre
  /// route : ne pas alerter.
  final double headingToleranceDeg;

  /// Au-delà de cette incertitude, la position ne permet plus de décider
  /// qu'on approche de quoi que ce soit.
  final double maxAccuracyM;

  /// État de zone par repère. Absent = hors de portée, réarmé.
  final Map<int, ZoneState> _zones = {};

  /// Retourne les repères à annoncer maintenant, du plus proche au plus
  /// lointain. Liste vide s'il n'y a rien de nouveau.
  /// [now] est injectable pour que la péremption se teste sans attendre.
  List<MarkerApproach> check(
    GeoSample position,
    List<ProximityMarker> markers, {
    DateTime? now,
  }) {
    // Une position à ±500 m ne sait pas de quel côté de la rue on est :
    // alerter sur cette base ne vaut rien et use la confiance.
    if (position.accuracyM > maxAccuracyM) return const [];

    final speed = position.speedMps ?? 0;
    // Rayon proportionnel à la vitesse, borné : à l'arrêt on n'alerte que
    // de très près, sur autoroute bien avant.
    final speedRadius =
        (speed * alertSeconds).clamp(minRadiusM, maxRadiusM).toDouble();

    final found = <MarkerApproach>[];

    for (final marker in markers) {
      // Chaque catégorie plafonne son propre rayon : une sortie d'école se
      // signale de près, un accident de bien plus loin. Une constante
      // unique serait fausse pour presque tout.
      final kind = MarkerKind.fromId(marker.kindId);
      final radius = speedRadius < kind.triggerDistanceM
          ? speedRadius
          : kind.triggerDistanceM;
      final d = distanceBetween(
        RoutePoint(position.lat, position.lon),
        RoutePoint(marker.lat, marker.lon),
      );

      // On ne réarme qu'une fois VRAIMENT sorti du rayon de déclenchement,
      // jamais à une distance fixe : `rearmM` seul (400 m) était plus petit
      // que le rayon d'un accident (jusqu'à 600 m), si bien qu'entre les deux
      // le repère se réarmait à chaque fix et réannonçait en boucle.
      final rearm = math.max(rearmM, kind.triggerDistanceM);
      if (d > rearm) {
        _zones.remove(marker.id);
      }

      final was = _zones[marker.id];

      // Sortie de zone : on était dans le cœur, on n'y est plus. Signalée
      // une fois, sans parole — c'est une fin d'alerte, pas une alerte.
      if (was == ZoneState.inside && d > kind.coreRadiusM) {
        _zones[marker.id] = ZoneState.left;
        found.add(MarkerApproach(marker, d,
            zone: ZoneState.left, zonePercent: 100));
        continue;
      }

      // Entrée dans le cœur depuis l'approche : on y est.
      if (d <= kind.coreRadiusM && was == ZoneState.approaching) {
        _zones[marker.id] = ZoneState.inside;
        found.add(MarkerApproach(marker, d,
            zone: ZoneState.inside, zonePercent: 100));
        continue;
      }

      // Toujours dans le cœur : on rafraîchit la distance en silence, sans
      // rien changer d'autre, pour que la carte d'alerte reste affichée
      // jusqu'à ce qu'on ait vraiment dépassé le repère. Sans cette étape,
      // plus aucune approche n'était renvoyée une fois dans le cœur : la carte
      // s'effaçait sur son minuteur alors qu'on n'était même pas encore passé,
      // trop tôt pour répondre à « toujours là ? ».
      if (was == ZoneState.inside && d <= kind.coreRadiusM) {
        found.add(MarkerApproach(marker, d,
            zone: ZoneState.inside, zonePercent: 100));
        continue;
      }

      // Toujours en approche : on ne reparle pas, mais on renvoie la distance
      // courante pour que la carte d'alerte la décompte au lieu de la figer.
      if (was == ZoneState.approaching && d <= radius) {
        final span = radius - kind.coreRadiusM;
        final percent = span <= 0
            ? 100.0
            : (100 * (radius - d) / span).clamp(0.0, 100.0);
        found.add(MarkerApproach(marker, d,
            zone: ZoneState.approaching, zonePercent: percent));
        continue;
      }

      if (d > radius || was != null) continue;

      // Un signalement périmé se tait. Une patrouille vue il y a trois heures
      // n'est plus là ; alerter quand même use la crédibilité de toutes les
      // autres alertes, y compris les vraies.
      final posed = marker.createdAt;
      if (posed != null && !worthAlerting(kind, posed, now ?? DateTime.now())) {
        continue;
      }

      // Filtre de cap : inutile d'annoncer ce qu'on vient de dépasser.
      final heading = position.headingDeg;
      if (heading != null && d > 30) {
        final toMarker = bearingBetween(
          position.lat,
          position.lon,
          marker.lat,
          marker.lon,
        );
        if (angleDifference(heading, toMarker).abs() > headingToleranceDeg) {
          continue;
        }
      }

      // Première entrée dans le rayon : c'est la seule étape qui parle.
      //
      // Si l'on arrive directement dans le cœur — repère posé juste devant,
      // ou fix qui saute — on annonce quand même : mieux vaut une alerte
      // tardive que pas d'alerte.
      final entering = d <= kind.coreRadiusM;
      _zones[marker.id] =
          entering ? ZoneState.inside : ZoneState.approaching;

      final span = radius - kind.coreRadiusM;
      final percent = span <= 0
          ? 100.0
          : (100 * (radius - d) / span).clamp(0.0, 100.0);

      found.add(MarkerApproach(marker, d,
          zone: entering ? ZoneState.inside : ZoneState.approaching,
          zonePercent: entering ? 100 : percent,
          speaks: true));
    }

    found.sort((a, b) => a.distanceM.compareTo(b.distanceM));
    return found;
  }

  void reset() => _zones.clear();

  /// Fait taire un repère auquel l'utilisateur vient de répondre : on marque sa
  /// zone comme « quittée » pour ne plus rien émettre à son sujet tant qu'on ne
  /// s'en est pas éloigné. Sans cela, confirmer « toujours là » relançait le
  /// rafraîchissement de distance en boucle, et la carte réapparaissait sans
  /// fin. L'éloignement (au-delà du rayon de réarmement) rouvrira la question.
  void silence(int markerId) {
    if (_zones.containsKey(markerId)) _zones[markerId] = ZoneState.left;
  }
}

/// Cap entre deux points, en degrés depuis le nord.
double bearingBetween(double lat1, double lon1, double lat2, double lon2) {
  final la1 = lat1 * math.pi / 180;
  final la2 = lat2 * math.pi / 180;
  final dLon = (lon2 - lon1) * math.pi / 180;
  final y = math.sin(dLon) * math.cos(la2);
  final x = math.cos(la1) * math.sin(la2) -
      math.sin(la1) * math.cos(la2) * math.cos(dLon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

/// Écart angulaire signé, ramené dans [-180, 180].
///
/// La soustraction brute donnerait 340° là où l'écart réel est de 20°.
double angleDifference(double from, double to) {
  final d = (to - from + 540) % 360 - 180;
  return d;
}
