import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kharch_mate/models/budget_item.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/services/budget_alert_service.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/services/notification_service.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';

class _FakeDatabaseService extends Fake implements DatabaseService {
  BudgetItem? overallBudget;
  List<BudgetItem> categoryBudgets = [];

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
  Future<BudgetItem?> getOverallBudget(int month, int year) async =>
      overallBudget;

  @override
  Future<List<BudgetItem>> getCategoryBudgets(int month, int year) async =>
      categoryBudgets;
}

class _FakeNotificationService extends Fake implements NotificationService {
  final List<({int id, String title, String body})> sentNotifications = [];

  @override
  Future<void> showInstantNotification({
    int id = 1,
    required String title,
    required String body,
    String? payload,
  }) async {
    sentNotifications.add((id: id, title: title, body: body));
  }
}

void main() {
  late _FakeDatabaseService fakeDb;
  late _FakeNotificationService fakeNotif;
  late SecureStorageService storage;
  late BudgetAlertService alertService;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    fakeDb = _FakeDatabaseService();
    fakeNotif = _FakeNotificationService();
    storage = SecureStorageService();
    alertService = BudgetAlertService(
      databaseService: fakeDb,
      notificationService: fakeNotif,
      storageService: storage,
    );
  });

  test('detects near-limit (>=80%) and exceeded (>=100%) budgets and deduplicates alerts', () async {
    final now = DateTime(2026, 12, 8);
    fakeDb.overallBudget = BudgetItem(
      id: 1,
      isOverall: true,
      amountLimit: 10000,
      spentAmount: 8500, // 85%
      month: 12,
      year: 2026,
      createdAt: now,
      updatedAt: now,
    );
    fakeDb.categoryBudgets = [
      BudgetItem(
        id: 2,
        categoryId: 5,
        categoryName: 'Food',
        isOverall: false,
        amountLimit: 2000,
        spentAmount: 2400, // 120%
        month: 12,
        year: 2026,
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final summary = await alertService.evaluateMonth(12, 2026);
    expect(summary.nearLimitBudgets.length, 1);
    expect(summary.exceededBudgets.length, 1);
    expect(summary.hasAlerts, isTrue);

    final firstRun = await alertService.checkAndNotifyForTransaction(
      date: now,
      type: TransactionType.expense,
    );
    expect(firstRun.length, 2);
    expect(fakeNotif.sentNotifications.length, 2);

    // Second check in same month should not resend duplicate notifications.
    final secondRun = await alertService.checkAndNotifyForTransaction(
      date: now,
      type: TransactionType.expense,
    );
    expect(secondRun, isEmpty);
    expect(fakeNotif.sentNotifications.length, 2);

    // Resetting flags allows notifying again if budget was edited.
    await alertService.resetAlertFlagsForBudget(fakeDb.overallBudget!);
    final thirdRun = await alertService.checkAndNotifyForTransaction(
      date: now,
      type: TransactionType.expense,
    );
    expect(thirdRun.length, 1);
    expect(fakeNotif.sentNotifications.length, 3);
  });

  test('ignores income transactions for expense budget alerts', () async {
    final now = DateTime(2026, 12, 8);
    fakeDb.overallBudget = BudgetItem(
      id: 1,
      isOverall: true,
      amountLimit: 1000,
      spentAmount: 1500,
      month: 12,
      year: 2026,
      createdAt: now,
      updatedAt: now,
    );

    final msgs = await alertService.checkAndNotifyForTransaction(
      date: now,
      type: TransactionType.income,
    );
    expect(msgs, isEmpty);
    expect(fakeNotif.sentNotifications, isEmpty);
  });
}
