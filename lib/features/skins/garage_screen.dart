import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/economy.dart';
import 'economy_controller.dart';
import 'vehicle_3d.dart';
import 'vehicle_painter.dart';

/// Convertit une couleur `#RRGGBB` en [Color] opaque.
Color garageHex(String hex) =>
    Color(int.parse('FF${hex.replaceFirst('#', '')}', radix: 16));

/// Liste intégrée de pays (code ISO alpha-2, nom français) pour le drapeau.
const List<(String, String)> kGarageCountries = [
  ('FR', 'France'),
  ('BE', 'Belgique'),
  ('CH', 'Suisse'),
  ('LU', 'Luxembourg'),
  ('MC', 'Monaco'),
  ('DE', 'Allemagne'),
  ('ES', 'Espagne'),
  ('IT', 'Italie'),
  ('PT', 'Portugal'),
  ('GB', 'Royaume-Uni'),
  ('IE', 'Irlande'),
  ('NL', 'Pays-Bas'),
  ('AT', 'Autriche'),
  ('DK', 'Danemark'),
  ('SE', 'Suède'),
  ('NO', 'Norvège'),
  ('FI', 'Finlande'),
  ('IS', 'Islande'),
  ('PL', 'Pologne'),
  ('CZ', 'Tchéquie'),
  ('SK', 'Slovaquie'),
  ('HU', 'Hongrie'),
  ('RO', 'Roumanie'),
  ('BG', 'Bulgarie'),
  ('GR', 'Grèce'),
  ('HR', 'Croatie'),
  ('SI', 'Slovénie'),
  ('RS', 'Serbie'),
  ('UA', 'Ukraine'),
  ('RU', 'Russie'),
  ('TR', 'Turquie'),
  ('US', 'États-Unis'),
  ('CA', 'Canada'),
  ('MX', 'Mexique'),
  ('BR', 'Brésil'),
  ('AR', 'Argentine'),
  ('CL', 'Chili'),
  ('CO', 'Colombie'),
  ('PE', 'Pérou'),
  ('MA', 'Maroc'),
  ('DZ', 'Algérie'),
  ('TN', 'Tunisie'),
  ('EG', 'Égypte'),
  ('SN', 'Sénégal'),
  ('CI', "Côte d'Ivoire"),
  ('CM', 'Cameroun'),
  ('ML', 'Mali'),
  ('BF', 'Burkina Faso'),
  ('NG', 'Nigéria'),
  ('GH', 'Ghana'),
  ('KE', 'Kenya'),
  ('ET', 'Éthiopie'),
  ('ZA', 'Afrique du Sud'),
  ('CD', 'Congo (RDC)'),
  ('MG', 'Madagascar'),
  ('JP', 'Japon'),
  ('CN', 'Chine'),
  ('KR', 'Corée du Sud'),
  ('IN', 'Inde'),
  ('ID', 'Indonésie'),
  ('TH', 'Thaïlande'),
  ('VN', 'Viêt Nam'),
  ('PH', 'Philippines'),
  ('MY', 'Malaisie'),
  ('SG', 'Singapour'),
  ('PK', 'Pakistan'),
  ('BD', 'Bangladesh'),
  ('SA', 'Arabie saoudite'),
  ('AE', 'Émirats arabes unis'),
  ('QA', 'Qatar'),
  ('IL', 'Israël'),
  ('LB', 'Liban'),
  ('IR', 'Iran'),
  ('IQ', 'Irak'),
  ('AU', 'Australie'),
  ('NZ', 'Nouvelle-Zélande'),
];

/// Écran "Garage" : personnalisation du véhicule affiché sur la carte.
///
/// L'utilisateur choisit forme, roues, couleur carrosserie, couleur jantes,
/// néon (underglow) et accessoire (topper). Chaque élément est achetable aux
/// points OU en argent réel, et possédé à vie.
///
/// Avec [focusBody] non nul, on personnalise CE véhicule : la forme est fixée
/// (catégorie "Forme" masquée) et équipée au premier affichage.
class GarageScreen extends ConsumerStatefulWidget {
  const GarageScreen({super.key, this.focusBody});

  /// Carrosserie fixée pour ce garage (mode "par véhicule").
  final Skin? focusBody;

  @override
  ConsumerState<GarageScreen> createState() => _GarageScreenState();
}

class _GarageScreenState extends ConsumerState<GarageScreen> {
  // Catégorie affichée dans la liste du bas.
  late SkinKind _category;
  bool _focusApplied = false;

  @override
  void initState() {
    super.initState();
    // En mode focalisé, la forme est fixe : on démarre sur les roues.
    _category =
        widget.focusBody != null ? SkinKind.vehicleWheel : SkinKind.vehicleBody;
    // Équipe la carrosserie du véhicule ciblé, une seule fois.
    if (widget.focusBody != null && !_focusApplied) {
      _focusApplied = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ref.read(economyProvider.notifier).equip(widget.focusBody!);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final asyncState = ref.watch(economyProvider);
    final title = widget.focusBody?.name ?? 'Garage';
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: asyncState.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (state) => _buildContent(context, ref, state),
      ),
    );
  }

  /// Aperçu du véhicule pour le combo courant, en substituant éventuellement
  /// l'option [overrideKind] par [overridePayload].
  VehiclePreview _preview(
    EconomyState state,
    double size, {
    SkinKind? overrideKind,
    String? overridePayload,
  }) {
    String payloadOf(SkinKind kind) =>
        (overrideKind == kind && overridePayload != null)
            ? overridePayload
            : state.equippedSkin(kind).payload;

    return VehiclePreview(
      body: payloadOf(SkinKind.vehicleBody),
      wheel: payloadOf(SkinKind.vehicleWheel),
      wheelColorHex: payloadOf(SkinKind.vehicleWheelColor),
      colorHex: payloadOf(SkinKind.vehicleColor),
      underglow: payloadOf(SkinKind.vehicleUnderglow),
      topper: payloadOf(SkinKind.vehicleTopper),
      flagCountry: state.flagCountry,
      size: size,
    );
  }

  Widget _buildContent(BuildContext context, WidgetRef ref, EconomyState state) {
    final scheme = Theme.of(context).colorScheme;

    // Carrosserie non composable (sprite ou modèle 3D) : roues et jantes sont
    // intégrées au modèle, inutile de les personnaliser.
    final bodyPayload = state.equippedSkin(SkinKind.vehicleBody).payload;
    // Modèle 3D baké : SEULE la couleur de carrosserie s'applique (roues, néon,
    // accessoire sont figés dans l'image). Un sprite 2D, lui, accepte néon et
    // accessoire (dessinés par-dessus), mais pas les roues.
    final is3d = carKit3dModel(bodyPayload) != null;
    final nonComposable = bodyHasSprite(bodyPayload) || is3d;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // --- Aperçu live du véhicule actuellement équipé ---
        Center(child: _bigPreview(state)),
        const SizedBox(height: 8),
        Center(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.stars_rounded, color: scheme.primary, size: 20),
              const SizedBox(width: 6),
              Text(
                '${state.wallet.points} pts',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // --- Couleur carrosserie ---
        Text('Carrosserie', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 8),
        _buildColorRow(context, ref, state, SkinKind.vehicleColor),
        const SizedBox(height: 16),

        // --- Couleur jantes (masquée sur carrosserie non composable) ---
        if (!nonComposable) ...[
          Text('Jantes', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          _buildColorRow(context, ref, state, SkinKind.vehicleWheelColor),
          const SizedBox(height: 16),
        ],

        // --- Sélecteur de catégorie ---
        _buildCategorySelector(context, nonComposable, is3d),
        const SizedBox(height: 12),

        // --- Liste des options de la catégorie sélectionnée ---
        ..._buildCategoryTiles(context, ref, state, nonComposable, is3d),
      ],
    );
  }

  /// Grand aperçu du véhicule équipé : modèle 3D live si la carrosserie en a
  /// un, sinon aperçu 2D composé.
  Widget _bigPreview(EconomyState state) {
    final model = carKit3dModel(state.equippedSkin(SkinKind.vehicleBody).payload);
    if (model != null) {
      return Vehicle3dView(
        model: model,
        color: vehicleColorName(state.equippedSkin(SkinKind.vehicleColor).payload),
        size: 200,
      );
    }
    return _preview(state, 180);
  }

  /// Sélecteur de catégorie scrollable (tient sur une largeur de téléphone).
  ///
  /// La catégorie "Forme" est masquée en mode focalisé (carrosserie fixe),
  /// "Roues" est masquée sur une carrosserie non composable (roues intégrées).
  Widget _buildCategorySelector(
      BuildContext context, bool nonComposable, bool is3d) {
    final entries = <(SkinKind, String)>[
      if (widget.focusBody == null) (SkinKind.vehicleBody, 'Forme'),
      if (!nonComposable) (SkinKind.vehicleWheel, 'Roues'),
      // Néon et accessoire : impossibles sur un modèle 3D baké.
      if (!is3d) (SkinKind.vehicleUnderglow, 'Néon'),
      if (!is3d) (SkinKind.vehicleTopper, 'Accessoire'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (kind, label) in entries) ...[
            ChoiceChip(
              label: Text(label),
              selected: _category == kind,
              onSelected: (_) => setState(() => _category = kind),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  /// Rangée horizontale scrollable de pastilles de couleur pour [kind].
  Widget _buildColorRow(
    BuildContext context,
    WidgetRef ref,
    EconomyState state,
    SkinKind kind,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final equipped = state.equippedSkin(kind);
    final colors = skinsOfKind(kind);

    return SizedBox(
      height: 74,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: colors.length,
        separatorBuilder: (_, __) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final skin = colors[i];
          final owned = state.isOwned(skin.id);
          final selected = skin.id == equipped.id;
          final color = garageHex(skin.payload);

          return GestureDetector(
            onTap: () {
              if (owned) {
                ref.read(economyProvider.notifier).equip(skin);
              } else {
                _acquire(context, ref, skin);
              }
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? scheme.primary : scheme.outlineVariant,
                      width: selected ? 3 : 1,
                    ),
                  ),
                  alignment: Alignment.center,
                  // Cadenas sur les couleurs non possédées.
                  child: owned
                      ? (selected
                          ? const Icon(Icons.check,
                              color: Colors.white, size: 20)
                          : null)
                      : Container(
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: const Icon(
                            Icons.lock,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                ),
                // Prix affiché sous les couleurs non possédées.
                if (!owned) ...[
                  const SizedBox(height: 2),
                  Text(
                    skin.buyableWithPoints
                        ? '${skin.pricePoints} pts'
                        : (skin.premiumLabel ?? ''),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  /// Tuiles de la catégorie sélectionnée (forme, roues, néon, accessoire).
  List<Widget> _buildCategoryTiles(
    BuildContext context,
    WidgetRef ref,
    EconomyState state,
    bool nonComposable,
    bool is3d,
  ) {
    // Modèle 3D : aucune catégorie d'options (seule la couleur, au-dessus).
    if (is3d && _category != SkinKind.vehicleBody) return const [];
    // Si "Roues" est masquée, bascule sur une catégorie visible.
    final kind = (nonComposable && _category == SkinKind.vehicleWheel)
        ? SkinKind.vehicleUnderglow
        : _category;
    final equipped = state.equippedSkin(kind);
    final skins = skinsOfKind(kind);

    final tiles = <Widget>[];
    for (final skin in skins) {
      final owned = state.isOwned(skin.id);
      final isEquipped = skin.id == equipped.id;

      tiles.add(
        Card(
          child: ListTile(
            leading: _preview(
              state,
              48,
              overrideKind: kind,
              overridePayload: skin.payload,
            ),
            title: Text(skin.name),
            trailing:
                _buildTrailing(context, ref, state, skin, owned, isEquipped),
          ),
        ),
      );

      // Choix du drapeau pour l'option 'flag' (ou le drapeau déjà équipé).
      final showFlagPicker = kind == SkinKind.vehicleTopper &&
          skin.payload == 'flag' &&
          (isEquipped || owned);
      if (showFlagPicker) {
        tiles.add(
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 4),
              child: TextButton.icon(
                icon: Text(flagEmoji(state.flagCountry)),
                label: const Text('Choisir le drapeau'),
                onPressed: () => _pickFlag(context, ref),
              ),
            ),
          ),
        );
      }
    }
    return tiles;
  }

  /// Logique du trailing d'une tuile : équipé / possédé / achetable.
  Widget _buildTrailing(
    BuildContext context,
    WidgetRef ref,
    EconomyState state,
    Skin skin,
    bool owned,
    bool isEquipped,
  ) {
    if (isEquipped) {
      return const Icon(Icons.check_circle, color: Color(0xFF1BB552));
    }
    if (owned) {
      return FilledButton.tonal(
        onPressed: () => ref.read(economyProvider.notifier).equip(skin),
        child: const Text('Équiper'),
      );
    }

    // Non possédé : actions d'achat (points et/ou argent).
    final canAfford = state.wallet.canAffordPoints(skin);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (skin.buyableWithPoints)
          OutlinedButton(
            onPressed: canAfford ? () => _acquire(context, ref, skin) : null,
            child: Text('${skin.pricePoints} pts'),
          ),
        if (skin.buyableWithPoints && skin.buyableWithMoney)
          const SizedBox(width: 8),
        if (skin.buyableWithMoney)
          FilledButton.icon(
            onPressed: () => _comingSoon(context),
            icon: const Icon(Icons.lock, size: 16),
            label: Text(skin.premiumLabel ?? 'Acheter'),
          ),
      ],
    );
  }

  /// Ouvre un sélecteur de pays recherchable et enregistre le choix.
  Future<void> _pickFlag(BuildContext context, WidgetRef ref) async {
    final code = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _FlagPickerSheet(),
    );
    if (code != null) {
      await ref.read(economyProvider.notifier).setFlagCountry(code);
    }
  }

  /// Ouvre une confirmation d'achat avant toute acquisition : jamais d'achat
  /// silencieux. Affiche le prix (points et/ou argent réel).
  Future<void> _acquire(BuildContext context, WidgetRef ref, Skin skin) async {
    final canAfford = ref.read(economyProvider).value!.wallet.canAffordPoints(skin);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(skin.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (skin.buyableWithPoints) Text('${skin.pricePoints} points'),
            if (skin.buyableWithMoney && skin.premiumLabel != null)
              Text(skin.premiumLabel!),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Annuler'),
          ),
          if (skin.buyableWithPoints)
            FilledButton(
              onPressed: canAfford
                  ? () async {
                      Navigator.of(dialogContext).pop();
                      final ok = await ref
                          .read(economyProvider.notifier)
                          .buyWithPoints(skin);
                      if (ok) {
                        await ref.read(economyProvider.notifier).equip(skin);
                      }
                    }
                  : null,
              child: Text('Acheter (${skin.pricePoints} pts)'),
            ),
          if (skin.buyableWithMoney)
            FilledButton.tonal(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _comingSoon(context);
              },
              child: Text(skin.premiumLabel ?? 'Acheter'),
            ),
        ],
      ),
    );
  }

  /// Achat intégré non encore câblé.
  void _comingSoon(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Achat intégré bientôt disponible.')),
    );
  }
}

/// Feuille modale : liste de pays recherchable pour choisir le drapeau.
class _FlagPickerSheet extends StatefulWidget {
  const _FlagPickerSheet();

  @override
  State<_FlagPickerSheet> createState() => _FlagPickerSheetState();
}

class _FlagPickerSheetState extends State<_FlagPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final items = q.isEmpty
        ? kGarageCountries
        : kGarageCountries
            .where((c) =>
                c.$2.toLowerCase().contains(q) ||
                c.$1.toLowerCase().contains(q))
            .toList();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.7,
          child: Column(
            children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Rechercher un pays',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => _query = v),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final (code, nom) = items[i];
                    return ListTile(
                      leading: Text(
                        flagEmoji(code),
                        style: const TextStyle(fontSize: 24),
                      ),
                      title: Text(nom),
                      trailing: Text(code),
                      onTap: () => Navigator.of(context).pop(code),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
