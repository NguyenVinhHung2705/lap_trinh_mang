
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:firebase_core/firebase_core.dart';

import 'firebase_options.dart';

import 'features/home/presentation/screens/home_dashboard_screen.dart';
import 'features/pantry/pantry_module.dart';
import 'features/shopping/shopping_module.dart';
import 'features/recipe/recipe_module.dart';
import 'features/meal_plan/meal_plan_module.dart';
import 'features/auth/presentation/providers/auth_providers.dart';
import 'features/auth/presentation/screens/sign_in_screen.dart';
import 'shared/theme/app_colors.dart';

import 'shared/network/server_client.dart';
import 'shared/network/server_console_dialog.dart';

final GlobalKey<NavigatorState> _appNavigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  await ServerClient.initialize();

  runApp(const ProviderScope(child: SmartFoodLifeApp()));
}

class SmartFoodLifeApp extends ConsumerWidget {
  const SmartFoodLifeApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLocalMode = ref.watch(isLocalModeProvider);
    final authState = ref.watch(authStateProvider);

    return MaterialApp(
      navigatorKey: _appNavigatorKey,
      title: 'Smart Food Life',
      debugShowCheckedModeBanner: false,
      builder: (context, child) {
        if (child == null) return const SizedBox.shrink();
        return _ResponsiveServerShell(
          navigatorKey: _appNavigatorKey,
          child: child,
        );
      },
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
        ),
        scaffoldBackgroundColor: AppColors.background,
        useMaterial3: true,
      ),
      home: isLocalMode
          ? const MainNavigationShell()
          : authState.when(
              data: (user) {
                if (user != null) {
                  return const MainNavigationShell();
                }
                return const SignInScreen();
              },
              loading: () => const Scaffold(
                backgroundColor: AppColors.background,
                body: Center(
                  child: CircularProgressIndicator(color: AppColors.primary),
                ),
              ),
              error: (_, __) => const SignInScreen(),
            ),
    );
  }
}

class MainNavigationShell extends StatefulWidget {
  const MainNavigationShell({super.key});

  @override
  State<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends State<MainNavigationShell> {
  int _currentIndex = 0; // Mặc định mở Trang chủ (Dashboard)

  void _onNavigateTab(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  late final List<Widget> _screens = [
    // 0. Trang chủ (Dashboard tổng quan)
    HomeDashboardScreen(onNavigateTab: _onNavigateTab),

    // 1. Kho thực phẩm (MOD-01)
    PantryModule.buildHomeScreen(),

    // 2. Mua sắm (MOD-02)
    ShoppingModule.buildShoppingScreen(),

    // 3. Công thức nấu ăn (MOD-03)
    RecipeModule.buildRecipeListScreen(),

    // 4. Kế hoạch bữa ăn (MOD-04)
    MealPlanModule.buildCalendarScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: _screens,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        selectedItemColor: AppColors.primary,
        unselectedItemColor: AppColors.textSecondary,
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: 'Trang chủ',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.kitchen_outlined),
            activeIcon: Icon(Icons.kitchen),
            label: 'Kho',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.shopping_cart_outlined),
            activeIcon: Icon(Icons.shopping_cart),
            label: 'Mua sắm',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.menu_book_outlined),
            activeIcon: Icon(Icons.menu_book),
            label: 'Công thức',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.calendar_month_outlined),
            activeIcon: Icon(Icons.calendar_month),
            label: 'Kế hoạch',
          ),
        ],
      ),
    );
  }
}

class _ResponsiveServerShell extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  const _ResponsiveServerShell({
    required this.navigatorKey,
    required this.child,
  });

  @override
  State<_ResponsiveServerShell> createState() => _ResponsiveServerShellState();
}

class _ResponsiveServerShellState extends State<_ResponsiveServerShell> {
  bool _showSplitPanel = true;

  Widget _buildPillOverlay({required VoidCallback onTap}) {
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 10,
          bottom: 66,
          child: SafeArea(
            child: ServerStatusPill(onTap: onTap),
          ),
        ),
      ],
    );
  }

  Widget _buildPhoneBezel(Widget inner) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 430),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.12),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: inner,
      ),
    );
  }

  void _openDialog() {
    final navContext = widget.navigatorKey.currentContext;
    if (navContext != null) {
      ServerConsoleDialog.show(navContext);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb) {
      return _buildPillOverlay(onTap: _openDialog);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth <= 500) {
          return _buildPillOverlay(onTap: _openDialog);
        }

        if (constraints.maxWidth >= 900 && _showSplitPanel) {
          return ColoredBox(
            color: const Color(0xFFEAEFEA),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1160),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: 430,
                        child: _buildPhoneBezel(widget.child),
                      ),
                      const SizedBox(width: 24),
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 700),
                          child: ServerLiveSplitPanel(
                            onCollapse: () {
                              setState(() => _showSplitPanel = false);
                            },
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        final onTap = constraints.maxWidth >= 900
            ? () => setState(() => _showSplitPanel = true)
            : _openDialog;

        return ColoredBox(
          color: const Color(0xFFEAEFEA),
          child: Center(
            child: _buildPhoneBezel(_buildPillOverlay(onTap: onTap)),
          ),
        );
      },
    );
  }
}
