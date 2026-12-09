import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/eta.dart';
import '../../core/format.dart';
import '../../core/gps_quality.dart';
import '../../core/speed_gauge.dart';
import '../../core/speed_limit.dart';
import '../../providers.dart';
import 'nav_controller.dart';
import 'speed_limit_controller.dart';

/// Bandeau de navigation, plein écran en haut.
///
/// Existe pour une raison précise : sur un appareil immobile, rien dans la
/// carte ne bouge, et l'utilisateur ne peut pas savoir que le mode est actif.
/// Ce bandeau ne dépend d'aucun fix GPS.
///
/// Il porte aussi l'heure d'arrivée. Avant, celle-ci n'était visible que
/// dans le panneau d'avant-départ, remplacé dès le guidage lancé : on
/// perdait donc l'information au moment précis où elle sert. C'est elle
/// qu'un conducteur annonce à qui l'attend, pas une durée restante qu'il
/// faudrait ajouter de tête à l'heure courante.
class NavHeader extends ConsumerWidget {
  const NavHeader({
    super.key,
    required this.bearingDeg,
    required this.onExit,
  });

  final double bearingDeg;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final nav = ref.watch(navProvider);

    return Material(
      color: scheme.primary,
      child: SizedBox(
        // 56 et non 52 : le bouton « Quitter » doit pouvoir faire 48 dp de
        // haut, la cible tactile minimale, sans déborder du bandeau.
        height: 56,
        child: Row(
          children: [
            const SizedBox(width: 16),
            Icon(Icons.navigation, color: scheme.onPrimary, size: 20),
            const SizedBox(width: 10),
            Text(
              'NAVIGATION',
              style: TextStyle(
                color: scheme.onPrimary,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(child: _HeaderStatus(nav: nav, bearingDeg: bearingDeg)),
            TextButton(
              onPressed: onExit,
              style: TextButton.styleFrom(
                foregroundColor: scheme.onPrimary,
                // Cible tactile : en dessous de 48 dp, on rate le bouton en
                // roulant et on le retente — deux regards hors de la route
                // au lieu d'un.
                minimumSize: const Size(72, 48),
              ),
              child: const Text('Quitter'),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

/// Ce que porte le bandeau entre le titre et le bouton de sortie.
///
/// Trois cas, par ordre d'urgence : recalcul en cours, heure d'arrivée,
/// à défaut le cap. Le cap ne sert qu'à prouver que quelque chose bouge
/// quand aucun itinéraire n'est suivi ; dès qu'il y en a un, l'heure
/// d'arrivée vaut infiniment plus.
class _HeaderStatus extends StatelessWidget {
  const _HeaderStatus({required this.nav, required this.bearingDeg});

  final NavState nav;
  final double bearingDeg;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = scheme.onPrimary;

    final ready = switch (nav) {
      NavRouteReady(:final route, :final progress, :final recomputing) =>
        (route: route, progress: progress, recomputing: recomputing),
      _ => null,
    };

    // Un recalcul silencieux ressemble à un guidage figé : l'instruction ne
    // change plus, et rien ne dit pourquoi. Le dire coûte une ligne.
    if (ready != null && ready.recomputing) {
      return Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2, color: on),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Recalcul…',
              style: TextStyle(color: on, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );
    }

    final progress = ready?.progress;
    if (ready != null && progress != null) {
      final remaining = remainingByDistance(
            ready.route.duration,
            ready.route.distanceM,
            progress.remainingM,
          ) ??
          ready.route.duration;
      final eta = formatClock(etaAt(DateTime.now(), remaining));

      return Text(
        // « Arrivée 14:32 · 12 min » : l'heure d'abord, c'est elle qu'on
        // cherche ; la durée ensuite, en séparateur discret.
        'Arrivée $eta · ${formatDuration(remaining)}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        // Pleine opacité, pas 0,85 : en plein soleil, un blanc atténué sur
        // fond coloré passe sous le seuil de lisibilité.
        style: TextStyle(color: on, fontWeight: FontWeight.w600),
      );
    }

    return Text(
      'cap ${bearingDeg.round()}°',
      style: TextStyle(color: on.withValues(alpha: 0.85)),
    );
  }
}

/// Compteur de vitesse, avec l'âge du dernier point.
///
/// L'âge est le détail qui compte : il s'incrémente chaque seconde même
/// sans nouveau fix, ce qui distingue « mode actif, pas de mouvement » de
/// « application figée ».
///
/// La tuile est entourée d'un anneau de progression rapporté à la
/// limitation en vigueur : tour complet = on est exactement à la limite.
/// Avant, la vitesse et la limitation étaient deux nombres côte à côte
/// qu'il fallait lire puis comparer — une seconde de trop au volant. Un
/// anneau se juge sans être lu.
///
/// Quand la limitation est inconnue — ce qui est fréquent, la couverture
/// `maxspeed` d'OpenStreetMap étant incomplète — l'anneau disparaît
/// entièrement. Un anneau au remplissage arbitraire ferait croire à une
/// limite qu'on ne connaît pas.
class SpeedTile extends ConsumerStatefulWidget {
  const SpeedTile({super.key, required this.speedMps, required this.fixAt});

  final double speedMps;
  final DateTime? fixAt;

  @override
  ConsumerState<SpeedTile> createState() => _SpeedTileState();
}

class _SpeedTileState extends ConsumerState<SpeedTile> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Le rafraîchissement ne vient pas du GPS : c'est précisément l'intérêt.
    _tick = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final stopped = widget.speedMps <= 0.3;
    final age = widget.fixAt == null
        ? null
        : DateTime.now().difference(widget.fixAt!).inSeconds;

    // Couper l'affichage de la limitation doit aussi couper l'anneau :
    // sinon le réglage ne cacherait qu'à moitié.
    final limit =
        ref.watch(speedLimitEnabledProvider) ? ref.watch(speedLimitProvider) : null;
    final fill = speedGaugeFill(widget.speedMps, limit);
    final over = isOverLimit(widget.speedMps, limit);

    final quality = gpsQuality(ref.watch(trackingLastAccuracyProvider));
    final gpsWarning = shouldWarnAboutGps(quality) ? gpsQualityLabel(quality) : null;

    final kmh = stopped ? '0' : (widget.speedMps * 3.6).round().toString();

    return Semantics(
      label: 'Vitesse $kmh kilomètres heure'
          '${limit == null ? '' : ', limitation ${limit.kmh}'}'
          '${over ? ', dépassée' : ''}',
      child: TweenAnimationBuilder<double>(
        // Transition douce plutôt que clignotement : un clignotement attire
        // l'œil hors de la route, exactement ce qu'on veut éviter.
        tween: Tween<double>(begin: 0, end: over ? 1 : 0),
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOut,
        builder: (context, alert, _) {
          final base = theme.cardTheme.color ?? scheme.surfaceContainerHigh;
          final background = Color.lerp(base, const Color(0xFFC62828), alert)!;
          final foreground = Color.lerp(scheme.onSurface, Colors.white, alert)!;
          final ring = Color.lerp(scheme.primary, Colors.white, alert)!;
          final muted = foreground.withValues(alpha: 0.72);

          return CustomPaint(
            // En peintre de premier plan : le fond opaque de la tuile
            // recouvrirait un anneau peint derrière elle.
            foregroundPainter: _SpeedRingPainter(
              fill: fill,
              color: ring,
              trackColor: foreground.withValues(alpha: 0.16),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 108),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(_kTileRadius),
                ),
                child: Padding(
                  // 18 horizontal : le texte ne doit pas venir toucher
                  // l'anneau, qui court sur le bord.
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        kmh,
                        style: theme.textTheme.displaySmall
                            ?.copyWith(color: foreground),
                      ),
                      Text(
                        'km/h',
                        style: theme.textTheme.labelSmall
                            ?.copyWith(color: muted),
                      ),
                      if (stopped)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'À L’ARRÊT',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: muted,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      if (age != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            age < 2 ? 'à l’instant' : 'point il y a $age s',
                            style: theme.textTheme.labelSmall
                                ?.copyWith(color: muted),
                          ),
                        ),
                      // Sans cette ligne, une position qui saute d'une rue à
                      // l'autre passe pour une panne de l'application : rien
                      // à l'écran ne disait que c'est le signal qui manque.
                      if (gpsWarning != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.gps_not_fixed,
                                size: 12,
                                color: Color.lerp(
                                  scheme.error,
                                  Colors.white,
                                  alert,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                gpsWarning,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: Color.lerp(
                                    scheme.error,
                                    Colors.white,
                                    alert,
                                  ),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

const double _kTileRadius = 20;

/// Anneau de vitesse, dessiné sur le contour de la tuile.
///
/// Le contour suivi est celui de la tuile elle-même, pas un cercle : la
/// tuile n'est pas carrée, et un cercle inscrit laisserait deux coins vides
/// ou rognerait les chiffres.
///
/// [fill] à `null` — limitation inconnue — ne dessine **rien**, pas même
/// l'anneau vide : un anneau vide se lit « je roule très lentement », ce qui
/// est faux.
class _SpeedRingPainter extends CustomPainter {
  const _SpeedRingPainter({
    required this.fill,
    required this.color,
    required this.trackColor,
  });

  final double? fill;
  final Color color;
  final Color trackColor;

  /// Épaisseur de l'anneau. 5 dp : visible du coin de l'œil, sans manger la
  /// place des chiffres.
  static const stroke = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    final value = fill;
    if (value == null) return;
    if (size.width <= stroke || size.height <= stroke) return;

    final rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(_kTileRadius)),
      );

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = trackColor;

    // La piste complète donne l'échelle : sans elle, un anneau au quart
    // rempli ne se distingue pas d'un anneau presque plein.
    canvas.drawPath(path, paint);
    if (value <= 0) return;

    paint.color = color;
    for (final metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * value), paint);
    }
  }

  @override
  bool shouldRepaint(_SpeedRingPainter old) =>
      old.fill != fill ||
      old.color != color ||
      old.trackColor != trackColor;
}

/// Assombrissement des bords, pour concentrer le regard au centre.
class NavVignette extends StatelessWidget {
  const NavVignette({super.key});

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            radius: 1.1,
            colors: [
              Colors.transparent,
              Colors.black.withValues(alpha: 0.28),
            ],
            stops: const [0.55, 1],
          ),
        ),
        child: const SizedBox.expand(),
      );
}

/// Désature et assombrit le fond de carte en navigation.
///
/// Appliqué autour du `TileLayer` seul : tracés et marqueurs restent
/// au-dessus, donc éclatants par contraste. Un `tileBuilder` ferait le même
/// effet tuile par tuile, avec des coutures visibles aux bords.
const ColorFilter kNavTileFilter = ColorFilter.matrix(<double>[
  0.408, 0.283, 0.029, 0, 0, //
  0.084, 0.607, 0.029, 0, 0, //
  0.084, 0.283, 0.353, 0, 0, //
  0, 0, 0, 1, 0, //
]);

const ColorFilter kIdentityFilter = ColorFilter.matrix(<double>[
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0, //
]);

/// Panneau de limitation de vitesse, au gabarit européen.
///
/// Disque blanc, anneau rouge, chiffre noir : la forme est reconnue sans
/// être lue, ce qui compte quand on la voit du coin de l'œil.
///
/// Ne s'affiche que si la limitation est connue. Un panneau vide ou à zéro
/// ferait croire à une route sans limite, alors qu'on ne sait simplement pas.
class SpeedLimitSign extends StatelessWidget {
  const SpeedLimitSign({
    required this.limit,
    required this.speedMps,
    super.key,
  });

  final SpeedLimit? limit;
  final double speedMps;

  @override
  Widget build(BuildContext context) {
    final value = limit;
    if (value == null) return const SizedBox.shrink();

    final over = isOverLimit(speedMps, value);
    final estimated = value.estimated;

    // Une estimation ne se présente pas comme un panneau relevé : anneau ambre
    // (pas rouge) et nombre avec « ~ ». La forme reste reconnaissable, mais
    // l'œil sait au premier coup que c'est une valeur par défaut déduite.
    final ringColor = estimated
        ? const Color(0xFFB0873A)
        : (over ? const Color(0xFFD32F2F) : const Color(0xFFB71C1C));

    return Semantics(
      label: 'Limitation ${value.kmh} kilomètres heure'
          '${estimated ? ', estimée' : ''}'
          '${over ? ', dépassée' : ''}',
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          // L'anneau s'épaissit au dépassement plutôt que de clignoter :
          // un clignotement attire l'œil hors de la route.
          border: Border.all(
            color: ringColor,
            width: over ? 7 : 5,
          ),
          boxShadow: const [
            BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 2)),
          ],
        ),
        alignment: Alignment.center,
        child: Text(
          estimated ? '~${value.kmh}' : '${value.kmh}',
          style: const TextStyle(
            color: Colors.black,
            fontWeight: FontWeight.w700,
            fontSize: 20,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// Panneau de limitation transitoire : n'apparaît qu'une dizaine de secondes
/// au **changement** de limite, puis s'efface.
///
/// Le reste du temps, c'est l'anneau du compteur de vitesse qui porte
/// l'information (rempli à la limite, rouge au dépassement) : garder le disque
/// affiché en permanence encombrait l'écran pour redire ce que le compteur
/// montre déjà. On ne le ressort donc qu'au moment utile — quand la limite
/// vient de changer.
class TransientSpeedLimitSign extends ConsumerStatefulWidget {
  const TransientSpeedLimitSign({required this.speedMps, super.key});

  final double speedMps;

  @override
  ConsumerState<TransientSpeedLimitSign> createState() =>
      _TransientSpeedLimitSignState();
}

class _TransientSpeedLimitSignState
    extends ConsumerState<TransientSpeedLimitSign> {
  static const _window = Duration(seconds: 10);

  Timer? _timer;
  int? _lastKmh;
  bool _visible = false;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(speedLimitProvider, (_, next) {
      final kmh = next?.kmh;
      if (kmh == null) {
        _timer?.cancel();
        if (_visible) setState(() => _visible = false);
        _lastKmh = null;
        return;
      }
      if (kmh != _lastKmh) {
        _lastKmh = kmh;
        setState(() => _visible = true);
        _timer?.cancel();
        _timer = Timer(_window, () {
          if (mounted) setState(() => _visible = false);
        });
      }
    });

    final limit = ref.watch(speedLimitProvider);
    if (!_visible || limit == null) return const SizedBox.shrink();
    return SpeedLimitSign(limit: limit, speedMps: widget.speedMps);
  }
}
