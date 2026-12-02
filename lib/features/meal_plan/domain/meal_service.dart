import 'package:supabase_flutter/supabase_flutter.dart';

import '../../pantry/data/pantry_mock_data.dart';
import '../../recipe/data/recipe_mock_data.dart';
import '../data/meal_repository.dart';
import '../data/models/meal.dart';
import '../data/models/meal_item.dart';

/// Read-only projection of a recipe (`cong_thuc`, owned by MOD-03).
class RecipeSummary {
  const RecipeSummary({
    required this.id,
    required this.authorId,
    required this.name,
    required this.baseServings,
    required this.visibility,
    this.cookingMinutes = 0,
    this.imageUrl,
  });

  final String id;
  final String authorId;
  final String name;
  final double baseServings;
  final String visibility;
  final int cookingMinutes;
  final String? imageUrl;

  /// Enforces recipe access control (MOD-04-03).
  bool canUserAccess(String userId) {
    final normalized = visibility.trim().toUpperCase();
    return normalized == 'PUBLIC' ||
        normalized == 'SYSTEM' ||
        authorId == userId;
  }
}

/// Read-only projection of a recipe ingredient (`nguyen_lieu_cong_thuc`, owned by MOD-03).
class RecipeIngredientDto {
  const RecipeIngredientDto({
    required this.foodId,
    required this.unitId,
    required this.quantity,
  });

  final String foodId;
  final String unitId;

  /// Quantity required for the recipe's [RecipeSummary.baseServings].
  final double quantity;
}

