import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dead_reckoning.dart';
import '../../core/economy.dart';
import '../../core/geo_filter.dart';
import '../../core/location_state.dart';
import '../../core/marker_proximity.dart' show bearingBetween;
import '../../core/route_progress.dart'
    show remainingRoute, remainingCongestion, routeBearing;
import '../../providers.dart';
import '../../core/place.dart';
import '../../core/route.dart';
import '../../core/fuel_station.dart';
import '../../core/sound_mode.dart';
import '../../core/speed_camera.dart';
import '../../data/marker_repository.dart';
import '../markers/marker_actions.dart';
import '../markers/marker_controller.dart';
import '../markers/marker_sheet.dart';
import '../nav/camera_sheet.dart';
import '../fuel/fuel_stations_controller.dart';
import '../fuel/station_sheet.dart';
import '../nav/danger_zone_controller.dart' show allSpeedCamerasProvider;
import '../../routing/mmo_source.dart' show externalUuidOf;
import '../nav/destination_search.dart';
import '../nav/nav_chrome.dart';
import '../nav/nav_controller.dart';
import '../nav/next_turn_card.dart';
import '../nav/reroute_banner.dart';
import '../nav/route_panel.dart';
import '../onboarding/rationale_screen.dart';
import '../skins/economy_controller.dart';
import 'map_unsupported.dart';
import 'maplibre_surface.dart';
import 'map_controller.dart';

class MapScreen extends ConsumerStatefulWidget {
  const MapScreen({super.key});

  @override
  ConsumerState<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends ConsumerState<MapScreen>
    with SingleTickerProviderStateMixin {
  /// Accès à la surface pour piloter la caméra. Un `GlobalKey` plutôt qu'un
  /// contrôleur injecté : la surface gère elle-même son cycle de vie et
  /// n'existe pas pendant les tests.
  final _surfaceKey = GlobalKey<MapLibreSurfaceState>();

  bool _follow = true;

  /// `_map.camera` lance tant que le contrôleur n'est pas rattaché à un
  /// FlutterMap — ce qui arrive tant qu'on affiche l'écran d'explication.
  bool _mapReady = false;

  /// Mode navigation : zoom serré, carte orientée dans le sens de marche,
  /// marqueur ancré bas. S'active dès qu'un trajet est enregistré ou qu'un
  /// itinéraire est actif.
  bool _navMode = false;

  // --- Interpolation de caméra -------------------------------------------
  //
  // Les fixes arrivent environ une fois par seconde. Sans interpolation le
  // marqueur se téléporte ; c'est l'ingrédient qui fait le plus pour la
  // sensation de fluidité, davantage que l'inclinaison 3D.

  /// Zoom de navigation.
  ///
  /// Palier plutôt que rampe continue depuis l'arrêt : sous 55 km/h on est en
  /// ville, entre des rues étroites et des intersections rapprochées, et il
  /// faut voir de près. Élargir progressivement dès le premier mètre
  /// parcouru, comme le faisait la rampe précédente, reculait la vue là où
  /// elle doit rester serrée.
  static const _navZoomClose = 18.5;

  /// À vive allure, on ne dézoome presque plus : dézoomer pour « voir loin »
  /// rendait les routes proches minuscules et imprécises, exactement là où il
  /// faut lire le bon embranchement au bon moment. On reste donc serré (18
  /// contre 18,5 en ville), l'inclinaison suffisant à dégager la vue devant.
  static const _navZoomFast = 18.0;

  /// 55 km/h : la limite au-delà de laquelle on quitte la conduite urbaine.
  static const _closeSpeedMps = 15.3;

  /// 108 km/h : au-delà, le champ de vision n'a plus besoin de s'élargir.
  static const _fastSpeedMps = 30.0;

  /// Inclinaison de la caméra, poussée au maximum utilisable.
  ///
  /// **60° est un plafond dur, pas un choix.** Mesuré dans le navigateur :
  /// `maxPitch` vaut 60 par défaut et une demande de 75° est ramenée à 60
  /// sans le dire. MapLibre Android et iOS plafonnent au même endroit, et le
  /// plugin n'expose pas `setMaxPitch`. Monter plus haut ne changerait rien
  /// ici et ferait diverger les plateformes ailleurs.
  static const _navTiltCity = 55.0;
  static const _navTiltFast = 60.0;

  /// Au-dessus de cette vitesse seulement, le cap GPS a un sens. À l'arrêt
  /// il oscille au hasard et ferait tourner la carte sur elle-même.
  static const _bearingMinSpeedMps = 1.5;

  /// Délai avant de reprendre le suivi après un geste de l'utilisateur.
  static const _autoRecenter = Duration(seconds: 8);

  double _toBearing = 0;
  Timer? _recenterTimer;

  /// Cache de la liste de radars transformée pour la carte. Avec ~77 000 radars
  /// (monde entier), la reconstruire et la re-sérialiser à chaque frame gèlerait
  /// l'app : on ne la refait que quand la source change réellement.
  List<SpeedCamera>? _lastCamsSource;
  List<({double lat, double lon, bool world})> _camsRecord = const [];

  /// Radars effectivement dessinés, après filtrage à 2 km (position + trajet).
  /// On garde la liste source correspondante pour que le tap retrouve le bon
  /// radar : l'index renvoyé par la carte porte sur CETTE liste filtrée, pas
  /// sur `allSpeedCamerasProvider`.
  List<SpeedCamera> _camsFiltered = const [];

  /// Dernière position et dernier trajet pour lesquels les radars ont été
  /// filtrés : on ne refait le filtrage que quand la source change, qu'on a
  /// bougé de plus de ~400 m, ou que le trajet change.
  RoutePoint? _lastCamsPos;
  List<RoutePoint>? _lastCamsRoute;

  /// Même cache pour les stations-service : on ne refait la liste tracée que
  /// quand la source change réellement.
  List<FuelStation>? _lastStationsSource;
  List<({double lat, double lon})> _stationsRecord = const [];

  // --- Boucle de fluidité ------------------------------------------------
  //
  // Les fixes arrivent à ~1 Hz. L'ancienne approche relançait une animation
  // de caméra de 900 ms à chaque fix : le fix suivant l'interrompait en
  // plein vol, ce qui cassait la vitesse une fois par seconde. On calcule
  // désormais une position continue et on la pousse par petits incréments
  // dont l'animation se termine AVANT la suivante.

  Ticker? _ticker;
  Duration _lastTick = Duration.zero;
  Duration _sincePush = Duration.zero;
  VehicleEstimate? _estimate;
  VehicleEstimate? _lastFix;
  DateTime? _lastFixAt;

  /// Dernière position réellement poussée à la carte. Sert à ne rien pousser
  /// à l'arrêt, quand elle ne changerait pas.
  VehicleEstimate? _lastPush;

  /// Itinéraire déjà pré-caché, pour ne pas relancer le téléchargement à
  /// chaque mise à jour d'avancement (le même itinéraire revient à chaque fix).
  NavRoute? _prefetchedRoute;

  /// Itinéraire déjà montré en plan d'ensemble, pour ne pas rejouer l'animation
  /// de cadrage à chaque reconstruction tant que c'est le même trajet.
  NavRoute? _previewedRoute;

  /// Intervalle minimal entre deux visées.
  ///
  /// 33 ms ≈ 30 Hz, moitié moins d'appels au canal de plateforme qu'à 60 Hz —
  /// autant de CPU et de batterie en moins. À zoom de navigation, 30 pas par
  /// seconde le long d'une position déjà continue restent sous 2 px par pas :
  /// invisible à l'œil, alors que le trafic canal chute de moitié. On ne
  /// descend pas plus bas : en dessous, le pas redevient perceptible.
  static const _pushInterval = Duration(milliseconds: 33);

  /// Empêche l'empilement de commandes si la plateforme traîne.
  bool _pushBusy = false;

  /// Confiance courante dans la position affichée.
  FixConfidence _confidence = FixConfidence.fresh;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _recenterTimer?.cancel();
    _ticker?.dispose();
    super.dispose();
  }

