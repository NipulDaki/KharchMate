import 'package:kharch_mate/enum/payment_mode.dart';
import 'package:kharch_mate/models/transaction_item.dart';

/// A candidate transaction parsed offline from a local bank or UPI SMS.
class SmsTransactionDraft {
  const SmsTransactionDraft({
    required this.id,
    required this.amount,
    required this.type,
    required this.paymentMode,
    required this.date,
    required this.sender,
    required this.rawBody,
    this.merchant,
  });

  final String id;
  final double amount;
  final TransactionType type;
  final PaymentMode paymentMode;
  final DateTime date;
  final String sender;
  final String rawBody;
  final String? merchant;

  /// User-facing prompt such as `"Log ₹450 UPI expense?"`.
  String get headline {
    final amountStr = amount.truncateToDouble() == amount
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2);
    final typeLabel = type == TransactionType.income ? 'income' : 'expense';
    return 'Log ₹$amountStr ${paymentMode.displayName} $typeLabel?';
  }
}

/// Offline regex parser for Indian bank, UPI, and card transaction SMS messages.
class SmsTransactionParser {
  const SmsTransactionParser();

  static final RegExp _ignorePattern = RegExp(
    r'\b(otp|one\s*time\s*password|verification\s*code|cvv|pin\s*is|failed|declined|unsuccessful|cancelled|canceled|reversed|refund\s*request|pre-?approved|apply\s*now)\b',
    caseSensitive: false,
  );

  static final RegExp _debitPattern = RegExp(
    r'\b(debited|spent|paid|sent|withdrawn|charged|purchase|txn\s*of|dr)\b',
    caseSensitive: false,
  );

  static final RegExp _creditPattern = RegExp(
    r'\b(credited|received|deposited|cr)\b',
    caseSensitive: false,
  );

  static final RegExp _amountPattern = RegExp(
    r'(?:rs\.?|inr|₹)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _upiPattern = RegExp(
    r'\b(upi|vpa|gpay|google\s*pay|phonepe|paytm|bhim)\b|@[a-z]{2,}',
    caseSensitive: false,
  );

  static final RegExp _cardPattern = RegExp(
    r'\b(card|credit\s*card|debit\s*card|pos|atm)\b',
    caseSensitive: false,
  );

  static final RegExp _merchantPattern = RegExp(
    r'(?:\b(?:to|at|towards|for|info|vpa)\b[:\s-]*)([A-Za-z0-9@._&*\- ]{2,35})',
    caseSensitive: false,
  );

  /// Parses a single SMS into a [SmsTransactionDraft], or returns `null` if it
  /// is not a valid financial transaction alert.
  SmsTransactionDraft? parse({
    required String id,
    required String body,
    String sender = '',
    DateTime? date,
  }) {
    final trimmed = body.trim();
    if (trimmed.isEmpty) return null;
    if (_ignorePattern.hasMatch(trimmed)) return null;

    final isDebit = _debitPattern.hasMatch(trimmed);
    final isCredit = _creditPattern.hasMatch(trimmed);
    if (!isDebit && !isCredit) return null;

    final amountMatch = _amountPattern.firstMatch(trimmed);
    if (amountMatch == null) return null;

    final rawAmount = amountMatch.group(1)?.replaceAll(',', '') ?? '';
    final amount = double.tryParse(rawAmount);
    if (amount == null || amount <= 0) return null;

    final type = (isDebit && !isCredit)
        ? TransactionType.expense
        : (isCredit && !isDebit)
            ? TransactionType.income
            : TransactionType.expense;

    final PaymentMode paymentMode;
    if (_upiPattern.hasMatch(trimmed)) {
      paymentMode = PaymentMode.upi;
    } else if (_cardPattern.hasMatch(trimmed)) {
      paymentMode = PaymentMode.card;
    } else {
      paymentMode = PaymentMode.bank;
    }

    final merchant = _extractMerchant(trimmed);

    return SmsTransactionDraft(
      id: id,
      amount: amount,
      type: type,
      paymentMode: paymentMode,
      date: date ?? DateTime.now(),
      sender: sender.trim(),
      rawBody: trimmed,
      merchant: merchant,
    );
  }

  String? _extractMerchant(String body) {
    final match = _merchantPattern.firstMatch(body);
    if (match == null) return null;

    var candidate = match.group(1)?.trim() ?? '';
    // Stop at common trailing SMS phrases.
    candidate = candidate
        .split(
          RegExp(
            r'\b(on|via|ref|utr|avl|bal|not|if|call|sms)\b',
            caseSensitive: false,
          ),
        )
        .first
        .trim();
    candidate = candidate.replaceAll(RegExp(r'^[-:.\s]+|[-:.\s]+$'), '');
    if (candidate.length < 2) return null;
    return candidate;
  }
}
