import '../core/route.dart';
import 'routing_service.dart';

/// Enchaîne deux sources d'itinéraires : [primary] d'abord, [fallback] si le
/// principal est **injoignable**.
///
/// Le repli ne se déclenche que sur un problème de disponibilité
/// (serveur injoignable, délai, hors ligne, erreur serveur, saturation), pas
/// sur un [RoutingFailureKind.noRoute] : si le principal affirme qu'aucun
/// chemin n'existe, interroger un second moteur ne ferait qu'ajouter une
/// latence pour la même réponse.
///
/// Si le repli échoue lui aussi, c'est l'échec **original** du principal qui
/// est relancé : son message est celui que l'utilisateur attend du service de
/// référence, pas celui du repli.
class FallbackRoutingService implements RoutingService {
  FallbackRoutingService(this.primary, this.fallback);

  final RoutingService primary;
  final RoutingService fallback;

  /// Échecs qui valent la peine d'essayer le repli : le principal n'a pas pu
  /// répondre, pas « il a répondu qu'il n'y a pas de route ».
  static const _retriable = {
    RoutingFailureKind.serviceUnreachable,
    RoutingFailureKind.timeout,
    RoutingFailureKind.offline,
    RoutingFailureKind.serverError,
    RoutingFailureKind.rateLimited,
  };

  @override
  Future<List<NavRoute>> routes({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) =>
      _withFallback(
        () => primary.routes(from: from, to: to, via: via, options: options),
        () => fallback.routes(from: from, to: to, via: via, options: options),
      );

  @override
  Future<NavRoute> route({
    required RoutePoint from,
    required RoutePoint to,
    List<RoutePoint> via = const [],
    RouteOptions options = const RouteOptions(),
  }) =>
      _withFallback(
        () => primary.route(from: from, to: to, via: via, options: options),
        () => fallback.route(from: from, to: to, via: via, options: options),
      );

  Future<T> _withFallback<T>(
    Future<T> Function() tryPrimary,
    Future<T> Function() tryFallback,
  ) async {
    try {
      return await tryPrimary();
    } on RoutingFailure catch (primaryFailure) {
      if (!_retriable.contains(primaryFailure.kind)) rethrow;
      try {
        return await tryFallback();
      } on RoutingFailure {
        // Le repli n'a rien donné : on remonte l'échec du principal, dont le
        // message reste le plus pertinent pour l'utilisateur.
        throw primaryFailure;
      }
    }
  }
}
