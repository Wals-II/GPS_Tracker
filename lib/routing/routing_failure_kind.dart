/// Nature d'un échec de calcul d'itinéraire.
///
/// Extrait de `routing_service.dart` pour que la politique de réessai, qui
/// vit dans `core/`, puisse en dépendre sans que `core/` dépende d'un client
/// HTTP.
library;

enum RoutingFailureKind {
  /// Le téléphone n'a pas de réseau.
  offline,

  /// Le réseau est là mais le serveur ne répond pas.
  ///
  /// Distinct d'[offline], et la distinction compte : annoncer « pas de
  /// connexion » à quelqu'un qui a quatre barres de 4G le fait douter de son
  /// téléphone plutôt que du service, et il cherchera longtemps.
  serviceUnreachable,

  /// Aucun chemin n'existe entre ces deux points.
  noRoute,

  /// Serveur saturé : trop de requêtes.
  rateLimited,

  /// Le serveur a répondu une erreur.
  serverError,

  /// Le calcul a pris trop de temps.
  timeout,
}
