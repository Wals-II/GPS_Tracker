import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fuel.dart';
import 'fuel_controller.dart';

/// Édition du profil carburant du véhicule : type, consommation et prix.
/// Sert à estimer le coût des trajets.
class FuelProfileScreen extends ConsumerStatefulWidget {
  const FuelProfileScreen({super.key});

  @override
  ConsumerState<FuelProfileScreen> createState() => _FuelProfileScreenState();
}

class _FuelProfileScreenState extends ConsumerState<FuelProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _consoCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();

  FuelType? _type;
  bool _initialised = false;

  @override
  void dispose() {
    _consoCtrl.dispose();
    _priceCtrl.dispose();
    super.dispose();
  }

  /// Remplit les champs à partir du profil chargé, une seule fois.
  void _prefill(FuelProfile profile) {
    if (_initialised) return;
    _initialised = true;
    _type = profile.type;
    _consoCtrl.text = _fmt(profile.consumptionPer100);
    _priceCtrl.text = _fmt(profile.pricePerUnit);
  }

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toString();

  /// Accepte les virgules et les points comme séparateur décimal.
  static double? _parse(String s) =>
      double.tryParse(s.trim().replaceAll(',', '.'));

  Future<void> _save(FuelProfile current) async {
    final conso = _parse(_consoCtrl.text);
    final price = _parse(_priceCtrl.text);
    final profile = current.copyWith(
      type: _type,
      consumptionPer100: conso,
      pricePerUnit: price,
    );
    await ref.read(fuelProfileProvider.notifier).save(profile);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Profil enregistré')),
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final asyncProfile = ref.watch(fuelProfileProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Mon véhicule')),
      body: asyncProfile.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (profile) {
          _prefill(profile);
          final type = _type ?? profile.type;
          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                DropdownButtonFormField<FuelType>(
                  initialValue: type,
                  decoration: const InputDecoration(
                    labelText: 'Carburant',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    for (final t in FuelType.values)
                      DropdownMenuItem(value: t, child: Text(t.label)),
                  ],
                  onChanged: (t) => setState(() => _type = t),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _consoCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Consommation',
                    suffixText: type.consumptionUnit,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _priceCtrl,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Prix du carburant',
                    suffixText: type.unit,
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => _save(profile),
                  child: const Text('Enregistrer'),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
