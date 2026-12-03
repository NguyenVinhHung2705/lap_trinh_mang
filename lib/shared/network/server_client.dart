import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Ngoại lệ chuẩn tương thích với toàn bộ module khi Server/Store báo lỗi.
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
      message: json['message']?.toString() ?? 'Lỗi từ TCP Server',
      code: json['code']?.toString(),
      details: json['details'],
      hint: json['hint']?.toString(),
    );
  }

  @override
  String toString() =>
      'PostgrestException(message: $message, code: $code, details: $details, hint: $hint)';
}

/// Giữ tương thích chữ ký constructor ở toàn bộ 5 module & unit test.
typedef SupabaseClient = ServerClient;

/// Cấu hình địa chỉ IP và TCP Socket Port của Dart Server (Standalone).
class ServerConfig {
  static const String _envHost = String.fromEnvironment(
    'SERVER_HOST',
    defaultValue: '',
  );
  static const int _envPort = int.fromEnvironment(
    'SERVER_PORT',
    defaultValue: 9000,
  );

  static String defaultHost() {
    if (_envHost.isNotEmpty) return _envHost;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return '10.0.2.2';
    }
    return '127.0.0.1';
  }

  static int defaultPort() => _envPort > 0 ? _envPort : 9000;
}

/// Client TCP Raw Socket (`dart:io` Socket) kết nối trực tiếp tới Dart Server.
/// Tuyệt đối không dùng HTTP, HTTPS, WebSocket hay REST API.
class ServerClient {
  ServerClient({
    String? host,
    int? port,
  })  : _host = (host != null && host.trim().isNotEmpty)
            ? host.trim()
            : ServerConfig.defaultHost(),
        _port = (port != null && port > 0) ? port : ServerConfig.defaultPort();

  static ServerClient? _instance;

  static ServerClient get instance => _instance ??= ServerClient();

  static Future<ServerClient> initialize({String? host, int? port}) async {
    final client = ServerClient(host: host, port: port);
    _instance = client;
    await client.tryConnect();
    return client;
  }

  String _host;
  int _port;

  Socket? _socket;
  StreamSubscription<String>? _lineSub;
  Future<bool>? _connectingFuture;
  int _seq = 0;

  int _logViewerCount = 0;
  bool _wantsLogStream = false;

  final Map<String, Completer<Map<String, dynamic>>> _pending =
      <String, Completer<Map<String, dynamic>>>{};
  final Set<String> _activeSubscriptions = <String>{};
  final StreamController<String> _tableChangedController =
      StreamController<String>.broadcast();

  final ValueNotifier<bool> isConnected = ValueNotifier<bool>(false);
  ValueNotifier<bool> get isWsConnected => isConnected;

  final ValueNotifier<String> endpointNotifier = ValueNotifier<String>('');
  final ValueNotifier<String> serverInfoNotifier = ValueNotifier<String>('');
  final ValueNotifier<List<String>> commandLogs =
      ValueNotifier<List<String>>(<String>[]);
  final ValueNotifier<List<String>> serverStreamLogs =
      ValueNotifier<List<String>>(<String>[]);
  final ValueNotifier<String> serverLogStatus = ValueNotifier<String>('idle');

  static const int _maxLogs = 200;

  String get host => _host;
  int get port => _port;
  String get currentEndpoint => '$_host:$_port';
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

  Future<bool> updateEndpoint(String newHost, int newPort) async {
    await close();
    final trimmed = newHost.trim();
    if (trimmed.isNotEmpty) _host = trimmed;
    if (newPort > 0 && newPort <= 65535) _port = newPort;
    endpointNotifier.value = '$_host:$_port';
    _appendLog('[CLIENT] Doi dia chi TCP Socket -> $_host:$_port');
    final ok = await tryConnect();
    if (ok && _wantsLogStream) {
      await _subscribeServerLogs();
    }
    return ok;
  }

  Future<bool> tryConnect() async {
    endpointNotifier.value = '$_host:$_port';
    if (_socket != null && isConnected.value) return true;
    if (_connectingFuture != null) return _connectingFuture!;

    final future = _connectInternal();
    _connectingFuture = future;
    try {
      return await future;
    } finally {
      _connectingFuture = null;
    }
  }

