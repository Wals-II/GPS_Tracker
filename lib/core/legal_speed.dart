/// Limitations de vitesse **par défaut**, à défaut de panneau relevé.
///
/// Ce sont des estimations. Elles répondent au cas où OpenStreetMap n'a pas de
/// tag `maxspeed` sur le tronçon : plutôt que de ne rien afficher, on montre la
/// valeur par défaut du pays pour ce type de route — clairement marquée comme
/// estimée. Un panneau physique ou une limitation locale prime toujours.
///
/// Valeurs portées de `osm-legal-default-speeds` (westnordost, licence BSD-3),
/// réduites aux catégories qu'on sait déduire du réseau routier. Volontairement
/// partielles : mieux vaut ne rien répondre pour un pays absent que de risquer
/// une valeur fausse tirée d'un pays voisin.
library;

/// Catégorie de route, telle qu'on peut la déduire de la classe OSM/Valhalla.
enum RoadCategory {
  /// Zone de rencontre / voie partagée.
  living,

  /// En agglomération.
  urban,

  /// Hors agglomération, route ordinaire.
  rural,

  /// Voie rapide / route express (chaussées séparées, pas autoroute).
  trunk,

  /// Autoroute.
  motorway,
}

/// Table pays → catégorie → km/h. `null` = pas de limite générale (ex.
/// certaines autoroutes allemandes). Absent = catégorie non renseignée.
///
/// Codes pays ISO 3166-1 alpha-2, en majuscules.
const Map<String, Map<RoadCategory, int?>> _defaults = {
  'FR': {
    RoadCategory.living: 20,
    RoadCategory.urban: 50,
    RoadCategory.rural: 80, // 80 depuis 2018 sur le réseau secondaire
    RoadCategory.trunk: 110,
    RoadCategory.motorway: 130,
  },
  'DE': {
    RoadCategory.living: 7, // Schrittgeschwindigkeit, ~au pas
    RoadCategory.urban: 50,
    RoadCategory.rural: 100,
    RoadCategory.trunk: 100,
    RoadCategory.motorway: null, // pas de limite générale (recommandée 130)
  },
  'GB': {
    RoadCategory.living: 32, // 20 mph
    RoadCategory.urban: 48, // 30 mph
    RoadCategory.rural: 96, // 60 mph
    RoadCategory.trunk: 112, // 70 mph
    RoadCategory.motorway: 112, // 70 mph
  },
  'ES': {
    RoadCategory.living: 20,
    RoadCategory.urban: 50,
    RoadCategory.rural: 90,
    RoadCategory.trunk: 100,
    RoadCategory.motorway: 120,
  },
  'IT': {
    RoadCategory.living: 20,
    RoadCategory.urban: 50,
    RoadCategory.rural: 90,
    RoadCategory.trunk: 110,
    RoadCategory.motorway: 130,
  },
  'BE': {
    RoadCategory.living: 20,
    RoadCategory.urban: 50,
    RoadCategory.rural: 70,
    RoadCategory.trunk: 120,
    RoadCategory.motorway: 120,
  },
  'NL': {
    RoadCategory.living: 15,
    RoadCategory.urban: 50,
    RoadCategory.rural: 80,
    RoadCategory.trunk: 100,
    RoadCategory.motorway: 100, // 130 la nuit, 100 le jour depuis 2020
  },
  'CH': {
    RoadCategory.living: 20,
    RoadCategory.urban: 50,
    RoadCategory.rural: 80,
    RoadCategory.trunk: 100,
    RoadCategory.motorway: 120,
  },
  'US': {
    RoadCategory.living: 24, // ~15 mph
    RoadCategory.urban: 40, // ~25 mph, très variable selon l'État
    RoadCategory.rural: 89, // ~55 mph
    RoadCategory.trunk: 105, // ~65 mph
    RoadCategory.motorway: 105, // ~65 mph, jusqu'à 85 mph au Texas
  },
};

/// Limite par défaut pour [countryCode] et [category], en km/h.
///
/// Rend `null` quand le pays n'est pas dans la table, quand la catégorie n'y
/// figure pas, ou quand la route n'a pas de limite : dans tous ces cas, on
/// préfère ne rien afficher à afficher un chiffre douteux.
int? legalDefaultSpeedKmh(String? countryCode, RoadCategory category) {
  if (countryCode == null) return null;
  final country = _defaults[countryCode.toUpperCase()];
  if (country == null || !country.containsKey(category)) return null;
  return country[category];
}

/// Traduit une classe de route Valhalla (`edge.road_class`) en [RoadCategory].
///
/// Le contexte agglomération/rase-campagne n'est pas donné directement : on
/// suppose qu'une route de desserte est urbaine et qu'une route de transit est
/// rurale, ce qui est vrai le plus souvent mais pas toujours — d'où le
/// caractère estimé de tout ce qui en découle. Rend `null` pour une classe
/// dont on ne sait rien conclure (chemin, service…).
RoadCategory? roadCategoryFromClass(String? roadClass) => switch (roadClass) {
      'motorway' => RoadCategory.motorway,
      'trunk' => RoadCategory.trunk,
      'primary' || 'secondary' || 'tertiary' => RoadCategory.rural,
      'residential' || 'unclassified' => RoadCategory.urban,
      'living_street' => RoadCategory.living,
      _ => null,
    };
