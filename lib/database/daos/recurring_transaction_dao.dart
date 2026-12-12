import 'package:kharch_mate/database/app_database.dart';
import 'package:kharch_mate/database/database_constants.dart';
import 'package:kharch_mate/models/recurring_transaction.dart';
import 'package:sqflite/sqflite.dart';

class RecurringTransactionDao {
  final AppDatabase appDatabase;

  RecurringTransactionDao({AppDatabase? appDb})
    : appDatabase = appDb ?? AppDatabase();

  Database get _db => appDatabase.db;

  Future<RecurringTransaction> insertRecurring(
    RecurringTransaction item,
  ) async {
    final id = await _db.insert(
      DatabaseConstants.tableRecurringTransactions,
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return (await getRecurringById(id)) ?? item.copyWith(id: id);
  }

  Future<RecurringTransaction?> updateRecurring(
    RecurringTransaction item,
  ) async {
    if (item.id == null) return null;
    await _db.update(
      DatabaseConstants.tableRecurringTransactions,
      item.toMap(),
      where: '${DatabaseConstants.colRecurringId} = ?',
      whereArgs: [item.id],
    );
    return await getRecurringById(item.id!);
  }

  Future<int> deleteRecurring(int id) async {
    return await _db.delete(
      DatabaseConstants.tableRecurringTransactions,
      where: '${DatabaseConstants.colRecurringId} = ?',
      whereArgs: [id],
    );
  }

  Future<RecurringTransaction?> getRecurringById(int id) async {
    final sql = '''
      SELECT r.*,
        c.${DatabaseConstants.colCategoryName} AS category_name,
        c.${DatabaseConstants.colCategoryIcon} AS category_icon,
        c.${DatabaseConstants.colCategoryColor} AS category_color
      FROM ${DatabaseConstants.tableRecurringTransactions} r
      LEFT JOIN ${DatabaseConstants.tableCategories} c
        ON r.${DatabaseConstants.colRecurringCategoryId} = c.${DatabaseConstants.colCategoryId}
      WHERE r.${DatabaseConstants.colRecurringId} = ?
      LIMIT 1
    ''';
    final results = await _db.rawQuery(sql, [id]);
    if (results.isEmpty) return null;
    return RecurringTransaction.fromMap(results.first);
  }

  Future<List<RecurringTransaction>> getAllRecurring({
    bool activeOnly = false,
  }) async {
    final whereClause = activeOnly
        ? 'WHERE r.${DatabaseConstants.colRecurringIsActive} = 1'
        : '';
    final sql = '''
      SELECT r.*,
        c.${DatabaseConstants.colCategoryName} AS category_name,
        c.${DatabaseConstants.colCategoryIcon} AS category_icon,
        c.${DatabaseConstants.colCategoryColor} AS category_color
      FROM ${DatabaseConstants.tableRecurringTransactions} r
      LEFT JOIN ${DatabaseConstants.tableCategories} c
        ON r.${DatabaseConstants.colRecurringCategoryId} = c.${DatabaseConstants.colCategoryId}
      $whereClause
      ORDER BY r.${DatabaseConstants.colRecurringIsActive} DESC,
        r.${DatabaseConstants.colRecurringNextDueDate} ASC
    ''';
    final results = await _db.rawQuery(sql);
    return results.map(RecurringTransaction.fromMap).toList();
  }

  Future<List<RecurringTransaction>> getUpcomingRecurring({
    DateTime? asOf,
    int withinDays = 30,
    int limit = 10,
  }) async {
    final now = asOf ?? DateTime.now();
    final cutoff = DateTime(now.year, now.month, now.day + withinDays, 23, 59, 59);
    final sql = '''
      SELECT r.*,
        c.${DatabaseConstants.colCategoryName} AS category_name,
        c.${DatabaseConstants.colCategoryIcon} AS category_icon,
        c.${DatabaseConstants.colCategoryColor} AS category_color
      FROM ${DatabaseConstants.tableRecurringTransactions} r
      LEFT JOIN ${DatabaseConstants.tableCategories} c
        ON r.${DatabaseConstants.colRecurringCategoryId} = c.${DatabaseConstants.colCategoryId}
      WHERE r.${DatabaseConstants.colRecurringIsActive} = 1
        AND r.${DatabaseConstants.colRecurringNextDueDate} <= ?
      ORDER BY r.${DatabaseConstants.colRecurringNextDueDate} ASC
      LIMIT ?
    ''';
    final results = await _db.rawQuery(sql, [cutoff.toIso8601String(), limit]);
    return results.map(RecurringTransaction.fromMap).toList();
  }
}
