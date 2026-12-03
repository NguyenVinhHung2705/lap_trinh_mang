import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

/// Ngoại lệ tương thích với hợp đồng lỗi cũ khi server/database trả lỗi.
class PostgrestException implements Exception {
  final String message;
  final String? code;
  final dynamic details;
  final String? hint;

  PostgrestException({
    required this.message,
    this.code,
    this.details,
    this.hint,
  });

  factory PostgrestException.fromJson(Map<String, dynamic> json) {
    return PostgrestException(
      message: json['message']?.toString() ?? 'Lỗi từ Server',
      code: json['code']?.toString(),
      details: json['details'],
      hint: json['hint']?.toString(),
    );
  }

  @override
  String toString() =>
      'PostgrestException(message: $message, code: $code, details: $details, hint: $hint)';
}

/// Giữ tương thích type cũ trong toàn bộ repository & unit test.
typedef SupabaseClient = ServerClient;

/// Cấu hình địa chỉ Dart Command Server.
class ServerConfig {
  static const String _envServerUrl = String.fromEnvironment(
    'SERVER_URL',
    defaultValue: '',
  );

  static String defaultServerUrl() {
    if (_envServerUrl.isNotEmpty) return _envServerUrl;
    if (kIsWeb) {
      return 'ws://localhost:8080/ws';
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return 'ws://10.0.2.2:8080/ws';
    }
    return 'ws://localhost:8080/ws';
  }

  static Uri normalizeWsUri(String rawUrl) {
    var trimmed = rawUrl.trim();
    if (trimmed.isEmpty) trimmed = defaultServerUrl();
    if (trimmed.startsWith('http://')) {
      trimmed = 'ws://${trimmed.substring(7)}';
    } else if (trimmed.startsWith('https://')) {
      trimmed = 'wss://${trimmed.substring(8)}';
    } else if (!trimmed.startsWith('ws://') && !trimmed.startsWith('wss://')) {
      trimmed = 'ws://$trimmed';
    }
    final uri = Uri.parse(trimmed);
    if (uri.path.isEmpty || uri.path == '/') {
      return uri.replace(path: '/ws');
    }
    return uri;
  }

  static Uri _deriveEndpointUri(
    Uri wsUri,
    String suffix, {
    required bool asHttp,
  }) {
    final scheme = asHttp
        ? (wsUri.scheme == 'wss' ? 'https' : 'http')
        : wsUri.scheme;
    final cleanSuffix = suffix.startsWith('/') ? suffix : '/$suffix';
    final path = wsUri.path.endsWith('/ws')
        ? '${wsUri.path.substring(0, wsUri.path.length - 3)}$cleanSuffix'
        : cleanSuffix;
    return wsUri.replace(
      scheme: scheme,
      path: path.isEmpty ? cleanSuffix : path,
    );
  }

  static Uri toHttpCommandUri(Uri wsUri) =>
      _deriveEndpointUri(wsUri, '/command', asHttp: true);

  static Uri toLogsWsUri(Uri wsUri) =>
      _deriveEndpointUri(wsUri, '/logs-ws', asHttp: false);

  static Uri toLogsHttpUri(Uri wsUri) =>
      _deriveEndpointUri(wsUri, '/logs', asHttp: true);
}

/// Client gateway giao tiếp với Dart Command Server qua WebSocket (/ws)
/// và HTTP fallback (POST /command). Không gọi trực tiếp DB từ Flutter.
class ServerClient {
  ServerClient({
    String? serverUrl,
    http.Client? httpClient,
  })  : _wsUri = ServerConfig.normalizeWsUri(
          serverUrl ?? ServerConfig.defaultServerUrl(),
        ),
        _httpClient = httpClient ?? http.Client();

  static ServerClient? _instance;

  static ServerClient get instance => _instance ??= ServerClient();

  /// Khởi tạo singleton Client và thử mở kết nối WebSocket tới Server.
  static Future<ServerClient> initialize({String? serverUrl}) async {
    final client = ServerClient(serverUrl: serverUrl);
    _instance = client;
    await client.tryConnect();
    return client;
  }

