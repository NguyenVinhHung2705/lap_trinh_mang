import 'models/meal.dart';
import 'models/meal_item.dart';

/// Mock data cho phân hệ MOD-04: Kế hoạch Bữa ăn (Hồ Nguyên Khởi).
/// Dùng deterministic ID (`YYYY-MM-DD_SLOT`) khớp `MealRepository` (`MPL-WF-007`).
class MealPlanMockData {
  const MealPlanMockData._();

  static DateTime get _today => Meal.normalizeLocalDate(DateTime.now());
  static DateTime get _tomorrow => _today.add(const Duration(days: 1));

  static String get _todayBreakfastId =>
      Meal.buildDeterministicId(_today, MealSlot.breakfast);
  static String get _todayLunchId =>
      Meal.buildDeterministicId(_today, MealSlot.lunch);
  static String get _todayDinnerId =>
      Meal.buildDeterministicId(_today, MealSlot.dinner);
  static String get _tomorrowLunchId =>
      Meal.buildDeterministicId(_tomorrow, MealSlot.lunch);

  static List<Meal> initialMealsForUser(String userId) {
    final today = _today;
    final tomorrow = _tomorrow;
    return [
      Meal(
        id: _todayBreakfastId,
        userId: userId,
        mealDate: today,
        slot: MealSlot.breakfast,
        status: MealStatus.completed,
        completedAt: today.add(const Duration(hours: 7, minutes: 30)),
        reminderAt: today.add(const Duration(hours: 7)),
      ),
      Meal(
        id: _todayLunchId,
        userId: userId,
        mealDate: today,
        slot: MealSlot.lunch,
        status: MealStatus.planned,
        reminderAt: today.add(const Duration(hours: 11, minutes: 30)),
      ),
      Meal(
        id: _todayDinnerId,
        userId: userId,
        mealDate: today,
        slot: MealSlot.dinner,
        status: MealStatus.planned,
        reminderAt: today.add(const Duration(hours: 18, minutes: 30)),
      ),
      Meal(
        id: _tomorrowLunchId,
        userId: userId,
        mealDate: tomorrow,
        slot: MealSlot.lunch,
        status: MealStatus.planned,
      ),
    ];
  }

  static Map<String, List<MealItem>> initialMealItemsForSeed() => {
        _todayBreakfastId: [
          MealItem.recipe(
            id: 'item_bf_1',
            mealId: _todayBreakfastId,
            recipeId: 'recipe_pho_bo',
            servings: 2,
            displayName: 'Phở bò tái truyền thống',
          ),
        ],
        _todayLunchId: [
          MealItem.recipe(
            id: 'item_lu_1',
            mealId: _todayLunchId,
            recipeId: 'recipe_com_tam',
            servings: 1,
            displayName: 'Cơm tấm sườn nướng chả trứng',
          ),
        ],
        _todayDinnerId: [
          MealItem.recipe(
            id: 'item_di_1',
            mealId: _todayDinnerId,
            recipeId: 'recipe_canh_chua',
            servings: 4,
            displayName: 'Canh chua cá lóc Nam Bộ',
          ),
          MealItem.recipe(
            id: 'item_di_2',
            mealId: _todayDinnerId,
            recipeId: 'recipe_trung_cuon',
            servings: 2,
            displayName: 'Trứng chiên thịt bằm',
          ),
        ],
        _tomorrowLunchId: [
          MealItem.recipe(
            id: 'item_tml_1',
            mealId: _tomorrowLunchId,
            recipeId: 'recipe_salad_uc_ga',
            servings: 2,
            displayName: 'Salad ức gà áp chảo',
          ),
        ],
      };

  static List<Meal> get initialMeals =>
      initialMealsForUser('mock_user_nguyen_van_dinh');

  static Map<String, List<MealItem>> get initialMealItems =>
      initialMealItemsForSeed();
}
