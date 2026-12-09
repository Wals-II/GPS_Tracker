import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/fuel.dart';
import '../../core/route.dart';
import '../../providers.dart';
import '../../routing/routing_service.dart';
import '../fuel/fuel_controller.dart';
import 'nav_controller.dart';
import 'route_choice_sheet.dart';

/// Montant en euros, à la française : « 12,34 € ».
final _euros =
    NumberFormat.currency(locale: 'fr_FR', symbol: '€', decimalDigits: 2);

/// Panneau d'itinéraire, affiché au-dessus de la carte.
///
/// Ne se montre que lorsqu'une destination est choisie : en veille, la carte
/// reste entièrement dégagée.
class RoutePanel extends ConsumerWidget {
  const RoutePanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(navProvider);
    if (nav is NavIdle) return const SizedBox.shrink();

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: switch (nav) {
          NavIdle() => const SizedBox.shrink(),
          NavComputing() => const _Computing(),
          NavFailed(:final failure, :final destination) => _Failed(
              message: failure.message,
              onRetry: _isTransient(failure.kind)
                  ? () => ref.read(navProvider.notifier).goTo(destination)
                  : null,
            ),
          NavArrived(:final label) => _Arrived(label: label),
          NavRouteReady(:final route, :final label, :final alternatives) =>
            _Ready(
              route: route,
              label: label,
              tag: NavRoute.tag(route, [route, ...alternatives]),
            ),
        },
      ),
    );
  }
}

class _Computing extends StatelessWidget {
  const _Computing();

  @override
  Widget build(BuildContext context) => const Row(
        children: [
          SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          SizedBox(width: 16),
          Text("Calcul de l'itinéraire…"),
        ],
      );
}

class _Failed extends ConsumerWidget {
  const _Failed({required this.message, this.onRetry});

  final String message;

  /// Proposé seulement quand un nouvel essai a une chance d'aboutir :
  /// un délai dépassé ou un serveur saturé se rejouent, pas un itinéraire
  /// inexistant.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(
        children: [
          Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
          const SizedBox(width: 12),
          Expanded(child: Text(message)),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Réessayer')),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'Abandonner',
            onPressed: () => ref.read(navProvider.notifier).clear(),
          ),
        ],
      );
}

/// Panneau d'arrivée.
///
/// État terminal : rien à recalculer, une seule action possible. Le laisser
/// ouvert sans issue était l'impasse la plus visible de la navigation.
class _Arrived extends ConsumerWidget {
  const _Arrived({this.label});

  final String? label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(Icons.flag, color: theme.colorScheme.primary, size: 28),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Arrivé', style: theme.textTheme.titleMedium),
              if (label != null)
                Text(label!, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
        // Pas de bouton ici : « Terminer » est le bouton unique en bas à
        // droite, qui clôt le trajet ET efface l'itinéraire. En remettre un
        // deuxième qui n'efface que l'itinéraire laissait l'enregistrement
        // tourner et faisait doublon.
        Icon(Icons.check_circle, color: theme.colorScheme.primary),
      ],
    );
  }
}

class _Ready extends ConsumerWidget {
  const _Ready({required this.route, this.label, this.tag});

  final NavRoute route;
  final String? label;

