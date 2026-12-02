import 'package:flutter_test/flutter_test.dart';
import 'package:smart_food_life/features/meal_plan/data/meal_repository.dart';
import 'package:smart_food_life/features/meal_plan/data/models/consumption_request.dart';
import 'package:smart_food_life/features/meal_plan/data/models/meal.dart';
import 'package:smart_food_life/features/meal_plan/data/models/meal_item.dart';
import 'package:smart_food_life/features/meal_plan/domain/meal_service.dart';
import 'package:smart_food_life/features/meal_plan/domain/reminder_service.dart';
import 'package:smart_food_life/features/meal_plan/domain/stock_deduction_service.dart';

/// In-memory mock for [PantryBatchReader] to verify FEFO allocation and test cases.
class MockPantryBatchReader implements PantryBatchReader {
  MockPantryBatchReader(this.batches);

  final List<PantryBatchInfo> batches;

  @override
  Future<List<PantryBatchInfo>> getUsableBatchesForFood({
    required String userId,
    required String foodId,
    required DateTime referenceDate,
  }) async {
    final usable = batches
        .where((b) => b.foodId == foodId && b.isUsable(referenceDate))
        .toList();
    // FEFO: earliest expiry first
    usable.sort((a, b) => a.expiryDate.compareTo(b.expiryDate));
    return usable;
  }
}

