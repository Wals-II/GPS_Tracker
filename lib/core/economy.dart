/// Économie de l'app : points gagnés, achats en argent réel, et skins.
///
/// **Pur** — aucune base, aucun réseau, aucun Flutter. Toute la logique d'argent
/// et d'achat vit ici pour être testable d'un bloc.
///
/// Deux façons d'acquérir un skin, au choix du joueur, pour chaque article :
/// - **points** : gagnés par l'usage (répondre aux alertes, rouler…). Possession
///   locale.
/// - **argent réel** : produit store **non-consommable**, donc restauré
///   gratuitement sur un autre appareil (« Restaurer les achats ») — aucune base
///   à héberger.
///
/// Tout achat est **à vie** : une fois possédé, un skin le reste.
library;

/// Ce qu'un skin personnalise.
enum SkinKind {
  /// Couleur du tracé d'itinéraire.
  routeColor,

  /// Style du trait du tracé (plein / pointillé / néon).
  lineStyle,

  /// Forme du véhicule (flèche, point, modèles de voiture et de moto).
  vehicleBody,

  /// Jantes / roues du véhicule.
  vehicleWheel,

  /// Couleur des jantes.
  vehicleWheelColor,

  /// Couleur de carrosserie du véhicule.
  vehicleColor,

  /// Néon sous le véhicule (sous-caisse).
  vehicleUnderglow,

  /// Accessoire / toit (aileron, galerie, gyrophare, drapeau…).
  vehicleTopper,
}

/// Un élément de personnalisation, achetable en points ET/OU en argent réel.
///
/// [payload] est interprété selon [kind] : code couleur `#RRGGBB` pour
/// [SkinKind.routeColor] et [SkinKind.vehicleColor] ; mot-clé pour les autres
/// (`solid`/`dashed`/`neon` ; `arrow`/`dot`/`citadine`/`berline`/`suv`/`sport`/
/// `moto`/`motocross` ; `standard`/`sport`/`offroad`/`neon`).
class Skin {
  const Skin({
    required this.id,
    required this.kind,
    required this.name,
    required this.payload,
    this.pricePoints = 0,
    this.productId,
    this.premiumLabel,
    this.defaultOwned = false,
  });

  final String id;
  final SkinKind kind;
  final String name;
  final String payload;

  /// Prix en points. 0 = non proposé en points.
  final int pricePoints;

  /// Identifiant produit store (Google Play / App Store), non-consommable.
  /// `null` = pas d'option argent réel.
  final String? productId;

  /// Prix affiché de l'option argent réel (indicatif ; le store fait foi).
  final String? premiumLabel;

  /// Possédé dès le départ, sans achat : l'origine de chaque type, pour qu'il y
  /// ait toujours quelque chose d'équipé.
  final bool defaultOwned;

  bool get buyableWithPoints => pricePoints > 0;
  bool get buyableWithMoney => productId != null;
}