  Uri _wsUri;
  final http.Client _httpClient;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _wsSub;
  Future<void>? _connectingFuture;
  int _seq = 0;

  WebSocketChannel? _logChannel;
  StreamSubscription<dynamic>? _logWsSub;
  Timer? _logRetryTimer;
  bool _wantsLogStream = false;
  bool _connectingLogStream = false;
  int _logViewerCount = 0;

  void acquireLogViewer() {
    _logViewerCount++;
    if (_logViewerCount == 1) {
      unawaited(startServerLogStream());
    }
  }

  void releaseLogViewer() {
    if (_logViewerCount > 0) _logViewerCount--;
    if (_logViewerCount == 0) {
      unawaited(stopServerLogStream());
    }
  }

  final Map<String, Completer<Map<String, dynamic>>> _pending =
      <String, Completer<Map<String, dynamic>>>{};
  final StreamController<String> _tableChangedController =
      StreamController<String>.broadcast();

  final ValueNotifier<bool> isWsConnected = ValueNotifier<bool>(false);
  final ValueNotifier<String> serverUrlNotifier = ValueNotifier<String>('');
  final ValueNotifier<List<String>> commandLogs =
      ValueNotifier<List<String>>(<String>[]);
  final ValueNotifier<List<String>> serverStreamLogs =
      ValueNotifier<List<String>>(<String>[]);
  final ValueNotifier<String> serverLogStatus = ValueNotifier<String>('idle');

  static const int _maxLogs = 200;

  String get currentServerUrl => _wsUri.toString();
  String get logsHttpUrl => ServerConfig.toLogsHttpUri(_wsUri).toString();
  Stream<String> get tableChanges => _tableChangedController.stream;

  void _appendLog(String line) {
    final now = DateTime.now().toIso8601String().substring(11, 19);
    final entry = '[$now] $line';
    final next = List<String>.from(commandLogs.value)..add(entry);
    if (next.length > _maxLogs) {
      next.removeRange(0, next.length - _maxLogs);
    }
    commandLogs.value = next;
  }

  void clearLogs() {
    commandLogs.value = <String>[];
  }

  void clearServerStreamLogs() {
    serverStreamLogs.value = <String>[];
  }

  Future<void> updateServerUrl(String newUrl) async {
    await _closeSocket();
    await _closeLogSocket();
    _wsUri = ServerConfig.normalizeWsUri(newUrl);
    serverUrlNotifier.value = _wsUri.toString();
    _appendLog('[CLIENT] Doi Server URL -> $_wsUri');
    await tryConnect();
    if (_wantsLogStream) {
      unawaited(startServerLogStream(forceReconnect: true));
    }
  }

  /// Mở kênh `/logs-ws` nhận log trực tiếp từ Dart Command Server.
  Future<void> startServerLogStream({bool forceReconnect = false}) async {
    _wantsLogStream = true;
    serverUrlNotifier.value = _wsUri.toString();
    if (forceReconnect) {
      await _closeLogSocket();
    }
    if (_logChannel != null && serverLogStatus.value == 'live') return;
    if (_connectingLogStream) return;

    _logRetryTimer?.cancel();
    _logRetryTimer = null;
    _connectingLogStream = true;
    serverLogStatus.value = 'waking';

    try {
      final logsWsUri = ServerConfig.toLogsWsUri(_wsUri);
      final channel = WebSocketChannel.connect(logsWsUri);
      await channel.ready.timeout(const Duration(seconds: 6));
      if (!_wantsLogStream) {
        await channel.sink.close();
        return;
      }
      _logChannel = channel;
      serverLogStatus.value = 'live';

      _logWsSub = channel.stream.listen(
        _handleServerLogFrame,
        onDone: _onServerLogSocketClosed,
        onError: (_) => _onServerLogSocketClosed(),
      );

      // Khi Render vừa thức dậy, đồng bộ luôn kênh /ws chính nếu chưa kết nối.
      if (!isWsConnected.value) {
        unawaited(tryConnect());
      }
    } catch (_) {
      _onServerLogSocketClosed();
    } finally {
      _connectingLogStream = false;
    }
  }

