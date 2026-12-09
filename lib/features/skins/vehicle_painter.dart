import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:gps_tracker/core/economy.dart' show bodyHasSprite;

/// Convertit une couleur `#RRGGBB` en [Color].
Color hexColor(String hex) {
  final clean = hex.replaceAll('#', '');
  return Color(int.parse('FF$clean', radix: 16));
}

/// Couleurs de sprite disponibles et leur ancre RVB.
const Map<String, Color> _kSpriteAnchors = {
  'black': Color(0xFF2B2F36),
  'blue': Color(0xFF1E88E5),
  'green': Color(0xFF2EA84F),
  'red': Color(0xFFE53935),
  'yellow': Color(0xFFE8B923),
};

/// Associe n'importe quelle couleur `#RRGGBB` à la couleur de sprite la plus
/// proche (distance euclidienne RVB vers les ancres disponibles).
String nearestSpriteColor(String colorHex) {
  final c = hexColor(colorHex);
  var best = 'black';
  var bestDist = double.infinity;
  for (final e in _kSpriteAnchors.entries) {
    final a = e.value;
    final dr = (c.r - a.r) * 255;
    final dg = (c.g - a.g) * 255;
    final db = (c.b - a.b) * 255;
    final dist = dr * dr + dg * dg + db * db;
    if (dist < bestDist) {
      bestDist = dist;
      best = e.key;
    }
  }
  return best;
}

/// Chemin de l'asset sprite pour un modèle et une couleur demandés.
String _spriteAsset(String body, String colorHex) =>
    'assets/vehicles/${body}_${nearestSpriteColor(colorHex)}.png';

/// Dessine le néon de sol (ellipse floue) derrière le véhicule.
/// 'off' = rien ; '#RRGGBB' = lueur colorée ; 'rainbow' = multicolore.
void _drawUnderglow(Canvas canvas, Size size, String underglow) {
  if (underglow == 'off') return;
  final rect = Rect.fromCenter(
    center: Offset(size.width / 2, size.height / 2),
    width: size.width * 0.88,
    height: size.height * 0.94,
  );
  final paint = Paint()
    ..maskFilter = MaskFilter.blur(BlurStyle.normal, size.width * 0.07);
  if (underglow == 'rainbow') {
    paint.shader = const SweepGradient(colors: [
      Color(0xFFFF0040),
      Color(0xFFFF9900),
      Color(0xFFFFEE00),
      Color(0xFF00CC55),
      Color(0xFF00A3FF),
      Color(0xFF8A2BE2),
      Color(0xFFFF0040),
    ]).createShader(rect);
  } else {
    paint.color = hexColor(underglow).withValues(alpha: 0.85);
  }
  canvas.drawOval(rect, paint);
}

/// Dessine l'accessoire posé PAR-DESSUS un sprite : uniquement 'beacon'
/// (gyrophare rouge + bleu) et 'flag' (mât arrière + emoji drapeau).
/// Les autres accessoires ne s'appliquent pas aux sprites (art déjà cuit).
void _paintSpriteAccessory(
    Canvas canvas, Size size, String topper, String flagCountry) {
  final cx = size.width / 2;
  final cy = size.height / 2;
  final s = size.shortestSide;

  if (topper == 'beacon') {
    // Rampe lumineuse sur le toit (centre du véhicule).
    final w = s * 0.24;
    final h = s * 0.1;
    final bar = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, cy), width: w, height: h),
      Radius.circular(s * 0.025),
    );
    canvas.drawRRect(bar, Paint()..color = const Color(0xFF2A2A2C));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(cx - w * 0.25, cy), width: w * 0.42, height: h * 0.8),
          Radius.circular(s * 0.02)),
      Paint()..color = const Color(0xFFFF2A2A),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(cx + w * 0.25, cy), width: w * 0.42, height: h * 0.8),
          Radius.circular(s * 0.02)),
      Paint()..color = const Color(0xFF2A6CFF),
    );
  } else if (topper == 'flag') {
    // Mât à l'arrière (bas) + emoji drapeau.
    final poleTop = Offset(cx, cy + size.height * 0.16);
    final poleBottom = Offset(cx, cy + size.height * 0.4);
    canvas.drawLine(
      poleBottom,
      poleTop,
      Paint()
        ..color = const Color(0xFF8A8A8C)
        ..strokeWidth = s * 0.03
        ..strokeCap = StrokeCap.round,
    );
    final emoji = flagEmoji(flagCountry);
    if (emoji.isEmpty) return;
    final tp = TextPainter(
      text: TextSpan(text: emoji, style: TextStyle(fontSize: s * 0.22)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(poleTop.dx + s * 0.01, poleTop.dy - tp.height / 2));
  }
}

/// Convertit un code pays ISO-3166 alpha-2 (ex. 'FR') en emoji drapeau,
/// en combinant les deux symboles indicateurs régionaux.
String flagEmoji(String iso) {
  final up = iso.trim().toUpperCase();
  if (up.length != 2) return '';
  final a = up.codeUnitAt(0);
  final b = up.codeUnitAt(1);
  if (a < 0x41 || a > 0x5A || b < 0x41 || b > 0x5A) return '';
  return String.fromCharCodes([0x1F1E6 + (a - 0x41), 0x1F1E6 + (b - 0x41)]);
}

/// Dessine un véhicule vu de dessus, réaliste et reconnaissable d'un coup
/// d'œil, à partir de plusieurs éléments : forme de carrosserie, style de
/// roues, couleur de carrosserie, couleur de jante, néon de sol et accessoire.
///
/// Rendu purement vectoriel (aucun asset, aucun package externe). Le même
/// painter sert à l'aperçu garage et à la génération d'un marqueur de carte
/// via [renderVehiclePng].
class VehiclePainter extends CustomPainter {
  VehiclePainter({
    required this.body,
    required this.wheel,
    required this.color,
    Color? wheelColor,
    this.underglow = 'off',
    this.topper = 'none',
    this.flagCountry = 'FR',
  }) : wheelColor = wheelColor ?? const Color(0xFFC9CED6);

  /// arrow, dot, citadine, berline, suv, sport, moto, motocross,
  /// pickup, camion, bus, limo, kart, monstertruck, tank, ufo, boat, plane
  final String body;

  /// standard, sport, offroad, neon, chrome, star, split
  final String wheel;

  /// Couleur de carrosserie.
  final Color color;

