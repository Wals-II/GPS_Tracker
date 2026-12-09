import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Les dates des trajets sont formatées en français.
  await initializeDateFormatting('fr_FR');

  final container = ProviderContainer();

  // **Dessiner d'abord, réparer ensuite.**
  //
  // La réparation était attendue avant `runApp`, pour clore un trajet laissé
  // ouvert par un plantage avant que l'écran Trajets ne s'abonne. Bonne
  // intention, mauvais endroit : une base qui ne répond pas laissait alors un
  // écran **entièrement blanc**, sans le moindre message.
  //
  // Constaté pour de vrai après la montée du schéma en version 3 : sur une
  // base existante, la migration ne rendait jamais la main. Une exception
  // était prévue — le `catch` ci-dessous l'attrapait — mais un blocage ne
  // l'était pas, et aucun `catch` ne rattrape ce qui n'arrive jamais.
  //
  // Rien de ce que fait cette réparation ne mérite d'empêcher l'app
  // d'apparaître. Le pire qu'un report puisse coûter est un trajet fantôme
  // visible une seconde dans l'historique.
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const GpsTrackerApp(),
    ),
  );

  unawaited(_recoverInBackground(container));
}

/// Clôt les trajets laissés ouverts par un plantage.
///
/// Le plafond de dix secondes n'est pas une précaution de style : sur le web,
/// une migration de schéma qui échoue dans le worker drift ne remonte aucune
/// erreur — la promesse reste simplement en suspens. Sans plafond, ce code
/// attendrait pour toujours, et l'écran Trajets avec lui.
Future<void> _recoverInBackground(ProviderContainer container) async {
  try {
    final recovered = await container
        .read(tripRepositoryProvider)
        .recoverDanglingTrips()
        .timeout(const Duration(seconds: 10));
    if (recovered > 0) {
      developer.log('$recovered trajet(s) rouvert(s) puis clos', name: 'gps');
    }
  } on TimeoutException {
    developer.log(
      'base injoignable en 10 s : réparation abandonnée, l app continue',
      name: 'gps',
    );
  } catch (e, st) {
    developer.log('réparation impossible : $e', name: 'gps', stackTrace: st);
  }
}