  Future<void> stopServerLogStream() async {
    _wantsLogStream = false;
    _logRetryTimer?.cancel();
    _logRetryTimer = null;
    await _closeLogSocket();
    serverLogStatus.value = 'idle';
  }

  Future<void> _closeLogSocket() async {
    await _logWsSub?.cancel();
    _logWsSub = null;
    await _logChannel?.sink.close();
    _logChannel = null;
  }

  void _onServerLogSocketClosed() {
    _logWsSub?.cancel();
    _logWsSub = null;
    _logChannel = null;
    if (!_wantsLogStream) {
      serverLogStatus.value = 'idle';
      return;
    }
    serverLogStatus.value = 'waking';
    _logRetryTimer?.cancel();
    _logRetryTimer = Timer(const Duration(seconds: 3), () {
      if (_wantsLogStream) {
        unawaited(startServerLogStream());
      }
    });
  }

  void _handleServerLogFrame(dynamic raw) {
    if (raw is! String) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final type = decoded['type']?.toString();
      if (type == 'HISTORY') {
        final rawLines = decoded['lines'];
        if (rawLines is List) {
          final lines = rawLines.map((e) => e.toString()).toList();
          if (lines.length > _maxLogs) {
            lines.removeRange(0, lines.length - _maxLogs);
          }
          serverStreamLogs.value = lines;
        }
      } else if (type == 'LOG') {
        final line = decoded['line']?.toString();
        if (line != null && line.isNotEmpty) {
          final next = List<String>.from(serverStreamLogs.value)..add(line);
          if (next.length > _maxLogs) {
            next.removeRange(0, next.length - _maxLogs);
          }
          serverStreamLogs.value = next;
        }
      }
    } catch (_) {}
  }

  Future<bool> tryConnect() async {
    serverUrlNotifier.value = _wsUri.toString();
    if (_channel != null && isWsConnected.value) return true;
    if (_connectingFuture != null) {
      await _connectingFuture;
      return isWsConnected.value;
    }

    final completer = Completer<void>();
    _connectingFuture = completer.future;
    try {
      final channel = WebSocketChannel.connect(_wsUri);
      await channel.ready.timeout(const Duration(seconds: 3));
      _channel = channel;
      isWsConnected.value = true;
      _appendLog('[CLIENT -> SERVER] WebSocket connected: $_wsUri');

      _wsSub = channel.stream.listen(
        _handleWsMessage,
        onDone: () => _handleSocketClosed('Socket closed'),
        onError: (Object err) => _handleSocketClosed('Socket error: $err'),
      );
    } catch (e) {
      isWsConnected.value = false;
      _channel = null;
      _appendLog('[CLIENT] WebSocket chua ket noi duoc ($e) -> dung HTTP fallback');
    } finally {
      _connectingFuture = null;
      if (!completer.isCompleted) completer.complete();
    }
    return isWsConnected.value;
  }

  void _handleSocketClosed(String reason) {
    isWsConnected.value = false;
    _wsSub?.cancel();
    _wsSub = null;
    _channel = null;

    if (_pending.isNotEmpty) {
      final err = PostgrestException(
        message: 'Mat ket noi WebSocket toi Server ($reason)',
        code: 'WS_DISCONNECTED',
      );
      for (final c in _pending.values) {
        if (!c.isCompleted) c.completeError(err);
      }
      _pending.clear();
    }
  }

  Future<void> _closeSocket() async {
    isWsConnected.value = false;
    await _wsSub?.cancel();
    _wsSub = null;
    await _channel?.sink.close();
    _channel = null;
  }

  void _handleWsMessage(dynamic raw) {
    if (raw is! String) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final msg = Map<String, dynamic>.from(decoded);
      final type = msg['type']?.toString();

      if (type == 'WELCOME') {
        final cid = msg['clientId'];
        _appendLog('[SERVER -> CLIENT] WELCOME (Client #$cid)');
        return;
      }

      if (type == 'TABLE_CHANGED') {
        final table = msg['table']?.toString();
        if (table != null && table.isNotEmpty) {
          _appendLog('[SERVER -> CLIENT] EVENT: TABLE_CHANGED($table)');
          _tableChangedController.add(table);
        }
        return;
      }

      final reqId = msg['requestId']?.toString();
      if (reqId != null && _pending.containsKey(reqId)) {
        final c = _pending.remove(reqId)!;
        if (!c.isCompleted) c.complete(msg);
      }
    } catch (_) {}
  }

  ServerTableRef from(String table) => ServerTableRef(this, table);

  Future<dynamic> rpc(
    String fnName, {
    Map<String, dynamic>? params,
  }) async {
    final command = _buildCommandName(op: 'RPC', rpc: fnName);
    return executeCommand(
      command: command,
      payload: <String, dynamic>{
        'op': 'RPC',
        'rpc': fnName,
        'params': params ?? const <String, dynamic>{},
      },
    );
  }

  void sendSubscribe(String table) {
    if (_channel == null || !isWsConnected.value) return;
    try {
      _channel!.sink.add(jsonEncode({
        'type': 'SUBSCRIBE',
        'table': table,
      }));
      _appendLog('[CLIENT -> SERVER] CMD: SUBSCRIBE_TABLE | table=$table');
    } catch (_) {}
  }

  void sendUnsubscribe(String table) {
    if (_channel == null || !isWsConnected.value) return;
    try {
      _channel!.sink.add(jsonEncode({
        'type': 'UNSUBSCRIBE',
        'table': table,
      }));
    } catch (_) {}
  }

  Future<dynamic> executeCommand({
    required String command,
    required Map<String, dynamic> payload,
  }) async {
    _seq++;
    final requestId = 'cmd_${DateTime.now().millisecondsSinceEpoch}_$_seq';
    final packet = <String, dynamic>{
      'type': 'COMMAND',
      'requestId': requestId,
      'command': command,
      'payload': payload,
    };

    final op = (payload['op'] ?? 'SELECT').toString().toUpperCase();
    final target = payload['rpc']?.toString() ?? payload['table']?.toString() ?? '-';
    _appendLog('[CLIENT -> SERVER] CMD: $command ($op $target)');

    Map<String, dynamic> response;
    final wsReady = await tryConnect();
    if (wsReady && _channel != null) {
      try {
        response = await _sendOverWs(requestId, packet);
      } catch (_) {
        response = await _sendOverHttp(packet);
      }
    } else {
      response = await _sendOverHttp(packet);
    }

    if (response['ok'] != true) {
      final rawErr = response['error'];
      final errMap = rawErr is Map
          ? Map<String, dynamic>.from(rawErr)
          : <String, dynamic>{'message': rawErr?.toString() ?? 'Server error'};
      final ex = PostgrestException.fromJson(errMap);
      _appendLog('[SERVER -> CLIENT] ERROR: $command -> ${ex.message}');
      throw ex;
    }

    final data = response['data'];
    final elapsed = response['elapsedMs'];
    final countText = data is List ? '${data.length} rows' : '1 item/result';
    _appendLog(
      '[SERVER -> CLIENT] RES: $command OK ($countText${elapsed != null ? ', ${elapsed}ms' : ''})',
    );

    final table = payload['table']?.toString();
    if (table != null &&
        table.isNotEmpty &&
        (op == 'INSERT' || op == 'UPDATE' || op == 'UPSERT' || op == 'DELETE')) {
      _tableChangedController.add(table);
    } else if (op == 'RPC') {
      final rpcName = payload['rpc']?.toString() ?? '';
      if (rpcName == 'complete_meal_fefo' ||
          rpcName == 'sync_shopping_to_pantry' ||
          rpcName == 'reschedule_meal_atomic') {
        _tableChangedController.add('meals');
        _tableChangedController.add('lo_thuc_pham');
        _tableChangedController.add('bien_dong_kho');
        _tableChangedController.add('chi_tiet_mua');
      }
    }

    return data;
  }

  Future<Map<String, dynamic>> _sendOverWs(
    String requestId,
    Map<String, dynamic> packet,
  ) async {
    final completer = Completer<Map<String, dynamic>>();
    _pending[requestId] = completer;
    try {
      _channel!.sink.add(jsonEncode(packet));
      return await completer.future.timeout(const Duration(seconds: 20));
    } catch (e) {
      _pending.remove(requestId);
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _sendOverHttp(Map<String, dynamic> packet) async {
    final httpUri = ServerConfig.toHttpCommandUri(_wsUri);
    final res = await _httpClient
        .post(
          httpUri,
          headers: const <String, String>{'Content-Type': 'application/json'},
          body: jsonEncode(packet),
        )
        .timeout(const Duration(seconds: 20));

    if (res.body.trim().isEmpty) {
      throw PostgrestException(
        message: 'Server tra ve response rong (HTTP ${res.statusCode})',
        code: res.statusCode.toString(),
      );
    }

    final decoded = jsonDecode(res.body);
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    throw PostgrestException(
      message: 'Dinh dang response tu Server khong hop le',
      code: res.statusCode.toString(),
    );
  }

  static String _buildCommandName({
    required String op,
    String? table,
    String? rpc,
  }) {
    final rawTarget = (rpc ?? table ?? 'UNKNOWN').toLowerCase();
    final prefix = switch (rawTarget) {
      'user_profiles' => 'AUTH',
      'thuc_pham_global' ||
      'vi_tri_luu_tru' ||
      'lo_thuc_pham' ||
      'bien_dong_kho' ||
      'food_minimum_stock' ||
      'don_vi' =>
        'PANTRY',
      'danh_sach_mua' ||
      'chi_tiet_mua' ||
      'sync_shopping_to_pantry' =>
        'SHOPPING',
      'cong_thuc' ||
      'nguyen_lieu_cong_thuc' ||
      'cong_thuc_da_luu' =>
        'RECIPE',
      'meals' ||
      'meal_items' ||
      'thong_bao' ||
      'complete_meal_fefo' ||
      'reschedule_meal_atomic' =>
        'MEAL',
      _ => 'APP',
    };
    return '${prefix}_${op.toUpperCase()}_${rawTarget.toUpperCase()}';
  }
}

/// Đại diện một bảng trên Server Gateway.
class ServerTableRef {
  final ServerClient _client;
  final String _table;

  const ServerTableRef(this._client, this._table);

  ServerQueryBuilder select([String columns = '*']) => ServerQueryBuilder._(
        client: _client,
        table: _table,
        op: 'SELECT',
        selectColumns: columns,
      );

  ServerQueryBuilder insert(dynamic values) => ServerQueryBuilder._(
        client: _client,
        table: _table,
        op: 'INSERT',
        data: values,
      );

  ServerQueryBuilder upsert(
    dynamic values, {
    String? onConflict,
    bool ignoreDuplicates = false,
  }) =>
      ServerQueryBuilder._(
        client: _client,
        table: _table,
        op: 'UPSERT',
        data: values,
        onConflict: onConflict,
        ignoreDuplicates: ignoreDuplicates,
      );

  ServerQueryBuilder update(Map<String, dynamic> values) =>
      ServerQueryBuilder._(
        client: _client,
        table: _table,
        op: 'UPDATE',
        data: values,
      );

  ServerQueryBuilder delete() => ServerQueryBuilder._(
        client: _client,
        table: _table,
        op: 'DELETE',
      );

  ServerStreamBuilder stream({required List<String> primaryKey}) =>
      ServerStreamBuilder._(
        client: _client,
        table: _table,
        primaryKey: primaryKey,
      );
}

/// Query builder mô phỏng chuỗi `.select().eq().order().limit()` qua ServerClient.
class ServerQueryBuilder implements Future<List<Map<String, dynamic>>> {
  final ServerClient _client;
  final String _table;
  final String _op;
  final dynamic _data;
  final String? _onConflict;
  final bool _ignoreDuplicates;

  String? _selectColumns;
  final List<Map<String, dynamic>> _filters = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> _orders = <Map<String, dynamic>>[];
  int? _limit;

  Future<List<Map<String, dynamic>>>? _cachedFuture;

  ServerQueryBuilder._({
    required ServerClient client,
    required String table,
    required String op,
    dynamic data,
    String? selectColumns,
    String? onConflict,
    bool ignoreDuplicates = false,
  })  : _client = client,
        _table = table,
        _op = op,
        _data = data,
        _selectColumns = selectColumns,
        _onConflict = onConflict,
        _ignoreDuplicates = ignoreDuplicates;

  ServerQueryBuilder select([String columns = '*']) {
    _selectColumns = columns;
    return this;
  }

  ServerQueryBuilder eq(String column, Object value) {
    _filters.add(<String, dynamic>{'op': 'eq', 'col': column, 'val': value});
    return this;
  }

  ServerQueryBuilder neq(String column, Object value) {
    _filters.add(<String, dynamic>{'op': 'neq', 'col': column, 'val': value});
    return this;
  }

  ServerQueryBuilder gt(String column, Object value) {
    _filters.add(<String, dynamic>{'op': 'gt', 'col': column, 'val': value});
    return this;
  }

  ServerQueryBuilder gte(String column, Object value) {
    _filters.add(<String, dynamic>{'op': 'gte', 'col': column, 'val': value});
    return this;
  }

  ServerQueryBuilder lt(String column, Object value) {
    _filters.add(<String, dynamic>{'op': 'lt', 'col': column, 'val': value});
    return this;
  }

  ServerQueryBuilder lte(String column, Object value) {
    _filters.add(<String, dynamic>{'op': 'lte', 'col': column, 'val': value});
    return this;
  }

  ServerQueryBuilder ilike(String column, String pattern) {
    _filters.add(<String, dynamic>{'op': 'ilike', 'col': column, 'val': pattern});
    return this;
  }

  ServerQueryBuilder inFilter(String column, List<dynamic> values) {
    _filters.add(<String, dynamic>{'op': 'in', 'col': column, 'val': values});
    return this;
  }

  ServerQueryBuilder or(String filters) {
    _filters.add(<String, dynamic>{'op': 'or', 'col': '', 'val': filters});
    return this;
  }

  ServerQueryBuilder order(String column, {bool ascending = true}) {
    _orders.add(<String, dynamic>{'col': column, 'asc': ascending});
    return this;
  }

  ServerQueryBuilder limit(int count) {
    _limit = count;
    return this;
  }

  Map<String, dynamic> _buildPayload({
    bool single = false,
    bool maybeSingle = false,
  }) {
    return <String, dynamic>{
      'op': _op,
      'table': _table,
      if (_selectColumns != null) 'select': _selectColumns,
      if (_data != null) 'data': _data,
      if (_onConflict != null) 'onConflict': _onConflict,
      if (_ignoreDuplicates) 'ignoreDuplicates': true,
      if (_filters.isNotEmpty) 'filters': _filters,
      if (_orders.isNotEmpty) 'orders': _orders,
      if (_limit != null) 'limit': _limit,
      if (single) 'single': true,
      if (maybeSingle) 'maybeSingle': true,
    };
  }

  Future<Map<String, dynamic>> single() async {
    final raw = await _client.executeCommand(
      command: ServerClient._buildCommandName(op: _op, table: _table),
      payload: _buildPayload(single: true),
    );
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    throw PostgrestException(
      message: 'Expected a single row from $_table',
      code: 'PGRST116',
    );
  }

  Future<Map<String, dynamic>?> maybeSingle() async {
    final raw = await _client.executeCommand(
      command: ServerClient._buildCommandName(op: _op, table: _table),
      payload: _buildPayload(maybeSingle: true),
    );
    if (raw == null) return null;
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is List) {
      if (raw.isEmpty) return null;
      return Map<String, dynamic>.from(raw.first as Map);
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> _executeList() {
    return _cachedFuture ??= () async {
      final raw = await _client.executeCommand(
        command: ServerClient._buildCommandName(op: _op, table: _table),
        payload: _buildPayload(),
      );
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
      if (raw is Map) {
        return <Map<String, dynamic>>[Map<String, dynamic>.from(raw)];
      }
      return const <Map<String, dynamic>>[];
    }();
  }

  @override
  Stream<List<Map<String, dynamic>>> asStream() => _executeList().asStream();

  @override
  Future<List<Map<String, dynamic>>> catchError(
    Function onError, {
    bool Function(Object error)? test,
  }) =>
      _executeList().catchError(onError, test: test);

  @override
  Future<R> then<R>(
    FutureOr<R> Function(List<Map<String, dynamic>> value) onValue, {
    Function? onError,
  }) =>
      _executeList().then(onValue, onError: onError);

  @override
  Future<List<Map<String, dynamic>>> timeout(
    Duration timeLimit, {
    FutureOr<List<Map<String, dynamic>>> Function()? onTimeout,
  }) =>
      _executeList().timeout(timeLimit, onTimeout: onTimeout);

  @override
  Future<List<Map<String, dynamic>>> whenComplete(FutureOr<void> Function() action) =>
      _executeList().whenComplete(action);
}

/// Stream builder nhận realtime update qua `TABLE_CHANGED` trên WebSocket Server.
class ServerStreamBuilder extends Stream<List<Map<String, dynamic>>> {
  final ServerClient _client;
  final String _table;
  final List<String> _primaryKey;

  final List<Map<String, dynamic>> _filters = <Map<String, dynamic>>[];
  final List<Map<String, dynamic>> _orders = <Map<String, dynamic>>[];
  int? _limit;

  ServerStreamBuilder._({
    required ServerClient client,
    required String table,
    required List<String> primaryKey,
  })  : _client = client,
        _table = table,
        _primaryKey = primaryKey;

  ServerStreamBuilder eq(String column, Object value) {
    _filters.add(<String, dynamic>{'op': 'eq', 'col': column, 'val': value});
    return this;
  }

  ServerStreamBuilder neq(String column, Object value) {
    _filters.add(<String, dynamic>{'op': 'neq', 'col': column, 'val': value});
    return this;
  }

  ServerStreamBuilder order(String column, {bool ascending = true}) {
    _orders.add(<String, dynamic>{'col': column, 'asc': ascending});
    return this;
  }

  ServerStreamBuilder limit(int count) {
    _limit = count;
    return this;
  }

  @override
  StreamSubscription<List<Map<String, dynamic>>> listen(
    void Function(List<Map<String, dynamic>> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    late final StreamController<List<Map<String, dynamic>>> controller;
    StreamSubscription<String>? changeSub;
    Timer? fallbackPoll;
    bool disposed = false;

    Future<void> fetchSnapshot() async {
      if (disposed || controller.isClosed) return;
      try {
        final raw = await _client.executeCommand(
          command: 'STREAM_${_table.toUpperCase()}',
          payload: <String, dynamic>{
            'op': 'SELECT',
            'table': _table,
            'select': '*',
            'primaryKey': _primaryKey,
            if (_filters.isNotEmpty) 'filters': _filters,
            if (_orders.isNotEmpty) 'orders': _orders,
            if (_limit != null) 'limit': _limit,
          },
        );
        if (disposed || controller.isClosed) return;
        final rows = raw is List
            ? raw
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList()
            : const <Map<String, dynamic>>[];
        controller.add(rows);
      } catch (e, st) {
        if (!disposed && !controller.isClosed) {
          controller.addError(e, st);
        }
      }
    }

    controller = StreamController<List<Map<String, dynamic>>>(
      onListen: () {
        _client.sendSubscribe(_table);
        unawaited(fetchSnapshot());
        changeSub = _client.tableChanges
            .where((t) => t == _table)
            .listen((_) => unawaited(fetchSnapshot()));
        fallbackPoll = Timer.periodic(const Duration(seconds: 6), (_) {
          if (!_client.isWsConnected.value) {
            unawaited(fetchSnapshot());
          }
        });
      },
      onCancel: () async {
        disposed = true;
        fallbackPoll?.cancel();
        await changeSub?.cancel();
        _client.sendUnsubscribe(_table);
      },
    );

    return controller.stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}
