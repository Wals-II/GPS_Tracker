/// Décide QUAND annoncer une manœuvre, et avec quelle phrase.
///
/// Pur, sans synthèse vocale : la décision est la partie délicate et elle se
/// teste sans appareil. Le moteur TTS ne fait que prononcer le résultat.
library;

import 'maneuver_type.dart';
import 'route.dart';
import 'route_progress.dart';
import 'speech_text.dart';

/// Paliers d'annonce, du plus lointain au plus proche.
///
/// Trois annonces suffisent : prévenir, préparer, agir. Au-delà, la voix
/// devient du bruit et le conducteur cesse de l'écouter.
enum CueDistance {
  far(1000, 'dans un kilomètre'),
  near(300, 'dans 300 mètres'),
  now(60, null);

  const CueDistance(this.meters, this.phrase);

  final double meters;

  /// Complément de distance. `null` pour l'annonce immédiate : « Tournez à
  /// droite maintenant » se dit mieux sans distance.
  final String? phrase;
}

/// Une annonce à prononcer.
class VoiceCue {
  const VoiceCue({required this.text, required this.maneuverIndex, required this.step});

  final String text;

  /// Identifie la manœuvre concernée, pour ne pas la réannoncer.
  final int maneuverIndex;
  final CueDistance step;

  @override
  String toString() => 'VoiceCue($text)';
}

/// Machine d'annonce vocale.
///
/// Garde la trace de ce qui a déjà été dit : sans cela, chaque position
/// rejouerait la même phrase une fois par seconde.
class VoiceGuide {
  /// Clé du dernier palier annoncé, par manœuvre.
  final Map<int, CueDistance> _announced = {};

  int? _lastManeuverIndex;

  /// Retourne l'annonce à prononcer maintenant, ou `null` s'il n'y a rien
  /// de nouveau à dire.
  VoiceCue? next(RouteProgress progress, List<Maneuver> maneuvers) {
    final maneuver = progress.nextManeuver;
    if (maneuver == null) return null;

    // La sortie du rond-point ne se prononce pas : elle ferait doublon.
    //
    // Valhalla découpe un rond-point en deux — l'entrée, qui porte le numéro
    // de sortie, et la sortie elle-même. L'entrée dit déjà « prenez la 3ᵉ
    // sortie » ; annoncer ensuite « sortez du rond-point » pendant qu'on
    // tourne, alors qu'il reste des sorties à passer, laisse croire qu'il
    // faut sortir tout de suite. Le conducteur compte ses sorties depuis
    // l'annonce d'entrée ; on se tait jusqu'à la manœuvre suivante.
    if (maneuver.type == ManeuverType.roundaboutExit) return null;

    final index = maneuvers.indexOf(maneuver);
    if (index < 0) return null;

    // Changement de manœuvre : la précédente est passée, on l'oublie.
    if (_lastManeuverIndex != null && _lastManeuverIndex != index) {
      _announced.remove(_lastManeuverIndex);
    }
    _lastManeuverIndex = index;

    final distance = progress.distanceToManeuverM;
    final step = _stepFor(distance);
    if (step == null) return null;

    final already = _announced[index];
    // N'annoncer qu'un palier STRICTEMENT plus proche que le dernier dit.
    // Les paliers sont déclarés du plus lointain au plus proche, donc un
    // index plus grand veut dire « plus près ». La comparaison inverse
    // bloquait « maintenant » après « dans 300 mètres ».
    if (already != null && step.index <= already.index) return null;

    _announced[index] = step;
    return VoiceCue(
      text: phraseFor(maneuver, step, distance),
      maneuverIndex: index,
      step: step,
    );
  }

  void reset() {
    _announced.clear();
    _lastManeuverIndex = null;
  }

  /// Palier applicable à une distance, ou `null` si on est encore trop loin.
  ///
  /// Une marge de 20 % évite de rater un palier quand deux fixes successifs
  /// l'enjambent — à 130 km/h on parcourt 36 m par seconde.
  static CueDistance? _stepFor(double meters) {
    CueDistance? best;
    for (final step in CueDistance.values) {
      if (meters > step.meters * 1.2) continue;
      // Le palier le plus proche applicable : arriver vite ne doit pas
      // faire annoncer « dans un kilomètre » à 250 m du virage.
      if (best == null || step.meters < best.meters) best = step;
    }
    return best;
  }

