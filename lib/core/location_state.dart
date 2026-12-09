/// Les états dans lesquels la localisation peut se trouver.
///
/// Chacun a un rendu d'écran défini : aucun ne doit produire une carte vide
/// sans explication.
enum LocationStatus {
  /// L'utilisateur n'a pas encore donné son accord dans l'app.
  notOptedIn,

  /// Permission refusée une fois — on peut redemander.
  denied,

  /// Refus définitif : seul un passage par les réglages système débloque.
  deniedForever,

  /// Le service de localisation de l'appareil est éteint.
  serviceDisabled,

  /// Position obtenue mais trop imprécise pour être exploitable.
  lowAccuracy,

  /// Position valide.
  ready,
}

extension LocationStatusUi on LocationStatus {
  String get title => switch (this) {
        LocationStatus.notOptedIn => 'Localisation désactivée',
        LocationStatus.denied => 'Permission refusée',
        LocationStatus.deniedForever => 'Permission bloquée',
        LocationStatus.serviceDisabled => 'GPS éteint',
        LocationStatus.lowAccuracy => 'Signal faible',
        LocationStatus.ready => 'Prêt',
      };

  String get message => switch (this) {
        LocationStatus.notOptedIn =>
          'Active le suivi pour voir ta position sur la carte.',
        LocationStatus.denied =>
          "L'app a besoin de ta position pour tracer un trajet.",
        LocationStatus.deniedForever =>
          'Autorise la localisation dans les réglages système du téléphone.',
        LocationStatus.serviceDisabled =>
          'Allume la localisation dans les réglages de ton appareil.',
        LocationStatus.lowAccuracy =>
          "Position imprécise. Sors à découvert ou attends l'accroche des "
              'satellites.',
        LocationStatus.ready => '',
      };

  bool get canRetry =>
      this == LocationStatus.denied || this == LocationStatus.serviceDisabled;
}
