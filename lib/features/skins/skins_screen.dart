import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/economy.dart';
import 'economy_controller.dart';
import 'garage_screen.dart';
import 'vehicle_3d.dart';
import 'vehicle_painter.dart';

/// Boutique de personnalisation : porte-monnaie, skins à acheter et à équiper.
///
/// Chaque article s'achète **en points** (gagnés) OU **en argent réel** (produit
/// store non-consommable, restaurable). L'achat est **à vie**. L'achat intégré
/// n'est pas encore branché : les boutons « argent réel » renvoient un message
/// « bientôt », les points fonctionnent déjà.
class SkinsScreen extends ConsumerWidget {
  const SkinsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(economyProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Personnalisation')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (state) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _WalletHeader(points: state.wallet.points),
            const SizedBox(height: 8),
            _KindSection(
              title: 'Couleur du trajet',
              kind: SkinKind.routeColor,
              state: state,
            ),
            _KindSection(
              title: 'Style de ligne',
              kind: SkinKind.lineStyle,
              state: state,
            ),
            _VehicleSection(state: state),
          ],
        ),
      ),
    );
  }
}

class _WalletHeader extends StatelessWidget {
  const _WalletHeader({required this.points});

  final int points;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: scheme.surfaceContainerHighest,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const Icon(Icons.star, color: Color(0xFFE8B923)),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                '$points points',
                style: Theme.of(context).textTheme.titleMedium,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Spacer(),
            // Restaurer les achats premium : gratuit, via le store, sur tout
            // appareil au même compte. Désactivé tant que l'achat intégré n'est
            // pas branché — annoncé clairement.
            TextButton.icon(
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Restauration disponible avec les achats '
                      '— bientôt.'),
                ),
              ),
              icon: const Icon(Icons.restore),
              label: const Text('Restaurer'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Section « Véhicules » DANS Personnalisation : chaque modèle est listé ici.
/// Un modèle possédé s'équipe ou s'ouvre dans SON garage (custom dédiée) ; un
/// modèle non possédé s'achète (points ou argent réel).
class _VehicleSection extends StatelessWidget {
  const _VehicleSection({required this.state});

  final EconomyState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Text('Véhicules', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final body in skinsOfKind(SkinKind.vehicleBody))
          _BodyTile(body: body, state: state),
      ],
    );
  }
}

class _BodyTile extends ConsumerWidget {
  const _BodyTile({required this.body, required this.state});

  final Skin body;
  final EconomyState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owned = state.isOwned(body.id);
    final active = state.equippedSkin(SkinKind.vehicleBody).id == body.id;
    final canPoints = state.wallet.canAffordPoints(body);
    final notifier = ref.read(economyProvider.notifier);

    // Aperçu : vrai rendu 3D (image pré-bakée) quand le modèle en a un, sinon
    // sprite 2D (moto, exotiques). Ce sont des IMAGES, pas un moteur 3D live :
    // aucun bug visuel même en liste.
    final model3d = carKit3dModel(body.payload);
    final Widget preview = model3d != null
        ? Vehicle3dView(
            model: model3d,
            color: vehicleColorName(
                state.equippedSkin(SkinKind.vehicleColor).payload),
            size: 56)
        : VehiclePreview(
            body: body.payload,
            wheel: state.equippedSkin(SkinKind.vehicleWheel).payload,
            wheelColorHex:
                state.equippedSkin(SkinKind.vehicleWheelColor).payload,
            colorHex: state.equippedSkin(SkinKind.vehicleColor).payload,
            underglow: state.equippedSkin(SkinKind.vehicleUnderglow).payload,
            topper: state.equippedSkin(SkinKind.vehicleTopper).payload,
            flagCountry: state.flagCountry,
            size: 48,
          );

