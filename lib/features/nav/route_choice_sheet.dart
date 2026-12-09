import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/fuel.dart';
import '../../core/route.dart';
import '../fuel/fuel_controller.dart';
import 'nav_controller.dart';

/// Formate un montant en euros à la française : 2 décimales, virgule
/// décimale, symbole €. Ex. `12.34` -> « 12,34 € ».
final _euros = NumberFormat.currency(locale: 'fr_FR', symbol: '€', decimalDigits: 2);

/// Choix entre les itinéraires proposés, avant de partir.
///
/// Les alternatives arrivent dans la même réponse que le chemin principal :
/// en choisir un autre ne déclenche aucune requête. C'est ce qui permet de
/// l'offrir face à un serveur bénévole limité à une requête par seconde.
///
/// L'écart de durée est mis en avant plutôt que la durée absolue : on ne
/// choisit pas « 57 minutes », on choisit « 6 minutes de plus, sans péage ».
Future<void> showRouteChoiceSheet(BuildContext context) => showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (_) => const _RouteChoiceSheet(),
    );

class _RouteChoiceSheet extends ConsumerWidget {
  const _RouteChoiceSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(navProvider);
    if (nav is! NavRouteReady) return const SizedBox.shrink();

    final all = [nav.route, ...nav.alternatives];
    final fastest = all
        .map((r) => r.duration)
        .reduce((a, b) => a < b ? a : b);
    final profile =
        ref.watch(fuelProfileProvider).valueOrNull ?? const FuelProfile();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              all.length == 1 ? 'Un seul itinéraire' : 'Itinéraires',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              all.length == 1
                  // Dire pourquoi plutôt que de laisser une liste d'un seul
                  // élément sans explication.
                  ? 'Le moteur n’a pas trouvé de chemin sensiblement '
                      'différent.'
                  : 'Changer de chemin ne relance aucun calcul.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            for (final route in all)
              _RouteTile(
                route: route,
                active: identical(route, nav.route),
                fastest: fastest,
                profile: profile,
                tag: NavRoute.tag(route, all),
                onTap: () {
                  ref.read(navProvider.notifier).chooseAlternative(route);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _RouteTile extends StatelessWidget {
  const _RouteTile({
    required this.route,
    required this.active,
    required this.fastest,
    required this.profile,
    required this.tag,
    required this.onTap,
  });

  final NavRoute route;
  final bool active;
  final Duration fastest;
  final FuelProfile profile;
  final String tag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final extra = route.duration - fastest;
    final onColor = active ? scheme.onPrimaryContainer : null;

    final costLine = StringBuffer(
      'Carburant ~${_euros.format(fuelCostEuros(route.distanceM, profile))}',
    );
    if (route.hasTolls) {
      costLine.write(' · Péage ~${_euros.format(tollEstimateEuros(route))}');
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: active ? scheme.primaryContainer : null,
      child: ListTile(
        onTap: active ? null : onTap,
        leading: Icon(
          active ? Icons.check_circle : Icons.alt_route,
          color: active ? scheme.onPrimaryContainer : null,
        ),
        title: Text(
          '$tag · ${route.durationLabel}',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: active ? scheme.onPrimaryContainer : null,
          ),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                route.distanceLabel,
                if (extra.inMinutes > 0) '+${extra.inMinutes} min',
                if (route.hasTolls) 'péage' else 'sans péage',
                if (route.hasFerries) 'ferry',
              ].join(' · '),
              style: TextStyle(color: onColor),
            ),
            Text(
              costLine.toString(),
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: onColor),
            ),
          ],
        ),
      ),
    );
  }
}
