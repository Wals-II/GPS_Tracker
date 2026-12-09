import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/place.dart';
import '../../core/route.dart';
import '../../data/database.dart';
import '../../data/favourite_repository.dart';
import '../../providers.dart';

/// Recherche d'une destination par texte.
///
/// Renvoie le [Place] choisi via `Navigator.pop`, ou `null` si l'utilisateur
/// abandonne. L'écran ne calcule aucun itinéraire : c'est l'appelant qui
/// décide quoi faire du lieu.
class DestinationSearchScreen extends ConsumerStatefulWidget {
  const DestinationSearchScreen({super.key});

  @override
  ConsumerState<DestinationSearchScreen> createState() =>
      _DestinationSearchScreenState();
}

class _DestinationSearchScreenState
    extends ConsumerState<DestinationSearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();

  Timer? _debounce;
  List<Place> _results = const [];
  bool _searching = false;
  bool _failed = false;
  String _lastQuery = '';

  /// Une requête par frappe saturerait un serveur gratuit et ferait clignoter
  /// la liste. 350 ms est le palier où la saisie reste réactive.
  static const _debounceDelay = Duration(milliseconds: 350);

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    if (value.trim().length < 2) {
      setState(() {
        _results = const [];
        _searching = false;
      });
      return;
    }
    _debounce = Timer(_debounceDelay, () => _run(value));
  }

  Future<void> _run(String query) async {
    setState(() => _searching = true);
    final near = ref.read(currentRoutePointProvider);
    final outcome = await ref
        .read(geocodingServiceProvider)
        .searchDetailed(query, near: near);

    // Une réponse lente ne doit pas écraser une frappe plus récente.
    if (!mounted || _controller.text != query) return;
    setState(() {
      _results = outcome.places;
      _failed = outcome.failed;
      _searching = false;
      _lastQuery = query;
    });
  }

  /// Enregistre le lieu comme Domicile ou Travail, sans quitter l'écran.
  Future<void> _setFavourite(FavouriteSlot slot, Place place) async {
    await ref.read(favouriteRepositoryProvider).set(
          slot,
          lat: place.point.lat,
          lon: place.point.lon,
          name: place.name,
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${slot.label} : ${place.name}')),
    );
  }

  /// Le favori dont le slot correspond, ou `null` s'il n'est pas défini.
  Favourite? _favouriteFor(List<Favourite> all, FavouriteSlot slot) {
    for (final f in all) {
      if (f.slot == slot.id) return f;
    }
    return null;
  }

  /// Barre d'accès rapide aux favoris, sur l'écran d'accueil de la recherche.
  Widget _favouritesBar() {
    final favourites = ref.watch(favouritesProvider).valueOrNull ?? const [];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Wrap(
        spacing: 8,
        children: [
          for (final slot in FavouriteSlot.values)
            _favouriteChip(slot, _favouriteFor(favourites, slot)),
        ],
      ),
    );
  }

  Widget _favouriteChip(FavouriteSlot slot, Favourite? fav) {
    final icon = slot == FavouriteSlot.home ? Icons.home : Icons.work;
    if (fav == null) {
      // Non défini : on ne peut pas y aller, mais on dit comment le définir.
      return ActionChip(
        avatar: Icon(icon, size: 18),
        label: Text('${slot.label} —'),
        onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Cherchez un lieu, puis ⋮ → « Définir comme ${slot.label} ».',
            ),
          ),
        ),
      );
    }
    return ActionChip(
      avatar: Icon(icon, size: 18),
      label: Text(slot.label),
      onPressed: () => Navigator.of(context).pop(
        Place(point: RoutePoint(fav.lat, fav.lon), name: fav.name ?? slot.label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          focusNode: _focus,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: _onChanged,
          onSubmitted: _run,
          decoration: InputDecoration(
            hintText: 'Adresse, lieu, ville…',
            border: InputBorder.none,
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _controller.clear();
                      _onChanged('');
                      _focus.requestFocus();
                    },
                  ),
          ),
        ),
      ),
      body: switch ((_searching, _results.isEmpty, _lastQuery.isEmpty)) {
        (true, true, _) => const Center(child: CircularProgressIndicator()),
        (_, true, true) => ListView(
            children: [
              _favouritesBar(),
              const Divider(height: 1),
              const _Hint(),
            ],
          ),
        // Une panne réseau affichée « aucun résultat » envoie l'utilisateur
        // corriger une saisie pourtant correcte.
        (false, true, false) => Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _failed ? Icons.cloud_off : Icons.search_off,
                    size: 40,
                    color: theme.colorScheme.outline,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _failed
                        ? 'Recherche indisponible. '
                            'Vérifie ta connexion.'
                        : 'Aucun résultat pour « $_lastQuery ».',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  if (_failed) ...[
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: () => _run(_lastQuery),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Réessayer'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        _ => ListView.separated(
            itemCount: _results.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final place = _results[i];
              return ListTile(
                leading: Icon(_iconFor(place.kind)),
                title: Text(place.name),
                subtitle: place.context == null ? null : Text(place.context!),
                onTap: () => Navigator.of(context).pop(place),
                // Enregistrer ce lieu en favori sans le prendre comme
                // destination : c'est l'inverse du tap, d'où un menu à part.
                trailing: PopupMenuButton<FavouriteSlot>(
                  icon: const Icon(Icons.star_border),
                  tooltip: 'Enregistrer en favori',
                  onSelected: (slot) => _setFavourite(slot, place),
                  itemBuilder: (_) => [
                    for (final slot in FavouriteSlot.values)
                      PopupMenuItem(
                        value: slot,
                        child: Text('Définir comme ${slot.label}'),
                      ),
                  ],
                ),
              );
            },
          ),
      },
    );
  }

  static IconData _iconFor(String? kind) => switch (kind) {
        'station' || 'bus_stop' || 'railway' => Icons.directions_transit,
        'restaurant' || 'cafe' || 'fast_food' => Icons.restaurant,
        'fuel' => Icons.local_gas_station,
        'parking' => Icons.local_parking,
        'hotel' || 'hostel' => Icons.hotel,
        'supermarket' || 'shop' => Icons.shopping_cart,
        'hospital' || 'pharmacy' => Icons.local_hospital,
        'city' || 'town' || 'village' => Icons.location_city,
        _ => Icons.place_outlined,
      };
}

class _Hint extends StatelessWidget {
  const _Hint();

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search,
                size: 48,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 16),
              Text(
                'Tape une adresse ou un lieu.\n'
                'Les résultats proches de toi arrivent en premier.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      );
}
