import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_food_life/shared/network/server_client.dart';
import 'package:smart_food_life/shared/network/tcp_auth.dart';

void main() {
  group('Pure TCP Raw Socket Protocol (ServerClient <-> ServerSocket)', () {
    late ServerSocket serverSocket;
    late int port;
    final connectedClients = <Socket>[];
    final receivedRawFrames = <String>[];
    final subscribedTables = <String>{};

    setUp(() async {
      receivedRawFrames.clear();
      subscribedTables.clear();
      serverSocket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      port = serverSocket.port;

      serverSocket.listen((Socket client) {
        connectedClients.add(client);
        client.write(
          'WELCOME|server|CONNECTED|${jsonEncode({'clientId': 1, 'serverPort': port, 'clientEndpoint': '127.0.0.1:${client.remotePort}'})}\n',
        );

        utf8.decoder.bind(client).transform(const LineSplitter()).listen((line) {
          receivedRawFrames.add(line);
          final p1 = line.indexOf('|');
          final p2 = line.indexOf('|', p1 + 1);
          final p3 = line.indexOf('|', p2 + 1);
          final frameType = line.substring(0, p1);
          final reqId = line.substring(p1 + 1, p2);
          final command = line.substring(p2 + 1, p3);
          final payload = jsonDecode(line.substring(p3 + 1)) as Map<String, dynamic>;

          if (frameType == 'SUB') {
            if (payload['table'] != null) {
              subscribedTables.add(payload['table'].toString());
            }
            client.write('RES|$reqId|OK|${jsonEncode({'command': command})}\n');
            return;
          }
          if (frameType == 'UNSUB') {
            subscribedTables.remove(payload['table']?.toString());
            return;
          }

          final op = (payload['op'] ?? '').toString();
          if (op == 'AUTH_SIGN_IN') {
            if (payload['email'] == 'khoi@gmail.com' &&
                payload['password'] == '123456') {
              client.write(
                'RES|$reqId|OK|${jsonEncode({'command': command, 'data': {'uid': 'u_khoi', 'email': 'khoi@gmail.com', 'displayName': 'Khởi', 'emailVerified': true}})}\n',
              );
            } else {
              client.write(
                'RES|$reqId|ERR|${jsonEncode({'command': command, 'error': {'message': 'Sai mật khẩu', 'code': 'wrong-password'}})}\n',
              );
            }
            return;
          }

          if (payload['table'] == 'error_table') {
            client.write(
              'RES|$reqId|ERR|${jsonEncode({'command': command, 'error': {'message': 'INSUFFICIENT_STOCK', 'code': 'P0001', 'details': 'Thiếu 100g thịt bò'}})}\n',
            );
            return;
          }

          if (op == 'RPC' && payload['rpc'] == 'complete_meal_fefo') {
            client.write(
              'RES|$reqId|OK|${jsonEncode({'command': command, 'data': {'status': 'COMPLETED', 'deducted_batches': 2}})}\n',
            );
            return;
          }

          if (payload['single'] == true) {
            client.write(
              'RES|$reqId|OK|${jsonEncode({'command': command, 'data': {'id': 'row_1', 'ten': 'Gạo ST25'}})}\n',
            );
            return;
          }

          if (payload['maybeSingle'] == true) {
            client.write(
              'RES|$reqId|OK|${jsonEncode({'command': command, 'data': null})}\n',
            );
            return;
          }

          client.write(
            'RES|$reqId|OK|${jsonEncode({'command': command, 'data': [{'id': 'unit_g', 'ten': 'Gram', 'he_so_quy_doi': 1.0}]})}\n',
          );
        });
      });
    });

    tearDown(() async {
      for (final c in connectedClients) {
        c.destroy();
      }
      await serverSocket.close();
    });

    test('sends line-framed SELECT packet over TCP Socket and logs interaction',
        () async {
      final client = ServerClient(host: '127.0.0.1', port: port);
      addTearDown(client.close);

      final rows = await client
          .from('don_vi')
          .select('id,ten,he_so_quy_doi')
          .eq('id', 'unit_g')
          .order('ten')
          .limit(5);

      expect(rows, hasLength(1));
      expect(rows.first['id'], 'unit_g');
      expect(receivedRawFrames, hasLength(1));
      expect(receivedRawFrames.first, startsWith('CMD|'));
      expect(receivedRawFrames.first, contains('|PANTRY_SELECT_DON_VI|'));
      expect(
        client.commandLogs.value.any((l) => l.contains('PANTRY_SELECT_DON_VI')),
        isTrue,
      );
    });

    test('supports RPC, single, maybeSingle, and PostgrestException mapping',
        () async {
      final client = ServerClient(host: '127.0.0.1', port: port);
      addTearDown(client.close);

      final rpcRes = await client.rpc(
        'complete_meal_fefo',
        params: {'p_meal_id': 'm1'},
      );
      expect(rpcRes['status'], 'COMPLETED');

      final singleRow =
          await client.from('thuc_pham_global').select().single();
      expect(singleRow['id'], 'row_1');

      final missing =
          await client.from('thuc_pham_global').select().maybeSingle();
      expect(missing, isNull);

      await expectLater(
        () => client.from('error_table').select(),
        throwsA(
          isA<PostgrestException>()
              .having((e) => e.code, 'code', 'P0001')
              .having((e) => e.message, 'message', 'INSUFFICIENT_STOCK'),
        ),
      );
    });

    test('authenticates standalone user over TCP Socket via TcpAuthClient',
        () async {
      await ServerClient.initialize(host: '127.0.0.1', port: port);
      addTearDown(ServerClient.instance.close);

      final cred = await TcpAuthClient.instance.signInWithEmailAndPassword(
        email: 'khoi@gmail.com',
        password: '123456',
      );
      expect(cred.user?.uid, 'u_khoi');
      expect(TcpAuthClient.instance.currentUser?.email, 'khoi@gmail.com');

      await expectLater(
        () => TcpAuthClient.instance.signInWithEmailAndPassword(
          email: 'khoi@gmail.com',
          password: 'wrong',
        ),
        throwsA(isA<TcpAuthException>()),
      );

      await TcpAuthClient.instance.signOut();
      expect(TcpAuthClient.instance.currentUser, isNull);
    });

    test('stream() subscribes via SUB| and re-fetches on EVT|TABLE_CHANGED',
        () async {
      final client = ServerClient(host: '127.0.0.1', port: port);
      addTearDown(client.close);

      final emissions = <List<Map<String, dynamic>>>[];
      final sub = client
          .from('lo_thuc_pham')
          .stream(primaryKey: ['id'])
          .eq('user_id', 'u1')
          .listen(emissions.add);
      addTearDown(sub.cancel);

      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(emissions.length, greaterThanOrEqualTo(1));
      expect(subscribedTables.contains('lo_thuc_pham'), isTrue);

      for (final s in connectedClients) {
        s.write(
          'EVT|broadcast|TABLE_CHANGED|${jsonEncode({'table': 'lo_thuc_pham', 'reason': 'INSERT'})}\n',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(emissions.length, greaterThanOrEqualTo(2));
    });

    test('returns TCP_UNREACHABLE when Server is not running', () async {
      final unusedServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = unusedServer.port;
      await unusedServer.close();

      final client = ServerClient(host: '127.0.0.1', port: deadPort);
      addTearDown(client.close);

      await expectLater(
        () => client.from('don_vi').select(),
        throwsA(
          isA<PostgrestException>().having((e) => e.code, 'code', 'TCP_UNREACHABLE'),
        ),
      );
    });
  });
}
