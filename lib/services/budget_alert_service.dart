import 'package:kharch_mate/helper/currency_helper.dart';
import 'package:kharch_mate/models/budget_item.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/services/notification_service.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';

class BudgetAlertSummary {
  final BudgetItem? overallBudget;
  final List<BudgetItem> exceededBudgets;
  final List<BudgetItem> nearLimitBudgets;

  const BudgetAlertSummary({
    this.overallBudget,
    this.exceededBudgets = const [],
    this.nearLimitBudgets = const [],
  });

  bool get hasAlerts =>
      exceededBudgets.isNotEmpty || nearLimitBudgets.isNotEmpty;
}

/// Evaluates monthly overall & category budgets and dispatches deduplicated
/// local notifications when spending reaches 80% or exceeds 100% of a limit.
class BudgetAlertService {
  final DatabaseService databaseService;
  final NotificationService notificationService;
  final SecureStorageService storageService;

  BudgetAlertService({
    required this.databaseService,
    required this.notificationService,
    required this.storageService,
  });

  /// Evaluates overall and category budgets for [month]/[year].
  Future<BudgetAlertSummary> evaluateMonth(int month, int year) async {
    final overall = await databaseService.getOverallBudget(month, year);
    final categoryBudgets = await databaseService.getCategoryBudgets(
      month,
      year,
    );

    final exceeded = <BudgetItem>[];
    final nearLimit = <BudgetItem>[];

    final all = <BudgetItem>[
      ?overall,
      ...categoryBudgets,
    ];

    for (final budget in all) {
      if (budget.amountLimit <= 0) continue;
      if (budget.isExceeded || budget.isAtOrOverLimit) {
        exceeded.add(budget);
      } else if (budget.isNearLimit) {
        nearLimit.add(budget);
      }
    }

    return BudgetAlertSummary(
      overallBudget: overall,
      exceededBudgets: exceeded,
      nearLimitBudgets: nearLimit,
    );
  }

  /// Checks budgets for the given transaction's month/year and triggers
  /// local notifications for newly crossed 80% or 100% thresholds.
  Future<List<String>> checkAndNotifyForTransaction({
    required DateTime date,
    required TransactionType type,
  }) async {
    if (type != TransactionType.expense) return const [];

    final user = await databaseService.getUserProfile();
    final symbol = CurrencyHelper.normalizeSymbol(user?.currencySymbol);
    final summary = await evaluateMonth(date.month, date.year);
    final sentMessages = <String>[];

    for (final budget in summary.exceededBudgets) {
      final sent = await _notifyIfNeeded(
        budget: budget,
        level: 'exceeded',
        symbol: symbol,
      );
      if (sent != null) sentMessages.add(sent);
    }

    for (final budget in summary.nearLimitBudgets) {
      final sent = await _notifyIfNeeded(
        budget: budget,
        level: 'near',
        symbol: symbol,
      );
      if (sent != null) sentMessages.add(sent);
    }

    return sentMessages;
  }

  /// Clears stored alert deduplication flags for a budget when its limit is edited/deleted.
  Future<void> resetAlertFlagsForBudget(BudgetItem budget) async {
    final targetKey = budget.isOverall
        ? 'overall'
        : 'cat_${budget.categoryId ?? 0}';
    final prefix = 'budget_alert_${budget.year}_${budget.month}_$targetKey';
    await storageService.writeSecureData('${prefix}_near', 'false');
    await storageService.writeSecureData('${prefix}_exceeded', 'false');
  }

  Future<String?> _notifyIfNeeded({
    required BudgetItem budget,
    required String level,
    required String symbol,
  }) async {
    final targetKey = budget.isOverall
        ? 'overall'
        : 'cat_${budget.categoryId ?? 0}';
    final storageKey =
        'budget_alert_${budget.year}_${budget.month}_${targetKey}_$level';

    final alreadySent = await storageService.getBool(storageKey) ?? false;
    if (alreadySent) return null;

    final label = budget.isOverall
        ? 'Monthly Budget'
        : '${budget.categoryName ?? 'Category'} Budget';
    final pct = budget.spentPercentageInt;
    final spentStr = budget.formattedSpent(symbol: symbol);
    final limitStr = budget.formattedLimit(symbol: symbol);

    final isExceeded = level == 'exceeded';
    final title = isExceeded
        ? '$label Exceeded!'
        : '$label Nearing Limit ($pct%)';
    final body = isExceeded
        ? 'You have spent $spentStr out of your $limitStr $label.'
        : 'You have used $pct% ($spentStr of $limitStr) of your $label.';

    try {
      await notificationService.showInstantNotification(
        id: _notificationIdFor(budget, isExceeded),
        title: title,
        body: body,
        payload: 'budget_alert_${budget.month}_${budget.year}',
      );
    } catch (_) {
      // Notification permissions or plugin may be unavailable in tests/devices.
    }

    await storageService.writeSecureData(storageKey, 'true');
    return body;
  }

  int _notificationIdFor(BudgetItem budget, bool isExceeded) {
    final base = budget.isOverall ? 3000 : 4000 + (budget.categoryId ?? 0);
    return isExceeded ? base + 500 : base;
  }
}
