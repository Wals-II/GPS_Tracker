import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/fuel.dart';
import '../../data/settings_repository.dart';
import '../../providers.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(databaseProvider)),
);

/// Profil carburant du véhicule, persistant. Lu par le choix d'itinéraire
/// (coût du trajet) et éditable dans les réglages.
class FuelProfileController extends AsyncNotifier<FuelProfile> {
  SettingsRepository get _repo => ref.read(settingsRepositoryProvider);

  static const _kType = 'fuel.type';
  static const _kConso = 'fuel.conso';
  static const _kPrice = 'fuel.price';

  @override
  Future<FuelProfile> build() async {
    final typeName = await _repo.get(_kType);
    final conso = double.tryParse(await _repo.get(_kConso) ?? '');
    final price = double.tryParse(await _repo.get(_kPrice) ?? '');
    final type = FuelType.values
        .where((t) => t.name == typeName)
        .cast<FuelType?>()
        .firstWhere((_) => true, orElse: () => null);
    const def = FuelProfile();
    return FuelProfile(
      type: type ?? def.type,
      consumptionPer100: conso ?? def.consumptionPer100,
      pricePerUnit: price ?? def.pricePerUnit,
    );
  }

  Future<void> save(FuelProfile profile) async {
    await _repo.set(_kType, profile.type.name);
    await _repo.set(_kConso, profile.consumptionPer100.toString());
    await _repo.set(_kPrice, profile.pricePerUnit.toString());
    state = AsyncData(profile);
  }
}

final fuelProfileProvider =
    AsyncNotifierProvider<FuelProfileController, FuelProfile>(
  FuelProfileController.new,
);