/// Read-only projection of a food item (`thuc_pham_global`, owned by MOD-01).
class FoodSummary {
  const FoodSummary({
    required this.id,
    required this.name,
    required this.baseUnitId,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String baseUnitId;
  final String? imageUrl;
}

/// Read-only projection of a measurement unit (`don_vi`, owned by MOD-01).
class UnitInfo {
  const UnitInfo({
    required this.id,
    required this.name,
    required this.symbol,
    required this.measurementGroup,
    this.toBaseFactor = 1.0,
  });

  final String id;
  final String name;
  final String symbol;

  /// Measurement group such as `MASS`, `VOLUME`, or `COUNT`.
  final String measurementGroup;

  /// Multiplier to convert a value in this unit into the group's base unit (`g = 1`, `kg = 1000`, `ml = 1`, `l = 1000`).
  final double toBaseFactor;

  /// Checks whether this unit can convert to [baseUnit] (MOD-04-04).
  bool isConvertibleTo(UnitInfo baseUnit) {
    if (id == baseUnit.id) return true;
    final groupA = measurementGroup.trim().toUpperCase();
    final groupB = baseUnit.measurementGroup.trim().toUpperCase();
    return groupA == groupB && groupA != 'COUNT';
  }
}

/// Integration contract for reading recipes from MOD-03.
abstract interface class RecipeCatalogReader {
  Future<RecipeSummary?> getRecipe(String recipeId);
  Future<List<RecipeSummary>> searchAccessibleRecipes(
    String userId, {
    String query = '',
  });
  Future<List<RecipeIngredientDto>> getRecipeIngredients(String recipeId);
}

/// Integration contract for reading foods and units from MOD-01.
abstract interface class FoodCatalogReader {
  Future<FoodSummary?> getFood(String foodId);
  Future<List<FoodSummary>> searchFoods({String userId = '', String query = ''});
  Future<UnitInfo?> getUnit(String unitId);
  Future<List<UnitInfo>> getCompatibleUnits(String baseUnitId);
}

/// Supabase implementation of [RecipeCatalogReader] over `cong_thuc`.
class SupabaseRecipeCatalogReader implements RecipeCatalogReader {
  SupabaseRecipeCatalogReader({SupabaseClient? supabase})
      : _customSupabase = supabase;

  final SupabaseClient? _customSupabase;
  SupabaseClient get _db => _customSupabase ?? Supabase.instance.client;

  @override
  Future<RecipeSummary?> getRecipe(String recipeId) async {
    try {
      final rows =
          await _db.from('cong_thuc').select().eq('id', recipeId).limit(1);
      if (rows.isNotEmpty) {
        return _mapRecipe(rows.first);
      }
    } catch (_) {}

    // Local/mock recipe lookup for sample mock items (e.g., `recipe_pho_bo`).
    final mock = RecipeMockData.initialRecipes.cast<dynamic>().firstWhere(
          (r) => r.id == recipeId,
          orElse: () => null,
        );
    if (mock != null) {
      return RecipeSummary(
        id: mock.id,
        authorId: mock.authorId,
        name: mock.name,
        baseServings: (mock.baseServings as num).toDouble(),
        visibility: mock.visibility.name.toUpperCase(),
        cookingMinutes: mock.cookingMinutes,
        imageUrl: mock.imageUrl,
      );
    }
    return null;
  }

  @override
  Future<List<RecipeSummary>> searchAccessibleRecipes(
    String userId, {
    String query = '',
  }) async {
    final trimmed = query.trim();
    final lowerQuery = trimmed.toLowerCase();

    if (MealRepository.isMockUser(userId)) {
      return RecipeMockData.initialRecipes
          .where((recipe) =>
              lowerQuery.isEmpty ||
              recipe.name.toLowerCase().contains(lowerQuery))
          .map<RecipeSummary>((r) => RecipeSummary(
                id: r.id,
                authorId: r.authorId,
                name: r.name,
                baseServings: r.baseServings.toDouble(),
                visibility: r.visibility.name.toUpperCase(),
                cookingMinutes: r.cookingMinutes,
                imageUrl: r.imageUrl,
              ))
          .toList();
    }

    var builder = _db.from('cong_thuc').select();
    if (trimmed.isNotEmpty) {
      builder = builder.ilike('ten', '%$trimmed%');
    }
    final rows = await builder.order('ten').limit(100);
    return rows
        .map<RecipeSummary>((r) => _mapRecipe(r))
        .where((recipe) => recipe.canUserAccess(userId))
        .toList();
  }

  @override
  Future<List<RecipeIngredientDto>> getRecipeIngredients(
      String recipeId) async {
    try {
      final rows = await _db
          .from('nguyen_lieu_cong_thuc')
          .select()
          .eq('cong_thuc_id', recipeId);
      if (rows.isNotEmpty) {
        return rows
            .map<RecipeIngredientDto>((r) => RecipeIngredientDto(
                  foodId: r['thuc_pham_id'] as String? ?? '',
                  unitId: r['don_vi_id'] as String? ?? '',
                  quantity: (r['so_luong_co_so'] as num?)?.toDouble() ?? 0,
                ))
            .toList();
      }
    } catch (_) {}

    final ingredients = RecipeMockData.initialIngredients[recipeId];
    if (ingredients != null) {
      return ingredients
          .map<RecipeIngredientDto>((i) => RecipeIngredientDto(
                foodId: i.foodId,
                unitId: i.unitId,
                quantity: i.baseQuantity,
              ))
          .toList();
    }
    return const [];
  }

  static RecipeSummary _mapRecipe(Map<String, dynamic> data) {
    return RecipeSummary(
      id: data['id']?.toString() ?? '',
      authorId: data['ma_tac_gia'] as String? ?? '',
      name: data['ten'] as String? ?? 'Công thức',
      baseServings: (data['khau_phan'] as num?)?.toDouble() ?? 1,
      visibility: (data['loai'] as String?)?.toUpperCase() == 'SYSTEM'
          ? 'SYSTEM'
          : 'PRIVATE',
      cookingMinutes: (data['thoi_gian_nau'] as num?)?.toInt() ?? 0,
      imageUrl: data['hinh_anh'] as String?,
    );
  }
}

/// Supabase implementation of [FoodCatalogReader] over `thuc_pham_global` & `don_vi`.
class SupabaseFoodCatalogReader implements FoodCatalogReader {
  SupabaseFoodCatalogReader({SupabaseClient? supabase})
      : _customSupabase = supabase;

  final SupabaseClient? _customSupabase;
  SupabaseClient get _db => _customSupabase ?? Supabase.instance.client;

  static const Map<String, UnitInfo> _builtinUnits = {
    'unit_g': UnitInfo(
      id: 'unit_g',
      name: 'Gram',
      symbol: 'g',
      measurementGroup: 'MASS',
      toBaseFactor: 1.0,
    ),
    'unit_kg': UnitInfo(
      id: 'unit_kg',
      name: 'Kilogram',
      symbol: 'kg',
      measurementGroup: 'MASS',
      toBaseFactor: 1000.0,
    ),
    'unit_mg': UnitInfo(
      id: 'unit_mg',
      name: 'Miligram',
      symbol: 'mg',
      measurementGroup: 'MASS',
      toBaseFactor: 0.001,
    ),
    'unit_ml': UnitInfo(
      id: 'unit_ml',
      name: 'Mililit',
      symbol: 'ml',
      measurementGroup: 'VOLUME',
      toBaseFactor: 1.0,
    ),
    'unit_l': UnitInfo(
      id: 'unit_l',
      name: 'Lít',
      symbol: 'l',
      measurementGroup: 'VOLUME',
      toBaseFactor: 1000.0,
    ),
    'unit_qua': UnitInfo(
      id: 'unit_qua',
      name: 'Quả',
      symbol: 'quả',
      measurementGroup: 'COUNT',
      toBaseFactor: 1.0,
    ),
    'unit_goi': UnitInfo(
      id: 'unit_goi',
      name: 'Gói',
      symbol: 'gói',
      measurementGroup: 'COUNT',
      toBaseFactor: 1.0,
    ),
    'unit_hop': UnitInfo(
      id: 'unit_hop',
      name: 'Hộp',
      symbol: 'hộp',
      measurementGroup: 'COUNT',
      toBaseFactor: 1.0,
    ),
    'unit_chail': UnitInfo(
      id: 'unit_chail',
      name: 'Chai',
      symbol: 'chai',
      measurementGroup: 'COUNT',
      toBaseFactor: 1.0,
    ),
  };

  /// Normalizes both unit IDs (`unit_kg`) and symbols (`kg`, `quả`) to canonical IDs.
  static String canonicalUnitId(String raw) {
    final lower = raw.trim().toLowerCase();
    return switch (lower) {
      'g' || 'gram' || 'gam' => 'unit_g',
      'kg' => 'unit_kg',
      'mg' => 'unit_mg',
      'ml' => 'unit_ml',
      'l' || 'lit' || 'lít' => 'unit_l',
      'quả' || 'qua' => 'unit_qua',
      'gói' || 'goi' => 'unit_goi',
      'hộp' || 'hop' => 'unit_hop',
      'chai' || 'unit_chai' => 'unit_chail',
      _ => raw.trim(),
    };
  }

  /// Resolves a [UnitInfo] cleanly from built-in defaults (used as fallback or in unit tests).
  static UnitInfo? fallbackUnit(String unitId) {
    final id = canonicalUnitId(unitId);
    if (id.isEmpty) return null;
    final builtin = _builtinUnits[id.toLowerCase()];
    if (builtin != null) return builtin;

    final lower = id.toLowerCase();
    const mass = {'g', 'gram', 'kg', 'mg', 'unit_g', 'unit_kg', 'unit_mg'};
    const volume = {'ml', 'l', 'lit', 'unit_ml', 'unit_l'};
    final group = mass.contains(lower)
        ? 'MASS'
        : volume.contains(lower)
            ? 'VOLUME'
            : 'COUNT';
    return UnitInfo(
      id: id,
      name: id,
      symbol: id,
      measurementGroup: group,
      toBaseFactor: 1.0,
    );
  }

  @override
  Future<FoodSummary?> getFood(String foodId) async {
    try {
      final rows = await _db
          .from('thuc_pham_global')
          .select()
          .eq('id', foodId)
          .limit(1);
      if (rows.isNotEmpty) {
        return _mapFood(rows.first);
      }
    } catch (_) {}

    for (final f in PantryMockData.initialFoods) {
      if (f.id == foodId) {
        return FoodSummary(id: f.id, name: f.name, baseUnitId: f.baseUnit);
      }
    }
    return null;
  }

  @override
  Future<List<FoodSummary>> searchFoods({
    String userId = '',
    String query = '',
  }) async {
    final trimmed = query.trim();
    final lowerQuery = trimmed.toLowerCase();

    if (userId.isNotEmpty && MealRepository.isMockUser(userId)) {
      return PantryMockData.initialFoods
          .where((food) =>
              lowerQuery.isEmpty ||
              food.name.toLowerCase().contains(lowerQuery))
          .map<FoodSummary>((f) => FoodSummary(
                id: f.id,
                name: f.name,
                baseUnitId: f.baseUnit,
              ))
          .toList();
    }

    var builder = _db.from('thuc_pham_global').select();
    if (trimmed.isNotEmpty) {
      builder = builder.ilike('ten', '%$trimmed%');
    }
    final rows = await builder.order('ten').limit(100);
    return rows.map<FoodSummary>((r) => _mapFood(r)).toList();
  }

  @override
  Future<UnitInfo?> getUnit(String unitId) async {
    final canonicalId = canonicalUnitId(unitId);
    if (canonicalId.isEmpty) return null;
    try {
      final rows =
          await _db.from('don_vi').select().eq('id', canonicalId).limit(1);
      if (rows.isNotEmpty) return _mapUnit(rows.first);
    } catch (_) {}
    return fallbackUnit(canonicalId);
  }

  @override
  Future<List<UnitInfo>> getCompatibleUnits(String baseUnitId) async {
    final baseUnit = await getUnit(baseUnitId);
    if (baseUnit == null) return const <UnitInfo>[];

    try {
      final rows = await _db.from('don_vi').select();
      final dbMatches = rows
          .map<UnitInfo>((r) => _mapUnit(r))
          .where((unit) => unit.isConvertibleTo(baseUnit))
          .toList();
      if (dbMatches.isNotEmpty) return dbMatches;
    } catch (_) {}

    // Offline/empty-table fallback: return built-in units of the same group, or `[baseUnit]`.
    final group = baseUnit.measurementGroup.trim().toUpperCase();
    if (group == 'COUNT') return [baseUnit];
    final fallbackMatches = _builtinUnits.values
        .where((u) => u.measurementGroup == group)
        .toList();
    return fallbackMatches.isNotEmpty ? fallbackMatches : [baseUnit];
  }

  static FoodSummary _mapFood(Map<String, dynamic> data) {
    return FoodSummary(
      id: data['id'] as String? ?? '',
      name: data['ten'] as String? ?? 'Thực phẩm',
      baseUnitId: data['don_vi_co_so'] as String? ?? '',
      imageUrl: data['hinh_anh'] as String?,
    );
  }

  static UnitInfo _mapUnit(Map<String, dynamic> data) {
    final id = canonicalUnitId(data['id'] as String? ?? '');
    final defaultFactor = _builtinUnits[id.toLowerCase()]?.toBaseFactor ?? 1.0;
    return UnitInfo(
      id: id,
      name: data['ten'] as String? ?? '',
      symbol: data['ky_hieu'] as String? ?? id,
      measurementGroup: data['nhom_do_luong'] as String? ?? 'COUNT',
      toBaseFactor:
          (data['he_so_quy_doi'] as num?)?.toDouble() ?? defaultFactor,
    );
  }
}

/// Domain service for planning operations (MOD-04-03, MOD-04-04, MOD-04-05).
class MealService {
  MealService({
    required MealRepository mealRepository,
    required RecipeCatalogReader recipeReader,
    required FoodCatalogReader foodReader,
  })  : _mealRepository = mealRepository,
        _recipeReader = recipeReader,
        _foodReader = foodReader;

  final MealRepository _mealRepository;
  final RecipeCatalogReader _recipeReader;
  final FoodCatalogReader _foodReader;

  /// Adds a recipe dish to a PLANNED meal (MOD-04-03). Never deducts stock.
  Future<MealItem> addRecipeDish({
    required String userId,
    required String mealId,
    required String recipeId,
    required double servings,
  }) async {
    _requirePositive(servings, 'Số khẩu phần phải lớn hơn 0.');
    await _requirePlannedMeal(userId, mealId);

    final recipe = await _recipeReader.getRecipe(recipeId);
    if (recipe == null) {
      throw const MealPlanException('Không tìm thấy công thức nấu ăn.');
    }
    if (!recipe.canUserAccess(userId)) {
      throw const MealPlanException('Bạn không có quyền sử dụng công thức này.');
    }

    final item = MealItem.recipe(
      id: 'new',
      mealId: mealId,
      recipeId: recipeId,
      servings: servings,
      displayName: recipe.name,
    );
    return _mealRepository.addMealItem(userId: userId, item: item);
  }

  /// Adds a standalone ready-to-eat food to a PLANNED meal (MOD-04-04). Never deducts stock.
  Future<MealItem> addStandaloneFood({
    required String userId,
    required String mealId,
    required String foodId,
    required String unitId,
    required double quantity,
  }) async {
    _requirePositive(quantity, 'Số lượng sử dụng phải lớn hơn 0.');
    await _requirePlannedMeal(userId, mealId);

    final food = await _foodReader.getFood(foodId);
    if (food == null) {
      throw const MealPlanException('Không tìm thấy thực phẩm.');
    }
    final unit = await _foodReader.getUnit(unitId);
    final baseUnit = await _foodReader.getUnit(food.baseUnitId);
    if (unit == null || baseUnit == null) {
      throw const MealPlanException('Đơn vị tính không hợp lệ.');
    }
    if (!unit.isConvertibleTo(baseUnit)) {
      throw MealPlanException(
        'Đơn vị "${unit.symbol}" không quy đổi được về đơn vị tồn kho "${baseUnit.symbol}".',
      );
    }

    final item = MealItem.standaloneFood(
      id: 'new',
      mealId: mealId,
      foodId: foodId,
      unitId: unit.id,
      quantity: quantity,
      displayName: food.name,
      unitSymbol: unit.symbol,
    );
    return _mealRepository.addMealItem(userId: userId, item: item);
  }

  /// Updates quantity/servings of an item in a PLANNED meal (MOD-04-05).
  Future<void> updateItemQuantity({
    required String userId,
    required String mealId,
    required String itemId,
    required double quantity,
  }) async {
    _requirePositive(quantity, 'Số lượng hoặc khẩu phần phải lớn hơn 0.');
    await _mealRepository.updateMealItemQuantity(
      userId: userId,
      mealId: mealId,
      itemId: itemId,
      quantity: quantity,
    );
  }

  /// Removes an item from a PLANNED meal (MOD-04-05). Does not affect stock.
  Future<void> removeItem({
    required String userId,
    required String mealId,
    required String itemId,
  }) async {
    await _mealRepository.removeMealItem(
      userId: userId,
      mealId: mealId,
      itemId: itemId,
    );
  }

  /// Moves a PLANNED meal to a new date and slot (MOD-04-05).
  Future<Meal> rescheduleMeal({
    required String userId,
    required String mealId,
    required DateTime newDate,
    required MealSlot newSlot,
    Future<void> Function(Meal updatedMeal)? onReminderRescheduled,
  }) async {
    final movedMeal = await _mealRepository.rescheduleMeal(
      userId: userId,
      mealId: mealId,
      newDate: newDate,
      newSlot: newSlot,
    );
    if (movedMeal.reminderAt != null && onReminderRescheduled != null) {
      await onReminderRescheduled(movedMeal);
    }
    return movedMeal;
  }

  /// Cancels a PLANNED meal (MOD-04-05). Never modifies COMPLETED meals or stock.
  Future<void> cancelMeal({
    required String userId,
    required String mealId,
    Future<void> Function(String mealId)? onCancelReminders,
  }) async {
    await _mealRepository.cancelMeal(userId: userId, mealId: mealId);
    if (onCancelReminders != null) {
      await onCancelReminders(mealId);
    }
  }

  Future<Meal> _requirePlannedMeal(String userId, String mealId) async {
    final meal =
        await _mealRepository.getMealById(userId: userId, mealId: mealId);
    if (meal == null) {
      throw const MealNotFoundException();
    }
    if (meal.isCompleted) {
      throw const MealAlreadyCompletedException();
    }
    if (meal.isCancelled) {
      throw const MealPlanException('Bữa ăn đã bị hủy.');
    }
    return meal;
  }

  static void _requirePositive(double value, String message) {
    if (value <= 0 || value.isNaN || value.isInfinite) {
      throw MealPlanException(message);
    }
  }
}
