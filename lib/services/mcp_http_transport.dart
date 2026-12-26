import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'mcp_protocol.dart';

class McpHttpTransport {
  McpHttpTransport({
    required this.protocol,
    required this.bearerToken,
    this.port = 8765,
  }) {
    if (utf8.encode(bearerToken).length < 32) {
      throw ArgumentError.value(
        bearerToken.length,
        'bearerToken',
        'The token must contain at least 32 UTF-8 bytes.',
      );
    }
    if (port < 0 || port > 65535) {
      throw RangeError.range(port, 0, 65535, 'port');
    }
  }

  static const endpoint = '/mcp';
  static const maxRequestBytes = 1024 * 1024;

  final McpProtocol protocol;
  final String bearerToken;
  final int port;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _requests;

  int get boundPort => _server?.port ?? port;

  Future<void> start() async {
    if (_server != null) {
      throw StateError('MCP HTTP transport is already running.');
    }
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server = server;
    _requests = server.listen(
      _handle,
      onError: (Object error, StackTrace stack) {
        stderr.writeln('MCP HTTP listener error: $error\n$stack');
      },
    );
  }

  Future<void> close() async {
    await _requests?.cancel();
    await _server?.close(force: true);
    _requests = null;
    _server = null;
  }

  Future<void> _handle(HttpRequest request) async {
    if (request.uri.path != endpoint) {
      await _respond(request, HttpStatus.notFound, {'error': 'Not found'});
      return;
    }
    if (!_authorized(request)) {
      request.response.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer');
      await _respond(
          request, HttpStatus.unauthorized, {'error': 'Unauthorized'});
      return;
    }
    if (!_validOrigin(request)) {
      await _respond(request, HttpStatus.forbidden, {'error': 'Forbidden'});
      return;
    }
    if (request.method == 'GET') {
      request.response.headers.set(HttpHeaders.allowHeader, 'POST, GET');
      await _respond(request, HttpStatus.methodNotAllowed, {
        'error': 'Server-to-client event streams are not supported.',
      });
      return;
    }
    if (request.method != 'POST') {
      request.response.headers.set(HttpHeaders.allowHeader, 'POST, GET');
      await _respond(request, HttpStatus.methodNotAllowed,
          {'error': 'Method not allowed'});
      return;
    }
    if (request.headers.contentType?.mimeType.toLowerCase() !=
        'application/json') {
      await _respond(request, HttpStatus.unsupportedMediaType,
          {'error': 'Expected application/json'});
      return;
    }
    if (!_acceptsMcpResponses(request)) {
      await _respond(request, HttpStatus.notAcceptable,
          {'error': 'Unsupported Accept header'});
      return;
    }
    if (request.contentLength > maxRequestBytes) {
      await request.drain<void>();
      await _respond(request, HttpStatus.requestEntityTooLarge,
          {'error': 'Request body is too large'});
      return;
    }

    final bytes = BytesBuilder(copy: false);
    var tooLarge = false;
    await for (final chunk in request) {
      if (bytes.length + chunk.length > maxRequestBytes) {
        tooLarge = true;
      } else if (!tooLarge) {
        bytes.add(chunk);
      }
    }
    if (tooLarge) {
      await _respond(request, HttpStatus.requestEntityTooLarge,
          {'error': 'Request body is too large'});
      return;
    }

    late final String body;
    try {
      body = utf8.decode(bytes.takeBytes());
    } on FormatException {
      await _respond(
          request, HttpStatus.badRequest, {'error': 'Invalid UTF-8'});
      return;
    }

    Object? message;
    try {
      message = jsonDecode(body);
    } on FormatException {
      await _respond(request, HttpStatus.badRequest, {'error': 'Invalid JSON'});
      return;
    }

    if (!_hasValidProtocolVersionHeader(request, message)) {
      await _respond(request, HttpStatus.badRequest,
          {'error': 'Missing or unsupported MCP-Protocol-Version'});
      return;
    }

    final response = protocol.handle(message);
    if (response == null) {
      request.response.statusCode = HttpStatus.accepted;
      await request.response.close();
      return;
    }
    await _respond(request, HttpStatus.ok, response);
  }

  bool _authorized(HttpRequest request) {
    final value = request.headers.value(HttpHeaders.authorizationHeader);
    if (value == null) return false;
    final parts = value.trim().split(RegExp(r'\s+'));
    if (parts.length != 2 || parts.first.toLowerCase() != 'bearer') {
      return false;
    }
    return _constantTimeEquals(
      utf8.encode(parts.last),
      utf8.encode(bearerToken),
    );
  }

  bool _constantTimeEquals(List<int> left, List<int> right) {
    var difference = left.length ^ right.length;
    final length = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final a = i < left.length ? left[i] : 0;
      final b = i < right.length ? right[i] : 0;
      difference |= a ^ b;
    }
    return difference == 0;
  }

  bool _validOrigin(HttpRequest request) {
    final value = request.headers.value('origin');
    if (value == null) return true;
    final origin = Uri.tryParse(value);
    final host = request.headers.value(HttpHeaders.hostHeader);
    if (origin == null ||
        host == null ||
        !origin.hasAuthority ||
        origin.userInfo.isNotEmpty ||
        (origin.scheme != 'http' && origin.scheme != 'https')) {
      return false;
    }
    final requestUri = Uri.tryParse('http://$host');
    if (requestUri == null ||
        origin.host.toLowerCase() != requestUri.host.toLowerCase()) {
      return false;
    }
    final originPort = origin.port;
    return requestUri.hasPort
        ? originPort == requestUri.port
        : originPort == 80 || originPort == 443;
  }

  bool _acceptsMcpResponses(HttpRequest request) {
    final values = (request.headers.value(HttpHeaders.acceptHeader) ?? '')
        .split(',')
        .map((value) => value.split(';').first.trim().toLowerCase())
        .toSet();
    return values.contains('application/json') &&
        values.contains('text/event-stream');
  }

  bool _hasValidProtocolVersionHeader(HttpRequest request, Object? message) {
    bool requiresHeader(Object? item) =>
        item is Map && item['method'] != 'initialize';
    final messages = message is List ? message : [message];
    final version = request.headers.value('MCP-Protocol-Version');
    if (messages.any(requiresHeader) && version == null) return false;
    return version == null ||
        McpProtocol.supportedProtocolVersions.contains(version);
  }

  Future<void> _respond(
    HttpRequest request,
    int status,
    Object body,
  ) async {
    final response = request.response;
    response.statusCode = status;
    response.headers.contentType =
        ContentType('application', 'json', charset: 'utf-8');
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.headers.set('X-Content-Type-Options', 'nosniff');
    response.add(utf8.encode(jsonEncode(body)));
    await response.close();
  }
}