    // Actions posées dans un Wrap (et non dans ListTile.trailing) : deux
    // boutons côte à côte débordaient sur écran étroit (ListTile contraint
    // fortement la largeur du trailing).
    final List<Widget> actions;
    if (owned) {
      actions = [
        if (!active)
          FilledButton.tonal(
            onPressed: () => notifier.equip(body),
            child: const Text('Équiper'),
          ),
        // Garage dédié à CE véhicule.
        FilledButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => GarageScreen(focusBody: body)),
          ),
          icon: const Icon(Icons.build),
          label: const Text('Garage'),
        ),
      ];
    } else {
      actions = [
        if (body.buyableWithPoints)
          FilledButton(
            onPressed: canPoints
                ? () async {
                    final ok = await notifier.buyWithPoints(body);
                    if (ok) await notifier.equip(body);
                    if (context.mounted && !ok) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Pas assez de points.')),
                      );
                    }
                  }
                : null,
            child: Text('${body.pricePoints} pts'),
          ),
        if (body.buyableWithMoney)
          OutlinedButton.icon(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                  content: Text('Achat intégré bientôt disponible.')),
            ),
            icon: const Icon(Icons.lock_outline, size: 14),
            label: Text(body.premiumLabel ?? 'Acheter'),
          ),
      ];
    }

    return _TileCard(
      preview: preview,
      name: body.name,
      status: active ? 'Équipé' : (owned ? 'Possédé' : null),
      actions: actions,
    );
  }
}

/// Carte de tuile commune : aperçu + nom (+ statut), puis les actions dans un
/// Wrap aligné à droite qui passe à la ligne au lieu de déborder.
class _TileCard extends StatelessWidget {
  const _TileCard({
    required this.preview,
    required this.name,
    required this.status,
    required this.actions,
  });

  final Widget preview;
  final String name;
  final String? status;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                preview,
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.titleMedium),
                      if (status != null)
                        Text(status!, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _KindSection extends StatelessWidget {
  const _KindSection({
    required this.title,
    required this.kind,
    required this.state,
  });

  final String title;
  final SkinKind kind;
  final EconomyState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        for (final skin in skinsOfKind(kind))
          _SkinTile(skin: skin, state: state),
      ],
    );
  }
}

class _SkinTile extends ConsumerWidget {
  const _SkinTile({required this.skin, required this.state});

  final Skin skin;
  final EconomyState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owned = state.isOwned(skin.id);
    final equipped = state.equippedSkin(skin.kind).id == skin.id;
    final canPoints = state.wallet.canAffordPoints(skin);
    final notifier = ref.read(economyProvider.notifier);

    final List<Widget> actions;
    if (equipped) {
      actions = const [
        Icon(Icons.check_circle, color: Color(0xFF1BB552)),
      ];
    } else if (owned) {
      actions = [
        FilledButton.tonal(
          onPressed: () => notifier.equip(skin),
          child: const Text('Équiper'),
        ),
      ];
    } else {
      actions = [
        if (skin.buyableWithPoints)
          FilledButton(
            onPressed: canPoints
                ? () async {
                    final ok = await notifier.buyWithPoints(skin);
                    if (ok) await notifier.equip(skin);
                    if (context.mounted && !ok) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Pas assez de points.')),
                      );
                    }
                  }
                : null,
            child: Text('${skin.pricePoints} pts'),
          ),
        if (skin.buyableWithMoney)
          OutlinedButton.icon(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Achat intégré bientôt disponible.'),
              ),
            ),
            icon: const Icon(Icons.lock_outline, size: 14),
            label: Text(skin.premiumLabel ?? 'Acheter'),
          ),
      ];
    }

    return _TileCard(
      preview: _preview(skin),
      name: skin.name,
      status: owned ? (equipped ? 'Équipé' : 'Possédé') : null,
      actions: actions,
    );
  }

  Widget _preview(Skin skin) {
    switch (skin.kind) {
      case SkinKind.routeColor:
        return Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: _hex(skin.payload),
            borderRadius: BorderRadius.circular(8),
          ),
        );
      case SkinKind.lineStyle:
        return SizedBox(
          width: 36,
          height: 36,
          child: Center(child: Icon(_lineIcon(skin.payload))),
        );
      default:
        return const SizedBox(width: 36, height: 36);
    }
  }

  static Color _hex(String payload) {
    final h = payload.replaceFirst('#', '');
    return Color(int.parse('FF$h', radix: 16));
  }

  static IconData _lineIcon(String p) => switch (p) {
        'dashed' => Icons.more_horiz,
        'neon' => Icons.auto_awesome,
        _ => Icons.remove,
      };
}
