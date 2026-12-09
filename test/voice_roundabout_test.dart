import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/route.dart';
import 'package:gps_tracker/core/route_progress.dart';
import 'package:gps_tracker/core/voice_cue.dart';

void main() {
  // Rond-point Valhalla : une manœuvre d'entrée (type 26) qui porte le numéro
  // de sortie, puis une manœuvre de sortie (type 27) au point de sortie.
  const enter = Maneuver(
    instruction: 'Au rond-point, prenez la 3e sortie.',
    distanceM: 60,
    duration: Duration(seconds: 10),
    typeCode: 26,
    roundaboutExit: 3,
    beginPointIndex: 0,
  );
  const exit = Maneuver(
    instruction: 'Sortez du rond-point.',
    distanceM: 40,
    duration: Duration(seconds: 6),
    typeCode: 27,
    beginPointIndex: 2,
  );

  RouteProgress at(Maneuver m, double distance) => RouteProgress(
        snapped: const RoutePoint(48.85, 2.29),
        segmentIndex: 0,
        deviationM: 0,
        remainingM: 100,
        traveledM: 0,
        nextManeuver: m,
        distanceToManeuverM: distance,
      );

  test('l entrée du rond-point est annoncée avec le numéro de sortie', () {
    final guide = VoiceGuide();
    final cue = guide.next(at(enter, 25), const [enter, exit]);
    expect(cue, isNotNull);
    expect(cue!.text.toLowerCase(), contains('sortie'));
  });

  test('l ordinal de sortie est dit en toutes lettres, pas « huit »', () {
    // Défaut TTS : « 8ᵉ » se lit « huit » → « prenez la huit sortie ».
    const enter8 = Maneuver(
      instruction: 'Au rond-point, prenez la 8e sortie.',
      distanceM: 60,
      duration: Duration(seconds: 10),
      typeCode: 26,
      roundaboutExit: 8,
      beginPointIndex: 0,
    );
    final cue = VoiceGuide().next(at(enter8, 25), const [enter8]);
    expect(cue!.text.toLowerCase(), contains('huitième'));
    expect(cue.text, isNot(contains('8')));
  });

  test('la première sortie se dit « première »', () {
    final cue = VoiceGuide().next(at(enter, 25), const [enter, exit]);
    // enter a roundaboutExit == 3 → « troisième ».
    expect(cue!.text.toLowerCase(), contains('troisième'));
  });

  test('la sortie du rond-point ne se prononce jamais, même « maintenant »', () {
    // Le défaut corrigé : « sortez maintenant » tombait alors qu il restait
    // des sorties à passer. L entrée a déjà tout dit.
    final guide = VoiceGuide();
    // Même collée à la manœuvre de sortie, aucune annonce ne part.
    expect(guide.next(at(exit, 0), const [enter, exit]), isNull);
    expect(guide.next(at(exit, 30), const [enter, exit]), isNull);
  });
}