/// Catalogue complet, en clair. Ajouter un skin = ajouter une ligne.
///
/// La plupart des articles sont payables **des deux façons** (points OU argent
/// réel) ; l'origine de chaque type est gratuite et possédée d'office.
const List<Skin> kSkinCatalog = [
  // ----- Couleur du tracé -----
  Skin(id: 'route.green', kind: SkinKind.routeColor, name: 'Vert fluo', payload: '#1BB552', defaultOwned: true),
  Skin(id: 'route.blue', kind: SkinKind.routeColor, name: 'Bleu', payload: '#2E7DF6', pricePoints: 80, productId: 'skin.route.blue', premiumLabel: '0,99 €'),
  Skin(id: 'route.violet', kind: SkinKind.routeColor, name: 'Violet', payload: '#8B5CF6', pricePoints: 80, productId: 'skin.route.violet', premiumLabel: '0,99 €'),
  Skin(id: 'route.orange', kind: SkinKind.routeColor, name: 'Orange', payload: '#FF7A00', pricePoints: 80, productId: 'skin.route.orange', premiumLabel: '0,99 €'),
  Skin(id: 'route.pink', kind: SkinKind.routeColor, name: 'Rose', payload: '#FF4D8D', pricePoints: 120, productId: 'skin.route.pink', premiumLabel: '0,99 €'),
  Skin(id: 'route.gold', kind: SkinKind.routeColor, name: 'Or', payload: '#E8B923', pricePoints: 400, productId: 'skin.route.gold', premiumLabel: '2,99 €'),

  // ----- Style de ligne -----
  Skin(id: 'line.solid', kind: SkinKind.lineStyle, name: 'Plein', payload: 'solid', defaultOwned: true),
  Skin(id: 'line.dashed', kind: SkinKind.lineStyle, name: 'Pointillé', payload: 'dashed', pricePoints: 100, productId: 'skin.line.dashed', premiumLabel: '0,99 €'),
  Skin(id: 'line.neon', kind: SkinKind.lineStyle, name: 'Néon', payload: 'neon', pricePoints: 250, productId: 'skin.line.neon', premiumLabel: '1,99 €'),

  // ----- Forme du véhicule -----
  Skin(id: 'body.arrow', kind: SkinKind.vehicleBody, name: 'Flèche', payload: 'arrow', defaultOwned: true),
  Skin(id: 'body.dot', kind: SkinKind.vehicleBody, name: 'Point', payload: 'dot', pricePoints: 60, productId: 'skin.body.dot', premiumLabel: '0,99 €'),
  Skin(id: 'body.citadine', kind: SkinKind.vehicleBody, name: 'Citadine', payload: 'citadine', pricePoints: 150, productId: 'skin.body.citadine', premiumLabel: '1,99 €'),
  Skin(id: 'body.berline', kind: SkinKind.vehicleBody, name: 'Berline', payload: 'berline', pricePoints: 200, productId: 'skin.body.berline', premiumLabel: '1,99 €'),
  Skin(id: 'body.suv', kind: SkinKind.vehicleBody, name: 'SUV', payload: 'suv', pricePoints: 200, productId: 'skin.body.suv', premiumLabel: '1,99 €'),
  Skin(id: 'body.sport', kind: SkinKind.vehicleBody, name: 'Sportive', payload: 'sport', pricePoints: 350, productId: 'skin.body.sport', premiumLabel: '2,99 €'),
  Skin(id: 'body.moto', kind: SkinKind.vehicleBody, name: 'Moto', payload: 'moto', pricePoints: 250, productId: 'skin.body.moto', premiumLabel: '2,99 €'),
  Skin(id: 'body.motocross', kind: SkinKind.vehicleBody, name: 'Moto cross', payload: 'motocross', pricePoints: 300, productId: 'skin.body.motocross', premiumLabel: '2,99 €'),
  Skin(id: 'body.pickup', kind: SkinKind.vehicleBody, name: 'Pick-up', payload: 'pickup', pricePoints: 200, productId: 'skin.body.pickup', premiumLabel: '1,99 €'),
  Skin(id: 'body.camion', kind: SkinKind.vehicleBody, name: 'Camion', payload: 'camion', pricePoints: 300, productId: 'skin.body.camion', premiumLabel: '2,99 €'),
  Skin(id: 'body.bus', kind: SkinKind.vehicleBody, name: 'Bus', payload: 'bus', pricePoints: 280, productId: 'skin.body.bus', premiumLabel: '2,49 €'),
  Skin(id: 'body.limo', kind: SkinKind.vehicleBody, name: 'Limousine', payload: 'limo', pricePoints: 350, productId: 'skin.body.limo', premiumLabel: '2,99 €'),
  Skin(id: 'body.kart', kind: SkinKind.vehicleBody, name: 'Kart', payload: 'kart', pricePoints: 180, productId: 'skin.body.kart', premiumLabel: '1,99 €'),
  Skin(id: 'body.monstertruck', kind: SkinKind.vehicleBody, name: 'Monster truck', payload: 'monstertruck', pricePoints: 500, productId: 'skin.body.monstertruck', premiumLabel: '3,99 €'),
  Skin(id: 'body.tank', kind: SkinKind.vehicleBody, name: 'Char', payload: 'tank', pricePoints: 600, productId: 'skin.body.tank', premiumLabel: '4,99 €'),
  Skin(id: 'body.ufo', kind: SkinKind.vehicleBody, name: 'Soucoupe', payload: 'ufo', pricePoints: 800, productId: 'skin.body.ufo', premiumLabel: '5,99 €'),
  // Atypiques haut de gamme, rangés dans la catégorie véhicule comme demandé.
  Skin(id: 'body.boat', kind: SkinKind.vehicleBody, name: 'Bateau', payload: 'boat', pricePoints: 2000, productId: 'skin.body.boat', premiumLabel: '9,99 €'),
  Skin(id: 'body.plane', kind: SkinKind.vehicleBody, name: 'Avion', payload: 'plane', pricePoints: 2000, productId: 'skin.body.plane', premiumLabel: '9,99 €'),

  // ----- Roues (forme de jante) -----
  Skin(id: 'wheel.standard', kind: SkinKind.vehicleWheel, name: 'Standard', payload: 'standard', defaultOwned: true),
  Skin(id: 'wheel.sport', kind: SkinKind.vehicleWheel, name: 'Jantes sport', payload: 'sport', pricePoints: 120, productId: 'skin.wheel.sport', premiumLabel: '0,99 €'),
  Skin(id: 'wheel.offroad', kind: SkinKind.vehicleWheel, name: 'Tout-terrain', payload: 'offroad', pricePoints: 120, productId: 'skin.wheel.offroad', premiumLabel: '0,99 €'),
  Skin(id: 'wheel.neon', kind: SkinKind.vehicleWheel, name: 'Néon', payload: 'neon', pricePoints: 300, productId: 'skin.wheel.neon', premiumLabel: '1,99 €'),
  Skin(id: 'wheel.chrome', kind: SkinKind.vehicleWheel, name: 'Chrome', payload: 'chrome', pricePoints: 200, productId: 'skin.wheel.chrome', premiumLabel: '1,99 €'),
  Skin(id: 'wheel.star', kind: SkinKind.vehicleWheel, name: 'Étoile', payload: 'star', pricePoints: 220, productId: 'skin.wheel.star', premiumLabel: '1,99 €'),
  Skin(id: 'wheel.split', kind: SkinKind.vehicleWheel, name: 'Multibranches', payload: 'split', pricePoints: 260, productId: 'skin.wheel.split', premiumLabel: '2,49 €'),

  // ----- Couleur des jantes -----
  Skin(id: 'wcolor.silver', kind: SkinKind.vehicleWheelColor, name: 'Argent', payload: '#C9CED6', defaultOwned: true),
  Skin(id: 'wcolor.black', kind: SkinKind.vehicleWheelColor, name: 'Noir', payload: '#2B2F36', pricePoints: 60, productId: 'skin.wcolor.black', premiumLabel: '0,99 €'),
  Skin(id: 'wcolor.gold', kind: SkinKind.vehicleWheelColor, name: 'Or', payload: '#E8B923', pricePoints: 200, productId: 'skin.wcolor.gold', premiumLabel: '1,99 €'),
  Skin(id: 'wcolor.red', kind: SkinKind.vehicleWheelColor, name: 'Rouge', payload: '#E53935', pricePoints: 80, productId: 'skin.wcolor.red', premiumLabel: '0,99 €'),
  Skin(id: 'wcolor.blue', kind: SkinKind.vehicleWheelColor, name: 'Bleu', payload: '#1E88E5', pricePoints: 80, productId: 'skin.wcolor.blue', premiumLabel: '0,99 €'),
  Skin(id: 'wcolor.white', kind: SkinKind.vehicleWheelColor, name: 'Blanc', payload: '#ECEFF1', pricePoints: 80, productId: 'skin.wcolor.white', premiumLabel: '0,99 €'),

  // ----- Néon sous-caisse -----
  Skin(id: 'glow.off', kind: SkinKind.vehicleUnderglow, name: 'Aucun', payload: 'off', defaultOwned: true),
  Skin(id: 'glow.cyan', kind: SkinKind.vehicleUnderglow, name: 'Cyan', payload: '#00E5FF', pricePoints: 150, productId: 'skin.glow.cyan', premiumLabel: '1,99 €'),
  Skin(id: 'glow.pink', kind: SkinKind.vehicleUnderglow, name: 'Rose', payload: '#FF3DAE', pricePoints: 150, productId: 'skin.glow.pink', premiumLabel: '1,99 €'),
  Skin(id: 'glow.green', kind: SkinKind.vehicleUnderglow, name: 'Vert', payload: '#39FF14', pricePoints: 150, productId: 'skin.glow.green', premiumLabel: '1,99 €'),
  Skin(id: 'glow.rainbow', kind: SkinKind.vehicleUnderglow, name: 'Arc-en-ciel', payload: 'rainbow', pricePoints: 500, productId: 'skin.glow.rainbow', premiumLabel: '3,99 €'),

  // ----- Accessoire / toit -----
  Skin(id: 'top.none', kind: SkinKind.vehicleTopper, name: 'Aucun', payload: 'none', defaultOwned: true),
  Skin(id: 'top.spoiler', kind: SkinKind.vehicleTopper, name: 'Aileron', payload: 'spoiler', pricePoints: 150, productId: 'skin.top.spoiler', premiumLabel: '1,99 €'),
  Skin(id: 'top.rack', kind: SkinKind.vehicleTopper, name: 'Galerie', payload: 'rack', pricePoints: 120, productId: 'skin.top.rack', premiumLabel: '0,99 €'),
  Skin(id: 'top.beacon', kind: SkinKind.vehicleTopper, name: 'Gyrophare', payload: 'beacon', pricePoints: 200, productId: 'skin.top.beacon', premiumLabel: '1,99 €'),
  Skin(id: 'top.flag', kind: SkinKind.vehicleTopper, name: 'Drapeau', payload: 'flag', pricePoints: 120, productId: 'skin.top.flag', premiumLabel: '0,99 €'),

  // ----- Couleur de carrosserie -----
  // Bleu = couleur de base de tous les véhicules (gratuite, possédée d'office).
  Skin(id: 'color.blue', kind: SkinKind.vehicleColor, name: 'Bleu', payload: '#1E88E5', defaultOwned: true),
  Skin(id: 'color.grey', kind: SkinKind.vehicleColor, name: 'Gris', payload: '#9AA3AD', pricePoints: 80, productId: 'skin.color.grey', premiumLabel: '0,99 €'),
  Skin(id: 'color.red', kind: SkinKind.vehicleColor, name: 'Rouge', payload: '#E53935', pricePoints: 80, productId: 'skin.color.red', premiumLabel: '0,99 €'),
  Skin(id: 'color.green', kind: SkinKind.vehicleColor, name: 'Vert', payload: '#2EA84F', pricePoints: 80, productId: 'skin.color.green', premiumLabel: '0,99 €'),
  Skin(id: 'color.black', kind: SkinKind.vehicleColor, name: 'Noir', payload: '#2B2F36', pricePoints: 120, productId: 'skin.color.black', premiumLabel: '0,99 €'),
  Skin(id: 'color.white', kind: SkinKind.vehicleColor, name: 'Blanc', payload: '#ECEFF1', pricePoints: 120, productId: 'skin.color.white', premiumLabel: '0,99 €'),
  Skin(id: 'color.gold', kind: SkinKind.vehicleColor, name: 'Or', payload: '#E8B923', pricePoints: 400, productId: 'skin.color.gold', premiumLabel: '2,99 €'),
  Skin(id: 'color.pink', kind: SkinKind.vehicleColor, name: 'Rose', payload: '#FF4D8D', pricePoints: 150, productId: 'skin.color.pink', premiumLabel: '0,99 €'),
];

