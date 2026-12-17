import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/recurring_transaction.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/ui/recurring/presentation/recurring_transactions_screen.dart';

class _FakeRecurringDbService extends Fake implements DatabaseService {
  final List<RecurringTransaction> items = [];
  final List<TransactionItem> logged = [];

  final List<CategoryModel> expenseCats = [
    CategoryModel(
      id: 1,
      name: 'Rent',
      type: CategoryType.expense,
      icon: 'home',
      color: '#26A69A',
      isDefault: true,
      createdAt: DateTime(2025, 1, 1),
    ),
  ];
  final List<CategoryModel> incomeCats = [
    CategoryModel(
      id: 2,
      name: 'Salary',
      type: CategoryType.income,
      icon: 'account_balance_wallet',
      color: '#1A6C45',
      isDefault: true,
      createdAt: DateTime(2025, 1, 1),
    ),
  ];

  @override
  Stream<void> get onRecurringChanged => const Stream.empty();

  @override
  Stream<UserProfile> get onUserProfileChanged => const Stream.empty();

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
  Future<void> ensurePredefinedCategories() async {}

  @override
  Future<List<CategoryModel>> getExpenseCategories() async => expenseCats;

  @override
  Future<List<CategoryModel>> getIncomeCategories() async => incomeCats;

  @override
  Future<List<RecurringTransaction>> getAllRecurringTransactions({
    bool activeOnly = false,
  }) async => List.of(items);

  @override
  Future<RecurringTransaction> insertRecurringTransaction(
    RecurringTransaction item,
  ) async {
    final created = item.copyWith(id: items.length + 1);
    items.add(created);
    return created;
  }

  @override
  Future<RecurringTransaction?> updateRecurringTransaction(
    RecurringTransaction item,
  ) async {
    final idx = items.indexWhere((r) => r.id == item.id);
    if (idx >= 0) items[idx] = item;
    return item;
  }

  @override
  Future<TransactionItem> insertTransaction(TransactionItem transaction) async {
    final created = transaction.copyWith(id: logged.length + 1);
    logged.add(created);
    return created;
  }
}

void main() {
  late _FakeRecurringDbService fakeDb;

  setUp(() async {
    await serviceLocator.reset();
    fakeDb = _FakeRecurringDbService();
    serviceLocator.registerSingleton<DatabaseService>(fakeDb);
  });

  tearDown(() async {
    await serviceLocator.reset();
  });

  testWidgets(
    'RecurringTransactionsScreen allows creating from Rent template and 1-tap Log Now',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: RecurringTransactionsScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Recurring & Bills'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('EMI'), findsOneWidget);
      expect(find.text('Wi-Fi'), findsOneWidget);
      expect(find.text('OTT'), findsOneWidget);

      // Tap Rent quick template
      await tester.tap(find.text('Rent'));
      await tester.pumpAndSettle();

      // Enter amount and save
      await tester.enterText(find.byType(TextFormField).at(1), '12000');
      await tester.ensureVisible(find.text('Save Recurring'));
      await tester.tap(find.text('Save Recurring'));
      await tester.pumpAndSettle();

      expect(fakeDb.items.length, 1);
      expect(find.text('Log Now'), findsOneWidget);

      // Tap 1-tap Log Now
      await tester.tap(find.text('Log Now'));
      await tester.pumpAndSettle();

      expect(fakeDb.logged.length, 1);
      expect(fakeDb.logged.first.amount, 12000);
    },
  );
}
