import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kharch_mate/models/recurring_transaction.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/services/notification_service.dart';
import 'package:kharch_mate/services/recurring_transaction_service.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';

class _FakeDatabaseService extends Fake implements DatabaseService {
  final List<RecurringTransaction> rules = [];
  final List<TransactionItem> transactions = [];

  @override
  Future<UserProfile?> getUserProfile() async {
    return UserProfile(
      id: 1,
      name: 'Tester',
      currencyCode: 'INR',
      currencySymbol: '₹',
      createdAt: DateTime(2025, 1, 1),
      updatedAt: DateTime(2025, 1, 1),
    );
  }

  @override
  Future<List<RecurringTransaction>> getAllRecurringTransactions({
    bool activeOnly = false,
  }) async {
    return activeOnly ? rules.where((r) => r.isActive).toList() : List.of(rules);
  }

  @override
  Future<TransactionItem> insertTransaction(TransactionItem transaction) async {
    final created = transaction.copyWith(id: transactions.length + 1);
    transactions.add(created);
    return created;
  }

  @override
  Future<RecurringTransaction?> updateRecurringTransaction(
    RecurringTransaction item,
  ) async {
    final idx = rules.indexWhere((r) => r.id == item.id);
    if (idx >= 0) {
      rules[idx] = item;
      return item;
    }
    return null;
  }
}

class _FakeNotificationService extends Fake implements NotificationService {
  final List<({int id, String title, String body})> sent = [];

  @override
  Future<void> showInstantNotification({
    int id = 1,
    required String title,
    required String body,
    String? payload,
  }) async {
    sent.add((id: id, title: title, body: body));
  }
}

void main() {
  late _FakeDatabaseService fakeDb;
  late _FakeNotificationService fakeNotif;
  late SecureStorageService storage;
  late RecurringTransactionService service;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    fakeDb = _FakeDatabaseService();
    fakeNotif = _FakeNotificationService();
    storage = SecureStorageService();
    service = RecurringTransactionService(
      databaseService: fakeDb,
      notificationService: fakeNotif,
      storageService: storage,
    );
  });

  test('RecurringFrequency.nextDateAfter handles daily, weekly, monthly clamping, and yearly', () {
    expect(
      RecurringFrequency.daily.nextDateAfter(DateTime(2026, 12, 8)),
      DateTime(2026, 12, 9),
    );
    expect(
      RecurringFrequency.weekly.nextDateAfter(DateTime(2026, 12, 8)),
      DateTime(2026, 12, 15),
    );
    // Jan 31 -> Feb 28 (non-leap 2026) -> Mar 31 when anchorDay=31
    final feb = RecurringFrequency.monthly.nextDateAfter(
      DateTime(2026, 1, 31),
      anchorDay: 31,
    );
    expect(feb, DateTime(2026, 2, 28));
    final mar = RecurringFrequency.monthly.nextDateAfter(feb, anchorDay: 31);
    expect(mar, DateTime(2026, 3, 31));

    expect(
      RecurringFrequency.yearly.nextDateAfter(DateTime(2024, 2, 29), anchorDay: 29),
      DateTime(2025, 2, 28),
    );
  });

  test('processDueRecurringTransactions auto-logs due entries and prompts reminder-only entries', () async {
    final today = DateTime(2026, 12, 8);
    fakeDb.rules.addAll([
      RecurringTransaction(
        id: 1,
        title: 'House Rent',
        amount: 15000,
        type: TransactionType.expense,
        categoryId: 1,
        categoryName: 'Rent',
        frequency: RecurringFrequency.monthly,
        startDate: DateTime(2026, 11, 8),
        nextDueDate: DateTime(2026, 12, 8),
        autoLog: true,
        reminderEnabled: true,
        isActive: true,
        createdAt: today,
        updatedAt: today,
      ),
      RecurringTransaction(
        id: 2,
        title: 'JioFiber Wi-Fi',
        amount: 999,
        type: TransactionType.expense,
        categoryId: 2,
        categoryName: 'Bills',
        frequency: RecurringFrequency.monthly,
        startDate: DateTime(2026, 11, 8),
        nextDueDate: DateTime(2026, 12, 8),
        autoLog: false,
        reminderEnabled: true,
        isActive: true,
        createdAt: today,
        updatedAt: today,
      ),
    ]);

    final loggedCount = await service.processDueRecurringTransactions(now: today);
    expect(loggedCount, 1);
    expect(fakeDb.transactions.length, 1);
    expect(fakeDb.transactions.first.title, 'House Rent');
    expect(fakeDb.transactions.first.amount, 15000);
    expect(fakeDb.rules.first.nextDueDate, DateTime(2027, 1, 8));

    // Both auto-logged notice and reminder-only prompt should be sent (2 notifications)
    expect(fakeNotif.sent.length, 2);

    // Re-running on same day should not re-log or re-send prompt
    final secondRun = await service.processDueRecurringTransactions(now: today);
    expect(secondRun, 0);
    expect(fakeDb.transactions.length, 1);
    expect(fakeNotif.sent.length, 2);
  });

  test('logRecurringNow logs immediately and advances nextDueDate', () async {
    final today = DateTime(2026, 12, 8);
    final rule = RecurringTransaction(
      id: 3,
      title: 'Salary',
      amount: 75000,
      type: TransactionType.income,
      categoryId: 5,
      categoryName: 'Salary',
      frequency: RecurringFrequency.monthly,
      startDate: today,
      nextDueDate: today,
      autoLog: false,
      reminderEnabled: true,
      isActive: true,
      createdAt: today,
      updatedAt: today,
    );
    fakeDb.rules.add(rule);

    final created = await service.logRecurringNow(rule, logDate: today);
    expect(created.amount, 75000);
    expect(created.type, TransactionType.income);
    expect(fakeDb.transactions.length, 1);
    expect(fakeDb.rules.first.nextDueDate, DateTime(2027, 1, 8));
  });
}
