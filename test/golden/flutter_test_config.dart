// Chargé automatiquement par `flutter test` pour tous les tests de ce dossier.
//
// Sans ça, les goldens rendent le texte en rectangles noirs : l'environnement
// de test n'embarque qu'une police bouche-trou. On charge les vraies polices
// depuis le cache du SDK, localisé à partir de l'exécutable Dart courant —
// pas de chemin codé en dur.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Remonte de `<sdk>/bin/cache/dart-sdk/bin/dart.exe` jusqu'à `<sdk>`.
Directory? _flutterRoot() {
  var dir = File(Platform.resolvedExecutable).parent;
  while (dir.path != dir.parent.path) {
    if (Directory('${dir.path}/bin/cache/artifacts/material_fonts')
        .existsSync()) {
      return dir;
    }
    dir = dir.parent;
  }
  return null;
}

Future<void> _load(String family, List<String> files) async {
  final root = _flutterRoot();
  if (root == null) return;
  final loader = FontLoader(family);
  for (final f in files) {
    final path = '${root.path}/bin/cache/artifacts/material_fonts/$f';
    final file = File(path);
    if (!file.existsSync()) continue;
    loader.addFont(
      file.readAsBytes().then((b) => ByteData.sublistView(b)),
    );
  }
  await loader.load();
}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await _load('Roboto', [
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
  ]);
  await _load('MaterialIcons', ['materialicons-regular.otf']);
  await testMain();
}
