import 'dart:convert';

import 'ai_tools.dart';

class McpProtocol {
  const McpProtocol(this.tools);

  static const serverVersion = '0.1.0';
  static const latestProtocolVersion = '2025-11-25';
  static const supportedProtocolVersions = {
    '2024-11-05',
    '2025-03-26',
    '2025-06-18',
    latestProtocolVersion,
  };

  final AiTools tools;

  Object? handle(Object? message) {
    if (message is Map<String, dynamic>) return _handleOne(message);
    if (message is List) {
      if (message.isEmpty) return _error(null, -32600, 'Invalid Request');
      final responses = <Map<String, Object?>>[];
      for (final item in message) {
        final response = item is Map<String, dynamic>
            ? _handleOne(item)
            : _error(null, -32600, 'Invalid Request');
        if (response != null) responses.add(response);
      }
      return responses.isEmpty ? null : responses;
    }
    return _error(null, -32600, 'Invalid Request');
  }

  Map<String, Object?>? _handleOne(Map<String, dynamic> message) {
    final id = message['id'];
    if (message['jsonrpc'] != '2.0') {
      return _error(id, -32600, 'Invalid Request');
    }
    final method = message['method'];
    if (method == null) return null;
    if (method is! String) return _error(id, -32600, 'Invalid Request');
    if (id == null) return null;

    try {
      switch (method) {
        case 'initialize':
          final asked = (message['params'] as Map?)?['protocolVersion'];
          return _result(id, {
            'protocolVersion': asked is String
                ? (supportedProtocolVersions.contains(asked)
                    ? asked
                    : latestProtocolVersion)
                : '2024-11-05',
            'capabilities': {
              'tools': <String, Object?>{},
              'experimental': {
                'nexus': {
                  'toolContractVersion': AiTools.contractVersion,
                },
              },
            },
            'serverInfo': {
              'name': 'nexus',
              'version': serverVersion,
            },
            'instructions':
                'Nexus is the user\'s personal knowledge base. Search before you add. '
                    'Notes have a type (list_kinds), a class (list_classes), optional date and fields. '
                    'In propose mode your changes wait for the user to accept them in the app.',
          });
        case 'ping':
          return _result(id, <String, Object?>{});
        case 'tools/list':
          return _result(id, {
            'tools': [for (final spec in AiTools.specs) spec.toJson()],
          });
        case 'tools/call':
          final params = message['params'] as Map<String, dynamic>;
          try {
            final output = tools.call(
              params['name'] as String,
              Map<String, Object?>.from(
                (params['arguments'] as Map?) ?? const {},
              ),
            );
            return _result(id, {
              'content': [
                {
                  'type': 'text',
                  'text': const JsonEncoder.withIndent(' ').convert(output),
                },
              ],
              'isError': false,
            });
          } on AiToolError catch (error) {
            return _result(id, {
              'content': [
                {'type': 'text', 'text': error.message},
              ],
              'isError': true,
            });
          }
        default:
          return _error(id, -32601, 'Method not found: $method');
      }
    } catch (error) {
      return _error(id, -32603, 'Internal error: $error');
    }
  }

  Map<String, Object?> _result(Object? id, Object? result) => {
        'jsonrpc': '2.0',
        'id': id,
        'result': result,
      };

  Map<String, Object?> _error(Object? id, int code, String message) => {
        'jsonrpc': '2.0',
        'id': id,
        'error': {'code': code, 'message': message},
      };
}
