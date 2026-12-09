// Chargé automatiquement par `flutter test` pour tout ce dossier.
//
// Les écrans formatent des dates en français (`DateFormat.Hm('fr_FR')`).
// `main()` appelle `initializeDateFormatting`, mais les tests n'exécutent
// pas `main()` : sans cette initialisation, tout widget affichant une heure
// lève `LocaleDataException`.
import 'dart:async';

import 'package:intl/date_symbol_data_local.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await initializeDateFormatting('fr_FR');
  await testMain();
}
