// Rend les écrans hors carte en PNG déterministes.
//
//   flutter test --update-goldens test/golden      # (re)génère les images
//   flutter test test/golden                       # détecte les régressions
//
// Les images produites dans test/golden/goldens/ sont lisibles directement :
// c'est le seul moyen de constater à quoi ressemble l'UI sans lancer l'app.
//
// La carte est volontairement exclue : ses tuiles viennent du réseau, donc
// le rendu ne serait pas reproductible.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/app.dart';
import 'package:gps_tracker/core/location_state.dart';
import 'package:gps_tracker/features/onboarding/rationale_screen.dart';
import 'package:gps_tracker/features/settings/settings_screen.dart';

Widget _host(Widget child) => ProviderScope(
      child: MaterialApp(
        // Le bandeau « DEBUG » polluerait chaque image.
        debugShowCheckedModeBanner: false,
        // Le thème réel de l'app, pas une copie : sinon les images ne
        // témoignent de rien.
        theme: buildTheme(Brightness.light).copyWith(
          textTheme: buildTheme(Brightness.light)
              .textTheme
              .apply(fontFamily: 'Roboto'),
        ),
        home: child,
      ),
    );

void main() {
  // Taille de téléphone, stable d'une machine à l'autre.
  const surface = Size(390, 844);

  Future<void> shoot(
    WidgetTester tester,
    String name,
    Widget child,
  ) async {
    await tester.binding.setSurfaceSize(surface);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_host(child));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  group('écran d explication des permissions', () {
    for (final status in [
      LocationStatus.notOptedIn,
      LocationStatus.denied,
      LocationStatus.deniedForever,
    ]) {
      testWidgets(status.name, (tester) async {
        await shoot(
          tester,
          'rationale_${status.name}',
          Scaffold(
            body: RationaleView(
              status: status,
              onEnable: () {},
              onOpenSettings: () {},
            ),
          ),
        );
      });
    }
  });

  testWidgets('écran réglages', (tester) async {
    await shoot(tester, 'settings', const SettingsScreen());
  });
}
