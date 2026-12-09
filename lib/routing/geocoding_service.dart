import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import 'package:http/http.dart' as http;

import '../core/map_tiles.dart';
import '../core/place.dart';
import '../core/route.dart';

/// Recherche de lieux par texte.
/// Résultat d'une recherche : des lieux, ou la raison de l'absence.
///
/// Sans cette distinction, une panne réseau s'affichait « Aucun résultat
/// pour Lyon » — un mensonge qui envoie l'utilisateur corriger sa saisie.
class SearchOutcome {
  const SearchOutcome.found(this.places)
      : failed = false;
  const SearchOutcome.failed()
      : places = const [],
        failed = true;

  final List<Place> places;
  final bool failed;

  bool get isEmpty => places.isEmpty && !failed;
}

abstract class GeocodingService {
  /// Retourne les lieux correspondant à [query].
  ///
  /// [near] biaise les résultats vers la position de l'utilisateur : sans
  /// lui, « gare » renvoie des gares à l'autre bout du monde.
  Future<List<Place>> search(String query, {RoutePoint? near, int limit = 8});

  /// Comme [search], mais distingue « rien trouvé » de « la requête a
  /// échoué ». L'écran a besoin de savoir lequel des deux afficher.
  Future<SearchOutcome> searchDetailed(
    String query, {
    RoutePoint? near,
    int limit = 8,
  });
}

/// Client Photon (Komoot).
///
/// Choisi plutôt que Nominatim pour une raison dirimante : la politique
/// d'usage de Nominatim **interdit explicitement** l'autocomplétion côté
/// client. Photon est conçu pour la saisie au fil de la frappe.
///
/// Le serveur public ne publie aucun quota chiffré et se réserve le droit de
/// brider un usage intensif : à auto-héberger avant toute mise en production.
class PhotonGeocodingService implements GeocodingService {
  PhotonGeocodingService(
    this._client, {
    this.baseUrl = 'https://photon.komoot.io',
    this.timeout = const Duration(seconds: 8),
  });

  final http.Client _client;
  final String baseUrl;
  final Duration timeout;

  @override
  Future<List<Place>> search(
    String query, {
    RoutePoint? near,
    int limit = 8,
  }) async =>
      (await searchDetailed(query, near: near, limit: limit)).places;

  @override
  Future<SearchOutcome> searchDetailed(
    String query, {
    RoutePoint? near,
    int limit = 8,
  }) async {
    final trimmed = query.trim();
    // Sous deux caractères, la requête ne discrimine rien : on économise
    // l'aller-retour au lieu de marteler un serveur gratuit.
    if (trimmed.length < 2) return const SearchOutcome.found([]);

    final uri = Uri.parse('$baseUrl/api').replace(
      queryParameters: {
        'q': trimmed,
        'limit': '$limit',
        'lang': 'fr',
        if (near != null) 'lat': '${near.lat}',
        if (near != null) 'lon': '${near.lon}',
      },
    );

    final http.Response response;
    try {
      response = await _client
          .get(uri, headers: const {'User-Agent': kHttpUserAgent})
          .timeout(timeout);
    } catch (e) {
      // Une recherche qui échoue ne doit pas casser la saisie : on rend
      // une liste vide et l'écran affiche « aucun résultat ». Mais on trace :
      // un échec muet a déjà coûté une heure de diagnostic.
      developer.log('recherche « $trimmed » impossible : $e', name: 'gps');
      return const SearchOutcome.failed();
    }
    if (response.statusCode != 200) {
      developer.log(
        'recherche « $trimmed » refusée : HTTP ${response.statusCode}',
        name: 'gps',
      );
      return const SearchOutcome.failed();
    }

    return SearchOutcome.found(parseResponse(utf8.decode(response.bodyBytes)));
  }

  /// Décode une réponse GeoJSON Photon.
  ///
  /// Séparé de l'envoi pour être testable sans réseau.
  static List<Place> parseResponse(String json) {
    final root = jsonDecode(json);
    if (root is! Map<String, dynamic>) return const [];
    final features = root['features'];
    if (features is! List) return const [];

    final places = <Place>[];
    for (final feature in features) {
      if (feature is! Map<String, dynamic>) continue;
      final geometry = feature['geometry'];
      if (geometry is! Map<String, dynamic>) continue;
      final coords = geometry['coordinates'];
      // GeoJSON ordonne [lon, lat] — l'inverse de l'intuition, et une source
      // classique de points au milieu de l'océan.
      if (coords is! List || coords.length < 2) continue;
      final lon = (coords[0] as num?)?.toDouble();
      final lat = (coords[1] as num?)?.toDouble();
      if (lat == null || lon == null) continue;

      final props = (feature['properties'] as Map<String, dynamic>?) ?? const {};
      final name = _nameOf(props);
      if (name.isEmpty) continue;

      places.add(
        Place(
          point: RoutePoint(lat, lon),
          name: name,
          context: _contextOf(props),
          kind: props['osm_value'] as String?,
        ),
      );
    }
    return places;
  }

  static String _nameOf(Map<String, dynamic> props) {
    final name = props['name'] as String?;
    if (name != null && name.isNotEmpty) return name;

    // Pas de nom : reconstituer une adresse « 12 rue de la Paix ».
    final street = props['street'] as String?;
    final number = props['housenumber'] as String?;
    if (street != null && street.isNotEmpty) {
      return number == null || number.isEmpty ? street : '$number $street';
    }
    return (props['city'] ?? props['county'] ?? props['state'] ?? '') as String;
  }

  static String? _contextOf(Map<String, dynamic> props) {
    final parts = <String>[
      for (final key in const ['postcode', 'city', 'state', 'country'])
        if (props[key] is String && (props[key] as String).isNotEmpty)
          props[key] as String,
    ];
    // Le nom est déjà la ville : ne pas écrire « Lyon, Lyon ».
    parts.remove(props['name']);
    return parts.isEmpty ? null : parts.join(', ');
  }
}

/// Géocodeur factice, pour le mode démo et les tests.
class FakeGeocodingService implements GeocodingService {
  FakeGeocodingService({this.results = const []});

  final List<Place> results;
  int calls = 0;
  String? lastQuery;
  RoutePoint? lastNear;

  /// Force l'échec, pour éprouver le chemin d'erreur.
  bool failing = false;

  @override
  Future<List<Place>> search(
    String query, {
    RoutePoint? near,
    int limit = 8,
  }) async =>
      (await searchDetailed(query, near: near, limit: limit)).places;

  @override
  Future<SearchOutcome> searchDetailed(
    String query, {
    RoutePoint? near,
    int limit = 8,
  }) async {
    calls++;
    lastQuery = query;
    lastNear = near;
    if (failing) return const SearchOutcome.failed();
    if (query.trim().length < 2) return const SearchOutcome.found([]);
    return SearchOutcome.found(results.take(limit).toList());
  }
}
