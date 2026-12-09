import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/maneuver_type.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/speech_text.dart';
import 'package:gps_tracker/core/voice_cue.dart';

void main() {
  group('nettoyage pour la voix', () {
    test('la barre oblique devient « ou »', () {
      // Relevé sur le serveur : « Tournez à gauche dans Rue des Caves/D 70. »
      expect(
        forSpeech('Rue des Caves/D 70'),
        'Rue des Caves ou départementale 70',
      );
    });

    test('les codes de route sont développés, pas épelés', () {
      expect(forSpeech('A 4'), 'autoroute 4');
      expect(forSpeech('N7'), 'nationale 7');
      expect(forSpeech('D 970'), 'départementale 970');
    });

    test('un mot ordinaire commençant par A, N ou D reste intact', () {
      // Le piège du développement de codes : ne pas transformer les mots.
      expect(forSpeech('Avenue de Suffren'), 'Avenue de Suffren');
      expect(forSpeech('Nozay'), 'Nozay');
    });

    test('les traits d union disparaissent', () {
      expect(forSpeech('Quai Jacques-Chirac'), 'Quai Jacques Chirac');
      expect(forSpeech('Versailles-Chantiers'), 'Versailles Chantiers');
    });

    test('les parenthèses disparaissent', () {
      expect(forSpeech('Pont Mirabeau (sud)'), 'Pont Mirabeau sud');
    });

    test('les abréviations de voie sont développées', () {
      expect(forSpeech('Bd Voltaire'), 'boulevard Voltaire');
      expect(forSpeech('St Germain'), 'saint Germain');
    });

    test('les espaces multiples sont ramenés à un seul', () {
      expect(forSpeech('Rue   des    Caves'), 'Rue des Caves');
    });
  });

  group('distance prononcée', () {
    test('sous 80 m, on ne chiffre pas', () {
      expect(spokenDistance(79), isNull);
      expect(spokenDistance(0), isNull);
    });

    test('les mètres sont arrondis au palier de 50', () {
      expect(spokenDistance(287), 'dans 300 mètres');
      expect(spokenDistance(160), 'dans 150 mètres');
      expect(spokenDistance(920), 'dans 900 mètres');
    });

    test('le kilomètre rond se dit au singulier', () {
      expect(spokenDistance(1000), 'dans 1 kilomètre');
      expect(spokenDistance(2000), 'dans 2 kilomètres');
    });

    test('les décimales utilisent une virgule, jamais un point', () {
      // Un point serait lu « point » par certains moteurs.
      expect(spokenDistance(1200), 'dans 1,2 kilomètre');
      expect(spokenDistance(3500), contains('3,5'));
      expect(spokenDistance(1200), isNot(contains('.')));
    });

    test('au-delà de 10 km, on arrondit au kilomètre', () {
      expect(spokenDistance(18400), 'dans 18 kilomètres');
    });
  });

  group('phrase complète', () {
    Maneuver turn(String text, int code, {List<String> streets = const []}) =>
        Maneuver(
          instruction: text,
          distanceM: 500,
          duration: const Duration(seconds: 30),
          typeCode: code,
          streetNames: streets,
        );

    test('la distance réelle est annoncée, pas celle du palier', () {
      // Le palier « near » vaut 300 m, mais on est à 180 m : c'est 180 qui
      // doit être dit, sinon la voix contredit la carte.
      final phrase = VoiceGuide.phraseFor(
        turn('Tournez à gauche dans Rue des Caves/D 70.', 15,
            streets: ['Rue des Caves', 'D 70']),
        CueDistance.near,
        180,
      );
      expect(phrase, startsWith('Dans 200 mètres'));
      expect(phrase, contains('gauche'));
      expect(phrase, isNot(contains('/')));
    });

    test('un seul nom de voie est prononcé, pas tous', () {
      // « Rue des Caves ou départementale 70 » allonge l'annonce sans rien
      // apprendre : au volant on retient le premier nom et on perd le reste.
      final phrase = VoiceGuide.phraseFor(
        turn('Tournez à gauche dans Rue des Caves/D 70.', 15,
            streets: ['Rue des Caves', 'D 70']),
        CueDistance.near,
        300,
      );
      expect(phrase, 'Dans 300 mètres, tournez à gauche dans Rue des Caves.');
      expect(phrase, isNot(contains('départementale')));
      expect(phrase, isNot(contains(' ou ')));
    });

    test('sans nom de voie connu, l action seule est dite', () {
      final phrase =
          VoiceGuide.phraseFor(turn('Peu importe.', 10), CueDistance.near, 300);
      expect(phrase, 'Dans 300 mètres, tournez à droite.');
    });

    test('on ne nomme pas la voie là où ça ne se dit pas', () {
      // « Vous êtes arrivé dans Rue des Caves » ne se dit pas.
      final arrive = VoiceGuide.phraseFor(
        turn('Vous êtes arrivé.', 4, streets: ['Rue des Caves']),
        CueDistance.near,
        300,
      );
      expect(arrive, isNot(contains('Rue des Caves')));
      expect(arrive, contains('arrivé'));

      final rond = VoiceGuide.phraseFor(
        turn('Prenez le rond-point.', 26, streets: ['Rue des Caves']),
        CueDistance.near,
        300,
      );
      expect(rond, isNot(contains('Rue des Caves')));
      expect(rond, contains('rond-point'));
    });

    test('le côté est dit même si le texte du serveur l omet', () {
      // Envoyer quelqu un du mauvais côté est l erreur la plus coûteuse
      // possible : le côté vient du code de manœuvre, pas du texte.
      final phrase = VoiceGuide.phraseFor(
        turn('Prenez la rue suivante.', 15),
        CueDistance.near,
        300,
      );
      expect(phrase, contains('gauche'));
    });

    test('droite et gauche ne sont pas confondues', () {
      final left = VoiceGuide.phraseFor(turn('Continuez.', 15), CueDistance.near, 300);
      final right = VoiceGuide.phraseFor(turn('Continuez.', 10), CueDistance.near, 300);
      expect(left, contains('gauche'));
      expect(left, isNot(contains('droite')));
      expect(right, contains('droite'));
      expect(right, isNot(contains('gauche')));
    });

    test('au virage, on dit « maintenant » sans distance', () {
      final phrase = VoiceGuide.phraseFor(
        turn('Tournez à droite dans Pont Mirabeau.', 10),
        CueDistance.now,
        40,
      );
      expect(phrase, endsWith('maintenant.'));
      expect(phrase, isNot(contains('mètres')));
    });

    test('une manœuvre sans côté n en invente pas un', () {
      final phrase = VoiceGuide.phraseFor(
        turn('Continuez tout droit.', 8),
        CueDistance.near,
        300,
      );
      expect(phrase, isNot(contains('gauche')));
      expect(phrase, isNot(contains('droite')));
    });

    test('chaque type qui tourne a un côté et une action', () {
      for (final type in ManeuverType.values.where((t) => t.turns)) {
        final phrase = VoiceGuide.phraseFor(
          Maneuver(
            instruction: 'Poursuivez.',
            distanceM: 100,
            duration: const Duration(seconds: 10),
            typeCode: _codeFor(type),
          ),
          CueDistance.near,
          300,
        );
        expect(phrase, isNotEmpty, reason: '$type');
      }
    });
  });
}

/// Code Valhalla correspondant à un type, pour parcourir tous les virages.
int _codeFor(ManeuverType type) {
  for (var code = 1; code <= 43; code++) {
    if (ManeuverType.fromValhalla(code) == type) return code;
  }
  return 0;
}
