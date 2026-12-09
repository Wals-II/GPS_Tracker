import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Marqueur de position, avec cône de direction.
///
/// Anatomie, de l'arrière vers l'avant : cône d'incertitude de cap, halo
/// blanc, disque bleu, liseré blanc. Sans cap connu, le cône disparaît et il
/// ne reste que le disque — un téléphone à l'arrêt ne regarde nulle part, et
/// prétendre le contraire est pire que ne rien dire.
class LocationPuck extends StatelessWidget {
  const LocationPuck({
    super.key,
    this.headingDeg,
    this.headingAccuracyDeg,
    this.size = 22,
  });

  /// Cap de déplacement en degrés depuis le nord. `null` = inconnu.
  final double? headingDeg;

  /// Demi-ouverture du cône. Plus le cap est incertain, plus il s'ouvre.
  final double? headingAccuracyDeg;

  final double size;

  /// Le cône déborde largement du disque : c'est lui qu'on voit du coin de
  /// l'œil, pas le point.
  static const _coneScale = 3.2;

  @override
  Widget build(BuildContext context) {
    final extent = size * _coneScale;

    return SizedBox(
      width: extent,
      height: extent,
      child: CustomPaint(
        painter: _PuckPainter(
          headingDeg: headingDeg,
          halfAngleDeg: (headingAccuracyDeg ?? 22).clamp(10.0, 60.0),
          dotRadius: size / 2,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

class _PuckPainter extends CustomPainter {
  const _PuckPainter({
    required this.headingDeg,
    required this.halfAngleDeg,
    required this.dotRadius,
    required this.color,
  });

  final double? headingDeg;
  final double halfAngleDeg;
  final double dotRadius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final heading = headingDeg;

    if (heading != null) {
      final radius = size.width / 2;
      // -90° : 0° doit pointer vers le haut de l'écran, alors que l'angle
      // zéro d'un canvas pointe vers la droite.
      final start = (heading - halfAngleDeg - 90) * math.pi / 180;
      final sweep = halfAngleDeg * 2 * math.pi / 180;

      final cone = Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: 0.45), color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: center, radius: radius));

      canvas.drawPath(
        Path()
          ..moveTo(center.dx, center.dy)
          ..arcTo(
            Rect.fromCircle(center: center, radius: radius),
            start,
            sweep,
            false,
          )
          ..close(),
        cone,
      );
    }

    // Halo : détache le point d'un fond de carte chargé.
    canvas.drawCircle(
      center,
      dotRadius + 3,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(center, dotRadius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PuckPainter old) =>
      old.headingDeg != headingDeg ||
      old.halfAngleDeg != halfAngleDeg ||
      old.dotRadius != dotRadius ||
      old.color != color;
}
