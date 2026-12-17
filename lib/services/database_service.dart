import 'dart:async';

import 'package:kharch_mate/database/app_database.dart';
import 'package:kharch_mate/database/database_constants.dart';
import 'package:kharch_mate/database/daos/budget_dao.dart';
import 'package:kharch_mate/database/daos/category_dao.dart';
import 'package:kharch_mate/database/daos/payment_method_dao.dart';
import 'package:kharch_mate/database/daos/recurring_transaction_dao.dart';
import 'package:kharch_mate/database/daos/transaction_dao.dart';
import 'package:kharch_mate/database/daos/user_dao.dart';
import 'package:kharch_mate/models/budget_item.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/financial_summary.dart';
import 'package:kharch_mate/models/payment_method.dart';
import 'package:kharch_mate/models/recurring_transaction.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/models/user_profile.dart';

/// Unified SQLite Database Service for KharchMate.
///
/// Encapsulates all persistence logic, DAOs, schema upgrades, and domain queries.
class DatabaseService {
  final AppDatabase _appDatabase;
  late final UserDao _userDao;
  late final CategoryDao _categoryDao;
  late final PaymentMethodDao _paymentMethodDao;
  late final TransactionDao _transactionDao;
  late final BudgetDao _budgetDao;
  late final RecurringTransactionDao _recurringDao;

  final StreamController<void> _transactionUpdateController =
      StreamController<void>.broadcast();
  final StreamController<UserProfile> _userProfileUpdateController =
      StreamController<UserProfile>.broadcast();
  final StreamController<void> _recurringUpdateController =
      StreamController<void>.broadcast();

  /// Stream that emits an event whenever transactions change (insert, update, delete).
  Stream<void> get onTransactionChanged => _transactionUpdateController.stream;

  /// Stream that emits an event whenever user profile changes (e.g. currency, name, etc.).
  Stream<UserProfile> get onUserProfileChanged =>
      _userProfileUpdateController.stream;

  /// Stream that emits an event whenever recurring rules change.
  Stream<void> get onRecurringChanged => _recurringUpdateController.stream;

  void notifyTransactionChanged() {
    if (!_transactionUpdateController.isClosed) {
      _transactionUpdateController.add(null);
    }
  }

  void notifyRecurringChanged() {
    if (!_recurringUpdateController.isClosed) {
      _recurringUpdateController.add(null);
    }
  }

  void notifyUserProfileChanged(UserProfile profile) {
    if (!_userProfileUpdateController.isClosed) {
      _userProfileUpdateController.add(profile);
    }
  }

  DatabaseService({AppDatabase? appDatabase})
      : _appDatabase = appDatabase ?? AppDatabase() {
    _userDao = UserDao(appDb: _appDatabase);
    _categoryDao = CategoryDao(appDb: _appDatabase);
    _paymentMethodDao = PaymentMethodDao(appDb: _appDatabase);
    _transactionDao = TransactionDao(appDb: _appDatabase);
    _budgetDao = BudgetDao(appDb: _appDatabase);
    _recurringDao = RecurringTransactionDao(appDb: _appDatabase);
  }

  /// Initialize database connection and run pending migrations.
  Future<void> init({String? customPath}) async {
    await _appDatabase.init(customPath: customPath);
  }

  /// Close database connection.
  Future<void> close() async {
    await _transactionUpdateController.close();
    await _userProfileUpdateController.close();
    await _recurringUpdateController.close();
    await _appDatabase.close();
  }

  /// Resets database by rolling back all migrations and re-running them.
  Future<void> resetDatabase() async {
    await _appDatabase.resetDatabase();
  }

