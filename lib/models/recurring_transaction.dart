import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:kharch_mate/database/database_constants.dart';
import 'package:kharch_mate/helper/currency_helper.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/resources/app_colors.dart';

enum RecurringFrequency {
  daily,
  weekly,
  monthly,
  yearly;

  String get displayName {
    switch (this) {
      case RecurringFrequency.daily:
        return 'Daily';
      case RecurringFrequency.weekly:
        return 'Weekly';
      case RecurringFrequency.monthly:
        return 'Monthly';
      case RecurringFrequency.yearly:
        return 'Yearly';
    }
  }

  String toDbString() => name;

  static RecurringFrequency fromString(String value) {
    switch (value.toLowerCase()) {
      case 'daily':
        return RecurringFrequency.daily;
      case 'weekly':
        return RecurringFrequency.weekly;
      case 'yearly':
        return RecurringFrequency.yearly;
      case 'monthly':
      default:
        return RecurringFrequency.monthly;
    }
  }

  /// Computes the next due date after [current], preserving [anchorDay] for
  /// monthly/yearly schedules when months have fewer days (e.g., 31st -> 28th).
  DateTime nextDateAfter(DateTime current, {int? anchorDay}) {
    final normalized = DateTime(current.year, current.month, current.day);
    final desiredDay = anchorDay ?? normalized.day;

    switch (this) {
      case RecurringFrequency.daily:
        return DateTime(normalized.year, normalized.month, normalized.day + 1);
      case RecurringFrequency.weekly:
        return DateTime(normalized.year, normalized.month, normalized.day + 7);
      case RecurringFrequency.monthly:
        final nextMonthFirst = DateTime(normalized.year, normalized.month + 1, 1);
        final lastDay = DateTime(nextMonthFirst.year, nextMonthFirst.month + 1, 0).day;
        final clampedDay = desiredDay > lastDay ? lastDay : desiredDay;
        return DateTime(nextMonthFirst.year, nextMonthFirst.month, clampedDay);
      case RecurringFrequency.yearly:
        final nextYear = normalized.year + 1;
        final lastDay = DateTime(nextYear, normalized.month + 1, 0).day;
        final clampedDay = desiredDay > lastDay ? lastDay : desiredDay;
        return DateTime(nextYear, normalized.month, clampedDay);
    }
  }
}

class RecurringTransaction {
  final int? id;
  final String title;
  final double amount;
  final TransactionType type;
  final int categoryId;
  final String? categoryName;
  final String? categoryIcon;
  final String? categoryColor;
  final String? paymentMethodName;
  final RecurringFrequency frequency;
  final DateTime startDate;
  final DateTime nextDueDate;
  final DateTime? lastLoggedDate;
  final bool autoLog;
  final bool reminderEnabled;
  final bool isActive;
  final String? note;
  final DateTime createdAt;
  final DateTime updatedAt;

  const RecurringTransaction({
    this.id,
    required this.title,
    required this.amount,
    required this.type,
    required this.categoryId,
    this.categoryName,
    this.categoryIcon,
    this.categoryColor,
    this.paymentMethodName,
    required this.frequency,
    required this.startDate,
    required this.nextDueDate,
    this.lastLoggedDate,
    this.autoLog = true,
    this.reminderEnabled = true,
    this.isActive = true,
    this.note,
    required this.createdAt,
    required this.updatedAt,
  });

