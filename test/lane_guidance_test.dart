import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/lane_guidance.dart';

void main() {
  group('décodage des masques', () {
    test('un bit isolé', () {
      expect(decodeLaneMask(8), {LaneArrow.left});
      expect(decodeLaneMask(64), {LaneArrow.right});
    });

    test('masque combiné : gauche + tout droit', () {
      expect(decodeLaneMask(10), {LaneArrow.left, LaneArrow.through});
    });

    test('bits hauts : légère droite + insertion à droite', () {
      // 1056 = 1024 + 32.
      expect(decodeLaneMask(1056), {LaneArrow.slightRight, LaneArrow.mergeToRight});
    });

    test('masque nul : aucune flèche', () {
      expect(decodeLaneMask(0), isEmpty);
    });
  });

  group('parseLanes — exemples vérifiés sur Valhalla', () {
    test('exemple 1 : virage à gauche sur deux voies', () {
      final lanes = parseLanes(jsonDecode('''
        [ {"directions": 8, "active": 8},
          {"directions": 10, "valid": 8} ]'''));
      expect(lanes, hasLength(2));

      expect(lanes[0].arrows, {LaneArrow.left});
      expect(lanes[0].usage, LaneUsage.active);
      expect(lanes[0].serves, {LaneArrow.left});

      expect(lanes[1].arrows, {LaneArrow.left, LaneArrow.through});
      expect(lanes[1].usage, LaneUsage.valid);
      expect(lanes[1].serves, {LaneArrow.left});
    });

    test('exemple 2 : deux voies tout droit inutilisables, une voie à droite',
        () {
      final lanes = parseLanes(jsonDecode('''
        [ {"directions": 2},
          {"directions": 2},
          {"directions": 64, "active": 64} ]'''));
      expect(lanes, hasLength(3));
      expect(lanes[0].usage, LaneUsage.invalid);
      expect(lanes[0].isUsable, isFalse);
      expect(lanes[1].usage, LaneUsage.invalid);
      expect(lanes[2].usage, LaneUsage.active);
      expect(lanes[2].serves, {LaneArrow.right});
    });

    test('exemple 3 : valeur combinée + bits hauts', () {
      final lanes = parseLanes(jsonDecode('''
        [ {"directions": 10, "valid": 8},
          {"directions": 1056} ]'''));
      expect(lanes[0].arrows, {LaneArrow.left, LaneArrow.through});
      expect(lanes[0].usage, LaneUsage.valid);
      expect(lanes[1].arrows, {LaneArrow.slightRight, LaneArrow.mergeToRight});
      expect(lanes[1].usage, LaneUsage.invalid);
    });
  });

  group('robustesse', () {
    test('donnée absente ou mal formée → liste vide, pas d exception', () {
      expect(parseLanes(null), isEmpty);
      expect(parseLanes('pas une liste'), isEmpty);
      expect(parseLanes([42, 'bruit']), isEmpty);
    });

    test('l ordre d affichage couvre toutes les flèches directionnelles', () {
      // Toute flèche décodable doit avoir une place à l'écran, sinon elle
      // disparaîtrait en silence.
      for (final a in LaneArrow.values) {
        expect(laneRenderOrder.contains(a), isTrue, reason: '$a non ordonnée');
      }
    });
  });
}
