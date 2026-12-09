/// Récupération des stations-service françaises et de leurs prix du jour.
///
/// Source : open data officiel (data.economie.gouv.fr / Opendatasoft), gratuit,
/// sans clé, mis à jour quotidiennement. On ne lit que position, ville et prix
/// — jamais la marque de l'enseigne.
library;

import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/fuel_station.dart';

class FuelStationService {
  FuelStationService(this._client);

  final http.Client _client;

  static const _base =
      'https://data.economie.gouv.fr/api/records/1.0/search/';
  static const _dataset = 'prix-des-carburants-en-france-flux-instantane-v2';

  /// Stations autour d'un point, dans un rayon (mètres). En cas d'échec réseau
  /// ou de réponse illisible : liste vide, jamais d'exception.
  Future<List<FuelStation>> around({
    required double lat,
    required double lon,
    int radiusM = 8000,
  }) async {
    try {
      final uri = Uri.parse(_base).replace(queryParameters: {
        'dataset': _dataset,
        'geofilter.distance': '$lat,$lon,$radiusM',
        'rows': '200',
      });
      final res = await _client.get(uri);
      if (res.statusCode != 200) return const [];
      final body = jsonDecode(res.body);
      if (body is! Map<String, dynamic>) return const [];
      return parseStationsOds(body);
    } catch (_) {
      // Réseau coupé, JSON inattendu, quota : on ne casse jamais la carte.
      return const [];
    }
  }
}
