import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:smart_food_life_server/postgres_data_store.dart';
import 'package:smart_food_life_server/tcp_data_store.dart';

class _ConnectedTcpClient {
  final int id;
  final Socket socket;
  final String remoteIp;
  final int remotePort;
  final Set<String> subscribedTables = <String>{};
  bool wantsServerLogBroadcast = false;
  String? authenticatedUid;

  _ConnectedTcpClient({
    required this.id,
    required this.socket,
    required this.remoteIp,
    required this.remotePort,
  });

  String get endpoint => '$remoteIp:$remotePort';

  void sendLine(String frameLine) {
    try {
      socket.write('$frameLine\n');
    } catch (_) {}
  }
}

/// Server TCP Socket thuần (`dart:io` ServerSocket + Socket) cho mô hình Client–Server Standalone.
/// Kết nối trực tiếp tới PostgreSQL qua giao thức TCP nhị phân (port 5432) — 0% HTTP/HTTPS/REST API.
class SmartFoodTcpServer {
  final ServerDataStore store;
  final int port;
  final bool managed;
  ServerSocket? _listener;
  bool _stopping = false;
  final Set<Future<void>> _pending = {};
  final Completer<void> _closed = Completer<void>();

  void _event(String type) {
    if (managed) {
      stdout.writeln('@manager ${jsonEncode({'type': type, 'clients': _clients.length, 'commands': _totalCommands, 'pending': _pending.length})}');
    }
  }

  Future<void> shutdown() async {
    if (_stopping) return;
    _stopping = true;
    _event('stopping');
    await _listener?.close();
    await Future.wait(_pending.toList());
    for (final client in _clients.values.toList()) {
      client.socket.destroy();
    }
    _clients.clear();
    await store.close();
    _event('stopped');
    if (!_closed.isCompleted) _closed.complete();
  }

  void _dispatch(_ConnectedTcpClient client, String line) {
    if (_stopping) return;
    late Future<void> task;
    task = _onPacketReceived(client, line).whenComplete(() {
      _pending.remove(task);
      _event('stats');
    });
    _pending.add(task);
    unawaited(task);
  }
  final List<String> _logHistory = <String>[];
  final Map<int, _ConnectedTcpClient> _clients = <int, _ConnectedTcpClient>{};

  static const int _maxHistory = 250;
  int _nextClientId = 1;
  int _totalCommands = 0;

  SmartFoodTcpServer({
    required this.store,
    required this.port,
    this.managed = false,
  });

  void _log(String line) {
    final now = DateTime.now().toIso8601String().substring(11, 23);
    final formatted = '[$now] $line';
    stdout.writeln(formatted);

    _logHistory.add(formatted);
    if (_logHistory.length > _maxHistory) {
      _logHistory.removeAt(0);
    }

    final encoded = jsonEncode({'line': formatted});
    for (final client in _clients.values) {
      if (client.wantsServerLogBroadcast) {
        client.sendLine('EVT|log|SERVER_LOG|$encoded');
      }
    }
  }

