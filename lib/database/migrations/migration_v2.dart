import 'package:kharch_mate/database/database_constants.dart';
import 'package:kharch_mate/database/migrations/database_migration.dart';
import 'package:sqflite/sqflite.dart';

/// Migration V2: Adds recurring_transactions table for scheduled bills & income.
class MigrationV2RecurringTransactions extends DatabaseMigration {
  const MigrationV2RecurringTransactions();

  @override
  int get version => 2;

  @override
  String get description => 'Add recurring_transactions table';

  @override
  Future<void> up(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS ${DatabaseConstants.tableRecurringTransactions} (
        ${DatabaseConstants.colRecurringId} INTEGER PRIMARY KEY AUTOINCREMENT,
        ${DatabaseConstants.colRecurringTitle} TEXT NOT NULL,
        ${DatabaseConstants.colRecurringAmount} REAL NOT NULL,
        ${DatabaseConstants.colRecurringType} TEXT NOT NULL,
        ${DatabaseConstants.colRecurringCategoryId} INTEGER NOT NULL,
        ${DatabaseConstants.colRecurringPaymentMethodName} TEXT,
        ${DatabaseConstants.colRecurringFrequency} TEXT NOT NULL,
        ${DatabaseConstants.colRecurringStartDate} TEXT NOT NULL,
        ${DatabaseConstants.colRecurringNextDueDate} TEXT NOT NULL,
        ${DatabaseConstants.colRecurringLastLoggedDate} TEXT,
        ${DatabaseConstants.colRecurringAutoLog} INTEGER NOT NULL DEFAULT 1,
        ${DatabaseConstants.colRecurringReminderEnabled} INTEGER NOT NULL DEFAULT 1,
        ${DatabaseConstants.colRecurringIsActive} INTEGER NOT NULL DEFAULT 1,
        ${DatabaseConstants.colRecurringNote} TEXT,
        ${DatabaseConstants.colRecurringCreatedAt} TEXT NOT NULL,
        ${DatabaseConstants.colRecurringUpdatedAt} TEXT NOT NULL,
        FOREIGN KEY (${DatabaseConstants.colRecurringCategoryId})
          REFERENCES ${DatabaseConstants.tableCategories} (${DatabaseConstants.colCategoryId})
          ON DELETE RESTRICT
      );
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_recurring_next_due
      ON ${DatabaseConstants.tableRecurringTransactions} (${DatabaseConstants.colRecurringNextDueDate});
    ''');
  }

  @override
  Future<void> down(DatabaseExecutor db) async {
    await db.execute(
      'DROP TABLE IF EXISTS ${DatabaseConstants.tableRecurringTransactions};',
    );
  }
}
