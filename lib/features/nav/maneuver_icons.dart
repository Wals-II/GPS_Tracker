import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../../core/maneuver_type.dart';

/// Icône de manœuvre, choisie sur le type et non sur le texte.
///
/// Certaines manœuvres n'ont pas d'équivalent Material honnête — les onze
/// variantes de rond-point se réduisent à une seule flèche, qui ne dit pas
/// la sortie. On affiche alors le numéro de sortie par-dessus plutôt que
/// d'inventer une icône qui mentirait.
IconData iconForManeuver(ManeuverType type) => switch (type) {
      ManeuverType.start => Icons.my_location,
      ManeuverType.destination => Icons.flag,
      ManeuverType.continueStraight => Icons.straight,
      ManeuverType.slightLeft => Icons.turn_slight_left,
      ManeuverType.left => Icons.turn_left,
      ManeuverType.sharpLeft => Icons.turn_sharp_left,
      ManeuverType.uTurnLeft => Icons.u_turn_left,
      ManeuverType.slightRight => Icons.turn_slight_right,
      ManeuverType.right => Icons.turn_right,
      ManeuverType.sharpRight => Icons.turn_sharp_right,
      ManeuverType.uTurnRight => Icons.u_turn_right,
      ManeuverType.keepLeft => Icons.fork_left,
      ManeuverType.keepRight => Icons.fork_right,
      ManeuverType.keepStraight => Icons.straight,
      ManeuverType.rampLeft => Icons.ramp_left,
      ManeuverType.rampRight => Icons.ramp_right,
      ManeuverType.rampStraight => Icons.straight,
      ManeuverType.exitLeft => Icons.ramp_left,
      ManeuverType.exitRight => Icons.ramp_right,
      ManeuverType.mergeLeft => Icons.merge,
      ManeuverType.mergeRight => Icons.merge,
      ManeuverType.merge => Icons.merge,
      // Material n'a pas de rond-point directionnel : cette flèche ne dit
      // pas quelle sortie prendre, le texte de l'instruction si.
      ManeuverType.roundaboutEnter => Icons.roundabout_left,
      ManeuverType.roundaboutExit => Icons.roundabout_right,
      ManeuverType.ferryEnter => Icons.directions_boat,
      ManeuverType.ferryExit => Icons.directions_boat_filled,
      ManeuverType.transit => Icons.directions_transit,
      ManeuverType.stairs => Icons.stairs,
      ManeuverType.elevator => Icons.elevator,
      ManeuverType.building => Icons.meeting_room,
      ManeuverType.none => Icons.navigation,
    };

/// Glyphe de manœuvre : un rond-point est dessiné à son angle réel, tout le
/// reste garde l'icône Material.
///
/// Pourquoi un dessin et pas une icône : Material ne connaît que deux
/// ronds-points figés, qui affichaient une sortie à gauche pour une sortie
/// qui partait à droite. [roundaboutAngleDeg] — mesuré sur le tracé — fait
/// pivoter la flèche de sortie vers la vraie branche ; absent, on retombe sur
/// l'icône générique plutôt que d'inventer une direction.
Widget maneuverGlyph(
  ManeuverType type, {
  double? roundaboutAngleDeg,
  required double size,
  required Color color,
}) {
  final isRoundabout =
      type == ManeuverType.roundaboutEnter || type == ManeuverType.roundaboutExit;
  if (isRoundabout && roundaboutAngleDeg != null) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RoundaboutPainter(roundaboutAngleDeg, color),
      ),
    );
  }
  return Icon(iconForManeuver(type), size: size, color: color);
}

/// Dessine un rond-point vu de dessus : l'anneau, la branche d'entrée en bas,
/// et la flèche de sortie pivotée à l'angle mesuré.
///
/// L'entrée est toujours en bas — c'est d'où l'on arrive — et l'angle se
/// compte depuis le haut dans le sens horaire, si bien qu'une sortie à droite
/// pointe à droite. C'est la lecture immédiate d'un conducteur, pas une
/// convention à apprendre.
class _RoundaboutPainter extends CustomPainter {
  const _RoundaboutPainter(this.exitAngleDeg, this.color);

  final double exitAngleDeg;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.09;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide * 0.26;

    final line = Paint()
      ..color = color
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // L'anneau.
    canvas.drawCircle(center, radius, line);

    // Branche d'entrée : du bas de l'icône jusqu'au bord de l'anneau.
    final entryStart = Offset(center.dx, size.height - stroke);
    final entryEnd = Offset(center.dx, center.dy + radius);
    canvas.drawLine(entryStart, entryEnd, line);

    // Flèche de sortie : depuis le bord de l'anneau, dans la direction
    // mesurée. 0° = tout droit (vers le haut), positif vers la droite.
    final a = (exitAngleDeg - 90) * math.pi / 180; // -90 : 0° pointe en haut
    final dir = Offset(math.cos(a), math.sin(a));
    final exitStart = center + dir * radius;
    final exitEnd = center + dir * (size.shortestSide * 0.48);
    canvas.drawLine(exitStart, exitEnd, line);

    // Pointe de flèche.
    final head = size.shortestSide * 0.14;
    final left = a + 2.6; // ±150° autour de la direction
    final right = a - 2.6;
    canvas.drawLine(exitEnd,
        exitEnd + Offset(math.cos(left), math.sin(left)) * head, line);
    canvas.drawLine(exitEnd,
        exitEnd + Offset(math.cos(right), math.sin(right)) * head, line);
  }

  @override
  bool shouldRepaint(_RoundaboutPainter old) =>
      old.exitAngleDeg != exitAngleDeg || old.color != color;
}
