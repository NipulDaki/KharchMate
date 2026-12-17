import 'package:kharch_mate/enum/payment_mode.dart';
import 'package:kharch_mate/models/transaction_item.dart';

/// Structured data extracted from a scanned bill, receipt, or payslip.
class ScannedBillData {
  final double? amount;
  final TransactionType? type;
  final DateTime? date;
  final PaymentMode? paymentMode;
  final String? merchantOrNote;
  final List<String> categoryHints;
  final String? suggestedCategoryName;
  final String? suggestedCategoryIcon;
  final String? imagePath;
  final String rawText;

  const ScannedBillData({
    this.amount,
    this.type,
    this.date,
    this.paymentMode,
    this.merchantOrNote,
    this.categoryHints = const [],
    this.suggestedCategoryName,
    this.suggestedCategoryIcon,
    this.imagePath,
    required this.rawText,
  });

  bool get hasUsefulData =>
      amount != null ||
      date != null ||
      paymentMode != null ||
      (merchantOrNote != null && merchantOrNote!.trim().isNotEmpty) ||
      categoryHints.isNotEmpty;

  ScannedBillData copyWith({
    double? amount,
    TransactionType? type,
    DateTime? date,
    PaymentMode? paymentMode,
    String? merchantOrNote,
    List<String>? categoryHints,
    String? suggestedCategoryName,
    String? suggestedCategoryIcon,
    String? imagePath,
    String? rawText,
  }) {
    return ScannedBillData(
      amount: amount ?? this.amount,
      type: type ?? this.type,
      date: date ?? this.date,
      paymentMode: paymentMode ?? this.paymentMode,
      merchantOrNote: merchantOrNote ?? this.merchantOrNote,
      categoryHints: categoryHints ?? this.categoryHints,
      suggestedCategoryName:
          suggestedCategoryName ?? this.suggestedCategoryName,
      suggestedCategoryIcon:
          suggestedCategoryIcon ?? this.suggestedCategoryIcon,
      imagePath: imagePath ?? this.imagePath,
      rawText: rawText ?? this.rawText,
    );
  }
}
