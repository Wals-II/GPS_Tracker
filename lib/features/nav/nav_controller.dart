import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/route.dart';
import '../../core/reroute_cue.dart';
import '../../core/retry_policy.dart';
import '../../core/route_progress.dart';
import '../map/map_controller.dart';
import '../../core/voice_cue.dart';
import '../../providers.dart';
import '../../routing/routing_service.dart';

/// État de la navigation.
///
/// Volontairement séparé de `TrackingController` : celui-ci répond à « où
/// suis-je et qu'est-ce que j'enregistre », celui-là à « où vais-je ». Les
/// fusionner produirait un état dont la moitié des champs sont toujours nuls.
sealed class NavState {
  const NavState();
}

class NavIdle extends NavState {
  const NavIdle();
}

class NavComputing extends NavState {
  const NavComputing(this.destination, {this.label});

  final RoutePoint destination;
  final String? label;
}

class NavRouteReady extends NavState {
  const NavRouteReady(
    this.route,
    this.destination, {
    this.label,
    this.progress,
    this.recomputing = false,
    this.alternatives = const [],
    this.failure,
  });

  final NavRoute route;

  /// Autres chemins proposés par le moteur, sans celui qui est suivi.
  ///
  /// Arrivés dans la même réponse : en choisir un ne coûte aucune requête,
  /// ce qui compte face à un serveur limité à une par seconde.
  final List<NavRoute> alternatives;
  final RoutePoint destination;
  final String? label;

  /// Avancement sur le tracé, recalculé à chaque position. `null` tant
  /// qu'aucun point n'est arrivé depuis le calcul.
  final RouteProgress? progress;

  /// Un recalcul est en cours après une sortie d'itinéraire : l'ancien
  /// tracé reste affiché plutôt que de vider l'écran.
  final bool recomputing;

  /// Dernier recalcul échoué, s'il y en a un.
  ///
  /// Le `catch` passait en `NavFailed` même quand un itinéraire existait
  /// déjà : une coupure réseau pendant une sortie de route effaçait donc le
  /// tracé au moment précis où le conducteur en avait le plus besoin. On
  /// garde le tracé et on signale l'échec ici.
  final RoutingFailure? failure;

  NavRouteReady withProgress(RouteProgress? p, {bool? recomputing}) =>
      NavRouteReady(
        route,
        destination,
        label: label,
        progress: p,
        recomputing: recomputing ?? this.recomputing,
        alternatives: alternatives,
        failure: failure,
      );
}

/// Destination atteinte. État terminal : l'itinéraire reste affiché le
/// temps que l'utilisateur le constate, puis il l'efface.
class NavArrived extends NavState {
  const NavArrived(this.destination, {this.label});

  final RoutePoint destination;
  final String? label;
}

class NavFailed extends NavState {
  const NavFailed(this.failure, this.destination);

  final RoutingFailure failure;
  final RoutePoint destination;
}

class NavController extends Notifier<NavState> {
  final _offRoute = OffRouteDetector();
  final _voice = VoiceGuide();
  final _arrival = ArrivalDetector();

  /// Segment atteint, pour borner la projection vers l'avant.
  ///
  /// Sans cette borne, un itinéraire qui repasse près de lui-même ferait
  /// sauter l'avancement en arrière.
  int _segmentHint = 0;

  /// Vrai dès que le contrôleur est détruit.
  ///
  /// L'attente d'un réessai dure deux secondes ; l'utilisateur peut quitter
  /// l'écran entre-temps. Sans ce drapeau, on reprendrait ensuite la lecture
  /// d'un conteneur déjà détruit.
  bool _disposed = false;

  /// Distance du tracé abandonné, le temps de la comparer au nouveau.
  double? _distanceBeforeReroute;

  @override
  NavState build() {
    ref.onDispose(() => _disposed = true);

    // Chaque position met à jour l'avancement et surveille la sortie de route.
    ref.listen(currentRoutePointProvider, (_, point) {
      if (point != null) _onPosition(point);
    });

    // Changer une option de calcul relance l'itinéraire en cours : sinon
    // l'utilisateur coche « éviter les péages » et rien ne bouge.
    ref.listen(routeOptionsProvider, (_, __) {
      // Le libellé est repris tel quel : sans lui, cocher « éviter les
      // péages » effaçait le nom de la destination à l'écran.
      final (destination, label) = switch (state) {
        NavRouteReady(:final destination, :final label) => (destination, label),
        NavComputing(:final destination, :final label) => (destination, label),
        NavFailed(:final destination) => (destination, null),
        // Arrivé : ne pas relancer un calcul vers un point déjà atteint.
        NavArrived() => (null, null),
        NavIdle() => (null, null),
      };
      if (destination != null) unawaited(goTo(destination, label: label));
    });
    return const NavIdle();
  }

