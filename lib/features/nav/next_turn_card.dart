import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/current_road.dart';
import '../../core/danger_zone_alert.dart';
import '../../core/maneuver_label.dart';
import '../../core/maneuver_type.dart';
import '../../core/roundabout_geometry.dart';
import '../../core/road_sign_style.dart';
import '../../core/eta.dart';
import '../../core/then_maneuver.dart';
import '../../core/format.dart';
import 'danger_zone_controller.dart';
import 'lane_guidance_bar.dart';
import 'maneuver_icons.dart';
import '../../providers.dart';
import 'nav_controller.dart';

/// Carte de prochaine manœuvre, en haut de l'écran pendant la navigation.
///
/// Dimensionnée pour un regard de moins de deux secondes : la distance est
/// l'information la plus grosse, l'instruction vient ensuite, le nom de rue
/// en dernier. C'est l'inverse de ce qu'on écrirait dans un texte.
class NextTurnCard extends ConsumerWidget {
  const NextTurnCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(navProvider);
    if (nav is! NavRouteReady) return const SizedBox.shrink();

    final progress = nav.progress;
    final maneuver = progress?.nextManeuver;
    if (progress == null || maneuver == null) return const SizedBox.shrink();

    final label = maneuverLabel(maneuver);
    // La manœuvre d'après, quand elle suit de près : « tournez à gauche,
    // puis tout de suite à droite » se prépare, alors que l'apprendre au
    // dernier moment se subit.
    final then = chainedManeuver(nav.route.maneuvers, maneuver);

    // Angle réel de la sortie d'un rond-point, mesuré sur le tracé, pour
    // orienter la flèche vers la bonne branche plutôt que vers un dessin figé.
    double? roundaboutAngle;
    if (maneuver.type == ManeuverType.roundaboutEnter ||
        maneuver.type == ManeuverType.roundaboutExit) {
      final ms = nav.route.maneuvers;
      final i = ms.indexOf(maneuver);
      final exitIdx = (i >= 0 && i + 1 < ms.length)
          ? ms[i + 1].beginPointIndex
          : nav.route.points.length - 1;
      roundaboutAngle = roundaboutExitAngle(
          nav.route.points, maneuver.beginPointIndex, exitIdx);
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    // Les voies se logent DANS la carte de manœuvre, sous le texte, sans
    // jamais le tronquer, et n'apparaissent qu'à l'approche.
    // Seuil d'apparition adaptatif : au moins 300 m, mais davantage à vive
    // allure — 300 m se couvrent en 8 s à 130 km/h, trop tard pour se rabattre.
    // 18 s d'anticipation, plancher 300 m.
    final speed = ref.watch(trackingSpeedProvider);
    final lead = speed * 18 > 300 ? speed * 18 : 300.0;
    final showLanes =
        maneuver.lanes.isNotEmpty && progress.distanceToManeuverM <= lead;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
            maneuverGlyph(
              maneuver.type,
              roundaboutAngleDeg: roundaboutAngle,
              size: 44,
              color: scheme.onPrimaryContainer,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatApproachDistance(progress.distanceToManeuverM),
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  // L'action d'abord, le nom de voie ensuite et plus discret.
                  // La phrase complète du serveur — « Faites demi-tour à
                  // gauche à Quai Jacques Chirac pour rester sur Quai
                  // Jacques Chirac » — se faisait couper en plein mot sur un
                  // écran de téléphone, et demandait de toute façon plus
                  // d'attention qu'on n'en a au volant.
                  Text(
                    label.action,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (label.street != null)
                    Text(
                      label.street!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onPrimaryContainer.withValues(alpha: 0.8),
                      ),
                    ),
                  // Le numéro de route, peint comme le panneau physique.
                  // Un panneau se reconnaît à sa couleur avant d'être lu, et
                  // c'est cette reconnaissance qui permet de choisir sa voie
                  // sans quitter la route des yeux.
                  if (maneuver.sign?.branches.isNotEmpty ?? false)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: _RoadShield(
                        label: maneuver.sign!.branches.first,
                        palette: paletteForSign(maneuver.sign!.branches),
                      ),
                    ),
                ],
              ),
            ),
            if (then != null) ...[
              const SizedBox(width: 8),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'puis',
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: scheme.onPrimaryContainer),
                  ),
                  Icon(
                    iconForManeuver(then.type),
                    size: 26,
                    color: scheme.onPrimaryContainer,
                  ),
                ],
              ),
            ],
            if (nav.recomputing)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
              ],
            ),
            if (showLanes)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: LaneStrip(
                  lanes: maneuver.lanes,
                  color: scheme.onPrimaryContainer,
                ),
              ),
          ],
        ),
      ),
    );
  }

}

