import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/services/analytics_service.dart';
import 'package:kharch_mate/router/app_routes.dart';
import 'package:kharch_mate/ui/budget/presentation/budget_screen.dart';
import 'package:kharch_mate/ui/categories/presentation/add_category_screen.dart';
import 'package:kharch_mate/ui/categories/presentation/categories_screen.dart';
import 'package:kharch_mate/ui/dashboard/presentation/dashboard_screen.dart';
import 'package:kharch_mate/ui/onboarding/presentation/app_tutorial_screen.dart';
import 'package:kharch_mate/ui/onboarding/presentation/user_name_screen.dart';
import 'package:kharch_mate/ui/onboarding/presentation/welcome_screen.dart';
import 'package:kharch_mate/ui/recurring/presentation/recurring_transactions_screen.dart';
import 'package:kharch_mate/ui/settings/presentation/help_support_screen.dart';
import 'package:kharch_mate/ui/settings/presentation/privacy_policy_screen.dart';
import 'package:kharch_mate/ui/settings/presentation/settings_screen.dart';
import 'package:kharch_mate/ui/settings/presentation/terms_screen.dart';
import 'package:kharch_mate/ui/settings/presentation/user_profile_screen.dart';
import 'package:kharch_mate/ui/splash/presentation/splash_screen.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/ui/transaction/presentation/add_transaction_screen.dart';
import 'package:kharch_mate/ui/transaction/presentation/transaction_details_screen.dart';
import 'package:kharch_mate/ui/reports/presentation/reports_screen.dart';
import 'package:kharch_mate/ui/transaction/presentation/transactions_screen.dart';

final rootNavigatorKey = GlobalKey<NavigatorState>();
String? pendingRedirectLocation;

/// Route observer tracking active navigation states to protect critical user flows
/// (such as logging a transaction, editing categories, or onboarding) from ad interruptions.
class AppRouteObserver extends NavigatorObserver {
  static String? currentRouteName;

  static final Set<String> _suppressedRoutes = {
    AppRoutes.addTransaction.name,
    AppRoutes.addCategory.name,
    AppRoutes.welcome.name,
    AppRoutes.userName.name,
    AppRoutes.appTutorial.name,
    AppRoutes.splash.name,
  };

  /// Returns `true` if the currently visible screen is safe to display an App Open ad.
  static bool get isCurrentRouteSafeForAds {
    if (currentRouteName == null) return true;
    return !_suppressedRoutes.contains(currentRouteName);
  }

