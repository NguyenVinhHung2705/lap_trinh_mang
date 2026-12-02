import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../meal_plan/presentation/providers/meal_calendar_provider.dart';
import '../../../meal_plan/presentation/providers/meal_detail_provider.dart';
import '../../../pantry/data/pantry_repository.dart';
import '../../../pantry/presentation/providers/pantry_providers.dart';
import '../../../recipe/presentation/providers/recipe_detail_provider.dart';
import '../../../recipe/presentation/providers/recipe_list_provider.dart';
import '../../../shopping/presentation/providers/shopping_providers.dart';
import 'auth_providers.dart';

/// Signs out the active account and clears user-specific Riverpod state.
///
/// Module-owned repositories should expose `resetMemoryCache()` as described
/// in `AUDIT_REPORTS/09_TEAM_INTEGRATION_CONTRACTS.md`. Pantry currently has
/// the equivalent `resetMockState()`; Shopping, Recipe, and Meal reset methods
/// should be called here after their owners add them. MOD-05 must not add those
/// APIs inside files owned by the other modules.
Future<void> signOutAndResetSession(WidgetRef ref) async {
  await ref.read(authRepositoryProvider).signOut();

  // Leave Local Mode too, so the app returns to the sign-in screen.
  ref.read(isLocalModeProvider.notifier).state = false;

  // Clear mock pantry data and replace repository instances that hold local
  // state. The three other resetMemoryCache() APIs are pending their owners.
  PantryRepository.resetMockState();
  ref.invalidate(pantryRepositoryProvider);
  ref.invalidate(shoppingRepositoryProvider);
  ref.invalidate(recipeRepositoryProvider);
  ref.invalidate(mealRepositoryProvider);

  // Clear filters and view state that can otherwise survive the account change.
  ref.invalidate(selectedCategoryFilterProvider);
  ref.invalidate(selectedExpiryFilterProvider);
  ref.invalidate(pantrySearchQueryProvider);
  ref.invalidate(customFoodCategoriesProvider);
  ref.invalidate(recipeSearchQueryProvider);
  ref.invalidate(recipeSourceFilterProvider);
  ref.invalidate(recipeSavedOnlyFilterProvider);
  ref.invalidate(mealCalendarControllerProvider);
  ref.invalidate(targetServingsProvider);
  ref.invalidate(mealDetailProvider);
  ref.invalidate(mealItemsProvider);
  ref.invalidate(authStateProvider);
}
