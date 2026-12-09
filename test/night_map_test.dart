import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/map_tiles.dart';

void main() {
  group('choix du fond de carte', () {
    test('sombre la nuit, clair minimaliste (Positron) le jour', () {
      // Positron, pas Bright : une carte classique (Apple/Waze) ne colore pas
      // les routes — axes blancs, contour gris, rues gris clair. Lu dans le
      // JSON du style, pas supposé.
      expect(mapStyleUrl(dark: true), kDarkStyleUrl);
      expect(mapStyleUrl(dark: false), kPositronStyleUrl);
    });

    test('les deux styles viennent du même fournisseur sans clé', () {
      // Même hôte : mêmes conditions d'usage (gratuit, sans clé). Une URL d'un
      // autre fournisseur exigerait une clé et casserait en production.
      expect(kDarkStyleUrl, startsWith('https://tiles.openfreemap.org/'));
      expect(kPositronStyleUrl, startsWith('https://tiles.openfreemap.org/'));
      // Preuve « même fournisseur » : le style de jour est servi par le MÊME
      // hôte que l'ancien Liberty. On change de style, pas de fournisseur —
      // donc l'économie de process vient du style, pas de l'hôte.
      expect(
        Uri.parse(kPositronStyleUrl).host,
        Uri.parse(kLibertyStyleUrl).host,
      );
    });
  });
}