/// Formes qui disposent d'un VRAI sprite (Kenney, CC0) plutôt que d'un dessin
/// au code. Pour celles-ci, roues et couleur de jante sont « cuites » dans
/// l'image : on ne propose pas de les personnaliser. Les autres formes
/// (exotiques) restent dessinées et composables.
const Set<String> kSpriteBodies = {
  'citadine',
  'berline',
  'suv',
  'sport',
  'moto',
};

bool bodyHasSprite(String payload) => kSpriteBodies.contains(payload);

/// Nom de couleur (pour choisir le rendu 3D pré-baké `<modele>_<couleur>.png`)
/// à partir du code couleur de carrosserie équipé. Repli « red ».
String vehicleColorName(String hex) => switch (hex.toUpperCase()) {
      '#9AA3AD' => 'grey',
      '#E53935' => 'red',
      '#1E88E5' => 'blue',
      '#2EA84F' => 'green',
      '#2B2F36' => 'black',
      '#ECEFF1' => 'white',
      '#E8B923' => 'gold',
      '#FF4D8D' => 'pink',
      _ => 'red',
    };

/// Nom du modèle 3D (Kenney Car Kit, OBJ) correspondant à une forme, ou `null`
/// si aucune (moto et exotiques n'en ont pas → repli sprite 2D).
String? carKit3dModel(String payload) => switch (payload) {
      'citadine' => 'hatchback-sports',
      'berline' => 'sedan',
      'suv' => 'suv',
      'sport' => 'sedan-sports',
      'pickup' => 'truck',
      'camion' => 'garbage-truck',
      'bus' => 'delivery',
      'limo' => 'taxi',
      'kart' => 'kart-oobi',
      'monstertruck' => 'firetruck',
      _ => null,
    };

