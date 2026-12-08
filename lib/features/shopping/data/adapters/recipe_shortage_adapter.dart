import '../../../../shared/network/server_client.dart';
import '../../../recipe/data/models/recipe.dart';
import '../../../recipe/data/models/recipe_ingredient.dart';
import '../../../recipe/data/recipe_repository.dart';

import '../models/food_shortage_item.dart';
import 'pantry_adapter.dart';

/// Contract for calculating or retrieving ingredient shortages from recipes (`MOD-03`).
abstract interface class RecipeShortageReader {
  /// Analyzes ingredient shortages for a given recipe and serving count.
  ///
  /// Formula:
  /// - Needed = (baseQuantity * servings) / baseServings
  /// - UsableStock = SUM(so_luong_nhap) - SUM(so_luong_xuat) for unexpired batches
  /// - Shortage = max(0, Needed - UsableStock)
  Future<List<FoodShortageItem>> getShortagesForRecipe({
    required String userId,
    required String recipeId,
    required double desiredServings,
  });

  /// Lists available recipes with shortages for quick selection.
  Future<List<Map<String, dynamic>>> getRecipesWithShortages(String userId);
}

/// Supabase implementation connecting to MOD-03 (`cong_thuc`, `nguyen_lieu_cong_thuc`).
class SupabaseRecipeShortageAdapter implements RecipeShortageReader {
  SupabaseRecipeShortageAdapter({
    SupabaseClient? supabase,
    PantryReader? pantryReader,
    RecipeRepository? recipeRepository,
  })  : _customSupabase = supabase,
        _recipeRepository = recipeRepository ?? RecipeRepository(),
        _pantryReader = pantryReader ??
            SupabasePantryAdapter(
              supabase: supabase,
            );

  final SupabaseClient? _customSupabase;
  final RecipeRepository _recipeRepository;
  SupabaseClient get _supabase =>
      _customSupabase ?? ServerClient.instance;
  final PantryReader _pantryReader;

  @override
  Future<List<FoodShortageItem>> getShortagesForRecipe({
    required String userId,
    required String recipeId,
    required double desiredServings,
  }) async {
    // Use the recipe module repository first. This is important for newly
    // created local recipes, which are available in its in-memory store before
    // a realtime/database snapshot is refreshed.
    final localRecipe = await _recipeRepository.getRecipeById(recipeId);
    if (localRecipe != null) {
      final ingredients =
          await _recipeRepository.getRecipeIngredients(recipeId);
      return _calculateShortages(
        userId: userId,
        recipe: localRecipe,
        ingredients: ingredients,
        desiredServings: desiredServings,
      );
    }

    // 1. Fetch recipe row
    final recipeRow = await _supabase
        .from('cong_thuc')
        .select()
        .eq('id', recipeId)
        .maybeSingle();

    if (recipeRow == null) {
      return [];
    }

    final recipeName =
        (recipeRow['ten'] ?? recipeRow['ten_mon']) as String? ?? 'Món ăn';
    final baseServings = (recipeRow['khau_phan'] as num?)?.toDouble() ?? 1.0;
    final scaleFactor = desiredServings / (baseServings > 0 ? baseServings : 1.0);

    // 2. Fetch recipe ingredients
    final ingredientRows = await _supabase
        .from('nguyen_lieu_cong_thuc')
        .select()
        .eq('cong_thuc_id', recipeId);

    final shortages = <FoodShortageItem>[];
    final today = DateTime.now();

    for (final row in (ingredientRows as List)) {
      final ingData = row as Map<String, dynamic>;
      final foodId = ingData['thuc_pham_id']?.toString() ?? ingData['id']?.toString() ?? '';
      final foodName = ingData['ten_thuc_pham'] as String? ?? 'Nguyên liệu';
      final unitId = ingData['don_vi_id']?.toString() ?? '1';
      final unitName = ingData['ky_hieu_don_vi'] as String? ?? 'đơn vị';
      final baseQty = (ingData['so_luong_co_so'] as num?)?.toDouble() ?? 0.0;
      final neededQty = baseQty * scaleFactor;

      if (neededQty <= 0) continue;

      // 3. Query usable pantry stock from MOD-01
      final usableStock = await _pantryReader.getUsableStockForFood(
        userId: userId,
        foodId: foodId,
        referenceDate: today,
      );

      final shortage = neededQty - usableStock;
      // FR-11: Chỉ nhận các nguyên liệu có lượng thiếu lớn hơn 0
      if (shortage > 0) {
        shortages.add(
          FoodShortageItem(
            recipeId: recipeId,
            recipeName: recipeName,
            foodId: foodId,
            foodName: foodName,
            unitId: unitId,
            unitName: unitName,
            shortageQuantity: shortage,
            approvedQuantity: shortage,
            isSelected: true,
          ),
        );
      }
    }

    return shortages;
  }