  RecurringTransaction copyWith({
    int? id,
    String? title,
    double? amount,
    TransactionType? type,
    int? categoryId,
    String? categoryName,
    String? categoryIcon,
    String? categoryColor,
    String? paymentMethodName,
    RecurringFrequency? frequency,
    DateTime? startDate,
    DateTime? nextDueDate,
    DateTime? lastLoggedDate,
    bool? autoLog,
    bool? reminderEnabled,
    bool? isActive,
    String? note,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return RecurringTransaction(
      id: id ?? this.id,
      title: title ?? this.title,
      amount: amount ?? this.amount,
      type: type ?? this.type,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      categoryIcon: categoryIcon ?? this.categoryIcon,
      categoryColor: categoryColor ?? this.categoryColor,
      paymentMethodName: paymentMethodName ?? this.paymentMethodName,
      frequency: frequency ?? this.frequency,
      startDate: startDate ?? this.startDate,
      nextDueDate: nextDueDate ?? this.nextDueDate,
      lastLoggedDate: lastLoggedDate ?? this.lastLoggedDate,
      autoLog: autoLog ?? this.autoLog,
      reminderEnabled: reminderEnabled ?? this.reminderEnabled,
      isActive: isActive ?? this.isActive,
      note: note ?? this.note,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  int daysUntilDue({DateTime? fromDate}) {
    final now = fromDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final due = DateTime(nextDueDate.year, nextDueDate.month, nextDueDate.day);
    return due.difference(today).inDays;
  }

  bool isDueToday({DateTime? fromDate}) => daysUntilDue(fromDate: fromDate) == 0;
  bool isOverdue({DateTime? fromDate}) => daysUntilDue(fromDate: fromDate) < 0;
  bool isDueOrOverdue({DateTime? fromDate}) =>
      daysUntilDue(fromDate: fromDate) <= 0;

  String dueStatusText({DateTime? fromDate}) {
    final diff = daysUntilDue(fromDate: fromDate);
    if (diff < 0) {
      final days = diff.abs();
      return days == 1 ? 'Overdue by 1 day' : 'Overdue by $days days';
    }
    if (diff == 0) return 'Due today';
    if (diff == 1) return 'Due tomorrow';
    if (diff <= 7) return 'Due in $diff days';
    return 'Due ${DateFormat('dd MMM').format(nextDueDate)}';
  }

  String formattedAmount({String currencySymbol = '₹'}) {
    return CurrencyHelper.formatAmount(
      amount,
      symbol: currencySymbol,
      showSign: true,
      isIncome: type == TransactionType.income,
    );
  }

  Color get categoryColorValue {
    if (categoryColor != null) {
      try {
        final hex = categoryColor!.replaceAll('#', '');
        if (hex.length == 6) {
          return Color(int.parse('0xFF$hex'));
        } else if (hex.length == 8) {
          return Color(int.parse('0x$hex'));
        }
      } catch (_) {}
    }
    return type.isIncome ? AppColors.income : AppColors.expense;
  }

  IconData get categoryIconData {
    final icon = CategoryModel.iconDataFrom(categoryIcon, categoryName);
    if (icon != Icons.category_rounded) return icon;
    return type.isIncome
        ? Icons.arrow_upward_rounded
        : Icons.receipt_long_rounded;
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) DatabaseConstants.colRecurringId: id,
      DatabaseConstants.colRecurringTitle: title,
      DatabaseConstants.colRecurringAmount: amount,
      DatabaseConstants.colRecurringType: type.toDbString(),
      DatabaseConstants.colRecurringCategoryId: categoryId,
      DatabaseConstants.colRecurringPaymentMethodName: paymentMethodName,
      DatabaseConstants.colRecurringFrequency: frequency.toDbString(),
      DatabaseConstants.colRecurringStartDate: startDate.toIso8601String(),
      DatabaseConstants.colRecurringNextDueDate: nextDueDate.toIso8601String(),
      DatabaseConstants.colRecurringLastLoggedDate:
          lastLoggedDate?.toIso8601String(),
      DatabaseConstants.colRecurringAutoLog: autoLog ? 1 : 0,
      DatabaseConstants.colRecurringReminderEnabled: reminderEnabled ? 1 : 0,
      DatabaseConstants.colRecurringIsActive: isActive ? 1 : 0,
      DatabaseConstants.colRecurringNote: note,
      DatabaseConstants.colRecurringCreatedAt: createdAt.toIso8601String(),
      DatabaseConstants.colRecurringUpdatedAt: updatedAt.toIso8601String(),
    };
  }

  factory RecurringTransaction.fromMap(Map<String, dynamic> map) {
    return RecurringTransaction(
      id: map[DatabaseConstants.colRecurringId] as int?,
      title: map[DatabaseConstants.colRecurringTitle] as String? ?? '',
      amount:
          (map[DatabaseConstants.colRecurringAmount] as num?)?.toDouble() ??
          0.0,
      type: TransactionType.fromString(
        map[DatabaseConstants.colRecurringType] as String? ?? 'expense',
      ),
      categoryId: map[DatabaseConstants.colRecurringCategoryId] as int? ?? 0,
      categoryName: map['category_name'] as String?,
      categoryIcon: map['category_icon'] as String?,
      categoryColor: map['category_color'] as String?,
      paymentMethodName:
          map[DatabaseConstants.colRecurringPaymentMethodName] as String?,
      frequency: RecurringFrequency.fromString(
        map[DatabaseConstants.colRecurringFrequency] as String? ?? 'monthly',
      ),
      startDate:
          DateTime.tryParse(
            map[DatabaseConstants.colRecurringStartDate] as String? ?? '',
          ) ??
          DateTime.now(),
      nextDueDate:
          DateTime.tryParse(
            map[DatabaseConstants.colRecurringNextDueDate] as String? ?? '',
          ) ??
          DateTime.now(),
      lastLoggedDate: DateTime.tryParse(
        map[DatabaseConstants.colRecurringLastLoggedDate] as String? ?? '',
      ),
      autoLog: (map[DatabaseConstants.colRecurringAutoLog] as int? ?? 1) == 1,
      reminderEnabled:
          (map[DatabaseConstants.colRecurringReminderEnabled] as int? ?? 1) ==
          1,
      isActive: (map[DatabaseConstants.colRecurringIsActive] as int? ?? 1) == 1,
      note: map[DatabaseConstants.colRecurringNote] as String?,
      createdAt:
          DateTime.tryParse(
            map[DatabaseConstants.colRecurringCreatedAt] as String? ?? '',
          ) ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(
            map[DatabaseConstants.colRecurringUpdatedAt] as String? ?? '',
          ) ??
          DateTime.now(),
    );
  }
}
