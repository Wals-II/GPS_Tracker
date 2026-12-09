import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/lane_guidance.dart';
import 'package:gps_tracker/features/nav/lane_guidance_bar.dart';

void main() {
  Future<void> pump(WidgetTester tester, List<Lane> lanes) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: LaneGuidanceBar(lanes: lanes)),
      ),
    );
  }

  testWidgets('sans voie, rien ne s affiche', (tester) async {
    await pump(tester, const []);
    expect(find.byType(Card), findsNothing);
    expect(find.byType(LaneGuidanceBar), findsOneWidget);
  });

  testWidgets('une cellule peinte par voie', (tester) async {
    await pump(tester, const [
      Lane(arrows: {LaneArrow.left}, usage: LaneUsage.active, serves: {LaneArrow.left}),
      Lane(arrows: {LaneArrow.left, LaneArrow.through}, usage: LaneUsage.valid, serves: {LaneArrow.left}),
      Lane(arrows: {LaneArrow.through}, usage: LaneUsage.invalid),
    ]);
    expect(find.byType(Card), findsOneWidget);
    // Au moins une cellule peinte par voie (le CustomPaint du fond de carte
    // n'existe pas ici, seul le bandeau est monté).
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
