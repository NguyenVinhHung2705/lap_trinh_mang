import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:smart_food_life_server/supabase_gateway.dart';

const String _defaultSupabaseUrl = 'https://jqooervaawgfwsvmukav.supabase.co';
const String _defaultSupabaseKey =
    'sb_publishable_l7_3SHr60bpr6lIB34GK4A_6TGYM4GI';

class _ConnectedClient {
  final int id;
  final WebSocket socket;
  final String remoteAddress;
  final Set<String> subscribedTables = <String>{};

  _ConnectedClient({
    required this.id,
    required this.socket,
    required this.remoteAddress,
  });
}

class SmartFoodCommandServer {
  final SupabaseGateway gateway;
  final int port;

  final Map<int, _ConnectedClient> _clients = <int, _ConnectedClient>{};
  final Set<WebSocket> _logSubscribers = <WebSocket>{};
  final Queue<String> _logHistory = Queue<String>();

  static const int _maxLogHistory = 300;
  int _nextClientId = 1;
  int _totalCommands = 0;

  SmartFoodCommandServer({
    required this.gateway,
    required this.port,
  });

  void _log(String line) {
    final now = DateTime.now().toIso8601String().substring(11, 23);
    final formatted = '[$now] $line';
    stdout.writeln(formatted);

    _logHistory.addLast(formatted);
    while (_logHistory.length > _maxLogHistory) {
      _logHistory.removeFirst();
    }

    final frame = jsonEncode({'type': 'LOG', 'line': formatted});
    final stale = <WebSocket>[];
    for (final ws in _logSubscribers) {
      try {
        ws.add(frame);
      } catch (_) {
        stale.add(ws);
      }
    }
    _logSubscribers.removeAll(stale);
  }