/// Bandeau d'avancement : distance et temps restants, sous la carte de
/// manœuvre. Séparé pour que chacun puisse être masqué indépendamment.
class RemainingBanner extends ConsumerWidget {
  const RemainingBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(navProvider);
    if (nav is! NavRouteReady) return const SizedBox.shrink();
    final progress = nav.progress;
    if (progress == null) return const SizedBox.shrink();

    // Durée restante déduite de la part de trajet qui reste, et non de la
    // vitesse instantanée.
    //
    // Diviser par la vitesse du moment donnait deux heures d'arrivée
    // différentes au même écran : 00:21 dans le bandeau du haut, 02:16 dans
    // celui du bas, parce qu'on sortait d'un feu à 19 km/h. Deux chiffres
    // qui se contredisent valent moins qu'un seul.
    final remaining = remainingByDistance(
          nav.route.duration,
          nav.route.distanceM,
          progress.remainingM,
        ) ??
        nav.route.duration;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: _Stat(
                label: 'Restant',
                value: formatDistance(progress.remainingM),
              ),
            ),
            Expanded(
              child: _Stat(
                label: 'Durée',
                value: formatDuration(remaining),
              ),
            ),
            Expanded(
              child: _Stat(
                label: 'Arrivée',
                // L'heure d'arrivée, pas un pourcentage : « 14:32 » se
                // compare à un rendez-vous, « 38 % » ne se compare à rien.
                value: formatClock(etaAt(DateTime.now(), remaining)),
              ),
            ),
          ],
        ),
      ),
    );
  }

}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text(label, style: Theme.of(context).textTheme.labelSmall),
        ],
      );
}

/// Plaque de route, aux couleurs du pays.
///
/// Neutre quand le pays n'est pas reconnu : en Italie le bleu et le vert sont
/// inversés par rapport à la France, et peindre faux tromperait plus sûrement
/// que ne rien peindre.
class _RoadShield extends StatelessWidget {
  const _RoadShield({required this.label, required this.palette});

  final String label;
  final SignPalette palette;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (background, foreground) = switch (palette) {
      // Teintes des panneaux français, légèrement désaturées : à pleine
      // saturation elles vibrent sur un écran et fatiguent de nuit.
      SignPalette.motorway => (const Color(0xFF1A4E8A), Colors.white),
      SignPalette.trunk => (const Color(0xFF1B5E3F), Colors.white),
      SignPalette.local => (const Color(0xFFF2F2F2), Colors.black87),
      SignPalette.detour => (const Color(0xFFF2B705), Colors.black87),
      SignPalette.neutral => (scheme.surfaceContainerHighest, scheme.onSurface),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: foreground.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontWeight: FontWeight.w700,
          fontSize: 13,
        ),
      ),
    );
  }
}


/// Bandeau discret du nom de la voie actuelle, en bas de l'écran.
///
/// À la façon de Waze : confirme d'un coup d'œil qu'on suit bien la route,
/// sans attendre la prochaine manœuvre. Invisible quand la voie n'a pas de nom.
class CurrentStreetBanner extends ConsumerWidget {
  const CurrentStreetBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nav = ref.watch(navProvider);
    if (nav is! NavRouteReady) return const SizedBox.shrink();
    final name = currentRoadName(nav.route.maneuvers, nav.progress?.nextManeuver);
    if (name == null) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.inverseSurface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2)),
        ],
      ),
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: scheme.onInverseSurface,
          fontWeight: FontWeight.w600,
          fontSize: 15,
        ),
      ),
    );
  }
}

/// Bandeau de zone de danger (radars), sous les autres bandeaux.
///
/// En France, il dit « Zone de danger » sans distance ni position. Le
/// dépassement de vitesse dans la zone le fait passer au rouge.
class DangerZoneBanner extends ConsumerWidget {
  const DangerZoneBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alert = ref.watch(dangerZoneAlertProvider);
    if (alert == null) return const SizedBox.shrink();

    final over = alert.kind == DangerAlertKind.overSpeed;
    final background = over ? const Color(0xFFC62828) : const Color(0xFFB0873A);
    final limit = alert.camera.limitKmh;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      color: background,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(over ? Icons.warning_amber : Icons.report, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                over ? 'Vitesse excessive' : 'Zone de danger',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ),
            if (limit != null && !over)
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFFB71C1C), width: 4),
                ),
                alignment: Alignment.center,
                child: Text(
                  '$limit',
                  style: const TextStyle(
                    color: Colors.black,
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