  @override
  Future<List<Map<String, dynamic>>> getRecipesWithShortages(String userId) async {
    const fallbackRecipes = [
      {'id': 'recipe_pho_bo', 'name': 'Phở bò tái truyền thống', 'servings': 2.0},
      {'id': 'recipe_com_tam', 'name': 'Cơm tấm sườn bì chả', 'servings': 1.0},
      {'id': 'recipe_canh_chua', 'name': 'Canh chua cá lóc', 'servings': 4.0},
    ];

    try {
      // RecipeRepository applies the same author/visibility rules as MOD-03
      // and also sees recipes created in local mode immediately.
      final recipes = await _recipeRepository.getAccessibleRecipes(userId: userId);
      if (recipes.isNotEmpty) {
        return recipes
            .map((recipe) => {
                  'id': recipe.id,
                  'name': recipe.name,
                  'servings': recipe.baseServings,
                })
            .toList();
      }

      if (userId.isEmpty ||
          userId.startsWith('mock_') ||
          userId.startsWith('guest_') ||
          userId == 'test_user_id') {
        return fallbackRecipes;
      }

      dynamic rows;
      try {
        rows = await _supabase
            .from('cong_thuc')
            .select('id, ten, khau_phan, pham_vi_hien_thi')
            .or(
              'loai.eq.SYSTEM,ma_tac_gia.eq.$userId,pham_vi_hien_thi.eq.PUBLIC',
            )
            .limit(50);
      } catch (_) {
        rows = await _supabase
            .from('cong_thuc')
            .select('id, ten, khau_phan')
            .or('loai.eq.SYSTEM,ma_tac_gia.eq.$userId')
            .limit(50);
      }

      if (rows.isEmpty) return fallbackRecipes;

      return rows.map((d) {
        return {
          'id': d['id'],
          'name': d['ten'] ?? 'Món ăn',
          'servings': (d['khau_phan'] as num?)?.toDouble() ?? 1.0,
        };
      }).toList();
    } catch (_) {
      return fallbackRecipes;
    }
  }

  Future<List<FoodShortageItem>> _calculateShortages({
    required String userId,
    required Recipe recipe,
    required List<RecipeIngredient> ingredients,
    required double desiredServings,
  }) async {
    final scaleFactor = desiredServings /
        (recipe.baseServings > 0 ? recipe.baseServings : 1.0);
    final shortages = <FoodShortageItem>[];
    final today = DateTime.now();

    for (final ingredient in ingredients) {
      final neededQty = ingredient.baseQuantity * scaleFactor;
      if (neededQty <= 0) continue;

      double usableStock;
      try {
        usableStock = await _pantryReader.getUsableStockForFood(
          userId: userId,
          foodId: ingredient.foodId,
          referenceDate: today,
        );
      } catch (_) {
        // If pantry is temporarily unavailable, treat stock as zero so the
        // ingredient remains visible and can still be added to shopping.
        usableStock = 0;
      }

      final shortage = neededQty - usableStock;
      if (shortage > 0) {
        shortages.add(
          FoodShortageItem(
            recipeId: recipe.id,
            recipeName: recipe.name,
            foodId: ingredient.foodId,
            foodName: ingredient.foodName,
            unitId: ingredient.unitId,
            unitName: ingredient.unitSymbol,
            shortageQuantity: shortage,
            approvedQuantity: shortage,
            isSelected: true,
          ),
        );
      }
    }
    return shortages;
  }
}