  void _logScreen(Route<dynamic> route) {
    final name = route.settings.name;
    if (name != null && name.isNotEmpty) {
      if (serviceLocator.isRegistered<AnalyticsService>()) {
        serviceLocator<AnalyticsService>().logScreenView(screenName: name);
      }
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (route.settings.name != null) {
      currentRouteName = route.settings.name;
      _logScreen(route);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (previousRoute?.settings.name != null) {
      currentRouteName = previousRoute?.settings.name;
      _logScreen(previousRoute!);
    }
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (newRoute?.settings.name != null) {
      currentRouteName = newRoute?.settings.name;
      _logScreen(newRoute!);
    }
  }
}

class AppRouter {
  static final _rootTabNavigatorKey = GlobalKey<NavigatorState>();
  static final AppRouteObserver routeObserver = AppRouteObserver();

  static final GoRouter _router = GoRouter(
    initialLocation: AppRoutes.splash.path,
    debugLogDiagnostics: true,
    navigatorKey: rootNavigatorKey,
    observers: [routeObserver],
    routes: [
      GoRoute(
        name: AppRoutes.splash.name,
        path: AppRoutes.splash.path,
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        name: AppRoutes.welcome.name,
        path: AppRoutes.welcome.path,
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        name: AppRoutes.userName.name,
        path: AppRoutes.userName.path,
        builder: (context, state) => const UserNameScreen(),
      ),
      GoRoute(
        name: AppRoutes.appTutorial.name,
        path: AppRoutes.appTutorial.path,
        builder: (context, state) {
          bool isFromSettings = false;
          int initialIndex = 0;
          if (state.extra is bool) {
            isFromSettings = state.extra as bool;
          } else if (state.extra is Map<String, dynamic>) {
            final map = state.extra as Map<String, dynamic>;
            isFromSettings = (map['isFromSettings'] as bool?) ?? false;
            initialIndex = (map['initialIndex'] as int?) ?? 0;
          }
          return AppTutorialScreen(
            isFromSettings: isFromSettings,
            initialIndex: initialIndex,
          );
        },
      ),
      GoRoute(
        name: AppRoutes.dashboard.name,
        path: AppRoutes.dashboard.path,
        builder: (context, state) => const DashboardScreen(),
      ),
      GoRoute(
        name: AppRoutes.categories.name,
        path: AppRoutes.categories.path,
        builder: (context, state) => const CategoriesScreen(),
      ),
      GoRoute(
        name: AppRoutes.addCategory.name,
        path: AppRoutes.addCategory.path,
        builder: (context, state) {
          CategoryType? initialType;
          String? initialName;
          String? initialIconKey;
          if (state.extra is CategoryType) {
            initialType = state.extra as CategoryType;
          } else if (state.extra is Map<String, dynamic>) {
            final map = state.extra as Map<String, dynamic>;
            initialType = map['type'] as CategoryType?;
            initialName = map['name'] as String?;
            initialIconKey = map['icon'] as String?;
          }
          return AddCategoryScreen(
            initialType: initialType,
            initialName: initialName,
            initialIconKey: initialIconKey,
          );
        },
      ),
      GoRoute(
        name: AppRoutes.settings.name,
        path: AppRoutes.settings.path,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        name: AppRoutes.privacyPolicy.name,
        path: AppRoutes.privacyPolicy.path,
        builder: (context, state) => const PrivacyPolicyScreen(),
      ),
      GoRoute(
        name: AppRoutes.termsOfUse.name,
        path: AppRoutes.termsOfUse.path,
        builder: (context, state) => const TermsScreen(),
      ),
      GoRoute(
        name: AppRoutes.helpSupport.name,
        path: AppRoutes.helpSupport.path,
        builder: (context, state) => const HelpSupportScreen(),
      ),
      GoRoute(
        name: AppRoutes.userProfile.name,
        path: AppRoutes.userProfile.path,
        builder: (context, state) => const UserProfileScreen(),
      ),
      GoRoute(
        name: AppRoutes.transaction.name,
        path: AppRoutes.transaction.path,
        builder: (context, state) => const TransactionsScreen(),
      ),
      GoRoute(
        name: AppRoutes.addTransaction.name,
        path: AppRoutes.addTransaction.path,
        builder: (context, state) {
          final extra = state.extra;
          if (extra is AddTransactionLaunchArgs) {
            return AddTransactionScreen(
              initialTransaction: extra.initialTransaction,
              initialType: extra.initialType,
              autoScanBill: extra.autoScanBill,
            );
          }
          return AddTransactionScreen(
            initialTransaction: extra as TransactionItem?,
          );
        },
      ),
      GoRoute(
        name: AppRoutes.transactionDetails.name,
        path: AppRoutes.transactionDetails.path,
        builder: (context, state) => TransactionDetailsScreen(
          transaction: state.extra as TransactionItem?,
        ),
      ),
      GoRoute(
        name: AppRoutes.report.name,
        path: AppRoutes.report.path,
        builder: (context, state) => const ReportsScreen(),
      ),
      GoRoute(
        name: AppRoutes.budget.name,
        path: AppRoutes.budget.path,
        builder: (context, state) => BudgetScreen(
          initialDate: state.extra is DateTime ? state.extra as DateTime : null,
        ),
      ),
      GoRoute(
        name: AppRoutes.recurringTransactions.name,
        path: AppRoutes.recurringTransactions.path,
        builder: (context, state) => const RecurringTransactionsScreen(),
      ),
    ],
    redirect: (context, state) async {
      return null;
    },
  );

  static GoRouter get router => _router;

  static void pop() {
    final context = _rootTabNavigatorKey.currentContext;
    if (context != null && context.canPop()) {
      context.pop();
    }
  }
}