  /// Calcule un itinéraire depuis la position courante.
  ///
  /// Sans position connue, on ne peut pas partir : l'appel est ignoré plutôt
  /// que de deviner un point de départ.
  /// [attempt] compte les réessais déjà tentés. Un seul rattrapage
  /// automatique : un serveur saturé plusieurs secondes de suite est en
  /// incident, et insister en silence laisserait le conducteur rouler à
  /// l'aveugle en croyant que l'app travaille.
  /// Étapes intermédiaires à respecter, dans l'ordre, avant la destination.
  List<RoutePoint> _vias = const [];

  /// Ajoute une étape et recalcule l'itinéraire vers la destination courante.
  ///
  /// Sans effet hors navigation : une étape n'a de sens que sur un trajet en
  /// cours.
  Future<void> addStop(RoutePoint stop, {String? label}) async {
    final current = state;
    final destination = switch (current) {
      NavRouteReady(:final destination) => destination,
      NavComputing(:final destination) => destination,
      _ => null,
    };
    if (destination == null) return;
    final currentLabel = switch (current) {
      NavRouteReady(:final label) => label,
      NavComputing(:final label) => label,
      _ => null,
    };
    await goTo(destination, label: currentLabel, via: [..._vias, stop]);
  }

  Future<void> goTo(
    RoutePoint destination, {
    String? label,
    int attempt = 0,
    List<RoutePoint>? via,
  }) async {
    // `via` fourni : on remplace les étapes (nouvelle destination, ou ajout
    // d'étape qui passe la liste complète). `via` nul : on garde les étapes en
    // cours — c'est le cas d'un recalcul de sortie de route ou d'un changement
    // d'options, qui ne doit pas les perdre.
    if (via != null) _vias = List.of(via);
    final here = ref.read(currentRoutePointProvider);
    if (here == null) {
      developer.log('itinéraire impossible : position inconnue', name: 'gps');
      return;
    }

    final previous = state;
    if (previous is! NavRouteReady) {
      state = NavComputing(destination, label: label);
      // Itinéraire vraiment neuf : on oublie aussi le délai de grâce, qui ne
      // se rapporte plus à rien.
      _offRoute.resetAll();
    } else {
      _offRoute.reset();
    }
    _voice.reset();
    _arrival.reset();
    _segmentHint = 0;
    final options = ref.read(routeOptionsProvider);

    try {
      // Nouvelle destination depuis l'accueil : on propose un choix
      // DÉTERMINISTE avant de partir — le plus rapide (péage autorisé) et un
      // sans péage — comme Waze. Les alternatives génériques de Valhalla, elles,
      // ne garantissent aucune variante sans péage. Un recalcul en cours de
      // route (previous déjà NavRouteReady) garde une requête unique : on ne
      // rouvre pas un choix de péage au conducteur qui roule.
      final found = previous is! NavRouteReady
          ? await _choicesForDeparture(here, destination, options)
          : await ref.read(routingServiceProvider).routes(
                from: here,
                to: destination,
                via: _vias,
                options: options.alternatives > 0
                    ? options
                    : options.copyWith(alternatives: 2),
              );
      final route = found.first;
      // L'écran a pu être quitté pendant le calcul : toute lecture de
      // provider lèverait alors « container already disposed ».
      if (_disposed) return;
      // L'utilisateur a pu annuler pendant le calcul : ne pas écraser.
      // Un recalcul de sortie de route part, lui, d'un NavRouteReady.
      if (state is NavIdle) return;
      developer.log(
        'itinéraire : ${route.distanceLabel}, ${route.durationLabel}'
        '${route.hasTolls ? ', avec péage' : ''}',
        name: 'gps',
      );
      // Le véhicule fictif suit l'itinéraire réel, pas une trace figée :
      // sans cela le mode démo ne déclenche ni voix, ni sortie de route,
      // ni arrivée. Sans effet hors démo, où ce service n'est pas branché.
      if (ref.read(demoModeProvider)) {
        ref.read(routeSimulatorProvider).follow(route);
      }
      state = NavRouteReady(
        route,
        destination,
        label: label,
        alternatives: found.skip(1).toList(),
      );

      // Dire ce que le détour coûte, mais seulement s'il coûte. Un conducteur
      // qui voit soudain vingt minutes de plus sans explication doute de
      // l'app ; et commenter chaque micro-correction ferait de la voix un
      // bavardage qu'on cesse d'écouter, annonces de virage comprises.
      final before = _distanceBeforeReroute;
      _distanceBeforeReroute = null;
      if (before != null && ref.read(voiceEnabledProvider)) {
        final cue = rerouteOutcomeCue(before, route.distanceM);
        if (cue != null) {
          unawaited(ref.read(voiceServiceProvider).speak(cue));
        }
      }
    } on RoutingFailure catch (e) {
      developer.log('itinéraire échoué : ${e.kind.name}', name: 'gps');
      if (_disposed) return;
      if (state is NavIdle) return;

      // Un refus pour saturation ou un dépassement de délai se rattrapent
      // seuls. Sans cela, le conducteur doit appuyer lui-même sur
      // « Réessayer » — en roulant, ce qu'une app de navigation ne devrait
      // jamais demander.
      final wait = retryDelayFor(e.kind, attempt);
      if (wait != null) {
        await Future<void>.delayed(wait);
        // L'utilisateur a pu annuler, ou quitter l'écran, pendant l'attente.
        if (_disposed) return;
        if (state is NavIdle) return;
        return goTo(destination, label: label, attempt: attempt + 1);
      }

      // Un itinéraire existe déjà : on le garde. `NavFailed` efface le tracé,
      // et le perdre sur une coupure réseau en pleine sortie de route laisse
      // le conducteur sans rien.
      final current = state;
      final keep = current is NavRouteReady ? current : previous;
      if (keep is NavRouteReady) {
        state = NavRouteReady(
          keep.route,
          keep.destination,
          label: keep.label,
          progress: keep.progress,
          alternatives: keep.alternatives,
          failure: e,
        );
        return;
      }
      state = NavFailed(e, destination);
    }
  }

