import 'package:kharch_mate/helper/currency_helper.dart';
import 'package:kharch_mate/models/recurring_transaction.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/services/budget_alert_service.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/services/notification_service.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';

/// Handles automatic logging of due recurring entries, one-tap manual logging,
/// skipping cycles, and sending due-bill reminder notifications.
class RecurringTransactionService {
  final DatabaseService databaseService;
  final NotificationService notificationService;
  final SecureStorageService storageService;
  final BudgetAlertService? budgetAlertService;

  static const int _maxCatchUpOccurrences = 12;

  RecurringTransactionService({
    required this.databaseService,
    required this.notificationService,
    required this.storageService,
    this.budgetAlertService,
  });

  /// Processes all active recurring entries as of [now]:
  /// - Auto-logs due entries where `autoLog == true`.
  /// - Sends deduplicated reminder notifications for due/tomorrow bills where
  ///   `autoLog == false` and `reminderEnabled == true`.
  /// Returns the number of transactions automatically logged.
  Future<int> processDueRecurringTransactions({DateTime? now}) async {
    final reference = now ?? DateTime.now();
    final today = DateTime(reference.year, reference.month, reference.day);
    final activeRules = await databaseService.getAllRecurringTransactions(
      activeOnly: true,
    );

    if (activeRules.isEmpty) return 0;

    final user = await databaseService.getUserProfile();
    final symbol = CurrencyHelper.normalizeSymbol(user?.currencySymbol);

    var autoLoggedCount = 0;

    for (final rule in activeRules) {
      var cursorDue = DateTime(
        rule.nextDueDate.year,
        rule.nextDueDate.month,
        rule.nextDueDate.day,
      );

      if (rule.autoLog) {
        var loggedForRule = 0;
        var currentRule = rule;

        while (!cursorDue.isAfter(today) &&
            loggedForRule < _maxCatchUpOccurrences) {
          await _insertTransactionForRule(currentRule, logDate: cursorDue);
          loggedForRule++;
          autoLoggedCount++;

          final nextDue = currentRule.frequency.nextDateAfter(
            cursorDue,
            anchorDay: currentRule.startDate.day,
          );
          currentRule = currentRule.copyWith(
            lastLoggedDate: cursorDue,
            nextDueDate: nextDue,
            updatedAt: reference,
          );
          cursorDue = nextDue;
        }

        if (loggedForRule > 0) {
          await databaseService.updateRecurringTransaction(currentRule);
          if (currentRule.reminderEnabled) {
            await _notifyAutoLogged(
              currentRule,
              occurrences: loggedForRule,
              symbol: symbol,
            );
          }
        }
      } else if (rule.reminderEnabled) {
        final daysUntil = cursorDue.difference(today).inDays;
        if (daysUntil <= 1) {
          await _notifyDuePromptIfNeeded(
            rule,
            dueDate: cursorDue,
            daysUntil: daysUntil,
            symbol: symbol,
          );
        }
      }
    }

    return autoLoggedCount;
  }

  /// Logs a single occurrence of [rule] immediately (1-tap Pay/Log Now) and
  /// advances `nextDueDate` to the following cycle.
  Future<TransactionItem> logRecurringNow(
    RecurringTransaction rule, {
    DateTime? logDate,
  }) async {
    final now = logDate ?? DateTime.now();
    final created = await _insertTransactionForRule(rule, logDate: now);

    final baseDate = DateTime(
      rule.nextDueDate.year,
      rule.nextDueDate.month,
      rule.nextDueDate.day,
    );
    final today = DateTime(now.year, now.month, now.day);
    var nextDue = rule.frequency.nextDateAfter(
      baseDate,
      anchorDay: rule.startDate.day,
    );
    while (!nextDue.isAfter(today)) {
      nextDue = rule.frequency.nextDateAfter(
        nextDue,
        anchorDay: rule.startDate.day,
      );
    }

    await databaseService.updateRecurringTransaction(
      rule.copyWith(
        lastLoggedDate: now,
        nextDueDate: nextDue,
        updatedAt: now,
      ),
    );

    return created;
  }

  /// Advances [rule.nextDueDate] by one cycle without logging a transaction.
  Future<RecurringTransaction?> skipNextOccurrence(
    RecurringTransaction rule,
  ) async {
    final now = DateTime.now();
    final nextDue = rule.frequency.nextDateAfter(
      rule.nextDueDate,
      anchorDay: rule.startDate.day,
    );
    return await databaseService.updateRecurringTransaction(
      rule.copyWith(nextDueDate: nextDue, updatedAt: now),
    );
  }

  Future<TransactionItem> _insertTransactionForRule(
    RecurringTransaction rule, {
    required DateTime logDate,
  }) async {
    final now = DateTime.now();
    final tx = TransactionItem(
      title: rule.title,
      amount: rule.amount,
      type: rule.type,
      categoryId: rule.categoryId,
      categoryName: rule.categoryName,
      categoryIcon: rule.categoryIcon,
      categoryColor: rule.categoryColor,
      paymentMethodName: rule.paymentMethodName ?? 'Bank',
      date: logDate,
      note: (rule.note != null && rule.note!.trim().isNotEmpty)
          ? rule.note!.trim()
          : '${rule.title} (Recurring)',
      createdAt: now,
      updatedAt: now,
    );

    final created = await databaseService.insertTransaction(tx);
    await budgetAlertService?.checkAndNotifyForTransaction(
      date: logDate,
      type: rule.type,
    );
    return created;
  }

  Future<void> _notifyDuePromptIfNeeded(
    RecurringTransaction rule, {
    required DateTime dueDate,
    required int daysUntil,
    required String symbol,
  }) async {
    final dateKey =
        '${dueDate.year}-${dueDate.month.toString().padLeft(2, '0')}-${dueDate.day.toString().padLeft(2, '0')}';
    final storageKey = 'recurring_due_prompt_${rule.id ?? 0}_$dateKey';
    final alreadySent = await storageService.getBool(storageKey) ?? false;
    if (alreadySent) return;

    final amountStr = CurrencyHelper.formatAmount(rule.amount, symbol: symbol);
    final whenText = daysUntil < 0
        ? 'was due on ${dueDate.day}/${dueDate.month}'
        : (daysUntil == 0 ? 'is due today' : 'is due tomorrow');
    final actionHint = rule.type.isIncome
        ? 'Tap to confirm & log income'
        : 'Tap to review & pay bill';

    try {
      await notificationService.showInstantNotification(
        id: 5000 + (rule.id ?? 0),
        title: '${rule.type.isIncome ? 'Recurring Income' : 'Bill Due'}: ${rule.title}',
        body: '${rule.title} ($amountStr) $whenText. $actionHint.',
        payload: 'recurring_due_${rule.id ?? 0}',
      );
    } catch (_) {}

    await storageService.writeSecureData(storageKey, 'true');
  }

  Future<void> _notifyAutoLogged(
    RecurringTransaction rule, {
    required int occurrences,
    required String symbol,
  }) async {
    final amountStr = CurrencyHelper.formatAmount(rule.amount, symbol: symbol);
    final suffix = occurrences > 1 ? ' ($occurrences entries)' : '';
    try {
      await notificationService.showInstantNotification(
        id: 6000 + (rule.id ?? 0),
        title: 'Auto-Logged: ${rule.title}',
        body:
            '${rule.title} ($amountStr)$suffix has been automatically recorded.',
        payload: 'recurring_autolog_${rule.id ?? 0}',
      );
    } catch (_) {}
  }
}