  /// Étiquette du trajet (« Rapide », « Court », « Péage ») face aux autres
  /// proposés — pour savoir d'un coup d'œil lequel on regarde.
  final String? tag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final eta = DateFormat.Hm('fr_FR').format(route.etaFrom(DateTime.now()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (tag != null && tag != 'Itinéraire')
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.secondaryContainer,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Trajet $tag',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        if (label != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              label!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall,
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  // Chacun rétrécit plutôt que de déborder : « 1 h 58 » et
                  // « 142.9 km » côte à côte avec deux boutons dépassaient
                  // sur un écran étroit.
                  Flexible(
                    child: Text(
                      route.durationLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.displaySmall,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      route.distanceLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.alt_route),
              tooltip: 'Itinéraires proposés',
              onPressed: () => showRouteChoiceSheet(context),
            ),
            // Options d'itinéraire : plus ici, c'est le bouton flottant unique
            // (toujours présent, en trajet comme hors trajet) qui les porte —
            // deux entrées faisaient doublon.
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Annuler l itinéraire',
              onPressed: () => ref.read(navProvider.notifier).clear(),
            ),
          ],
        ),
        Row(
          children: [
            Icon(Icons.schedule, size: 15, color: theme.colorScheme.outline),
            const SizedBox(width: 6),
            Text('Arrivée $eta', style: theme.textTheme.bodySmall),
            // Signalé même quand l'utilisateur n'a pas demandé à les éviter :
            // découvrir un péage en route est le pire moment.
            if (route.hasTolls) ...[
              const SizedBox(width: 14),
              Icon(Icons.toll, size: 15, color: theme.colorScheme.outline),
              const SizedBox(width: 6),
              Text('Péage', style: theme.textTheme.bodySmall),
            ],
            if (route.hasFerries) ...[
              const SizedBox(width: 14),
              Icon(Icons.directions_boat,
                  size: 15, color: theme.colorScheme.outline),
              const SizedBox(width: 6),
              Text('Ferry', style: theme.textTheme.bodySmall),
            ],
          ],
        ),
        // Coût estimé du trajet : carburant (exact selon ton profil) + péage
        // (approximatif). Visible directement, sans ouvrir le sélecteur.
        Builder(builder: (_) {
          final profile =
              ref.watch(fuelProfileProvider).valueOrNull ?? const FuelProfile();
          final fuel = fuelCostEuros(route.distanceM, profile);
          final toll = tollEstimateEuros(route);
          return Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                Icon(Icons.local_gas_station,
                    size: 15, color: theme.colorScheme.outline),
                const SizedBox(width: 6),
                Text('~${_euros.format(fuel)}',
                    style: theme.textTheme.bodySmall),
                if (route.hasTolls) ...[
                  const SizedBox(width: 14),
                  Icon(Icons.toll, size: 15, color: theme.colorScheme.outline),
                  const SizedBox(width: 6),
                  Text('~${_euros.format(toll)}',
                      style: theme.textTheme.bodySmall),
                ],
              ],
            ),
          );
        }),
      ],
    );
  }
}

/// Un échec transitoire mérite un bouton ; un itinéraire inexistant, non.
bool _isTransient(RoutingFailureKind kind) =>
    kind == RoutingFailureKind.timeout ||
    kind == RoutingFailureKind.rateLimited ||
    kind == RoutingFailureKind.offline ||
    kind == RoutingFailureKind.serverError;

Future<void> showRouteOptionsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => const _RouteOptionsSheet(),
  );
}

class _RouteOptionsSheet extends ConsumerWidget {
  const _RouteOptionsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(routeOptionsProvider);
    final controller = ref.read(routeOptionsProvider.notifier);

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text("Options d'itinéraire",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<RouteProfile>(
              segments: [
                for (final p in RouteProfile.values)
                  ButtonSegment(value: p, label: Text(p.label)),
              ],
              selected: {options.profile},
              onSelectionChanged: (s) =>
                  controller.state = options.copyWith(profile: s.first),
            ),
          ),
          SwitchListTile(
            value: options.avoidTolls,
            onChanged: (v) =>
                controller.state = options.copyWith(avoidTolls: v),
            title: const Text('Éviter les péages'),
            secondary: const Icon(Icons.toll),
          ),
          SwitchListTile(
            value: options.avoidHighways,
            onChanged: (v) =>
                controller.state = options.copyWith(avoidHighways: v),
            title: const Text('Éviter les autoroutes'),
            secondary: const Icon(Icons.remove_road),
          ),
          SwitchListTile(
            value: options.avoidFerries,
            onChanged: (v) =>
                controller.state = options.copyWith(avoidFerries: v),
            title: const Text('Éviter les ferries'),
            secondary: const Icon(Icons.directions_boat),
          ),
          SwitchListTile(
            value: options.preferShortest,
            onChanged: (v) =>
                controller.state = options.copyWith(preferShortest: v),
            title: const Text('Le plus court'),
            subtitle: const Text('Minimiser la distance plutôt que le temps'),
            secondary: const Icon(Icons.straighten),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Text(
              "Changer une option recalcule l'itinéraire immédiatement.",
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
