import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexus/data/database.dart';
import 'package:nexus/data/repository.dart';
import 'package:nexus/services/ai_tools.dart';
import 'package:nexus/services/mcp_http_transport.dart';
import 'package:nexus/services/mcp_protocol.dart';

void main() {
  const token = 'a-test-token-that-is-long-enough-for-validation-0123456789';
  late AppDatabase database;
  late Repository repo;
  late McpHttpTransport server;
  late HttpClient client;

  setUp(() async {
    database = AppDatabase.openInMemory();
    repo = Repository(database);
    server = McpHttpTransport(
      protocol: McpProtocol(AiTools(repo, const AiPolicy())),
      bearerToken: token,
      port: 0,
    );
    await server.start();
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await server.close();
    database.close();
  });

  Future<HttpClientResponse> post(
    Object body, {
    String? authorization = token,
    String? origin,
    String? protocolVersion,
  }) async {
    final request = await client.postUrl(
      Uri.parse(
          'http://127.0.0.1:${server.boundPort}${McpHttpTransport.endpoint}'),
    );
    request.headers.contentType = ContentType.json;
    request.headers
        .set(HttpHeaders.acceptHeader, 'application/json, text/event-stream');
    if (authorization != null) {
      request.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $authorization',
      );
    }
    if (origin != null) request.headers.set('origin', origin);
    if (protocolVersion != null) {
      request.headers.set('MCP-Protocol-Version', protocolVersion);
    }
    request.add(utf8.encode(jsonEncode(body)));
    return request.close();
  }

  test('requires bearer authentication before processing requests', () async {
    final response = await post({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {'protocolVersion': '2025-03-26'},
    }, authorization: null);

    expect(response.statusCode, HttpStatus.unauthorized);
    expect(response.headers.value(HttpHeaders.wwwAuthenticateHeader), 'Bearer');
  });

  test('serves MCP initialization and tool discovery over loopback HTTP',
      () async {
    final initialized = await post({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'initialize',
      'params': {'protocolVersion': '2025-03-26'},
    });
    final initializeBody =
        jsonDecode(await initialized.transform(utf8.decoder).join())
            as Map<String, dynamic>;
    expect(initialized.statusCode, HttpStatus.ok);
    expect(
      (initializeBody['result'] as Map)['capabilities']['experimental']['nexus']
          ['toolContractVersion'],
      AiTools.contractVersion,
    );

    final notification = await post(
      {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
      protocolVersion: '2025-03-26',
    );
    expect(notification.statusCode, HttpStatus.accepted);
    expect(await notification.transform(utf8.decoder).join(), isEmpty);

    final tools = await post(
      {'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'},
      protocolVersion: '2025-03-26',
    );
    final toolsBody =
        jsonDecode(await tools.transform(utf8.decoder).join()) as Map;
    expect(tools.statusCode, HttpStatus.ok);
    expect(
        (toolsBody['result'] as Map)['tools'], hasLength(AiTools.specs.length));
  });

  test('rejects cross-origin browser requests', () async {
    final response = await post(
      {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-03-26'},
      },
      origin: 'https://attacker.example',
    );

    expect(response.statusCode, HttpStatus.forbidden);
  });

  test('rejects browser origins using a different port', () async {
    final response = await post(
      {
        'jsonrpc': '2.0',
        'id': 1,
        'method': 'initialize',
        'params': {'protocolVersion': '2025-03-26'},
      },
      origin: 'http://127.0.0.1:${server.boundPort + 1}',
    );

    expect(response.statusCode, HttpStatus.forbidden);
  });

  test('requires the negotiated protocol version after initialization',
      () async {
    final response = await post({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'tools/list',
    });

    expect(response.statusCode, HttpStatus.badRequest);
  });

  test('rejects request bodies above the configured size limit', () async {
    final request = await client.postUrl(
      Uri.parse(
        'http://127.0.0.1:${server.boundPort}${McpHttpTransport.endpoint}',
      ),
    );
    request.headers.contentType = ContentType.json;
    request.headers
        .set(HttpHeaders.acceptHeader, 'application/json, text/event-stream');
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.add(utf8.encode('"${'x' * McpHttpTransport.maxRequestBytes}"'));

    final response = await request.close();
    expect(response.statusCode, HttpStatus.requestEntityTooLarge);
  });

  test('returns only request responses for a mixed JSON-RPC batch', () async {
    final response = await post(
      [
        {'jsonrpc': '2.0', 'method': 'notifications/initialized'},
        {'jsonrpc': '2.0', 'id': 4, 'method': 'ping'},
      ],
      protocolVersion: '2025-03-26',
    );
    final batch =
        jsonDecode(await response.transform(utf8.decoder).join()) as List;

    expect(response.statusCode, HttpStatus.ok);
    expect(batch, hasLength(1));
    expect((batch.single as Map)['id'], 4);
  });

  test('rejects an unsupported negotiated protocol version', () async {
    final response = await post(
      {'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'},
      protocolVersion: '2099-01-01',
    );

    expect(response.statusCode, HttpStatus.badRequest);
  });
}
