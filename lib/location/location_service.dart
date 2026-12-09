import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../core/geo_sample.dart';
import '../core/route.dart';
import '../core/route_simulator.dart';

/// Source de positions. Deux implémentations : le GPS réel, et un faux
/// qui rejoue une trace — utilisé par les tests et par le mode démo.
abstract class LocationService {
  /// Flux de positions. Se ferme quand l'abonnement est annulé.
  ///
  /// [background] demande un suivi qui survit à l'écran éteint et à l'app en
  /// arrière-plan (service de premier plan Android, mode background iOS). On
  /// ne l'active qu'en trajet enregistré : hors trajet, la notification
  /// persistante qu'il impose n'aurait pas lieu d'être.
  Stream<GeoSample> watch({bool background = false});

  /// Position unique, pour centrer la carte au démarrage.
  Future<GeoSample> current();
}

/// Le GPS de l'appareil, via l'API de fusion de l'OS.
///
/// On ne choisit pas la source (satellite / Wi-Fi / cellulaire) : on demande
/// une précision, l'OS combine ce qu'il a. `distanceFilter` fait le travail
/// d'économie de batterie — à l'arrêt, aucun événement n'est émis.
class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService({this.distanceFilterM = 10});

  final int distanceFilterM;

  /// Réglages de localisation, avec ou sans service de premier plan.
  ///
  /// En [background], le trajet doit continuer écran éteint / app en fond :
  /// Android exige alors un service de premier plan avec notification, iOS le
  /// mode background. Le web n'a rien de tel (foreground uniquement) : on
  /// retombe sur les réglages simples.
  LocationSettings _settings(bool background) {
    const accuracy = LocationAccuracy.best;
    if (!background || kIsWeb) {
      return LocationSettings(accuracy: accuracy, distanceFilter: distanceFilterM);
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return AndroidSettings(
          accuracy: accuracy,
          distanceFilter: distanceFilterM,
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Trajet en cours',
            notificationText: 'GPS Tracker enregistre le trajet.',
            enableWakeLock: true,
            setOngoing: true,
          ),
        );
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return AppleSettings(
          accuracy: accuracy,
          distanceFilter: distanceFilterM,
          allowBackgroundLocationUpdates: true,
          showBackgroundLocationIndicator: true,
          pauseLocationUpdatesAutomatically: false,
        );
      default:
        return LocationSettings(accuracy: accuracy, distanceFilter: distanceFilterM);
    }
  }

  @override
  Stream<GeoSample> watch({bool background = false}) async* {
    // Signal immédiat : on émet d'abord la DERNIÈRE position connue (en cache,
    // sans attendre un fix GPS). La carte s'affiche tout de suite, même
    // approximative, puis le flux l'affine en continu. Sans ça, le premier
    // point attendait un fix « précision max » (démarrage à froid du GPS),
    // d'où la longue « recherche du signal ». Null sur le web ou au tout
    // premier lancement : on passe directement au flux.
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) yield _toSample(last);
    } catch (_) {
      // Pas de dernière position : on attend simplement le flux.
    }
    yield* Geolocator.getPositionStream(locationSettings: _settings(background))
        .map(_toSample);
  }

  @override
  Future<GeoSample> current() async {
    final p = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.best,
    );
    return _toSample(p);
  }

  static GeoSample _toSample(Position p) => GeoSample(
        lat: p.latitude,
        lon: p.longitude,
        accuracyM: p.accuracy,
        recordedAt: p.timestamp,
        altitudeM: p.altitude,
        speedMps: p.speed,
        // geolocator renvoie 0 quand le cap est inconnu, pas null : à
        // l'arrêt, le prendre pour argent comptant ferait pointer la flèche
        // plein nord en permanence.
        headingDeg: p.heading > 0 && p.speed > 0.5 ? p.heading : null,
        headingAccuracyDeg:
            p.headingAccuracy > 0 ? p.headingAccuracy : null,
      );
}

/// Rejoue une trace en boucle, à vitesse accélérée.
///
/// Permet de dérouler un trajet complet assis à son bureau, dans Chrome,
/// sans émulateur ni déplacement. Même code pour les tests unitaires.
class FakeLocationService implements LocationService {
  FakeLocationService({
    List<GeoSample>? route,
    this.tick = const Duration(seconds: 1),
  }) : route = route ?? demoRoute();

  final List<GeoSample> route;
  final Duration tick;

  @override
  Stream<GeoSample> watch({bool background = false}) async* {
    var i = 0;
    while (true) {
      await Future<void>.delayed(tick);
      final base = route[i % route.length];
      // Ré-horodaté à maintenant : sinon les durées de trajet sont absurdes.
      final next = route[(i + 1) % route.length];
      yield GeoSample(
        lat: base.lat,
        lon: base.lon,
        accuracyM: base.accuracyM,
        recordedAt: DateTime.now(),
        altitudeM: base.altitudeM,
        speedMps: base.speedMps,
        // Cap dérivé du point suivant : la démo doit exercer la flèche
        // directionnelle, pas seulement la position.
        headingDeg: _bearing(base, next),
        headingAccuracyDeg: 10,
      );
      i++;
    }
  }

  @override
  Future<GeoSample> current() async => route.first;

