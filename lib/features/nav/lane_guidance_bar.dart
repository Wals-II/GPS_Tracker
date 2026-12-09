import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/lane_guidance.dart';

/// Bandeau de voies, sous la carte de manœuvre.
///
/// Sur une approche à plusieurs voies, il montre les flèches de chaque voie et
/// met en avant celle(s) à prendre. La lecture se fait au contraste, comme
/// chez Waze : voie à prendre en blanc franc, voie inutilisable grisée. Pas
/// d'interaction — c'est de l'information, pas un bouton.
///
/// Invisible quand la manœuvre n'a pas de voies renseignées, ce qui est le cas
/// le plus fréquent hors grands axes : mieux vaut rien qu'un bandeau vide.
class LaneGuidanceBar extends StatelessWidget {
  const LaneGuidanceBar({super.key, required this.lanes});

  final List<Lane> lanes;

  @override
  Widget build(BuildContext context) {
    if (lanes.isEmpty) return const SizedBox.shrink();

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      // Navy foncé fixe : lisible de jour comme de nuit, indépendant du thème
      // pour que la voie à prendre ressorte toujours pareil.
      color: const Color(0xFF1F2B3A),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
        child: LaneStrip(lanes: lanes),
      ),
    );
  }
}

/// La seule rangée de voies, sans fond ni carte — à poser dans un conteneur
/// existant, par exemple sous le texte de la carte de manœuvre.
class LaneStrip extends StatelessWidget {
  const LaneStrip({super.key, required this.lanes, this.color});

  final List<Lane> lanes;

  /// Couleur des flèches valides. Blanc par défaut (fond sombre) ; à adapter
  /// quand le strip est posé sur un fond clair.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (lanes.isEmpty) return const SizedBox.shrink();
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final lane in lanes) _LaneCell(lane: lane, brightColor: color),
      ],
    );
  }
}

class _LaneCell extends StatelessWidget {
  const _LaneCell({required this.lane, this.brightColor});

  final Lane lane;
  final Color? brightColor;

  @override
  Widget build(BuildContext context) {
    final active = lane.usage == LaneUsage.active;
    final bright = brightColor ?? Colors.white;
    return Container(
      width: 30,
      height: 34,
      margin: const EdgeInsets.symmetric(horizontal: 1),
      decoration: BoxDecoration(
        // La meilleure voie reçoit un fond adouci, à la façon de Google : le
        // regard s'y pose sans avoir à lire.
        color: active ? bright.withValues(alpha: 0.16) : null,
        borderRadius: BorderRadius.circular(6),
      ),
      child: CustomPaint(painter: _LaneCellPainter(lane, bright)),
    );
  }
}

/// Dessine les flèches d'une voie.
///
/// Toutes les flèches physiquement peintes sur la voie sont tracées ; celles
/// qui mènent à la manœuvre ([Lane.serves]) ressortent en blanc, les autres
/// s'effacent. Une voie inutilisable est entièrement grisée.
class _LaneCellPainter extends CustomPainter {
  const _LaneCellPainter(this.lane, this._bright);

  final Lane lane;

  final Color _bright;
  static const _dim = Color(0xFF8598A8);

  @override
  void paint(Canvas canvas, Size size) {
    // Ordre géométrique, pas l'ordre des bits : une voie « tout droit + droite »
    // doit montrer ses deux flèches côte à côte dans le bon sens.
    final arrows = [
      for (final a in laneRenderOrder)
        if (lane.arrows.contains(a)) a,
    ];
    if (arrows.isEmpty) return;

    for (final arrow in arrows) {
      final lit = lane.isUsable && (lane.serves.contains(arrow) ||
          // Une voie utilisable sans direction « servante » explicite (rare)
          // s'affiche quand même allumée : elle mène bien à la manœuvre.
          lane.serves.isEmpty);
      _drawArrow(canvas, size, arrow, lit ? _bright : _dim);
    }
  }

  void _drawArrow(Canvas canvas, Size size, LaneArrow arrow, Color color) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    // Pivot en bas au centre : la voie part d'où l'on est.
    final pivot = Offset(size.width / 2, size.height - 6);
    final len = size.height * 0.62;
    final a = (_angleDeg(arrow) - 90) * math.pi / 180; // -90 : 0° pointe en haut
    final dir = Offset(math.cos(a), math.sin(a));
    final tip = pivot + dir * len;

    canvas.drawLine(pivot, tip, paint);

    // Pointe de flèche.
    const head = 6.0;
    final left = a + 2.5;
    final right = a - 2.5;
    canvas.drawLine(
        tip, tip + Offset(math.cos(left), math.sin(left)) * head, paint);
    canvas.drawLine(
        tip, tip + Offset(math.cos(right), math.sin(right)) * head, paint);
  }

  /// Angle de la flèche, en degrés depuis le haut, **positif vers la droite**.
  double _angleDeg(LaneArrow arrow) => switch (arrow) {
        LaneArrow.sharpLeft => -100,
        LaneArrow.left => -62,
        LaneArrow.slightLeft => -32,
        LaneArrow.mergeToLeft => -20,
        LaneArrow.through => 0,
        LaneArrow.none => 0,
        LaneArrow.mergeToRight => 20,
        LaneArrow.slightRight => 32,
        LaneArrow.right => 62,
        LaneArrow.sharpRight => 100,
        LaneArrow.reverse => 160,
      };

  @override
  bool shouldRepaint(_LaneCellPainter old) =>
      old._bright != _bright ||
      old.lane.arrows != lane.arrows ||
      old.lane.usage != lane.usage ||
      old.lane.serves != lane.serves;
}
