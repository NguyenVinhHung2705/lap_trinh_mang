import 'dart:convert';
import 'dart:math';

import 'package:postgres/postgres.dart';
import 'package:smart_food_life_server/tcp_data_store.dart';

/// Tầng lưu trữ PostgreSQL thật giao tiếp qua TCP Wire Protocol (`package:postgres`, port 5432/6543).
/// Tuyệt đối không dùng HTTP, HTTPS hay REST API.
class PostgresDataStore implements ServerDataStore {
  final String host;
  final int port;
  final String database;
  final String username;
  final String password;
  final bool useSsl;

  Connection? _conn;
  final Map<String, Map<String, String>> _colTypes =
      <String, Map<String, String>>{};
  final Random _rng = Random();

  static final RegExp _identRegex = RegExp(r'^[a-zA-Z_][a-zA-Z0-9_]*$');

  PostgresDataStore({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
    this.useSsl = false,
  });

  @override
  String get description =>
      'PostgreSQL TCP ($username@$host:$port/$database, ssl=$useSsl)';

  Future<Connection> _ensureConnected() async {
    if (_conn != null && _conn!.isOpen) {
      return _conn!;
    }
    final conn = await Connection.open(
      Endpoint(
        host: host,
        port: port,
        database: database,
        username: username,
        password: password,
      ),
      settings: ConnectionSettings(
        sslMode: useSsl ? SslMode.require : SslMode.disable,
        connectTimeout: const Duration(seconds: 10),
        queryTimeout: const Duration(seconds: 20),
      ),
    );
    _conn = conn;
    // Apply small, backward-compatible schema migrations for databases that
    // were created before newer module columns were introduced.
    try {
      await conn.execute(
        "ALTER TABLE IF EXISTS cong_thuc "
        "ADD COLUMN IF NOT EXISTS pham_vi_hien_thi TEXT NOT NULL DEFAULT 'PRIVATE'",
      );
      await conn.execute(
        "ALTER TABLE IF EXISTS user_profiles "
        "ADD COLUMN IF NOT EXISTS role TEXT NOT NULL DEFAULT 'USER'",
      );
      await conn.execute(
        "ALTER TABLE IF EXISTS user_profiles "
        "ADD COLUMN IF NOT EXISTS last_ip TEXT",
      );
      await conn.execute(
        "ALTER TABLE IF EXISTS user_profiles "
        "ADD COLUMN IF NOT EXISTS last_ip_location TEXT",
      );
      await conn.execute(
        "ALTER TABLE IF EXISTS user_profiles "
        "ADD COLUMN IF NOT EXISTS last_seen_at TIMESTAMPTZ",
      );
      await conn.execute(
        "ALTER TABLE IF EXISTS user_profiles "
        "ADD COLUMN IF NOT EXISTS is_online BOOLEAN NOT NULL DEFAULT FALSE",
      );
    } catch (_) {
      // A managed database may deny DDL to the application user. Continue so
      // databases that already contain the column remain fully usable.
    }
    await _loadColumnMetadata(conn);
    return conn;
  }

  Future<void> connect() async {
    await _ensureConnected();
  }

  Future<void> _loadColumnMetadata(Connection conn) async {
    _colTypes.clear();
    final res = await conn.execute(
      "SELECT table_name, column_name, data_type FROM information_schema.columns WHERE table_schema = 'public'",
    );
    for (final row in res) {
      final t = row[0]?.toString() ?? '';
      final c = row[1]?.toString() ?? '';
      final dt = row[2]?.toString() ?? 'text';
      if (t.isNotEmpty && c.isNotEmpty) {
        _colTypes.putIfAbsent(t, () => <String, String>{})[c] = dt;
      }
    }
  }

  String _assertIdent(String ident, {String kind = 'identifier'}) {
    final trimmed = ident.trim();
    if (!_identRegex.hasMatch(trimmed)) {
      throw TcpStoreException(
        message: 'Ten $kind khong hop le: $ident',
        code: 'BAD_REQUEST',
      );
    }
    return trimmed;
  }

  String _castPlaceholder(String table, String col, String paramName) {
    final dt = _colTypes[table]?[col];
    switch (dt) {
      case 'uuid':
        return '@$paramName::uuid';
      case 'date':
        return '@$paramName::date';
      case 'timestamp with time zone':
        return '@$paramName::timestamptz';
      case 'timestamp without time zone':
        return '@$paramName::timestamp';
      case 'numeric':
      case 'double precision':
        return '@$paramName::numeric';
      case 'integer':
      case 'bigint':
      case 'smallint':
        return '@$paramName::integer';
      case 'boolean':
        return '@$paramName::boolean';
      default:
        return '@$paramName';
    }
  }

