/// Récupération du flux communautaire live-map. Seule couche qui fait de l'I/O réseau.
///
/// Multiplateforme via le package `http` : sur Android, iOS et desktop il passe
/// par `dart:io` (aucune restriction) ; sur le web il passe par XHR, soumis au
/// CORS du navigateur. le serveur n'envoie pas d'en-têtes CORS, donc l'appel DIRECT échoue en Flutter web — il faut alors un relais (voir `relayBase`). Sur
/// mobile, la cible réelle de l'app, l'appel direct fonctionne.
library;

import 'dart:convert';
import 'package:http/http.dart' as http;

import 'mmo_source.dart';

class CommunityFeedService {
  CommunityFeedService(this._client, {this.relayBase});

  final http.Client _client;

  /// Si non nul, les requêtes passent par ce relais au lieu de la source directe.
  /// Indispensable en Flutter web (CORS). Exemple : une fonction serverless qui
  /// recopie la réponse en ajoutant `Access-Control-Allow-Origin: *`.
  /// Le relais doit accepter les mêmes paramètres de requête.
  final String? relayBase;

  /// Zone géographique demandée, calée autour d'un point (la position GPS).
  /// `halfSpanDeg` ≈ 0.05° ≈ 5–6 km de rayon : assez pour anticiper, assez
  /// petit pour rester sous la limite de 200 alertes par requête.
  Uri _url({
    required double lat,
    required double lon,
    double halfSpanDeg = 0.05,
    String env = 'row',
  }) {
    final params = {
      'top': (lat + halfSpanDeg).toString(),
      'bottom': (lat - halfSpanDeg).toString(),
      'left': (lon - halfSpanDeg).toString(),
      'right': (lon + halfSpanDeg).toString(),
      'env': env,
      'types': 'alerts,traffic',
    };
    final base = relayBase ?? 'https://www.waze.com/live-map/api/georss';
    return Uri.parse(base).replace(queryParameters: params);
  }

  /// Renvoie les repères à afficher autour de `(lat, lon)`.
  /// Lève en cas d'échec réseau ou HTTP ; l'appelant décide quoi en faire.
  Future<List<CommunityMarker>> around({
    required double lat,
    required double lon,
    double halfSpanDeg = 0.05,
    String env = 'row',
  }) async {
    final res = await _client.get(
      _url(lat: lat, lon: lon, halfSpanDeg: halfSpanDeg, env: env),
      headers: const {
        // Sur mobile/desktop ces en-têtes sont envoyés tels quels. Sur le web,
        // le navigateur impose les siens et ignore `User-Agent` : raison de
        // plus pour passer par un relais côté web.
        'User-Agent': 'Mozilla/5.0',
        'Referer': 'https://www.waze.com/live-map/',
        'Accept': 'application/json',
      },
    );
    if (res.statusCode != 200) {
      throw FeedException(res.statusCode);
    }
    final body = jsonDecode(res.body);
    if (body is! Map<String, dynamic>) return const [];
    return intentsFromFeed(body);
  }
}

class FeedException implements Exception {
  const FeedException(this.status);
  final int status;

  @override
  String toString() => status == 403
      // 403 = IP datacenter bloquée par la source. Sur un mobile en 4G ou en Wi-Fi
      // maison, l'IP est résidentielle et l'appel passe.
      ? 'Flux 403 : IP bloquée (datacenter). Depuis un mobile en 4G/Wi-Fi, ça passe.'
      : 'Le serveur a répondu $status.';
}
