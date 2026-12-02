import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:smart_food_life/shared/network/server_client.dart';

class _RecordedPacket {
  _RecordedPacket({
    required this.transport,
    required this.packet,
  });

  final String transport;
  final Map<String, dynamic> packet;
}

class _MockProtocolServer {
  _MockProtocolServer._(this._server, {required this.enableWebSocket}) {
    _server.listen(_handleRequest);
  }

  final HttpServer _server;
  final bool enableWebSocket;
  final List<WebSocket> _sockets = <WebSocket>[];
  final List<_RecordedPacket> receivedPackets = <_RecordedPacket>[];
  final List<Map<String, dynamic>> controlMessages = <Map<String, dynamic>>[];
  final Set<String> subscribedTables = <String>{};

  Completer<void>? _nextSubscribeCompleter;
  Completer<void>? _nextUnsubscribeCompleter;

  Future<Map<String, dynamic>> Function(Map<String, dynamic> msg)? onCommand;

  static Future<_MockProtocolServer> start({bool enableWebSocket = true}) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _MockProtocolServer._(server, enableWebSocket: enableWebSocket);
  }

  String get wsUrl => 'ws://${_server.address.address}:${_server.port}/ws';
  String get httpCommandUrl =>
      'http://${_server.address.address}:${_server.port}/command';

  Future<void> waitForSubscribe() {
    _nextSubscribeCompleter ??= Completer<void>();
    return _nextSubscribeCompleter!.future;
  }

  Future<void> waitForUnsubscribe() {
    _nextUnsubscribeCompleter ??= Completer<void>();
    return _nextUnsubscribeCompleter!.future;
  }

  void broadcastTableChanged(String table, {String reason = 'INSERT'}) {
    final frame = jsonEncode(<String, dynamic>{
      'type': 'TABLE_CHANGED',
      'table': table,
      'reason': reason,
      'timestamp': DateTime.now().toIso8601String(),
    });
    for (final ws in List<WebSocket>.from(_sockets)) {
      ws.add(frame);
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final path = request.uri.path;

    if (path == '/ws' && WebSocketTransformer.isUpgradeRequest(request)) {
      if (!enableWebSocket) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final socket = await WebSocketTransformer.upgrade(request);
      _sockets.add(socket);

      socket.add(jsonEncode(<String, dynamic>{
        'type': 'WELCOME',
        'clientId': _sockets.length,
        'message': 'Connected to test command server',
      }));

      socket.listen(
        (dynamic raw) async {
          if (raw is! String) return;
          final msg = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          final type = msg['type']?.toString();

          if (type == 'SUBSCRIBE') {
            final table = msg['table']?.toString() ?? '';
            subscribedTables.add(table);
            controlMessages.add(msg);
            if (_nextSubscribeCompleter != null &&
                !_nextSubscribeCompleter!.isCompleted) {
              _nextSubscribeCompleter!.complete();
            }
            return;
          }

          if (type == 'UNSUBSCRIBE') {
            final table = msg['table']?.toString() ?? '';
            subscribedTables.remove(table);
            controlMessages.add(msg);
            if (_nextUnsubscribeCompleter != null &&
                !_nextUnsubscribeCompleter!.isCompleted) {
              _nextUnsubscribeCompleter!.complete();
            }
            return;
          }

          receivedPackets.add(_RecordedPacket(transport: 'WS', packet: msg));
          final response = await _buildCommandResponse(msg);
          socket.add(jsonEncode(response));
        },
        onDone: () => _sockets.remove(socket),
        onError: (_) => _sockets.remove(socket),
      );
      return;
    }

    if (path == '/command' && request.method == 'POST') {
      final bodyText = await utf8.decoder.bind(request).join();
      final msg = Map<String, dynamic>.from(jsonDecode(bodyText) as Map);
      receivedPackets.add(_RecordedPacket(transport: 'HTTP', packet: msg));
      final response = await _buildCommandResponse(msg);
      request.response.statusCode = HttpStatus.ok;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(response));
      await request.response.close();
      return;
    }

    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  Future<Map<String, dynamic>> _buildCommandResponse(
    Map<String, dynamic> msg,
  ) async {
    if (onCommand != null) {
      return onCommand!(msg);
    }
    return <String, dynamic>{
      'type': 'RESPONSE',
      'requestId': msg['requestId'],
      'command': msg['command'],
      'ok': true,
      'data': const <dynamic>[],
      'elapsedMs': 1,
    };
  }

  Future<void> close() async {
    for (final ws in List<WebSocket>.from(_sockets)) {
      await ws.close();
    }
    _sockets.clear();
    await _server.close(force: true);
  }
}

