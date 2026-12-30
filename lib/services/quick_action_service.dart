import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/router/app_router.dart';
import 'package:kharch_mate/router/app_routes.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/ui/transaction/presentation/add_transaction_screen.dart';
import 'package:quick_actions/quick_actions.dart';

/// Handles long-press app icon shortcuts (Android & iOS) and Android Home Screen
/// widget taps to jump directly to Add Expense or Scan Bill.
class QuickActionService {
  QuickActionService({required this.databaseService});

  final DatabaseService databaseService;

  static const String actionAddExpense = 'add_expense';
  static const String actionScanBill = 'scan_bill';

  static const MethodChannel _widgetChannel = MethodChannel(
    'com.nipuldaki.kharchamate/quick_actions',
  );

  final QuickActions _quickActions = const QuickActions();
  String? _pendingAction;
  bool _initialized = false;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    try {
      await _quickActions.initialize((shortcutType) {
        _handleShortcutAction(shortcutType, fromColdStart: false);
      });
      await _quickActions.setShortcutItems(const [
        ShortcutItem(
          type: actionAddExpense,
          localizedTitle: 'Add Expense',
        ),
        ShortcutItem(
          type: actionScanBill,
          localizedTitle: 'Scan Bill',
        ),
      ]);
    } catch (_) {
      // Unsupported on host/test platforms.
    }

    if (Platform.isAndroid) {
      _widgetChannel.setMethodCallHandler((call) async {
        if (call.method == 'onWidgetAction' && call.arguments is String) {
          await _handleShortcutAction(
            call.arguments as String,
            fromColdStart: false,
          );
        }
      });

      try {
        final initialAction = await _widgetChannel.invokeMethod<String>(
          'getInitialWidgetAction',
        );
        if (initialAction != null && initialAction.isNotEmpty) {
          _pendingAction = initialAction;
        }
      } catch (_) {}
    }
  }

  /// Returns and clears any shortcut action captured during cold launch.
  String? consumePendingAction() {
    final action = _pendingAction;
    _pendingAction = null;
    return action;
  }

  /// Navigates to AddTransactionScreen for the given shortcut action.
  Future<void> navigateForAction(String action) async {
    final hasUser = await databaseService.hasUser();
    if (!hasUser) return;

    final args = switch (action) {
      actionScanBill => const AddTransactionLaunchArgs(
        initialType: TransactionType.expense,
        autoScanBill: true,
      ),
      actionAddExpense => const AddTransactionLaunchArgs(
        initialType: TransactionType.expense,
      ),
      _ => null,
    };
    if (args == null) return;

    AppRouter.router.push(AppRoutes.addTransaction.path, extra: args);
  }

  Future<void> _handleShortcutAction(
    String action, {
    required bool fromColdStart,
  }) async {
    if (action != actionAddExpense && action != actionScanBill) return;

    if (fromColdStart ||
        AppRouteObserver.currentRouteName == null ||
        AppRouteObserver.currentRouteName == AppRoutes.splash.name) {
      _pendingAction = action;
      return;
    }

    await navigateForAction(action);
  }
}