  /// Le ticker ne tourne qu'en navigation : hors guidage, extrapoler
  /// consommerait du calcul pour rien.
  void _setTicking(bool on) {
    final t = _ticker;
    if (t == null) return;
    if (on && !t.isActive) {
      _lastTick = Duration.zero;
      t.start();
    } else if (!on && t.isActive) {
      t.stop();
      _estimate = null;
      // Oublié pour qu'un nouveau départ pousse tout de suite, sans être pris
      // pour un « à l'arrêt, rien n'a changé ».
      _lastPush = null;
    }
  }

  void _onTick(Duration elapsed) {
    final dt = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;

    final fix = _lastFix;
    final fixAt = _lastFixAt;
    if (fix == null || fixAt == null || dt <= 0 || !_navMode) return;

    final since = DateTime.now().difference(fixAt).inMicroseconds / 1e6;

    // Ce que l'on sait vraiment de la position affichée. Passé un moment sans
    // mesure, l'extrapolation n'est plus qu'une supposition, et la montrer
    // comme certaine finit par mentir.
    final confidence = confidenceFor(since);
    if (confidence != _confidence) {
      _confidence = confidence;
      // Hors frame de rendu : setState pendant un tick lève.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }

    // Au-delà du délai de reprise, on ne rattrape plus : converger depuis une
    // position vieille de plusieurs minutes ferait glisser le marqueur à
    // travers la ville. Cas réel : onglet revenu au premier plan, téléphone
    // déverrouillé, appel terminé.
    _estimate = shouldResync(since)
        ? fix
        : stepEstimate(
            estimate: _estimate ?? fix,
            lastFix: fix,
            secondsSinceFix: since,
            dtSeconds: dt,
          );

    _sincePush += Duration(microseconds: (dt * 1e6).round());
    if (_sincePush < _pushInterval || _pushBusy) return;
    _sincePush = Duration.zero;

    final e = _estimate!;

    // À l'arrêt, la position poussée ne bouge plus : refaire 60 poussées par
    // seconde vers le canal de plateforme ne redessine que le même point. On
    // saute tant que rien ne change ; repris au premier mètre. Économie de CPU
    // et de batterie aux feux et dans les bouchons.
    final lp = _lastPush;
    if (lp != null &&
        e.speedMps < 0.4 &&
        (e.lat - lp.lat).abs() < 5e-6 &&
        (e.lon - lp.lon).abs() < 5e-6 &&
        (e.bearingDeg - lp.bearingDeg).abs() < 0.5) {
      return;
    }
    _lastPush = e;

    _pushBusy = true;
    final surface = _surfaceKey.currentState;
    // Le marqueur suit toujours la position, sur la même horloge que la
    // caméra : les brancher sur deux horloges — le point sur le fix brut, la
    // caméra sur l'estime — était toute la cause du saccadé du point.
    //
    // La caméra, elle, ne bouge qu'en suivi. Sans ce garde, déplacer la carte
    // en navigation était vain : le tick 60 Hz la ramenait aussitôt sur le
    // véhicule et on ne pouvait rien regarder devant soi. Le bouton de
    // recentrage (ou l'inactivité) rétablit `_follow`.
    //
    // `??` couvre le cas des tests : surface désactivée, `currentState` nul,
    // les appels deviennent des no-op.
    final work = <Future<void>>[
      surface?.showUserAt(e.lat, e.lon, e.bearingDeg) ?? Future<void>.value(),
    ];
    if (_follow) {
      debugCameraPushes++;
      work.add(_pushCamera(e.lat, e.lon, e.bearingDeg, e.speedMps,
          _pushInterval, instant: true));
    }
    Future.wait(work).whenComplete(() => _pushBusy = false);
  }

  /// Exposé pour les tests d'écran : l'activation de la caméra de
  /// navigation n'est visible nulle part ailleurs dans l'arbre de widgets.
  @visibleForTesting
  bool get debugNavMode => _navMode;

  /// Exposé pour les tests d'écran : le suivi de caméra ne se lit nulle part
  /// dans l'arbre de widgets, et c'est précisément là qu'un chemin a pu le
  /// couper sans jamais le rendre.
  @visibleForTesting
  bool get debugFollow => _follow;

  /// Nombre de recentrages caméra poussés par le tick de navigation.
  ///
  /// Sert à prouver que déplacer la carte coupe bien la caméra : sans surface
  /// en test, on ne peut pas lire la position de la caméra, mais on peut
  /// vérifier que le tick cesse de la pousser dès qu'on relâche le suivi.
  @visibleForTesting
  int debugCameraPushes = 0;

  /// Simule un geste de déplacement de la carte, comme un glissement du doigt.
  /// `onUserGesture` appelle exactement le même `_stopFollowing`.
  @visibleForTesting
  void debugPanAway() => _stopFollowing();

  /// Injecte un fix et démarre le tick, comme le fait `_aimCamera` en
  /// navigation. Nécessaire en test : sans surface, `_mapReady` reste faux, le
  /// suivi de position ne vise jamais, et le ticker n'aurait aucun fix.
  @visibleForTesting
  void debugArmTicker({double speed = 12}) {
    _lastFix = VehicleEstimate(
      lat: 48.8584,
      lon: 2.2945,
      bearingDeg: 0,
      speedMps: speed,
    );
    _lastFixAt = DateTime.now();
    _estimate ??= _lastFix;
    _setTicking(true);
  }

  /// Vise la caméra.
  ///
  /// **Un appel par fix, jamais par frame.** Chaque appel traverse le canal
  /// de plateforme ; le moteur natif interpole entre deux visées, bien mieux
  /// qu'un `AnimationController` côté Dart ne le ferait.
  /// [fromRoute] dit que le cap vient du tracé et non du GPS : il reste alors
  /// valable à l'arrêt, là où le cap GPS n'existe pas.
  void _aimCamera(
    double lat,
    double lon,
    double bearingDeg,
    double speedMps, {
    bool fromRoute = false,
  }) {
    if (fromRoute || speedMps >= _bearingMinSpeedMps) {
      // Chemin angulaire le plus court : sans ça, passer de 350° à 10° fait
      // faire un tour complet à la carte.
      _toBearing += ((bearingDeg - _toBearing + 540) % 360) - 180;
    }

    // En navigation, c'est le ticker qui vise : on se contente d'enregistrer
    // le fix, et l'estimation continue s'en occupe. Viser ici en plus
    // rendrait les deux animations concurrentes.
    if (_navMode) {
      _lastFix = VehicleEstimate(
        lat: lat,
        lon: lon,
        bearingDeg: (_toBearing % 360 + 360) % 360,
        speedMps: speedMps,
      );
      _lastFixAt = DateTime.now();
      _estimate ??= _lastFix;
      _setTicking(true);
      return;
    }

    // Hors navigation : suivi doux, cible seule et instantané. On NE réimpose
    // ni le zoom ni le cap — sinon on ne pourrait ni zoomer ni déplacer la
    // carte, chaque fix la ramenant sur la position (voir `followTarget`).
    unawaited(
      _surfaceKey.currentState?.followTarget(lat, lon) ?? Future<void>.value(),
    );
  }

  /// Vise la caméra. Un appel par poussée, jamais par frame.
  Future<void> _pushCamera(
    double lat,
    double lon,
    double bearingDeg,
    double speedMps,
    Duration duration, {
    bool instant = false,
  }) {

    // Part de zéro seulement au-delà de la vitesse urbaine : en dessous, la
    // vue reste au plus près.
    final ratio = ((speedMps - _closeSpeedMps) /
            (_fastSpeedMps - _closeSpeedMps))
        .clamp(0.0, 1.0);

    final zoom = _navMode
        ? _navZoomClose + (_navZoomFast - _navZoomClose) * ratio
        : 16.0;
    final tilt =
        _navMode ? _navTiltCity + (_navTiltFast - _navTiltCity) * ratio : 0.0;

    // On vise le véhicule lui-même. C'est le **remplissage** de caméra qui
    // le pose bas dans l'écran, appliqué par la surface (voir `navMode`
    // dans `maplibre_surface.dart`).
    //
    // Mesuré dans le navigateur : un remplissage haut de P % place le
    // véhicule à 50 + P/2 % de la hauteur, exactement, quels que soient le
    // zoom et l'inclinaison. Décaler la cible vers l'avant, comme je l'avais
    // d'abord fait, ignore la projection : à 55° d'inclinaison le sol proche
    // est fortement grossi, et le véhicule sortait par le bas de l'écran.
    return _surfaceKey.currentState?.aimCamera(
          lat: lat,
          lon: lon,
          bearingDeg: _navMode ? bearingDeg : 0,
          zoom: zoom,
          tiltDeg: tilt,
          duration: duration,
          instant: instant,
        ) ??
        Future<void>.value();
  }

  /// Cap donné par l'itinéraire actif, ou `null` s'il n'y en a pas.
  ///
  /// Préféré au cap GPS chaque fois qu'il existe : la route sait où elle va
  /// même quand le véhicule est immobile, et son tracé ne tremble pas.
  double? _routeBearing() {
    final nav = ref.read(navProvider);
    if (nav is! NavRouteReady) return null;
    return routeBearing(nav.route.points, nav.progress?.segmentIndex ?? 0);
  }

  /// Vise la caméra dès que possible.
  ///
  /// Repostée tant que la surface n'est pas prête : abandonner au premier
  /// essai laissait le mode actif sans caméra.
  void _armNavCamera([int attempt = 0]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_navMode) return;
      if (!_mapReady) {
        if (attempt < 20) _armNavCamera(attempt + 1);
        return;
      }
      final p = ref.read(trackingProvider).last;
      if (p == null) {
        // Pas encore de fix (téléphone lent à accrocher, ou premier point en
        // retard) : on réessaie plutôt que d'abandonner. Sans ça, appuyer sur
        // « Démarrer » avant l'arrivée du fix laissait la caméra sur le plan
        // d'ensemble, jamais en vue navigation.
        if (attempt < 40) _armNavCamera(attempt + 1);
        return;
      }
      // Au démarrage la vitesse est nulle, donc le cap GPS n'existe pas.
      // Sans le cap du tracé la carte resterait plein nord alors que la
      // route part ailleurs — l'instant précis où l'on a le plus besoin de
      // savoir de quel côté avancer.
      final onRoute = _routeBearing();
      _aimCamera(
        p.lat,
        p.lon,
        onRoute ?? _toBearing,
        p.speedMps ?? 0,
        fromRoute: onRoute != null,
      );
      // Engage AUSSI la vue nav directement, comme le fait le bouton recentrer
      // (qui, lui, bascule bien). Le ticker seul pouvait, au démarrage à
      // l'arrêt, laisser la caméra sur le plan d'ensemble : la vue nav ne se
      // mettait pas « la plupart du temps ». Ce push garanti la met tout de
      // suite (zoom serré, inclinée, orientée route).
      unawaited(
        _surfaceKey.currentState?.aimCamera(
              lat: p.lat,
              lon: p.lon,
              bearingDeg: (onRoute ?? _toBearing) % 360,
              zoom: _navZoomClose,
              tiltDeg: _navTiltCity,
              duration: const Duration(milliseconds: 450),
            ) ??
            Future<void>.value(),
      );
    });
  }

  /// Quitte proprement : cap, inclinaison, zoom ET ancrage.
  ///
  /// Remettre seulement le cap à zéro laissait la carte inclinée et décalée
  /// vers le bas — un état ni navigation ni consultation.
  void _exitNavCamera() {
    _setTicking(false);
    _lastFix = null;
    _lastFixAt = null;
    if (!_mapReady) return;
    _toBearing = 0;
    final surface = _surfaceKey.currentState;
    if (surface == null) return;

    // Le marqueur repasse sur le fix brut : hors navigation le ticker ne
    // tourne plus, donc plus rien ne pousserait la position vivante.
    surface.clearLiveUser();

    // On redresse TOUJOURS la caméra, même sans position connue (GPS coupé,
    // tunnel, démo à l'arrêt) : sinon l'inclinaison de navigation persistait et
    // la vue « ne se retirait pas ».
    unawaited(surface.flatten());

    final p = ref.read(trackingProvider).last;
    if (p != null) {
      unawaited(
        surface.aimCamera(
          lat: p.lat,
          lon: p.lon,
          bearingDeg: 0,
          zoom: 16,
          tiltDeg: 0,
          duration: const Duration(milliseconds: 500),
        ),
      );
    }
  }

  void _stopFollowing() {
    _recenterTimer?.cancel();
    // Reprise automatique du suivi : laisser la caméra perdue après un
    // simple geste est un défaut, pas une préférence.
    _recenterTimer = Timer(_autoRecenter, () {
      if (!mounted) return;
      setState(() => _follow = true);
      // Rendre `_follow` sans re-viser laissait la caméra où l'utilisateur
      // l'avait laissée : le suivi reprenait sans rien suivre.
      if (_navMode) _armNavCamera();
    });
    if (_follow) setState(() => _follow = false);
  }

  /// Terminer le trajet : clôt l'enregistrement ET efface l'itinéraire, d'un
  /// seul geste. « Terminer », « Quitter » et l'arrivée passent tous par ici —
  /// arrêter un trajet, c'est le finir, pas besoin de deux boutons.
  void _endJourney() {
    unawaited(ref.read(trackingProvider.notifier).stopTrip());
    ref.read(navProvider.notifier).clear();
  }

  void _recenter(double lat, double lon) {
    _recenterTimer?.cancel();
    setState(() => _follow = true);
    if (_navMode) {
      // En navigation, le ticker reprend la vue nav (inclinée, orientée route).
      _aimCamera(lat, lon, _toBearing, 0);
      return;
    }
    // Hors navigation, le bouton ne fait pas que recentrer : il rezoome à une
    // vue de conduite — le même niveau qu'en nav sous 55 km/h — mais en version
    // classique, à plat et plein nord. Sans cela, recentrer depuis un plan
    // large laissait le point minuscule au centre d'une carte dézoomée.
    unawaited(
      _surfaceKey.currentState?.aimCamera(
            lat: lat,
            lon: lon,
            bearingDeg: 0,
            zoom: _navZoomClose,
            tiltDeg: 0,
            duration: const Duration(milliseconds: 400),
          ) ??
          Future<void>.value(),
    );
  }

  Future<void> _pickDestination() async {
    final place = await Navigator.of(context).push<Place>(
      MaterialPageRoute(builder: (_) => const DestinationSearchScreen()),
    );
    if (place == null || !mounted) return;
    // `_stopFollowing`, et non un simple `_follow = false` : lui seul arme la
    // reprise automatique.
    //
    // Sans elle, chercher une destination en roulant gelait la caméra pour de
    // bon. Le véhicule continuait d'avancer sur la carte, la caméra restait au
    // point du choix, et — l'estime ne recevant plus de fix — les bandeaux
    // « Position estimée » puis « Signal perdu » finissaient par s'afficher
    // alors que le GPS fonctionnait parfaitement.
    //
    // L'appui long sur la carte, qui fixe aussi une destination, appelait déjà
    // `_stopFollowing` : les deux chemins se comportent enfin pareil.
    _stopFollowing();
    await ref.read(navProvider.notifier).goTo(place.point, label: place.name, via: const []);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackingProvider);
    final ctrl = ref.read(trackingProvider.notifier);

    // Démarre/arrête le flux communautaire selon l'interrupteur des réglages. La carte
    // est l'écran vivant qui garde ce provider actif ; sans ce watch, la
    // bascule n'aurait aucun effet (le provider resterait jamais lu).
    ref.watch(communityFeedRunnerProvider);

    final nav = ref.watch(navProvider);

    // Dès qu'un nouvel itinéraire est prêt, on pré-charge ses tuiles pour
    // rester dessiné hors-ligne (tunnel, zone blanche). Une seule fois par
    // itinéraire — pas à chaque mise à jour d'avancement.
    ref.listen(navProvider, (_, next) {
      if (next is NavRouteReady && !identical(next.route, _prefetchedRoute)) {
        _prefetchedRoute = next.route;
        unawaited(
          _surfaceKey.currentState?.prefetchRoute(next.route.points) ??
              Future<void>.value(),
        );
      }

      // Plan d'ensemble avant de démarrer, comme Apple/Waze : un itinéraire est
      // calculé mais le trajet n'a pas commencé → on cadre tout le trajet A→B,
      // quitte à dézoomer beaucoup, pour qu'on le voie en entier.
      final recording = ref.read(trackingProvider).isRecording;
      if (next is NavRouteReady &&
          !recording &&
          !identical(next.route, _previewedRoute)) {
        _previewedRoute = next.route;
        // On fige le suivi le temps du plan d'ensemble : sinon le prochain fix
        // recentrerait aussitôt sur le véhicule et écraserait le cadrage. Et on
        // annule la reprise automatique (armée par `_pickDestination`), qui
        // sinon relancerait le suivi au bout de quelques secondes.
        _recenterTimer?.cancel();
        _follow = false;
        // Cadrer TOUS les trajets proposés (actif + alternatives), pas
        // seulement l'actif : on veut les voir tous d'un coup.
        final tous = <RoutePoint>[
          ...next.route.points,
          for (final a in next.alternatives) ...a.points,
        ];
        unawaited(
          _surfaceKey.currentState?.fitBounds(tous) ?? Future<void>.value(),
        );
      } else if (next is! NavRouteReady) {
        // Retour à l'accueil : le prochain itinéraire devra se recadrer.
        _previewedRoute = null;
      }
    });
    final navProgress = switch (nav) {
      NavRouteReady(:final progress) => progress,
      _ => null,
    };
    final navRoute = switch (nav) {
      NavRouteReady(:final route) => route,
      _ => null,
    };
    final navAlternatives = switch (nav) {
      NavRouteReady(:final alternatives) => alternatives,
      _ => const <NavRoute>[],
    };
    // Les alternatives ne se dessinent QUE sur le plan d'ensemble, avant de
    // partir : en conduite elles encombreraient la vue.
    final showAlternatives = nav is NavRouteReady && !state.isRecording;

    // Radars : ~77 000 points (monde). On ne garde que ceux à moins de 2 km de
    // la position OU du trajet actif (aperçu comme navigation) — inutile et
    // ruineux de dessiner le monde entier. On ne refait ce filtrage que quand
    // la source change, qu'on a bougé de plus de ~400 m, ou que le trajet
    // change ; sinon chaque frame le referait et gèlerait l'app.
    final camsSource = ref.watch(allSpeedCamerasProvider);
    final camsRoute = navRoute?.points ?? const <RoutePoint>[];
    final camsPos = state.last == null
        ? null
        : RoutePoint(state.last!.lat, state.last!.lon);
    final camsMovedFar = _lastCamsPos == null
        ? camsPos != null
        : (camsPos == null || distanceBetween(_lastCamsPos!, camsPos) > 400);
    if (!identical(camsSource, _lastCamsSource) ||
        !identical(camsRoute, _lastCamsRoute) ||
        camsMovedFar) {
      _lastCamsSource = camsSource;
      _lastCamsRoute = camsRoute;
      _lastCamsPos = camsPos;
      _camsFiltered = nearPositionOrRoute(
        camsSource,
        lat: (c) => c.lat,
        lon: (c) => c.lon,
        position: camsPos,
        route: camsRoute,
        radiusM: 2000,
      );
      _camsRecord = [
        for (final c in _camsFiltered)
          (lat: c.lat, lon: c.lon, world: c.id.startsWith('osm:')),
      ];
    }

    // Stations-service : seulement quand la couche est activée. On mémoïse la
    // liste tracée comme les radars pour ne pas la refaire à chaque frame.
    final stationsOn = ref.watch(fuelStationsEnabledProvider);
    final stationsSource =
        stationsOn ? ref.watch(nearbyStationsProvider) : const <FuelStation>[];
    if (!identical(stationsSource, _lastStationsSource)) {
      _lastStationsSource = stationsSource;
      _stationsRecord = [
        for (final s in stationsSource) (lat: s.lat, lon: s.lon),
      ];
    }

    final destination = switch (nav) {
      NavComputing(:final destination) => destination,
      NavRouteReady(:final destination) => destination,
      NavFailed(:final destination) => destination,
      NavArrived(:final destination) => destination,
      NavIdle() => null,
    };

    // Le mode navigation s'arme dès qu'on enregistre un trajet ou qu'un
    // itinéraire est actif : c'est exactement le moment où l'on veut la
    // carte serrée et orientée.
    // Deux notions distinctes, confondues jusqu'ici :
    //  - la CAMÉRA de navigation suit le trajet en cours ;
    //  - le GUIDAGE pas-à-pas exige en plus un itinéraire.
    // Les fusionner laissait les cartes « tournez à gauche » à l'écran après
    // l'arrêt du trajet, tant qu'un itinéraire traînait.
    final guiding = state.isRecording && navRoute != null;

    // État d'accueil : ni trajet, ni itinéraire. On y montre une barre de
    // recherche en bas, façon Waze — un tap ouvre directement la saisie de
    // destination, sans passer par un bouton séparé.
    final showSearchBar = nav is NavIdle && !state.isRecording;
    final soundMode = ref.watch(soundModeProvider);
    final wantsNav = state.isRecording;
    if (wantsNav != _navMode) {
      _navMode = wantsNav;
      if (wantsNav) {
        // Démarrer un trajet est une intention explicite : elle reprend le
        // suivi, quoi qu'il se soit passé avant. Sans ce réarmement, avoir
        // simplement zoomé à la molette dans les 8 s précédentes laissait
        // `_follow` à false et le mode navigation ne s'activait jamais —
        // sans aucun moyen de le rattraper.
        _recenterTimer?.cancel();
        _follow = true;
        // On oublie la dernière poussée : le garde-fou anti-immobilité compare
        // à elle et, à l'arrêt au feu vert du départ, aurait pu sauter la toute
        // première visée — laissant la caméra sur le plan d'ensemble au lieu de
        // basculer en vue navigation.
        _lastPush = null;
        _previewedRoute = null;
        _armNavCamera();
      } else {
        _exitNavCamera();
      }
    }

    ref.listen(trackingProvider, (prev, next) {
      final p = next.last;
      final previous = prev?.last;
      if (!_mapReady || !_follow || p == null || p == previous) return;

      // Le tracé d'abord : il connaît la direction de la route à l'arrêt
      // comme en roulant, et ne tremble pas. Puis le cap GPS, puis le
      // déplacement entre deux fixes.
      //
      // Une boussole n'aurait pas sa place dans cette liste : elle donne
      // l'orientation du boîtier, pas celle du véhicule. Téléphone posé de
      // travers sur son support, la carte partirait à 90° de la route.
      final onRoute = _routeBearing();
      final bearing = onRoute ??
          p.headingDeg ??
          (previous == null
              ? _toBearing
              : bearingBetween(previous.lat, previous.lon, p.lat, p.lon));
      _aimCamera(
        p.lat,
        p.lon,
        bearing,
        p.speedMps ?? 0,
        fromRoute: onRoute != null,
      );
    });

    if (state.last == null && state.status == LocationStatus.ready) {
      // Permission accordée, premier point pas encore arrivé.
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Recherche du signal…'),
          ],
        ),
      );
    }

    if (state.last == null) {
      return RationaleView(
        status: state.status,
        onEnable: ctrl.enableLocation,
        onOpenSettings: () =>
            ref.read(permissionFlowProvider).openSystemSettings(),
      );
    }

    final here = state.last!;

    // Repères à dessiner. Deux origines dans la même base : les repères
    // personnels (posés par l'utilisateur) et ceux du flux communautaire
    // (note préfixée `mmo:`, catégorie déjà traduite par `kindForAlert` à la
    // synchro). Les personnels restent tels quels ; les communautaires sont
    // limités à 2 km autour de soi et du trajet, exactement comme les radars.
    // Les identifiants de base sont uniques des deux côtés : un tap se résout
    // par le même gestionnaire, sans collision ni espace de noms.
    final alertableMarkers = MarkerRepository.alertableMarkers(
      ref.watch(markersProvider).valueOrNull ?? const [],
      DateTime.now(),
    );
    final sceneMarkers = [
      for (final m in alertableMarkers)
        if (externalUuidOf(m.note) == null)
          (id: m.id, lat: m.lat, lon: m.lon, kind: m.kind),
      for (final m in nearPositionOrRoute(
        [
          for (final m in alertableMarkers)
            if (externalUuidOf(m.note) != null) m,
        ],
        lat: (m) => m.lat,
        lon: (m) => m.lon,
        position: camsPos,
        route: camsRoute,
        radiusM: 2000,
      ))
        (id: m.id, lat: m.lat, lon: m.lon, kind: m.kind),
    ];

    return Stack(
      children: [
        // Surface de carte vectorielle.
        //
        // Le joint `mapSurfaceEnabledProvider` existe pour les tests : un
        // MapLibreMap crée une vue de plateforme, qui n'existe pas dans
        // flutter_test. Les tests d'écran le remplacent par un vide et
        // continuent de vérifier tout ce qui l'entoure.
        // Sur desktop, le moteur ne rend rien : afficher pourquoi plutôt
        // qu'un rectangle vide qu'on prendrait pour une panne.
        if (ref.watch(mapSurfaceEnabledProvider) && mapEngineUnsupported)
          const Positioned.fill(child: MapUnsupportedNotice())
        else if (ref.watch(mapSurfaceEnabledProvider))
          MapLibreSurface(
            key: _surfaceKey,
            navMode: _navMode,
            // Fond sombre la nuit en trajet, assorti au thème de l'app.
            dark: ref.watch(navDarkProvider),
            scene: MapScene(
              user: state.last,
              // En navigation, le point suit l'estime et se retrouverait au
              // bord, voire hors, d'un cercle de précision resté centré sur
              // le fix brut. Waze ne montre pas ce disque en conduite : on
              // fait pareil, le cercle ne sert qu'en consultation.
              accuracyM: _navMode ? null : state.last?.accuracyM,
              track: state.track,
              // Seulement ce qui reste devant : la portion parcourue
              // brouille la lecture, surtout dans un échangeur.
              route: remainingRoute(
                navRoute?.points ?? const [],
                navProgress,
              ),
              // Portions encombrées à colorer sur le tracé (vide sans source
              // trafic). Réalignées sur le tracé restant pour rester en place
              // en navigation comme à l'aperçu (les index visent le tracé
              // complet, la carte ne dessine que ce qui reste).
              congestion: remainingCongestion(
                navRoute?.congestion ?? const [],
                navProgress,
              ),
              alternatives: showAlternatives
                  ? [for (final a in navAlternatives) a.points]
                  : const [],
              destination: destination,
              // Seuls les repères encore annonçables sont dessinés : un
              // repère périmé (police vue il y a plus d'une heure et demie)
              // resterait sinon visible sans jamais parler quand on passe
              // dessus. Un « toujours là » le rafraîchit et le fait revenir.
              markers: sceneMarkers,
              // Radars dessinés (France officielle orange + monde OSM violet),
              // liste mémoïsée plus haut.
              cameras: _camsRecord,
              // Stations-service (vert), vides tant que la couche est éteinte.
              stations: _stationsRecord,
              // Skins équipés (économie) : couleur et style du tracé, apparence
              // du véhicule.
              routeColor: equippedPayload(ref, SkinKind.routeColor),
              lineStyle: equippedPayload(ref, SkinKind.lineStyle),
              vehicleStyle: equippedPayload(ref, SkinKind.vehicleBody),
              vehicleWheel: equippedPayload(ref, SkinKind.vehicleWheel),
              vehicleWheelColor:
                  equippedPayload(ref, SkinKind.vehicleWheelColor),
              vehicleColorHex: equippedPayload(ref, SkinKind.vehicleColor),
              vehicleUnderglow:
                  equippedPayload(ref, SkinKind.vehicleUnderglow),
              vehicleTopper: equippedPayload(ref, SkinKind.vehicleTopper),
              vehicleFlag:
                  ref.watch(economyProvider).valueOrNull?.flagCountry ?? 'FR',
            ),
            onMarkerTap: (id) {
              final markers = ref.read(markersProvider).valueOrNull;
              final marker = markers?.where((m) => m.id == id).firstOrNull;
              if (marker != null) showMarkerActions(context, marker);
            },
            // Tap sur un radar → sa fiche (type, route, limite). L'index porte
            // sur la liste FILTRÉE réellement dessinée, pas sur la source
            // complète : sans quoi on ouvrirait la fiche d'un autre radar.
            onCameraTap: (i) {
              if (i >= 0 && i < _camsFiltered.length) {
                showCameraInfo(context, _camsFiltered[i]);
              }
            },
            // Tap sur une station → sa fiche des prix (sans la marque).
            onStationTap: (i) {
              final stations = ref.read(nearbyStationsProvider);
              if (i >= 0 && i < stations.length) {
                showStationInfo(context, stations[i]);
              }
            },
            // Tap sur une alternative grise → elle devient le trajet actif
            // (vert), sans requête réseau : l'alternative vient de la réponse
            // initiale. Le cadrage/plan d'ensemble se recalcule ensuite.
            onAltRouteTap: (i) {
              if (i >= 0 && i < navAlternatives.length) {
                ref
                    .read(navProvider.notifier)
                    .chooseAlternative(navAlternatives[i]);
              }
            },
            onUserGesture: _stopFollowing,
            onReady: () => _mapReady = true,
          ),
        if (_navMode) const IgnorePointer(child: NavVignette()),
        SafeArea(
          child: Column(
            children: [
              if (_navMode)
                NavHeader(
                  bearingDeg: (_toBearing % 360 + 360) % 360,
                  onExit: _endJourney,
                ),
              if (ref.watch(demoModeProvider)) const _DemoBanner(),
              _StatusBanner(status: state.status),
              if (_navMode && _confidence != FixConfidence.fresh)
                _FixConfidenceBanner(confidence: _confidence),
              const SizedBox(height: 8),
              // La manœuvre passe AU-DESSUS du panneau, elle ne le remplace
              // pas : le panneau porte les options d'itinéraire et le bouton
              // d'effacement, qui doivent rester atteignables en navigation.
              if (guiding) ...[
                const NextTurnCard(),
                const SizedBox(height: 8),
              ],
              const _MarkerAlertBanner(),
              // En navigation, le panneau de destination est retiré : il
              // répète ce que porte déjà la bande « restant », et sur un
              // écran de navigateur l'empilement finissait par masquer la
              // moitié de la carte. Ses deux actions — options et effacement
              // — deviennent des boutons flottants, donc restent à portée.
              if (guiding)
                const RemainingBanner()
              else
                const RoutePanel(),
            ],
          ),
        ),
        // Les statistiques du trajet n'ont pas leur place pendant le
        // guidage : distance parcourue et vitesse moyenne ne servent pas à
        // conduire, et elles occupaient une bande entière au-dessus des
        // commandes. Elles restent pour un enregistrement sans itinéraire.
        if (state.isRecording && !guiding)
          Positioned(
            left: 16,
            right: 16,
            bottom: 96,
            child: _LiveStats(state: state),
          ),
        // Hors navigation seulement. En navigation, cette colonne flottait
        // PAR-DESSUS le bandeau de cap et celui du mode démo : elle en
        // tronquait le texte. Les mêmes actions sont reprises en bas à
        // droite, où rien ne les gêne.
        // Le bouton loupe en haut ne sert que hors accueil (aperçu d'un
        // itinéraire non démarré) : à l'accueil, c'est la barre du bas qui
        // ouvre la recherche.
        if (!guiding && !showSearchBar)
          Positioned(
            right: 16,
            top: MediaQuery.paddingOf(context).top + 12,
            child: FloatingActionButton.small(
              heroTag: 'search',
              tooltip: 'Chercher une destination',
              onPressed: _pickDestination,
              child: const Icon(Icons.search),
            ),
          ),
        // Barre de recherche d'accueil, en bas, pleine largeur.
        if (showSearchBar)
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: _SearchBar(onTap: _pickDestination),
          ),
        // Suggestion de détour plus rapide (trafic). Petit bandeau centré,
        // au-dessus de la vitesse et du nom de voie, affiché seulement en
        // guidage. Le monter dans l'arbre garde aussi le contrôleur actif
        // (il surveille les positions et déclenche les recalculs throttlés).
        if (guiding)
          const Positioned(
            left: 16,
            right: 16,
            bottom: 92,
            child: Center(child: RerouteBanner()),
          ),
        // Nom de la voie actuelle, centré en bas, entre la vitesse et les
        // commandes. IgnorePointer : purement informatif, ne doit rien capter.
        if (_navMode)
          const Positioned(
            left: 0,
            right: 0,
            bottom: 34,
            child: IgnorePointer(
              child: Center(child: CurrentStreetBanner()),
            ),
          ),
        if (_navMode)
          Positioned(
            left: 16,
            bottom: 24,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SpeedTile(
                  speedMps: state.last?.speedMps ?? 0,
                  fixAt: state.last?.recordedAt,
                ),
                // À côté de la vitesse, pas ailleurs : les deux chiffres ne
                // valent que comparés l'un à l'autre.
                if (ref.watch(speedLimitEnabledProvider)) ...[
                  const SizedBox(width: 10),
                  // Disque transitoire : n'apparaît qu'une dizaine de secondes
                  // au changement de limite. Le reste du temps, l'anneau du
                  // compteur porte l'info (rempli à la limite, rouge au-delà).
                  TransientSpeedLimitSign(
                    speedMps: state.last?.speedMps ?? 0,
                  ),
                ],
              ],
            ),
          ),
        Positioned(
          right: 16,
          // Remontés au-dessus de la barre de recherche quand elle s'affiche,
          // pour ne pas la recouvrir.
          bottom: showSearchBar ? 92 : 24,
          child: Column(
            children: [
              // Tous les boutons ronds à la même taille (40 dp) que le
              // repère : des tailles mêlées faisaient désordre.
              if (guiding) ...[
                FloatingActionButton.small(
                  heroTag: 'mute',
                  // Trois crans en boucle : voix complète → bip d'approche des
                  // repères seul → muet.
                  tooltip: switch (soundMode) {
                    SoundMode.voice => 'Son : voix (toucher pour bip seul)',
                    SoundMode.chime => 'Son : bip repères (toucher pour muet)',
                    SoundMode.silent => 'Muet (toucher pour la voix)',
                  },
                  onPressed: () => ref.read(soundModeProvider.notifier).state =
                      soundMode.next,
                  child: Icon(switch (soundMode) {
                    SoundMode.voice => Icons.volume_up,
                    SoundMode.chime => Icons.notifications_active,
                    SoundMode.silent => Icons.volume_off,
                  }),
                ),
                const SizedBox(height: 12),
                FloatingActionButton.small(
                  heroTag: 'searchNav',
                  tooltip: 'Chercher une destination',
                  onPressed: _pickDestination,
                  child: const Icon(Icons.search),
                ),
                const SizedBox(height: 12),
              ],
              // Options d'itinéraire (péage, autoroute, ferry, profil) :
              // TOUJOURS accessibles — en trajet comme hors trajet. C'est une
              // préférence globale qu'on veut pouvoir régler avant même de
              // chercher une destination, pas seulement en cours de route.
              FloatingActionButton.small(
                heroTag: 'routeOptions',
                tooltip: 'Options d itinéraire',
                onPressed: () => showRouteOptionsSheet(context),
                child: const Icon(Icons.tune),
              ),
              const SizedBox(height: 12),
              if (!_follow || _navMode)
                FloatingActionButton.small(
                  heroTag: 'recenter',
                  onPressed: () => _recenter(here.lat, here.lon),
                  child: const Icon(Icons.my_location),
                ),
              const SizedBox(height: 12),
              FloatingActionButton.small(
                heroTag: 'marker',
                tooltip: 'Poser un repère ici',
                onPressed: () => showAddMarkerSheet(
                  context,
                  lat: here.lat,
                  lon: here.lon,
                ),
                child: const Icon(Icons.add_location_alt_outlined),
              ),
              // « Démarrer » n'a de sens qu'avec une destination ou un trajet
              // en cours : à l'accueil (barre de recherche), on ne l'affiche
              // pas — d'abord on choisit où aller.
              if (!showSearchBar) ...[
              const SizedBox(height: 12),
              FloatingActionButton.extended(
                heroTag: 'record',
                backgroundColor: state.isRecording ? Colors.red : null,
                // Un seul bouton : arrêter un trajet, c'est le terminer —
                // inutile d'avoir « Arrêter » ET « Effacer l'itinéraire ».
                // « Terminer » clôt l'enregistrement ET efface l'itinéraire ;
                // c'est aussi ce qu'on veut à l'arrivée.
                onPressed: state.isRecording ? _endJourney : ctrl.startTrip,
                icon: Icon(state.isRecording ? Icons.stop : Icons.play_arrow),
                label: Text(state.isRecording ? 'Arrêter' : 'Démarrer'),
              ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Une position factice ne doit jamais pouvoir passer pour une vraie.
/// Sans ce bandeau, l'utilisateur croit que son GPS le situe à Paris.
class _DemoBanner extends StatelessWidget {
  const _DemoBanner();

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.orange.shade800,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.videogame_asset, size: 18, color: Colors.white),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                "MODE DÉMO — position fictive, ce n'est pas ta position",
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Alerte d'approche d'un repère personnel.
///
/// S'efface seule : demander à un conducteur de fermer une fenêtre est un
/// défaut de sécurité, pas une fonctionnalité.
class _MarkerAlertBanner extends ConsumerWidget {
  const _MarkerAlertBanner();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alert = ref.watch(markerAlertProvider);
    if (alert == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final controller = ref.read(markerAlertProvider.notifier);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: scheme.errorContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Jauge d'approche : la distance chiffrée demande à être lue, la
          // barre se saisit du coin de l'œil.
          LinearProgressIndicator(
            value: (alert.zonePercent / 100).clamp(0.0, 1.0),
            minHeight: 3,
            backgroundColor: scheme.errorContainer,
            color: scheme.error,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Icon(iconForMarker(alert.kind), color: scheme.onErrorContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    alert.note == null
                        ? '${alert.kind.label} dans '
                            '${alert.distanceM.round()} m'
                        : '${alert.kind.label} dans '
                            '${alert.distanceM.round()} m — ${alert.note}',
                    style: TextStyle(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Deux réponses, pas une. Sans elles, un signalement faux ne peut
          // jamais être corrigé : il attend sa péremption pendant des heures
          // en décrédibilisant tous les autres.
          //
          // Ne rien répondre n'est PAS un démenti : ignorer une carte en
          // conduisant est le cas le plus fréquent.
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: controller.deny,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      foregroundColor: scheme.onErrorContainer,
                    ),
                    child: const Text('Plus là'),
                  ),
                ),
                Expanded(
                  child: FilledButton.tonal(
                    onPressed: controller.confirm,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('Toujours là'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.status});

  final LocationStatus status;

  @override
  Widget build(BuildContext context) {
    if (status == LocationStatus.ready) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            const Icon(Icons.warning_amber, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text('${status.title} — ${status.message}')),
          ],
        ),
      ),
    );
  }
}

class _LiveStats extends StatelessWidget {
  const _LiveStats({required this.state});

  final TrackingState state;

  @override
  Widget build(BuildContext context) {
    final s = state.stats;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        // Chaque colonne prend un tiers : « 12.34 km » et « 128.5 km/h »
        // ensemble débordaient sur un écran étroit.
        child: Row(
          children: [
            Expanded(child: _Stat(label: 'Distance', value: s.distanceLabel)),
            Expanded(child: _Stat(label: 'Durée', value: s.durationLabel)),
            Expanded(child: _Stat(label: 'Moyenne', value: s.avgSpeedLabel)),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}

/// Dit qu'on n'a plus de mesure de position, et depuis combien de temps.
///
/// Sans lui, un tunnel long donne exactement la même image qu'une route
/// normale : le marqueur avance, la carte défile, et rien ne laisse deviner
/// que tout cela est extrapolé. Le conducteur ne découvre l'erreur qu'en
/// sortant, souvent après avoir raté une bretelle.
class _FixConfidenceBanner extends StatelessWidget {
  const _FixConfidenceBanner({required this.confidence});

  final FixConfidence confidence;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final perdu = confidence == FixConfidence.lost;

    return Material(
      color: perdu ? scheme.errorContainer : scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(
              perdu ? Icons.gps_off : Icons.gps_not_fixed,
              size: 18,
              color: perdu ? scheme.onErrorContainer : scheme.onSecondaryContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                perdu
                    ? 'Signal perdu — la position affichée n’est plus fiable.'
                    : 'Position estimée — pas de signal depuis un moment.',
                style: TextStyle(
                  color: perdu
                      ? scheme.onErrorContainer
                      : scheme.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Barre de recherche d'accueil, en bas de l'écran.
///
/// Un seul tap ouvre la saisie de destination (clavier + suggestions de rues),
/// sans bouton intermédiaire — l'entrée directe attendue quand on n'est pas
/// en trajet.
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(28),
      color: scheme.surface,
      child: InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Row(
            children: [
              Icon(Icons.search, color: scheme.onSurfaceVariant),
              const SizedBox(width: 12),
              Text(
                'Où allez-vous ?',
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
