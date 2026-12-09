/// Couleur d'un panneau de direction, selon le pays.
///
/// Un panneau de direction se reconnaît d'abord à sa couleur, avant d'être
/// lu : en France, le vert annonce les grandes liaisons, le bleu les
/// autoroutes, le blanc les routes locales, le jaune les déviations. Afficher
/// « Rambouillet » sur un fond gris fait perdre cette reconnaissance
/// immédiate, qui est précisément ce qui permet de choisir sa voie sans
/// quitter la route des yeux.
///
/// **La charte change d'un pays à l'autre**, et parfois du tout au tout :
/// l'Allemagne met ses autoroutes en bleu comme la France, mais l'Italie les
/// met en vert et réserve le bleu aux routes ordinaires. Un code écrit pour
/// la France et appliqué ailleurs serait donc pire que pas de couleur du
/// tout — d'où [SignPalette.neutral], utilisée dès que le pays n'est pas
/// reconnu avec certitude.
///
/// Pur : aucune couleur Flutter ici, seulement une catégorie. C'est la
/// couche d'affichage qui traduit en teinte, et qui peut l'adapter au thème
/// sombre.
library;

/// Familles de panneaux, indépendantes du pays.
enum SignPalette {
  /// Autoroute. Bleu en France, en Allemagne et en Espagne ; vert en Italie.
  motorway,

  /// Grande liaison, voie rapide. Vert en France.
  trunk,

  /// Route ordinaire, desserte locale. Blanc en France.
  local,

  /// Déviation temporaire. Jaune en France.
  detour,

  /// Pays inconnu ou non couvert : on n'invente pas de couleur.
  neutral,
}

/// Code pays ISO 3166-1 alpha-2 déduit d'un numéro de route.
///
/// Rien de plus qu'une heuristique, et elle est assumée comme telle : le
/// préfixe d'un numéro de route est le seul indice que Valhalla nous donne,
/// puisque sa réponse ne porte aucun pays. Une plaque « A 4 » existe en
/// France comme en Allemagne.
///
/// Ce n'est donc pas le pays qu'on déduit, mais la **famille de route** —
/// ce qui suffit à choisir une couleur dès lors qu'on connaît le pays par
/// ailleurs.
SignPalette paletteForRoad(String? roadNumber, {String country = 'FR'}) {
  final code = roadNumber?.trim().toUpperCase();
  if (code == null || code.isEmpty) return SignPalette.neutral;

  final letter = RegExp(r'^([A-Z]+)\s*\d').firstMatch(code)?.group(1);
  if (letter == null) return SignPalette.neutral;

  return switch (country.toUpperCase()) {
    'FR' => switch (letter) {
        'A' => SignPalette.motorway,
        'N' => SignPalette.trunk,
        'D' || 'M' || 'C' => SignPalette.local,
        _ => SignPalette.neutral,
      },
    'BE' || 'LU' => switch (letter) {
        'A' || 'E' => SignPalette.motorway,
        'N' => SignPalette.trunk,
        _ => SignPalette.neutral,
      },
    'CH' => switch (letter) {
        'A' => SignPalette.motorway,
        'H' => SignPalette.trunk,
        _ => SignPalette.neutral,
      },
    // Pays non couvert : se taire plutôt que de peindre faux. En Italie le
    // bleu et le vert sont inversés par rapport à la France ; une couleur
    // erronée trompe plus sûrement qu'une absence de couleur.
    _ => SignPalette.neutral,
  };
}

/// Famille de panneau d'une manœuvre, d'après le premier numéro de route
/// annoncé sur le panneau.
///
/// [detour] force la famille « déviation » : cette information ne vient pas
/// du numéro de route mais du contexte, et le moteur ne la fournit pas
/// aujourd'hui. Le paramètre existe pour que l'affichage n'ait pas à être
/// réécrit le jour où elle arrivera.
SignPalette paletteForSign(
  List<String> branches, {
  String country = 'FR',
  bool detour = false,
}) {
  if (detour) return SignPalette.detour;
  for (final branch in branches) {
    final palette = paletteForRoad(branch, country: country);
    if (palette != SignPalette.neutral) return palette;
  }
  return SignPalette.neutral;
}
