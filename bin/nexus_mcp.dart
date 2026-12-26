// Nexus for AI clients: a Model Context Protocol server over stdio.
//
//   dart run bin/nexus_mcp.dart --db <path to nexus.db> [--mode read|propose|write]
//                               [--classes "Учёба,Проекты"] [--client Claude]
//
// An AI client (Claude Desktop and others) starts this program and talks to it
// by lines of JSON on stdin and stdout. See docs/AI.md.
import 'dart:convert';
import 'dart:io';

import 'package:nexus/data/database.dart';
import 'package:nexus/data/repository.dart';
import 'package:nexus/services/ai_tools.dart';

const _version = '0.1.0';

Never _usage(String problem) {
  stderr.writeln(problem);
  stderr.writeln(
      'Usage: nexus_mcp --db <path to nexus.db> [--mode read|propose|write] '
      '[--classes "name,name"] [--client name]');
  exit(2);
}

void main(List<String> args) {
  String? dbPath = Platform.environment['NEXUS_DB'];
  var mode = AiMode.read;
  var client = 'ai';
  final classNames = <String>[];
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--db':
        dbPath = args[++i];
      case '--mode':
        final m = args[++i];
        mode = AiMode.values.firstWhere((e) => e.name == m,
            orElse: () => _usage('Unknown mode: $m'));
      case '--classes':
        classNames.addAll(args[++i]
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty));
      case '--client':
        client = args[++i];
      default:
        _usage('Unknown argument: ${args[i]}');
    }
  }
  if (dbPath == null || !File(dbPath).existsSync())
    _usage('Database file not found: $dbPath');

  final repo = Repository(AppDatabase.openFile(dbPath));
  final allowed = <String>{};
  for (final name in classNames) {
    final c = repo
        .classes()
        .where(
            (c) => c.id == name || c.name.toLowerCase() == name.toLowerCase())
        .firstOrNull;
    if (c == null) _usage('No class named "$name"');
    allowed.add(c.id);
  }
  final tools = AiTools(
      repo, AiPolicy(mode: mode, allowedClassIds: allowed, client: client));
  stderr.writeln(
      'nexus_mcp $_version: ${mode.name} mode${allowed.isEmpty ? '' : ', classes: ${classNames.join(', ')}'}');

  void send(Map<String, Object?> m) => stdout.writeln(jsonEncode(m));

  stdin.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
    if (line.trim().isEmpty) return;
    Map<String, dynamic> msg;
    try {
      msg = jsonDecode(line) as Map<String, dynamic>;
    } catch (_) {
      send({
        'jsonrpc': '2.0',
        'id': null,
        'error': {'code': -32700, 'message': 'Parse error'}
      });
      return;
    }
    final id = msg['id'];
    final method = msg['method'] as String?;
    if (method == null) return; // a response to us: nothing to do
    if (id == null) return; // notifications (initialized, cancelled): no answer
    try {
      switch (method) {
        case 'initialize':
          final asked = (msg['params'] as Map?)?['protocolVersion'];
          send({
            'jsonrpc': '2.0',
            'id': id,
            'result': {
              'protocolVersion': asked is String ? asked : '2024-11-05',
              'capabilities': {
                'tools': <String, Object?>{},
                'experimental': {
                  'nexus': {
                    'toolContractVersion': AiTools.contractVersion,
                  },
                },
              },
              'serverInfo': {'name': 'nexus', 'version': _version},
              'instructions':
                  'Nexus is the user\'s personal knowledge base. Search before you add. '
                      'Notes have a type (list_kinds), a class (list_classes), optional date and fields. '
                      'In propose mode your changes wait for the user to accept them in the app.',
            },
          });
        case 'ping':
          send({'jsonrpc': '2.0', 'id': id, 'result': <String, Object?>{}});
        case 'tools/list':
          send({
            'jsonrpc': '2.0',
            'id': id,
            'result': {
              'tools': [for (final s in AiTools.specs) s.toJson()]
            }
          });
        case 'tools/call':
          final p = msg['params'] as Map<String, dynamic>;
          try {
            final out = tools.call(
                p['name'] as String,
                Map<String, Object?>.from(
                    (p['arguments'] as Map?) ?? const {}));
            send({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'content': [
                  {
                    'type': 'text',
                    'text': const JsonEncoder.withIndent(' ').convert(out)
                  },
                ],
                'isError': false,
              },
            });
          } on AiToolError catch (e) {
            send({
              'jsonrpc': '2.0',
              'id': id,
              'result': {
                'content': [
                  {'type': 'text', 'text': e.message},
                ],
                'isError': true,
              },
            });
          }
        default:
          send({
            'jsonrpc': '2.0',
            'id': id,
            'error': {'code': -32601, 'message': 'Method not found: $method'}
          });
      }
    } catch (e) {
      send({
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': -32603, 'message': 'Internal error: $e'}
      });
    }
  });
}
