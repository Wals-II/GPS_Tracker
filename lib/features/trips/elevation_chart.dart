import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../../core/trip_series.dart';

/// Profil d'altitude d'un trajet.
///
/// Ne s'affiche que si la trace porte au moins trois altitudes exploitables :
/// deux points font une droite, qui n'apprend rien et laisse croire à une
/// mesure alors qu'il n'y en a pas.
class ElevationChart extends StatelessWidget {
  const ElevationChart({super.key, required this.profile});

  final List<SeriesPoint> profile;

  @override
  Widget build(BuildContext context) {
    if (profile.length < 3) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final change = elevationChange(profile);

    var minY = profile.first.value;
    var maxY = profile.first.value;
    for (final p in profile) {
      if (p.value < minY) minY = p.value;
      if (p.value > maxY) maxY = p.value;
    }
    // Marge de 10 % : une courbe collée aux bords se lit mal. Le minimum de
    // 5 m évite d'amplifier le bruit sur un parcours plat.
    final margin = ((maxY - minY) * 0.1).clamp(5.0, 100.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.terrain, size: 16, color: scheme.outline),
              const SizedBox(width: 6),
              Text(
                'Dénivelé  +${change.gain.round()} m  '
                '−${change.loss.round()} m',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 110,
            child: LineChart(
              LineChartData(
                minY: minY - margin,
                maxY: maxY + margin,
                gridData: FlGridData(
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: scheme.outlineVariant,
                    strokeWidth: 0.5,
                  ),
                ),
                titlesData: FlTitlesData(
                  rightTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  topTitles:
                      const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 22,
                      interval: _xInterval(profile.last.distanceM),
                      getTitlesWidget: (value, meta) => Text(
                        (value / 1000).toStringAsFixed(1),
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 36,
                      getTitlesWidget: (value, meta) => Text(
                        '${value.round()}',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                  ),
                ),
                borderData: FlBorderData(show: false),
                lineTouchData: const LineTouchData(enabled: false),
                lineBarsData: [
                  LineChartBarData(
                    spots: [
                      for (final p in profile)
                        FlSpot(p.distanceM, p.value),
                    ],
                    isCurved: true,
                    curveSmoothness: 0.2,
                    barWidth: 2,
                    color: scheme.primary,
                    dotData: const FlDotData(show: false),
                    belowBarData: BarAreaData(
                      show: true,
                      color: scheme.primary.withValues(alpha: 0.15),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Text(
            'kilomètres',
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
  }

  /// Espacement des graduations : environ cinq repères, arrondis au
  /// demi-kilomètre pour rester lisibles.
  static double _xInterval(double totalM) {
    final raw = totalM / 5;
    if (raw <= 0) return 500;
    return (raw / 500).ceil() * 500;
  }
}