  /// Couleur de jante (remplissage du centre de chaque roue).
  final Color wheelColor;

  /// Néon de sol : 'off' | '#RRGGBB' | 'rainbow'.
  final String underglow;

  /// Accessoire : 'none' | 'spoiler' | 'rack' | 'beacon' | 'flag'.
  final String topper;

  /// Pays du drapeau (ISO-3166 alpha-2) utilisé quand topper == 'flag'.
  final String flagCountry;

  // Teintes réutilisées.
  static const Color _tire = Color(0xFF1C1C1E);
  static const Color _glass = Color(0xFF243441);
  static const Color _head = Color(0xFFFFF6D5);
  static const Color _tail = Color(0xFFE03131);

  @override
  void paint(Canvas canvas, Size size) {
    _paintUnderglow(canvas, size);

    final cx = size.width / 2;
    final cy = size.height / 2;

    // Carrosseries sans roues (traitées entièrement à part).
    switch (body) {
      case 'arrow':
        _paintArrow(canvas, size);
        return;
      case 'dot':
        _paintDot(canvas, size);
        return;
      case 'ufo':
        _paintUfo(canvas, size);
        return;
      case 'boat':
        _paintBoat(canvas, size);
        return;
      case 'plane':
        _paintPlane(canvas, size);
        return;
      case 'tank':
        _paintTank(canvas, size);
        return;
    }

    final isMoto = body == 'moto' || body == 'motocross';

    // Demi-dimensions de la carrosserie selon le type.
    late double bw;
    late double bh;
    switch (body) {
      case 'citadine':
        bw = size.width * 0.27;
        bh = size.height * 0.34;
        break;
      case 'berline':
        bw = size.width * 0.26;
        bh = size.height * 0.44;
        break;
      case 'suv':
        bw = size.width * 0.31;
        bh = size.height * 0.42;
        break;
      case 'sport':
        bw = size.width * 0.31;
        bh = size.height * 0.43;
        break;
      case 'pickup':
        bw = size.width * 0.28;
        bh = size.height * 0.44;
        break;
      case 'camion':
        bw = size.width * 0.29;
        bh = size.height * 0.47;
        break;
      case 'bus':
        bw = size.width * 0.28;
        bh = size.height * 0.47;
        break;
      case 'limo':
        bw = size.width * 0.24;
        bh = size.height * 0.48;
        break;
      case 'kart':
        bw = size.width * 0.15;
        bh = size.height * 0.26;
        break;
      case 'monstertruck':
        bw = size.width * 0.22;
        bh = size.height * 0.30;
        break;
      case 'moto':
      case 'motocross':
        bw = size.width * 0.10;
        bh = size.height * 0.40;
        break;
      default:
        bw = size.width * 0.27;
        bh = size.height * 0.42;
    }

    // Réglages des roues selon le véhicule.
    double sizeScale = 1.0;
    double cornerX = 0.84;
    double cornerY = 0.64;
    bool forceKnobby = false;
    if (body == 'monstertruck') {
      sizeScale = 1.7;
      cornerX = 1.15;
      cornerY = 0.7;
      forceKnobby = true;
    } else if (body == 'kart') {
      cornerX = 1.55;
      cornerY = 0.78;
      sizeScale = 0.9;
    }

    // Les roues passent sous la carrosserie.
    _paintWheels(canvas, cx, cy, bw, bh, isMoto,
        sizeScale: sizeScale,
        cornerX: cornerX,
        cornerY: cornerY,
        forceKnobby: forceKnobby);

    // Carrosserie.
    switch (body) {
      case 'pickup':
        _paintPickup(canvas, cx, cy, bw, bh);
        break;
      case 'camion':
        _paintCamion(canvas, cx, cy, bw, bh);
        break;
      case 'bus':
        _paintBus(canvas, cx, cy, bw, bh);
        break;
      case 'limo':
        _paintLimo(canvas, cx, cy, bw, bh);
        break;
      case 'kart':
        _paintKart(canvas, cx, cy, bw, bh);
        break;
      case 'monstertruck':
        _paintMonster(canvas, cx, cy, bw, bh);
        break;
      case 'moto':
      case 'motocross':
        _paintMoto(canvas, cx, cy, bw, bh);
        break;
      default:
        _paintCar(canvas, cx, cy, bw, bh);
    }

    _paintTopper(canvas, cx, cy, bw, bh);
  }

  // ---------------------------------------------------------------------------
  // Néon de sol
  // ---------------------------------------------------------------------------

  void _paintUnderglow(Canvas canvas, Size size) =>
      _drawUnderglow(canvas, size, underglow);

  // ---------------------------------------------------------------------------
  // Carrosseries sans roues
  // ---------------------------------------------------------------------------

  /// Chevron de navigation simple, pointant vers le haut.
  void _paintArrow(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final path = Path()
      ..moveTo(cx, size.height * 0.12)
      ..lineTo(size.width * 0.84, size.height * 0.84)
      ..lineTo(cx, size.height * 0.66)
      ..lineTo(size.width * 0.16, size.height * 0.84)
      ..close();
    _drawShadow(canvas, path);
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(path, _outline(size.width * 0.02));
  }

