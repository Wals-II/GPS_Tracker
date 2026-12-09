import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/marker_kind.dart';
import 'package:gps_tracker/core/sound_mode.dart';
import 'package:gps_tracker/data/database.dart';
import 'package:gps_tracker/features/map/map_controller.dart';
import 'package:gps_tracker/features/markers/marker_controller.dart';
import 'package:gps_tracker/features/nav/voice_service.dart';
import 'package:gps_tracker/providers.dart';

import 'support/scripted_location.dart';

void main() {
  late ScriptedLocationService gps;
  late RecordingVoiceService voice;
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    gps = ScriptedLocationService();
    voice = RecordingVoiceService();
    db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        permissionFlowProvider.overrideWithValue(GrantedPermissionFlow()),
        locationServiceProvider.overrideWithValue(gps),
        voiceServiceProvider.overrideWithValue(voice),
      ],
    );
    // Instancie le contrôleur d'alerte pour que son écoute tourne.
    container.listen(markerAlertProvider, (_, __) {});
    addTearDown(container.dispose);
  });

  // Passe sur un repère police posé à l'instant, dans le mode sonore donné,
  // et rend le service vocal pour inspection.
  Future<RecordingVoiceService> passOverMarker(SoundMode mode) async {
    container.read(soundModeProvider.notifier).state = mode;
    await container.read(markerRepositoryProvider).add(
          lat: 48.8600,
          lon: 2.3500,
          kind: MarkerKind.police,
        );
    // Le flux de repères doit avoir émis avant qu'on bouge.
    await container.read(markersProvider.future);

    await container.read(trackingProvider.notifier).enableLocation();
    gps.push(
      GeoSample(
        lat: 48.8600,
        lon: 2.3500,
        accuracyM: 6,
        recordedAt: DateTime.utc(2026, 1, 1),
        speedMps: 10,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    return voice;
  }

  test('mode voix : le repère est annoncé, aucun bip', () async {
    final v = await passOverMarker(SoundMode.voice);
    expect(v.spoken, isNotEmpty);
    expect(v.chimes, 0);
  });

  test('mode bip : un bip, aucune parole', () async {
    final v = await passOverMarker(SoundMode.chime);
    expect(v.chimes, 1);
    expect(v.spoken, isEmpty);
  });

  test('mode muet : ni parole ni bip', () async {
    final v = await passOverMarker(SoundMode.silent);
    expect(v.spoken, isEmpty);
    expect(v.chimes, 0);
  });
}
