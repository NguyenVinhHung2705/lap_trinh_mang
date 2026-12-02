import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'meal_mock_data.dart';
import 'models/meal.dart';
import 'models/meal_item.dart';

/// Base exception for meal planning repository operations.
class MealPlanException implements Exception {
  const MealPlanException(this.message);

  final String message;

  @override
  String toString() => 'MealPlanException: $message';
}

/// Thrown when attempting to mutate or cancel a meal that is already completed.
class MealAlreadyCompletedException extends MealPlanException {
  const MealAlreadyCompletedException([
    super.message = 'Không thể chỉnh sửa hoặc hủy bữa ăn đã hoàn thành.',
  ]);
}

/// Thrown when a requested meal or meal item does not exist.
class MealNotFoundException extends MealPlanException {
  const MealNotFoundException([
    super.message = 'Không tìm thấy bữa ăn hoặc món ăn kế hoạch.',
  ]);
}

/// Thrown when moving a meal onto a date/slot that already has an active meal.
class MealSlotConflictException extends MealPlanException {
  const MealSlotConflictException([
    super.message = 'Khung bữa ăn ở ngày đích đã tồn tại kế hoạch khác.',
  ]);
}

/// Supabase (PostgreSQL) data access layer for MOD-04.
///
/// Tables (`SPRINT_FINAL.md` + `supabase/mod04_meal_plan.sql`):
/// - `meals`      (id, user_id, ngay_an, buoi, trang_thai, gio_nhac, hoan_thanh_luc)
/// - `meal_items` (id, meal_id, loai, tham_chieu_id, ten, so_luong, don_vi_id)
class MealRepository {
  MealRepository({SupabaseClient? supabase}) : _customSupabase = supabase;

  final SupabaseClient? _customSupabase;
  SupabaseClient get _db => _customSupabase ?? Supabase.instance.client;

  static const String mealsTable = 'meals';
  static const String itemsTable = 'meal_items';
  static const String rescheduleRpc = 'reschedule_meal_atomic';

  // Isolated per-user in-memory stores for Local/Mock mode only (`MPL-DATA-004`).
  static final Map<String, List<Meal>> _memoryMealsByUser = {};
  static final Map<String, Map<String, List<MealItem>>> _memoryItemsByUser = {};
  static final StreamController<String> _mockUpdates =
      StreamController<String>.broadcast();

  /// Clears all in-memory mock data when switching/signing out accounts (`AUTH-BUG-003`).
  static void resetMemoryCache() {
    _memoryMealsByUser.clear();
    _memoryItemsByUser.clear();
    if (!_mockUpdates.isClosed) {
      _mockUpdates.add('*');
    }
  }

  static bool isMockUser(String userId) {
    return userId.isEmpty ||
        userId.startsWith('mock_') ||
        userId.startsWith('guest_');
  }

  static List<Meal> _mealsForMockUser(String userId) {
    return _memoryMealsByUser.putIfAbsent(
      userId,
      () => List<Meal>.from(MealPlanMockData.initialMealsForUser(userId)),
    );
  }

  static Map<String, List<MealItem>> _itemsForMockUser(String userId) {
    if (!_memoryMealsByUser.containsKey(userId)) {
      _mealsForMockUser(userId);
    }
    return _memoryItemsByUser.putIfAbsent(
      userId,
      () => MealPlanMockData.initialMealItemsForSeed()
          .map((k, v) => MapEntry(k, List<MealItem>.from(v))),
    );
  }

  static void _notifyMockChange(String userId) {
    if (!_mockUpdates.isClosed) {
      _mockUpdates.add(userId);
    }
  }

  // ---------------------------------------------------------------------------
  // Row <-> model mapping
  // ---------------------------------------------------------------------------

  /// Database primary key of a meal row.
  static String rowMealId(String userId, String mealId) => '${userId}_$mealId';

  /// Converts a database row id back to the app-level meal id.
  static String appMealId(String userId, String rowId) {
    final prefix = '${userId}_';
    return rowId.startsWith(prefix) ? rowId.substring(prefix.length) : rowId;
  }