  /// Construit la phrase parlée.
  ///
  /// La distance vient de [meters], la position réelle, et non du palier ni
  /// de la phrase du serveur. Deux raisons :
  ///
  /// - `verbal_pre_transition_instruction` porte la distance que Valhalla a
  ///   calculée au moment du routage. Annoncer « dans 300 mètres » alors que
  ///   la carte affiche 180 m fait douter des deux ;
  /// - le palier est un seuil de déclenchement, pas une mesure : on le
  ///   franchit avec une marge de 20 %.
  ///
  /// Le texte est ensuite passé à [forSpeech], sans quoi la voix prononce la
  /// barre oblique de « Rue des Caves/D 70 ».
  static String phraseFor(Maneuver maneuver, CueDistance step, double meters) {
    final spoken = _describe(maneuver);
    final prefix = step == CueDistance.now ? null : spokenDistance(meters);
    if (prefix == null) return '$spoken maintenant.';

    // Distance en tête : le conducteur doit savoir s'il agit tout de suite
    // avant d'entendre quoi faire.
    final head = prefix[0].toUpperCase() + prefix.substring(1);
    final body =
        spoken.isEmpty ? '' : spoken[0].toLowerCase() + spoken.substring(1);
    return '$head, $body.';
  }


  /// Décrit la manœuvre en une phrase courte.
  ///
  /// **Un seul nom de voie, pas tous.** Valhalla joint les appellations
  /// concurrentes d'une même rue : « Tournez à gauche dans Rue des
  /// Caves/D 70 ». Les énumérer toutes allonge l'annonce sans rien
  /// apprendre — au volant, on retient le premier nom et on perd le reste.
  ///
  /// La phrase est reconstruite à partir du **code** de manœuvre et du
  /// premier nom de voie, plutôt que reprise du texte du moteur. Le code est
  /// stable ; le texte change avec la langue et les reformulations.
  ///
  /// Sans code exploitable, on retombe sur le texte du moteur, nettoyé.
  static String _describe(Maneuver maneuver) {
    if (maneuver.type == ManeuverType.none) {
      return _withDirection(
        forSpeech(maneuver.instruction.replaceAll(RegExp(r'\.$'), '')),
        maneuver.type,
      );
    }

    // Rond-point : la sortie est l'information, pas le rond-point.
    // « Prenez le rond-point » laisse le conducteur compter tout seul.
    final exit = maneuver.roundaboutExit;
    if (maneuver.type == ManeuverType.roundaboutEnter && exit != null) {
      final street = _oneStreet(maneuver);
      // Ordinal EN TOUTES LETTRES : la synthèse vocale lit « 8ᵉ » comme
      // « huit », d'où « prenez la huit sortie ». « huitième » se prononce.
      final ordinal = _frenchOrdinal(exit);
      return street == null
          ? 'au rond-point, prenez la $ordinal sortie'
          : 'au rond-point, prenez la $ordinal sortie, $street';
    }

    // Panneau de sortie : c'est ce qui est écrit dessus qu'on cherche des
    // yeux, pas un côté. « Sortie 5, Rambouillet » se reconnaît ; « tournez
    // à droite » ne correspond à rien de visible sur une voie rapide.
    final sign = maneuver.sign;
    if (sign != null && _takesStreet(maneuver.type)) {
      final parts = [
        if (sign.exitNumber != null) 'sortie ${sign.exitNumber}',
        if (sign.firstToward != null) forSpeech(sign.firstToward!),
      ];
      if (parts.isNotEmpty) {
        return '${_actionOf(maneuver.type)}, ${parts.join(', ')}';
      }
    }

    final action = _actionOf(maneuver.type);
    final street = _takesStreet(maneuver.type) ? _oneStreet(maneuver) : null;
    return street == null ? action : '$action dans $street';
  }

  /// Premier nom de voie exploitable, prononçable.
  static String? _oneStreet(Maneuver maneuver) {
    for (final name in maneuver.streetNames) {
      final spoken = forSpeech(name).trim();
      if (spoken.isNotEmpty) return spoken;
    }
    return null;
  }

