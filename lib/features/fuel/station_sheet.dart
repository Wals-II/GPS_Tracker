import 'package:flutter/material.dart';

import '../../core/fuel_station.dart';

/// Fiche d'une station touchée sur la carte : ville, prix par carburant et date
/// de mise à jour. JAMAIS la marque de l'enseigne — on affiche des prix, pas une
/// publicité. Fermée en balayant vers le bas.
Future<void> showStationInfo(BuildContext context, FuelStation station) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (_) => _StationSheet(station),
  );
}

/// Formate un prix en « 1,86 €/L » (virgule décimale française).
String _priceLabel(double price) =>
    '${price.toStringAsFixed(3).replaceAll('.', ',')} €/L';

/// Date courte « le 17/09/2026 ».
String _dateLabel(DateTime d) =>
    'le ${d.day.toString().padLeft(2, '0')}/'
    '${d.month.toString().padLeft(2, '0')}/${d.year}';

class _StationSheet extends StatelessWidget {
  const _StationSheet(this.station);

  final FuelStation station;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Carburants présents, dans l'ordre d'affichage habituel.
    final codes =
        kFuelCodes.where((c) => station.prices.containsKey(c)).toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.local_gas_station, color: Color(0xFF1B7F3B)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    station.city ?? 'Station-service',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (codes.isEmpty)
              Text('Aucun prix disponible', style: theme.textTheme.bodyMedium)
            else
              for (final code in codes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(fuelLabel(code), style: theme.textTheme.bodyLarge),
                      Text(
                        _priceLabel(station.prices[code]!),
                        style: theme.textTheme.titleMedium,
                      ),
                    ],
                  ),
                ),
            if (station.updatedAt != null) ...[
              const SizedBox(height: 12),
              Text(
                'Mis à jour ${_dateLabel(station.updatedAt!)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