  static Map<String, Object?> mealToRow(Meal meal) {
    return {
      'id': rowMealId(meal.userId, meal.id),
      'user_id': meal.userId,
      'ngay_an': Meal.formatLocalDate(meal.mealDate),
      'buoi': meal.slot.value,
      'trang_thai': meal.status.value,
      'gio_nhac': meal.reminderAt?.toUtc().toIso8601String(),
      'hoan_thanh_luc': meal.completedAt?.toUtc().toIso8601String(),
    };
  }

  static Meal mealFromRow(Map<String, dynamic> row) {
    final userId = row['user_id'] as String;
    return Meal.fromMap(
      {
        'ma_tai_khoan': userId,
        'ngay_an': row['ngay_an'],
        'khung_bua': row['buoi'],
        'trang_thai': row['trang_thai'],
        'gio_nhac': _toLocal(row['gio_nhac']),
        'hoan_thanh_luc': _toLocal(row['hoan_thanh_luc']),
      },
      id: appMealId(userId, row['id'] as String),
    );
  }

  static Map<String, Object?> itemToRow(String userId, MealItem item) {
    return {
      'id': item.id,
      'meal_id': rowMealId(userId, item.mealId),
      'loai': item.isRecipe ? 'RECIPE' : 'FOOD',
      'tham_chieu_id': item.isRecipe ? item.recipeId : item.foodId,
      'ten': (item.displayName != null && item.displayName!.trim().isNotEmpty)
          ? item.displayName!.trim()
          : ((item.isRecipe ? item.recipeId : item.foodId) ?? 'Món ăn'),
      'so_luong': item.quantity,
      'don_vi_id': item.unitId,
    };
  }

  static MealItem itemFromRow(String userId, Map<String, dynamic> row) {
    final isRecipe = (row['loai'] as String?)?.toUpperCase() == 'RECIPE';
    final refId = row['tham_chieu_id'] as String?;
    final rawTen = (row['ten'] as String?)?.trim();
    final rawUnitId = row['don_vi_id'] as String?;
    return MealItem.fromMap(
      {
        'ma_bua_an': appMealId(userId, row['meal_id'] as String),
        'ma_cong_thuc': isRecipe ? refId : null,
        'ma_thuc_pham': isRecipe ? null : refId,
        'ma_don_vi': isRecipe ? null : rawUnitId,
        'so_luong': (row['so_luong'] as num?) ?? 1,
        if (rawTen != null && rawTen.isNotEmpty) 'ten': rawTen,
        if (!isRecipe && rawUnitId != null)
          'ky_hieu_don_vi': _unitSymbolFromId(rawUnitId),
      },
      id: row['id'] as String,
    );
  }

  static String _unitSymbolFromId(String raw) {
    return switch (raw.trim().toLowerCase()) {
      'unit_g' => 'g',
      'unit_kg' => 'kg',
      'unit_mg' => 'mg',
      'unit_ml' => 'ml',
      'unit_l' => 'l',
      'unit_qua' => 'quả',
      'unit_goi' => 'gói',
      'unit_hop' => 'hộp',
      'unit_chail' || 'unit_chai' => 'chai',
      _ => raw.trim(),
    };
  }

  static DateTime? _toLocal(Object? raw) {
    if (raw == null) return null;
    if (raw is DateTime) return raw.toLocal();
    if (raw is String) return DateTime.parse(raw).toLocal();
    return null;
  }

  // ---------------------------------------------------------------------------
  // READ
  // ---------------------------------------------------------------------------

  /// Queries meals for [userId] within [startDate]..[endDate] (inclusive).
  Future<List<Meal>> getMealsInRange({
    required String userId,
    required DateTime startDate,
    required DateTime endDate,
    bool includeCancelled = false,
  }) async {
    if (isMockUser(userId)) {
      return _filterMemoryMeals(userId, startDate, endDate, includeCancelled);
    }

    try {
      final rows = await _db
          .from(mealsTable)
          .select()
          .eq('user_id', userId)
          .gte('ngay_an', Meal.formatLocalDate(startDate))
          .lte('ngay_an', Meal.formatLocalDate(endDate))
          .order('ngay_an');

      final meals = rows.map<Meal>(mealFromRow).toList();
      return includeCancelled
          ? meals
          : meals.where((m) => !m.isCancelled).toList();
    } on PostgrestException catch (e) {
      throw MealPlanException('Không tải được lịch bữa ăn: ${e.message}');
    }
  }