  /// Point plein avec une encoche de direction vers le haut.
  void _paintDot(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = size.width * 0.30;
    _drawShadow(canvas,
        Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r)));
    canvas.drawCircle(Offset(cx, cy), r, Paint()..color = color);
    canvas.drawCircle(Offset(cx, cy), r, _outline(size.width * 0.02));
    final notch = Path()
      ..moveTo(cx - r * 0.35, cy - r * 0.45)
      ..lineTo(cx, cy - r * 0.95)
      ..lineTo(cx + r * 0.35, cy - r * 0.45)
      ..close();
    canvas.drawPath(notch, Paint()..color = Colors.white.withValues(alpha: 0.9));
  }

  /// Soucoupe volante : disque métallique + dôme vitré + feux périphériques.
  void _paintUfo(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final disc = Rect.fromCenter(
        center: Offset(cx, cy), width: size.width * 0.82, height: size.height * 0.52);
    _drawShadow(canvas, Path()..addOval(disc));
    // Dégradé métallique.
    canvas.drawOval(
      disc,
      Paint()
        ..shader = RadialGradient(
          colors: [_lighten(color, 0.35), color, _shade(color, 0.55)],
          stops: const [0.0, 0.6, 1.0],
        ).createShader(disc),
    );
    canvas.drawOval(disc, _outline(size.width * 0.02));

    // Feux périphériques alternés.
    for (var i = 0; i < 10; i++) {
      final a = i * math.pi / 5;
      final on = i.isEven;
      canvas.drawCircle(
        Offset(cx + math.cos(a) * size.width * 0.35,
            cy + math.sin(a) * size.height * 0.22),
        size.width * 0.018,
        Paint()..color = on ? const Color(0xFFFFE066) : const Color(0xFF66E0FF),
      );
    }

    // Dôme vitré.
    final dome = Rect.fromCenter(
        center: Offset(cx, cy - size.height * 0.04),
        width: size.width * 0.38,
        height: size.height * 0.32);
    canvas.drawOval(
      dome,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFFCFEBFF), Color(0xFF2E6AA0)],
        ).createShader(dome),
    );
    canvas.drawOval(dome, _outline(size.width * 0.012));
  }

  /// Bateau : coque de hors-bord, proue pointue, cockpit, moteur, sillage.
  void _paintBoat(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final hull = Path()
      ..moveTo(cx, size.height * 0.08)
      ..cubicTo(size.width * 0.74, size.height * 0.22, size.width * 0.82,
          size.height * 0.55, size.width * 0.74, size.height * 0.8)
      ..lineTo(size.width * 0.26, size.height * 0.8)
      ..cubicTo(size.width * 0.18, size.height * 0.55, size.width * 0.26,
          size.height * 0.22, cx, size.height * 0.08)
      ..close();

    // Sillage (derrière, sous la poupe).
    final wake = Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.025
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cx - size.width * 0.12, size.height * 0.84),
        Offset(cx - size.width * 0.2, size.height * 0.97), wake);
    canvas.drawLine(Offset(cx + size.width * 0.12, size.height * 0.84),
        Offset(cx + size.width * 0.2, size.height * 0.97), wake);

    _drawShadow(canvas, hull);
    canvas.drawPath(hull, Paint()..color = color);
    canvas.drawPath(hull, _outline(size.width * 0.02));

    // Pare-brise de cockpit.
    final wind = Path()
      ..moveTo(cx - size.width * 0.1, size.height * 0.42)
      ..lineTo(cx + size.width * 0.1, size.height * 0.42)
      ..lineTo(cx + size.width * 0.13, size.height * 0.52)
      ..lineTo(cx - size.width * 0.13, size.height * 0.52)
      ..close();
    canvas.drawPath(wind, Paint()..color = _glass);
    // Sièges.
    final seat = Paint()..color = _shade(color, 0.45);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(cx, size.height * 0.62),
                width: size.width * 0.22,
                height: size.height * 0.12),
            Radius.circular(size.width * 0.02)),
        seat);
    // Moteur hors-bord à la poupe.
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(cx, size.height * 0.84),
                width: size.width * 0.14,
                height: size.height * 0.1),
            Radius.circular(size.width * 0.02)),
        Paint()..color = _shade(color, 0.35));
  }

  /// Avion : fuselage + ailes en flèche + empennage + verrière.
  void _paintPlane(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final light = _lighten(color, 0.12);

    // Ailes principales en flèche.
    final wings = Path()
      ..moveTo(cx - size.width * 0.06, cy - size.height * 0.02)
      ..lineTo(cx + size.width * 0.06, cy - size.height * 0.02)
      ..lineTo(size.width * 0.95, cy + size.height * 0.18)
      ..lineTo(size.width * 0.95, cy + size.height * 0.24)
      ..lineTo(cx + size.width * 0.05, cy + size.height * 0.12)
      ..lineTo(cx - size.width * 0.05, cy + size.height * 0.12)
      ..lineTo(size.width * 0.05, cy + size.height * 0.24)
      ..lineTo(size.width * 0.05, cy + size.height * 0.18)
      ..close();
    // Empennage horizontal.
    final tail = Path()
      ..moveTo(cx - size.width * 0.04, size.height * 0.76)
      ..lineTo(cx + size.width * 0.04, size.height * 0.76)
      ..lineTo(size.width * 0.72, size.height * 0.92)
      ..lineTo(size.width * 0.72, size.height * 0.95)
      ..lineTo(cx + size.width * 0.04, size.height * 0.88)
      ..lineTo(cx - size.width * 0.04, size.height * 0.88)
      ..lineTo(size.width * 0.28, size.height * 0.95)
      ..lineTo(size.width * 0.28, size.height * 0.92)
      ..close();

    _drawShadow(canvas, wings);
    canvas.drawPath(wings, Paint()..color = light);
    canvas.drawPath(tail, Paint()..color = light);

    // Fuselage avec nez arrondi (gros rayon à l'avant).
    final fus = Rect.fromCenter(
        center: Offset(cx, cy), width: size.width * 0.18, height: size.height * 0.84);
    final fusRR = RRect.fromRectAndCorners(
      fus,
      topLeft: Radius.circular(size.width * 0.09),
      topRight: Radius.circular(size.width * 0.09),
      bottomLeft: Radius.circular(size.width * 0.03),
      bottomRight: Radius.circular(size.width * 0.03),
    );
    canvas.drawRRect(fusRR, Paint()..color = color);
    canvas.drawRRect(fusRR, _outline(size.width * 0.018));

    // Dérive (fin) sombre à l'arrière.
    final fin = Path()
      ..moveTo(cx, size.height * 0.72)
      ..lineTo(cx + size.width * 0.05, size.height * 0.9)
      ..lineTo(cx - size.width * 0.05, size.height * 0.9)
      ..close();
    canvas.drawPath(fin, Paint()..color = _shade(color, 0.6));

    // Verrière.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(cx, size.height * 0.24),
              width: size.width * 0.1,
              height: size.height * 0.14),
          Radius.circular(size.width * 0.04)),
      Paint()..color = _glass,
    );
  }

  /// Char : coque + chenilles + tourelle pivotante + canon vers le haut.
  /// Ignore le paramètre de roue (toujours des chenilles).
  void _paintTank(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;
    final bw = size.width * 0.17;
    final bh = size.height * 0.4;

    // Chenilles latérales.
    for (final sign in [-1, 1]) {
      final tr = RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(cx + sign * bw * 1.3, cy),
            width: bw * 0.78,
            height: bh * 2.1),
        Radius.circular(bw * 0.2),
      );
      _drawShadow(canvas, Path()..addRRect(tr));
      canvas.drawRRect(tr, Paint()..color = _tire);
      final link = Paint()
        ..color = const Color(0xFF3A3A3C)
        ..strokeWidth = bw * 0.12;
      for (var y = -bh * 0.95; y < bh; y += bh * 0.22) {
        canvas.drawLine(Offset(cx + sign * bw * 1.3 - bw * 0.38, cy + y),
            Offset(cx + sign * bw * 1.3 + bw * 0.38, cy + y), link);
      }
    }

    // Coque.
    final hull = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: bw * 2, height: bh * 2),
        Radius.circular(bw * 0.18));
    canvas.drawRRect(hull, Paint()..color = color);
    canvas.drawRRect(hull, _outline(bw * 0.12));

    // Canon vers le haut.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(cx, cy - bh * 0.95), width: bw * 0.26, height: bh * 1.3),
          Radius.circular(bw * 0.1)),
      Paint()..color = _shade(color, 0.5),
    );
    // Tourelle + écoutille.
    canvas.drawCircle(Offset(cx, cy + bh * 0.1), bw * 0.9, Paint()..color = _shade(color, 0.72));
    canvas.drawCircle(Offset(cx, cy + bh * 0.1), bw * 0.9, _outline(bw * 0.08));
    canvas.drawCircle(Offset(cx, cy + bh * 0.1), bw * 0.3, Paint()..color = _shade(color, 0.55));

    _paintTopper(canvas, cx, cy, bw, bh);
  }

  // ---------------------------------------------------------------------------
  // Voitures (silhouette réaliste générique)
  // ---------------------------------------------------------------------------

  /// Dessine une voiture réaliste (citadine/berline/suv/sport) : capot, pare-brise,
  /// toit, lunette arrière, feux, rétroviseurs.
  void _paintCar(Canvas canvas, double cx, double cy, double bw, double bh) {
    final top = cy - bh;
    final bot = cy + bh;
    final h = bh * 2;
    double fy(double f) => top + f * h;

    // Proportions et rayons par modèle.
    double hoodEnd, wsEnd, roofEnd, rwEnd;
    double frontR, rearR;
    bool rails = false;
    switch (body) {
      case 'citadine': // 2 corps court
        hoodEnd = 0.20;
        wsEnd = 0.34;
        roofEnd = 0.72;
        rwEnd = 0.86;
        frontR = bw * 0.6;
        rearR = bw * 0.55;
        break;
      case 'suv': // haut, large, toit carré + barres
        hoodEnd = 0.18;
        wsEnd = 0.30;
        roofEnd = 0.82;
        rwEnd = 0.90;
        frontR = bw * 0.32;
        rearR = bw * 0.3;
        rails = true;
        break;
      case 'sport': // long capot, habitacle court, arrière large
        hoodEnd = 0.42;
        wsEnd = 0.54;
        roofEnd = 0.68;
        rwEnd = 0.78;
        frontR = bw * 0.95;
        rearR = bw * 0.22;
        break;
      default: // berline 3 corps
        hoodEnd = 0.26;
        wsEnd = 0.40;
        roofEnd = 0.64;
        rwEnd = 0.76;
        frontR = bw * 0.62;
        rearR = bw * 0.4;
    }

    final rect = Rect.fromCenter(center: Offset(cx, cy), width: bw * 2, height: bh * 2);
    final shell = RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.circular(frontR),
      topRight: Radius.circular(frontR),
      bottomLeft: Radius.circular(rearR),
      bottomRight: Radius.circular(rearR),
    );

    _drawShadow(canvas, Path()..addRRect(shell));
    canvas.drawRRect(shell, Paint()..color = color);

    // Panneau de toit légèrement plus clair pour détacher l'habitacle.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(cx - bw * 0.8, fy(wsEnd), cx + bw * 0.8, fy(roofEnd)),
        Radius.circular(bw * 0.22),
      ),
      Paint()..color = _lighten(color, 0.1),
    );

    // Pare-brise (étroit à l'avant) et lunette arrière (étroite à l'arrière).
    _glassPoly(canvas, cx, fy(hoodEnd), fy(wsEnd), bw * 0.58, bw * 0.82);
    _glassPoly(canvas, cx, fy(roofEnd), fy(rwEnd), bw * 0.8, bw * 0.56);

    if (rails) {
      final rail = Paint()..color = const Color(0xFF6E6E70);
      for (final sign in [-1, 1]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(cx + sign * bw * 0.62 - bw * 0.05, fy(0.32),
                cx + sign * bw * 0.62 + bw * 0.05, fy(0.82)),
            Radius.circular(bw * 0.05),
          ),
          rail,
        );
      }
    }

    canvas.drawRRect(shell, _outline(bw * 0.09));
    _headlights(canvas, cx, top, bw, bh);
    _taillights(canvas, cx, bot, bw, bh);
    _mirrors(canvas, cx, fy(wsEnd), bw, bh);
  }

  /// Pick-up : cabine à l'avant + benne ouverte nervurée à l'arrière.
  void _paintPickup(Canvas canvas, double cx, double cy, double bw, double bh) {
    final top = cy - bh;
    final bot = cy + bh;
    final h = bh * 2;
    double fy(double f) => top + f * h;

    final rect = Rect.fromCenter(center: Offset(cx, cy), width: bw * 2, height: bh * 2);
    final shell = RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.circular(bw * 0.4),
      topRight: Radius.circular(bw * 0.4),
      bottomLeft: Radius.circular(bw * 0.12),
      bottomRight: Radius.circular(bw * 0.12),
    );
    _drawShadow(canvas, Path()..addRRect(shell));
    canvas.drawRRect(shell, Paint()..color = color);

    // Pare-brise + lunette de cabine.
    _glassPoly(canvas, cx, fy(0.16), fy(0.28), bw * 0.58, bw * 0.82);
    _glassPoly(canvas, cx, fy(0.44), fy(0.52), bw * 0.8, bw * 0.6);

    // Benne ouverte nervurée.
    final bed = RRect.fromRectAndRadius(
      Rect.fromLTRB(cx - bw * 0.82, fy(0.56), cx + bw * 0.82, fy(0.96)),
      Radius.circular(bw * 0.08),
    );
    canvas.drawRRect(bed, Paint()..color = _shade(color, 0.4));
    final rib = Paint()
      ..color = _shade(color, 0.28)
      ..strokeWidth = bw * 0.05;
    for (var f = 0.62; f < 0.95; f += 0.08) {
      canvas.drawLine(Offset(cx - bw * 0.75, fy(f)), Offset(cx + bw * 0.75, fy(f)), rib);
    }

    canvas.drawRRect(shell, _outline(bw * 0.09));
    _headlights(canvas, cx, top, bw, bh);
    _taillights(canvas, cx, bot, bw, bh);
    _mirrors(canvas, cx, fy(0.28), bw, bh);
  }

  /// Camion : cabine cab-over à l'avant + long caisson, séparés par un espace.
  void _paintCamion(Canvas canvas, double cx, double cy, double bw, double bh) {
    final top = cy - bh;
    final h = bh * 2;
    double fy(double f) => top + f * h;

    // Caisson / remorque (gris conteneur).
    final box = RRect.fromRectAndRadius(
      Rect.fromLTRB(cx - bw, fy(0.34), cx + bw, fy(1.0)),
      Radius.circular(bw * 0.1),
    );
    _drawShadow(canvas, Path()..addRRect(box));
    canvas.drawRRect(box, Paint()..color = const Color(0xFFE2E4E8));
    canvas.drawRRect(box, _outline(bw * 0.09));
    // Panneaux du caisson.
    final panel = Paint()
      ..color = const Color(0xFFB9BDC4)
      ..strokeWidth = bw * 0.05;
    for (var f = 0.46; f < 0.98; f += 0.14) {
      canvas.drawLine(Offset(cx - bw * 0.92, fy(f)), Offset(cx + bw * 0.92, fy(f)), panel);
    }

    // Cabine cab-over (pare-brise tout à l'avant).
    final cab = RRect.fromRectAndCorners(
      Rect.fromLTRB(cx - bw * 0.95, fy(0.0), cx + bw * 0.95, fy(0.28)),
      topLeft: Radius.circular(bw * 0.3),
      topRight: Radius.circular(bw * 0.3),
      bottomLeft: Radius.circular(bw * 0.08),
      bottomRight: Radius.circular(bw * 0.08),
    );
    canvas.drawRRect(cab, Paint()..color = color);
    canvas.drawRRect(cab, _outline(bw * 0.09));
    _glassPoly(canvas, cx, fy(0.04), fy(0.12), bw * 0.7, bw * 0.84);
    _headlights(canvas, cx, top, bw, bh);
    _mirrors(canvas, cx, fy(0.1), bw, bh);
  }

  /// Bus : long corps avec rangée complète de vitres latérales.
  void _paintBus(Canvas canvas, double cx, double cy, double bw, double bh) {
    final top = cy - bh;
    final bot = cy + bh;
    final h = bh * 2;
    double fy(double f) => top + f * h;

    final shell = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, cy), width: bw * 2, height: bh * 2),
      Radius.circular(bw * 0.38),
    );
    _drawShadow(canvas, Path()..addRRect(shell));
    canvas.drawRRect(shell, Paint()..color = color);

    final glass = Paint()..color = _glass;
    // Pare-brise avant + lunette arrière.
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTRB(cx - bw * 0.78, fy(0.04), cx + bw * 0.78, fy(0.12)),
            Radius.circular(bw * 0.08)),
        glass);
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromLTRB(cx - bw * 0.78, fy(0.9), cx + bw * 0.78, fy(0.96)),
            Radius.circular(bw * 0.08)),
        glass);
    // Rangées de vitres latérales.
    for (var f = 0.2; f < 0.86; f += 0.11) {
      for (final sign in [-1, 1]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(cx + sign * bw * 0.6, fy(f)),
                width: bw * 0.5,
                height: h * 0.07),
            Radius.circular(bw * 0.05),
          ),
          glass,
        );
      }
    }

    canvas.drawRRect(shell, _outline(bw * 0.09));
    _headlights(canvas, cx, top, bw, bh);
    _taillights(canvas, cx, bot, bw, bh);
  }

  /// Limousine : berline extra-longue avec vitres latérales en enfilade.
  void _paintLimo(Canvas canvas, double cx, double cy, double bw, double bh) {
    final top = cy - bh;
    final bot = cy + bh;
    final h = bh * 2;
    double fy(double f) => top + f * h;

    final shell = RRect.fromRectAndCorners(
      Rect.fromCenter(center: Offset(cx, cy), width: bw * 2, height: bh * 2),
      topLeft: Radius.circular(bw * 0.6),
      topRight: Radius.circular(bw * 0.6),
      bottomLeft: Radius.circular(bw * 0.4),
      bottomRight: Radius.circular(bw * 0.4),
    );
    _drawShadow(canvas, Path()..addRRect(shell));
    canvas.drawRRect(shell, Paint()..color = color);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
          Rect.fromLTRB(cx - bw * 0.78, fy(0.26), cx + bw * 0.78, fy(0.8)),
          Radius.circular(bw * 0.18)),
      Paint()..color = _lighten(color, 0.1),
    );
    // Pare-brise + lunette.
    _glassPoly(canvas, cx, fy(0.14), fy(0.24), bw * 0.58, bw * 0.8);
    _glassPoly(canvas, cx, fy(0.82), fy(0.9), bw * 0.78, bw * 0.56);
    // Vitres latérales en enfilade.
    final glass = Paint()..color = _glass;
    for (var f = 0.3; f < 0.78; f += 0.11) {
      for (final sign in [-1, 1]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(cx + sign * bw * 0.58, fy(f)),
                width: bw * 0.4,
                height: h * 0.06),
            Radius.circular(bw * 0.04),
          ),
          glass,
        );
      }
    }

    canvas.drawRRect(shell, _outline(bw * 0.09));
    _headlights(canvas, cx, top, bw, bh);
    _taillights(canvas, cx, bot, bw, bh);
    _mirrors(canvas, cx, fy(0.24), bw, bh);
  }

  /// Kart : petit châssis ouvert, siège, volant, pilote (casque).
  void _paintKart(Canvas canvas, double cx, double cy, double bw, double bh) {
    final top = cy - bh;
    final h = bh * 2;
    double fy(double f) => top + f * h;

    // Longerons latéraux.
    final rail = Paint()..color = color;
    for (final sign in [-1, 1]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(cx + sign * bw * 0.6, cy), width: bw * 0.28, height: bh * 1.9),
          Radius.circular(bw * 0.12),
        ),
        rail,
      );
    }
    // Traverses avant/arrière + ponton central.
    final cross = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: bw * 1.1, height: bh * 0.7),
        Radius.circular(bw * 0.12));
    _drawShadow(canvas, Path()..addRRect(cross));
    canvas.drawRRect(cross, rail);
    canvas.drawRRect(cross, _outline(bw * 0.1));

    // Aileron/museau avant.
    canvas.drawRRect(
        RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(cx, fy(0.08)), width: bw * 1.4, height: bh * 0.2),
            Radius.circular(bw * 0.1)),
        rail);

    // Siège + volant + casque du pilote.
    canvas.drawCircle(Offset(cx, fy(0.6)), bw * 0.5, Paint()..color = _shade(color, 0.4));
    canvas.drawCircle(Offset(cx, fy(0.42)), bw * 0.28, Paint()..color = const Color(0xFF2A2A2C));
    canvas.drawCircle(Offset(cx, fy(0.5)), bw * 0.34, Paint()..color = const Color(0xFFEDEDED));
  }

  /// Monster truck : carrosserie compacte surélevée sur d'énormes roues knobby.
  void _paintMonster(Canvas canvas, double cx, double cy, double bw, double bh) {
    final top = cy - bh;
    final bot = cy + bh;
    final h = bh * 2;
    double fy(double f) => top + f * h;

    final shell = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(cx, cy), width: bw * 2, height: bh * 2),
      Radius.circular(bw * 0.3),
    );
    // Ombre plus marquée (effet surélevé).
    canvas.drawRRect(
      shell.shift(const Offset(2.5, 3)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawRRect(shell, Paint()..color = color);
    _glassPoly(canvas, cx, fy(0.18), fy(0.34), bw * 0.6, bw * 0.84);
    _glassPoly(canvas, cx, fy(0.66), fy(0.82), bw * 0.84, bw * 0.6);
    canvas.drawRRect(shell, _outline(bw * 0.11));
    _headlights(canvas, cx, top, bw, bh);
    _taillights(canvas, cx, bot, bw, bh);
  }

  /// Moto : carrosserie étroite avec réservoir et selle.
  void _paintMoto(Canvas canvas, double cx, double cy, double bw, double bh) {
    final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(cx, cy), width: bw * 2, height: bh * 2),
        Radius.circular(bw * 0.9));
    _drawShadow(canvas, Path()..addRRect(rect));
    canvas.drawRRect(rect, Paint()..color = color);
    canvas.drawRRect(rect, _outline(bw * 0.25));

    final dark = _shade(color, 0.5);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(cx, cy - bh * 0.35), width: bw * 1.6, height: bh * 0.7),
        Paint()..color = dark);
    canvas.drawOval(
        Rect.fromCenter(
            center: Offset(cx, cy + bh * 0.4), width: bw * 1.4, height: bh * 0.6),
        Paint()..color = dark);

    if (body == 'motocross') {
      canvas.drawLine(
        Offset(cx - bw * 1.6, cy - bh * 0.75),
        Offset(cx + bw * 1.6, cy - bh * 0.75),
        Paint()
          ..strokeWidth = bw * 0.3
          ..strokeCap = StrokeCap.round
          ..color = _shade(color, 0.4),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Détails communs
  // ---------------------------------------------------------------------------

  /// Vitre trapézoïdale (largeur haute [wT], largeur basse [wB]).
  void _glassPoly(Canvas canvas, double cx, double yT, double yB, double wT, double wB) {
    final path = Path()
      ..moveTo(cx - wT, yT)
      ..lineTo(cx + wT, yT)
      ..lineTo(cx + wB, yB)
      ..lineTo(cx - wB, yB)
      ..close();
    canvas.drawPath(path, Paint()..color = _glass);
  }

  /// Phares avant.
  void _headlights(Canvas canvas, double cx, double topY, double bw, double bh) {
    final p = Paint()..color = _head;
    for (final sign in [-1, 1]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(cx + sign * bw * 0.55, topY + bh * 0.07),
              width: bw * 0.42,
              height: bh * 0.11),
          Radius.circular(bw * 0.08),
        ),
        p,
      );
    }
  }

  /// Feux arrière.
  void _taillights(Canvas canvas, double cx, double botY, double bw, double bh) {
    final p = Paint()..color = _tail;
    for (final sign in [-1, 1]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
              center: Offset(cx + sign * bw * 0.52, botY - bh * 0.06),
              width: bw * 0.4,
              height: bh * 0.09),
          Radius.circular(bw * 0.06),
        ),
        p,
      );
    }
  }

  /// Rétroviseurs latéraux.
  void _mirrors(Canvas canvas, double cx, double y, double bw, double bh) {
    final m = Paint()..color = color;
    final o = _outline(bw * 0.06);
    for (final sign in [-1, 1]) {
      final rr = RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: Offset(cx + sign * bw * 1.04, y), width: bw * 0.32, height: bh * 0.1),
        Radius.circular(bw * 0.08),
      );
      canvas.drawRRect(rr, m);
      canvas.drawRRect(rr, o);
    }
  }

  // ---------------------------------------------------------------------------
  // Roues
  // ---------------------------------------------------------------------------

  void _paintWheels(
    Canvas canvas,
    double cx,
    double cy,
    double bw,
    double bh,
    bool isMoto, {
    double sizeScale = 1.0,
    double cornerX = 0.84,
    double cornerY = 0.64,
    bool forceKnobby = false,
  }) {
    double ww = bw * 0.46 * sizeScale;
    double wh = bh * 0.34 * sizeScale;
    final knobby = forceKnobby || wheel == 'offroad' || body == 'motocross';
    if (wheel == 'offroad' || forceKnobby) {
      ww *= 1.18;
      wh *= 1.18;
    }

    final dx = isMoto ? 0.0 : bw * cornerX;
    final dy = bh * cornerY;
    final centers = isMoto
        ? [Offset(cx, cy - dy), Offset(cx, cy + dy)]
        : [
            Offset(cx - dx, cy - dy),
            Offset(cx + dx, cy - dy),
            Offset(cx - dx, cy + dy),
            Offset(cx + dx, cy + dy),
          ];
    for (final c in centers) {
      _paintOneWheel(canvas, c, ww, wh, knobby);
    }
  }

  /// Dessine une roue : pneu sombre + jante réaliste remplie en [wheelColor].
  void _paintOneWheel(Canvas canvas, Offset c, double ww, double wh, bool knobby) {
    final rr = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: ww, height: wh),
      Radius.circular(ww * 0.4),
    );

    if (wheel == 'neon') {
      canvas.drawRRect(
        rr.inflate(ww * 0.2),
        Paint()
          ..color = const Color(0xFF00E5FF).withValues(alpha: 0.85)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    canvas.drawRRect(rr, Paint()..color = _tire);

    // Crampons tout-terrain sur les flancs.
    if (knobby) {
      final tread = Paint()
        ..color = const Color(0xFF0E0E0F)
        ..strokeWidth = ww * 0.16
        ..strokeCap = StrokeCap.square;
      for (var t = -0.8; t <= 0.8; t += 0.4) {
        canvas.drawLine(Offset(c.dx - ww * 0.5, c.dy + wh * 0.5 * t),
            Offset(c.dx + ww * 0.5, c.dy + wh * 0.5 * t), tread);
      }
    }

    final rimR = ww * 0.42;
    final rim = Paint()..color = wheelColor;
    final spokeC = _shade(wheelColor, 0.55);
    final hub = Paint()..color = _shade(wheelColor, 0.45);

    switch (wheel) {
      case 'sport':
        canvas.drawCircle(c, rimR, rim);
        _spokes(canvas, c, rimR, 10, ww * 0.05, spokeC);
        canvas.drawCircle(c, ww * 0.1, hub);
        break;
      case 'chrome':
        canvas.drawCircle(c, rimR, rim);
        canvas.drawCircle(c, rimR, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = ww * 0.06
          ..color = Colors.white.withValues(alpha: 0.9));
        canvas.drawCircle(Offset(c.dx - ww * 0.12, c.dy - wh * 0.1), ww * 0.12,
            Paint()..color = Colors.white.withValues(alpha: 0.85));
        break;
      case 'neon':
        canvas.drawCircle(c, rimR, rim);
        _spokes(canvas, c, rimR, 5, ww * 0.1, spokeC);
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = ww * 0.1
            ..color = const Color(0xFF00E5FF),
        );
        break;
      case 'star':
        canvas.drawCircle(c, rimR, hub);
        canvas.drawPath(_starPath(c, rimR, rimR * 0.46, 5), rim);
        break;
      case 'split':
        canvas.drawCircle(c, rimR, rim);
        _spokes(canvas, c, rimR, 6, ww * 0.15, spokeC);
        canvas.drawCircle(c, ww * 0.14, rim);
        canvas.drawCircle(c, ww * 0.08, hub);
        break;
      case 'offroad':
        canvas.drawCircle(c, rimR * 0.72, rim);
        _spokes(canvas, c, rimR * 0.72, 6, ww * 0.09, spokeC);
        canvas.drawCircle(c, ww * 0.08, hub);
        break;
      default: // standard : 5 branches
        canvas.drawCircle(c, rimR, rim);
        _spokes(canvas, c, rimR, 5, ww * 0.12, spokeC);
        canvas.drawCircle(c, ww * 0.12, hub);
    }
  }

  /// Dessine [count] rayons depuis le centre [c] jusqu'au rayon [r].
  void _spokes(Canvas canvas, Offset c, double r, int count, double w, Color color) {
    final p = Paint()
      ..color = color
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < count; i++) {
      final a = -math.pi / 2 + i * 2 * math.pi / count;
      canvas.drawLine(
          c, Offset(c.dx + math.cos(a) * r * 0.92, c.dy + math.sin(a) * r * 0.92), p);
    }
  }

  // ---------------------------------------------------------------------------
  // Accessoires
  // ---------------------------------------------------------------------------

  void _paintTopper(Canvas canvas, double cx, double cy, double bw, double bh) {
    switch (topper) {
      case 'spoiler':
        // Aileron arrière avec deux supports.
        final support = Paint()..color = _shade(color, 0.4);
        for (final sign in [-1, 1]) {
          canvas.drawRect(
            Rect.fromCenter(
                center: Offset(cx + sign * bw * 0.45, cy + bh * 0.84),
                width: bw * 0.12,
                height: bh * 0.14),
            support,
          );
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: Offset(cx, cy + bh * 0.93), width: bw * 2.2, height: bh * 0.14),
            Radius.circular(bw * 0.07),
          ),
          Paint()..color = _shade(color, 0.5),
        );
        break;
      case 'rack':
        // Deux barres longitudinales + deux traverses.
        final bar = Paint()
          ..color = const Color(0xFF5A5A5C)
          ..strokeWidth = bw * 0.1
          ..strokeCap = StrokeCap.round;
        for (final sign in [-1, 1]) {
          canvas.drawLine(Offset(cx + sign * bw * 0.5, cy - bh * 0.45),
              Offset(cx + sign * bw * 0.5, cy + bh * 0.45), bar);
        }
        for (final f in [-0.3, 0.3]) {
          canvas.drawLine(Offset(cx - bw * 0.5, cy + bh * f),
              Offset(cx + bw * 0.5, cy + bh * f), bar);
        }
        break;
      case 'beacon':
        // Rampe lumineuse rouge + bleu sur le toit.
        final bar = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, cy), width: bw * 0.9, height: bh * 0.16),
          Radius.circular(bw * 0.05),
        );
        canvas.drawRRect(bar, Paint()..color = const Color(0xFF2A2A2C));
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: Offset(cx - bw * 0.22, cy), width: bw * 0.38, height: bh * 0.13),
                Radius.circular(bw * 0.04)),
            Paint()..color = const Color(0xFFFF2A2A));
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(
                    center: Offset(cx + bw * 0.22, cy), width: bw * 0.38, height: bh * 0.13),
                Radius.circular(bw * 0.04)),
            Paint()..color = const Color(0xFF2A6CFF));
        break;
      case 'flag':
        _paintFlag(canvas, cx, cy, bw, bh);
        break;
      default:
        break;
    }
  }

  /// Petit drapeau (emoji couleur) sur un mât à l'arrière.
  void _paintFlag(Canvas canvas, double cx, double cy, double bw, double bh) {
    final poleTop = Offset(cx, cy + bh * 0.3);
    final poleBottom = Offset(cx, cy + bh * 0.95);
    canvas.drawLine(
      poleBottom,
      poleTop,
      Paint()
        ..color = const Color(0xFF8A8A8C)
        ..strokeWidth = bw * 0.08
        ..strokeCap = StrokeCap.round,
    );

    final emoji = flagEmoji(flagCountry);
    if (emoji.isEmpty) return;
    final tp = TextPainter(
      text: TextSpan(text: emoji, style: TextStyle(fontSize: bw * 1.5)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(poleTop.dx + bw * 0.04, poleTop.dy - tp.height / 2));
  }

  // ---------------------------------------------------------------------------
  // Utilitaires
  // ---------------------------------------------------------------------------

  Path _starPath(Offset c, double rOuter, double rInner, int points) {
    final path = Path();
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? rOuter : rInner;
      final a = -math.pi / 2 + i * math.pi / points;
      final p = Offset(c.dx + r * math.cos(a), c.dy + r * math.sin(a));
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    return path..close();
  }

  Paint _outline(double width) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..color = _shade(color, 0.6);

  void _drawShadow(Canvas canvas, Path path) {
    canvas.drawPath(
      path.shift(const Offset(1.5, 2)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.32)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
  }

  /// Teinte plus sombre (facteur < 1).
  Color _shade(Color c, double factor) => Color.fromARGB(
        (c.a * 255).round(),
        (c.r * 255 * factor).round().clamp(0, 255),
        (c.g * 255 * factor).round().clamp(0, 255),
        (c.b * 255 * factor).round().clamp(0, 255),
      );

  /// Teinte plus claire (mélange vers le blanc).
  Color _lighten(Color c, double t) => Color.lerp(c, Colors.white, t)!;

  @override
  bool shouldRepaint(covariant VehiclePainter old) {
    return old.body != body ||
        old.wheel != wheel ||
        old.color != color ||
        old.wheelColor != wheelColor ||
        old.underglow != underglow ||
        old.topper != topper ||
        old.flagCountry != flagCountry;
  }
}

/// Aperçu composé du véhicule, pointant vers le haut par défaut.
class VehiclePreview extends StatelessWidget {
  const VehiclePreview({
    super.key,
    required this.body,
    required this.wheel,
    this.wheelColorHex = '#C9CED6',
    required this.colorHex,
    this.underglow = 'off',
    this.topper = 'none',
    this.flagCountry = 'FR',
    this.size = 96,
  });

  final String body;
  final String wheel;
  final String wheelColorHex;
  final String colorHex;
  final String underglow;
  final String topper;
  final String flagCountry;
  final double size;

  @override
  Widget build(BuildContext context) {
    // Carrosseries exotiques : rendu vectoriel complet (comme avant).
    if (!bodyHasSprite(body)) {
      return SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: VehiclePainter(
            body: body,
            wheel: wheel,
            color: hexColor(colorHex),
            wheelColor: hexColor(wheelColorHex),
            underglow: underglow,
            topper: topper,
            flagCountry: flagCountry,
          ),
        ),
      );
    }

    // Carrosseries courantes : sprite Kenney + calques (néon dessous,
    // accessoire dessus). Les roues et wheelColor sont cuites dans l'art.
    final showAccessory = topper == 'beacon' || topper == 'flag';
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (underglow != 'off')
            CustomPaint(painter: _UnderglowPainter(underglow)),
          Image.asset(_spriteAsset(body, colorHex), fit: BoxFit.contain),
          if (showAccessory)
            CustomPaint(
              painter: _SpriteAccessoryPainter(
                  topper: topper, flagCountry: flagCountry),
            ),
        ],
      ),
    );
  }
}

