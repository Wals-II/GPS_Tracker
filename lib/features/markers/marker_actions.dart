import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/marker_confidence.dart';
import '../../core/marker_kind.dart';
import '../../core/route.dart';
import '../../data/database.dart';
import '../../data/marker_repository.dart';
import '../../providers.dart';
import '../nav/nav_controller.dart';
import 'marker_sheet.dart';

/// Actions sur un repère : y aller, ou le supprimer.
///
/// Le choix du mode de déplacement est fait ici, au moment où l'on décide
/// d'y aller — pas dans un réglage global qu'il faudrait aller changer
/// ailleurs puis revenir.
Future<void> showMarkerActions(BuildContext context, Marker marker) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _MarkerActionsSheet(marker: marker),
  );
}

class _MarkerActionsSheet extends ConsumerWidget {
  const _MarkerActionsSheet({required this.marker});

  final Marker marker;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kind = MarkerKind.fromId(marker.kind);
    final theme = Theme.of(context);
    final options = ref.watch(routeOptionsProvider);

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(iconForMarker(kind), color: theme.colorScheme.error),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Le type précis du repère : « Police », « Accident »…
                      Text(kind.label, style: theme.textTheme.titleLarge),
                      if (marker.note?.isNotEmpty == true)
                        Text(
                          marker.note!,
                          style: theme.textTheme.bodyMedium,
                        ),
                      // Depuis quand : la dernière confirmation si elle existe,
                      // sinon la pose. « il y a 20 min » se juge d'un coup
                      // d'œil, là où une date brute ne dit rien de la
                      // fraîcheur.
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.schedule,
                                size: 14,
                                color: theme.colorScheme.onSurfaceVariant),
                            const SizedBox(width: 4),
                            Text(
                              'Mis à jour ${freshnessLabel(MarkerRepository.freshnessDate(marker), DateTime.now())}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Croix de fermeture, en plus du balayage vers le bas.
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: 'Fermer',
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text('Comment y aller', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            SegmentedButton<RouteProfile>(
              segments: [
                for (final p in RouteProfile.values)
                  ButtonSegment(
                    value: p,
                    icon: Icon(_profileIcon(p), size: 18),
                    label: Text(p.label),
                  ),
              ],
              selected: {options.profile},
              onSelectionChanged: (s) => ref
                  .read(routeOptionsProvider.notifier)
                  .state = options.copyWith(profile: s.first),
            ),
            const SizedBox(height: 12),
            // Les filtres sont proposés ici même : aller les chercher dans
            // un autre écran ferait perdre le fil.
            Wrap(
              spacing: 8,
              children: [
                _Filter(
                  label: 'Sans péage',
                  icon: Icons.toll,
                  selected: options.avoidTolls,
                  onChanged: (v) => ref
                      .read(routeOptionsProvider.notifier)
                      .state = options.copyWith(avoidTolls: v),
                ),
                _Filter(
                  label: 'Sans autoroute',
                  icon: Icons.remove_road,
                  selected: options.avoidHighways,
                  onChanged: (v) => ref
                      .read(routeOptionsProvider.notifier)
                      .state = options.copyWith(avoidHighways: v),
                ),
                _Filter(
                  label: 'Le plus court',
                  icon: Icons.straighten,
                  selected: options.preferShortest,
                  onChanged: (v) => ref
                      .read(routeOptionsProvider.notifier)
                      .state = options.copyWith(preferShortest: v),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () async {
                    await ref.read(markerRepositoryProvider).delete(marker.id);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                  icon: Icon(
                    Icons.delete_outline,
                    color: theme.colorScheme.error,
                  ),
                  label: Text(
                    'Supprimer',
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () {
                    ref.read(navProvider.notifier).goTo(
                          RoutePoint(marker.lat, marker.lon),
                          label: marker.note?.isNotEmpty == true
                              ? marker.note
                              : kind.label,
                        );
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.directions),
                  label: const Text('Y aller'),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
      ),
    );
  }

  static IconData _profileIcon(RouteProfile p) => switch (p) {
        RouteProfile.car => Icons.directions_car,
        RouteProfile.motorcycle => Icons.two_wheeler,
        RouteProfile.bicycle => Icons.directions_bike,
        RouteProfile.pedestrian => Icons.directions_walk,
      };
}

class _Filter extends StatelessWidget {
  const _Filter({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => FilterChip(
        selected: selected,
        onSelected: onChanged,
        avatar: Icon(icon, size: 18),
        label: Text(label),
      );
}
