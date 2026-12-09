// Pilote l'app qui tourne, sans toucher au clavier de personne.
//
//   dart run tool/devctl.dart <ws-uri> reload      # hot reload
//   dart run tool/devctl.dart <ws-uri> restart     # hot restart
//   dart run tool/devctl.dart <ws-uri> tree        # arbre de widgets affiche
//   dart run tool/devctl.dart <ws-uri> render      # arbre de rendu + tailles
//   dart run tool/devctl.dart <ws-uri> perf        # images lentes on/off
import 'dart:async';
import 'dart:convert';
import 'dart:io';

int _id = 0;
final _pending = <int, Completer<dynamic>>{};
late WebSocket _ws;

Future<dynamic> _call(String method,
    [Map<String, dynamic> params = const {}]) {
  final id = ++_id;
  final c = Completer<dynamic>();
  _pending[id] = c;
  _ws.add(jsonEncode(
      {'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}));
  return c.future.timeout(const Duration(seconds: 30));
}

Future<void> main(List<String> args) async {
  if (args.length < 2) {
    stderr.writeln('usage: dart run tool/devctl.dart <ws-uri> <commande>');
    exit(64);
  }
  final command = args[1];

  _ws = await WebSocket.connect(args.first);
  _ws.listen((raw) {
    final msg = jsonDecode(raw as String) as Map<String, dynamic>;
    if (!msg.containsKey('id')) return;
    _pending.remove(msg['id'])?.complete(msg['result'] ?? msg['error']);
  });

  final vm = await _call('getVM') as Map<String, dynamic>;
  final isolates = vm['isolates'] as List;
  // L'isolat principal porte l'UI ; les isolats drift sont secondaires.
  final main = isolates.firstWhere(
    (i) => (i as Map)['name'] == 'main',
    orElse: () => isolates.first,
  ) as Map<String, dynamic>;
  final isolateId = main['id'] as String;

  dynamic result;
  switch (command) {
    case 'reload':
      result = await _call('reloadSources', {'isolateId': isolateId});
    case 'restart':
      result = await _call(
          'reloadSources', {'isolateId': isolateId, 'force': true});
    case 'tree':
      result = await _call('ext.flutter.debugDumpApp', {'isolateId': isolateId});
    case 'render':
      result = await _call(
          'ext.flutter.debugDumpRenderTree', {'isolateId': isolateId});
    case 'perf':
      result = await _call('ext.flutter.profileWidgetBuilds',
          {'isolateId': isolateId, 'enabled': 'true'});
    default:
      stderr.writeln('commande inconnue: $command');
      exit(64);
  }

  // debugDumpApp rend le dump dans le champ "data".
  if (result is Map && result['data'] is String) {
    stdout.writeln(result['data'] as String);
  } else {
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(result));
  }
  await _ws.close();
}
