import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/route_progress.dart';
import 'package:gps_tracker/core/voice_cue.dart';

const _turnRight = Maneuver(
  instruction: 'Tournez à droite sur la rue de Rivoli.',
  verbalInstruction: 'Dans 300 mètres, tournez à droite sur la rue de Rivoli.',
  distanceM: 400,
  duration: Duration(seconds: 60),
  beginPointIndex: 1,
);

const _arrive = Maneuver(
  instruction: 'Vous êtes arrivé.',
  distanceM: 0,
  duration: Duration.zero,
  beginPointIndex: 2,
);

const _maneuvers = [_turnRight, _arrive];

/// Fabrique un avancement à une distance donnée de la prochaine manœuvre.
RouteProgress at(double metersToManeuver, {Maneuver? maneuver}) =>
    RouteProgress(
      snapped: const RoutePoint(48.85, 2.29),
      segmentIndex: 0,
      deviationM: 2,
      remainingM: metersToManeuver + 500,
      traveledM: 100,
      nextManeuver: maneuver ?? _turnRight,
      distanceToManeuverM: metersToManeuver,
    );

void main() {
  test('rien n est annoncé tant qu on est loin', () {
    final guide = VoiceGuide();
    expect(guide.next(at(5000), _maneuvers), isNull);
    expect(guide.next(at(2000), _maneuvers), isNull);
  });

  test('les trois paliers sont annoncés une fois chacun', () {
    final guide = VoiceGuide();

    final far = guide.next(at(950), _maneuvers);
    expect(far?.step, CueDistance.far);

    // Même palier, position à peine avancée : silence.
    expect(guide.next(at(900), _maneuvers), isNull);
    expect(guide.next(at(700), _maneuvers), isNull);

    final near = guide.next(at(280), _maneuvers);
    expect(near?.step, CueDistance.near);
    expect(guide.next(at(200), _maneuvers), isNull);

    final now = guide.next(at(40), _maneuvers);
    expect(now?.step, CueDistance.now);
    expect(guide.next(at(20), _maneuvers), isNull);
  });

  test('un fix erratique ne fait pas reculer les annonces', () {
    final guide = VoiceGuide();
    expect(guide.next(at(280), _maneuvers)?.step, CueDistance.near);

    // Le GPS renvoie brusquement une distance plus grande : ne pas
    // réannoncer « dans un kilomètre » après avoir dit « dans 300 m ».
    expect(guide.next(at(950), _maneuvers), isNull);
  });

  test('arriver vite saute directement au bon palier', () {
    final guide = VoiceGuide();
    // À 130 km/h on peut passer de 1200 m à 250 m entre deux annonces.
    final cue = guide.next(at(250), _maneuvers);
    expect(cue?.step, CueDistance.near,
        reason: 'ne pas annoncer un palier déjà dépassé');
  });

  test('la phrase orale de Valhalla est utilisée telle quelle', () {
    final guide = VoiceGuide();
    final cue = guide.next(at(280), _maneuvers)!;
    // Rédigée pour l oral et contenant déjà sa distance.
    expect(cue.text, 'Dans 300 mètres, tournez à droite sur la rue de Rivoli.');
  });

  test('au virage, « maintenant » remplace la distance', () {
    // Chiffrer 40 m n aide personne : à cette distance on agit, on ne se
    // prépare plus. Mais le côté, lui, reste dit.
    final guide = VoiceGuide();
    final cue = guide.next(at(40), _maneuvers)!;
    expect(cue.text, 'Tournez à droite sur la rue de Rivoli maintenant.');
    expect(cue.text, isNot(contains('300')));
    expect(cue.text, contains('droite'));
  });

  test('sans phrase orale, une phrase est fabriquée', () {
    final guide = VoiceGuide();
    const plain = Maneuver(
      instruction: 'Prenez la sortie 12.',
      distanceM: 400,
      duration: Duration(seconds: 30),
      beginPointIndex: 1,
    );
    final cue = guide.next(at(950, maneuver: plain), [plain, _arrive])!;
    // La distance réelle, 950 m, et non le palier « 1 km » qui n est qu un
    // seuil de déclenchement franchi avec 20 % de marge. Annoncer un
    // kilomètre quand la carte affiche 950 m fait douter des deux.
    expect(cue.text, 'Dans 950 mètres, prenez la sortie 12.');
  });

  test('changer de manœuvre réarme les annonces', () {
    final guide = VoiceGuide();
    expect(guide.next(at(280), _maneuvers)?.step, CueDistance.near);

    // Manœuvre suivante : elle a droit à ses propres paliers.
    final next = guide.next(at(950, maneuver: _arrive), _maneuvers);
    expect(next?.step, CueDistance.far);
    expect(next?.maneuverIndex, 1);
  });

  test('reset efface tout historique d annonce', () {
    final guide = VoiceGuide();
    expect(guide.next(at(280), _maneuvers), isNotNull);
    expect(guide.next(at(280), _maneuvers), isNull);

    guide.reset();
    expect(guide.next(at(280), _maneuvers), isNotNull,
        reason: 'un nouvel itinéraire doit tout réannoncer');
  });

  test('une manœuvre absente de la liste est ignorée', () {
    final guide = VoiceGuide();
    const orphan = Maneuver(
      instruction: 'Inconnue',
      distanceM: 10,
      duration: Duration.zero,
    );
    expect(guide.next(at(100, maneuver: orphan), _maneuvers), isNull);
  });

  test('sans prochaine manœuvre, rien à dire', () {
    final guide = VoiceGuide();
    const progress = RouteProgress(
      snapped: RoutePoint(48.85, 2.29),
      segmentIndex: 0,
      deviationM: 2,
      remainingM: 10,
      traveledM: 100,
    );
    expect(guide.next(progress, _maneuvers), isNull);
  });
}