  /// Itinéraires proposés au départ, avec un choix « avec/sans péage »
  /// déterministe façon Waze.
  ///
  /// On part de la réponse principale, qui porte déjà des alternatives
  /// génériques (une requête, aucun coût de plus). Mais celles-ci ne
  /// garantissent PAS de variante sans péage : si le meilleur trajet passe par
  /// un péage et qu'aucune alternative n'en est dépourvue, on lance UNE requête
  /// de plus, explicitement sans péage, et on l'ajoute — pour que le conducteur
  /// puisse toujours trancher avant de partir. Une panne de cette requête
  /// annexe est tolérée : on garde au moins un itinéraire.
  Future<List<NavRoute>> _choicesForDeparture(
    RoutePoint here,
    RoutePoint destination,
    RouteOptions options,
  ) async {
    final svc = ref.read(routingServiceProvider);
    final base = await svc.routes(
      from: here,
      to: destination,
      via: _vias,
      options: options.alternatives > 0
          ? options
          : options.copyWith(alternatives: 2),
    );
    final primary = base.first;
    final hasTollFree = base.any((r) => !r.hasTolls);
    if (primary.hasTolls && !hasTollFree) {
      try {
        final noToll = await svc.route(
          from: here,
          to: destination,
          via: _vias,
          options: options.copyWith(avoidTolls: true, alternatives: 0),
        );
        final duplicate =
            base.any((r) => _sameRoute(r, noToll));
        if (!duplicate) return [...base, noToll];
      } on RoutingFailure {
        // Aucun trajet sans péage possible : on garde ce qu'on a.
      }
    }
    return base;
  }

  /// Deux trajets « identiques » à peu de chose près : même distance (à 100 m)
  /// et même durée (à la minute). Éviter le péage a alors redonné le même
  /// chemin — inutile de le proposer deux fois.
  bool _sameRoute(NavRoute a, NavRoute b) =>
      (a.distanceM - b.distanceM).abs() < 100 &&
      (a.duration.inSeconds - b.duration.inSeconds).abs() < 60;

