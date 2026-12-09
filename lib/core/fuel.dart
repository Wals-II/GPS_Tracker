/// Carburant : profil du véhicule, coût d'un trajet, estimation de péage.
///
/// **Pur** — aucune base, aucun réseau, aucun Flutter. Les calculs d'argent
/// vivent ici pour être testables d'un bloc.
library;

import 'route.dart' show NavRoute;

/// Type de carburant, aligné sur l'open data français des prix à la pompe.
enum FuelType {
  gazole('Gazole', '€/L'),
  sp95('SP95', '€/L'),
  sp98('SP98', '€/L'),
  e10('E10', '€/L'),
  e85('E85', '€/L'),
  gplc('GPLc', '€/L'),
  electric('Électrique', '€/kWh');

  const FuelType(this.label, this.unit);

  /// Libellé lisible.
  final String label;

  /// Unité de prix affichée (€/L pour un liquide, €/kWh pour l'électrique).
  final String unit;

  bool get isElectric => this == FuelType.electric;

  /// Unité de consommation : L/100 km, ou kWh/100 km pour l'électrique.
  String get consumptionUnit => isElectric ? 'kWh/100 km' : 'L/100 km';
}

/// Profil de consommation du véhicule, saisi dans les réglages.
class FuelProfile {
  const FuelProfile({
    this.type = FuelType.gazole,
    this.consumptionPer100 = 6.0,
    this.pricePerUnit = 1.80,
  });

  final FuelType type;

  /// Consommation moyenne pour 100 km (litres, ou kWh si électrique).
  final double consumptionPer100;

  /// Prix du carburant : €/L (liquide) ou €/kWh (électrique).
  final double pricePerUnit;

  FuelProfile copyWith({
    FuelType? type,
    double? consumptionPer100,
    double? pricePerUnit,
  }) =>
      FuelProfile(
        type: type ?? this.type,
        consumptionPer100: consumptionPer100 ?? this.consumptionPer100,
        pricePerUnit: pricePerUnit ?? this.pricePerUnit,
      );

  @override
  bool operator ==(Object other) =>
      other is FuelProfile &&
      other.type == type &&
      other.consumptionPer100 == consumptionPer100 &&
      other.pricePerUnit == pricePerUnit;

  @override
  int get hashCode => Object.hash(type, consumptionPer100, pricePerUnit);
}

/// Coût en carburant (ou électricité) d'un trajet, en euros.
///
/// `distance (km) × conso (par 100 km) / 100 × prix unitaire`. Le même calcul
/// vaut pour un liquide (L, €/L) et pour l'électrique (kWh, €/kWh).
double fuelCostEuros(double distanceM, FuelProfile profile) {
  if (distanceM <= 0) return 0;
  final km = distanceM / 1000;
  return km * profile.consumptionPer100 / 100 * profile.pricePerUnit;
}

/// Tarif moyen de péage retenu pour l'ESTIMATION, en €/km.
///
/// Il n'existe pas de base gratuite des tarifs réels de péage ; on applique un
/// ordre de grandeur (autoroute française ~0,08 €/km) à la distance du trajet
/// quand il comporte un péage. **C'est une estimation**, à présenter comme
/// telle — jamais un prix exact.
const double kTollEurPerKm = 0.08;

/// Estimation du coût de péage d'un itinéraire, en euros. `0` s'il n'y a pas de
/// péage. Approximatif : voir [kTollEurPerKm].
double tollEstimateEuros(NavRoute route) {
  if (!route.hasTolls) return 0;
  return route.distanceM / 1000 * kTollEurPerKm;
}

/// Coût total estimé d'un trajet (carburant + péage), en euros.
double tripCostEuros(NavRoute route, FuelProfile profile) =>
    fuelCostEuros(route.distanceM, profile) + tollEstimateEuros(route);
