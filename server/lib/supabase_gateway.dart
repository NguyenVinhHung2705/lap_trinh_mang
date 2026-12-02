import 'dart:convert';
import 'dart:io';

/// Lỗi trả về từ Supabase PostgreSQL / PostgREST khi thực thi command.
class DatabaseGatewayException implements Exception {
  final String message;
  final String? code;
  final dynamic details;
  final String? hint;
  final int? statusCode;

  DatabaseGatewayException({
    required this.message,
    this.code,
    this.details,
    this.hint,
    this.statusCode,
  });

  Map<String, dynamic> toJson() => {
        'message': message,
        if (code != null) 'code': code,
        if (details != null) 'details': details,
        if (hint != null) 'hint': hint,
        if (statusCode != null) 'statusCode': statusCode,
      };

  @override
  String toString() =>
      'DatabaseGatewayException(code: $code, status: $statusCode, message: $message)';
}

/// Cổng giao tiếp giữa Dart Command Server và Supabase PostgreSQL REST/RPC API.
/// Dùng thuần `dart:io` HttpClient, không cần package ngoài.
class SupabaseGateway {
  final String supabaseUrl;
  final String supabaseKey;
  final HttpClient _httpClient;

  SupabaseGateway({
    required String supabaseUrl,
    required this.supabaseKey,
  })  : supabaseUrl = supabaseUrl.endsWith('/')
            ? supabaseUrl.substring(0, supabaseUrl.length - 1)
            : supabaseUrl,
        _httpClient = HttpClient()
          ..connectionTimeout = const Duration(seconds: 15);

  bool get _isJwtKey => supabaseKey.split('.').length == 3;

  Future<dynamic> execute(Map<String, dynamic> payload) async {
    final op = (payload['op'] ?? 'SELECT').toString().toUpperCase();
    final table = payload['table']?.toString();
    final rpc = payload['rpc']?.toString();

    if (op == 'RPC' || (rpc != null && rpc.isNotEmpty)) {
      if (rpc == null || rpc.isEmpty) {
        throw DatabaseGatewayException(
          message: 'Thieu ten RPC function.',
          code: 'BAD_REQUEST',
          statusCode: 400,
        );
      }
      final params = payload['params'] is Map
          ? Map<String, dynamic>.from(payload['params'] as Map)
          : <String, dynamic>{};
      return _executeRpc(
        rpcName: rpc,
        params: params,
        single: payload['single'] == true,
        maybeSingle: payload['maybeSingle'] == true,
      );
    }

    if (table == null || table.isEmpty) {
      throw DatabaseGatewayException(
        message: 'Thieu ten bang (table) cho lenh $op.',
        code: 'BAD_REQUEST',
        statusCode: 400,
      );
    }

    final queryEntries = _buildQueryEntries(payload);
    final queryString = queryEntries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');

    final uri = Uri.parse(
      '$supabaseUrl/rest/v1/$table${queryString.isEmpty ? '' : '?$queryString'}',
    );

    final preferParts = <String>[];
    String method;
    dynamic bodyData;

    switch (op) {
      case 'SELECT':
        method = 'GET';
        break;
      case 'INSERT':
        method = 'POST';
        bodyData = payload['data'];
        preferParts.add('return=representation');
        break;
      case 'UPSERT':
        method = 'POST';
        bodyData = payload['data'];
        final ignoreDuplicates = payload['ignoreDuplicates'] == true;
        preferParts.add(
          ignoreDuplicates
              ? 'resolution=ignore-duplicates'
              : 'resolution=merge-duplicates',
        );
        preferParts.add('return=representation');
        break;
      case 'UPDATE':
        method = 'PATCH';
        bodyData = payload['data'];
        preferParts.add('return=representation');
        break;
      case 'DELETE':
        method = 'DELETE';
        preferParts.add('return=representation');
        break;
      default:
        throw DatabaseGatewayException(
          message: 'Operation khong hop le: $op',
          code: 'UNSUPPORTED_OP',
          statusCode: 400,
        );
    }

    final raw = await _sendHttp(
      method: method,
      uri: uri,
      body: bodyData,
      prefer: preferParts.isEmpty ? null : preferParts.join(','),
    );

    return _applyCardinality(
      raw,
      single: payload['single'] == true,
      maybeSingle: payload['maybeSingle'] == true,
    );
  }

  Future<dynamic> _executeRpc({
    required String rpcName,
    required Map<String, dynamic> params,
    required bool single,
    required bool maybeSingle,
  }) async {
    final uri = Uri.parse('$supabaseUrl/rest/v1/rpc/$rpcName');
    final raw = await _sendHttp(
      method: 'POST',
      uri: uri,
      body: params,
    );
    if (!single && !maybeSingle) {
      return raw;
    }
    if (raw is List) {
      return _applyCardinality(
        raw,
        single: single,
        maybeSingle: maybeSingle,
      );
    }
    return raw;
  }