  void _onPosition(RoutePoint point) {
    final current = state;
    if (current is! NavRouteReady) return;

    final progress = projectOnRoute(
      current.route,
      point,
      fromSegment: _segmentHint,
    );
    if (progress == null) return;
    _segmentHint = progress.segmentIndex;
    state = current.withProgress(progress);

    // L'annonce est décidée par une machine pure et testée : ici on ne fait
    // que la prononcer.
    if (ref.read(voiceEnabledProvider)) {
      final cue = _voice.next(progress, current.route.maneuvers);
      if (cue != null) {
        _trace('voix : ${cue.text}');
        unawaited(ref.read(voiceServiceProvider).speak(cue.text));
      }
    }

    // Arrivée : testée avant le hors-route, sinon s'arrêter à destination
    // ressemblerait à un écart et déclencherait un recalcul inutile.
    final speed = ref.read(trackingProvider).last?.speedMps ?? 0;
    if (_arrival.update(progress, speed)) {
      _trace('destination atteinte');
      if (ref.read(voiceEnabledProvider)) {
        unawaited(
          ref.read(voiceServiceProvider).speak('Vous êtes arrivé.'),
        );
      }
      state = NavArrived(current.destination, label: current.label);
      return;
    }

    // La précision de la position élargit le seuil : un fix urbain flou ne
    // doit pas passer pour une sortie d'itinéraire.
    final accuracy = ref.read(trackingLastAccuracyProvider) ?? 0;
    if (_offRoute.update(progress, accuracy)) {
      _trace('hors itinéraire (${progress.deviationM.round()} m) : recalcul');
      state = current.withProgress(progress, recomputing: true);

      // Le dire tout de suite. Sans cela le conducteur qui vient de rater sa
      // sortie continue de lire une instruction devenue fausse, sans savoir
      // si l'app a compris — c'est l'instant où il doute de l'outil.
      if (ref.read(voiceEnabledProvider)) {
        unawaited(ref.read(voiceServiceProvider).speak(kRerouteStartedCue));
      }

      // Distance de l'ancien tracé, pour pouvoir dire ce que le détour coûte.
      _distanceBeforeReroute = current.route.distanceM;
      unawaited(goTo(current.destination, label: current.label));
      return;
    }

    // Retour sur le tracé : le drapeau de recalcul doit retomber ici.
    // Seul `goTo` le remettait à faux, en remplaçant tout l'état : si le
    // véhicule rejoignait la route avant la réponse — ou si celle-ci
    // n'arrivait jamais — l'indicateur « Recalcul… » restait affiché pour
    // toujours.
    if (current.recomputing && _offRoute.strikes == 0) {
      state = current.withProgress(progress, recomputing: false);
    }
  }

  /// Bascule sur un autre chemin déjà calculé.
  ///
  /// Aucune requête : l'alternative vient de la réponse initiale. L'ancien
  /// itinéraire prend sa place dans la liste, pour qu'on puisse revenir.
  void chooseAlternative(NavRoute chosen) {
    final current = state;
    if (current is! NavRouteReady) return;
    if (identical(chosen, current.route)) return;

    final others = [
      current.route,
      ...current.alternatives.where((r) => !identical(r, chosen)),
    ];

    // Repartir d'un avancement vierge : l'ancien se rapportait à un tracé
    // qui n'est plus suivi, et le garder ferait sauter la progression.
    _offRoute.resetAll();
    _voice.reset();
    _arrival.reset();
    _segmentHint = 0;

    state = NavRouteReady(
      chosen,
      current.destination,
      label: current.label,
      alternatives: others,
    );

    if (ref.read(demoModeProvider)) {
      ref.read(routeSimulatorProvider).follow(chosen);
    }
  }

  void _trace(String message) =>
      developer.log(message, name: 'gps');

  void clear() {
    _offRoute.resetAll();
    _voice.reset();
    _arrival.reset();
    _segmentHint = 0;
    _vias = const [];
    unawaited(ref.read(voiceServiceProvider).stop());
    state = const NavIdle();
  }
}

final navProvider = NotifierProvider<NavController, NavState>(
  NavController.new,
);
