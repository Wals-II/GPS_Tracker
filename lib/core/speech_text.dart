/// Met un texte en état d'être prononcé.
///
/// Les instructions de navigation sont écrites pour l'œil : « Rue des
/// Caves/D 70 » se lit d'un coup d'œil, mais une synthèse vocale y prononce
/// la barre oblique. Ce module traduit l'écrit en dicible.
///
/// Pur et sans dépendance : c'est la partie qu'on veut pouvoir vérifier sans
/// haut-parleur.
library;

/// Sépare deux noms d'une même voie. Valhalla joint les appellations
/// concurrentes par une barre oblique ; « ou » est ce qu'on dirait à l'oral.
const _alternative = ' ou ';

/// Codes de route français, à développer pour qu'ils ne soient pas épelés.
const _roadClasses = {
  'A': 'autoroute',
  'N': 'nationale',
  'D': 'départementale',
  'M': 'métropolitaine',
};

/// Réécrit [text] pour la synthèse vocale.
String forSpeech(String text) {
  var out = text;

  // Barres obliques : « Rue des Caves/D 70 » devient « Rue des Caves ou
  // départementale 70 ». Sans cela, la voix dit « slash ».
  out = out.replaceAll(RegExp(r'\s*/\s*'), _alternative);

  // Codes de route, avec ou sans espace : D70, D 70, A4.
  //
  // La limite de mot en tête est indispensable : sans elle, le « D » de
  // « Bd 7 » ou la fin d'un nom propre seraient pris pour un code.
  out = out.replaceAllMapped(
    RegExp(r'\b([AND])\s?(\d{1,4})\b'),
    (m) => '${_roadClasses[m[1]]} ${m[2]}',
  );

  // Traits d'union : certains moteurs les prononcent. « Quai Jacques-Chirac »
  // se dit exactement comme « Quai Jacques Chirac ».
  out = out.replaceAll(RegExp(r'(?<=\w)-(?=\w)'), ' ');

  // Parenthèses : leur contenu est une précision écrite, rarement utile à
  // l'oral, et les signes eux-mêmes se prononcent sur certains moteurs.
  out = out.replaceAll(RegExp(r'[()\[\]]'), ' ');

  // Abréviations courantes des noms de voie.
  out = out
      .replaceAll(RegExp(r'\bBd\b'), 'boulevard')
      .replaceAll(RegExp(r'\bAv\.?\b'), 'avenue')
      .replaceAll(RegExp(r'\bSt\b'), 'saint')
      .replaceAll(RegExp(r'\bSte\b'), 'sainte');

  return out.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
}

/// Complément de distance à prononcer, ou `null` si l'on est trop près pour
/// que chiffrer ait un sens.
///
/// Arrondi volontairement grossier. Annoncer « dans 287 mètres » donne une
/// précision que ni le GPS ni le conducteur n'exploitent, et rend la phrase
/// plus longue à entendre qu'à comprendre.
String? spokenDistance(double meters) {
  if (meters < 80) return null;

  if (meters < 1000) {
    final rounded = (meters / 50).round() * 50;
    return 'dans $rounded mètres';
  }

  final km = meters / 1000;
  if (km >= 10) return 'dans ${km.round()} kilomètres';

  final tenths = (km * 10).round();
  if (tenths % 10 == 0) {
    final whole = tenths ~/ 10;
    return 'dans $whole kilomètre${whole > 1 ? 's' : ''}';
  }
  // Virgule décimale : un point serait lu « point » par certains moteurs.
  final text = '${tenths ~/ 10},${tenths % 10}';
  return 'dans $text kilomètre${tenths >= 20 ? 's' : ''}';
}