  Future<bool> _connectInternal() async {
    if (_wantsLogStream) {
      serverLogStatus.value = 'connecting';
    }
    try {
      final socket = await Socket.connect(
        _host,
        _port,
        timeout: const Duration(seconds: 3),
      );
      _socket = socket;
      isConnected.value = true;
      _appendLog('[CLIENT -> SERVER] Mo ket noi TCP Socket toi $_host:$_port');

      _lineSub = utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .listen(
            _handleTcpLine,
            onDone: () => _handleDisconnect('Server dong Socket'),
            onError: (Object e) => _handleDisconnect('Loi Socket: $e'),
          );

      for (final table in _activeSubscriptions.toList()) {
        final reqId = 'sub_${++_seq}';
        final frame =
            'SUB|$reqId|SUBSCRIBE_TABLE|${jsonEncode({'table': table})}';
        _sendRawFrame(frame);
        _appendLog('[CLIENT -> SERVER] GUI: $frame');
      }

      if (_wantsLogStream) {
        unawaited(_subscribeServerLogs());
      }
      return true;
    } catch (e) {
      isConnected.value = false;
      _socket = null;
      if (_wantsLogStream) {
        serverLogStatus.value = 'disconnected';
      }
      _appendLog('[CLIENT] Chua ket noi duoc $_host:$_port ($e)');
      return false;
    }
  }

  void _handleDisconnect(String reason) {
    isConnected.value = false;
    serverInfoNotifier.value = '';
    if (_wantsLogStream) {
      serverLogStatus.value = 'disconnected';
    }
    _lineSub?.cancel();
    _lineSub = null;
    _socket = null;

    if (_pending.isNotEmpty) {
      final err = PostgrestException(
        message: 'Mat ket noi TCP Socket toi Server ($reason)',
        code: 'TCP_DISCONNECTED',
      );
      for (final c in _pending.values) {
        if (!c.isCompleted) c.completeError(err);
      }
      _pending.clear();
    }
  }

  Future<void> close() async {
    isConnected.value = false;
    serverInfoNotifier.value = '';
    serverLogStatus.value = 'idle';
    await _lineSub?.cancel();
    _lineSub = null;
    await _socket?.close();
    _socket?.destroy();
    _socket = null;
  }

  void _handleTcpLine(String rawLine) {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) return;

    final firstPipe = trimmed.indexOf('|');
    final secondPipe =
        firstPipe > 0 ? trimmed.indexOf('|', firstPipe + 1) : -1;
    final thirdPipe =
        secondPipe > 0 ? trimmed.indexOf('|', secondPipe + 1) : -1;
    if (firstPipe <= 0 || secondPipe < 0 || thirdPipe < 0) return;

    final frameType = trimmed.substring(0, firstPipe);
    final reqId = trimmed.substring(firstPipe + 1, secondPipe);
    final statusOrCmd = trimmed.substring(secondPipe + 1, thirdPipe);
    final jsonPart = trimmed.substring(thirdPipe + 1);

    Map<String, dynamic> body = <String, dynamic>{};
    try {
      final decoded = jsonDecode(jsonPart);
      if (decoded is Map) {
        body = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      return;
    }

    if (frameType == 'WELCOME') {
      final cid = body['clientId'];
      final ep = body['clientEndpoint'] ?? '$_host:$_port';
      serverInfoNotifier.value = 'Client #$cid @ $_host:$_port';
      _appendLog('[SERVER -> CLIENT] WELCOME|$cid ($ep)');
      return;
    }

    if (frameType == 'EVT') {
      if (statusOrCmd == 'SERVER_LOG') {
        final logLine = body['line']?.toString();
        if (logLine != null && logLine.isNotEmpty) {
          final next = List<String>.from(serverStreamLogs.value)..add(logLine);
          if (next.length > _maxLogs) {
            next.removeRange(0, next.length - _maxLogs);
          }
          serverStreamLogs.value = next;
        }
        return;
      }
      if (statusOrCmd == 'TABLE_CHANGED') {
        final table = body['table']?.toString();
        if (table != null && table.isNotEmpty) {
          _appendLog('[SERVER -> CLIENT] EVT|TABLE_CHANGED|$table');
          _tableChangedController.add(table);
        }
      }
      return;
    }

    if (frameType == 'RES' && _pending.containsKey(reqId)) {
      final completer = _pending.remove(reqId)!;
      if (!completer.isCompleted) {
        completer.complete(<String, dynamic>{
          'ok': statusOrCmd == 'OK',
          ...body,
        });
      }
    }
  }

  void acquireLogViewer() {
    _logViewerCount++;
    _wantsLogStream = true;
    if (_logViewerCount == 1) {
      unawaited(_subscribeServerLogs());
    }
  }

  void releaseLogViewer() {
    if (_logViewerCount > 0) _logViewerCount--;
    if (_logViewerCount == 0) {
      _wantsLogStream = false;
      serverLogStatus.value = 'idle';
      if (_socket != null && isConnected.value) {
        _sendRawFrame('UNSUB|log|UNSUBSCRIBE_SERVER_LOGS|{}');
      }
    }
  }