  Future<void> start() async {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _log('[SERVER] Server khoi dong tai cong $port...');
    _log('[SERVER] Ket noi DB Gateway: ${gateway.supabaseUrl}');
    _log('[SERVER] Endpoints: ws://localhost:$port/ws | POST /command | GET /logs');

    await for (final request in server) {
      _addCorsHeaders(request.response);

      if (request.method == 'OPTIONS') {
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
        continue;
      }

      final path = request.uri.path;

      if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(request)) {
        unawaited(_handleClientWebSocket(request));
        continue;
      }

      if (path == '/logs-ws' && WebSocketTransformer.isUpgradeRequest(request)) {
        unawaited(_handleLogWebSocket(request));
        continue;
      }

      if (path == '/command' && request.method == 'POST') {
        unawaited(_handleHttpCommand(request));
        continue;
      }

      if (path == '/health') {
        _sendJson(request.response, HttpStatus.ok, {
          'status': 'ok',
          'server': 'SmartFoodLife Dart Command Server',
          'port': port,
          'connectedClients': _clients.length,
          'totalCommands': _totalCommands,
        });
        continue;
      }

      if (path == '/logs' && request.method == 'GET') {
        _serveLogsPage(request.response);
        continue;
      }

      _sendJson(request.response, HttpStatus.notFound, {
        'error': 'Not Found: $path',
      });
    }
  }

  void _addCorsHeaders(HttpResponse response) {
    response.headers.set('Access-Control-Allow-Origin', '*');
    response.headers
        .set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    response.headers
        .set('Access-Control-Allow-Headers', 'Content-Type, Authorization');
  }

  Future<void> _handleClientWebSocket(HttpRequest request) async {
    final clientId = _nextClientId++;
    final remote =
        '${request.connectionInfo?.remoteAddress.address ?? 'unknown'}:${request.connectionInfo?.remotePort ?? 0}';
    final socket = await WebSocketTransformer.upgrade(request);
    final client = _ConnectedClient(
      id: clientId,
      socket: socket,
      remoteAddress: remote,
    );
    _clients[clientId] = client;

    _log(
      '[SERVER] Client #$clientId ket noi WebSocket ($remote) | Tong client: ${_clients.length}',
    );

    socket.add(
      jsonEncode({
        'type': 'WELCOME',
        'clientId': clientId,
        'message': 'Connected to Smart Food Life Dart Command Server',
      }),
    );

    socket.listen(
      (rawMessage) async {
        await _onWebSocketMessage(client, rawMessage);
      },
      onDone: () {
        _clients.remove(clientId);
        _log(
          '[SERVER] Client #$clientId ngat ket noi | Con lai: ${_clients.length}',
        );
      },
      onError: (Object err) {
        _clients.remove(clientId);
        _log('[SERVER] Client #$clientId loi socket: $err');
      },
    );
  }

  Future<void> _handleLogWebSocket(HttpRequest request) async {
    final socket = await WebSocketTransformer.upgrade(request);
    _logSubscribers.add(socket);

    socket.add(
      jsonEncode({
        'type': 'HISTORY',
        'lines': _logHistory.toList(),
      }),
    );

    socket.listen(
      (_) {},
      onDone: () => _logSubscribers.remove(socket),
      onError: (_) => _logSubscribers.remove(socket),
    );
  }

  Future<void> _onWebSocketMessage(
    _ConnectedClient client,
    dynamic rawMessage,
  ) async {
    if (rawMessage is! String) return;

    Map<String, dynamic> msg;
    try {
      final decoded = jsonDecode(rawMessage);
      if (decoded is! Map) return;
      msg = Map<String, dynamic>.from(decoded);
    } catch (e) {
      _log('[CLIENT #${client.id} -> SERVER] Loi parse JSON: $e');
      return;
    }

    final type = msg['type']?.toString() ?? 'COMMAND';

    if (type == 'PING') {
      client.socket.add(jsonEncode({'type': 'PONG'}));
      return;
    }

    if (type == 'SUBSCRIBE') {
      final table = msg['table']?.toString() ?? '';
      if (table.isNotEmpty) {
        client.subscribedTables.add(table);
        _log(
          '[CLIENT #${client.id} -> SERVER] CMD: SUBSCRIBE_TABLE | table=$table',
        );
        _log(
          '[SERVER -> CLIENT #${client.id}] RES: SUBSCRIBED | table=$table',
        );
      }
      return;
    }

    if (type == 'UNSUBSCRIBE') {
      final table = msg['table']?.toString() ?? '';
      client.subscribedTables.remove(table);
      return;
    }

    final response = await _processCommand(
      clientLabel: '#${client.id}',
      msg: msg,
    );
    client.socket.add(jsonEncode(response));
  }

  Future<void> _handleHttpCommand(HttpRequest request) async {
    try {
      final bodyText = await utf8.decoder.bind(request).join();
      final decoded = jsonDecode(bodyText);
      if (decoded is! Map) {
        _sendJson(request.response, HttpStatus.badRequest, {
          'ok': false,
          'error': {'message': 'Payload phai la JSON object'},
        });
        return;
      }
      final msg = Map<String, dynamic>.from(decoded);
      final remote = request.connectionInfo?.remoteAddress.address ?? 'http';
      final response = await _processCommand(
        clientLabel: 'HTTP($remote)',
        msg: msg,
      );
      _sendJson(request.response, HttpStatus.ok, response);
    } catch (e) {
      _sendJson(request.response, HttpStatus.badRequest, {
        'ok': false,
        'error': {'message': e.toString()},
      });
    }
  }

  Future<Map<String, dynamic>> _processCommand({
    required String clientLabel,
    required Map<String, dynamic> msg,
  }) async {
    _totalCommands++;
    final requestId = msg['requestId']?.toString() ?? 'req_$_totalCommands';
    final command = msg['command']?.toString() ?? 'UNKNOWN_COMMAND';
    final payload = msg['payload'] is Map
        ? Map<String, dynamic>.from(msg['payload'] as Map)
        : <String, dynamic>{};

    final op = (payload['op'] ?? 'SELECT').toString().toUpperCase();
    final target = payload['rpc']?.toString() ?? payload['table']?.toString() ?? '-';
    final summary = _summarizePayload(payload);

    _log(
      '[CLIENT $clientLabel -> SERVER] CMD: $command | op=$op | target=$target$summary',
    );
    _log(
      '[SERVER -> DB] Thuc thi $op tren $target (req=$requestId)...',
    );

    final sw = Stopwatch()..start();
    try {
      final data = await gateway.execute(payload);
      sw.stop();

      final countDesc = data is List
          ? '${data.length} ban ghi'
          : (data == null ? 'null' : '1 doi tuong/ket qua');
      _log(
        '[SERVER -> CLIENT $clientLabel] RES: OK | cmd=$command | $countDesc | ${sw.elapsedMilliseconds}ms',
      );

      final table = payload['table']?.toString();
      if (table != null &&
          table.isNotEmpty &&
          (op == 'INSERT' || op == 'UPDATE' || op == 'UPSERT' || op == 'DELETE')) {
        _broadcastTableChanged(table, op);
      } else if (op == 'RPC' || payload['rpc'] != null) {
        final rpcName = payload['rpc']?.toString() ?? '';
        if (rpcName == 'complete_meal_fefo' ||
            rpcName == 'sync_shopping_to_pantry' ||
            rpcName == 'reschedule_meal_atomic') {
          _broadcastTableChanged('meals', 'RPC:$rpcName');
          _broadcastTableChanged('lo_thuc_pham', 'RPC:$rpcName');
          _broadcastTableChanged('bien_dong_kho', 'RPC:$rpcName');
          _broadcastTableChanged('shopping_items', 'RPC:$rpcName');
        }
      }

      return {
        'type': 'RESPONSE',
        'requestId': requestId,
        'command': command,
        'ok': true,
        'data': data,
        'elapsedMs': sw.elapsedMilliseconds,
      };
    } on DatabaseGatewayException catch (e) {
      sw.stop();
      _log(
        '[SERVER -> CLIENT $clientLabel] RES: ERROR(${e.code ?? e.statusCode}) | cmd=$command | ${e.message}',
      );
      return {
        'type': 'RESPONSE',
        'requestId': requestId,
        'command': command,
        'ok': false,
        'error': e.toJson(),
        'elapsedMs': sw.elapsedMilliseconds,
      };
    } catch (e) {
      sw.stop();
      _log(
        '[SERVER -> CLIENT $clientLabel] RES: INTERNAL_ERROR | cmd=$command | $e',
      );
      return {
        'type': 'RESPONSE',
        'requestId': requestId,
        'command': command,
        'ok': false,
        'error': {'message': e.toString(), 'code': 'SERVER_ERROR'},
        'elapsedMs': sw.elapsedMilliseconds,
      };
    }
  }

  String _summarizePayload(Map<String, dynamic> payload) {
    final parts = <String>[];
    final filters = payload['filters'];
    if (filters is List && filters.isNotEmpty) {
      final fDesc = filters
          .take(3)
          .map((f) {
            if (f is! Map) return '';
            if (f['op'] == 'or') return 'or(...)';
            return '${f['col']}=${f['op']}.${f['val']}';
          })
          .where((s) => s.isNotEmpty)
          .join(', ');
      if (fDesc.isNotEmpty) parts.add('filter=[$fDesc]');
    }
    final params = payload['params'];
    if (params is Map && params.isNotEmpty) {
      parts.add('paramsKeys=${params.keys.join(',')}');
    }
    return parts.isEmpty ? '' : ' | ${parts.join(' | ')}';
  }

  void _broadcastTableChanged(String table, String reason) {
    int notified = 0;
    final event = jsonEncode({
      'type': 'TABLE_CHANGED',
      'table': table,
      'reason': reason,
      'timestamp': DateTime.now().toIso8601String(),
    });
    for (final client in _clients.values) {
      if (client.subscribedTables.contains(table)) {
        try {
          client.socket.add(event);
          notified++;
        } catch (_) {}
      }
    }
    if (notified > 0) {
      _log(
        '[SERVER -> $notified CLIENT] EVENT: TABLE_CHANGED($table) do $reason',
      );
    }
  }

  void _sendJson(HttpResponse response, int statusCode, Object data) {
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.write(jsonEncode(data));
    response.close();
  }

  void _serveLogsPage(HttpResponse response) {
    response.statusCode = HttpStatus.ok;
    response.headers.contentType = ContentType.html;
    response.write(_logsHtml);
    response.close();
  }

  static const String _logsHtml = '''<!DOCTYPE html>
<html lang="vi">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>Smart Food Life - Dart Command Server Monitor</title>
<style>
  body { background: #0f172a; color: #e2e8f0; font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; margin: 0; padding: 20px; }
  .header { display: flex; justify-content: space-between; align-items: center; border-bottom: 1px solid #334155; padding-bottom: 12px; margin-bottom: 16px; }
  .title { font-size: 18px; font-weight: 700; color: #34d399; }
  .badge { background: #064e3b; color: #6ee7b7; padding: 4px 10px; border-radius: 999px; font-size: 12px; }
  #logbox { background: #020617; border: 1px solid #1e293b; border-radius: 10px; padding: 14px; height: 78vh; overflow-y: auto; font-size: 13px; line-height: 1.55; white-space: pre-wrap; }
  .cmd { color: #38bdf8; }
  .db { color: #fbbf24; }
  .ok { color: #4ade80; }
  .err { color: #f87171; }
  .srv { color: #c084fc; }
</style>
</head>
<body>
  <div class="header">
    <div class="title">Smart Food Life &bull; Dart Command Server Live Console</div>
    <div id="status" class="badge">Dang ket noi...</div>
  </div>
  <div id="logbox"></div>
  <script>
    const box = document.getElementById('logbox');
    const statusEl = document.getElementById('status');
    const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
    const ws = new WebSocket(proto + '//' + location.host + '/logs-ws');

    function appendLine(line) {
      const div = document.createElement('div');
      if (line.includes('-> SERVER] CMD:')) div.className = 'cmd';
      else if (line.includes('[SERVER -> DB]')) div.className = 'db';
      else if (line.includes('RES: ERROR') || line.includes('INTERNAL_ERROR')) div.className = 'err';
      else if (line.includes('RES: OK') || line.includes('RES: SUBSCRIBED')) div.className = 'ok';
      else if (line.includes('[SERVER]')) div.className = 'srv';
      div.textContent = line;
      box.appendChild(div);
      box.scrollTop = box.scrollHeight;
    }

    ws.onopen = () => { statusEl.textContent = 'LIVE (WebSocket Connected)'; };
    ws.onclose = () => { statusEl.textContent = 'DISCONNECTED'; };
    ws.onmessage = (e) => {
      const msg = JSON.parse(e.data);
      if (msg.type === 'HISTORY') msg.lines.forEach(appendLine);
      if (msg.type === 'LOG') appendLine(msg.line);
    };
  </script>
</body>
</html>''';
}

Future<void> main(List<String> args) async {
  final portStr =
      Platform.environment['PORT'] ?? const String.fromEnvironment('PORT', defaultValue: '8080');
  final port = int.tryParse(portStr) ?? 8080;

  final supabaseUrl =
      Platform.environment['SUPABASE_URL'] ?? _defaultSupabaseUrl;
  final supabaseKey =
      Platform.environment['SUPABASE_KEY'] ?? _defaultSupabaseKey;

  final gateway = SupabaseGateway(
    supabaseUrl: supabaseUrl,
    supabaseKey: supabaseKey,
  );
  final server = SmartFoodCommandServer(
    gateway: gateway,
    port: port,
  );

  await server.start();
}
