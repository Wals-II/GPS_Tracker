// Client VM Service : écoute l'app qui tourne et imprime une ligne par
// événement notable (log, exception, changement d'isolat).
//
//   dart run tool/observe.dart ws://127.0.0.1:PORT/XXX=/ws
//
// Chaque ligne de stdout est un événement exploitable. Aucune dépendance :
// dart:io fournit le WebSocket, le protocole VM Service est du JSON-RPC.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

int _id = 0;
final _pending = <int, Completer<Map<String, dynamic>>>{};
late WebSocket _ws;

Future<Map<String, dynamic>> _call(String method,
    [Map<String, dynamic> params = const {}]) {
  final id = ++_id;
  final c = Completer<Map<String, dynamic>>();
  _pending[id] = c;
  _ws.add(jsonEncode({
    'jsonrpc': '2.0',
    'id': id,
    'method': method,
    'params': params,
  }));
  return c.future.timeout(
    const Duration(seconds: 10),
    onTimeout: () => {'error': 'timeout sur $method'},
  );
}

String _decodeBytes(Map<String, dynamic> event) {
  final b = event['bytes'];
  if (b is! String) return '';
  return utf8.decode(base64.decode(b), allowMalformed: true).trimRight();
}

/// Aplati un nœud de diagnostic Flutter en une ligne lisible.
String _flatten(Object? node) {
  if (node == null) return '';
  if (node is String) return node;
  if (node is Map) {
    final description = node['description'] ?? node['name'];
    if (description != null) return description.toString();
  }
  return node.toString();
}

/// Extrait les premiers nœuds de propriété, là où vit le vrai message.
List<String> _diagnostics(Map<String, dynamic>? data) {
  final properties = data?['properties'];
  if (properties is! List) return const [];
  return properties
      .take(6)
      .map(_flatten)
      .where((p) => p.isNotEmpty)
      .toList();
}

void _emit(String tag, String message) {
  for (final line in message.split('\n')) {
    if (line.trim().isEmpty) continue;
    stdout.writeln('[$tag] $line');
  }
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln('usage: dart run tool/observe.dart <ws-uri>');
    exit(64);
  }

  _ws = await WebSocket.connect(args.first);
  _ws.listen((raw) {
    final msg = jsonDecode(raw as String) as Map<String, dynamic>;

    if (msg.containsKey('id')) {
      final c = _pending.remove(msg['id'] as int);
      c?.complete(
          (msg['result'] ?? msg['error']) as Map<String, dynamic>? ?? {});
      return;
    }

    if (msg['method'] != 'streamNotify') return;
    final params = msg['params'] as Map<String, dynamic>;
    final stream = params['streamId'] as String;
    final event = params['event'] as Map<String, dynamic>;
    final kind = event['kind'] as String?;

    switch (stream) {
      case 'Stdout':
        _emit('app', _decodeBytes(event));
      case 'Stderr':
        _emit('ERREUR', _decodeBytes(event));
      case 'Logging':
        final rec = event['logRecord'] as Map<String, dynamic>?;
        final text = (rec?['message'] as Map<String, dynamic>?)?['valueAsString'];
        if (text != null) _emit('log', text as String);
      case 'Extension':
        // Les erreurs du framework Flutter arrivent ici, pas sur Stderr.
        if (event['extensionKind'] == 'Flutter.Error') {
          final data = event['extensionData'] as Map<String, dynamic>?;
          // `description` ne contient que le titre générique. Le détail
          // utile est dans les nœuds de diagnostic : sans eux, on sait
          // qu'il y a une erreur mais pas laquelle.
          final parts = <String>[
            for (final key in const ['description', 'summary'])
              if (data?[key] != null) _flatten(data![key]),
            ..._diagnostics(data),
          ];
          _emit('FLUTTER-ERREUR', parts.where((p) => p.isNotEmpty).join(' | '));
        }
      case 'Isolate':
        if (kind == 'IsolateExit') _emit('vm', 'isolat terminé');
      case 'Debug':
        if (kind == 'PauseException') {
          final ex = (event['exception'] as Map<String, dynamic>?);
          _emit('EXCEPTION', '${ex?['valueAsString']}');
        }
    }
  }, onDone: () {
    stdout.writeln('[vm] connexion fermée');
    exit(0);
  });

  for (final s in ['Stdout', 'Stderr', 'Logging', 'Extension', 'Debug',
      'Isolate']) {
    await _call('streamListen', {'streamId': s});
  }

  final vm = await _call('getVM');
  final isolates = (vm['isolates'] as List?) ?? [];
  stdout.writeln('[vm] connecté — ${isolates.length} isolat(s), '
      '${vm['targetCPU']} / ${vm['hostCPU']}');

  // Garde le processus en vie : les événements arrivent en continu.
  await Completer<void>().future;
}