  /// Streams meals for [userId] within [startDate]..[endDate].
  Stream<List<Meal>> watchMealsInRange({
    required String userId,
    required DateTime startDate,
    required DateTime endDate,
    bool includeCancelled = false,
  }) {
    if (isMockUser(userId)) {
      return _watchMockMeals(userId, startDate, endDate, includeCancelled);
    }

    final startKey = Meal.formatLocalDate(startDate);
    final endKey = Meal.formatLocalDate(endDate);

    return _db
        .from(mealsTable)
        .stream(primaryKey: ['id'])
        .eq('user_id', userId)
        .map((rows) {
          final meals = rows
              .where((r) {
                final key = (r['ngay_an'] as String? ?? '');
                return key.compareTo(startKey) >= 0 &&
                    key.compareTo(endKey) <= 0;
              })
              .map<Meal>(mealFromRow)
              .toList()
            ..sort((a, b) => a.mealDate.compareTo(b.mealDate));
          return includeCancelled
              ? meals
              : meals.where((m) => !m.isCancelled).toList();
        });
  }

  Stream<List<Meal>> _watchMockMeals(
    String userId,
    DateTime startDate,
    DateTime endDate,
    bool includeCancelled,
  ) async* {
    yield _filterMemoryMeals(userId, startDate, endDate, includeCancelled);
    await for (final changedUid in _mockUpdates.stream) {
      if (changedUid == '*' || changedUid == userId) {
        yield _filterMemoryMeals(userId, startDate, endDate, includeCancelled);
      }
    }
  }

  List<Meal> _filterMemoryMeals(
    String userId,
    DateTime startDate,
    DateTime endDate,
    bool includeCancelled,
  ) {
    final startKey = Meal.formatLocalDate(startDate);
    final endKey = Meal.formatLocalDate(endDate);

    return _mealsForMockUser(userId).where((m) {
      if (!includeCancelled && m.isCancelled) return false;
      final mealKey = Meal.formatLocalDate(m.mealDate);
      return mealKey.compareTo(startKey) >= 0 &&
          mealKey.compareTo(endKey) <= 0;
    }).toList();
  }

  Meal? _memoryMeal(String userId, String mealId) => _mealsForMockUser(userId)
      .cast<Meal?>()
      .firstWhere((m) => m?.id == mealId, orElse: () => null);

  Future<Meal?> _fetchMeal(String userId, String mealId) async {
    final row = await _db
        .from(mealsTable)
        .select()
        .eq('id', rowMealId(userId, mealId))
        .maybeSingle();
    return row == null ? null : mealFromRow(row);
  }

  /// Fetches a single meal by [mealId], or returns `null` if not found.
  Future<Meal?> getMealById({
    required String userId,
    required String mealId,
  }) async {
    if (isMockUser(userId)) return _memoryMeal(userId, mealId);

    try {
      return await _fetchMeal(userId, mealId);
    } on PostgrestException catch (e) {
      throw MealPlanException('Không đọc được bữa ăn: ${e.message}');
    }
  }

  /// Finds the meal for `(userId, date, slot)` or creates a new PLANNED one (MOD-04-02).
  Future<Meal> getOrCreateMeal({
    required String userId,
    required DateTime date,
    required MealSlot slot,
  }) async {
    final normalizedDate = Meal.normalizeLocalDate(date);
    final mealId = Meal.buildDeterministicId(normalizedDate, slot);

    if (isMockUser(userId)) {
      return _memoryGetOrCreate(userId, mealId, normalizedDate, slot);
    }

    try {
      final existing = await _fetchMeal(userId, mealId);
      if (existing != null && !existing.isCancelled) return existing;

      final newMeal = Meal(
        id: mealId,
        userId: userId,
        mealDate: normalizedDate,
        slot: slot,
        status: MealStatus.planned,
      );
      await _db.from(mealsTable).upsert(mealToRow(newMeal));
      return newMeal;
    } on PostgrestException catch (e) {
      throw MealPlanException('Không tạo được bữa ăn: ${e.message}');
    }
  }

