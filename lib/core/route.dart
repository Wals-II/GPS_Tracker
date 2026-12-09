/// Modèle d'itinéraire — pur, sans réseau ni Flutter.
///
/// Ce fichier décrit un itinéraire **déjà décodé**. Le dialogue HTTP et le
/// format des moteurs (Valhalla, OSRM…) vivent dans `lib/routing/`, jamais
/// ici : c'est ce qui garde `core/` testable sans binding ni connexion.
library;

import 'dart:math' as math;

import 'format.dart';
import 'lane_guidance.dart';
import 'maneuver_type.dart';

/// Un point d'itinéraire. Volontairement distinct de `GeoSample` : un point
/// de tracé calculé n'a ni précision ni horodatage.
class RoutePoint {
  const RoutePoint(this.lat, this.lon);

  final double lat;
  final double lon;

  @override
  String toString() => '($lat, $lon)';
}

/// Préférences de calcul, telles que l'utilisateur les exprime.
///
/// Traduites en paramètres moteur par l'implémentation de `RoutingService`.
class RouteOptions {
  const RouteOptions({
    this.profile = RouteProfile.car,
    this.avoidTolls = false,
    this.avoidHighways = false,
    this.avoidFerries = false,
    this.preferShortest = false,
    this.alternatives = 0,
  });

  final RouteProfile profile;

  /// Éviter les péages. Chez Valhalla c'est un curseur 0–1, pas un booléen :
  /// 0 = fuir, 0.5 = neutre. On n'expose que les deux extrêmes.
  final bool avoidTolls;
  final bool avoidHighways;
  final bool avoidFerries;

  /// Optimiser la distance plutôt que le temps.
  final bool preferShortest;

  /// Nombre d'itinéraires alternatifs souhaités en plus du principal.
  final int alternatives;

  RouteOptions copyWith({
    RouteProfile? profile,
    bool? avoidTolls,
    bool? avoidHighways,
    bool? avoidFerries,
    bool? preferShortest,
    int? alternatives,
  }) =>
      RouteOptions(
        profile: profile ?? this.profile,
        avoidTolls: avoidTolls ?? this.avoidTolls,
        avoidHighways: avoidHighways ?? this.avoidHighways,
        avoidFerries: avoidFerries ?? this.avoidFerries,
        preferShortest: preferShortest ?? this.preferShortest,
        alternatives: alternatives ?? this.alternatives,
      );
}

enum RouteProfile {
  car('auto', 'Voiture'),
  motorcycle('motorcycle', 'Moto'),
  bicycle('bicycle', 'Vélo'),
  pedestrian('pedestrian', 'À pied');

  const RouteProfile(this.costing, this.label);

  /// Nom du profil côté moteur (terminologie Valhalla).
  final String costing;
  final String label;
}

/// Une instruction de guidage.
class Maneuver {
  const Maneuver({
    required this.instruction,
    required this.distanceM,
    required this.duration,
    this.streetNames = const [],
    this.verbalInstruction,
    this.beginPointIndex = 0,
    this.typeCode,
    this.roundaboutExit,
    this.sign,
    this.lanes = const [],
  });

  /// Texte affichable, déjà localisé par le moteur.
  final String instruction;

  /// Phrase à prononcer avant la manœuvre. Distincte du texte affiché :
  /// « tournez à droite dans 200 mètres » contre « Tournez à droite ».
  final String? verbalInstruction;

  final List<String> streetNames;
  final double distanceM;
  final Duration duration;

  /// Index du premier point de `NavRoute.points` couvert par la manœuvre.
  final int beginPointIndex;

  /// Numéro de sortie d'un rond-point, à partir de 1.
  ///
  /// Sans lui, l'annonce se réduit à « prenez le rond-point » — ce qui ne
  /// dit pas l'essentiel. Le serveur le fournit (`roundabout_exit_count`) ;
  /// il n'était simplement pas lu.
  final int? roundaboutExit;

  /// Ce qui est écrit sur les panneaux de direction, quand il y en a.
  final ManeuverSign? sign;

  /// Voies de l'approche, avec les flèches et celle(s) à prendre. Vide quand
  /// OSM ne renseigne pas les voies — le cas le plus fréquent hors grands axes.
  final List<Lane> lanes;

  /// Type de manœuvre, déduit du code moteur.
  ManeuverType get type => ManeuverType.fromValhalla(typeCode);

  /// Code de manœuvre renvoyé par le moteur.
  ///
  /// Conservé brut : déduire l'icône du texte français de l'instruction est
  /// fragile — une reformulation côté serveur, ou une autre langue, casse le
  /// rapprochement. Le code, lui, est stable.
  final int? typeCode;
}

