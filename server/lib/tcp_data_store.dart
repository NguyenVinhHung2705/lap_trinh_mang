import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// Ngoại lệ phát sinh khi Server xử lý truy vấn dữ liệu hoặc RPC.
class TcpStoreException implements Exception {
  final String message;
  final String? code;
  final dynamic details;
  final String? hint;

  TcpStoreException({
    required this.message,
    this.code,
    this.details,
    this.hint,
  });

  Map<String, dynamic> toJson() => {
        'message': message,
        if (code != null) 'code': code,
        if (details != null) 'details': details,
        if (hint != null) 'hint': hint,
      };

  @override
  String toString() => 'TcpStoreException(code: $code, message: $message)';
}

/// Giao diện chung cho tầng lưu trữ phía Dart TCP Server (PostgreSQL TCP hoặc JSON Offline).
abstract class ServerDataStore {
  String get description;
  Future<dynamic> execute(Map<String, dynamic> payload);
  Future<void> close();
}

/// Kho dữ liệu Standalone lưu trực tiếp trên máy Server (`server/data/database.json`).
/// Không gọi HTTP, HTTPS, WebSocket hay bất kỳ REST API bên ngoài nào.
class TcpDataStore implements ServerDataStore {
  final String storagePath;
  final Random _rng = Random();
  final Map<String, List<Map<String, dynamic>>> _tables =
      <String, List<Map<String, dynamic>>>{};

  TcpDataStore({this.storagePath = 'server/data/database.json'}) {
    _loadOrSeed();
  }

  @override
  String get description => 'JSON Standalone ($storagePath)';

  @override
  Future<void> close() async {}

  static const List<String> _knownTables = <String>[
    'accounts',
    'user_profiles',
    'don_vi',
    'thuc_pham_global',
    'vi_tri_luu_tru',
    'lo_thuc_pham',
    'bien_dong_kho',
    'food_minimum_stock',
    'danh_sach_mua',
    'chi_tiet_mua',
    'cong_thuc',
    'nguyen_lieu_cong_thuc',
    'cong_thuc_da_luu',
    'meals',
    'meal_items',
    'thong_bao',
  ];

  void _loadOrSeed() {
    for (final t in _knownTables) {
      _tables[t] = <Map<String, dynamic>>[];
    }
    final file = File(storagePath);
    if (file.existsSync()) {
      try {
        final raw = jsonDecode(file.readAsStringSync());
        if (raw is Map) {
          for (final entry in raw.entries) {
            final name = entry.key.toString();
            final list = entry.value;
            if (list is List) {
              _tables[name] = list
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList();
            }
          }
          if ((_tables['don_vi']?.isNotEmpty ?? false) &&
              (_tables['accounts']?.isNotEmpty ?? false)) {
            return;
          }
        }
      } catch (_) {}
    }
    _seedDefaults();
    _persist();
  }

