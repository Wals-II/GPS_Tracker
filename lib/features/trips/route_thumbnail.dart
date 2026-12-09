import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/geo_sample.dart';

/// Aperçu d'un tracé, dessiné directement.
///
/// Volontairement sans moteur de carte : une liste qui défile afficherait
/// des dizaines de cartes miniatures, chacune réclamant ses tuiles. La
/// politique d'usage d'OpenStreetMap l'interdit, et c'est lent. La forme du
/// tracé suffit à reconnaître un trajet.
class RouteThumbnail extends StatelessWidget {
  const RouteThumbnail({super.key, required this.samples, this.size = 56});

  final List<GeoSample> samples;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return SizedBox(
      width: size,
      height: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: samples.length < 2
              ? Icon(Icons.route, color: scheme.outline)
              : CustomPaint(
                  painter: _TrackPainter(
                    samples: samples,
                    color: scheme.primary,
                  ),
                ),
        ),
      ),
    );
  }
}

class _TrackPainter extends CustomPainter {
  const _TrackPainter({required this.samples, required this.color});

  final List<GeoSample> samples;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    var minLat = samples.first.lat;
    var maxLat = samples.first.lat;
    var minLon = samples.first.lon;
    var maxLon = samples.first.lon;

    for (final s in samples) {
      if (s.lat < minLat) minLat = s.lat;
      if (s.lat > maxLat) maxLat = s.lat;
      if (s.lon < minLon) minLon = s.lon;
      if (s.lon > maxLon) maxLon = s.lon;
    }

    // Correction de latitude : sans elle un trajet est-ouest paraîtrait
    // 1,5 fois plus long qu'il ne l'est, sous nos latitudes.
    final midLat = (minLat + maxLat) / 2;
    final lonScale = _cos(midLat);

    final spanLat = (maxLat - minLat).abs();
    final spanLon = (maxLon - minLon).abs() * lonScale;
    // Un trajet parfaitement droit a une étendue nulle sur un axe : éviter
    // la division par zéro et garder la trace visible.
    final span = [spanLat, spanLon, 1e-6].reduce((a, b) => a > b ? a : b);

    const padding = 6.0;
    final usable = size.width - padding * 2;
    final scale = usable / span;

    final centerLat = midLat;
    final centerLon = (minLon + maxLon) / 2;

    Offset project(GeoSample s) => Offset(
          size.width / 2 + (s.lon - centerLon) * lonScale * scale,
          // L'axe y de l'écran descend, la latitude monte.
          size.height / 2 - (s.lat - centerLat) * scale,
        );

    final path = Path()..moveTo(project(samples.first).dx, project(samples.first).dy);
    for (final s in samples.skip(1)) {
      final p = project(s);
      path.lineTo(p.dx, p.dy);
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  /// Cosinus de la latitude, borné : aux pôles il tendrait vers zéro et
  /// écraserait complètement l'axe est-ouest.
  static double _cos(double degrees) =>
      math.cos(degrees * math.pi / 180).abs().clamp(0.05, 1.0);

  @override
  bool shouldRepaint(_TrackPainter old) =>
      old.samples != samples || old.color != color;
}
