import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/models/budget_item.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/ui/budget/presentation/budget_screen.dart';

class _FakeBudgetDbService extends Fake implements DatabaseService {
  BudgetItem? overall;
  final List<BudgetItem> categoryBudgets = [];
  final List<CategoryModel> categories = [
    CategoryModel(
      id: 1,
      name: 'Food',
      type: CategoryType.expense,
      icon: 'fastfood',
      color: '#FF9800',
      isDefault: true,
      createdAt: DateTime(2025, 1, 1),
    ),
  ];

  @override
  Stream<void> get onTransactionChanged => const Stream.empty();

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
  Future<List<CategoryModel>> getExpenseCategories() async => categories;

  @override
  Future<BudgetItem?> getOverallBudget(int month, int year) async => overall;

  @override
  Future<List<BudgetItem>> getCategoryBudgets(int month, int year) async =>
      categoryBudgets;

  @override
  Future<BudgetItem> setOverallBudget({
    required double amountLimit,
    required int month,
    required int year,
  }) async {
    final now = DateTime.now();
    overall = BudgetItem(
      id: 10,
      isOverall: true,
      amountLimit: amountLimit,
      spentAmount: 8500,
      month: month,
      year: year,
      createdAt: now,
      updatedAt: now,
    );
    return overall!;
  }

  @override
  Future<BudgetItem> setCategoryBudget({
    required int categoryId,
    required double amountLimit,
    required int month,
    required int year,
  }) async {
    final now = DateTime.now();
    final cat = categories.firstWhere((c) => c.id == categoryId);
    final item = BudgetItem(
      id: 20,
      categoryId: categoryId,
      categoryName: cat.name,
      categoryIcon: cat.icon,
      categoryColor: cat.color,
      isOverall: false,
      amountLimit: amountLimit,
      spentAmount: 3000,
      month: month,
      year: year,
      createdAt: now,
      updatedAt: now,
    );
    categoryBudgets.add(item);
    return item;
  }

  @override
  Future<int> deleteBudget(int id) async {
    if (overall?.id == id) {
      overall = null;
    }
    categoryBudgets.removeWhere((b) => b.id == id);
    return 1;
  }
}

void main() {
  late _FakeBudgetDbService fakeDb;

  setUp(() async {
    await serviceLocator.reset();
    fakeDb = _FakeBudgetDbService();
    serviceLocator.registerSingleton<DatabaseService>(fakeDb);
  });

  tearDown(() async {
    await serviceLocator.reset();
  });

  testWidgets('BudgetScreen allows setting overall and category budgets and displays alert', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BudgetScreen(initialDate: DateTime(2026, 12, 1)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Monthly Budgets'), findsOneWidget);
    expect(find.text('Set Monthly Budget'), findsOneWidget);
    expect(find.text('No category budgets set'), findsOneWidget);

    // Set Overall Monthly Budget to 10000 (spent = 8500 -> 85% alert)
    await tester.tap(find.text('Set Monthly Budget'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).first, '10000');
    await tester.tap(find.text('Save Budget'));
    await tester.pumpAndSettle();

    expect(find.text('85%'), findsOneWidget);
    expect(find.text('Approaching Budget Limit'), findsOneWidget);

    // Add Category Budget for Food (spent = 3000, limit = 2500 -> 120% exceeded)
    await tester.tap(find.text('Add Category'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).last, '2500');
    await tester.tap(find.text('Save Budget'));
    await tester.pumpAndSettle();

    expect(find.text('Food'), findsOneWidget);
    expect(find.text('120%'), findsOneWidget);
    expect(find.text('Budget Limit Alert'), findsOneWidget);
  });
}
