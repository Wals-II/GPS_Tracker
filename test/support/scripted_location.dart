import 'dart:async';

import 'package:gps_tracker/core/geo_sample.dart';
import 'package:gps_tracker/core/location_state.dart';
import 'package:gps_tracker/location/location_service.dart';
import 'package:gps_tracker/location/permission_flow.dart';

/// Source de position pilotée à la main : on injecte exactement les fixes
/// voulus, au moment voulu. Partagée entre plusieurs fichiers de test.
class ScriptedLocationService implements LocationService {
  final _controller = StreamController<GeoSample>.broadcast();

  void push(GeoSample sample) => _controller.add(sample);

  @override
  Stream<GeoSample> watch({bool background = false}) => _controller.stream;

  @override
  Future<GeoSample> current() => _controller.stream.first;
}

/// Permission toujours accordée : on teste le chemin de données, pas l'OS.
class GrantedPermissionFlow implements PermissionFlow {
  @override
  Future<LocationStatus> request() async => LocationStatus.ready;

  @override
  Future<void> openSystemSettings() async {}

  @override
  Future<void> openLocationSettings() async {}
}
