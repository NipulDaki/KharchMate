import 'package:flutter_test/flutter_test.dart';
import 'package:kharch_mate/enum/payment_mode.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/services/bill_parser_service.dart';

void main() {
  const parser = BillParserService();

  final expenseCategories = [
    CategoryModel(
      id: 1,
      name: 'Rent',
      type: CategoryType.expense,
      icon: 'home',
      color: '#26A69A',
      isDefault: true,
      createdAt: DateTime(2025, 1, 1),
    ),
    CategoryModel(
      id: 2,
      name: 'Food',
      type: CategoryType.expense,
      icon: 'fastfood',
      color: '#FF9800',
      isDefault: true,
      createdAt: DateTime(2025, 1, 1),
    ),
    CategoryModel(
      id: 3,
      name: 'Transport',
      type: CategoryType.expense,
      icon: 'directions_car',
      color: '#42A5F5',
      isDefault: true,
      createdAt: DateTime(2025, 1, 1),
    ),
    CategoryModel(
      id: 4,
      name: 'Shopping',
      type: CategoryType.expense,
      icon: 'shopping_bag',
      color: '#7E57C2',
      isDefault: true,
      createdAt: DateTime(2025, 1, 1),
    ),
  ];

  final incomeCategories = [
    CategoryModel(
      id: 5,
      name: 'Salary',
      type: CategoryType.income,
      icon: 'account_balance_wallet',
      color: '#1A6C45',
      isDefault: true,
      createdAt: DateTime(2025, 1, 1),
    ),
    CategoryModel(
      id: 6,
      name: 'Bonus',
      type: CategoryType.income,
      icon: 'stars',
      color: '#E91E63',
      isDefault: true,
      createdAt: DateTime(2025, 1, 1),
    ),
  ];

  group('BillParserService.parse', () {
    test('extracts expense receipt amount, date, UPI payment mode, merchant, and food hint', () {
      const ocrText = '''
Spice Garden Restaurant
GSTIN: 27AABCU9603R1ZM
Tel: 9876543210
Bill No: INV-2026-1092
Date: 08/12/2026
Paneer Tikka   320.00
Butter Naan    120.00
Subtotal       440.00
CGST 2.5%       11.00
SGST 2.5%       11.00
Grand Total    ₹462.00
Paid via GPay UPI
Thank you for shopping with us!
''';

      final parsed = parser.parse(ocrText, imagePath: '/tmp/bill.jpg');

      expect(parsed.type, TransactionType.expense);
      expect(parsed.amount, 462.00);
      expect(parsed.date, DateTime(2026, 12, 8));
      expect(parsed.paymentMode, PaymentMode.upi);
      expect(parsed.merchantOrNote, 'Spice Garden Restaurant');
      expect(parsed.categoryHints, contains('food'));

      final matched = parser.matchCategory(parsed, expenseCategories);
      expect(matched?.name, 'Food');
    });

    test('extracts income payslip data and matches Salary category', () {
      const ocrText = '''
Acme Tech Pvt Ltd
PAYSLIP FOR NOVEMBER 2026
Employee ID: EMP1042
Pay Date: 30 Nov 2026
Basic Pay        60,000.00
HRA              24,000.00
Deductions        4,500.00
Net Salary       ₹79,500.00
Credited via NEFT Bank Transfer
''';

      final parsed = parser.parse(ocrText);

      expect(parsed.type, TransactionType.income);
      expect(parsed.amount, 79500.00);
      expect(parsed.date, DateTime(2026, 11, 30));
      expect(parsed.paymentMode, PaymentMode.bank);

      final matched = parser.matchCategory(parsed, incomeCategories);
      expect(matched?.name, 'Salary');
    });

    test('returns null category when inferred category is absent from user categories', () {
      const ocrText = '''
Apollo Pharmacy
Tax Invoice
Date: 2026-12-05
Paracetamol 650mg   35.00
Vitamin D3         215.00
Amount Payable     Rs. 250.00
Paid by Credit Card
''';

      final parsed = parser.parse(ocrText);

      expect(parsed.type, TransactionType.expense);
      expect(parsed.amount, 250.00);
      expect(parsed.date, DateTime(2026, 12, 5));
      expect(parsed.paymentMode, PaymentMode.card);
      expect(parsed.categoryHints, contains('health'));
      expect(parsed.suggestedCategoryName, 'Health');
      expect(parsed.suggestedCategoryIcon, 'medical_services');

      // Default expenseCategories does NOT contain Health/Medical.
      final matched = parser.matchCategory(parsed, expenseCategories);
      expect(matched, isNull);
    });

    test('auto-selects custom category when user has added matching category', () {
      const ocrText = '''
Apollo Pharmacy
Date: 05-12-2026
Medicine Total  Rs. 540.50
''';

      final withMedical = [
        ...expenseCategories,
        CategoryModel(
          id: 99,
          name: 'Medical & Health',
          type: CategoryType.expense,
          icon: 'medical_services',
          color: '#EF5350',
          isDefault: false,
          createdAt: DateTime(2025, 1, 1),
        ),
      ];

      final parsed = parser.parse(ocrText);
      final matched = parser.matchCategory(parsed, withMedical);
      expect(matched?.id, 99);
      expect(matched?.name, 'Medical & Health');
    });

    test('returns null category for income document when matching category does not exist', () {
      const ocrText = '''
Client Payment Received
Freelance Consulting Invoice
Date: Dec 04, 2026
Amount Credited: ₹15,000.00
''';

      final parsed = parser.parse(ocrText);

      expect(parsed.type, TransactionType.income);
      expect(parsed.amount, 15000.00);
      expect(parsed.date, DateTime(2026, 12, 4));

      // incomeCategories only has Salary and Bonus (no Freelance).
      final matched = parser.matchCategory(parsed, incomeCategories);
      expect(matched, isNull);
    });
  });
}