  Meal _memoryGetOrCreate(
    String userId,
    String mealId,
    DateTime normalizedDate,
    MealSlot slot,
  ) {
    final meals = _mealsForMockUser(userId);
    final existingIdx = meals.indexWhere((m) => m.id == mealId);
    if (existingIdx != -1 && !meals[existingIdx].isCancelled) {
      return meals[existingIdx];
    }
    final newMeal = Meal(
      id: mealId,
      userId: userId,
      mealDate: normalizedDate,
      slot: slot,
      status: MealStatus.planned,
    );
    if (existingIdx != -1) {
      meals[existingIdx] = newMeal;
    } else {
      meals.add(newMeal);
    }
    _notifyMockChange(userId);
    return newMeal;
  }

  /// Reads all items in a meal (`meal_items`).
  Future<List<MealItem>> getMealItems({
    required String userId,
    required String mealId,
  }) async {
    if (isMockUser(userId)) {
      return List<MealItem>.from(_itemsForMockUser(userId)[mealId] ?? const []);
    }

    try {
      final rows = await _db
          .from(itemsTable)
          .select()
          .eq('meal_id', rowMealId(userId, mealId))
          .order('created_at');
      return rows.map<MealItem>((r) => itemFromRow(userId, r)).toList();
    } on PostgrestException catch (e) {
      throw MealPlanException('Không đọc được danh sách món: ${e.message}');
    }
  }

  /// Streams items belonging to [mealId].
  Stream<List<MealItem>> watchMealItems({
    required String userId,
    required String mealId,
  }) {
    if (isMockUser(userId)) {
      return _watchMockMealItems(userId, mealId);
    }

    return _db
        .from(itemsTable)
        .stream(primaryKey: ['id'])
        .eq('meal_id', rowMealId(userId, mealId))
        .map((rows) =>
            rows.map<MealItem>((r) => itemFromRow(userId, r)).toList());
  }