  Future<List<String>> _discoverLocalIpv4() async {
    final ips = <String>[];
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final nic in interfaces) {
        for (final addr in nic.addresses) {
          ips.add('${addr.address} (${nic.name})');
        }
      }
    } catch (_) {}
    if (ips.isEmpty) {
      ips.add('127.0.0.1 (Loopback)');
    }
    return ips;
  }

  Future<void> start() async {
    final serverSocket = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    _listener = serverSocket;
    if (_stopping) {
      await serverSocket.close();
      return;
    }
    final localIps = await _discoverLocalIpv4();

    _log('==================================================================');
    _log('[SERVER] Smart Food Life TCP Socket Server KHOI DONG!');
    _log('[SERVER] Dia chi IP phuc vu : ${localIps.join(' | ')}');
    _log('[SERVER] Android Emulator IP  : 10.0.2.2:$port (Localhost: 127.0.0.1:$port)');
    _log('[SERVER] Socket lang nghe tai : ${serverSocket.address.address}:${serverSocket.port}');
    _log('[SERVER] Giao thuc truyen nhan: TCP Raw Socket (Goi tin chuoi UTF-8)');
    _log('[SERVER] Co so du lieu        : ${store.description}');
    _log('==================================================================');

    _event('ready');
    await for (final socket in serverSocket) {
      unawaited(_handleClientConnection(socket, localIps.first));
    }
  }

  Future<void> _handleClientConnection(
    Socket socket,
    String primaryServerIp,
  ) async {
    final clientId = _nextClientId++;
    final remoteIp = socket.remoteAddress.address;
    final remotePort = socket.remotePort;
    final client = _ConnectedTcpClient(
      id: clientId,
      socket: socket,
      remoteIp: remoteIp,
      remotePort: remotePort,
    );
    _clients[clientId] = client;
    _event('stats');
    // Chan loi Write failed tren socket.done lam sap Server khi Client ngat ket noi dot ngot.
    unawaited(socket.done.catchError((Object _) {}));

    _log(
      '[SERVER] Tiep nhan ket noi Socket Client #$clientId tu ${client.endpoint} | Tong Client: ${_clients.length}',
    );

    final welcomePayload = jsonEncode({
      'clientId': clientId,
      'serverIp': primaryServerIp.split(' ').first,
      'serverPort': port,
      'clientEndpoint': client.endpoint,
      'protocol': 'TCP_RAW_SOCKET',
    });
    client.sendLine('WELCOME|server|CONNECTED|$welcomePayload');

    utf8.decoder
        .bind(socket)
        .transform(const LineSplitter())
        .listen(
          (line) => _dispatch(client, line),
          onDone: () {
            socket.destroy();
            _clients.remove(clientId);
            _event('stats');
            _log(
              '[SERVER] Client #$clientId (${client.endpoint}) dong ket noi Socket | Con lai: ${_clients.length}',
            );
          },
          onError: (Object err) {
            socket.destroy();
            _clients.remove(clientId);
            _event('stats');
            _log(
              '[SERVER] Client #$clientId (${client.endpoint}) loi Socket: $err',
            );
          },
        );
  }

  Future<void> _onPacketReceived(
    _ConnectedTcpClient client,
    String rawLine,
  ) async {
    final trimmed = rawLine.trim();
    if (trimmed.isEmpty) return;

    // Frame format: TYPE|REQUEST_ID|COMMAND|JSON_PAYLOAD
    final firstPipe = trimmed.indexOf('|');
    if (firstPipe <= 0) {
      _log(
        '[CLIENT #${client.id} (${client.endpoint}) -> SERVER] Goi tin khong hop le',
      );
      return;
    }
    final secondPipe = trimmed.indexOf('|', firstPipe + 1);
    final thirdPipe =
        secondPipe > 0 ? trimmed.indexOf('|', secondPipe + 1) : -1;
    if (secondPipe < 0 || thirdPipe < 0) {
      _log(
        '[CLIENT #${client.id} (${client.endpoint}) -> SERVER] Sai cu phap khung goi tin',
      );
      return;
    }

    final frameType = trimmed.substring(0, firstPipe);
    final requestId = trimmed.substring(firstPipe + 1, secondPipe);
    final command = trimmed.substring(secondPipe + 1, thirdPipe);
    final jsonPart = trimmed.substring(thirdPipe + 1);

    Map<String, dynamic> payload = <String, dynamic>{};
    try {
      final decoded = jsonDecode(jsonPart);
      if (decoded is Map) {
        payload = Map<String, dynamic>.from(decoded);
      }
    } catch (e) {
      final errPayload = jsonEncode({
        'command': command,
        'error': {'message': 'Loi parse JSON goi tin: $e', 'code': 'BAD_JSON'},
      });
      client.sendLine('RES|$requestId|ERR|$errPayload');
      return;
    }

    if (frameType == 'PING') {
      client.sendLine('PONG|$requestId|ALIVE|{}');
      return;
    }

    if (frameType == 'SUB') {
      if (command == 'SUBSCRIBE_SERVER_LOGS') {
        client.wantsServerLogBroadcast = true;
        client.sendLine(
          'RES|$requestId|OK|${jsonEncode({'command': command, 'data': {'history': _logHistory}})}',
        );
        return;
      }
      final table = payload['table']?.toString() ?? '';
      if (table.isNotEmpty) {
        client.subscribedTables.add(table);
        _log(
          '[CLIENT #${client.id} (${client.endpoint}) -> SERVER] GOI TIN NHAN: SUB|$requestId|$command|table=$table',
        );
        final resLine =
            'RES|$requestId|OK|${jsonEncode({'command': command, 'table': table})}';
        client.sendLine(resLine);
        _log(
          '[SERVER -> CLIENT #${client.id} (${client.endpoint})] TRA KET QUA: $resLine',
        );
      }
      return;
    }

    if (frameType == 'UNSUB') {
      if (command == 'UNSUBSCRIBE_SERVER_LOGS') {
        client.wantsServerLogBroadcast = false;
        return;
      }
      final table = payload['table']?.toString() ?? '';
      client.subscribedTables.remove(table);
      return;
    }

    await _processCommand(client, requestId, command, payload, trimmed);
  }

  Future<void> _processCommand(
    _ConnectedTcpClient client,
    String requestId,
    String command,
    Map<String, dynamic> payload,
    String rawPacket,
  ) async {
    _totalCommands++;
    final op = (payload['op'] ?? 'SELECT').toString().toUpperCase();
    final target =
        payload['rpc']?.toString() ?? payload['table']?.toString() ?? '-';

    final previewRaw = '$command op=$op target=$target';
    _log(
      '[CLIENT #${client.id} (${client.endpoint}) -> SERVER] GOI TIN NHAN (#$_totalCommands): $previewRaw',
    );
    _log(
      '[SERVER XU LY] Thuc thi $op tren $target (req=$requestId)...',
    );

    final sw = Stopwatch()..start();
    try {
      payload['_clientIp'] = client.remoteIp;
      payload['_authUid'] = client.authenticatedUid;
      final data = await store.execute(payload);
      sw.stop();

      if (op == 'AUTH_SIGN_IN' || op == 'AUTH_REGISTER') {
        if (data is Map && data['uid'] != null) {
          client.authenticatedUid = data['uid'].toString();
        }
      } else if (op == 'RPC' && payload['rpc']?.toString() == 'presence_offline') {
        client.authenticatedUid = null;
      }

      final responseJson = jsonEncode({
        'command': command,
        'data': data,
        'elapsedMs': sw.elapsedMilliseconds,
      });
      final resFrame = 'RES|$requestId|OK|$responseJson';
      client.sendLine(resFrame);

      final countDesc = data is List
          ? '${data.length} ban ghi'
          : (data == null ? 'null' : '1 ket qua');
      _log(
        '[SERVER -> CLIENT #${client.id} (${client.endpoint})] TRA KET QUA: RES|$requestId|OK|$command ($countDesc, ${sw.elapsedMilliseconds}ms)',
      );

      final table = payload['table']?.toString();
      if (table != null &&
          table.isNotEmpty &&
          (op == 'INSERT' ||
              op == 'UPDATE' ||
              op == 'UPSERT' ||
              op == 'DELETE')) {
        _broadcastTableChanged(table, op);
      } else if (op == 'RPC') {
        final rpcName = payload['rpc']?.toString() ?? '';
        if (rpcName == 'complete_meal_fefo' ||
            rpcName == 'sync_shopping_to_pantry' ||
            rpcName == 'reschedule_meal_atomic') {
          _broadcastTableChanged('meals', 'RPC:$rpcName');
          _broadcastTableChanged('lo_thuc_pham', 'RPC:$rpcName');
          _broadcastTableChanged('bien_dong_kho', 'RPC:$rpcName');
          _broadcastTableChanged('chi_tiet_mua', 'RPC:$rpcName');
        }
      }
    } on TcpStoreException catch (e) {
      sw.stop();
      final errFrame = 'RES|$requestId|ERR|${jsonEncode({
            'command': command,
            'error': e.toJson(),
            'elapsedMs': sw.elapsedMilliseconds,
          })}';
      client.sendLine(errFrame);
      _log(
        '[SERVER -> CLIENT #${client.id} (${client.endpoint})] TRA KET QUA: RES|$requestId|ERR(${e.code})|${e.message}',
      );
    } catch (e) {
      sw.stop();
      final errFrame = 'RES|$requestId|ERR|${jsonEncode({
            'command': command,
            'error': {'message': e.toString(), 'code': 'SERVER_ERROR'},
            'elapsedMs': sw.elapsedMilliseconds,
          })}';
      client.sendLine(errFrame);
      _log(
        '[SERVER -> CLIENT #${client.id} (${client.endpoint})] TRA KET QUA: RES|$requestId|ERR(SERVER_ERROR)|$e',
      );
    }
  }

  void _broadcastTableChanged(String table, String reason) {
    var notified = 0;
    final eventJson = jsonEncode({
      'table': table,
      'reason': reason,
      'timestamp': DateTime.now().toIso8601String(),
    });
    final evtFrame = 'EVT|broadcast|TABLE_CHANGED|$eventJson';
    for (final client in _clients.values) {
      if (client.subscribedTables.contains(table)) {
        client.sendLine(evtFrame);
        notified++;
      }
    }
    if (notified > 0) {
      _log(
        '[SERVER -> $notified CLIENT] BROADCAST: EVT|broadcast|TABLE_CHANGED|$table ($reason)',
      );
    }
  }
}

