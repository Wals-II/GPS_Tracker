import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/geo_sample.dart';
import '../../core/gpx_export.dart';
import '../../core/format.dart';
import '../../core/trip_series.dart';
import '../../core/trip_stats.dart';
import 'elevation_chart.dart';
import 'trip_map.dart';
import '../../providers.dart';

final tripPointsProvider =
    FutureProvider.family<List<GeoSample>, int>((ref, tripId) {
  return ref.watch(tripRepositoryProvider).pointsOf(tripId);
});

class TripDetailScreen extends ConsumerWidget {
  const TripDetailScreen({super.key, required this.tripId});

  final int tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = ref.watch(tripPointsProvider(tripId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Détail du trajet'),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share),
            tooltip: 'Exporter en GPX',
            onPressed: points.hasValue && points.value!.isNotEmpty
                ? () => _exportGpx(points.value!)
                : null,
          ),
        ],
      ),
      body: points.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(child: Text('Trajet sans point.'));
          }
          // La carte garde la moitié haute ; le reste défile, sinon le
          // profil et les tranches ne tiennent pas sur un téléphone.
          return Column(
            children: [
              SizedBox(
                height: MediaQuery.sizeOf(context).height * 0.42,
                child: TripMap(samples: list),
              ),
              Expanded(
                child: ListView(
                  children: [
                    _StatsPanel(stats: computeStats(list)),
                    ElevationChart(profile: elevationProfile(list)),
                    _SplitsTable(splits: splits(list)),
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _exportGpx(List<GeoSample> samples) async {
    final stamp =
        DateFormat('yyyy-MM-dd_HH-mm').format(samples.first.recordedAt);
    final gpx = buildGpx(trackName: 'Trajet $stamp', samples: samples);
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            Uint8List.fromList(utf8.encode(gpx)),
            mimeType: 'application/gpx+xml',
          ),
        ],
        // XFile.name est ignoré partout sauf sur le Web : sans cet override,
        // le fichier partagé arrive sans nom exploitable.
        fileNameOverrides: ['trajet_$stamp.gpx'],
        subject: 'Trajet $stamp',
      ),
    );
  }
}

/// Résumé chiffré du trajet.
class _StatsPanel extends StatelessWidget {
  const _StatsPanel({required this.stats});

  final TripStats stats;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Expanded(
            child: _Item(label: 'Distance', value: stats.distanceLabel),
          ),
          Expanded(child: _Item(label: 'Durée', value: stats.durationLabel)),
          Expanded(child: _Item(label: 'Moyenne', value: stats.avgSpeedLabel)),
          Expanded(
            child: _Item(label: 'Max', value: stats.maxSpeedLabel),
          ),
        ],
      ),
    );
  }
}

/// Tranches d'un kilomètre : distance, temps, allure.
///
/// Muette sous un kilomètre : une seule ligne « 1 » n'apprend rien.
class _SplitsTable extends StatelessWidget {
  const _SplitsTable({required this.splits});

  final List<TripSplit> splits;

  @override
  Widget build(BuildContext context) {
    if (splits.length < 2) return const SizedBox.shrink();
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.timer_outlined, size: 16,
                  color: theme.colorScheme.outline),
              const SizedBox(width: 6),
              Text('Par kilomètre', style: theme.textTheme.labelLarge),
            ],
          ),
          const SizedBox(height: 8),
          for (final split in splits)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: Text(
                      '${split.index}',
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  Expanded(
                    child: LinearProgressIndicator(
                      // Barre proportionnelle à la vitesse, plafonnée à
                      // 15 m/s pour rester lisible à pied comme en voiture.
                      value: (split.speedMps / 15).clamp(0.05, 1.0),
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 74,
                    child: Text(
                      split.paceLabel,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  SizedBox(
                    width: 56,
                    child: Text(
                      formatSpeed(split.speedMps),
                      textAlign: TextAlign.end,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(value, style: Theme.of(context).textTheme.titleMedium),
          Text(label, style: Theme.of(context).textTheme.bodySmall),
        ],
      );
}