  Stream<List<MealItem>> _watchMockMealItems(
    String userId,
    String mealId,
  ) async* {
    yield List<MealItem>.from(_itemsForMockUser(userId)[mealId] ?? const []);
    await for (final changedUid in _mockUpdates.stream) {
      if (changedUid == '*' || changedUid == userId) {
        yield List<MealItem>.from(_itemsForMockUser(userId)[mealId] ?? const []);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // WRITE — none of these touch pantry stock (business invariant).
  // ---------------------------------------------------------------------------

  Future<Meal> _requirePlannedMeal(String userId, String mealId) async {
    final meal = await _fetchMeal(userId, mealId);
    if (meal == null) throw const MealNotFoundException();
    if (meal.isCompleted) throw const MealAlreadyCompletedException();
    if (meal.isCancelled) {
      throw const MealPlanException('Bữa ăn đã bị hủy, không thể thao tác.');
    }
    return meal;
  }

  /// Adds a recipe or standalone food item to a PLANNED meal (`MOD-04-03`, `MOD-04-04`).
  Future<MealItem> addMealItem({
    required String userId,
    required MealItem item,
  }) async {
    final itemId = item.id == 'new' || item.id.isEmpty
        ? 'item_${DateTime.now().microsecondsSinceEpoch}'
        : item.id;
    final persistedItem = item.copyWith(id: itemId);

    if (isMockUser(userId)) {
      _itemsForMockUser(userId)
          .putIfAbsent(item.mealId, () => [])
          .add(persistedItem);
      _notifyMockChange(userId);
      return persistedItem;
    }

    try {
      await _requirePlannedMeal(userId, item.mealId);
      await _db.from(itemsTable).insert(itemToRow(userId, persistedItem));
      return persistedItem;
    } on MealPlanException {
      rethrow;
    } on PostgrestException catch (e) {
      throw MealPlanException('Không lưu được món vào kế hoạch: ${e.message}');
    }
  }

  /// Updates quantity/servings of an item in a PLANNED meal (`MOD-04-05`).
  Future<void> updateMealItemQuantity({
    required String userId,
    required String mealId,
    required String itemId,
    required double quantity,
  }) async {
    if (quantity <= 0 || quantity.isNaN || quantity.isInfinite) {
      throw ArgumentError.value(quantity, 'quantity', 'Quantity must be > 0');
    }

    if (isMockUser(userId)) {
      final items = _itemsForMockUser(userId)[mealId] ?? [];
      final idx = items.indexWhere((i) => i.id == itemId);
      if (idx == -1) throw const MealNotFoundException();
      items[idx] = items[idx].copyWith(quantity: quantity);
      _notifyMockChange(userId);
      return;
    }

    try {
      await _requirePlannedMeal(userId, mealId);
      await _db
          .from(itemsTable)
          .update({'so_luong': quantity})
          .eq('id', itemId)
          .eq('meal_id', rowMealId(userId, mealId));
    } on MealPlanException {
      rethrow;
    } on PostgrestException catch (e) {
      throw MealPlanException('Không cập nhật được số lượng: ${e.message}');
    }
  }

  /// Removes a single item from a PLANNED meal (`MOD-04-05`).
  Future<void> removeMealItem({
    required String userId,
    required String mealId,
    required String itemId,
  }) async {
    if (isMockUser(userId)) {
      _itemsForMockUser(userId)[mealId]?.removeWhere((i) => i.id == itemId);
      _notifyMockChange(userId);
      return;
    }

    try {
      await _requirePlannedMeal(userId, mealId);
      await _db
          .from(itemsTable)
          .delete()
          .eq('id', itemId)
          .eq('meal_id', rowMealId(userId, mealId));
    } on MealPlanException {
      rethrow;
    } on PostgrestException catch (e) {
      throw MealPlanException('Không xóa được món khỏi kế hoạch: ${e.message}');
    }
  }

  /// Moves a PLANNED meal and its items atomically to `(newDate, newSlot)` (`MOD-04-05`).
  Future<Meal> rescheduleMeal({
    required String userId,
    required String mealId,
    required DateTime newDate,
    required MealSlot newSlot,
  }) async {
    final normalizedDate = Meal.normalizeLocalDate(newDate);
    final targetId = Meal.buildDeterministicId(normalizedDate, newSlot);
    if (targetId == mealId) {
      final current = await getMealById(userId: userId, mealId: mealId);
      if (current == null) throw const MealNotFoundException();
      return current;
    }

    if (isMockUser(userId)) {
      final meals = _mealsForMockUser(userId);
      final sIdx = meals.indexWhere((m) => m.id == mealId);
      if (sIdx == -1) throw const MealNotFoundException();
      final source = meals[sIdx];
      if (source.isCompleted) throw const MealAlreadyCompletedException();
      if (source.isCancelled) {
        throw const MealPlanException('Bữa ăn đã bị hủy, không thể dời lịch.');
      }
      final tIdx = meals.indexWhere((m) => m.id == targetId);
      if (tIdx != -1 && !meals[tIdx].isCancelled) {
        throw const MealSlotConflictException();
      }
      if (tIdx != -1) meals.removeAt(tIdx);

      final movedMeal =
          source.copyWith(id: targetId, mealDate: normalizedDate, slot: newSlot);
      final currentSIdx = meals.indexWhere((m) => m.id == mealId);
      meals[currentSIdx] = movedMeal;

      final itemMap = _itemsForMockUser(userId);
      final items = itemMap.remove(mealId) ?? [];
      itemMap[targetId] =
          items.map((i) => i.copyWith(mealId: targetId)).toList();
      _notifyMockChange(userId);
      return movedMeal;
    }

    try {
      final raw = await _db.rpc(rescheduleRpc, params: {
        'p_user_id': userId,
        'p_old_meal_id': rowMealId(userId, mealId),
        'p_new_meal_id': rowMealId(userId, targetId),
        'p_new_date': Meal.formatLocalDate(normalizedDate),
        'p_new_slot': newSlot.value,
      });
      if (raw is Map<String, dynamic>) {
        return mealFromRow(raw);
      }
      final fetched = await _fetchMeal(userId, targetId);
      if (fetched == null) throw const MealNotFoundException();
      return fetched;
    } on PostgrestException catch (e) {
      if (e.message.contains('MEAL_NOT_FOUND')) {
        throw const MealNotFoundException();
      }
      if (e.message.contains('MEAL_ALREADY_COMPLETED')) {
        throw const MealAlreadyCompletedException();
      }
      if (e.message.contains('MEAL_CANCELLED')) {
        throw const MealPlanException('Bữa ăn đã bị hủy, không thể thao tác.');
      }
      if (e.message.contains('MEAL_SLOT_CONFLICT')) {
        throw const MealSlotConflictException();
      }
      if (e.code == 'PGRST202' || e.code == '42883') {
        throw const MealPlanException(
          'Chưa cài hàm reschedule_meal_atomic trên Supabase. '
          'Hãy chạy lại supabase/mod04_meal_plan.sql.',
        );
      }
      throw MealPlanException('Lỗi khi dời bữa ăn: ${e.message}');
    }
  }

  /// Marks a PLANNED meal as CANCELLED (`MOD-04-05`). Does not affect stock.
  Future<void> cancelMeal({
    required String userId,
    required String mealId,
  }) async {
    if (isMockUser(userId)) {
      final meals = _mealsForMockUser(userId);
      final idx = meals.indexWhere((m) => m.id == mealId);
      if (idx == -1) throw const MealNotFoundException();
      if (meals[idx].isCompleted) throw const MealAlreadyCompletedException();
      meals[idx] =
          meals[idx].copyWith(status: MealStatus.cancelled, clearReminderAt: true);
      _notifyMockChange(userId);
      return;
    }

    try {
      await _requirePlannedMeal(userId, mealId);
      await _db.from(mealsTable).update({
        'trang_thai': MealStatus.cancelled.value,
        'gio_nhac': null,
      }).eq('id', rowMealId(userId, mealId)).eq('user_id', userId);
    } on MealPlanException {
      rethrow;
    } on PostgrestException catch (e) {
      throw MealPlanException('Không hủy được bữa ăn: ${e.message}');
    }
  }

  /// Marks a meal as completed (used in Local/Mock mode; real users use `complete_meal_fefo`).
  Future<Meal> markMealCompleted({
    required String userId,
    required String mealId,
    required DateTime completedAt,
  }) async {
    if (isMockUser(userId)) {
      final meals = _mealsForMockUser(userId);
      final idx = meals.indexWhere((m) => m.id == mealId);
      if (idx == -1) throw const MealNotFoundException();
      meals[idx] = meals[idx].copyWith(
        status: MealStatus.completed,
        completedAt: completedAt,
        clearReminderAt: true,
      );
      _notifyMockChange(userId);
      return meals[idx];
    }

    try {
      await _db.from(mealsTable).update({
        'trang_thai': MealStatus.completed.value,
        'hoan_thanh_luc': completedAt.toUtc().toIso8601String(),
        'gio_nhac': null,
      }).eq('id', rowMealId(userId, mealId)).eq('user_id', userId);
      final updated = await _fetchMeal(userId, mealId);
      if (updated == null) throw const MealNotFoundException();
      return updated;
    } on PostgrestException catch (e) {
      throw MealPlanException('Không cập nhật được trạng thái bữa ăn: ${e.message}');
    }
  }

  /// Sets or clears `gio_nhac` on a PLANNED meal (`MOD-04-06`).
  Future<void> updateMealReminder({
    required String userId,
    required String mealId,
    DateTime? reminderAt,
  }) async {
    if (isMockUser(userId)) {
      final meals = _mealsForMockUser(userId);
      final idx = meals.indexWhere((m) => m.id == mealId);
      if (idx == -1) throw const MealNotFoundException();
      if (meals[idx].isCompleted) throw const MealAlreadyCompletedException();
      meals[idx] = reminderAt == null
          ? meals[idx].copyWith(clearReminderAt: true)
          : meals[idx].copyWith(reminderAt: reminderAt);
      _notifyMockChange(userId);
      return;
    }

    try {
      await _requirePlannedMeal(userId, mealId);
      await _db.from(mealsTable).update({
        'gio_nhac': reminderAt?.toUtc().toIso8601String(),
      }).eq('id', rowMealId(userId, mealId)).eq('user_id', userId);
    } on MealPlanException {
      rethrow;
    } on PostgrestException catch (e) {
      throw MealPlanException('Không cập nhật được giờ nhắc: ${e.message}');
    }
  }
}