  /// Manœuvres auxquelles accoler un nom de voie a du sens.
  ///
  /// « Vous êtes arrivé dans Rue des Caves » ou « prenez le rond-point dans
  /// Rue des Caves » ne se disent pas : on ne nomme la voie que lorsqu'on y
  /// entre effectivement.
  static bool _takesStreet(ManeuverType type) => switch (type) {
        ManeuverType.left ||
        ManeuverType.right ||
        ManeuverType.sharpLeft ||
        ManeuverType.sharpRight ||
        ManeuverType.slightLeft ||
        ManeuverType.slightRight ||
        ManeuverType.keepLeft ||
        ManeuverType.keepRight ||
        ManeuverType.rampLeft ||
        ManeuverType.rampRight ||
        ManeuverType.rampStraight ||
        ManeuverType.exitLeft ||
        ManeuverType.exitRight ||
        ManeuverType.mergeLeft ||
        ManeuverType.mergeRight ||
        ManeuverType.merge =>
          true,
        _ => false,
      };

  /// Garantit que le côté est dit.
  ///
  /// Le texte du moteur le contient presque toujours, mais « presque » ne
  /// suffit pas : envoyer quelqu'un du mauvais côté d'un carrefour est
  /// l'erreur la plus coûteuse qu'une app de navigation puisse commettre.
  /// Le côté vient du **code** de manœuvre, stable, et non du texte, qui
  /// change avec la langue et les reformulations du serveur.
  static String _withDirection(String text, ManeuverType type) {
    final side = _sideOf(type);
    if (side == null) return text;
    if (text.toLowerCase().contains(side)) return text;
    return '${_actionOf(type)}, $text';
  }

  static String? _sideOf(ManeuverType type) => switch (type) {
        ManeuverType.left ||
        ManeuverType.sharpLeft ||
        ManeuverType.slightLeft ||
        ManeuverType.uTurnLeft ||
        ManeuverType.keepLeft ||
        ManeuverType.rampLeft ||
        ManeuverType.exitLeft ||
        ManeuverType.mergeLeft =>
          'gauche',
        ManeuverType.right ||
        ManeuverType.sharpRight ||
        ManeuverType.slightRight ||
        ManeuverType.uTurnRight ||
        ManeuverType.keepRight ||
        ManeuverType.rampRight ||
        ManeuverType.exitRight ||
        ManeuverType.mergeRight =>
          'droite',
        _ => null,
      };

  /// Ordinal français en toutes lettres, pour la synthèse vocale.
  ///
  /// Un rond-point compte rarement plus d'une poignée de sorties ; au-delà de
  /// douze, on retombe sur la forme abrégée (jamais atteinte en pratique).
  static String _frenchOrdinal(int n) => switch (n) {
        1 => 'première',
        2 => 'deuxième',
        3 => 'troisième',
        4 => 'quatrième',
        5 => 'cinquième',
        6 => 'sixième',
        7 => 'septième',
        8 => 'huitième',
        9 => 'neuvième',
        10 => 'dixième',
        11 => 'onzième',
        12 => 'douzième',
        _ => '${n}e',
      };

  static String _actionOf(ManeuverType type) => switch (type) {
        ManeuverType.left => 'tournez à gauche',
        ManeuverType.right => 'tournez à droite',
        ManeuverType.sharpLeft => 'tournez franchement à gauche',
        ManeuverType.sharpRight => 'tournez franchement à droite',
        ManeuverType.slightLeft => 'serrez à gauche',
        ManeuverType.slightRight => 'serrez à droite',
        ManeuverType.uTurnLeft ||
        ManeuverType.uTurnRight =>
          'faites demi-tour',
        ManeuverType.keepLeft || ManeuverType.rampLeft => 'restez à gauche',
        ManeuverType.keepRight || ManeuverType.rampRight => 'restez à droite',
        ManeuverType.exitLeft => 'prenez la sortie à gauche',
        ManeuverType.exitRight => 'prenez la sortie à droite',
        ManeuverType.mergeLeft => 'insérez-vous à gauche',
        ManeuverType.mergeRight => 'insérez-vous à droite',
        ManeuverType.merge => 'insérez-vous',
        ManeuverType.destination => 'vous êtes arrivé',
        ManeuverType.start => 'prenez la route',
        ManeuverType.roundaboutEnter => 'prenez le rond-point',
        ManeuverType.roundaboutExit => 'sortez du rond-point',
        ManeuverType.rampStraight => 'prenez la bretelle',
        ManeuverType.ferryEnter => 'prenez le bac',
        ManeuverType.ferryExit => 'quittez le bac',
        _ => 'continuez tout droit',
      };
}