  Future<void> reconnectAndWatchLogs() async {
    await close();
    _wantsLogStream = true;
    final ok = await tryConnect();
    if (ok) {
      await _subscribeServerLogs();
    }
  }

  Future<void> _subscribeServerLogs() async {
    serverLogStatus.value = 'connecting';
    final connected = await tryConnect();
    if (!connected || _socket == null) {
      serverLogStatus.value = 'disconnected';
      return;
    }
    try {
      final reqId = 'sub_logs_${++_seq}';
      final completer = Completer<Map<String, dynamic>>();
      _pending[reqId] = completer;
      _sendRawFrame('SUB|$reqId|SUBSCRIBE_SERVER_LOGS|{}');
      final res = await completer.future.timeout(const Duration(seconds: 5));
      if (res['ok'] == true) {
        serverLogStatus.value = 'live';
        final data = res['data'];
        if (data is Map && data['history'] is List) {
          final hist = (data['history'] as List).map((e) => e.toString()).toList();
          if (hist.length > _maxLogs) {
            hist.removeRange(0, hist.length - _maxLogs);
          }
          serverStreamLogs.value = hist;
        }
      }
    } catch (_) {
      serverLogStatus.value = isConnected.value ? 'live' : 'disconnected';
    }
  }

  void _sendRawFrame(String frameLine) {
    _socket?.write('$frameLine\n');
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
    _activeSubscriptions.add(table);
    if (_socket == null || !isConnected.value) return;
    final reqId = 'sub_${++_seq}';
    final frame = 'SUB|$reqId|SUBSCRIBE_TABLE|${jsonEncode({'table': table})}';
    _sendRawFrame(frame);
    _appendLog('[CLIENT -> SERVER] GUI: $frame');
  }

  void sendUnsubscribe(String table) {
    _activeSubscriptions.remove(table);
    if (_socket == null || !isConnected.value) return;
    final reqId = 'unsub_${++_seq}';
    _sendRawFrame(
      'UNSUB|$reqId|UNSUBSCRIBE_TABLE|${jsonEncode({'table': table})}',
    );
  }

  Future<dynamic> executeCommand({
    required String command,
    required Map<String, dynamic> payload,
  }) async {
    final connected = await tryConnect();
    if (!connected || _socket == null) {
      final ex = PostgrestException(
        message: 'Khong ket noi duoc toi Dart TCP Server ($_host:$_port)',
        code: 'TCP_UNREACHABLE',
      );
      _appendLog('[CLIENT] LOI KET NOI: ${ex.message}');
      throw ex;
    }

    _seq++;
    final requestId = 'cmd_${DateTime.now().millisecondsSinceEpoch}_$_seq';
    final frame = 'CMD|$requestId|$command|${jsonEncode(payload)}';

    final preview = frame.length > 130 ? '${frame.substring(0, 130)}...' : frame;
    _appendLog('[CLIENT -> SERVER] GUI: $preview');

    final completer = Completer<Map<String, dynamic>>();
    _pending[requestId] = completer;
    late Map<String, dynamic> response;
    try {
      _sendRawFrame(frame);
      response = await completer.future.timeout(const Duration(seconds: 20));
    } catch (e) {
      _pending.remove(requestId);
      if (e is PostgrestException) rethrow;
      throw PostgrestException(
        message: 'Loi truyen goi tin TCP ($command): $e',
        code: 'TCP_TIMEOUT',
      );
    }

    if (response['ok'] != true) {
      final rawErr = response['error'];
      final errMap = rawErr is Map
          ? Map<String, dynamic>.from(rawErr)
          : <String, dynamic>{'message': rawErr?.toString() ?? 'Server error'};
      final ex = PostgrestException.fromJson(errMap);
      _appendLog('[SERVER -> CLIENT] NHAN LOI: RES|$requestId|ERR|${ex.message}');
      throw ex;
    }

    final data = response['data'];
    final elapsed = response['elapsedMs'];
    final countText = data is List ? '${data.length} ban ghi' : '1 ket qua';
    _appendLog(
      '[SERVER -> CLIENT] NHAN: RES|$requestId|OK|$command ($countText${elapsed != null ? ', ${elapsed}ms' : ''})',
    );

    final op = (payload['op'] ?? 'SELECT').toString().toUpperCase();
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

/// Đại diện một bảng dữ liệu trên Dart TCP Server.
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
  Future<List<Map<String, dynamic>>> whenComplete(
          FutureOr<void> Function() action) =>
      _executeList().whenComplete(action);
}

/// Stream cập nhật realtime mỗi khi Server broadcast `EVT|broadcast|TABLE_CHANGED`.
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
      },
      onCancel: () async {
        disposed = true;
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
