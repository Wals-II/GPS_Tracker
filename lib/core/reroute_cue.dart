/// Ce qu'on dit quand l'itinéraire est recalculé.
///
/// Jusqu'ici le recalcul était muet. Le conducteur qui vient de rater une
/// sortie continue donc de lire à l'écran une instruction devenue fausse,
/// pendant les secondes du calcul, sans savoir si l'app a compris. C'est
/// exactement le moment où il doute de l'outil.
///
/// Deux phrases seulement, et jamais plus : l'événement déclencheur, puis le
/// résultat s'il coûte cher. Commenter chaque micro-correction ferait de la
/// voix un bavardage qu'on cesse d'écouter — et on cesserait aussi
/// d'entendre les annonces de virage.
///
/// Pur : aucune synthèse vocale, aucun réseau.
library;

/// Annonce du départ de recalcul.
const kRerouteStartedCue = 'Recalcul de l’itinéraire.';

/// Écart relatif au-delà duquel le détour mérite d'être dit.
///
/// 15 % : en dessous, c'est un contournement de rue que le conducteur ne
/// remarquerait même pas, et le commenter inquiéterait pour rien.
const kRerouteWorseRatio = 0.15;

/// Écart absolu au-delà duquel on le dit quel que soit le pourcentage.
///
/// 2 km : sur un long trajet, 15 % font des dizaines de kilomètres et le
/// seuil relatif laisserait passer un vrai détour sans un mot.
const kRerouteWorseM = 2000.0;

/// Phrase à dire après un recalcul, ou `null` s'il n'y a rien à signaler.
///
/// [before] et [after] sont les distances totales de l'ancien et du nouveau
/// tracé, en mètres.
///
/// Rien n'est dit quand la route raccourcit : personne n'a besoin d'être
/// rassuré d'avoir gagné du chemin, et une bonne nouvelle prononcée au
/// volant reste une phrase de trop.
String? rerouteOutcomeCue(double before, double after) {
  if (!before.isFinite || !after.isFinite || before <= 0) return null;

  final extra = after - before;
  if (extra <= 0) return null;
  if (extra < kRerouteWorseM && extra / before < kRerouteWorseRatio) {
    return null;
  }

  // Arrondi au demi-kilomètre en dessous de 10 km, au kilomètre au-delà :
  // « 8,5 kilomètres de plus » s'entend, « 8 437 mètres » se subit.
  if (extra < 1000) {
    final hundreds = (extra / 100).round() * 100;
    return 'Nouvel itinéraire, $hundreds mètres de plus.';
  }

  final km = extra / 1000;
  if (km >= 10) {
    return 'Nouvel itinéraire, ${km.round()} kilomètres de plus.';
  }

  final tenths = (km * 2).round() / 2;
  final text = tenths == tenths.roundToDouble()
      ? '${tenths.round()}'
      : tenths.toStringAsFixed(1).replaceAll('.', ',');
  return 'Nouvel itinéraire, $text kilomètre${tenths >= 2 ? 's' : ''} de plus.';
}