  List<MapEntry<String, String>> _buildQueryEntries(
    Map<String, dynamic> payload,
  ) {
    final entries = <MapEntry<String, String>>[];

    final selectCols = payload['select']?.toString();
    if (selectCols != null && selectCols.trim().isNotEmpty) {
      entries.add(MapEntry('select', selectCols.trim()));
    } else if ((payload['op'] ?? 'SELECT').toString().toUpperCase() ==
        'SELECT') {
      entries.add(const MapEntry('select', '*'));
    }

    final onConflict = payload['onConflict']?.toString();
    if (onConflict != null && onConflict.trim().isNotEmpty) {
      entries.add(MapEntry('on_conflict', onConflict.trim()));
    }

    final rawFilters = payload['filters'];
    if (rawFilters is List) {
      for (final item in rawFilters) {
        if (item is! Map) continue;
        final op = item['op']?.toString() ?? 'eq';
        final col = item['col']?.toString() ?? '';
        final val = item['val'];

        if (op == 'or') {
          final expr = val?.toString() ?? '';
          if (expr.isNotEmpty) {
            entries.add(MapEntry('or', '($expr)'));
          }
          continue;
        }

        if (col.isEmpty) continue;

        if (op == 'in') {
          final values = val is List ? val : [val];
          final formatted = values.map(_formatInItem).join(',');
          entries.add(MapEntry(col, 'in.($formatted)'));
        } else {
          entries.add(MapEntry(col, '$op.$val'));
        }
      }
    }

    final rawOrders = payload['orders'];
    if (rawOrders is List && rawOrders.isNotEmpty) {
      final orderParts = <String>[];
      for (final item in rawOrders) {
        if (item is! Map) continue;
        final col = item['col']?.toString();
        if (col == null || col.isEmpty) continue;
        final asc = item['asc'] != false;
        orderParts.add('$col.${asc ? 'asc' : 'desc'}');
      }
      if (orderParts.isNotEmpty) {
        entries.add(MapEntry('order', orderParts.join(',')));
      }
    }

    final limit = payload['limit'];
    if (limit is int && limit > 0) {
      entries.add(MapEntry('limit', limit.toString()));
    }

    return entries;
  }

  String _formatInItem(dynamic v) {
    final s = v.toString();
    if (s.contains(',') || s.contains(' ') || s.contains('(') || s.contains(')')) {
      final escaped = s.replaceAll('"', '\\"');
      return '"$escaped"';
    }
    return s;
  }

  dynamic _applyCardinality(
    dynamic raw, {
    required bool single,
    required bool maybeSingle,
  }) {
    if (!single && !maybeSingle) {
      return raw ?? const [];
    }

    if (raw is List) {
      if (raw.isEmpty) {
        if (maybeSingle) return null;
        throw DatabaseGatewayException(
          message: 'JSON object requested, multiple (or no) rows returned',
          code: 'PGRST116',
          details: 'The result contains 0 rows',
          statusCode: 406,
        );
      }
      if (raw.length > 1) {
        throw DatabaseGatewayException(
          message: 'JSON object requested, multiple (or no) rows returned',
          code: 'PGRST116',
          details: 'The result contains ${raw.length} rows',
          statusCode: 406,
        );
      }
      return raw.first;
    }

    return raw;
  }

  Future<dynamic> _sendHttp({
    required String method,
    required Uri uri,
    dynamic body,
    String? prefer,
  }) async {
    final req = await _httpClient.openUrl(method, uri);
    req.headers.set('apikey', supabaseKey);
    if (_isJwtKey) {
      req.headers.set('Authorization', 'Bearer $supabaseKey');
    }
    req.headers.set('Accept', 'application/json');
    if (prefer != null && prefer.isNotEmpty) {
      req.headers.set('Prefer', prefer);
    }

    if (body != null) {
      req.headers.set('Content-Type', 'application/json; charset=utf-8');
      req.add(utf8.encode(jsonEncode(body)));
    }

    final res = await req.close();
    final responseText = await res.transform(utf8.decoder).join();

    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (responseText.trim().isEmpty) {
        return const [];
      }
      return jsonDecode(responseText);
    }

    Map<String, dynamic>? errorJson;
    try {
      final parsed = jsonDecode(responseText);
      if (parsed is Map) {
        errorJson = Map<String, dynamic>.from(parsed);
      }
    } catch (_) {}

    throw DatabaseGatewayException(
      message: errorJson?['message']?.toString() ??
          (responseText.isEmpty ? 'HTTP ${res.statusCode}' : responseText),
      code: errorJson?['code']?.toString() ?? res.statusCode.toString(),
      details: errorJson?['details'],
      hint: errorJson?['hint']?.toString(),
      statusCode: res.statusCode,
    );
  }

  void close() {
    _httpClient.close(force: true);
  }
}
