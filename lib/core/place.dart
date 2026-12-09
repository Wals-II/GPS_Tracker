import 'route.dart';

/// Un lieu nommé : résultat de recherche, favori, ou destination retenue.
class Place {
  const Place({
    required this.point,
    required this.name,
    this.context,
    this.kind,
  });

  final RoutePoint point;

  /// Ligne principale : nom du lieu, ou numéro et rue.
  final String name;

  /// Ligne secondaire : code postal, ville, pays. Peut être vide.
  final String? context;

  /// Catégorie brute du fournisseur (`osm_value` chez Photon) : sert à
  /// choisir une icône, jamais à filtrer.
  final String? kind;

  /// Libellé sur une ligne, pour un champ de saisie ou un partage.
  String get label => context == null || context!.isEmpty
      ? name
      : '$name, $context';

  @override
  String toString() => 'Place($label @ ${point.lat},${point.lon})';
}
