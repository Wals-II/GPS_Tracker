/// Mode sonore de l'application — pur, testable.
///
/// Trois crans, sur un seul bouton qu'on fait défiler :
/// - [voice] : guidage parlé complet + alertes de repères ;
/// - [chime] : silencieux SAUF un bip à l'approche d'un repère communautaire ;
/// - [silent] : rien.
library;

enum SoundMode {
  voice,
  chime,
  silent;

  /// Cran suivant, en boucle : voix → bip → muet → voix.
  SoundMode get next => switch (this) {
        voice => chime,
        chime => silent,
        silent => voice,
      };

  /// Le guidage parlé n'a lieu qu'en mode voix.
  bool get speaks => this == voice;

  /// Un bip d'approche de repère : en mode voix (avant la phrase, non — la
  /// phrase suffit) et en mode bip. En pratique on bipe seulement en [chime] ;
  /// en [voice] c'est la parole qui informe.
  bool get chimesOnly => this == chime;
}
