import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/economy.dart';

void main() {
  group('catalogue', () {
    test('chaque type a un skin possédé par défaut, unique', () {
      for (final kind in SkinKind.values) {
        final defaults = skinsOfKind(kind).where((s) => s.defaultOwned);
        expect(defaults.length, 1, reason: '$kind doit avoir un seul défaut');
      }
    });

    test('skinById retrouve, ou rend null', () {
      expect(skinById('route.blue')?.name, 'Bleu');
      expect(skinById('inconnu'), isNull);
    });

    test('un skin par défaut est gratuit et possédé', () {
      final d = defaultSkinOf(SkinKind.vehicleBody);
      expect(d.pricePoints, 0);
      expect(d.defaultOwned, isTrue);
    });

    test('tout skin non-défaut est achetable au moins d une façon', () {
      for (final s in kSkinCatalog.where((s) => !s.defaultOwned)) {
        expect(s.buyableWithPoints || s.buyableWithMoney, isTrue,
            reason: '${s.id} doit être achetable en points ou en argent');
      }
    });

    test('toute option argent réel a un productId et un libellé', () {
      for (final s in kSkinCatalog.where((s) => s.buyableWithMoney)) {
        expect(s.productId, isNotNull);
        expect(s.premiumLabel, isNotNull);
      }
    });
  });

  group('porte-monnaie', () {
    const skin = Skin(
      id: 'x',
      kind: SkinKind.vehicleColor,
      name: 'X',
      payload: '#000000',
      pricePoints: 80,
      productId: 'skin.x',
      premiumLabel: '0,99 €',
    );

    test('gagner des points est additif', () {
      const w = Wallet(points: 10);
      expect(w.earnPoints(5).points, 15);
    });

    test('un gain négatif est ignoré', () {
      const w = Wallet(points: 10);
      expect(w.earnPoints(-99).points, 10);
    });

    test('dépenser en points débite et ne passe jamais négatif', () {
      const riche = Wallet(points: 100);
      expect(riche.spendPoints(skin)?.points, 20);

      const pauvre = Wallet(points: 50);
      expect(pauvre.spendPoints(skin), isNull);
      expect(pauvre.canAffordPoints(skin), isFalse);
    });

    test('un skin sans prix en points ne se paie pas en points', () {
      const money = Skin(
        id: 'm',
        kind: SkinKind.vehicleColor,
        name: 'M',
        payload: '#111111',
        productId: 'skin.m',
        premiumLabel: '0,99 €',
      );
      const riche = Wallet(points: 9999);
      expect(money.buyableWithPoints, isFalse);
      expect(riche.canAffordPoints(money), isFalse);
      expect(riche.spendPoints(money), isNull);
    });
  });
}