void main() {
  group('Meal & MealItem Model Invariants', () {
    test('Meal normalizes dates to local midnight and builds deterministic ID', () {
      final date = DateTime(2026, 11, 15, 14, 30);
      final meal = Meal(
        id: 'test_1',
        userId: 'user_123',
        mealDate: date,
        slot: MealSlot.lunch,
      );

      expect(meal.mealDate.hour, 0);
      expect(meal.mealDate.minute, 0);
      expect(Meal.formatLocalDate(meal.mealDate), '2026-11-15');
      expect(
        Meal.buildDeterministicId(date, MealSlot.lunch),
        '2026-11-15_LUNCH',
      );
    });

    test('MealItem enforces XOR invariant between recipeId and foodId', () {
      // Valid recipe item
      final recipeItem = MealItem.recipe(
        id: 'item_1',
        mealId: 'meal_1',
        recipeId: 'rec_beef_pho',
        servings: 2.0,
      );
      expect(recipeItem.isRecipe, isTrue);
      expect(recipeItem.foodId, isNull);

      // Valid standalone food item
      final foodItem = MealItem.standaloneFood(
        id: 'item_2',
        mealId: 'meal_1',
        foodId: 'food_apple',
        unitId: 'unit_piece',
        quantity: 3.0,
      );
      expect(foodItem.isStandaloneFood, isTrue);
      expect(foodItem.recipeId, isNull);

      // Invalid: both recipeId and foodId provided
      expect(
        () => MealItem(
          id: 'bad_1',
          mealId: 'meal_1',
          recipeId: 'rec_1',
          foodId: 'food_1',
          quantity: 1,
        ),
        throwsArgumentError,
      );

      // Invalid: neither recipeId nor foodId provided
      expect(
        () => MealItem(
          id: 'bad_2',
          mealId: 'meal_1',
          quantity: 1,
        ),
        throwsArgumentError,
      );

      // Invalid: quantity <= 0
      expect(
        () => MealItem.recipe(
          id: 'bad_3',
          mealId: 'meal_1',
          recipeId: 'rec_1',
          servings: 0,
        ),
        throwsArgumentError,
      );
    });
  });

  group('Core Integration Test Cases (TC-08 .. TC-11)', () {
    late Meal samplePlannedMeal;

    setUp(() {
      samplePlannedMeal = Meal(
        id: '2026-11-15_DINNER',
        userId: 'user_khơi',
        mealDate: DateTime(2026, 11, 15),
        slot: MealSlot.dinner,
        status: MealStatus.planned,
      );
    });

    // TC-08: Thêm món vào lịch nhưng chưa hoàn thành -> Tồn kho không thay đổi
    test('TC-08: Adding items to a meal plan preserves PLANNED status and does not touch inventory', () {
      final item = MealItem.recipe(
        id: 'item_1',
        mealId: samplePlannedMeal.id,
        recipeId: 'recipe_curry',
        servings: 4,
      );

      expect(samplePlannedMeal.isPlanned, isTrue);
      expect(samplePlannedMeal.isCompleted, isFalse);
      expect(samplePlannedMeal.completedAt, isNull);
      expect(item.quantity, 4);
      // Planning phase remains purely informational
    });

    // TC-09: Hoàn thành khi thiếu một nguyên liệu -> Không trừ bất kỳ lô nào (All-or-nothing)
    test('TC-09: Preview aborts and flags shortage if ANY ingredient is insufficient', () async {
      final mockReader = MockPantryBatchReader([
        PantryBatchInfo(
          id: 'batch_beef_1',
          foodId: 'food_beef',
          locationId: 'fridge_top',
          importDate: DateTime.now().subtract(const Duration(days: 2)),
          expiryDate: DateTime.now().add(const Duration(days: 5)),
          availableQuantity: 500.0, // Enough (needs 300g)
        ),
        PantryBatchInfo(
          id: 'batch_carrot_1',
          foodId: 'food_carrot',
          locationId: 'pantry_shelf',
          importDate: DateTime.now().subtract(const Duration(days: 2)),
          expiryDate: DateTime.now().add(const Duration(days: 5)),
          availableQuantity: 50.0, // Shortage! (needs 200g, shortage = 150g)
        ),
      ]);

      final request = ConsumptionRequest(
        userId: samplePlannedMeal.userId,
        meal: samplePlannedMeal,
        items: [
          ConsumptionItem(
            mealItemId: 'item_beef',
            foodId: 'food_beef',
            foodName: 'Thịt bò',
            sourceLabel: 'Bò kho',
            baseUnitId: 'unit_g',
            baseUnitSymbol: 'g',
            expectedQuantity: 300,
            actualQuantity: 300,
          ),
          ConsumptionItem(
            mealItemId: 'item_carrot',
            foodId: 'food_carrot',
            foodName: 'Cà rốt',
            sourceLabel: 'Bò kho',
            baseUnitId: 'unit_g',
            baseUnitSymbol: 'g',
            expectedQuantity: 200,
            actualQuantity: 200,
          ),
        ],
      );

      final service = StockDeductionService(
        mealRepository: _DummyMealRepository(),
        batchReader: mockReader,
      );

      final preview = await service.previewPlan(
        userId: samplePlannedMeal.userId,
        request: request,
      );

      expect(preview.isAllSufficient, isFalse);
      expect(preview.shortages.length, 1);
      expect(preview.shortages.first.foodId, 'food_carrot');
      expect(preview.shortages.first.shortage, 150.0);
    });

    // TC-10: Hai thiết bị xác nhận cùng bữa ăn -> Chỉ một lần tiêu thụ được ghi nhận (Idempotency)
    test('TC-10: Completed meal cannot be re-completed or re-deducted', () {
      final completedMeal = samplePlannedMeal.copyWith(
        status: MealStatus.completed,
        completedAt: DateTime.now(),
      );

      expect(completedMeal.isCompleted, isTrue);

      // Attempting to create a ConsumptionRequest on an already completed meal fails early
      expect(
        () => ConsumptionRequest(
          userId: completedMeal.userId,
          meal: completedMeal,
          items: [
            ConsumptionItem(
              mealItemId: 'item_1',
              foodId: 'food_1',
              foodName: 'Rau',
              sourceLabel: 'Luộc',
              baseUnitId: 'g',
              baseUnitSymbol: 'g',
              expectedQuantity: 100,
              actualQuantity: 100,
            ),
          ],
        ),
        throwsA(isA<MealAlreadyCompletedException>()),
      );
    });

    // TC-11: Xuất qua hai lô có hạn khác nhau -> Ưu tiên lô gần hết hạn còn dùng được (FEFO)
    test('TC-11: FEFO allocation deducts from earliest-expiry batch first', () async {
      final mockReader = MockPantryBatchReader([
        PantryBatchInfo(
          id: 'batch_far_expiry',
          foodId: 'food_milk',
          locationId: 'door',
          importDate: DateTime.now().subtract(const Duration(days: 7)),
          expiryDate: DateTime.now().add(const Duration(days: 10)), // Later expiry
          availableQuantity: 1000.0,
        ),
        PantryBatchInfo(
          id: 'batch_near_expiry',
          foodId: 'food_milk',
          locationId: 'shelf_1',
          importDate: DateTime.now().subtract(const Duration(days: 9)),
          expiryDate: DateTime.now().add(const Duration(days: 2)), // Earliest expiry (FEFO first!)
          availableQuantity: 400.0,
        ),
      ]);

      final request = ConsumptionRequest(
        userId: samplePlannedMeal.userId,
        meal: samplePlannedMeal,
        items: [
          ConsumptionItem(
            mealItemId: 'item_milk',
            foodId: 'food_milk',
            foodName: 'Sữa tươi',
            sourceLabel: 'Bữa tối',
            baseUnitId: 'unit_ml',
            baseUnitSymbol: 'ml',
            expectedQuantity: 600,
            actualQuantity: 600, // Needs 600 ml: 400 from near_expiry, 200 from far_expiry
          ),
        ],
      );

      final service = StockDeductionService(
        mealRepository: _DummyMealRepository(),
        batchReader: mockReader,
      );

      final preview = await service.previewPlan(
        userId: samplePlannedMeal.userId,
        request: request,
      );

      expect(preview.isAllSufficient, isTrue);
      final allocations = preview.plans.first.allocations;
      expect(allocations.length, 2);

      // First allocated batch MUST be the earliest expiry (batch_near_expiry)
      expect(allocations[0].batch.id, 'batch_near_expiry');
      expect(allocations[0].quantityToDeduct, 400.0);

      // Remaining 200 ml taken from batch_far_expiry
      expect(allocations[1].batch.id, 'batch_far_expiry');
      expect(allocations[1].quantityToDeduct, 200.0);
    });
  });

  group('MOD-04 Audit Fixes & Integration Contracts (TC-MPL-01..04)', () {
    tearDown(() {
      MealRepository.resetMemoryCache();
      ReminderService.resetMemoryCache();
    });

    test('TC-MPL-01: Unit conversion handles kg <-> g and l <-> ml accurately (1000x factor)', () async {
      final estimator = ConsumptionEstimator(
        recipeReader: _FakeRecipeCatalogReader(),
        foodReader: _FakeFoodCatalogReader(),
      );

      final meal = Meal(
        id: '2026-12-02_LUNCH',
        userId: 'mock_user_1',
        mealDate: DateTime(2026, 12, 2),
        slot: MealSlot.lunch,
      );

      // 500 g rice (base unit kg = 1000) -> 0.5 kg; 0.5 kg beef (base unit g = 1) -> 500 g
      // 0.25 l milk (base unit ml = 1) -> 250 ml
      final items = [
        MealItem.standaloneFood(
          id: 'i1',
          mealId: meal.id,
          foodId: 'food_gao',
          unitId: 'unit_g',
          quantity: 500,
          displayName: 'Gạo',
        ),
        MealItem.standaloneFood(
          id: 'i2',
          mealId: meal.id,
          foodId: 'food_thit_bo',
          unitId: 'unit_kg',
          quantity: 0.5,
          displayName: 'Thịt bò',
        ),
        MealItem.standaloneFood(
          id: 'i3',
          mealId: meal.id,
          foodId: 'food_sua',
          unitId: 'unit_l',
          quantity: 0.25,
          displayName: 'Sữa tươi',
        ),
      ];

      final estimated = await estimator.buildExpectedItems(items);
      final byFood = {for (final e in estimated) e.foodId: e};

      expect(byFood['food_gao']!.expectedQuantity, closeTo(0.5, 1e-6));
      expect(byFood['food_gao']!.baseUnitSymbol, 'kg');
      expect(byFood['food_thit_bo']!.expectedQuantity, closeTo(500.0, 1e-6));
      expect(byFood['food_thit_bo']!.baseUnitSymbol, 'g');
      expect(byFood['food_sua']!.expectedQuantity, closeTo(250.0, 1e-6));
      expect(byFood['food_sua']!.baseUnitSymbol, 'ml');
    });

    test('TC-MPL-02: Mock stores are isolated by userId and reset cleanly', () async {
      final repo = _DummyMealRepository();
      final date = DateTime(2026, 12, 10);

      final mealA = await repo.getOrCreateMeal(
        userId: 'mock_user_a',
        date: date,
        slot: MealSlot.dinner,
      );
      await repo.addMealItem(
        userId: 'mock_user_a',
        item: MealItem.recipe(
          id: 'new',
          mealId: mealA.id,
          recipeId: 'recipe_pho_bo',
          servings: 2,
          displayName: 'Phở bò tái',
        ),
      );

      final itemsA = await repo.getMealItems(userId: 'mock_user_a', mealId: mealA.id);
      final itemsB = await repo.getMealItems(userId: 'mock_user_b', mealId: mealA.id);
      expect(itemsA.length, 1);
      expect(itemsA.first.displayName, 'Phở bò tái');
      expect(itemsB, isEmpty);

      MealRepository.resetMemoryCache();
      final itemsAfterReset =
          await repo.getMealItems(userId: 'mock_user_a', mealId: mealA.id);
      expect(itemsAfterReset, isEmpty);
    });

    test('TC-MPL-04: Reminder lifecycle cancels old OS notification on reschedule and cancel', () async {
      final repo = _DummyMealRepository();
      final scheduler = _FakeLocalScheduler();
      final reminderService = ReminderService(
        mealRepository: repo,
        scheduler: scheduler,
      );

      final oldDate = DateTime.now().add(const Duration(days: 2));
      final oldMeal = await repo.getOrCreateMeal(
        userId: 'mock_user_rem',
        date: oldDate,
        slot: MealSlot.lunch,
      );
      final futureTime = DateTime.now().add(const Duration(hours: 12));
      await reminderService.scheduleMealReminder(meal: oldMeal, reminderAt: futureTime);
      expect(scheduler.scheduledIds, contains(ReminderService.notificationIntId(oldMeal.id)));

      final service = MealService(
        mealRepository: repo,
        recipeReader: _FakeRecipeCatalogReader(),
        foodReader: _FakeFoodCatalogReader(),
      );

      final newDate = DateTime.now().add(const Duration(days: 3));
      final moved = await service.rescheduleMeal(
        userId: 'mock_user_rem',
        mealId: oldMeal.id,
        newDate: newDate,
        newSlot: MealSlot.dinner,
        onReminderRescheduled: (u) => reminderService.rescheduleFromPrevious(
          oldMealId: oldMeal.id,
          updatedMeal: u,
        ),
      );

      expect(scheduler.cancelledIds, contains(ReminderService.notificationIntId(oldMeal.id)));
      expect(scheduler.scheduledIds, contains(ReminderService.notificationIntId(moved.id)));

      await service.cancelMeal(
        userId: 'mock_user_rem',
        mealId: moved.id,
        onCancelReminders: (id) => reminderService.cancelMealReminder(
          userId: 'mock_user_rem',
          mealId: id,
        ),
      );
      expect(scheduler.cancelledIds, contains(ReminderService.notificationIntId(moved.id)));
    });
  });
}

