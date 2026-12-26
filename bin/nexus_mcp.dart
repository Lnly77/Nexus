// Nexus for AI clients: a Model Context Protocol server over stdio or HTTP.
//
//   dart run bin/nexus_mcp.dart --db <path to nexus.db> [--mode read|propose|write]
//                               [--classes "Учёба,Проекты"] [--client Claude]
//   dart run bin/nexus_mcp.dart --db <path to nexus.db> --transport http
//
// An AI client (Claude Desktop and others) starts this program and talks to it
// by lines of JSON on stdin and stdout. HTTP mode binds to loopback and needs
// NEXUS_MCP_TOKEN; expose it only through a private HTTPS proxy. See docs/AI.md.
import 'dart:convert';
import 'dart:io';

import 'package:nexus/data/database.dart';
import 'package:nexus/data/repository.dart';
import 'package:nexus/services/ai_tools.dart';
import 'package:nexus/services/mcp_http_transport.dart';
import 'package:nexus/services/mcp_protocol.dart';

Never _usage(String problem) {
  stderr.writeln(problem);
  stderr.writeln(
      'Usage: nexus_mcp --db <path to nexus.db> [--mode read|propose|write] '
      '[--classes "name,name"] [--client name] '
      '[--transport stdio|http] [--port 8765]');
  stderr.writeln(
      'HTTP mode requires NEXUS_MCP_TOKEN (at least 32 UTF-8 bytes) and binds only to 127.0.0.1.');
  exit(2);
}

Future<void> main(List<String> args) async {
  String? dbPath = Platform.environment['NEXUS_DB'];
  var mode = AiMode.read;
  var client = 'ai';
  var transport = 'stdio';
  var port = 8765;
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
      case '--transport':
        transport = args[++i];
      case '--port':
        final parsed = int.tryParse(args[++i]);
        if (parsed == null || parsed < 1 || parsed > 65535) {
          _usage('Invalid port.');
        }
        port = parsed;
      default:
        _usage('Unknown argument: ${args[i]}');
    }
  }
  if (transport != 'stdio' && transport != 'http') {
    _usage('Unknown transport: $transport');
  }
  if (dbPath == null || !File(dbPath).existsSync()) {
    _usage('Database file not found: $dbPath');
  }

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
      'nexus_mcp ${McpProtocol.serverVersion}: ${mode.name} mode${allowed.isEmpty ? '' : ', classes: ${classNames.join(', ')}'}');

  final protocol = McpProtocol(tools);
  if (transport == 'http') {
    final token = Platform.environment['NEXUS_MCP_TOKEN'];
    if (token == null || utf8.encode(token).length < 32) {
      _usage(
          'HTTP mode requires NEXUS_MCP_TOKEN with at least 32 UTF-8 bytes.');
    }
    final server = McpHttpTransport(
      protocol: protocol,
      bearerToken: token,
      port: port,
    );
    await server.start();
    stderr.writeln(
        'MCP Streamable HTTP listening on 127.0.0.1:${server.boundPort}/mcp');
    stderr.writeln(
        'Expose it only through Tailscale Serve or another private HTTPS proxy.');
    return;
  }

  void send(Object? message) => stdout.writeln(jsonEncode(message));

  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    if (line.trim().isEmpty) continue;
    Object? message;
    try {
      message = jsonDecode(line);
    } on FormatException {
      send({
        'jsonrpc': '2.0',
        'id': null,
        'error': {'code': -32700, 'message': 'Parse error'}
      });
      continue;
    }
    final response = protocol.handle(message);
    if (response != null) send(response);
  }
}