Map<String, String> _loadEnvFile() {
  final out = <String, String>{};
  for (final path in const <String>['server/.env', '.env']) {
    final f = File(path);
    if (!f.existsSync()) continue;
    for (final rawLine in f.readAsLinesSync()) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final eq = line.indexOf('=');
      if (eq <= 0) continue;
      final k = line.substring(0, eq).trim();
      final v = line.substring(eq + 1).trim();
      out[k] = v;
    }
    break;
  }
  return out;
}

Future<void> main(List<String> args) async {
  final fileEnv = _loadEnvFile();
  String env(String key, String fallback) =>
      Platform.environment[key] ?? fileEnv[key] ?? fallback;

  var port = int.tryParse(env('PORT', '9000')) ?? 9000;
  if (args.isNotEmpty) {
    port = int.tryParse(args.first) ?? port;
  }

  final dbMode = env('DB_MODE', 'postgres').toLowerCase();
  final jsonPath = env('DB_PATH', 'server/data/database.json');
  final fallbackJson = env('DB_FALLBACK_JSON', 'false').toLowerCase() == 'true';

  ServerDataStore store;
  if (dbMode == 'json') {
    store = TcpDataStore(storagePath: jsonPath);
  } else {
    final pgHost = env('DB_HOST', '127.0.0.1');
    final pgPort = int.tryParse(env('DB_PORT', '5432')) ?? 5432;
    final pgDb = env('DB_NAME', 'smart_food_life');
    final pgUser = env('DB_USER', 'postgres');
    final pgPass = env('DB_PASS', '123456');
    final pgSsl = env('DB_SSL', 'disable').toLowerCase() == 'require';

    final pgStore = PostgresDataStore(
      host: pgHost,
      port: pgPort,
      database: pgDb,
      username: pgUser,
      password: pgPass,
      useSsl: pgSsl,
    );

    try {
      await pgStore.connect();
      store = pgStore;
    } catch (e) {
      if (fallbackJson) {
        stdout.writeln(
          '[SERVER WARN] Chua ket noi duoc PostgreSQL ($pgHost:$pgPort/$pgDb): $e -> Tu dong dung JSON Fallback ($jsonPath)',
        );
        store = TcpDataStore(storagePath: jsonPath);
      } else {
        stderr.writeln('============================================================');
        stderr.writeln('[SERVER ERROR] Khong ket noi duoc toi PostgreSQL!');
        stderr.writeln('  Dia chi: $pgUser@$pgHost:$pgPort/$pgDb');
        stderr.writeln('  Chi tiet: $e');
        stderr.writeln('  Cach khac phuc nhanh cho nhom:');
        stderr.writeln('   1) Chay Docker: docker compose up -d');
        stderr.writeln('   2) Hoac cai PostgreSQL + chay file server/sql/init_full_postgres.sql');
        stderr.writeln('   3) Hoac dat DB_MODE=json de dung che do JSON offline');
        stderr.writeln('============================================================');
        exitCode = 1;
        return;
      }
    }
  }

  final managed = args.contains('--managed');
  final server = SmartFoodTcpServer(store: store, port: port, managed: managed);
  StreamSubscription<String>? control;
  try {
    final serving = server.start();
    if (managed) {
      control = stdin.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
        if (line.trim() == 'shutdown') unawaited(server.shutdown());
      });
    }
    await serving;
    if (server._stopping) await server._closed.future;
  } finally {
    await control?.cancel();
    await store.close();
  }
}
