/// Remplissage de l'anneau de vitesse — pur, sans Flutter.
///
/// Le compteur affichait un nombre, et la limitation un disque à côté :
/// deux chiffres qu'il fallait lire *et* comparer, ce qui demande une
/// seconde de trop au volant. Un anneau qui se remplit se lit sans être lu —
/// tour complet = on est à la limite.
///
/// La règle qui structure tout ce fichier : **ne jamais inventer de
/// limite**. La couverture `maxspeed` d'OpenStreetMap est incomplète, et un
/// anneau rempli au hasard ferait croire à une limite qu'on ne connaît pas.
/// Quand la limitation est inconnue, la fonction rend `null`, et l'appelant
/// ne dessine rien du tout.
library;

import 'speed_limit.dart';

/// Part de l'anneau à remplir, dans `[0, 1]`, ou `null` si indéterminée.
///
/// `null` veut dire « on ne sait pas » : limitation absente, ou valeur
/// aberrante (0 ou négative) qu'on ne peut pas prendre pour référence.
/// C'est différent de `0`, qui veut dire « à l'arrêt, limite connue ».
///
/// Au-delà de la limite, la fraction sature à 1 : l'anneau ne peut pas faire
/// plus d'un tour, et c'est la couleur de la tuile qui porte le dépassement.
double? speedGaugeFill(double speedMps, SpeedLimit? limit) {
  if (limit == null || limit.kmh <= 0) return null;
  if (!speedMps.isFinite) return null;
  if (speedMps <= 0) return 0;
  return (speedMps * 3.6 / limit.kmh).clamp(0.0, 1.0);
}

/// Vrai si l'anneau doit être dessiné.
///
/// Existe pour que la condition « limite connue » ne soit pas réécrite —
/// donc réinterprétée — dans le peintre.
bool hasSpeedGauge(SpeedLimit? limit) => limit != null && limit.kmh > 0;
