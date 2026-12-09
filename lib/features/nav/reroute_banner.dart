import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'reroute_controller.dart';

/// Bandeau discret « plus rapide par là » proposé en cours de route.
///
/// Petit et posé bas, au-dessus des commandes : il ne doit jamais masquer la
/// carte ni la route devant. Deux boutons compacts — OUI prend le détour, NON
/// le refuse (et coupe les propositions pour quelques minutes).
class RerouteBanner extends ConsumerWidget {
  const RerouteBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestion = ref.watch(rerouteControllerProvider);
    if (suggestion == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    final controller = ref.read(rerouteControllerProvider.notifier);
    final minutes = (suggestion.secondsSaved / 60).round();

    return Material(
      elevation: 4,
      borderRadius: BorderRadius.circular(24),
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.alt_route, size: 20, color: scheme.onPrimaryContainer),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                'Plus rapide : −$minutes min',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: scheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 10),
            TextButton(
              onPressed: controller.dismiss,
              style: TextButton.styleFrom(
                minimumSize: const Size(0, 40),
                foregroundColor: scheme.onPrimaryContainer,
              ),
              child: const Text('NON'),
            ),
            const SizedBox(width: 4),
            FilledButton(
              onPressed: controller.accept,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 18),
              ),
              child: const Text('OUI'),
            ),
          ],
        ),
      ),
    );
  }
}
