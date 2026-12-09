import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/app.dart';
import 'package:gps_tracker/core/speed_limit.dart';
import 'package:gps_tracker/features/nav/nav_chrome.dart';
import 'package:gps_tracker/features/nav/speed_limit_controller.dart';
import 'package:gps_tracker/providers.dart';

/// Limitation figée : le vrai contrôleur interroge un serveur.
class _FixedLimit extends SpeedLimitController {
  _FixedLimit(this.value);

  final SpeedLimit? value;

  @override
  SpeedLimit? build() => value;
}

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required double speedMps,
    SpeedLimit? limit,
    double? accuracyM,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          speedLimitProvider.overrideWith(() => _FixedLimit(limit)),
          trackingLastAccuracyProvider.overrideWithValue(accuracyM),
        ],
        child: MaterialApp(
          theme: buildTheme(Brightness.light),
          home: Scaffold(
            body: Center(
              child: SpeedTile(
                speedMps: speedMps,
                fixAt: DateTime.now(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('la vitesse s affiche en km/h arrondis', (tester) async {
    await pump(tester, speedMps: 25);
    expect(find.text('90'), findsOneWidget);
    expect(find.text('km/h'), findsOneWidget);
  });

  testWidgets('sans limitation connue, rien n annonce de limite',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, speedMps: 25);

    // La règle du fichier : ne jamais inventer de limitation.
    expect(find.bySemanticsLabel(RegExp('limitation')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('dépassée')), findsNothing);
    handle.dispose();
  });

  testWidgets('sous la limite, la limitation est annoncée sans dépassement',
      (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, speedMps: 11, limit: const SpeedLimit(kmh: 50));

    expect(find.bySemanticsLabel(RegExp('limitation 50')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('dépassée')), findsNothing);
    handle.dispose();
  });

  testWidgets('au-delà de la limite, le dépassement est dit', (tester) async {
    final handle = tester.ensureSemantics();
    await pump(tester, speedMps: 25, limit: const SpeedLimit(kmh: 50));

    expect(find.bySemanticsLabel(RegExp('dépassée')), findsOneWidget);
    handle.dispose();
  });

  testWidgets('une position imprécise se voit à l écran', (tester) async {
    // Sans ça, un pointeur qui saute passe pour une panne de l application.
    await pump(tester, speedMps: 10, accuracyM: 120);
    expect(find.text('position imprécise'), findsOneWidget);
  });

  testWidgets('un bon signal n affiche aucun avertissement', (tester) async {
    await pump(tester, speedMps: 10, accuracyM: 6);
    expect(find.text('position imprécise'), findsNothing);
    expect(find.text('signal moyen'), findsNothing);
  });
}
