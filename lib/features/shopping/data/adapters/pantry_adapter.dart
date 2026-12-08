import '../../../../shared/network/server_client.dart';
import '../../../pantry/data/pantry_repository.dart';

/// Projection of food metadata owned by MOD-01 (`thuc_pham`).
class PantryFoodInfo {
  const PantryFoodInfo({
    required this.id,
    required this.name,
    required this.baseUnitId,
    this.categoryId,
    this.categoryName,
    this.barcode,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String baseUnitId;
  final String? categoryId;
  final String? categoryName;
  final String? barcode;
  final String? imageUrl;
}

/// Projection of user storage location owned by MOD-01 (`vi_tri_luu_tru`).
class StorageLocationInfo {
  const StorageLocationInfo({
    required this.id,
    required this.name,
    this.description,
  });

  final String id;
  final String name;
  final String? description;
}

/// Projection of measurement unit owned by MOD-01 (`don_vi`).
class MeasurementUnitInfo {
  const MeasurementUnitInfo({
    required this.id,
    required this.name,
    required this.symbol,
    required this.measurementGroup,
    this.toBaseFactor = 1.0,
  });

  final String id;
  final String name;
  final String symbol;
  final String measurementGroup;
  final double toBaseFactor;

  /// Checks whether this unit can be converted to [other].
  bool isCompatibleWith(MeasurementUnitInfo other) {
    if (id == other.id) return true;
    final g1 = measurementGroup.trim().toUpperCase();
    final g2 = other.measurementGroup.trim().toUpperCase();
    return g1 == g2 && g1 != 'COUNT';
  }

  /// Converts [quantity] in this unit to [targetUnit].
  double convertTo(double quantity, MeasurementUnitInfo targetUnit) {
    if (!isCompatibleWith(targetUnit)) {
      throw ArgumentError(
        'Đơn vị $name ($symbol) không tương thích với ${targetUnit.name} (${targetUnit.symbol})',
      );
    }
    if (id == targetUnit.id) return quantity;
    final baseAmount = quantity * toBaseFactor;
    return baseAmount / targetUnit.toBaseFactor;
  }
}

/// Projection of low-stock configuration owned by MOD-01 (`food_minimum_stock`).
class FoodStockConfigInfo {
  const FoodStockConfigInfo({
    required this.foodId,
    required this.threshold,
    required this.suggestedBuyQuantity,
    this.autoAdd = false,
  });

  final String foodId;
  final double threshold;
  final double suggestedBuyQuantity;
  final bool autoAdd;
}

/// Batch creation request payload for pantry synchronization (`lo_thuc_pham`).
class NewPantryBatchPayload {
  const NewPantryBatchPayload({
    required this.foodId,
    required this.locationId,
    required this.importDate,
    required this.expiryDate,
    required this.quantity,
    required this.shoppingItemId,
    required this.shoppingListName,
    this.foodName = 'Thực phẩm',
    this.unitName = 'phần',
    this.locationName = '',
    this.categoryName = 'Khác',
  });

  final String foodId;
  final String foodName;
  final String unitName;
  final String locationId;
  final String locationName;
  final String categoryName;
  final DateTime importDate;
  final DateTime expiryDate;
  final double quantity;
  final String shoppingItemId;
  final String shoppingListName;
}

/// Abstract contract for reading inventory state from MOD-01.
abstract interface class PantryReader {
  /// Fetches all active storage locations configured by the user.
  Future<List<StorageLocationInfo>> getStorageLocations(String userId);

  /// Searches or retrieves foods in the catalog.
  Future<List<PantryFoodInfo>> getFoods(String userId);

  /// Retrieves all measurement units.
  Future<List<MeasurementUnitInfo>> getUnits();

  /// Retrieves user's low stock alert configurations.
  Future<List<FoodStockConfigInfo>> getStockConfigs(String userId);

  /// Calculates total usable stock for a food item from `bien_dong_kho` (excluding expired batches).
  ///
  /// Invariant: Tồn = SUM(so_luong_nhap) - SUM(so_luong_xuat).
  Future<double> getUsableStockForFood({
    required String userId,
    required String foodId,
    required DateTime referenceDate,
  });
}

/// Abstract contract for pantry synchronization (`MOD-01-07`).
abstract interface class PantrySyncWriter {
  /// Writes newly purchased lots and records 'IN' movements in `bien_dong_kho`.
  Future<void> importBatches({
    required String userId,
    required List<NewPantryBatchPayload> batches,
  });
}

/// Default Supabase implementation connecting to MOD-01 collections.
class SupabasePantryAdapter implements PantryReader, PantrySyncWriter {
  SupabasePantryAdapter({SupabaseClient? supabase})
      : _customSupabase = supabase;

  final SupabaseClient? _customSupabase;
  SupabaseClient get _supabase =>
      _customSupabase ?? ServerClient.instance;

  @override
  Future<List<StorageLocationInfo>> getStorageLocations(String userId) async {
    const defaultLocations = [
      StorageLocationInfo(id: 'loc_1', name: 'Ngăn mát tủ lạnh', description: 'Nhiệt độ 2°C - 5°C'),
      StorageLocationInfo(id: 'loc_2', name: 'Ngăn đông đá', description: 'Nhiệt độ dưới -18°C'),
      StorageLocationInfo(id: 'loc_3', name: 'Tủ gia vị khô', description: 'Nơi thoáng mát'),
      StorageLocationInfo(id: 'loc_4', name: 'Hộc rau quả', description: 'Độ ẩm cao'),
    ];

    if (userId.isEmpty || userId.startsWith('mock_') || userId.startsWith('guest_')) {
      return defaultLocations;
    }

    try {
      final rows = await _supabase
          .from('vi_tri_luu_tru')
          .select()
          .eq('user_id', userId);

      if (rows.isEmpty) {
        return defaultLocations;
      }

      return rows.map((data) {
        return StorageLocationInfo(
          id: data['id'] as String? ?? '',
          name: data['ten'] as String? ?? 'Vị trí mặc định',
          description: data['mo_ta'] as String?,
        );
      }).toList();
    } catch (_) {
      return defaultLocations;
    }
  }

  @override
  Future<List<PantryFoodInfo>> getFoods(String userId) async {
    if (userId.isEmpty ||
        userId.startsWith('mock_') ||
        userId.startsWith('guest_') ||
        userId == 'test_user_id') {
      return PantryRepository.memoryFoodCatalog.map((data) {
        return PantryFoodInfo(
          id: data['id']?.toString() ?? '',
          name: data['ten']?.toString() ?? 'Thực phẩm',
          baseUnitId: data['don_vi_co_so']?.toString() ?? '1',
          categoryName: data['ten_danh_muc']?.toString(),
          barcode: data['ma_vach']?.toString(),
          imageUrl: data['hinh_anh']?.toString(),
        );
      }).toList();
    }

    // Query global food catalog
    final rows = await _supabase
        .from('thuc_pham_global')
        .select();

    if (rows.isNotEmpty) {
      return rows.map((data) {
        return PantryFoodInfo(
          id: data['id'] as String? ?? '',
          name: data['ten'] as String? ?? 'Thực phẩm',
          baseUnitId: data['don_vi_co_so']?.toString() ?? '1',
          categoryName: data['ten_danh_muc'] as String?,
          barcode: data['ma_vach'] as String?,
          imageUrl: data['hinh_anh'] as String?,
        );
      }).toList();
    }

    return [];
  }

  static double _resolveToBaseFactor({
    required String id,
    required String symbol,
    num? dbFactor,
  }) {
    if (dbFactor != null && dbFactor.toDouble() > 0) {
      return dbFactor.toDouble();
    }
    final key = symbol.trim().toLowerCase().isNotEmpty
        ? symbol.trim().toLowerCase()
        : id.trim().toLowerCase();
    switch (key) {
      case 'kg':
      case 'unit_kg':
      case 'l':
      case 'lít':
      case 'unit_l':
        return 1000.0;
      case 'mg':
      case 'unit_mg':
        return 0.001;
      case 'g':
      case 'unit_g':
      case 'ml':
      case 'unit_ml':
      default:
        return 1.0;
    }
  }

  @override
  Future<List<MeasurementUnitInfo>> getUnits() async {
    try {
      final rows = await _supabase.from('don_vi').select();

      if (rows.isNotEmpty) {
        return rows.map((data) {
          final id = data['id'] as String? ?? '';
          final symbol = data['ky_hieu'] as String? ?? '';
          return MeasurementUnitInfo(
            id: id,
            name: data['ten'] as String? ?? id,
            symbol: symbol,
            measurementGroup: data['nhom_do_luong'] as String? ?? 'MASS',
            toBaseFactor: _resolveToBaseFactor(
              id: id,
              symbol: symbol,
              dbFactor: data['he_so_quy_doi'] as num?,
            ),
          );
        }).toList();
      }
    } catch (_) {
      // Fallback to canonical units below
    }

    // Default canonical fallback units (base: g=1, ml=1)
    return const [
      MeasurementUnitInfo(
        id: 'kg',
        name: 'Kilôgam',
        symbol: 'kg',
        measurementGroup: 'MASS',
        toBaseFactor: 1000.0,
      ),
      MeasurementUnitInfo(
        id: 'g',
        name: 'Gam',
        symbol: 'g',
        measurementGroup: 'MASS',
        toBaseFactor: 1.0,
      ),
      MeasurementUnitInfo(
        id: 'l',
        name: 'Lít',
        symbol: 'L',
        measurementGroup: 'VOLUME',
        toBaseFactor: 1000.0,
      ),
      MeasurementUnitInfo(
        id: 'ml',
        name: 'Mililít',
        symbol: 'ml',
        measurementGroup: 'VOLUME',
        toBaseFactor: 1.0,
      ),
      MeasurementUnitInfo(
        id: 'piece',
        name: 'Cái / Quả',
        symbol: 'cái',
        measurementGroup: 'COUNT',
        toBaseFactor: 1.0,
      ),
      MeasurementUnitInfo(
        id: 'pack',
        name: 'Gói / Hộp',
        symbol: 'hộp',
        measurementGroup: 'COUNT',
        toBaseFactor: 1.0,
      ),
    ];
  }

  @override
  Future<List<FoodStockConfigInfo>> getStockConfigs(String userId) async {
    final rows = await _supabase
        .from('food_minimum_stock')
        .select()
        .eq('user_id', userId);

    return (rows as List).map((row) {
      final data = row as Map<String, dynamic>;
      return FoodStockConfigInfo(
        foodId: data['thuc_pham_id']?.toString() ?? '',
        threshold: (data['ton_kho_toi_thieu'] as num?)?.toDouble() ?? 0.0,
        suggestedBuyQuantity:
            (data['so_luong_mua_de_xuat'] as num?)?.toDouble() ?? 1.0,
        autoAdd: data['tu_dong_them_mua_sam'] as bool? ?? false,
      );
    }).toList();
  }

  @override
  Future<double> getUsableStockForFood({
    required String userId,
    required String foodId,
    required DateTime referenceDate,
  }) async {
    final refMidnight = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    );

    // Sum usable stock directly from non-expired `lo_thuc_pham` lots
    // (consistent with MOD-01 PantryRepository & MOD-04 complete_meal_fefo).
    final batchRows = await _supabase
        .from('lo_thuc_pham')
        .select('so_luong, ngay_het_han')
        .eq('user_id', userId)
        .eq('thuc_pham_id', foodId)
        .gt('so_luong', 0);

    var totalBalance = 0.0;
    for (final data in batchRows) {
      final expRaw = data['ngay_het_han']?.toString();
      if (expRaw != null && expRaw.isNotEmpty) {
        final exp = DateTime.tryParse(expRaw);
        if (exp != null) {
          final expMidnight = DateTime(exp.year, exp.month, exp.day);
          if (expMidnight.isBefore(refMidnight)) continue;
        }
      }
      final qty = (data['so_luong'] as num?)?.toDouble() ?? 0.0;
      if (qty > 0) {
        totalBalance += qty;
      }
    }

    return totalBalance > 0.0 ? totalBalance : 0.0;
  }

  @override
  Future<void> importBatches({
    required String userId,
    required List<NewPantryBatchPayload> batches,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();

    for (final b in batches) {
      // Ensure food exists in global catalog without overwriting existing entries
      await _supabase.from('thuc_pham_global').upsert(
        {
          'id': b.foodId,
          'ten': b.foodName,
          'ten_danh_muc': b.categoryName,
          'don_vi_co_so': b.unitName,
        },
        onConflict: 'id',
        ignoreDuplicates: true,
      );

      final resolvedLocation =
          b.locationName.trim().isNotEmpty ? b.locationName.trim() : b.locationId;

      // 1. Create lot row (`lo_thuc_pham`) with real food name, unit & location
      final batchResult = await _supabase
          .from('lo_thuc_pham')
          .insert({
            'user_id': userId,
            'thuc_pham_id': b.foodId,
            'ten_thuc_pham': b.foodName,
            'vi_tri': resolvedLocation,
            'ngay_het_han': b.expiryDate.toIso8601String().substring(0, 10),
            'so_luong': b.quantity,
            'don_vi': b.unitName,
            'ghi_chu': 'Nhập kho từ danh sách mua sắm: ${b.shoppingListName}',
            'created_at': now,
          })
          .select('id')
          .single();

      final newBatchId = batchResult['id'] as String;

      // 2. Record ledger movement ('IMPORT' matches bien_dong_kho CHECK constraint)
      await _supabase.from('bien_dong_kho').insert({
        'user_id': userId,
        'thuc_pham_id': b.foodId,
        'ten_thuc_pham': b.foodName,
        'ma_lo': newBatchId,
        'ma_chi_tiet_mua': b.shoppingItemId,
        'loai_bien_dong': 'IMPORT',
        'so_luong_nhap': b.quantity,
        'so_luong_xuat': 0.0,
        'ghi_chu': 'Nhập kho từ danh sách mua sắm: ${b.shoppingListName}',
        'created_at': now,
      });
    }
  }
}