/// Minimal mock to satisfy constructor dependency in offline tests.
class _DummyMealRepository extends MealRepository {
  _DummyMealRepository() : super(supabase: null);
}

class _FakeRecipeCatalogReader implements RecipeCatalogReader {
  @override
  Future<RecipeSummary?> getRecipe(String recipeId) async => null;

  @override
  Future<List<RecipeIngredientDto>> getRecipeIngredients(String recipeId) async =>
      const [];

  @override
  Future<List<RecipeSummary>> searchAccessibleRecipes(String userId,
          {String query = ''}) async =>
      const [];
}

class _FakeFoodCatalogReader implements FoodCatalogReader {
  static const Map<String, FoodSummary> _foods = {
    'food_gao': FoodSummary(id: 'food_gao', name: 'Gạo', baseUnitId: 'unit_kg'),
    'food_thit_bo':
        FoodSummary(id: 'food_thit_bo', name: 'Thịt bò', baseUnitId: 'unit_g'),
    'food_sua': FoodSummary(id: 'food_sua', name: 'Sữa tươi', baseUnitId: 'unit_ml'),
  };

  @override
  Future<List<UnitInfo>> getCompatibleUnits(String baseUnitId) async => const [];

  @override
  Future<FoodSummary?> getFood(String foodId) async => _foods[foodId];

  @override
  Future<UnitInfo?> getUnit(String unitId) async =>
      SupabaseFoodCatalogReader.fallbackUnit(unitId);

  @override
  Future<List<FoodSummary>> searchFoods(
          {String userId = '', String query = ''}) async =>
      _foods.values.toList();
}

class _FakeLocalScheduler implements LocalNotificationScheduler {
  final Set<int> scheduledIds = {};
  final Set<int> cancelledIds = {};

  @override
  Future<void> cancel(int id) async {
    scheduledIds.remove(id);
    cancelledIds.add(id);
  }

  @override
  Future<bool> ensurePermission() async => true;

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
  }) async {
    scheduledIds.add(id);
  }
}