  void _persist() {
    final file = File(storagePath);
    if (!file.parent.existsSync()) {
      file.parent.createSync(recursive: true);
    }
    const encoder = JsonEncoder.withIndent('  ');
    file.writeAsStringSync(encoder.convert(_tables));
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

  String _datePlusDays(int days) {
    final d = DateTime.now().add(Duration(days: days));
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  void _seedDefaults() {
    final now = DateTime.now().toUtc().toIso8601String();

    _tables['accounts'] = [
      {
        'uid': 'Z156wl6hA7awaE2F2I04uu9n6Hl1',
        'email': 'khoi@gmail.com',
        'password': r'123456',
        'display_name': 'Hồ Nguyên Khởi',
        'avatar_url': null,
        'phone_number': null,
        'email_verified': true,
        'created_at': now,
        'updated_at': now,
      },
      {
        'uid': 'h9Y4TMhG6KN7JqpUqdO6dXVw2Fr1',
        'email': 'honguyenkhoi2710@gmail.com',
        'password': r'toilahnk2710',
        'display_name': 'Hồ Nguyên Khởi 23CT2',
        'avatar_url': null,
        'phone_number': null,
        'email_verified': true,
        'created_at': now,
        'updated_at': now,
      },
      {
        'uid': 'Qc9BCiRH5ib3OrMsfdTNSLy4yEA3',
        'email': 'tester@gmail.com',
        'password': r'123456',
        'display_name': 'Tài khoản Kiểm thử',
        'avatar_url': null,
        'phone_number': null,
        'email_verified': true,
        'created_at': now,
        'updated_at': now,
      },
    ];

    _tables['user_profiles'] = _tables['accounts']!
        .map((a) => {
              'id': a['uid'],
              'email': a['email'],
              'display_name': a['display_name'],
              'avatar_url': a['avatar_url'],
              'phone_number': a['phone_number'],
              'email_verified': a['email_verified'],
              'created_at': a['created_at'],
              'updated_at': a['updated_at'],
            })
        .toList();

    _tables['don_vi'] = [
      {
        'id': 'unit_g',
        'ten': 'Gram',
        'ky_hieu': 'g',
        'nhom_do_luong': 'MASS',
        'he_so_quy_doi': 1.0,
      },
      {
        'id': 'unit_kg',
        'ten': 'Kilogram',
        'ky_hieu': 'kg',
        'nhom_do_luong': 'MASS',
        'he_so_quy_doi': 1000.0,
      },
      {
        'id': 'unit_mg',
        'ten': 'Miligram',
        'ky_hieu': 'mg',
        'nhom_do_luong': 'MASS',
        'he_so_quy_doi': 0.001,
      },
      {
        'id': 'unit_ml',
        'ten': 'Mililit',
        'ky_hieu': 'ml',
        'nhom_do_luong': 'VOLUME',
        'he_so_quy_doi': 1.0,
      },
      {
        'id': 'unit_l',
        'ten': 'Lít',
        'ky_hieu': 'l',
        'nhom_do_luong': 'VOLUME',
        'he_so_quy_doi': 1000.0,
      },
      {
        'id': 'unit_qua',
        'ten': 'Quả',
        'ky_hieu': 'quả',
        'nhom_do_luong': 'COUNT',
        'he_so_quy_doi': 1.0,
      },
      {
        'id': 'unit_goi',
        'ten': 'Gói',
        'ky_hieu': 'gói',
        'nhom_do_luong': 'COUNT',
        'he_so_quy_doi': 1.0,
      },
      {
        'id': 'unit_hop',
        'ten': 'Hộp',
        'ky_hieu': 'hộp',
        'nhom_do_luong': 'COUNT',
        'he_so_quy_doi': 1.0,
      },
      {
        'id': 'unit_chail',
        'ten': 'Chai',
        'ky_hieu': 'chai',
        'nhom_do_luong': 'COUNT',
        'he_so_quy_doi': 1.0,
      },
    ];

    _tables['thuc_pham_global'] = [
      {
        'id': 'food_thit_bo',
        'ten': 'Thịt bò tươi',
        'ten_danh_muc': 'Thịt & Hải sản',
        'don_vi_co_so': 'unit_g',
        'ton_kho_toi_thieu': 500,
      },
      {
        'id': 'food_thit_heo',
        'ten': 'Thịt heo nạc dăm',
        'ten_danh_muc': 'Thịt & Hải sản',
        'don_vi_co_so': 'unit_g',
        'ton_kho_toi_thieu': 300,
      },
      {
        'id': 'food_trung_ga',
        'ten': 'Trứng gà công nghiệp',
        'ten_danh_muc': 'Trứng & Sữa',
        'don_vi_co_so': 'unit_qua',
        'ton_kho_toi_thieu': 6,
      },
      {
        'id': 'food_gao_st25',
        'ten': 'Gạo thơm ST25',
        'ten_danh_muc': 'Lương thực khô',
        'don_vi_co_so': 'unit_kg',
        'ton_kho_toi_thieu': 2,
      },
      {
        'id': 'food_ca_chua',
        'ten': 'Cà chua Đà Lạt',
        'ten_danh_muc': 'Rau củ quả',
        'don_vi_co_so': 'unit_g',
        'ton_kho_toi_thieu': 200,
      },
      {
        'id': 'food_hanh_la',
        'ten': 'Hành lá',
        'ten_danh_muc': 'Gia vị & Rau thơm',
        'don_vi_co_so': 'unit_g',
        'ton_kho_toi_thieu': 50,
      },
      {
        'id': 'food_nuoc_mam',
        'ten': 'Nước mắm cá cơm',
        'ten_danh_muc': 'Gia vị & Rau thơm',
        'don_vi_co_so': 'unit_ml',
        'ton_kho_toi_thieu': 100,
      },
      {
        'id': 'food_dau_an',
        'ten': 'Dầu ăn thực vật',
        'ten_danh_muc': 'Gia vị & Rau thơm',
        'don_vi_co_so': 'unit_ml',
        'ton_kho_toi_thieu': 200,
      },
      {
        'id': 'food_banh_pho',
        'ten': 'Bánh phở tươi',
        'ten_danh_muc': 'Lương thực khô',
        'don_vi_co_so': 'unit_g',
        'ton_kho_toi_thieu': 500,
      },
      {
        'id': 'food_ca_loc',
        'ten': 'Cá lóc đồng',
        'ten_danh_muc': 'Thịt & Hải sản',
        'don_vi_co_so': 'unit_g',
        'ton_kho_toi_thieu': 400,
      },
    ];

    _tables['cong_thuc'] = [
      {
        'id': 'a1b2c3d4-0001-4000-8000-000000000001',
        'ma_tac_gia': 'system',
        'ten': 'Phở bò tái truyền thống',
        'mo_ta': 'Phở bò thơm ngon, đậm đà hương vị gia truyền.',
        'hinh_anh': null,
        'khau_phan': 2,
        'thoi_gian_nau': 45,
        'loai': 'SYSTEM',
        'created_at': now,
      },
      {
        'id': 'a1b2c3d4-0002-4000-8000-000000000002',
        'ma_tac_gia': 'system',
        'ten': 'Trứng chiên thịt bằm',
        'mo_ta': 'Món ăn gia đình nhanh gọn, giàu dinh dưỡng và dễ làm.',
        'hinh_anh': null,
        'khau_phan': 2,
        'thoi_gian_nau': 15,
        'loai': 'SYSTEM',
        'created_at': now,
      },
      {
        'id': 'a1b2c3d4-0003-4000-8000-000000000003',
        'ma_tac_gia': 'system',
        'ten': 'Canh chua cá lóc Nam Bộ',
        'mo_ta': 'Vị chua thanh mát từ cà chua và me, ngọt thịt cá lóc đồng.',
        'hinh_anh': null,
        'khau_phan': 3,
        'thoi_gian_nau': 30,
        'loai': 'SYSTEM',
        'created_at': now,
      },
      {
        'id': 'a1b2c3d4-0004-4000-8000-000000000004',
        'ma_tac_gia': 'system',
        'ten': 'Thịt heo xào hành cà chua',
        'mo_ta': 'Món mặn ăn kèm cơm trắng đậm vị đưa cơm.',
        'hinh_anh': null,
        'khau_phan': 2,
        'thoi_gian_nau': 20,
        'loai': 'SYSTEM',
        'created_at': now,
      },
    ];

    _tables['nguyen_lieu_cong_thuc'] = [
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0001-4000-8000-000000000001',
        'thuc_pham_id': 'food_thit_bo',
        'ten_thuc_pham': 'Thịt bò tươi',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 300,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0001-4000-8000-000000000001',
        'thuc_pham_id': 'food_banh_pho',
        'ten_thuc_pham': 'Bánh phở tươi',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 400,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0001-4000-8000-000000000001',
        'thuc_pham_id': 'food_hanh_la',
        'ten_thuc_pham': 'Hành lá',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 30,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0002-4000-8000-000000000002',
        'thuc_pham_id': 'food_trung_ga',
        'ten_thuc_pham': 'Trứng gà công nghiệp',
        'don_vi_id': 'unit_qua',
        'ky_hieu_don_vi': 'quả',
        'so_luong_co_so': 4,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0002-4000-8000-000000000002',
        'thuc_pham_id': 'food_thit_heo',
        'ten_thuc_pham': 'Thịt heo nạc dăm',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 150,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0002-4000-8000-000000000002',
        'thuc_pham_id': 'food_hanh_la',
        'ten_thuc_pham': 'Hành lá',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 20,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0002-4000-8000-000000000002',
        'thuc_pham_id': 'food_nuoc_mam',
        'ten_thuc_pham': 'Nước mắm cá cơm',
        'don_vi_id': 'unit_ml',
        'ky_hieu_don_vi': 'ml',
        'so_luong_co_so': 15,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0003-4000-8000-000000000003',
        'thuc_pham_id': 'food_ca_loc',
        'ten_thuc_pham': 'Cá lóc đồng',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 400,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0003-4000-8000-000000000003',
        'thuc_pham_id': 'food_ca_chua',
        'ten_thuc_pham': 'Cà chua Đà Lạt',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 150,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0003-4000-8000-000000000003',
        'thuc_pham_id': 'food_nuoc_mam',
        'ten_thuc_pham': 'Nước mắm cá cơm',
        'don_vi_id': 'unit_ml',
        'ky_hieu_don_vi': 'ml',
        'so_luong_co_so': 20,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0004-4000-8000-000000000004',
        'thuc_pham_id': 'food_thit_heo',
        'ten_thuc_pham': 'Thịt heo nạc dăm',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 250,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0004-4000-8000-000000000004',
        'thuc_pham_id': 'food_ca_chua',
        'ten_thuc_pham': 'Cà chua Đà Lạt',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 100,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0004-4000-8000-000000000004',
        'thuc_pham_id': 'food_hanh_la',
        'ten_thuc_pham': 'Hành lá',
        'don_vi_id': 'unit_g',
        'ky_hieu_don_vi': 'g',
        'so_luong_co_so': 20,
      },
      {
        'id': _generateUuid(),
        'cong_thuc_id': 'a1b2c3d4-0004-4000-8000-000000000004',
        'thuc_pham_id': 'food_dau_an',
        'ten_thuc_pham': 'Dầu ăn thực vật',
        'don_vi_id': 'unit_ml',
        'ky_hieu_don_vi': 'ml',
        'so_luong_co_so': 20,
      },
    ];

    for (final uid in <String>[
      'Z156wl6hA7awaE2F2I04uu9n6Hl1',
      'h9Y4TMhG6KN7JqpUqdO6dXVw2Fr1',
      'Qc9BCiRH5ib3OrMsfdTNSLy4yEA3',
    ]) {
      _tables['vi_tri_luu_tru']!.addAll([
        {
          'id': _generateUuid(),
          'user_id': uid,
          'ten': 'Ngăn mát tủ lạnh',
          'mo_ta': 'Bảo quản thực phẩm tươi dùng trong tuần',
          'created_at': now,
        },
        {
          'id': _generateUuid(),
          'user_id': uid,
          'ten': 'Ngăn đông',
          'mo_ta': 'Cấp đông thịt cá dài ngày',
          'created_at': now,
        },
        {
          'id': _generateUuid(),
          'user_id': uid,
          'ten': 'Kệ bếp / Tủ khô',
          'mo_ta': 'Đồ khô, gạo, gia vị',
          'created_at': now,
        },
      ]);

      final sampleBatches = <Map<String, dynamic>>[
        {
          'id': _generateUuid(),
          'user_id': uid,
          'thuc_pham_id': 'food_thit_bo',
          'ten_thuc_pham': 'Thịt bò tươi',
          'so_luong': 200,
          'don_vi': 'g',
          'ngay_het_han': _datePlusDays(2),
          'vi_tri': 'Ngăn mát tủ lạnh',
          'ghi_chu': 'Lô cận hạn (demo FEFO trừ trước)',
          'created_at': now,
        },
        {
          'id': _generateUuid(),
          'user_id': uid,
          'thuc_pham_id': 'food_thit_bo',
          'ten_thuc_pham': 'Thịt bò tươi',
          'so_luong': 500,
          'don_vi': 'g',
          'ngay_het_han': _datePlusDays(20),
          'vi_tri': 'Ngăn đông',
          'ghi_chu': 'Lô hạn xa (demo FEFO trừ sau)',
          'created_at': now,
        },
        {
          'id': _generateUuid(),
          'user_id': uid,
          'thuc_pham_id': 'food_banh_pho',
          'ten_thuc_pham': 'Bánh phở tươi',
          'so_luong': 600,
          'don_vi': 'g',
          'ngay_het_han': _datePlusDays(3),
          'vi_tri': 'Ngăn mát tủ lạnh',
          'ghi_chu': 'Đủ nấu Phở bò',
          'created_at': now,
        },
        {
          'id': _generateUuid(),
          'user_id': uid,
          'thuc_pham_id': 'food_trung_ga',
          'ten_thuc_pham': 'Trứng gà công nghiệp',
          'so_luong': 10,
          'don_vi': 'quả',
          'ngay_het_han': _datePlusDays(12),
          'vi_tri': 'Ngăn mát tủ lạnh',
          'ghi_chu': 'Dữ liệu mẫu',
          'created_at': now,
        },
        {
          'id': _generateUuid(),
          'user_id': uid,
          'thuc_pham_id': 'food_thit_heo',
          'ten_thuc_pham': 'Thịt heo nạc dăm',
          'so_luong': 400,
          'don_vi': 'g',
          'ngay_het_han': _datePlusDays(5),
          'vi_tri': 'Ngăn mát tủ lạnh',
          'ghi_chu': 'Dữ liệu mẫu',
          'created_at': now,
        },
        {
          'id': _generateUuid(),
          'user_id': uid,
          'thuc_pham_id': 'food_hanh_la',
          'ten_thuc_pham': 'Hành lá',
          'so_luong': 100,
          'don_vi': 'g',
          'ngay_het_han': _datePlusDays(4),
          'vi_tri': 'Ngăn mát tủ lạnh',
          'ghi_chu': 'Dữ liệu mẫu',
          'created_at': now,
        },
        {
          'id': _generateUuid(),
          'user_id': uid,
          'thuc_pham_id': 'food_ca_chua',
          'ten_thuc_pham': 'Cà chua Đà Lạt',
          'so_luong': 350,
          'don_vi': 'g',
          'ngay_het_han': _datePlusDays(6),
          'vi_tri': 'Ngăn mát tủ lạnh',
          'ghi_chu': 'Dữ liệu mẫu',
          'created_at': now,
        },
        {
          'id': _generateUuid(),
          'user_id': uid,
          'thuc_pham_id': 'food_nuoc_mam',
          'ten_thuc_pham': 'Nước mắm cá cơm',
          'so_luong': 500,
          'don_vi': 'ml',
          'ngay_het_han': _datePlusDays(180),
          'vi_tri': 'Kệ bếp / Tủ khô',
          'ghi_chu': 'Dữ liệu mẫu',
          'created_at': now,
        },
      ];

      _tables['lo_thuc_pham']!.addAll(sampleBatches);
      for (final b in sampleBatches) {
        _tables['bien_dong_kho']!.add({
          'id': _generateUuid(),
          'user_id': uid,
          'thuc_pham_id': b['thuc_pham_id'],
          'ten_thuc_pham': b['ten_thuc_pham'],
          'ma_lo': b['id'],
          'loai_bien_dong': 'IMPORT',
          'so_luong_nhap': b['so_luong'],
          'so_luong_xuat': 0,
          'ghi_chu': b['ghi_chu'],
          'created_at': now,
        });
      }
    }
  }

  /// Thực thi 1 lệnh từ Client trên dữ liệu Standalone của Server.
  @override
  Future<dynamic> execute(Map<String, dynamic> payload) async {
    final op = (payload['op'] ?? 'SELECT').toString().toUpperCase();

    switch (op) {
      case 'AUTH_SIGN_IN':
        return _authSignIn(payload);
      case 'AUTH_REGISTER':
        return _authRegister(payload);
      case 'AUTH_UPDATE_USER':
        return _authUpdateUser(payload);
      case 'AUTH_CHANGE_PASSWORD':
        return _authChangePassword(payload);
      case 'AUTH_RESET_PASSWORD':
        return _authResetPassword(payload);
      case 'RPC':
        final rpc = payload['rpc']?.toString() ?? '';
        final params = payload['params'] is Map
            ? Map<String, dynamic>.from(payload['params'] as Map)
            : <String, dynamic>{};
        // Preserve the identity established by the TCP connection. These
        // fields are server-owned and must not come from the client payload.
        params['_authUid'] = payload['_authUid'];
        params['_clientIp'] = payload['_clientIp'];
        return _executeRpc(rpc, params);
    }

    final table = payload['table']?.toString() ?? '';
    if (table.isEmpty) {
      throw TcpStoreException(
        message: 'Thieu ten bang (table) cho lenh $op.',
        code: 'BAD_REQUEST',
      );
    }
    final rows = _tables.putIfAbsent(table, () => <Map<String, dynamic>>[]);

    dynamic rawResult;
    switch (op) {
      case 'SELECT':
        rawResult = _select(rows, payload);
        break;
      case 'INSERT':
        rawResult = _insert(table, rows, payload);
        _persist();
        break;
      case 'UPSERT':
        rawResult = _upsert(table, rows, payload);
        _persist();
        break;
      case 'UPDATE':
        rawResult = _update(rows, payload);
        _persist();
        break;
      case 'DELETE':
        rawResult = _delete(rows, payload);
        _persist();
        break;
      default:
        throw TcpStoreException(
          message: 'Operation khong hop le: $op',
          code: 'UNSUPPORTED_OP',
        );
    }

    return _applyCardinality(
      rawResult,
      single: payload['single'] == true,
      maybeSingle: payload['maybeSingle'] == true,
    );
  }

  // ---------------------------------------------------------------------------
  // TCP AUTH (Standalone)
  // ---------------------------------------------------------------------------
  Map<String, dynamic> _toPublicAccount(Map<String, dynamic> acc) => {
        'uid': acc['uid'],
        'email': acc['email'],
        'displayName': acc['display_name'],
        'photoURL': acc['avatar_url'],
        'phoneNumber': acc['phone_number'],
        'emailVerified': acc['email_verified'] == true,
      };

  Map<String, dynamic> _authSignIn(Map<String, dynamic> payload) {
    final email = (payload['email'] ?? '').toString().trim().toLowerCase();
    final password = (payload['password'] ?? '').toString();
    final accounts = _tables['accounts']!;

    final idx = accounts.indexWhere(
      (a) => (a['email'] ?? '').toString().toLowerCase() == email,
    );
    if (idx < 0) {
      throw TcpStoreException(
        message: 'Email hoặc mật khẩu không đúng.',
        code: 'user-not-found',
      );
    }
    final acc = accounts[idx];
    if ((acc['password'] ?? '').toString() != password) {
      throw TcpStoreException(
        message: 'Email hoặc mật khẩu không đúng.',
        code: 'wrong-password',
      );
    }
    return _toPublicAccount(acc);
  }

  Map<String, dynamic> _authRegister(Map<String, dynamic> payload) {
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

    final accounts = _tables['accounts']!;
    final dup = accounts.any(
      (a) => (a['email'] ?? '').toString().toLowerCase() == email,
    );
    if (dup) {
      throw TcpStoreException(
        message: 'Email này đã được đăng ký.',
        code: 'email-already-in-use',
      );
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final uid = _generateUuid();
    final newAcc = <String, dynamic>{
      'uid': uid,
      'email': email,
      'password': password,
      'display_name': displayName.isEmpty ? email.split('@').first : displayName,
      'avatar_url': null,
      'phone_number': null,
      'email_verified': true,
      'created_at': now,
      'updated_at': now,
    };
    accounts.add(newAcc);
    _tables['user_profiles']!.add({
      'id': uid,
      'email': email,
      'display_name': newAcc['display_name'],
      'avatar_url': null,
      'phone_number': null,
      'email_verified': true,
      'created_at': now,
      'updated_at': now,
    });
    _persist();
    return _toPublicAccount(newAcc);
  }

  Map<String, dynamic> _authUpdateUser(Map<String, dynamic> payload) {
    final uid = (payload['uid'] ?? '').toString();
    final accounts = _tables['accounts']!;
    final idx = accounts.indexWhere((a) => a['uid'] == uid);
    if (idx < 0) {
      throw TcpStoreException(
        message: 'Không tìm thấy tài khoản.',
        code: 'user-not-found',
      );
    }
    final acc = accounts[idx];
    if (payload.containsKey('displayName')) {
      acc['display_name'] = payload['displayName'];
    }
    if (payload.containsKey('photoURL')) {
      acc['avatar_url'] = payload['photoURL'];
    }
    if (payload.containsKey('emailVerified')) {
      acc['email_verified'] = payload['emailVerified'];
    }
    acc['updated_at'] = DateTime.now().toUtc().toIso8601String();
    _persist();
    return _toPublicAccount(acc);
  }

  Map<String, dynamic> _authChangePassword(Map<String, dynamic> payload) {
    final uid = (payload['uid'] ?? '').toString();
    final currentPassword = (payload['currentPassword'] ?? '').toString();
    final newPassword = (payload['newPassword'] ?? '').toString();

    if (newPassword.length < 6) {
      throw TcpStoreException(
        message: 'Mật khẩu mới cần có ít nhất 6 ký tự.',
        code: 'weak-password',
      );
    }

    final accounts = _tables['accounts']!;
    final idx = accounts.indexWhere((a) => a['uid'] == uid);
    if (idx < 0) {
      throw TcpStoreException(
        message: 'Không tìm thấy tài khoản.',
        code: 'user-not-found',
      );
    }
    if ((accounts[idx]['password'] ?? '').toString() != currentPassword) {
      throw TcpStoreException(
        message: 'Mật khẩu hiện tại không đúng.',
        code: 'wrong-password',
      );
    }
    accounts[idx]['password'] = newPassword;
    accounts[idx]['updated_at'] = DateTime.now().toUtc().toIso8601String();
    _persist();
    return {'status': 'PASSWORD_UPDATED'};
  }

  Map<String, dynamic> _authResetPassword(Map<String, dynamic> payload) {
    final email = (payload['email'] ?? '').toString().trim().toLowerCase();
    final exists = _tables['accounts']!
        .any((a) => (a['email'] ?? '').toString().toLowerCase() == email);
    if (!exists) {
      throw TcpStoreException(
        message: 'Không tìm thấy tài khoản với email này.',
        code: 'user-not-found',
      );
    }
    return {'status': 'RESET_ACKNOWLEDGED', 'email': email};
  }

  // ---------------------------------------------------------------------------
  // CRUD + FILTER ENGINE
  // ---------------------------------------------------------------------------
  List<Map<String, dynamic>> _select(
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> payload,
  ) {
    final filters = payload['filters'] is List ? payload['filters'] as List : const [];
    var matched = rows.where((r) => _matchesFilters(r, filters)).map((r) => Map<String, dynamic>.from(r)).toList();

    final orders = payload['orders'] is List ? payload['orders'] as List : const [];
    if (orders.isNotEmpty) {
      matched.sort((a, b) {
        for (final o in orders) {
          if (o is! Map) continue;
          final col = o['col']?.toString() ?? '';
          if (col.isEmpty) continue;
          final asc = o['asc'] != false;
          final cmp = _compareDynamic(a[col], b[col]);
          if (cmp != 0) return asc ? cmp : -cmp;
        }
        return 0;
      });
    }

    final limit = payload['limit'];
    if (limit is int && limit > 0 && matched.length > limit) {
      matched = matched.sublist(0, limit);
    }

    final selectCols = payload['select']?.toString().trim();
    if (selectCols != null && selectCols.isNotEmpty && selectCols != '*') {
      final cols = selectCols
          .split(',')
          .map((c) => c.trim())
          .where((c) => c.isNotEmpty)
          .toList();
      if (cols.isNotEmpty) {
        matched = matched.map((r) {
          final projected = <String, dynamic>{};
          for (final c in cols) {
            projected[c] = r[c];
          }
          return projected;
        }).toList();
      }
    }

    return matched;
  }

  List<Map<String, dynamic>> _insert(
    String table,
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> payload,
  ) {
    final items = _normalizeRowList(payload['data']);
    final now = DateTime.now().toUtc().toIso8601String();
    final inserted = <Map<String, dynamic>>[];

    for (final raw in items) {
      final row = Map<String, dynamic>.from(raw);
      if (!row.containsKey('id') || row['id'] == null || row['id'].toString().isEmpty) {
        row['id'] = _generateUuid();
      }
      if (!row.containsKey('created_at') && table != 'don_vi') {
        row['created_at'] = now;
      }
      rows.add(row);
      inserted.add(Map<String, dynamic>.from(row));
    }
    return inserted;
  }

  List<Map<String, dynamic>> _upsert(
    String table,
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> payload,
  ) {
    final items = _normalizeRowList(payload['data']);
    final onConflictRaw = payload['onConflict']?.toString() ?? 'id';
    final conflictCols = onConflictRaw
        .split(',')
        .map((c) => c.trim())
        .where((c) => c.isNotEmpty)
        .toList();
    final ignoreDuplicates = payload['ignoreDuplicates'] == true;
    final now = DateTime.now().toUtc().toIso8601String();
    final affected = <Map<String, dynamic>>[];

    for (final raw in items) {
      final incoming = Map<String, dynamic>.from(raw);
      if ((conflictCols.length == 1 && conflictCols.first == 'id') &&
          (!incoming.containsKey('id') ||
              incoming['id'] == null ||
              incoming['id'].toString().isEmpty)) {
        incoming['id'] = _generateUuid();
      }

      final matchIdx = rows.indexWhere((existing) {
        if (conflictCols.isEmpty) return false;
        for (final col in conflictCols) {
          if (incoming[col] == null || existing[col] != incoming[col]) {
            return false;
          }
        }
        return true;
      });

      if (matchIdx >= 0) {
        if (!ignoreDuplicates) {
          rows[matchIdx] = {
            ...rows[matchIdx],
            ...incoming,
            'updated_at': now,
          };
        }
        affected.add(Map<String, dynamic>.from(rows[matchIdx]));
      } else {
        if (!incoming.containsKey('id') && table != 'cong_thuc_da_luu') {
          incoming['id'] = _generateUuid();
        }
        if (!incoming.containsKey('created_at') && table != 'don_vi') {
          incoming['created_at'] = now;
        }
        rows.add(incoming);
        affected.add(Map<String, dynamic>.from(incoming));
      }
    }
    return affected;
  }

  List<Map<String, dynamic>> _update(
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> payload,
  ) {
    final filters = payload['filters'] is List ? payload['filters'] as List : const [];
    final patch = payload['data'] is Map
        ? Map<String, dynamic>.from(payload['data'] as Map)
        : <String, dynamic>{};
    final now = DateTime.now().toUtc().toIso8601String();
    final updated = <Map<String, dynamic>>[];

    for (var i = 0; i < rows.length; i++) {
      if (_matchesFilters(rows[i], filters)) {
        rows[i] = {
          ...rows[i],
          ...patch,
          if (rows[i].containsKey('updated_at')) 'updated_at': now,
        };
        updated.add(Map<String, dynamic>.from(rows[i]));
      }
    }
    return updated;
  }

  List<Map<String, dynamic>> _delete(
    List<Map<String, dynamic>> rows,
    Map<String, dynamic> payload,
  ) {
    final filters = payload['filters'] is List ? payload['filters'] as List : const [];
    final removed = <Map<String, dynamic>>[];
    rows.removeWhere((row) {
      if (_matchesFilters(row, filters)) {
        removed.add(Map<String, dynamic>.from(row));
        return true;
      }
      return false;
    });
    return removed;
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

  bool _matchesFilters(Map<String, dynamic> row, List<dynamic> filters) {
    for (final item in filters) {
      if (item is! Map) continue;
      final op = (item['op'] ?? 'eq').toString();
      final col = (item['col'] ?? '').toString();
      final val = item['val'];

      if (op == 'or') {
        if (!_matchesOrExpression(row, val?.toString() ?? '')) return false;
        continue;
      }

      if (col.isEmpty) continue;
      final cell = row[col];

      switch (op) {
        case 'eq':
          if (!_equalsDynamic(cell, val)) return false;
          break;
        case 'neq':
          if (_equalsDynamic(cell, val)) return false;
          break;
        case 'gt':
          if (cell == null || _compareDynamic(cell, val) <= 0) return false;
          break;
        case 'gte':
          if (cell == null || _compareDynamic(cell, val) < 0) return false;
          break;
        case 'lt':
          if (cell == null || _compareDynamic(cell, val) >= 0) return false;
          break;
        case 'lte':
          if (cell == null || _compareDynamic(cell, val) > 0) return false;
          break;
        case 'ilike':
          final pattern = (val ?? '').toString().replaceAll('%', '').toLowerCase();
          final text = (cell ?? '').toString().toLowerCase();
          if (!text.contains(pattern)) return false;
          break;
        case 'in':
          final list = val is List ? val : [val];
          if (!list.any((v) => _equalsDynamic(cell, v))) return false;
          break;
      }
    }
    return true;
  }

  bool _matchesOrExpression(Map<String, dynamic> row, String expr) {
    if (expr.trim().isEmpty) return true;
    final clauses = expr.split(',');
    for (final rawClause in clauses) {
      final clause = rawClause.trim();
      final firstDot = clause.indexOf('.');
      if (firstDot <= 0) continue;
      final col = clause.substring(0, firstDot);
      final rest = clause.substring(firstDot + 1);
      final secondDot = rest.indexOf('.');
      if (secondDot <= 0) continue;
      final op = rest.substring(0, secondDot);
      final val = rest.substring(secondDot + 1);
      if (_matchesFilters(row, [
        {'op': op, 'col': col, 'val': val}
      ])) {
        return true;
      }
    }
    return false;
  }

  bool _equalsDynamic(dynamic a, dynamic b) {
    if (a == b) return true;
    if (a is num && b is num) return a.toDouble() == b.toDouble();
    if (a == null || b == null) return false;
    return a.toString() == b.toString();
  }

  int _compareDynamic(dynamic a, dynamic b) {
    if (a == null && b == null) return 0;
    if (a == null) return 1;
    if (b == null) return -1;
    if (a is num && b is num) return a.compareTo(b);
    final na = num.tryParse(a.toString());
    final nb = num.tryParse(b.toString());
    if (na != null && nb != null) return na.compareTo(nb);
    return a.toString().compareTo(b.toString());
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

  // ---------------------------------------------------------------------------
  // ATOMIC SERVER RPCs (FEFO, Reschedule, Shopping Sync)
  // ---------------------------------------------------------------------------
  dynamic _executeRpc(String rpcName, Map<String, dynamic> params) {
    switch (rpcName) {
      case 'admin_list_users':
        _assertMemoryAdmin(params);
        return _adminListUsers();
      case 'admin_create_user':
        _assertMemoryAdmin(params);
        final created = _adminCreateUser(params);
        _persist();
        return created;
      case 'admin_update_user':
        _assertMemoryAdmin(params);
        final updated = _adminUpdateUser(params);
        _persist();
        return updated;
      case 'admin_delete_user':
        _assertMemoryAdmin(params);
        final deleted = _adminDeleteUser(params);
        _persist();
        return deleted;
      case 'presence_heartbeat':
        final result = _presenceUpdate(params, online: true);
        _persist();
        return result;
      case 'presence_offline':
        final result = _presenceUpdate(params, online: false);
        _persist();
        return result;
      case 'complete_meal_fefo':
        final res = _rpcCompleteMealFefo(params);
        _persist();
        return res;
      case 'reschedule_meal_atomic':
        final res = _rpcRescheduleMealAtomic(params);
        _persist();
        return res;
      case 'sync_shopping_to_pantry':
        final res = _rpcSyncShoppingToPantry(params);
        _persist();
        return res;
      default:
        throw TcpStoreException(
          message: 'RPC khong ton tai: $rpcName',
          code: 'PGRST202',
        );
    }
  }

  void _assertMemoryAdmin(Map<String, dynamic> params) {
    final callerUid = params['_authUid']?.toString() ?? '';
    final requestedUid = params['callerUid']?.toString() ?? '';
    if (callerUid.isEmpty || (requestedUid.isNotEmpty && requestedUid != callerUid)) {
      throw TcpStoreException(message: 'Phiên đăng nhập không hợp lệ.', code: 'UNAUTHENTICATED');
    }
    final profile = _tables['user_profiles']!.firstWhere(
      (row) => row['id']?.toString() == callerUid,
      orElse: () => <String, dynamic>{},
    );
    final role = profile['role']?.toString().toUpperCase();
    if (role != 'ADMIN' && role != 'SYSTEM_ADMIN') {
      throw TcpStoreException(
        message: 'Bạn không có quyền quản trị tài khoản.',
        code: 'FORBIDDEN',
      );
    }
  }

  List<Map<String, dynamic>> _adminListUsers() {
    return _tables['accounts']!.map((account) {
      final profile = _tables['user_profiles']!.firstWhere(
        (row) => row['id'] == account['uid'],
        orElse: () => <String, dynamic>{},
      );
      return <String, dynamic>{
        'uid': account['uid'],
        'email': account['email'],
        'display_name': account['display_name'],
        'phone_number': account['phone_number'],
        'email_verified': account['email_verified'],
        'created_at': account['created_at'],
        'role': profile['role'] ?? 'USER',
        'last_ip': profile['last_ip'],
        'last_ip_location': profile['last_ip_location'],
        'last_seen_at': profile['last_seen_at'],
        'presence_status': _memoryPresenceStatus(profile),
      };
    }).toList();
  }

  String _memoryPresenceStatus(Map<String, dynamic> profile) {
    if (profile['is_online'] != true) return 'offline';
    final raw = DateTime.tryParse(profile['last_seen_at']?.toString() ?? '');
    if (raw == null) return 'offline';
    return DateTime.now().toUtc().difference(raw.toUtc()) <=
            const Duration(minutes: 5)
        ? 'online'
        : 'idle';
  }

  Map<String, dynamic> _adminCreateUser(Map<String, dynamic> params) {
    final email = (params['email'] ?? '').toString().trim().toLowerCase();
    final password = (params['password'] ?? '').toString();
    final displayName = (params['displayName'] ?? '').toString().trim();
    final role = (params['role'] ?? 'USER').toString().toUpperCase() == 'ADMIN' ? 'ADMIN' : 'USER';
    if (!email.contains('@') || password.length < 6) {
      throw TcpStoreException(
        message: 'Email hoặc mật khẩu không hợp lệ.',
        code: 'BAD_REQUEST',
      );
    }
    if (_tables['accounts']!.any((a) => a['email'].toString().toLowerCase() == email)) {
      throw TcpStoreException(
        message: 'Email này đã được đăng ký.',
        code: 'email-already-in-use',
      );
    }
    final uid = _generateUuid();
    final name = displayName.isEmpty ? email.split('@').first : displayName;
    final now = DateTime.now().toUtc().toIso8601String();
    _tables['accounts']!.add({
      'uid': uid,
      'email': email,
      'password': password,
      'display_name': name,
      'avatar_url': null,
      'phone_number': params['phoneNumber'],
      'email_verified': true,
      'created_at': now,
      'updated_at': now,
    });
    _tables['user_profiles']!.add({
      'id': uid,
      'email': email,
      'display_name': name,
      'phone_number': params['phoneNumber'],
      'email_verified': true,
      'role': role,
      'created_at': now,
      'updated_at': now,
    });
    return {'uid': uid, 'email': email, 'displayName': name, 'role': role};
  }

  Map<String, dynamic> _adminUpdateUser(Map<String, dynamic> params) {
    final uid = params['uid']?.toString() ?? '';
    final account = _tables['accounts']!.firstWhere(
      (row) => row['uid'] == uid,
      orElse: () => <String, dynamic>{},
    );
    final profile = _tables['user_profiles']!.firstWhere(
      (row) => row['id'] == uid,
      orElse: () => <String, dynamic>{},
    );
    if (account.isEmpty) {
      throw TcpStoreException(message: 'Không tìm thấy tài khoản.', code: 'user-not-found');
    }
    if (params.containsKey('displayName')) {
      account['display_name'] = params['displayName'];
      profile['display_name'] = params['displayName'];
    }
    if (params.containsKey('phoneNumber')) {
      account['phone_number'] = params['phoneNumber'];
      profile['phone_number'] = params['phoneNumber'];
    }
    if ((params['password'] ?? '').toString().isNotEmpty) {
      account['password'] = params['password'];
    }
    final role = params['role']?.toString().toUpperCase();
    if (role == 'USER' &&
        (profile['role']?.toString().toUpperCase() == 'ADMIN' ||
            profile['role']?.toString().toUpperCase() == 'SYSTEM_ADMIN') &&
        _tables['user_profiles']!.where((row) {
          final value = row['role']?.toString().toUpperCase();
          return value == 'ADMIN' || value == 'SYSTEM_ADMIN';
        }).length <= 1) {
      throw TcpStoreException(message: 'Không thể hạ ADMIN cuối cùng xuống USER.', code: 'BAD_REQUEST');
    }
    if (role == 'USER' || role == 'ADMIN') profile['role'] = role;
    account['updated_at'] = DateTime.now().toUtc().toIso8601String();
    profile['updated_at'] = account['updated_at'];
    return {'status': 'UPDATED', 'uid': uid};
  }

  Map<String, dynamic> _adminDeleteUser(Map<String, dynamic> params) {
    final uid = params['uid']?.toString() ?? '';
    if (uid == params['callerUid']?.toString()) {
      throw TcpStoreException(message: 'Không thể tự xóa tài khoản ADMIN đang đăng nhập.', code: 'BAD_REQUEST');
    }
    final target = _tables['user_profiles']!.firstWhere(
      (row) => row['id'] == uid,
      orElse: () => <String, dynamic>{},
    );
    final targetRole = target['role']?.toString().toUpperCase();
    final adminCount = _tables['user_profiles']!.where((row) {
      final value = row['role']?.toString().toUpperCase();
      return value == 'ADMIN' || value == 'SYSTEM_ADMIN';
    }).length;
    if ((targetRole == 'ADMIN' || targetRole == 'SYSTEM_ADMIN') && adminCount <= 1) {
      throw TcpStoreException(message: 'Không thể xóa ADMIN cuối cùng.', code: 'BAD_REQUEST');
    }
    _tables['accounts']!.removeWhere((row) => row['uid'] == uid);
    _tables['user_profiles']!.removeWhere((row) => row['id'] == uid);
    return {'status': 'DELETED', 'uid': uid};
  }

  Map<String, dynamic> _presenceUpdate(Map<String, dynamic> params, {required bool online}) {
    final uid = params['_authUid']?.toString() ?? '';
    if (uid.isEmpty || (params['uid']?.toString().isNotEmpty == true && params['uid']?.toString() != uid)) {
      throw TcpStoreException(message: 'Phiên đăng nhập không hợp lệ.', code: 'UNAUTHENTICATED');
    }
    final profile = _tables['user_profiles']!.firstWhere(
      (row) => row['id'] == uid,
      orElse: () => <String, dynamic>{},
    );
    if (profile.isEmpty) return {'status': 'UNKNOWN_USER', 'uid': uid};
    profile['is_online'] = online;
    profile['last_seen_at'] = DateTime.now().toUtc().toIso8601String();
    profile['updated_at'] = profile['last_seen_at'];
    return {'status': online ? 'ONLINE' : 'OFFLINE', 'uid': uid};
  }

  Map<String, dynamic> _rpcCompleteMealFefo(Map<String, dynamic> params) {
    final userId = (params['p_user_id'] ?? '').toString();
    final mealId = (params['p_meal_id'] ?? '').toString();
    final todayStr =
        (params['p_today'] ?? _datePlusDays(0)).toString().substring(0, 10);
    final rawItems = params['p_items'] is List ? params['p_items'] as List : const [];

    final meals = _tables['meals']!;
    final mealIdx = meals.indexWhere(
      (m) => m['id'] == mealId && m['user_id'] == userId,
    );
    if (mealIdx < 0) {
      throw TcpStoreException(message: 'MEAL_NOT_FOUND', code: 'P0001');
    }
    final meal = meals[mealIdx];
    if (meal['trang_thai'] == 'COMPLETED') {
      return {'status': 'ALREADY_COMPLETED', 'deducted_batches': 0};
    }
    if (meal['trang_thai'] == 'CANCELLED') {
      throw TcpStoreException(message: 'MEAL_CANCELLED', code: 'P0001');
    }

    // Aggregate requirements by food_id
    final neededByFood = <String, _FefoReq>{};
    for (final item in rawItems) {
      if (item is! Map) continue;
      final fid = item['food_id']?.toString();
      final qty = (item['qty'] as num?)?.toDouble() ?? 0.0;
      if (fid == null || fid.isEmpty || qty <= 0) continue;
      final existing = neededByFood[fid];
      if (existing == null) {
        neededByFood[fid] = _FefoReq(
          foodId: fid,
          foodName: item['food_name']?.toString() ?? fid,
          mealItemId: item['meal_item_id']?.toString() ?? '',
          qty: qty,
        );
      } else {
        existing.qty += qty;
      }
    }

    final batches = _tables['lo_thuc_pham']!;

    bool isEligibleBatch(Map<String, dynamic> b, String foodId) {
      if (b['user_id'] != userId || b['thuc_pham_id'] != foodId) return false;
      final qty = (b['so_luong'] as num?)?.toDouble() ?? 0.0;
      if (qty <= 0) return false;
      final exp = b['ngay_het_han']?.toString();
      if (exp != null && exp.isNotEmpty) {
        final expDate = exp.substring(0, 10);
        if (expDate.compareTo(todayStr) < 0) return false;
      }
      return true;
    }

    // Step 1: Validate all ingredients are sufficient (All-or-nothing)
    for (final req in neededByFood.values) {
      var available = 0.0;
      for (final b in batches) {
        if (isEligibleBatch(b, req.foodId)) {
          available += (b['so_luong'] as num).toDouble();
        }
      }
      if (available + 1e-9 < req.qty) {
        throw TcpStoreException(
          message:
              'INSUFFICIENT_STOCK: ${req.foodName} (can ${req.qty}, con $available)',
          code: 'P0001',
        );
      }
    }

    // Step 2: Deduct FEFO (earliest expiry first, then oldest created_at)
    var deductedBatches = 0;
    final movements = _tables['bien_dong_kho']!;
    final now = DateTime.now().toUtc().toIso8601String();

    for (final req in neededByFood.values) {
      var need = req.qty;
      final candidates = batches.where((b) => isEligibleBatch(b, req.foodId)).toList()
        ..sort((a, b) {
          final ea = a['ngay_het_han']?.toString() ?? '9999-12-31';
          final eb = b['ngay_het_han']?.toString() ?? '9999-12-31';
          final cmp = ea.compareTo(eb);
          if (cmp != 0) return cmp;
          return (a['created_at'] ?? '').toString().compareTo(
                (b['created_at'] ?? '').toString(),
              );
        });

      for (final batch in candidates) {
        if (need <= 1e-9) break;
        final cur = (batch['so_luong'] as num).toDouble();
        final take = cur < need ? cur : need;
        batch['so_luong'] = double.parse((cur - take).toStringAsFixed(6));

        movements.add({
          'id': _generateUuid(),
          'user_id': userId,
          'thuc_pham_id': req.foodId,
          'ten_thuc_pham': req.foodName,
          'ma_lo': batch['id'],
          'loai_bien_dong': 'CONSUME',
          'so_luong_nhap': 0,
          'so_luong_xuat': take,
          'ghi_chu':
              'Tieu thu bua an $mealId | lo ${batch['id']} | mon ${req.mealItemId}',
          'created_at': now,
        });

        need -= take;
        deductedBatches++;
      }
    }

    meal['trang_thai'] = 'COMPLETED';
    meal['hoan_thanh_luc'] = now;
    meal['gio_nhac'] = null;

    _tables['thong_bao']!.removeWhere(
      (n) => n['meal_id'] == mealId && n['loai'] == 'MEAL_REMINDER',
    );

    return {'status': 'COMPLETED', 'deducted_batches': deductedBatches};
  }

  Map<String, dynamic> _rpcRescheduleMealAtomic(Map<String, dynamic> params) {
    final userId = (params['p_user_id'] ?? '').toString();
    final oldMealId = (params['p_old_meal_id'] ?? '').toString();
    final newMealId = (params['p_new_meal_id'] ?? '').toString();
    final newDate = (params['p_new_date'] ?? '').toString();
    final newSlot = (params['p_new_slot'] ?? '').toString();

    final meals = _tables['meals']!;
    final srcIdx = meals.indexWhere(
      (m) => m['id'] == oldMealId && m['user_id'] == userId,
    );
    if (srcIdx < 0) {
      throw TcpStoreException(message: 'MEAL_NOT_FOUND', code: 'P0001');
    }
    final src = Map<String, dynamic>.from(meals[srcIdx]);
    if (src['trang_thai'] == 'COMPLETED') {
      throw TcpStoreException(message: 'MEAL_ALREADY_COMPLETED', code: 'P0001');
    }
    if (src['trang_thai'] == 'CANCELLED') {
      throw TcpStoreException(message: 'MEAL_CANCELLED', code: 'P0001');
    }
    if (oldMealId == newMealId) {
      return src;
    }

    final dstIdx = meals.indexWhere(
      (m) => m['id'] == newMealId && m['user_id'] == userId,
    );
    if (dstIdx >= 0 && meals[dstIdx]['trang_thai'] != 'CANCELLED') {
      throw TcpStoreException(message: 'MEAL_SLOT_CONFLICT', code: 'P0001');
    }

    final now = DateTime.now().toUtc().toIso8601String();
    final newMeal = <String, dynamic>{
      'id': newMealId,
      'user_id': userId,
      'ngay_an': newDate,
      'buoi': newSlot,
      'trang_thai': 'PLANNED',
      'gio_nhac': src['gio_nhac'],
      'hoan_thanh_luc': null,
      'created_at': now,
    };

    if (dstIdx >= 0) {
      meals[dstIdx] = newMeal;
    } else {
      meals.add(newMeal);
    }

    final items = _tables['meal_items']!;
    items.removeWhere((it) => it['meal_id'] == newMealId);
    for (final it in items) {
      if (it['meal_id'] == oldMealId) {
        it['meal_id'] = newMealId;
      }
    }
    meals.removeWhere((m) => m['id'] == oldMealId);

    return Map<String, dynamic>.from(newMeal);
  }

  Map<String, dynamic> _rpcSyncShoppingToPantry(Map<String, dynamic> params) {
    final userId = (params['p_user_id'] ?? '').toString();
    final listId = (params['p_list_id'] ?? '').toString();
    final completeIfUnbought = params['p_complete_if_unbought'] == true;

    final lists = _tables['danh_sach_mua']!;
    final listIdx = lists.indexWhere(
      (l) => l['id'] == listId && l['user_id'] == userId,
    );
    if (listIdx < 0) {
      throw TcpStoreException(message: 'SHOPPING_LIST_NOT_FOUND', code: 'P0001');
    }
    final list = lists[listIdx];
    final items = _tables['chi_tiet_mua']!
        .where((it) => it['danh_sach_id'] == listId && it['user_id'] == userId)
        .toList();

    final now = DateTime.now().toUtc().toIso8601String();
    final syncedIds = <String>[];

    for (final it in items) {
      final isBought = it['da_mua'] == true;
      final isSynced = it['da_dong_bo_kho'] == true;
      final qty = (it['so_luong_da_mua'] as num?)?.toDouble() ?? 0.0;
      final expiry = it['han_su_dung']?.toString();
      final locId = (it['ma_vi_tri'] ?? '').toString().trim();
      if (!isBought || isSynced || qty <= 0 || expiry == null || locId.isEmpty) {
        continue;
      }

      final foodId = (it['thuc_pham_id'] ?? '').toString().trim().isNotEmpty
          ? it['thuc_pham_id'].toString().trim()
          : 'food_${it['id']}';
      final foodName = (it['ten_thuc_pham'] ?? '').toString();
      final unitLabel = (it['don_vi'] ?? 'phần').toString().trim();
      final locName = (it['ten_vi_tri'] ?? '').toString().trim().isNotEmpty
          ? it['ten_vi_tri'].toString().trim()
          : locId;

      if (!_tables['thuc_pham_global']!.any((f) => f['id'] == foodId)) {
        _tables['thuc_pham_global']!.add({
          'id': foodId,
          'ten': foodName,
          'ten_danh_muc': (it['ten_danh_muc'] ?? 'Khác').toString(),
          'don_vi_co_so': (it['ma_don_vi'] ?? unitLabel).toString(),
        });
      }

      final batchId = _generateUuid();
      _tables['lo_thuc_pham']!.add({
        'id': batchId,
        'user_id': userId,
        'thuc_pham_id': foodId,
        'ten_thuc_pham': foodName,
        'so_luong': qty,
        'don_vi': unitLabel.isEmpty ? 'phần' : unitLabel,
        'ngay_het_han': expiry,
        'vi_tri': locName,
        'ghi_chu': 'Nhập kho từ danh sách mua sắm: ${list['ten']}',
        'created_at': now,
      });

      _tables['bien_dong_kho']!.add({
        'id': _generateUuid(),
        'user_id': userId,
        'thuc_pham_id': foodId,
        'ten_thuc_pham': foodName,
        'ma_lo': batchId,
        'ma_chi_tiet_mua': it['id'],
        'loai_bien_dong': 'IMPORT',
        'so_luong_nhap': qty,
        'so_luong_xuat': 0,
        'ghi_chu': 'Nhập kho từ danh sách mua sắm: ${list['ten']}',
        'created_at': now,
      });

      it['da_dong_bo_kho'] = true;
      it['ngay_dong_bo'] = now;
      it['ngay_nhap'] ??= now;
      syncedIds.add(it['id'].toString());
    }

    final totalItems = items.length;
    final boughtItems = items.where((it) => it['da_mua'] == true).length;
    final syncedItems = items.where((it) => it['da_dong_bo_kho'] == true).length;
    final remainingUnsync =
        items.where((it) => it['da_dong_bo_kho'] != true).length;

    if (syncedIds.isEmpty) {
      return {
        'status': 'ALREADY_SYNCED',
        'synced_count': 0,
        'retained_count': remainingUnsync,
        'is_list_completed': list['trang_thai'] == 'COMPLETED',
        'synced_item_ids': <String>[],
      };
    }

    final shouldComplete = (remainingUnsync == 0) || completeIfUnbought;
    list['trang_thai'] = shouldComplete ? 'COMPLETED' : 'OPEN';
    if (shouldComplete) {
      list['ngay_hoan_tat'] ??= now;
    }
    list['so_luong_muc'] = totalItems;
    list['so_luong_da_mua_count'] = boughtItems;
    list['so_luong_da_dong_bo_count'] = syncedItems;
    list['updated_at'] = now;

    return {
      'status': 'SYNCED',
      'synced_count': syncedIds.length,
      'retained_count': remainingUnsync,
      'is_list_completed': shouldComplete,
      'synced_item_ids': syncedIds,
    };
  }
}

class _FefoReq {
  final String foodId;
  final String foodName;
  final String mealItemId;
  double qty;

  _FefoReq({
    required this.foodId,
    required this.foodName,
    required this.mealItemId,
    required this.qty,
  });
}
