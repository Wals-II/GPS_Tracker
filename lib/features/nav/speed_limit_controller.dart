import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/route.dart';
import '../../core/speed_limit.dart';
import '../../providers.dart';
import 'nav_controller.dart';

/// Tient à jour la limitation de la route empruntée.
///
/// Interroge le serveur au compte-gouttes : une limitation ne change qu'en
/// changeant de route, et le serveur public FOSSGIS plafonne à environ une
/// requête par seconde. La cadence est décidée par [SpeedLimitPolicy], qui
/// se teste sans réseau.
class SpeedLimitController extends Notifier<SpeedLimit?> {
  /// Pays de l'appareil, pour choisir la bonne limite par défaut faute de
  /// `maxspeed` relevé. Approximation assumée : un téléphone français en
  /// Espagne estimera avec les règles françaises jusqu'à ce qu'un panneau
  /// relevé prenne le relais. Une détection par tronçon viendra plus tard.
  static String? get _deviceCountry =>
      PlatformDispatcher.instance.locale.countryCode;

  final _policy = SpeedLimitPolicy();

  /// Quelques positions récentes suffisent à identifier le tronçon courant.
  /// Le recalage a besoin d'un segment, pas d'un point isolé.
  final List<RoutePoint> _recent = [];
  static const _keep = 12;

  /// Espacement minimal entre deux points envoyés au recalage. À 4 Hz et
  /// 20 km/h, douze points bruts couvrent 17 m : trop peu pour identifier un
  /// tronçon, et le serveur renvoie alors la même arête indéfiniment.
  static const _minSpacingM = 25.0;

  RoutePoint? _previous;
  bool _busy = false;

  @override
  SpeedLimit? build() {
    ref.listen(currentRoutePointProvider, (_, point) {
      if (point != null) _onPosition(point);
    });

    // Couper l'affichage doit aussi couper les requêtes : un réglage qui
    // cache sans arrêter continuerait de solliciter un serveur bénévole.
    ref.listen(speedLimitEnabledProvider, (_, enabled) {
      if (!enabled) {
        _policy.reset();
        _recent.clear();
        state = null;
      }
    });

    return null;
  }

  void _onPosition(RoutePoint point) {
    if (!ref.read(speedLimitEnabledProvider)) return;

    _recent.add(point);
    if (_recent.length > _keep) _recent.removeAt(0);

    final previous = _previous;
    _previous = point;
    if (previous != null) {
      final moved = distanceBetween(previous, point);
      _policy.advance(moved);
      _policy.advanceSinceConfirm(moved);

      // Une limitation qu'on n'a pas pu reconfirmer sur 600 m ne vaut plus
      // rien : on a changé de route depuis longtemps. L'effacer est la seule
      // honnêteté possible — un chiffre faux est pire qu'un panneau vide,
      // parce qu'on le croit.
      if (_policy.isStale && state != null) state = null;
    }

    // Un tracé serré n'apprend rien au recalage : on ne garde que des points
    // assez espacés pour dessiner un segment de route.
    if (_recent.length >= 2) {
      final last = _recent[_recent.length - 2];
      if (distanceBetween(last, point) < _minSpacingM) {
        _recent.removeLast();
        _recent.add(point);
      }
    }

    final now = DateTime.now();
    if (_busy || !_policy.shouldRefresh(now) || _recent.length < 2) return;

    _policy.markRequested(now);
    _busy = true;
    unawaited(
      ref
          .read(speedLimitServiceProvider)
          .forTrace(_traceForRequest(point), countryCode: _deviceCountry)
          .then((limit) {
        // Ne rien écraser si la limitation reste inconnue : mieux vaut la
        // dernière valeur sûre qu'un trou à chaque tronçon non renseigné.
        if (limit != null) {
          _policy.markConfirmed();
          state = limit;
        }
      }).catchError((_) {
        // Se taire : ne pas savoir n'empêche pas de conduire.
      }).whenComplete(() => _busy = false),
    );
  }

  /// Trace envoyée au recalage. Quand un itinéraire est actif, on prend la
  /// géométrie PLANIFIÉE autour de la position plutôt que les points GPS bruts :
  /// le tracé planifié ne tremble pas et ne se colle jamais à une contre-allée
  /// parallèle, donc le serveur identifie le bon tronçon — la cause n°1 des
  /// limites fausses. Hors itinéraire (ou trop loin du tracé), on retombe sur
  /// le GPS récent.
  List<RoutePoint> _traceForRequest(RoutePoint here) {
    final nav = ref.read(navProvider);
    if (nav is! NavRouteReady || nav.route.points.length < 2) {
      return List.of(_recent);
    }
    final route = nav.route.points;
    var best = 0;
    var bestD = double.infinity;
    for (var i = 0; i < route.length; i++) {
      final d = distanceBetween(route[i], here);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    // Loin du tracé = on a quitté la route (le recalcul s'en occupe) : la
    // géométrie planifiée ne nous représente plus, on reprend le GPS.
    if (bestD > 40) return List.of(_recent);
    final start = (best - _keep + 1).clamp(0, best);
    final slice = route.sublist(start, best + 1);
    // On termine sur la position réelle : le DERNIER tronçon est alors bien
    // celui qu'on occupe, et c'est lui que le parseur retient.
    slice.add(here);
    return slice;
  }

  /// Oublie la limitation courante, à la fin d'un trajet.
  void clear() {
    _policy.reset();
    _recent.clear();
    _previous = null;
    state = null;
  }
}

final speedLimitProvider =
    NotifierProvider<SpeedLimitController, SpeedLimit?>(
  SpeedLimitController.new,
);
