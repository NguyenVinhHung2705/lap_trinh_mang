import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/theme/app_colors.dart';
import '../../../meal_plan/meal_plan_module.dart';
import '../../../pantry/pantry_module.dart';
import '../../../recipe/recipe_module.dart';
import '../../../shopping/shopping_module.dart';
import 'home_dashboard_screen.dart';
import '../../../auth/presentation/providers/auth_providers.dart';
import '../../../auth/presentation/screens/account_management_screen.dart';

/// Authenticated application shell. Profile is opened from this shell and is
/// therefore not used as the post-registration root screen.
class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  int _currentIndex = 0;

  void _onNavigateTab(int index) {
    setState(() => _currentIndex = index);
  }

  List<Widget> _screens(bool isAdmin) => [
    HomeDashboardScreen(onNavigateTab: _onNavigateTab),
    PantryModule.buildHomeScreen(),
    ShoppingModule.buildShoppingScreen(),
    RecipeModule.buildRecipeListScreen(),
    MealPlanModule.buildCalendarScreen(),
    if (isAdmin) const AccountManagementScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileProvider(ref.watch(currentUserIdProvider))).value;
    final isAdmin = profile?.isSystemAdmin == true;
    final screens = _screens(isAdmin);
    if (_currentIndex >= screens.length) _currentIndex = 0;
    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: screens),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) => setState(() => _currentIndex = index),
        selectedItemColor: AppColors.primary,
        unselectedItemColor: AppColors.textSecondary,
        type: BottomNavigationBarType.fixed,
        items: [
          const BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: 'Trang chủ',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.kitchen_outlined),
            activeIcon: Icon(Icons.kitchen),
            label: 'Kho',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.shopping_cart_outlined),
            activeIcon: Icon(Icons.shopping_cart),
            label: 'Mua sắm',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.menu_book_outlined),
            activeIcon: Icon(Icons.menu_book),
            label: 'Công thức',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.calendar_month_outlined),
            activeIcon: Icon(Icons.calendar_month),
            label: 'Kế hoạch',
          ),
          if (isAdmin) const BottomNavigationBarItem(
            icon: Icon(Icons.manage_accounts_outlined),
            activeIcon: Icon(Icons.manage_accounts),
            label: 'Tài khoản',
          ),
        ],
      ),
    );
  }
}
