import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/enum/payment_mode.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/scanned_bill_data.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/router/app_routes.dart';
import 'package:kharch_mate/services/bill_parser_service.dart';
import 'package:kharch_mate/services/bill_scanner_service.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';
import 'package:kharch_mate/ui/categories/presentation/add_category_screen.dart';
import 'package:kharch_mate/ui/transaction/presentation/add_transaction_screen.dart';

class _FakeDatabaseService extends Fake implements DatabaseService {
  final List<CategoryModel> expenseCategories = [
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

  final List<CategoryModel> incomeCategories = [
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
  Stream<UserProfile> get onUserProfileChanged => const Stream.empty();

  @override
  Stream<void> get onTransactionChanged => const Stream.empty();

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
  Future<List<CategoryModel>> getExpenseCategories() async => expenseCategories;

  @override
  Future<List<CategoryModel>> getIncomeCategories() async => incomeCategories;

  @override
  Future<CategoryModel> insertCategory(CategoryModel category) async {
    final created = category.copyWith(id: 100 + expenseCategories.length);
    if (category.type == CategoryType.income) {
      incomeCategories.add(created);
    } else {
      expenseCategories.add(created);
    }
    return created;
  }
}

class _FakeBillScannerService extends BillScannerService {
  final ScannedBillData? resultToReturn;
  final BillParserService _parser = const BillParserService();
  BillScanSource? lastRequestedSource;

  _FakeBillScannerService(this.resultToReturn);

  @override
  Future<ScannedBillData?> scanBill(BillScanSource source) async {
    lastRequestedSource = source;
    return resultToReturn;
  }

  @override
  CategoryModel? matchCategory(
    ScannedBillData billData,
    List<CategoryModel> availableCategories,
  ) {
    return _parser.matchCategory(billData, availableCategories);
  }
}

void main() {
  late _FakeDatabaseService fakeDbService;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await serviceLocator.reset();

    final secureStorage = SecureStorageService();
    await secureStorage.markCoachMarkSeen(
      SecureStorageService.keyCoachMarkAddTransaction,
    );
    await secureStorage.markCoachMarkSeen(
      SecureStorageService.keyCoachMarkAddCategory,
    );

    fakeDbService = _FakeDatabaseService();

    serviceLocator
      ..registerSingleton<DatabaseService>(fakeDbService)
      ..registerSingleton<SecureStorageService>(secureStorage);
  });

  tearDown(() async {
    await serviceLocator.reset();
  });

  testWidgets(
    'Scanning an expense bill prefills fields and auto-selects category when present',
    (tester) async {
      const ocrText = '''
Cafe Coffee Day
Date: 08/12/2026
Grand Total: ₹340.50
Paid via UPI
''';
      final parsed = const BillParserService().parse(ocrText);
      serviceLocator.registerSingleton<BillScannerService>(
        _FakeBillScannerService(parsed),
      );

      await tester.pumpWidget(
        const MaterialApp(home: AddTransactionScreen()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan Bill / Receipt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose from Gallery'));
      await tester.pumpAndSettle();

      expect(find.text('340.50'), findsOneWidget);
      expect(find.text('08 Dec 2026'), findsOneWidget);
      expect(find.text('UPI'), findsOneWidget);
      expect(find.text('Cafe Coffee Day'), findsOneWidget);
      // "Food" is present in expenseCategories -> auto-selected
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Select category'), findsNothing);
    },
  );

  testWidgets(
    'Scanning a bill leaves category empty when inferred category is not present',
    (tester) async {
      const ocrText = '''
Apollo Pharmacy
Date: 05/12/2026
Amount Paid: ₹250
Paid by Credit Card
''';
      final parsed = const BillParserService().parse(ocrText);
      serviceLocator.registerSingleton<BillScannerService>(
        _FakeBillScannerService(parsed),
      );

      await tester.pumpWidget(
        const MaterialApp(home: AddTransactionScreen()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan Bill / Receipt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take Photo'));
      await tester.pumpAndSettle();

      expect(find.text('250'), findsOneWidget);
      expect(find.text('05 Dec 2026'), findsOneWidget);
      expect(find.text(PaymentMode.card.displayName), findsOneWidget);
      expect(find.text('Apollo Pharmacy'), findsOneWidget);
      // "Health" is NOT in expenseCategories -> category remains empty
      expect(find.text('Select category'), findsOneWidget);
      expect(
        find.text('Bill scanned • Category not found, please select one'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Scanning an income payslip switches type to Income and selects Salary when present',
    (tester) async {
      const ocrText = '''
Acme Corp
PAYSLIP FOR NOVEMBER 2026
Pay Date: 30 Nov 2026
Net Salary ₹55000
Credited via NEFT Bank Transfer
''';
      final parsed = const BillParserService().parse(ocrText);
      expect(parsed.type, TransactionType.income);
      serviceLocator.registerSingleton<BillScannerService>(
        _FakeBillScannerService(parsed),
      );

      await tester.pumpWidget(
        const MaterialApp(home: AddTransactionScreen()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan Bill / Receipt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose from Gallery'));
      await tester.pumpAndSettle();

      expect(find.text('55000'), findsOneWidget);
      expect(find.text('30 Nov 2026'), findsOneWidget);
      expect(find.text('Bank'), findsOneWidget);
      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('Select category'), findsNothing);
    },
  );

  testWidgets(
    'Scanning a PDF bill shows quick-create chip when category is missing and auto-selects it after creation',
    (tester) async {
      const ocrText = '''
Apollo Pharmacy
Date: 05/12/2026
Amount Paid: ₹250
Paid by UPI
''';
      final parsed = const BillParserService().parse(ocrText);
      final fakeScanner = _FakeBillScannerService(parsed);
      serviceLocator.registerSingleton<BillScannerService>(fakeScanner);

      final router = GoRouter(
        initialLocation: AppRoutes.addTransaction.path,
        routes: [
          GoRoute(
            path: AppRoutes.addTransaction.path,
            builder: (_, _) => const AddTransactionScreen(),
          ),
          GoRoute(
            path: AppRoutes.addCategory.path,
            builder: (_, state) {
              final map = state.extra as Map<String, dynamic>;
              return AddCategoryScreen(
                initialType: map['type'] as CategoryType?,
                initialName: map['name'] as String?,
                initialIconKey: map['icon'] as String?,
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan Bill / Receipt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose PDF File'));
      await tester.pumpAndSettle();

      expect(fakeScanner.lastRequestedSource, BillScanSource.pdf);
      expect(find.text('Select category'), findsOneWidget);
      expect(find.text('+ Create "Health" Category'), findsOneWidget);

      // Tap quick-create chip -> opens AddCategoryScreen prefilled with "Health"
      await tester.tap(find.text('+ Create "Health" Category'));
      await tester.pumpAndSettle();

      expect(find.text('Add Category'), findsOneWidget);
      expect(find.text('Health'), findsOneWidget);

      // Tap Save button in AddCategoryScreen
      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      // Returned to AddTransactionScreen with "Health" auto-selected
      expect(find.text('Health'), findsOneWidget);
      expect(find.text('Select category'), findsNothing);
    },
  );
}
