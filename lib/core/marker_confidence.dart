/// Confiance accordée à un repère, qui décroît avec le temps.
///
/// `MarkerKind.halfLife` déclarait cette intention depuis le début sans que
/// rien ne la lise : une patrouille signalée il y a trois jours s'affichait
/// avec la même autorité qu'à l'instant. C'est le défaut qui use le plus vite
/// la crédibilité d'un système de signalement — quelques alertes fantômes
/// suffisent à ce qu'on cesse de les regarder, y compris les vraies.
///
/// Décroissance exponentielle plutôt que seuil brutal : un repère ne cesse
/// pas d'être vrai à un instant précis, il devient progressivement douteux.
///
/// Pur : aucune base, aucun Flutter, aucune horloge implicite — l'instant est
/// toujours passé en argument, ce qui rend chaque palier vérifiable.
library;

import 'dart:math' as math;

import 'marker_kind.dart';

/// Constante de la demi-vie : après `halfLife`, la confiance vaut 0,5.
const _ln2 = 0.6931471805599453;

/// Confiance dans un repère, entre 0 et 1.
///
/// Vaut 1 pour les catégories permanentes : une sortie d'école ou un
/// rétrécissement ne se périment pas.
double confidenceAt(MarkerKind kind, DateTime createdAt, DateTime now) {
  final half = kind.halfLife;
  if (half == null) return 1;

  final elapsed = now.difference(createdAt).inSeconds;
  // Horloge qui recule, fuseau changé, repère daté du futur : on ne pénalise
  // pas un repère pour une anomalie d'horloge.
  if (elapsed <= 0) return 1;

  final seconds = half.inSeconds;
  if (seconds <= 0) return 1;
  return math.exp(-_ln2 * elapsed / seconds);
}

/// En dessous de cette confiance, on n'alerte plus.
///
/// 0,25, soit deux demi-vies. Au-delà, l'information a plus de chances
/// d'être périmée que juste, et une alerte fausse coûte plus qu'une alerte
/// manquée : elle décrédibilise toutes les autres.
const kAlertConfidenceFloor = 0.25;

/// En dessous de cette confiance, le repère peut être effacé.
///
/// 0,03, soit un peu plus de cinq demi-vies. Assez bas pour ne rien
/// supprimer d'encore utile, assez haut pour que la base ne gonfle pas
/// indéfiniment de signalements oubliés.
const kPruneConfidenceFloor = 0.03;

/// Vrai si ce repère mérite encore de déclencher une alerte.
bool worthAlerting(MarkerKind kind, DateTime createdAt, DateTime now) =>
    confidenceAt(kind, createdAt, now) >= kAlertConfidenceFloor;

/// Vrai si ce repère peut être effacé sans perte.
bool isStale(MarkerKind kind, DateTime createdAt, DateTime now) =>
    confidenceAt(kind, createdAt, now) < kPruneConfidenceFloor;

/// Âge dit en clair, pour que l'utilisateur juge par lui-même.
///
/// Le chiffre de confiance ne veut rien dire pour qui le lit ; « il y a
/// 2 h » se juge tout de suite.
String freshnessLabel(DateTime createdAt, DateTime now) {
  final d = now.difference(createdAt);
  if (d.isNegative || d.inMinutes < 1) return 'à l’instant';
  if (d.inMinutes < 60) return 'il y a ${d.inMinutes} min';
  if (d.inHours < 24) return 'il y a ${d.inHours} h';
  if (d.inDays == 1) return 'hier';
  if (d.inDays < 30) return 'il y a ${d.inDays} jours';
  final months = d.inDays ~/ 30;
  return months <= 1 ? 'il y a un mois' : 'il y a $months mois';
}
