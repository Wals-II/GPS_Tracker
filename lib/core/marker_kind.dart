/// Catégories de repère personnel, et leur comportement d'alerte.
///
/// Police : présence, jamais contrôle de vitesse. Aucune catégorie ne nomme
/// radar, cabine ou contrôle de vitesse.
///
/// Chaque catégorie porte ses propres distances et durées d'alerte.
library;

enum MarkerKind {
  // Distances en mètres, timeout en secondes.
  //
  // déclenchement : où l'on commence à prévenir.
  // cœur          : l'étendue du risque lui-même.
  // demi-vie      : null pour l'infrastructure, qui ne se périme pas.
  hazard(
    'danger',
    'Danger',
    triggerDistanceM: 400,
    coreRadiusM: 60,
    timeoutSeconds: 10,
    hasSound: true,
    halfLife: Duration(hours: 24),
  ),
  roadwork(
    'travaux',
    'Travaux',
    // Un basculement de voie se prépare, et la zone est longue.
    triggerDistanceM: 500,
    coreRadiusM: 120,
    timeoutSeconds: 12,
    hasSound: true,
    halfLife: Duration(days: 30),
  ),
  accident(
    'accident',
    'Accident',
    // Le seul cas où la file peut être à l'arrêt : il faut le temps de
    // lever le pied et de changer de voie.
    triggerDistanceM: 600,
    coreRadiusM: 100,
    timeoutSeconds: 15,
    hasSound: true,
    halfLife: Duration(hours: 6),
  ),
  slippery(
    'glissant',
    'Chaussée glissante',
    // Anticiper, c'est freiner AVANT. Alerter dans la zone ne sert plus.
    triggerDistanceM: 500,
    coreRadiusM: 80,
    timeoutSeconds: 10,
    hasSound: true,
    halfLife: Duration(hours: 12),
  ),
  obstacle(
    'obstacle',
    'Obstacle sur la route',
    // Évitement local : au-delà, l'information est diluée et oubliée.
    triggerDistanceM: 350,
    coreRadiusM: 60,
    timeoutSeconds: 8,
    hasSound: true,
    halfLife: Duration(hours: 12),
  ),
  narrow(
    'retrecissement',
    'Rétrécissement',
    // Géométrie visible à l'œil : l'alerte ne fait que confirmer.
    triggerDistanceM: 300,
    coreRadiusM: 60,
    timeoutSeconds: 8,
    hasSound: true,
  ),
  school(
    'ecole',
    'Sortie d école',
    // Courte anticipation, vitesse déjà faible en ville — mais cœur très
    // large : le risque dure toute la traversée, il n'est pas ponctuel.
    triggerDistanceM: 250,
    coreRadiusM: 150,
    timeoutSeconds: 12,
    hasSound: true,
  ),
  animals(
    'animaux',
    'Passage d animaux',
    // Surtout nocturne : il faut ralentir sur une distance.
    triggerDistanceM: 450,
    coreRadiusM: 80,
    timeoutSeconds: 10,
    hasSound: true,
    // Une carcasse ou un troupeau signalé se disperse ou est dégagé en
    // quelques heures : garder l'alerte au-delà ferait ralentir pour rien.
    halfLife: Duration(hours: 3),
  ),
  police(
    'police',
    'Police',
    // Une patrouille se déplace : on prévient tôt, mais la confiance tombe
    // vite. Une demi-vie longue laisserait à l'écran des signalements qui
    // ne correspondent plus à rien, ce qui use la crédibilité de tous.
    triggerDistanceM: 500,
    coreRadiusM: 100,
    timeoutSeconds: 12,
    hasSound: true,
    halfLife: Duration(minutes: 45),
  ),
  parking(
    'parking',
    'Stationnement',
    // Information, pas danger. Un son userait la crédibilité des vrais.
    triggerDistanceM: 200,
    coreRadiusM: 40,
    timeoutSeconds: 6,
    hasSound: false,
    shareable: false,
    // Une place libre est prise en quelques minutes : l'information est
    // périssable plus vite que tout le reste.
    halfLife: Duration(minutes: 30),
  ),
  favourite(
    'favori',
    'Favori',
    triggerDistanceM: 150,
    coreRadiusM: 40,
    timeoutSeconds: 6,
    hasSound: false,
    shareable: false,
  );

  const MarkerKind(
    this.id,
    this.label, {
    required this.triggerDistanceM,
    required this.coreRadiusM,
    required this.timeoutSeconds,
    required this.hasSound,
    this.halfLife,
    this.shareable = true,
  });

  /// Identifiant stable écrit en base. Ne jamais le renommer : ce serait
  /// rendre illisibles les repères déjà posés.
  final String id;
  final String label;

  /// Distance à laquelle on commence à prévenir, plafond de l'adaptation à
  /// la vitesse.
  final double triggerDistanceM;

  /// Étendue du risque lui-même : on y est « dedans », plus « en approche ».
  final double coreRadiusM;

  /// Durée d'affichage de la carte d'alerte avant effacement automatique.
  final int timeoutSeconds;

  /// Un danger sonne, une information non.
  final bool hasSound;

  /// Demi-vie de la confiance. `null` = permanent : une sortie d'école ou un
  /// rétrécissement ne disparaissent pas tout seuls.
  final Duration? halfLife;

  /// Peut être diffusé aux autres utilisateurs.
  ///
  /// Faux pour tout ce qui ne regarde que son auteur. Un stationnement ou un
  /// favori disent où quelqu'un se gare et où il revient : ce sont des
  /// habitudes de déplacement, la donnée la plus ré-identifiante qu'une app
  /// de navigation détienne. Aucune n'a à quitter l'appareil.
  ///
  /// La règle vit dans la catégorie, pas dans l'écran d'envoi : un oubli
  /// d'interface ne doit pas pouvoir diffuser ce qui ne doit pas l'être.
  ///
  /// La **note libre** ne se partage jamais non plus, quelle que soit la
  /// catégorie : elle est écrite pour soi et peut contenir n'importe quoi.
  final bool shareable;

  bool get isPermanent => halfLife == null;

  static MarkerKind fromId(String id) => values.firstWhere(
        (k) => k.id == id,
        // Un identifiant inconnu vient d'une version plus récente : mieux
        // vaut l'afficher comme un danger générique que perdre le repère.
        orElse: () => MarkerKind.hazard,
      );
}