  /// Permanently deletes all user-added records from the database:
  /// - Removes all transactions
  /// - Removes all budgets
  /// - Removes all custom categories (preserves default categories)
  /// - Removes all custom payment methods (preserves default payment methods)
  /// - Removes user profile
  Future<void> deleteMyData() async {
    final db = _appDatabase.db;
    await db.transaction((txn) async {
      await txn.delete(DatabaseConstants.tableTransactions);
      await txn.delete(DatabaseConstants.tableBudgets);
      await txn.delete(DatabaseConstants.tableRecurringTransactions);
      await txn.delete(
        DatabaseConstants.tableCategories,
        where: '${DatabaseConstants.colCategoryIsDefault} = ?',
        whereArgs: [0],
      );
      await txn.delete(
        DatabaseConstants.tablePaymentMethods,
        where: '${DatabaseConstants.colPaymentMethodIsDefault} = ?',
        whereArgs: [0],
      );
      await txn.delete(DatabaseConstants.tableUsers);
    });
    notifyTransactionChanged();
    notifyRecurringChanged();
    notifyUserProfileChanged(UserProfile.empty());
  }

  // ==========================================
  // USER PROFILE OPERATIONS
  // ==========================================

  Future<UserProfile?> getUserProfile() => _userDao.getUserProfile();

  Future<bool> hasUser() => _userDao.hasUser();

  Future<UserProfile> saveUserProfile(UserProfile profile) async {
    final saved = await _userDao.saveUserProfile(profile);
    notifyUserProfileChanged(saved);
    return saved;
  }

  Future<UserProfile> saveUserName(String name, {String? email}) async {
    final saved = await _userDao.saveUserName(name, email: email);
    notifyUserProfileChanged(saved);
    return saved;
  }

  Future<UserProfile> updateUserProfile({
    required String name,
    String? email,
  }) async {
    final saved = await _userDao.updateUserProfile(name: name, email: email);
    notifyUserProfileChanged(saved);
    return saved;
  }

  Future<void> updateDarkMode(bool isDarkMode) async {
    await _userDao.updateDarkMode(isDarkMode);
    final user = await _userDao.getUserProfile();
    if (user != null) {
      notifyUserProfileChanged(user);
    }
  }

  Future<void> deleteUser() async {
    await _userDao.deleteUser();
    notifyUserProfileChanged(UserProfile.empty());
  }

  // ==========================================
  // CATEGORY OPERATIONS
  // ==========================================

  Future<List<CategoryModel>> getAllCategories() =>
      _categoryDao.getAllCategories();

  Future<List<CategoryModel>> getExpenseCategories() =>
      _categoryDao.getCategoriesByType(CategoryType.expense);

  Future<List<CategoryModel>> getIncomeCategories() =>
      _categoryDao.getCategoriesByType(CategoryType.income);

  Future<CategoryModel?> getCategoryById(int id) =>
      _categoryDao.getCategoryById(id);

  Future<CategoryModel> insertCategory(CategoryModel category) =>
      _categoryDao.insertCategory(category);

  Future<int> updateCategory(CategoryModel category) =>
      _categoryDao.updateCategory(category);

  Future<void> ensurePredefinedCategories() =>
      _categoryDao.ensurePredefinedCategories();

  Future<int> getTransactionCountForCategory(int categoryId) =>
      _categoryDao.getTransactionCountForCategory(categoryId);

  Future<int> deleteCategory(int id) => _categoryDao.deleteCategory(id);

  // ==========================================
  // PAYMENT METHOD OPERATIONS
  // ==========================================

  Future<List<PaymentMethodModel>> getPaymentMethods() =>
      _paymentMethodDao.getAll();

  Future<PaymentMethodModel?> getPaymentMethodById(int id) =>
      _paymentMethodDao.getById(id);

  Future<PaymentMethodModel> insertPaymentMethod(PaymentMethodModel method) =>
      _paymentMethodDao.insert(method);

  // ==========================================
  // TRANSACTION OPERATIONS
  // ==========================================

  Future<TransactionItem> insertTransaction(TransactionItem transaction) async {
    final result = await _transactionDao.insertTransaction(transaction);
    notifyTransactionChanged();
    return result;
  }

