import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/format.dart';


import '../../data/database.dart';
import '../../providers.dart';
import 'route_thumbnail.dart';
import 'trip_detail_screen.dart';

final tripsStreamProvider = StreamProvider<List<Trip>>(
  (ref) => ref.watch(tripRepositoryProvider).watchTrips(),
);

class TripsScreen extends ConsumerWidget {
  const TripsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(tripsStreamProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Trajets')),
      body: trips.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur de lecture : $e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Aucun trajet enregistré.\n'
                  'Appuie sur « Démarrer » depuis la carte.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return Column(
            children: [
              const _TotalsHeader(),
              const Divider(height: 1),
              Expanded(
                child: ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) => _TripTile(trip: list[i]),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Totaux de l'historique, en tête de liste.
///
/// Trois chiffres suffisent : le reste se lit trajet par trajet. Muet tant
/// qu'il n'y a rien, pour ne pas afficher « 0 km » à l'installation.
class _TotalsHeader extends ConsumerWidget {
  const _TotalsHeader();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totals = ref.watch(tripTotalsProvider).valueOrNull;
    if (totals == null || totals.count == 0) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          Expanded(
            child: _Total(
              value: '${totals.count}',
              label: totals.count > 1 ? 'trajets' : 'trajet',
            ),
          ),
          Expanded(
            child: _Total(
              value: formatDistance(totals.distanceM),
              label: 'au total',
            ),
          ),
          Expanded(
            child: _Total(
              value: formatDuration(totals.duration),
              label: 'en mouvement',
            ),
          ),
        ],
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      );
}

/// Aperçu du tracé dans la liste.
///
/// Délègue à [RouteThumbnail], qui peint directement : une carte miniature
/// par ligne demanderait des dizaines de requêtes de tuiles au défilement.
class _TripThumbnail extends ConsumerWidget {
  const _TripThumbnail({required this.tripId});

  final int tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final points = ref.watch(tripPointsProvider(tripId));
    return RouteThumbnail(samples: points.valueOrNull ?? const []);
  }
}

class _TripTile extends ConsumerWidget {
  const _TripTile({required this.trip});

  final Trip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = DateFormat('EEE d MMM, HH:mm', 'fr_FR').format(trip.startedAt);
    final distance = formatDistance(trip.distanceM);
    final duration = trip.endedAt == null
        ? null
        : formatTripDuration(trip.endedAt!.difference(trip.startedAt));

    return Dismissible(
      key: ValueKey(trip.id),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Theme.of(context).colorScheme.error,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      // Un glissement se déclenche facilement par accident, et un trajet
      // enregistré ne se refait pas : l'annulation n'est pas un luxe.
      onDismissed: (_) async {
        final messenger = ScaffoldMessenger.of(context);
        final repo = ref.read(tripRepositoryProvider);
        final points = await repo.pointsOf(trip.id);
        await repo.deleteTrip(trip.id);

        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Trajet du $date supprimé'),
              action: SnackBarAction(
                label: 'Annuler',
                onPressed: () => repo.restoreTrip(
                  startedAt: trip.startedAt,
                  endedAt: trip.endedAt,
                  distanceM: trip.distanceM,
                  points: points,
                ),
              ),
            ),
          );
      },
      child: ListTile(
        leading: _TripThumbnail(tripId: trip.id),
        title: Text(distance),
        subtitle: Text(duration == null ? date : '$date · $duration'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => TripDetailScreen(tripId: trip.id),
          ),
        ),
      ),
    );
  }
}