void main() {
  group('ServerClient WebSocket & HTTP protocol', () {
    late _MockProtocolServer server;
    late http.Client httpClient;
    late ServerClient client;

    setUp(() async {
      server = await _MockProtocolServer.start(enableWebSocket: true);
      httpClient = http.Client();
      client = ServerClient(
        serverUrl: server.wsUrl,
        httpClient: httpClient,
      );
    });

    tearDown(() async {
      await server.close();
      httpClient.close();
    });

    test(
      'sends SELECT with filters/order/limit over WebSocket and populates commandLogs',
      () async {
        server.onCommand = (msg) async {
          return <String, dynamic>{
            'type': 'RESPONSE',
            'requestId': msg['requestId'],
            'command': msg['command'],
            'ok': true,
            'data': <Map<String, dynamic>>[
              <String, dynamic>{
                'id': 'meal_1',
                'user_id': 'u1',
                'ngay_an': '2026-04-10',
                'buoi': 'LUNCH',
              },
            ],
            'elapsedMs': 4,
          };
        };

        final rows = await client
            .from('meals')
            .select('id,user_id,ngay_an,buoi')
            .eq('user_id', 'u1')
            .gte('ngay_an', '2026-04-01')
            .lte('ngay_an', '2026-04-30')
            .ilike('buoi', '%LUN%')
            .inFilter('id', <String>['meal_1', 'meal_2'])
            .or('trang_thai.eq.PLANNED,trang_thai.eq.COMPLETED')
            .order('ngay_an', ascending: true)
            .order('created_at', ascending: false)
            .limit(15);

        expect(client.isWsConnected.value, isTrue);
        expect(rows, hasLength(1));
        expect(rows.first['id'], 'meal_1');

        expect(server.receivedPackets, hasLength(1));
        final recorded = server.receivedPackets.single;
        expect(recorded.transport, 'WS');

        final packet = recorded.packet;
        expect(packet['type'], 'COMMAND');
        expect(packet['requestId'], startsWith('cmd_'));
        expect(packet['command'], 'MEAL_SELECT_MEALS');

        final payload = Map<String, dynamic>.from(packet['payload'] as Map);
        expect(payload['op'], 'SELECT');
        expect(payload['table'], 'meals');
        expect(payload['select'], 'id,user_id,ngay_an,buoi');
        expect(payload['limit'], 15);
        expect(payload['filters'], <Map<String, dynamic>>[
          <String, dynamic>{'op': 'eq', 'col': 'user_id', 'val': 'u1'},
          <String, dynamic>{'op': 'gte', 'col': 'ngay_an', 'val': '2026-04-01'},
          <String, dynamic>{'op': 'lte', 'col': 'ngay_an', 'val': '2026-04-30'},
          <String, dynamic>{'op': 'ilike', 'col': 'buoi', 'val': '%LUN%'},
          <String, dynamic>{
            'op': 'in',
            'col': 'id',
            'val': <String>['meal_1', 'meal_2'],
          },
          <String, dynamic>{
            'op': 'or',
            'col': '',
            'val': 'trang_thai.eq.PLANNED,trang_thai.eq.COMPLETED',
          },
        ]);
        expect(payload['orders'], <Map<String, dynamic>>[
          <String, dynamic>{'col': 'ngay_an', 'asc': true},
          <String, dynamic>{'col': 'created_at', 'asc': false},
        ]);

        final logs = client.commandLogs.value.join('\n');
        expect(logs, contains('WebSocket connected'));
        expect(logs, contains('CMD: MEAL_SELECT_MEALS (SELECT meals)'));
        expect(logs, contains('RES: MEAL_SELECT_MEALS OK (1 rows, 4ms)'));
      },
    );

    test(
      'sends INSERT, UPSERT, UPDATE, DELETE, RPC, single, and maybeSingle over WebSocket',
      () async {
        server.onCommand = (msg) async {
          final payload = Map<String, dynamic>.from(msg['payload'] as Map);
          final op = payload['op'];
          dynamic data;
          if (op == 'INSERT') {
            data = <Map<String, dynamic>>[
              <String, dynamic>{'id': 'm_new', 'buoi': 'DINNER'},
            ];
          } else if (op == 'UPSERT') {
            data = <Map<String, dynamic>>[
              <String, dynamic>{'id': 'notif_1', 'da_doc': false},
            ];
          } else if (op == 'UPDATE') {
            data = <Map<String, dynamic>>[
              <String, dynamic>{'id': 'm_new', 'trang_thai': 'COMPLETED'},
            ];
          } else if (op == 'DELETE') {
            data = const <Map<String, dynamic>>[];
          } else if (op == 'RPC') {
            data = <String, dynamic>{'deducted': 250, 'status': 'OK'};
          } else if (payload['single'] == true) {
            data = <String, dynamic>{'id': 'm_new', 'buoi': 'DINNER'};
          } else if (payload['maybeSingle'] == true) {
            data = null;
          }

          return <String, dynamic>{
            'type': 'RESPONSE',
            'requestId': msg['requestId'],
            'command': msg['command'],
            'ok': true,
            'data': data,
            'elapsedMs': 2,
          };
        };

        final inserted = await client
            .from('meals')
            .insert(<String, dynamic>{'id': 'm_new', 'buoi': 'DINNER'})
            .select();
        expect(inserted.single['id'], 'm_new');

        final upserted = await client.from('thong_bao').upsert(
          <String, dynamic>{'id': 'notif_1', 'da_doc': false},
          onConflict: 'id',
          ignoreDuplicates: true,
        );
        expect(upserted.single['id'], 'notif_1');

        final updated = await client
            .from('meals')
            .update(<String, dynamic>{'trang_thai': 'COMPLETED'})
            .eq('id', 'm_new');
        expect(updated.single['trang_thai'], 'COMPLETED');

        final deleted =
            await client.from('meal_items').delete().eq('meal_id', 'm_new');
        expect(deleted, isEmpty);

        final rpcResult = await client.rpc(
          'complete_meal_fefo',
          params: <String, dynamic>{'p_meal_id': 'm_new', 'p_user_id': 'u1'},
        );
        expect(rpcResult, <String, dynamic>{'deducted': 250, 'status': 'OK'});

        final singleRow =
            await client.from('meals').select().eq('id', 'm_new').single();
        expect(singleRow['buoi'], 'DINNER');

        final maybeRow = await client
            .from('meals')
            .select()
            .eq('id', 'missing_id')
            .maybeSingle();
        expect(maybeRow, isNull);

        expect(server.receivedPackets, hasLength(7));
        expect(
          server.receivedPackets.every((p) => p.transport == 'WS'),
          isTrue,
        );

        final insertPayload = Map<String, dynamic>.from(
          server.receivedPackets[0].packet['payload'] as Map,
        );
        expect(insertPayload['op'], 'INSERT');
        expect(insertPayload['select'], '*');
        expect(insertPayload['data'], <String, dynamic>{
          'id': 'm_new',
          'buoi': 'DINNER',
        });

        final upsertPayload = Map<String, dynamic>.from(
          server.receivedPackets[1].packet['payload'] as Map,
        );
        expect(upsertPayload['op'], 'UPSERT');
        expect(upsertPayload['onConflict'], 'id');
        expect(upsertPayload['ignoreDuplicates'], isTrue);

        final updatePayload = Map<String, dynamic>.from(
          server.receivedPackets[2].packet['payload'] as Map,
        );
        expect(updatePayload['op'], 'UPDATE');
        expect(updatePayload['data'], <String, dynamic>{
          'trang_thai': 'COMPLETED',
        });
        expect(updatePayload['filters'], <Map<String, dynamic>>[
          <String, dynamic>{'op': 'eq', 'col': 'id', 'val': 'm_new'},
        ]);

        final deletePayload = Map<String, dynamic>.from(
          server.receivedPackets[3].packet['payload'] as Map,
        );
        expect(deletePayload['op'], 'DELETE');
        expect(deletePayload['table'], 'meal_items');

        final rpcPacket = server.receivedPackets[4].packet;
        expect(rpcPacket['command'], 'MEAL_RPC_COMPLETE_MEAL_FEFO');
        expect(rpcPacket['payload'], <String, dynamic>{
          'op': 'RPC',
          'rpc': 'complete_meal_fefo',
          'params': <String, dynamic>{'p_meal_id': 'm_new', 'p_user_id': 'u1'},
        });

        final singlePayload = Map<String, dynamic>.from(
          server.receivedPackets[5].packet['payload'] as Map,
        );
        expect(singlePayload['single'], isTrue);

        final maybePayload = Map<String, dynamic>.from(
          server.receivedPackets[6].packet['payload'] as Map,
        );
        expect(maybePayload['maybeSingle'], isTrue);
      },
    );

    test(
      'maps server error payload cleanly to PostgrestException',
      () async {
        server.onCommand = (msg) async {
          return <String, dynamic>{
            'type': 'RESPONSE',
            'requestId': msg['requestId'],
            'command': msg['command'],
            'ok': false,
            'error': <String, dynamic>{
              'message': 'Insufficient stock for Thit bo',
              'code': 'P0001',
              'details': <String, dynamic>{'foodId': 'food_beef', 'shortage': 200},
              'hint': 'Add pantry batch before completing meal',
            },
            'elapsedMs': 3,
          };
        };

        await expectLater(
          client.rpc('complete_meal_fefo', params: <String, dynamic>{'id': 'm1'}),
          throwsA(
            isA<PostgrestException>()
                .having((e) => e.message, 'message', 'Insufficient stock for Thit bo')
                .having((e) => e.code, 'code', 'P0001')
                .having((e) => e.details, 'details', <String, dynamic>{
                  'foodId': 'food_beef',
                  'shortage': 200,
                })
                .having(
                  (e) => e.hint,
                  'hint',
                  'Add pantry batch before completing meal',
                ),
          ),
        );

        expect(
          client.commandLogs.value.join('\n'),
          contains(
            'ERROR: MEAL_RPC_COMPLETE_MEAL_FEFO -> Insufficient stock for Thit bo',
          ),
        );
      },
    );

    test(
      'falls back to HTTP POST /command when WebSocket is unavailable',
      () async {
        final httpOnlyServer =
            await _MockProtocolServer.start(enableWebSocket: false);
        final fallbackHttpClient = http.Client();
        addTearDown(() async {
          await httpOnlyServer.close();
          fallbackHttpClient.close();
        });

        httpOnlyServer.onCommand = (msg) async {
          return <String, dynamic>{
            'type': 'RESPONSE',
            'requestId': msg['requestId'],
            'command': msg['command'],
            'ok': true,
            'data': <Map<String, dynamic>>[
              <String, dynamic>{'id': 'recipe_1', 'ten': 'Pho bo'},
            ],
            'elapsedMs': 6,
          };
        };

        final fallbackClient = ServerClient(
          serverUrl: httpOnlyServer.wsUrl,
          httpClient: fallbackHttpClient,
        );

        expect(
          ServerConfig.toHttpCommandUri(Uri.parse(httpOnlyServer.wsUrl))
              .toString(),
          httpOnlyServer.httpCommandUrl,
        );

        final rows = await fallbackClient
            .from('cong_thuc')
            .select()
            .ilike('ten', '%Pho%');

        expect(fallbackClient.isWsConnected.value, isFalse);
        expect(rows, hasLength(1));
        expect(rows.first['ten'], 'Pho bo');
        expect(httpOnlyServer.receivedPackets, hasLength(1));
        expect(httpOnlyServer.receivedPackets.single.transport, 'HTTP');
        expect(
          httpOnlyServer.receivedPackets.single.packet['command'],
          'RECIPE_SELECT_CONG_THUC',
        );
        expect(
          fallbackClient.commandLogs.value.join('\n'),
          contains('dung HTTP fallback'),
        );
      },
    );

    test(
      'ServerStreamBuilder emits initial snapshot and re-fetches on TABLE_CHANGED',
      () async {
        var currentRows = <Map<String, dynamic>>[
          <String, dynamic>{'id': 'm1', 'user_id': 'u1', 'ngay_an': '2026-04-10'},
        ];

        server.onCommand = (msg) async {
          return <String, dynamic>{
            'type': 'RESPONSE',
            'requestId': msg['requestId'],
            'command': msg['command'],
            'ok': true,
            'data': currentRows,
            'elapsedMs': 1,
          };
        };

        final connected = await client.tryConnect();
        expect(connected, isTrue);

        final emitted = <List<Map<String, dynamic>>>[];
        final secondEmission = Completer<void>();

        final sub = client
            .from('meals')
            .stream(primaryKey: <String>['id'])
            .eq('user_id', 'u1')
            .order('ngay_an', ascending: true)
            .limit(10)
            .listen((rows) {
          emitted.add(rows);
          if (emitted.length == 2 && !secondEmission.isCompleted) {
            secondEmission.complete();
          }
        });
        addTearDown(sub.cancel);

        await server.waitForSubscribe();
        expect(server.subscribedTables, contains('meals'));

        // Wait until the initial snapshot is emitted before broadcasting change.
        while (emitted.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(emitted.first, hasLength(1));
        expect(emitted.first.first['id'], 'm1');

        final streamCommandPayload = Map<String, dynamic>.from(
          server.receivedPackets.first.packet['payload'] as Map,
        );
        expect(streamCommandPayload['primaryKey'], <String>['id']);
        expect(streamCommandPayload['filters'], <Map<String, dynamic>>[
          <String, dynamic>{'op': 'eq', 'col': 'user_id', 'val': 'u1'},
        ]);
        expect(streamCommandPayload['orders'], <Map<String, dynamic>>[
          <String, dynamic>{'col': 'ngay_an', 'asc': true},
        ]);
        expect(streamCommandPayload['limit'], 10);

        currentRows = <Map<String, dynamic>>[
          <String, dynamic>{'id': 'm1', 'user_id': 'u1', 'ngay_an': '2026-04-10'},
          <String, dynamic>{'id': 'm2', 'user_id': 'u1', 'ngay_an': '2026-04-11'},
        ];
        server.broadcastTableChanged('meals', reason: 'INSERT');

        await secondEmission.future.timeout(const Duration(seconds: 3));
        expect(emitted, hasLength(2));
        expect(emitted[1], hasLength(2));
        expect(emitted[1].last['id'], 'm2');

        await sub.cancel();
        await server.waitForUnsubscribe().timeout(const Duration(seconds: 2));
        expect(server.subscribedTables, isNot(contains('meals')));
      },
    );
  });
}
