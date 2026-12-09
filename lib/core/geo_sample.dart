/// Un relevé de position, découplé de geolocator.
///
/// Cette classe existe pour que `core/` et les tests n'aient aucune
/// dépendance au plugin : on peut construire un échantillon à la main.
class GeoSample {
  const GeoSample({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.recordedAt,
    this.altitudeM,
    this.speedMps,
    this.headingDeg,
    this.headingAccuracyDeg,
  });

  final double lat;
  final double lon;

  /// Rayon d'incertitude en mètres (68 % de confiance).
  final double accuracyM;
  final DateTime recordedAt;
  final double? altitudeM;
  final double? speedMps;

  /// Direction du déplacement, en degrés depuis le nord géographique.
  ///
  /// C'est le cap de déplacement (*course over ground*), pas la boussole :
  /// il n'a de sens qu'en mouvement et vaut `null` à l'arrêt. Un téléphone
  /// posé sur une table ne « regarde » nulle part.
  final double? headingDeg;

  /// Incertitude du cap, en degrés. Sert à dessiner le cône de direction :
  /// plus elle est grande, plus le cône est ouvert.
  final double? headingAccuracyDeg;

  @override
  String toString() =>
      'GeoSample($lat, $lon, ±${accuracyM.toStringAsFixed(0)}m)';
}
