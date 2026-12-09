import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/marker_confidence.dart';
import '../../core/marker_kind.dart';
import '../../providers.dart';
import 'marker_sheet.dart';

/// Liste des repères personnels, pour les relire et les supprimer.
class MarkersScreen extends ConsumerWidget {
  const MarkersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final markers = ref.watch(markersProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Mes repères')),
      body: markers.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur de lecture : $e')),
        data: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Aucun repère.\n'
                  'Depuis la carte, pose un repère à ta position : '
                  'virage dangereux, sortie d’école, travaux récurrents.\n\n'
                  'Ils restent sur cet appareil et ne sont jamais partagés.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return ListView.separated(
            itemCount: list.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final m = list[i];
              final kind = MarkerKind.fromId(m.kind);
              return Dismissible(
                key: ValueKey(m.id),
                direction: DismissDirection.endToStart,
                background: Container(
                  color: Theme.of(context).colorScheme.error,
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 24),
                  child: const Icon(Icons.delete, color: Colors.white),
                ),
                onDismissed: (_) async {
                  final messenger = ScaffoldMessenger.of(context);
                  final repo = ref.read(markerRepositoryProvider);
                  await repo.delete(m.id);

                  messenger
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text('${kind.label} supprimé'),
                        action: SnackBarAction(
                          label: 'Annuler',
                          onPressed: () => repo.add(
                            lat: m.lat,
                            lon: m.lon,
                            kind: kind,
                            note: m.note,
                            at: m.createdAt,
                          ),
                        ),
                      ),
                    );
                },
                child: Builder(
                  builder: (context) {
                    final now = DateTime.now();
                    final tu = !worthAlerting(kind, m.createdAt, now);
                    final age = freshnessLabel(m.createdAt, now);

                    return ListTile(
                      // Estompé quand le repère ne déclenche plus d'alerte :
                      // il est toujours là, mais il ne dit plus rien, et
                      // l'afficher comme neuf serait mentir.
                      leading: Opacity(
                        opacity: tu ? 0.4 : 1,
                        child: Icon(iconForMarker(kind)),
                      ),
                      title: Text(
                        kind.label,
                        style: TextStyle(
                          color:
                              tu ? Theme.of(context).colorScheme.outline : null,
                        ),
                      ),
                      subtitle: Text(
                        [
                          if (m.note?.isNotEmpty == true) m.note!,
                          // L'âge en clair plutôt qu'un chiffre de confiance :
                          // « il y a 2 h » se juge tout de suite.
                          tu ? '$age — ne déclenche plus d’alerte' : age,
                          _stamp(m.createdAt),
                        ].join('\n'),
                      ),
                      isThreeLine: true,
                    );
                  },
                ),
              );
            },
          );
        },
      ),
    );
  }

  static String _stamp(DateTime at) =>
      DateFormat('d MMM yyyy, HH:mm', 'fr_FR').format(at);
}