  /// Une boucle d'environ 1,2 km le long de la Seine, à ~4 m/s.
  static List<GeoSample> demoRoute() {
    const startLat = 48.8584;
    const startLon = 2.2945;
    final now = DateTime.now();
    return List.generate(60, (i) {
      final t = i / 60 * 2 * math.pi;
      return GeoSample(
        lat: startLat + 0.0045 * math.sin(t),
        lon: startLon + 0.0060 * math.cos(t),
        accuracyM: 8,
        recordedAt: now.add(Duration(seconds: i)),
        altitudeM: 35,
        speedMps: 4.2,
      );
    });
  }
}


/// Cap entre deux points, en degrés depuis le nord.
double _bearing(GeoSample a, GeoSample b) {
  final la1 = a.lat * math.pi / 180, la2 = b.lat * math.pi / 180;
  final dLon = (b.lon - a.lon) * math.pi / 180;
  final y = math.sin(dLon) * math.cos(la2);
  final x = math.cos(la1) * math.sin(la2) -
      math.sin(la1) * math.cos(la2) * math.cos(dLon);
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

/// Mode démo : déroule pour de vrai l'itinéraire calculé.
///
/// Remplace [FakeLocationService] dès qu'un itinéraire existe. La différence
/// est tout sauf cosmétique : une trace fixe ne suit pas la route, donc le
/// guidage vocal, la sortie d'itinéraire et l'arrivée ne se déclenchaient
/// jamais. Ici la voiture roule sur le tracé, à l'allure que le moteur de
/// routage a prévue, en freinant avant les virages — le reste de l'app ne
/// voit aucune différence avec un vrai trajet.
///
/// Le flux ne commence à avancer qu'après [start], appelé au démarrage du
/// trajet : avant cela on émet le point de départ à l'arrêt, pour que la
/// carte ait une position à afficher.
class RouteSimulatorLocationService implements LocationService {
  RouteSimulatorLocationService({
    this.tick = const Duration(milliseconds: 250),
    this.speedFactor = 1,
    this.currentLimitKmh,
  });

  /// Limite du tronçon courant, en km/h, lue à chaque pas.
  ///
  /// Injectée plutôt que lue directement pour ne pas créer de cycle : la
  /// limitation se déduit des positions, que ce service produit. En démo,
  /// elle sert à caler l'allure sur la limite (et à la dépasser par vagues)
  /// afin d'éprouver le passage au rouge du compteur. Nulle en usage réel.
  final double? Function()? currentLimitKmh;

  /// Pas de simulation. 4 Hz plutôt que 1 Hz : la décélération est bornée,
  /// et un pas d'une seconde à 25 m/s saute 25 m, ce qui fait rater les
  /// paliers d'annonce vocale les plus courts.
  final Duration tick;

  /// Multiplie la distance parcourue par pas de temps.
  ///
  /// **Vaut 1, et c'est un choix de justesse.** À 3, le sol défilait trois
  /// fois plus vite que la vitesse affichée : le compteur indiquait 50 km/h
  /// pendant qu'on couvrait 150 km/h de route, l'heure d'arrivée annoncée
  /// par le moteur devenait fausse d'un facteur trois, et la durée restante
  /// ne correspondait plus à rien. Une démo qui ment sur ces trois grandeurs
  /// ne permet plus de vérifier que l'app fonctionne — ce pour quoi elle
  /// existe.
  ///
  /// Le prix est le temps réel : un trajet de 34 minutes en dure 34. Pour
  /// une vérification rapide, choisir une destination proche.
  final double speedFactor;

  RouteSimulator? _sim;
  bool _running = false;

  /// Position de repli tant qu'aucun itinéraire n'est calculé : la carte a
  /// besoin d'un point à centrer, sinon elle reste sur l'écran d'attente.
  static const _idleLat = 48.8584;
  static const _idleLon = 2.2945;

  /// Prend l'itinéraire à suivre. Appelé dès qu'un calcul aboutit.
  void follow(NavRoute route) {
    _sim = RouteSimulator(
      points: route.points,
      maneuvers: route.maneuvers,
      speedFactor: speedFactor,
    );
  }

  /// Démarre le déroulé, au même instant que l'enregistrement du trajet.
  void start() {
    _sim?.reset();
    _running = true;
  }

  void stop() => _running = false;

  @override
  Stream<GeoSample> watch({bool background = false}) async* {
    while (true) {
      await Future<void>.delayed(tick);
      final sim = _sim;

      if (!_running || sim == null) {
        yield _at(sim);
        continue;
      }

      final limitKmh = currentLimitKmh?.call();
      final fix = sim.advance(
        tick.inMilliseconds / 1000,
        speedLimitMps: (limitKmh != null && limitKmh > 0) ? limitKmh / 3.6 : null,
      );
      if (fix == null) {
        yield _at(null);
        continue;
      }

      yield GeoSample(
        lat: fix.lat,
        lon: fix.lon,
        // Précision d'un GPS voiture par beau temps : assez bonne pour que
        // les alertes de repère ne soient pas filtrées par l'incertitude.
        accuracyM: 6,
        recordedAt: DateTime.now(),
        speedMps: fix.speedMps,
        headingDeg: fix.headingDeg,
        headingAccuracyDeg: 5,
      );

      if (sim.finished) _running = false;
    }
  }

  GeoSample _at(RouteSimulator? sim) {
    final start = sim != null && sim.points.isNotEmpty ? sim.points.first : null;
    return GeoSample(
      lat: start?.lat ?? _idleLat,
      lon: start?.lon ?? _idleLon,
      accuracyM: 6,
      recordedAt: DateTime.now(),
      speedMps: 0,
    );
  }

  @override
  Future<GeoSample> current() async => _at(_sim);
}