/// Contenu d'un panneau de direction.
///
/// Sur autoroute et voie rapide, c'est ce qui est écrit sur le panneau qui
/// permet de choisir sa voie — « sortie 5, Saint-Cyr-l'École » se reconnaît
/// d'un coup d'œil, là où « tournez à droite » ne correspond à rien de
/// visible. Relevé sur le serveur FOSSGIS, donc disponible.
class ManeuverSign {
  const ManeuverSign({
    this.exitNumber,
    this.branches = const [],
    this.towards = const [],
  });

  /// Numéro de sortie, tel qu'écrit sur le panneau.
  final String? exitNumber;

  /// Routes desservies : « N 12 », « A 86 ».
  final List<String> branches;

  /// Villes annoncées : « Rambouillet », « Dreux ».
  final List<String> towards;

  bool get isEmpty =>
      exitNumber == null && branches.isEmpty && towards.isEmpty;

  /// Première destination annoncée : celle qui sert à reconnaître le
  /// panneau. Les suivantes allongent sans aider.
  String? get firstToward => towards.isEmpty ? null : towards.first;
}

/// Un itinéraire calculé de bout en bout.
/// Portion encombrée d'un itinéraire, repérée par des index dans [NavRoute.points].
/// [severity] va de 1 (léger) à 4 (bloqué) ; 0 = fluide.
class CongestionSection {
  const CongestionSection({
    required this.startIndex,
    required this.endIndex,
    required this.severity,
  });

  final int startIndex;
  final int endIndex;
  final int severity;
}

class NavRoute {
  const NavRoute({
    required this.points,
    required this.distanceM,
    required this.duration,
    this.maneuvers = const [],
    this.hasTolls = false,
    this.hasFerries = false,
    this.trafficDelay = Duration.zero,
    this.congestion = const [],
  });

  final List<RoutePoint> points;
  final List<Maneuver> maneuvers;
  final double distanceM;
  final Duration duration;

  /// Rapporté par le moteur : permet d'avertir même quand l'utilisateur n'a
  /// pas demandé à éviter les péages.
  final bool hasTolls;
  final bool hasFerries;

  /// Retard dû au trafic, compris dans [duration] (0 si source sans trafic).
  final Duration trafficDelay;

  /// Portions encombrées du tracé, à colorer sur la carte (vide si pas de
  /// source trafic).
  final List<CongestionSection> congestion;

  bool get isEmpty => points.length < 2;

  String get distanceLabel => formatDistance(distanceM);

  /// Étiquette d'un itinéraire par rapport aux autres proposés :
  /// « Rapide » (durée la plus courte), « Court » (distance la plus courte),
  /// « Péage » (emprunte un péage), sinon « Autre ». Pur : sert à distinguer
  /// les chemins en vue d'ensemble sans relancer le moindre calcul.
  static String tag(NavRoute route, List<NavRoute> all) {
    if (all.length <= 1) return 'Itinéraire';
    final fastest = all.reduce((a, b) => a.duration <= b.duration ? a : b);
    final shortest = all.reduce((a, b) => a.distanceM <= b.distanceM ? a : b);
    if (identical(route, fastest)) return 'Rapide';
    if (identical(route, shortest)) return 'Court';
    if (route.hasTolls) return 'Péage';
    return 'Autre';
  }

  String get durationLabel => formatDuration(duration);

  /// Heure d'arrivée estimée, calculée à partir d'un instant donné.
  ///
  /// L'instant est un paramètre et non `DateTime.now()` pour que le calcul
  /// reste pur et testable.
  DateTime etaFrom(DateTime now) => now.add(duration);

  /// Itinéraire de repli en ligne droite.
  ///
  /// Sert au mode démo et aux tests : aucune requête réseau, mais un objet
  /// de forme correcte. La vitesse supposée est volontairement grossière.
  factory NavRoute.straightLine(
    RoutePoint from,
    RoutePoint to, {
    double assumedSpeedMps = 13.9, // 50 km/h
  }) {
    final d = distanceBetween(from, to);
    return NavRoute(
      points: [from, to],
      distanceM: d,
      duration: Duration(seconds: (d / assumedSpeedMps).round()),
      maneuvers: [
        Maneuver(
          instruction: 'Rejoindre la destination',
          distanceM: d,
          duration: Duration(seconds: (d / assumedSpeedMps).round()),
        ),
      ],
    );
  }
}

const double _earthRadiusM = 6371000.0;

/// Distance orthodromique entre deux points d'itinéraire, en mètres.
double distanceBetween(RoutePoint a, RoutePoint b) {
  final dLat = _rad(b.lat - a.lat);
  final dLon = _rad(b.lon - a.lon);
  final h = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_rad(a.lat)) *
          math.cos(_rad(b.lat)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * _earthRadiusM * math.atan2(math.sqrt(h), math.sqrt(1 - h));
}

double _rad(double deg) => deg * math.pi / 180.0;

/// Longueur cumulée d'une polyligne, en mètres.
double polylineLength(List<RoutePoint> points) {
  var total = 0.0;
  for (var i = 1; i < points.length; i++) {
    total += distanceBetween(points[i - 1], points[i]);
  }
  return total;
}
