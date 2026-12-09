import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/route.dart';
import '../../providers.dart';
import '../../routing/routing_service.dart';
import '../map/map_controller.dart';
import 'nav_controller.dart';

/// Un itinéraire plus rapide proposé en cours de route, avec le temps qu'il
/// ferait gagner par rapport au trajet suivi.
class RerouteSuggestion {
  const RerouteSuggestion({required this.route, required this.secondsSaved});

  final NavRoute route;

  /// Gain estimé, en secondes, face à la durée restante du trajet actuel.
  final int secondsSaved;
}

/// Propose un meilleur itinéraire quand le trafic en dégage un — façon Waze,
/// avec un bandeau OUI/NON.
///
/// **Le tout est d'économiser le quota TomTom (~2500/jour partagés).** Une
/// requête de recalcul n'est lancée que si TOUTES ces conditions tiennent :
///  - on navigue réellement (enregistrement en cours ET [NavRouteReady]) ;
///  - au moins [_minInterval] s'est écoulé depuis la dernière vérification ;
///  - on a parcouru au moins [_minTravelM] depuis cette dernière vérification ;
///  - le trajet suivi a encore de l'encombrement DEVANT la position courante
///    (sinon, aucun détour utile à chercher — on n'appelle pas) ;
///  - aucune proposition n'a été refusée dans les dernières [_dismissCooldown].
///
/// Soit au plus ~1 appel toutes les 5 min ET tous les 10 km, et seulement
/// quand un bouchon est encore devant.
class RerouteController extends Notifier<RerouteSuggestion?> {
  /// Intervalle minimal entre deux vérifications.
  static const _minInterval = Duration(minutes: 5);

  /// Distance minimale à parcourir entre deux vérifications (~10 km).
  static const _minTravelM = 10000.0;

  /// En deçà, un détour ne vaut pas qu'on déroute le conducteur.
  static const _minSavingSeconds = 180;

  /// Après un refus, on ne re-propose rien pendant ce délai.
  static const _dismissCooldown = Duration(minutes: 5);

  RoutePoint? _lastPos;
  double _accumM = 0;
  DateTime? _lastCheckAt;
  DateTime? _dismissedUntil;
  bool _checking = false;
  bool _disposed = false;

  @override
  RerouteSuggestion? build() {
    ref.onDispose(() => _disposed = true);

    // Fin de navigation : on efface la proposition et on repart de zéro, délai
    // de refus compris — l'historique ne se rapporte plus à rien.
    ref.listen(navProvider, (_, next) {
      if (next is! NavRouteReady) {
        _resetAll();
        state = null;
      }
    });

    // Chaque position fait avancer l'accumulateur de distance et, le moment
    // venu, déclenche une vérification.
    ref.listen(currentRoutePointProvider, (_, point) {
      if (point != null) _onPosition(point);
    });

    return null;
  }

  void _onPosition(RoutePoint point) {
    final nav = ref.read(navProvider);
    final recording = ref.read(trackingProvider).isRecording;
    if (nav is! NavRouteReady || !recording) {
      _resetAll();
      return;
    }

    final prev = _lastPos;
    _lastPos = point;
    if (prev != null) _accumM += distanceBetween(prev, point);

    if (_checking) return;

    final now = DateTime.now();
    if (_dismissedUntil != null && now.isBefore(_dismissedUntil!)) return;

    final lastCheck = _lastCheckAt;
    if (lastCheck != null && now.difference(lastCheck) < _minInterval) return;
    if (_accumM < _minTravelM) return;

    // Pas de bouchon devant = aucun détour à chercher : on n'appelle pas.
    if (!_hasCongestionAhead(nav)) return;

    unawaited(_check(nav, point));
  }

  /// Reste-t-il de l'encombrement au-delà de la position courante ?
  ///
  /// Une section est « devant » tant que sa fin n'est pas déjà passée
  /// (segment courant inférieur ou égal à son dernier index).
  bool _hasCongestionAhead(NavRouteReady nav) {
    final seg = nav.progress?.segmentIndex ?? 0;
    for (final c in nav.route.congestion) {
      if (c.endIndex >= seg) return true;
    }
    return false;
  }

  Future<void> _check(NavRouteReady nav, RoutePoint here) async {
    _checking = true;
    // Décompté AVANT l'appel : même si la requête échoue, on respecte le délai
    // et la distance avant d'en retenter une — on ne martèle pas le quota.
    _lastCheckAt = DateTime.now();
    _accumM = 0;

    try {
      final options = ref.read(routeOptionsProvider);
      final fresh = await ref.read(routingServiceProvider).route(
            from: here,
            to: nav.destination,
            options: options,
          );
      if (_disposed) return;

      // L'état a pu changer pendant l'appel (arrivée, trajet effacé, arrêt).
      final current = ref.read(navProvider);
      if (current is! NavRouteReady ||
          !ref.read(trackingProvider).isRecording) {
        return;
      }

      final remaining = _remainingSeconds(current);
      final saved = remaining - fresh.duration.inSeconds;
      if (saved > _minSavingSeconds) {
        state = RerouteSuggestion(route: fresh, secondsSaved: saved);
      } else {
        state = null;
      }
    } on RoutingFailure catch (e) {
      // On garde le trajet courant : un échec de recalcul ne doit rien casser.
      developer.log('recalcul trafic abandonné : ${e.kind.name}', name: 'gps');
    } catch (e) {
      developer.log('recalcul trafic abandonné : $e', name: 'gps');
    } finally {
      _checking = false;
    }
  }

  /// Durée restante du trajet suivi, en secondes.
  ///
  /// La durée totale est mise à l'échelle de la fraction de trajet qui reste
  /// (distance restante / distance totale). [NavRoute.duration] tient déjà
  /// compte du trafic quand la source le fournit (TomTom).
  int _remainingSeconds(NavRouteReady nav) {
    final progress = nav.progress;
    final total = nav.route.distanceM;
    if (progress == null || total <= 0) return nav.route.duration.inSeconds;
    final frac = (progress.remainingM / total).clamp(0.0, 1.0);
    return (nav.route.duration.inSeconds * frac).round();
  }

  /// Refuse la proposition : on l'efface et on n'en re-propose pas avant
  /// [_dismissCooldown].
  void dismiss() {
    if (state == null) return;
    state = null;
    _dismissedUntil = DateTime.now().add(_dismissCooldown);
  }

  /// Accepte la proposition : le trajet proposé devient le trajet actif (sans
  /// nouvelle requête — il est déjà calculé), et on efface le bandeau.
  void accept() {
    final suggestion = state;
    if (suggestion == null) return;
    ref.read(navProvider.notifier).chooseAlternative(suggestion.route);
    state = null;
    _resetAll();
  }

  void _resetAll() {
    _lastPos = null;
    _accumM = 0;
    _lastCheckAt = null;
    _dismissedUntil = null;
  }
}

final rerouteControllerProvider =
    NotifierProvider<RerouteController, RerouteSuggestion?>(
  RerouteController.new,
);