/// Peintre léger du néon de sol pour les aperçus sprite.
class _UnderglowPainter extends CustomPainter {
  _UnderglowPainter(this.underglow);
  final String underglow;

  @override
  void paint(Canvas canvas, Size size) => _drawUnderglow(canvas, size, underglow);

  @override
  bool shouldRepaint(covariant _UnderglowPainter old) =>
      old.underglow != underglow;
}

/// Peintre léger de l'accessoire (beacon/flag) posé sur un sprite.
class _SpriteAccessoryPainter extends CustomPainter {
  _SpriteAccessoryPainter({required this.topper, required this.flagCountry});
  final String topper;
  final String flagCountry;

  @override
  void paint(Canvas canvas, Size size) =>
      _paintSpriteAccessory(canvas, size, topper, flagCountry);

  @override
  bool shouldRepaint(covariant _SpriteAccessoryPainter old) =>
      old.topper != topper || old.flagCountry != flagCountry;
}

/// Rastérise le véhicule composé en octets PNG (marqueur de carte).
///
/// [pxSize] est la taille du carré de sortie en pixels physiques.
Future<Uint8List> renderVehiclePng({
  required String body,
  required String wheel,
  String wheelColorHex = '#C9CED6',
  required String colorHex,
  String underglow = 'off',
  String topper = 'none',
  String flagCountry = 'FR',
  required int pxSize,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final size = Size(pxSize.toDouble(), pxSize.toDouble());

  if (bodyHasSprite(body)) {
    // Néon de sol derrière.
    _drawUnderglow(canvas, size, underglow);

    // Chargement et décodage du sprite PNG.
    final data = await rootBundle.load(_spriteAsset(body, colorHex));
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final imageSize =
        Size(image.width.toDouble(), image.height.toDouble());

    // Mise à l'échelle BoxFit.contain, centrée.
    final fitted = applyBoxFit(BoxFit.contain, imageSize, size);
    final src = Alignment.center.inscribe(fitted.source, Offset.zero & imageSize);
    final dst = Alignment.center.inscribe(fitted.destination, Offset.zero & size);
    canvas.drawImageRect(
        image, src, dst, Paint()..filterQuality = FilterQuality.medium);

    // Accessoire (beacon/flag) par-dessus.
    _paintSpriteAccessory(canvas, size, topper, flagCountry);
  } else {
    // Carrosserie exotique : rendu vectoriel complet.
    VehiclePainter(
      body: body,
      wheel: wheel,
      color: hexColor(colorHex),
      wheelColor: hexColor(wheelColorHex),
      underglow: underglow,
      topper: topper,
      flagCountry: flagCountry,
    ).paint(canvas, size);
  }

  final picture = recorder.endRecording();
  final image = await picture.toImage(pxSize, pxSize);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}