Skin? skinById(String id) {
  for (final s in kSkinCatalog) {
    if (s.id == id) return s;
  }
  return null;
}

List<Skin> skinsOfKind(SkinKind kind) =>
    [for (final s in kSkinCatalog) if (s.kind == kind) s];

/// Skin possédé d'office pour un type : l'origine, toujours équipable.
Skin defaultSkinOf(SkinKind kind) =>
    kSkinCatalog.firstWhere((s) => s.kind == kind && s.defaultOwned);

/// Barème des gains, en clair. Un chiffre faux ici se voit tout de suite.
class EarnRules {
  /// Répondre à une alerte (« police encore là ? »). **Le même gain quelle que
  /// soit la réponse** : récompenser un « oui » plus qu'un « non » pousserait à
  /// mentir, et fausserait la donnée partagée. On paie la participation.
  static const int alertAnswer = 5;

  /// Confirmer ou infirmer un repère sur la carte.
  static const int markerVote = 3;

  /// Signaler un nouveau repère (radar, police, danger…).
  static const int reportMarker = 10;

  /// Par kilomètre parcouru en trajet enregistré.
  static const int perKm = 1;

  /// Bonus de première ouverture du jour.
  static const int dailyBonus = 20;
}

/// Monnaie détenue. Immuable : chaque opération rend un nouvel état, jamais de
/// solde négatif.
class Wallet {
  const Wallet({this.points = 0, this.gems = 0});

  final int points;

  /// Monnaie de confort (achat intégré consommable). Conservée pour un usage
  /// futur ; les skins durables passent par l'achat non-consommable.
  final int gems;

  Wallet earnPoints(int n) =>
      Wallet(points: points + (n < 0 ? 0 : n), gems: gems);

  Wallet addGems(int n) => Wallet(points: points, gems: gems + (n < 0 ? 0 : n));

  /// Peut-on payer [skin] en points ?
  bool canAffordPoints(Skin skin) =>
      skin.buyableWithPoints && points >= skin.pricePoints;

  /// Débite le prix en points de [skin]. Rend `null` si le solde est
  /// insuffisant ou si le skin n'est pas proposé en points.
  Wallet? spendPoints(Skin skin) {
    if (!canAffordPoints(skin)) return null;
    return Wallet(points: points - skin.pricePoints, gems: gems);
  }

  @override
  bool operator ==(Object other) =>
      other is Wallet && other.points == points && other.gems == gems;

  @override
  int get hashCode => Object.hash(points, gems);

  @override
  String toString() => 'Wallet(points: $points, gems: $gems)';
}