  Future<TransactionItem?> updateTransaction(TransactionItem transaction) async {
    final result = await _transactionDao.updateTransaction(transaction);
    notifyTransactionChanged();
    return result;
  }

  Future<int> deleteTransaction(int id) async {
    final result = await _transactionDao.deleteTransaction(id);
    notifyTransactionChanged();
    return result;
  }

  Future<TransactionItem?> getTransactionById(int id) =>
      _transactionDao.getTransactionById(id);

  Future<List<TransactionItem>> getRecentTransactions({int limit = 5}) =>
      _transactionDao.getRecentTransactions(limit: limit);

  Future<List<TransactionItem>> getTransactions({
    TransactionType? type,
    String? searchQuery,
    DateTime? date,
    DateTime? startDate,
    DateTime? endDate,
    int? month,
    int? year,
    int? categoryId,
    int? limit,
    int? offset,
  }) =>
      _transactionDao.getTransactions(
        type: type,
        searchQuery: searchQuery,
        date: date,
        startDate: startDate,
        endDate: endDate,
        month: month,
        year: year,
        categoryId: categoryId,
        limit: limit,
        offset: offset,
      );

  // ==========================================
  // FINANCIAL SUMMARIES & ANALYTICS
  // ==========================================

  Future<FinancialSummary> getMonthlySummary(int month, int year) =>
      _transactionDao.getMonthlySummary(month, year);

  Future<List<CategorySpending>> getCategorySpending(int month, int year) =>
      _transactionDao.getCategorySpending(month, year);

  Future<List<MonthlyTrend>> getMonthlyTrends(
    int year, {
    int count = 6,
    int? endMonth,
  }) =>
      _transactionDao.getMonthlyTrends(year, count: count, endMonth: endMonth);

  // ==========================================
  // BUDGET OPERATIONS
  // ==========================================

  Future<BudgetItem?> getOverallBudget(int month, int year) =>
      _budgetDao.getOverallBudget(month, year);

  Future<BudgetItem> setOverallBudget({
    required double amountLimit,
    required int month,
    required int year,
  }) =>
      _budgetDao.setOverallBudget(amountLimit, month, year);

  Future<List<BudgetItem>> getCategoryBudgets(int month, int year) =>
      _budgetDao.getCategoryBudgets(month, year);

  Future<BudgetItem> setCategoryBudget({
    required int categoryId,
    required double amountLimit,
    required int month,
    required int year,
  }) =>
      _budgetDao.setCategoryBudget(
        categoryId: categoryId,
        amountLimit: amountLimit,
        month: month,
        year: year,
      );

  Future<int> deleteBudget(int id) => _budgetDao.deleteBudget(id);

  Future<String?> getBudgetAlert(int month, int year) =>
      _budgetDao.getBudgetAlert(month, year);

  // ==========================================
  // RECURRING TRANSACTION OPERATIONS
  // ==========================================

  Future<RecurringTransaction> insertRecurringTransaction(
    RecurringTransaction item,
  ) async {
    final created = await _recurringDao.insertRecurring(item);
    notifyRecurringChanged();
    return created;
  }

  Future<RecurringTransaction?> updateRecurringTransaction(
    RecurringTransaction item,
  ) async {
    final updated = await _recurringDao.updateRecurring(item);
    notifyRecurringChanged();
    return updated;
  }

  Future<int> deleteRecurringTransaction(int id) async {
    final count = await _recurringDao.deleteRecurring(id);
    notifyRecurringChanged();
    return count;
  }

  Future<List<RecurringTransaction>> getAllRecurringTransactions({
    bool activeOnly = false,
  }) => _recurringDao.getAllRecurring(activeOnly: activeOnly);

  Future<List<RecurringTransaction>> getUpcomingRecurringTransactions({
    DateTime? asOf,
    int withinDays = 30,
    int limit = 10,
  }) => _recurringDao.getUpcomingRecurring(
    asOf: asOf,
    withinDays: withinDays,
    limit: limit,
  );
}