  dynamic _coerceParamValue(String table, String col, dynamic val) {
    if (val == null) return null;
    final dt = _colTypes[table]?[col];
    if (dt == 'boolean') {
      if (val is bool) return val;
      return val.toString().toLowerCase() == 'true';
    }
    if (dt == 'integer' || dt == 'bigint' || dt == 'smallint') {
      if (val is int) return val;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString()) ?? val.toString();
    }
    if (dt == 'numeric' || dt == 'double precision') {
      if (val is num) return val.toString();
      return val.toString();
    }
    return val.toString();
  }

  String _generateUuid() {
    String hex(int count) {
      final buf = StringBuffer();
      for (var i = 0; i < count; i++) {
        buf.write(_rng.nextInt(16).toRadixString(16));
      }
      return buf.toString();
    }

    return '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + _rng.nextInt(4)).toRadixString(16)}${hex(3)}-${hex(12)}';
  }

  @override
  Future<dynamic> execute(Map<String, dynamic> payload) async {
    final conn = await _ensureConnected();
    final op = (payload['op'] ?? 'SELECT').toString().toUpperCase();

    try {
      switch (op) {
        case 'AUTH_SIGN_IN':
          return await _authSignIn(conn, payload);
        case 'AUTH_REGISTER':
          return await _authRegister(conn, payload);
        case 'AUTH_UPDATE_USER':
          return await _authUpdateUser(conn, payload);
        case 'AUTH_CHANGE_PASSWORD':
          return await _authChangePassword(conn, payload);
        case 'AUTH_RESET_PASSWORD':
          return await _authResetPassword(conn, payload);
        case 'RPC':
          final rpc = payload['rpc']?.toString() ?? '';
          final params = payload['params'] is Map
              ? Map<String, dynamic>.from(payload['params'] as Map)
              : <String, dynamic>{};
          // Preserve the identity established by the TCP connection. These
          // fields are server-owned and must not come from the client payload.
          params['_authUid'] = payload['_authUid'];
          params['_clientIp'] = payload['_clientIp'];
          return await _executeRpc(conn, rpc, params);
      }

      final table = _assertIdent(
        payload['table']?.toString() ?? '',
        kind: 'table',
      );
      List<Map<String, dynamic>> rawRows;
      switch (op) {
        case 'SELECT':
          rawRows = await _select(conn, table, payload);
          break;
        case 'INSERT':
          rawRows = await _insert(conn, table, payload);
          break;
        case 'UPSERT':
          rawRows = await _upsert(conn, table, payload);
          break;
        case 'UPDATE':
          rawRows = await _update(conn, table, payload);
          break;
        case 'DELETE':
          rawRows = await _delete(conn, table, payload);
          break;
        default:
          throw TcpStoreException(
            message: 'Operation khong hop le: $op',
            code: 'UNSUPPORTED_OP',
          );
      }

      return _applyCardinality(
        rawRows,
        single: payload['single'] == true,
        maybeSingle: payload['maybeSingle'] == true,
      );
    } on ServerException catch (e) {
      throw TcpStoreException(
        message: e.message,
        code: e.code ?? 'PG_ERROR',
        details: e.detail,
        hint: e.hint,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // AUTH QUERIES ON POSTGRESQL (`accounts` + `user_profiles`)
  // ---------------------------------------------------------------------------
  Map<String, dynamic> _toPublicAccount(Map<String, dynamic> row) => {
        'uid': row['uid']?.toString(),
        'email': row['email']?.toString(),
        'displayName': row['display_name']?.toString(),
        'photoURL': row['avatar_url']?.toString(),
        'phoneNumber': row['phone_number']?.toString(),
        'emailVerified': row['email_verified'] == true,
      };

  Future<Map<String, dynamic>> _authSignIn(
    Connection conn,
    Map<String, dynamic> payload,
  ) async {
    final email = (payload['email'] ?? '').toString().trim().toLowerCase();
    final password = (payload['password'] ?? '').toString();

    final res = await conn.execute(
      Sql.named(
        'SELECT uid, email, password, display_name, avatar_url, phone_number, email_verified '
        'FROM accounts WHERE LOWER(email) = @email LIMIT 1',
      ),
      parameters: {'email': email},
    );
    if (res.isEmpty) {
      throw TcpStoreException(
        message: 'Email hoặc mật khẩu không đúng.',
        code: 'user-not-found',
      );
    }
    final map = res.first.toColumnMap();
    if ((map['password'] ?? '').toString() != password) {
      throw TcpStoreException(
        message: 'Email hoặc mật khẩu không đúng.',
        code: 'wrong-password',
      );
    }
    final ip = payload['_clientIp']?.toString();
    if (ip != null && ip.isNotEmpty) {
      await conn.execute(Sql.named(
        "UPDATE user_profiles SET last_ip=@ip, last_ip_location=@location, last_seen_at=NOW(), is_online=TRUE, updated_at=NOW() WHERE id=@uid",
      ), parameters: {
        'uid': map['uid']?.toString(),
        'ip': ip,
        'location': _ipLocationLabel(ip),
      });
    }
    return _toPublicAccount(map);
  }

  String _ipLocationLabel(String ip) {
    if (ip == '127.0.0.1' || ip == '::1' || ip.startsWith('10.') || ip.startsWith('192.168.') || ip.startsWith('172.')) {
      return 'Mạng nội bộ / máy ảo (không định vị được)';
    }
    return 'Chưa định vị tự động';
  }

  Future<Map<String, dynamic>> _authRegister(
    Connection conn,
    Map<String, dynamic> payload,
  ) async {
    final email = (payload['email'] ?? '').toString().trim().toLowerCase();
    final password = (payload['password'] ?? '').toString();
    final displayName = (payload['displayName'] ?? '').toString().trim();

    if (email.isEmpty || !email.contains('@')) {
      throw TcpStoreException(
        message: 'Email không đúng định dạng.',
        code: 'invalid-email',
      );
    }
    if (password.length < 6) {
      throw TcpStoreException(
        message: 'Mật khẩu cần có ít nhất 6 ký tự.',
        code: 'weak-password',
      );
    }

    final existing = await conn.execute(
      Sql.named('SELECT uid FROM accounts WHERE LOWER(email) = @email LIMIT 1'),
      parameters: {'email': email},
    );
    if (existing.isNotEmpty) {
      throw TcpStoreException(
        message: 'Email này đã được đăng ký.',
        code: 'email-already-in-use',
      );
    }

    final uid = _generateUuid();
    final name = displayName.isEmpty ? email.split('@').first : displayName;

    await conn.runTx((session) async {
      await session.execute(
        Sql.named(
          'INSERT INTO accounts (uid, email, password, display_name, email_verified) '
          'VALUES (@uid, @email, @password, @name, TRUE)',
        ),
        parameters: {
          'uid': uid,
          'email': email,
          'password': password,
          'name': name,
        },
      );
      await session.execute(
        Sql.named(
          "INSERT INTO user_profiles (id, email, display_name, email_verified, role) "
          "VALUES (@uid, @email, @name, TRUE, 'USER') "
          'ON CONFLICT (id) DO UPDATE SET display_name = EXCLUDED.display_name, updated_at = NOW()',
        ),
        parameters: {'uid': uid, 'email': email, 'name': name},
      );
    });

    return {
      'uid': uid,
      'email': email,
      'displayName': name,
      'photoURL': null,
      'phoneNumber': null,
      'emailVerified': true,
    };
  }

  Future<Map<String, dynamic>> _authUpdateUser(
    Connection conn,
    Map<String, dynamic> payload,
  ) async {
    final uid = (payload['uid'] ?? '').toString();
    final sets = <String>['updated_at = NOW()'];
    final params = <String, Object?>{'uid': uid};

    if (payload.containsKey('displayName')) {
      sets.add('display_name = @dn');
      params['dn'] = payload['displayName']?.toString();
    }
    if (payload.containsKey('photoURL')) {
      sets.add('avatar_url = @av');
      params['av'] = payload['photoURL']?.toString();
    }
    if (payload.containsKey('emailVerified')) {
      sets.add('email_verified = @ev::boolean');
      params['ev'] = (payload['emailVerified'] == true).toString();
    }

    final res = await conn.execute(
      Sql.named(
        'UPDATE accounts SET ${sets.join(', ')} WHERE uid = @uid '
        'RETURNING uid, email, display_name, avatar_url, phone_number, email_verified',
      ),
      parameters: params,
    );
    if (res.isEmpty) {
      throw TcpStoreException(
        message: 'Không tìm thấy tài khoản.',
        code: 'user-not-found',
      );
    }
    return _toPublicAccount(res.first.toColumnMap());
  }

  Future<Map<String, dynamic>> _authChangePassword(
    Connection conn,
    Map<String, dynamic> payload,
  ) async {
    final uid = (payload['uid'] ?? '').toString();
    final cur = (payload['currentPassword'] ?? '').toString();
    final next = (payload['newPassword'] ?? '').toString();
    if (next.length < 6) {
      throw TcpStoreException(
        message: 'Mật khẩu mới cần có ít nhất 6 ký tự.',
        code: 'weak-password',
      );
    }

    final res = await conn.execute(
      Sql.named('SELECT password FROM accounts WHERE uid = @uid LIMIT 1'),
      parameters: {'uid': uid},
    );
    if (res.isEmpty) {
      throw TcpStoreException(
        message: 'Không tìm thấy tài khoản.',
        code: 'user-not-found',
      );
    }
    if ((res.first[0] ?? '').toString() != cur) {
      throw TcpStoreException(
        message: 'Mật khẩu hiện tại không đúng.',
        code: 'wrong-password',
      );
    }
    await conn.execute(
      Sql.named(
        'UPDATE accounts SET password = @next, updated_at = NOW() WHERE uid = @uid',
      ),
      parameters: {'uid': uid, 'next': next},
    );
    return {'status': 'PASSWORD_UPDATED'};
  }

  Future<Map<String, dynamic>> _authResetPassword(
    Connection conn,
    Map<String, dynamic> payload,
  ) async {
    final email = (payload['email'] ?? '').toString().trim().toLowerCase();
    final res = await conn.execute(
      Sql.named('SELECT uid FROM accounts WHERE LOWER(email) = @email LIMIT 1'),
      parameters: {'email': email},
    );
    if (res.isEmpty) {
      throw TcpStoreException(
        message: 'Không tìm thấy tài khoản với email này.',
        code: 'user-not-found',
      );
    }
    return {'status': 'RESET_ACKNOWLEDGED', 'email': email};
  }

  // ---------------------------------------------------------------------------
  // DYNAMIC SQL CRUD & FILTER BUILDER
  // ---------------------------------------------------------------------------
  String _buildSelectClause(Map<String, dynamic> payload) {
    final raw = payload['select']?.toString().trim();
    if (raw == null || raw.isEmpty || raw == '*') return '*';
    final cols = raw
        .split(',')
        .map((c) => _assertIdent(c, kind: 'column'))
        .toList();
    return cols.isEmpty ? '*' : cols.join(', ');
  }

  String _buildWhereClause(
    String table,
    Map<String, dynamic> payload,
    Map<String, Object?> params,
  ) {
    final filters = payload['filters'];
    if (filters is! List || filters.isEmpty) return '';
    final clauses = <String>[];
    var pIdx = params.length;

    String bindSingle(String col, dynamic val) {
      final key = 'w${pIdx++}';
      params[key] = _coerceParamValue(table, col, val);
      return _castPlaceholder(table, col, key);
    }

    String buildSingleOp(String op, String col, dynamic val) {
      final safeCol = _assertIdent(col, kind: 'column');
      switch (op) {
        case 'eq':
          if (val == null) return '$safeCol IS NULL';
          return '$safeCol = ${bindSingle(safeCol, val)}';
        case 'neq':
          if (val == null) return '$safeCol IS NOT NULL';
          return '$safeCol <> ${bindSingle(safeCol, val)}';
        case 'gt':
          return '$safeCol > ${bindSingle(safeCol, val)}';
        case 'gte':
          return '$safeCol >= ${bindSingle(safeCol, val)}';
        case 'lt':
          return '$safeCol < ${bindSingle(safeCol, val)}';
        case 'lte':
          return '$safeCol <= ${bindSingle(safeCol, val)}';
        case 'ilike':
          final key = 'w${pIdx++}';
          params[key] = val?.toString() ?? '';
          return '$safeCol::text ILIKE @$key';
        case 'in':
          final items = val is List ? val : [val];
          if (items.isEmpty) return 'FALSE';
          final placeholders = items.map((v) => bindSingle(safeCol, v)).join(', ');
          return '$safeCol IN ($placeholders)';
        default:
          return 'TRUE';
      }
    }

    for (final item in filters) {
      if (item is! Map) continue;
      final op = (item['op'] ?? 'eq').toString();
      final col = (item['col'] ?? '').toString();
      final val = item['val'];

      if (op == 'or') {
        final expr = (val ?? '').toString().trim();
        if (expr.isEmpty) continue;
        final orParts = <String>[];
        for (final rawClause in expr.split(',')) {
          final clause = rawClause.trim();
          final d1 = clause.indexOf('.');
          if (d1 <= 0) continue;
          final c = clause.substring(0, d1);
          final rest = clause.substring(d1 + 1);
          final d2 = rest.indexOf('.');
          if (d2 <= 0) continue;
          final subOp = rest.substring(0, d2);
          final subVal = rest.substring(d2 + 1);
          orParts.add(buildSingleOp(subOp, c, subVal));
        }
        if (orParts.isNotEmpty) {
          clauses.add('(${orParts.join(' OR ')})');
        }
      } else if (col.isNotEmpty) {
        clauses.add(buildSingleOp(op, col, val));
      }
    }

    return clauses.isEmpty ? '' : ' WHERE ${clauses.join(' AND ')}';
  }

  Future<List<Map<String, dynamic>>> _select(
    Connection conn,
    String table,
    Map<String, dynamic> payload,
  ) async {
    final params = <String, Object?>{};
    final selectCols = _buildSelectClause(payload);
    final whereSql = _buildWhereClause(table, payload, params);

    final orderParts = <String>[];
    final orders = payload['orders'];
    if (orders is List) {
      for (final o in orders) {
        if (o is! Map) continue;
        final col = o['col']?.toString() ?? '';
        if (col.isEmpty) continue;
        final safeCol = _assertIdent(col, kind: 'column');
        final asc = o['asc'] != false ? 'ASC' : 'DESC';
        orderParts.add('$safeCol $asc');
      }
    }
    final orderSql =
        orderParts.isEmpty ? '' : ' ORDER BY ${orderParts.join(', ')}';

    final limit = payload['limit'];
    final limitSql = (limit is int && limit > 0) ? ' LIMIT $limit' : '';

    final sql = 'SELECT $selectCols FROM $table$whereSql$orderSql$limitSql';
    final res = await conn.execute(Sql.named(sql), parameters: params);
    return res.map((r) => _normalizePgRow(table, r.toColumnMap())).toList();
  }

  Future<List<Map<String, dynamic>>> _insert(
    Connection conn,
    String table,
    Map<String, dynamic> payload,
  ) async {
    final items = _normalizeRowList(payload['data']);
    if (items.isEmpty) return const [];
    final retCols = _buildSelectClause(payload);

    final out = <Map<String, dynamic>>[];
    for (final row in items) {
      final cols = <String>[];
      final valExprs = <String>[];
      final params = <String, Object?>{};
      var i = 0;

      for (final entry in row.entries) {
        final col = _assertIdent(entry.key, kind: 'column');
        if (entry.value == null && col == 'id') continue;
        final k = 'p${i++}';
        cols.add(col);
        if (entry.value == null) {
          valExprs.add('NULL');
        } else {
          params[k] = _coerceParamValue(table, col, entry.value);
          valExprs.add(_castPlaceholder(table, col, k));
        }
      }

      final sql =
          'INSERT INTO $table (${cols.join(', ')}) VALUES (${valExprs.join(', ')}) RETURNING $retCols';
      final res = await conn.execute(Sql.named(sql), parameters: params);
      out.addAll(res.map((r) => _normalizePgRow(table, r.toColumnMap())));
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> _upsert(
    Connection conn,
    String table,
    Map<String, dynamic> payload,
  ) async {
    final items = _normalizeRowList(payload['data']);
    if (items.isEmpty) return const [];
    final retCols = _buildSelectClause(payload);
    final onConflictRaw = payload['onConflict']?.toString() ?? 'id';
    final conflictCols = onConflictRaw
        .split(',')
        .map((c) => _assertIdent(c, kind: 'column'))
        .toList();
    final ignoreDuplicates = payload['ignoreDuplicates'] == true;

    final out = <Map<String, dynamic>>[];
    for (final row in items) {
      final cols = <String>[];
      final valExprs = <String>[];
      final updateExprs = <String>[];
      final params = <String, Object?>{};
      var i = 0;

      for (final entry in row.entries) {
        final col = _assertIdent(entry.key, kind: 'column');
        final k = 'p${i++}';
        cols.add(col);
        if (entry.value == null) {
          valExprs.add('NULL');
        } else {
          params[k] = _coerceParamValue(table, col, entry.value);
          valExprs.add(_castPlaceholder(table, col, k));
        }
        if (!conflictCols.contains(col)) {
          updateExprs.add('$col = EXCLUDED.$col');
        }
      }

      final conflictAction = (ignoreDuplicates || updateExprs.isEmpty)
          ? 'DO NOTHING'
          : 'DO UPDATE SET ${updateExprs.join(', ')}';

      final sql =
          'INSERT INTO $table (${cols.join(', ')}) VALUES (${valExprs.join(', ')}) '
          'ON CONFLICT (${conflictCols.join(', ')}) $conflictAction '
          'RETURNING $retCols';
      final res = await conn.execute(Sql.named(sql), parameters: params);
      out.addAll(res.map((r) => _normalizePgRow(table, r.toColumnMap())));
    }
    return out;
  }

  Future<List<Map<String, dynamic>>> _update(
    Connection conn,
    String table,
    Map<String, dynamic> payload,
  ) async {
    final patch = payload['data'] is Map
        ? Map<String, dynamic>.from(payload['data'] as Map)
        : <String, dynamic>{};
    if (patch.isEmpty) return const [];

    final params = <String, Object?>{};
    final setExprs = <String>[];
    var i = 0;

    for (final entry in patch.entries) {
      final col = _assertIdent(entry.key, kind: 'column');
      if (entry.value == null) {
        setExprs.add('$col = NULL');
      } else {
        final k = 'u${i++}';
        params[k] = _coerceParamValue(table, col, entry.value);
        setExprs.add('$col = ${_castPlaceholder(table, col, k)}');
      }
    }

    final whereSql = _buildWhereClause(table, payload, params);
    final retCols = _buildSelectClause(payload);
    final sql =
        'UPDATE $table SET ${setExprs.join(', ')}$whereSql RETURNING $retCols';
    final res = await conn.execute(Sql.named(sql), parameters: params);
    return res.map((r) => _normalizePgRow(table, r.toColumnMap())).toList();
  }

  Future<List<Map<String, dynamic>>> _delete(
    Connection conn,
    String table,
    Map<String, dynamic> payload,
  ) async {
    final params = <String, Object?>{};
    final whereSql = _buildWhereClause(table, payload, params);
    final retCols = _buildSelectClause(payload);
    final sql = 'DELETE FROM $table$whereSql RETURNING $retCols';
    final res = await conn.execute(Sql.named(sql), parameters: params);
    return res.map((r) => _normalizePgRow(table, r.toColumnMap())).toList();
  }

  Future<dynamic> _executeRpc(
    Connection conn,
    String rpcName,
    Map<String, dynamic> params,
  ) async {
    switch (rpcName) {
      case 'admin_list_users':
        await _assertAdmin(conn, params);
        final rows = await conn.execute(Sql.named(
          'SELECT a.uid, a.email, a.display_name, a.phone_number, '
          'a.email_verified, a.created_at, p.role, p.last_ip, p.last_ip_location, '
          'p.last_seen_at, p.is_online, CASE WHEN COALESCE(p.is_online,FALSE)=FALSE THEN \'offline\' '
          'WHEN p.last_seen_at >= NOW() - INTERVAL \'5 minutes\' THEN \'online\' ELSE \'idle\' END AS presence_status '
          'FROM accounts a LEFT JOIN user_profiles p ON p.id = a.uid '
          'ORDER BY a.created_at DESC',
        ));
        return rows.map((r) => _normalizePgRow('user_profiles', r.toColumnMap())).toList();
      case 'admin_create_user':
        await _assertAdmin(conn, params);
        return await _adminCreateUser(conn, params);
      case 'admin_update_user':
        await _assertAdmin(conn, params);
        return await _adminUpdateUser(conn, params);
      case 'admin_delete_user':
        await _assertAdmin(conn, params);
        return await _adminDeleteUser(conn, params);
      case 'presence_heartbeat':
        return await _presenceUpdate(conn, params, online: true);
      case 'presence_offline':
        return await _presenceUpdate(conn, params, online: false);
      case 'complete_meal_fefo':
        final res = await conn.execute(
          Sql.named(
            'SELECT complete_meal_fefo(@p_user_id, @p_meal_id, @p_items::jsonb, @p_today::date)',
          ),
          parameters: {
            'p_user_id': params['p_user_id']?.toString(),
            'p_meal_id': params['p_meal_id']?.toString(),
            'p_items': jsonEncode(params['p_items'] ?? const []),
            'p_today': params['p_today']?.toString(),
          },
        );
        return _normalizePgCell('rpc', 'res', res.first[0]);
      case 'reschedule_meal_atomic':
        final res = await conn.execute(
          Sql.named(
            'SELECT reschedule_meal_atomic(@p_user_id, @p_old_meal_id, @p_new_meal_id, @p_new_date::date, @p_new_slot)',
          ),
          parameters: {
            'p_user_id': params['p_user_id']?.toString(),
            'p_old_meal_id': params['p_old_meal_id']?.toString(),
            'p_new_meal_id': params['p_new_meal_id']?.toString(),
            'p_new_date': params['p_new_date']?.toString(),
            'p_new_slot': params['p_new_slot']?.toString(),
          },
        );
        return _normalizePgCell('rpc', 'res', res.first[0]);
      case 'sync_shopping_to_pantry':
        final res = await conn.execute(
          Sql.named(
            'SELECT sync_shopping_to_pantry(@p_user_id, @p_list_id::uuid, @p_complete_if_unbought::boolean)',
          ),
          parameters: {
            'p_user_id': params['p_user_id']?.toString(),
            'p_list_id': params['p_list_id']?.toString(),
            'p_complete_if_unbought':
                (params['p_complete_if_unbought'] == true).toString(),
          },
        );
        return _normalizePgCell('rpc', 'res', res.first[0]);
      default:
        throw TcpStoreException(
          message: 'RPC khong ton tai: $rpcName',
          code: 'PGRST202',
        );
    }
  }

  Future<void> _assertAdmin(Connection conn, Map<String, dynamic> params) async {
    final uid = params['_authUid']?.toString() ?? '';
    final requestedUid = params['callerUid']?.toString() ?? '';
    if (uid.isEmpty || (requestedUid.isNotEmpty && requestedUid != uid)) {
      throw TcpStoreException(message: 'Phiên đăng nhập không hợp lệ.', code: 'UNAUTHENTICATED');
    }
    final rows = await conn.execute(Sql.named(
      "SELECT role FROM user_profiles WHERE id = @uid LIMIT 1",
    ), parameters: {'uid': uid});
    final role = rows.isEmpty ? '' : rows.first[0]?.toString().toUpperCase();
    if (role != 'ADMIN' && role != 'SYSTEM_ADMIN') {
      throw TcpStoreException(message: 'Bạn không có quyền quản trị tài khoản.', code: 'FORBIDDEN');
    }
  }

  Future<Map<String, dynamic>> _presenceUpdate(Connection conn, Map<String, dynamic> p, {required bool online}) async {
    final uid = p['_authUid']?.toString() ?? '';
    if (uid.isEmpty || (p['uid']?.toString().isNotEmpty == true && p['uid']?.toString() != uid)) {
      throw TcpStoreException(message: 'Phiên đăng nhập không hợp lệ.', code: 'UNAUTHENTICATED');
    }
    await conn.execute(Sql.named(
      'UPDATE user_profiles SET is_online=@online::boolean, last_seen_at=NOW(), updated_at=NOW() WHERE id=@uid',
    ), parameters: {'uid': uid, 'online': online.toString()});
    return {'status': online ? 'ONLINE' : 'OFFLINE', 'uid': uid};
  }

  Future<Map<String, dynamic>> _adminCreateUser(Connection conn, Map<String, dynamic> p) async {
    final email = (p['email'] ?? '').toString().trim().toLowerCase();
    final password = (p['password'] ?? '').toString();
    final name = (p['displayName'] ?? '').toString().trim();
    final role = (p['role'] ?? 'USER').toString().toUpperCase();
    if (email.isEmpty || !email.contains('@') || password.length < 6) {
      throw TcpStoreException(message: 'Email hoặc mật khẩu không hợp lệ.', code: 'BAD_REQUEST');
    }
    final uid = _generateUuid();
    await conn.runTx((session) async {
      await session.execute(Sql.named(
        'INSERT INTO accounts (uid,email,password,display_name,email_verified) VALUES (@uid,@email,@password,@name,TRUE)',
      ), parameters: {'uid': uid, 'email': email, 'password': password, 'name': name.isEmpty ? email.split('@').first : name});
      await session.execute(Sql.named(
        "INSERT INTO user_profiles (id,email,display_name,email_verified,role) VALUES (@uid,@email,@name,TRUE,@role)",
      ), parameters: {'uid': uid, 'email': email, 'name': name.isEmpty ? email.split('@').first : name, 'role': role == 'ADMIN' ? 'ADMIN' : 'USER'});
    });
    return {'uid': uid, 'email': email, 'displayName': name.isEmpty ? email.split('@').first : name, 'role': role == 'ADMIN' ? 'ADMIN' : 'USER'};
  }

  Future<Map<String, dynamic>> _adminUpdateUser(Connection conn, Map<String, dynamic> p) async {
    final uid = p['uid']?.toString() ?? '';
    final name = p['displayName']?.toString();
    final phone = p['phoneNumber']?.toString();
    final role = p['role']?.toString().toUpperCase();
    final password = p['password']?.toString();
    if (role == 'USER') {
      final target = await conn.execute(Sql.named(
        "SELECT role FROM user_profiles WHERE id=@uid LIMIT 1",
      ), parameters: {'uid': uid});
      final adminCount = await conn.execute(Sql.named(
        "SELECT COUNT(*) FROM user_profiles WHERE role IN ('ADMIN','SYSTEM_ADMIN')",
      ));
      if (target.isNotEmpty &&
          (target.first[0]?.toString().toUpperCase() == 'ADMIN' ||
              target.first[0]?.toString().toUpperCase() == 'SYSTEM_ADMIN') &&
          int.tryParse(adminCount.first[0].toString()) == 1) {
        throw TcpStoreException(message: 'Không thể hạ ADMIN cuối cùng xuống USER.', code: 'BAD_REQUEST');
      }
    }
    await conn.runTx((session) async {
      if (name != null || phone != null || password != null) {
        final sets = <String>[];
        final values = <String, Object?>{'uid': uid};
        if (name != null) { sets.add('display_name=@name'); values['name'] = name; }
        if (phone != null) { sets.add('phone_number=@phone'); values['phone'] = phone.isEmpty ? null : phone; }
        if (password != null && password.isNotEmpty) { sets.add('password=@password'); values['password'] = password; }
        await session.execute(Sql.named('UPDATE accounts SET ${sets.join(', ')}, updated_at=NOW() WHERE uid=@uid'), parameters: values);
      }
      if (role != null && (role == 'USER' || role == 'ADMIN')) {
        await session.execute(Sql.named('UPDATE user_profiles SET role=@role, display_name=COALESCE(@name, display_name), phone_number=COALESCE(@phone, phone_number), updated_at=NOW() WHERE id=@uid'), parameters: {'uid': uid, 'role': role, 'name': name, 'phone': phone});
      } else if (name != null || phone != null) {
        await session.execute(Sql.named('UPDATE user_profiles SET display_name=COALESCE(@name, display_name), phone_number=COALESCE(@phone, phone_number), updated_at=NOW() WHERE id=@uid'), parameters: {'uid': uid, 'name': name, 'phone': phone});
      }
    });
    return {'status': 'UPDATED', 'uid': uid};
  }

  Future<Map<String, dynamic>> _adminDeleteUser(Connection conn, Map<String, dynamic> p) async {
    final uid = p['uid']?.toString() ?? '';
    if (uid == p['callerUid']?.toString()) {
      throw TcpStoreException(message: 'Không thể tự xóa tài khoản ADMIN đang đăng nhập.', code: 'BAD_REQUEST');
    }
    final target = await conn.execute(Sql.named(
      "SELECT role FROM user_profiles WHERE id=@uid LIMIT 1",
    ), parameters: {'uid': uid});
    final adminCount = await conn.execute(Sql.named(
      "SELECT COUNT(*) FROM user_profiles WHERE role IN ('ADMIN','SYSTEM_ADMIN')",
    ));
    if (target.isNotEmpty &&
        (target.first[0]?.toString().toUpperCase() == 'ADMIN' ||
            target.first[0]?.toString().toUpperCase() == 'SYSTEM_ADMIN') &&
        int.tryParse(adminCount.first[0].toString()) == 1) {
      throw TcpStoreException(message: 'Không thể xóa ADMIN cuối cùng.', code: 'BAD_REQUEST');
    }
    await conn.runTx((session) async {
      await session.execute(Sql.named('DELETE FROM user_profiles WHERE id=@uid'), parameters: {'uid': uid});
      await session.execute(Sql.named('DELETE FROM accounts WHERE uid=@uid'), parameters: {'uid': uid});
    });
    return {'status': 'DELETED', 'uid': uid};
  }

  List<Map<String, dynamic>> _normalizeRowList(dynamic data) {
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (data is Map) {
      return <Map<String, dynamic>>[Map<String, dynamic>.from(data)];
    }
    return const <Map<String, dynamic>>[];
  }

  Map<String, dynamic> _normalizePgRow(
    String table,
    Map<String, dynamic> raw,
  ) {
    final out = <String, dynamic>{};
    for (final entry in raw.entries) {
      out[entry.key] = _normalizePgCell(table, entry.key, entry.value);
    }
    return out;
  }

  dynamic _normalizePgCell(String table, String col, dynamic val) {
    if (val == null) return null;
    if (val is DateTime) {
      final dtType = _colTypes[table]?[col];
      if (dtType == 'date') {
        final y = val.year.toString().padLeft(4, '0');
        final m = val.month.toString().padLeft(2, '0');
        final d = val.day.toString().padLeft(2, '0');
        return '$y-$m-$d';
      }
      return val.toUtc().toIso8601String();
    }
    if (val is UndecodedBytes) {
      return val.asString;
    }
    final dtType = _colTypes[table]?[col];
    if (dtType == 'numeric' || dtType == 'double precision') {
      if (val is num) return val.toDouble();
      final parsed = double.tryParse(val.toString());
      if (parsed != null) return parsed;
    }
    if (val is Map || val is List || val is num || val is bool || val is String) {
      return val;
    }
    return val.toString();
  }

  dynamic _applyCardinality(
    List<Map<String, dynamic>> raw, {
    required bool single,
    required bool maybeSingle,
  }) {
    if (!single && !maybeSingle) return raw;
    if (raw.isEmpty) {
      if (maybeSingle) return null;
      throw TcpStoreException(
        message: 'JSON object requested, multiple (or no) rows returned',
        code: 'PGRST116',
        details: 'The result contains 0 rows',
      );
    }
    if (raw.length > 1) {
      throw TcpStoreException(
        message: 'JSON object requested, multiple (or no) rows returned',
        code: 'PGRST116',
        details: 'The result contains ${raw.length} rows',
      );
    }
    return raw.first;
  }

  @override
  Future<void> close() async {
    await _conn?.close();
    _conn = null;
  }
}
