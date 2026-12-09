import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/marker_kind.dart';
import '../../providers.dart';

/// Icône associée à une catégorie de repère.
IconData iconForMarker(MarkerKind kind) => switch (kind) {
      MarkerKind.hazard => Icons.warning_amber,
      MarkerKind.roadwork => Icons.construction,
      MarkerKind.accident => Icons.car_crash,
      MarkerKind.slippery => Icons.water_drop,
      MarkerKind.obstacle => Icons.dangerous,
      MarkerKind.narrow => Icons.compress,
      MarkerKind.school => Icons.school,
      MarkerKind.animals => Icons.pets,
      MarkerKind.police => Icons.local_police,
      MarkerKind.parking => Icons.local_parking,
      MarkerKind.favourite => Icons.star,
    };

/// Feuille de pose d'un repère.
///
/// Conçue pour être utilisable d'une main et d'un regard : une grille de
/// grandes cibles, la note est facultative et vient après.
Future<void> showAddMarkerSheet(
  BuildContext context, {
  required double lat,
  required double lon,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _AddMarkerSheet(lat: lat, lon: lon),
  );
}

class _AddMarkerSheet extends ConsumerStatefulWidget {
  const _AddMarkerSheet({required this.lat, required this.lon});

  final double lat;
  final double lon;

  @override
  ConsumerState<_AddMarkerSheet> createState() => _AddMarkerSheetState();
}

class _AddMarkerSheetState extends ConsumerState<_AddMarkerSheet> {
  final _note = TextEditingController();
  MarkerKind? _chosen;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final kind = _chosen;
    if (kind == null) return;
    await ref.read(markerRepositoryProvider).add(
          lat: widget.lat,
          lon: widget.lon,
          kind: kind,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        bottom: MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Poser un repère',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 4),
          Text(
            'Visible par toi seul. Rien n’est envoyé nulle part.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in MarkerKind.values)
                ChoiceChip(
                  selected: _chosen == kind,
                  onSelected: (_) => setState(() => _chosen = kind),
                  avatar: Icon(iconForMarker(kind), size: 18),
                  label: Text(kind.label),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Note (facultatif)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Annuler'),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _chosen == null ? null : _save,
                icon: const Icon(Icons.add_location_alt),
                label: const Text('Poser'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
