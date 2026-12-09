/// Faut-il réessayer, et dans combien de temps.
///
/// Le serveur public FOSSGIS est limité à environ une requête par seconde et
/// répond 429 au-delà. Jusqu'ici, ce refus laissait le conducteur appuyer
/// lui-même sur « Réessayer » — en roulant, ce qui est précisément ce qu'une
/// app de navigation doit éviter de demander.
///
/// Un seul réessai automatique, jamais une boucle : un serveur saturé
/// plusieurs secondes de suite est en incident, pas en rafale. Insister en
/// silence laisserait le conducteur rouler à l'aveugle en croyant que l'app
/// travaille.
///
/// Pur : aucun minuteur, aucun réseau. On rend un délai, l'appelant attend.
library;

import '../routing/routing_failure_kind.dart';

/// Délai avant un réessai automatique, ou `null` s'il ne faut pas réessayer.
///
/// [attempt] compte les réessais déjà tentés : 0 pour le premier échec.
Duration? retryDelayFor(RoutingFailureKind kind, int attempt) {
  // Un seul rattrapage. Au-delà, rendre la main plutôt qu'insister.
  if (attempt > 0) return null;

  return switch (kind) {
    // 2 s : au-dessus de la fenêtre d'une requête par seconde, avec marge.
    RoutingFailureKind.rateLimited => const Duration(seconds: 2),
    // Un dépassement de délai est souvent un aléa isolé.
    RoutingFailureKind.timeout => const Duration(seconds: 1),
    // Les autres ne sont pas transitoires à cette échelle de temps :
    // réessayer aussitôt reproduirait la même erreur.
    _ => null,
  };
}
