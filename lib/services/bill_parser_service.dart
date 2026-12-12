import 'package:kharch_mate/enum/payment_mode.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/scanned_bill_data.dart';
import 'package:kharch_mate/models/transaction_item.dart';

/// Pure-Dart parser that extracts structured transaction data from raw OCR text
/// and matches inferred category hints strictly against existing DB categories.
class BillParserService {
  const BillParserService();

  static const Map<String, List<String>> _categoryKeywordGroups = {
    // Expense groups
    'food': [
      'swiggy',
      'zomato',
      'restaurant',
      'cafe',
      'coffee',
      'starbucks',
      'mcdonald',
      'kfc',
      'domino',
      'pizza',
      'burger',
      'biryani',
      'bakery',
      'bistro',
      'diner',
      'food',
      'dining',
      'lunch',
      'dinner',
      'breakfast',
      'beverages',
      'dhaba',
      'sweets',
      'eatery',
      'canteen',
    ],
    'groceries': [
      'grocery',
      'groceries',
      'supermarket',
      'bigbasket',
      'blinkit',
      'zepto',
      'instamart',
      'dmart',
      'd-mart',
      'reliance fresh',
      'more supermarket',
      'vegetables',
      'fruits',
      'kirana',
      'dairy',
    ],
    'transport': [
      'uber',
      'ola',
      'rapido',
      'petrol',
      'diesel',
      'fuel',
      'indian oil',
      'indianoil',
      'bharat petroleum',
      'hpcl',
      'metro',
      'irctc',
      'railway',
      'cab',
      'taxi',
      'toll',
      'fastag',
      'parking',
      'transport',
      'commute',
      'bus ticket',
      'auto fare',
    ],
    'shopping': [
      'amazon',
      'flipkart',
      'myntra',
      'ajio',
      'nykaa',
      'zudio',
      'westside',
      'pantaloons',
      'max fashion',
      'apparel',
      'clothing',
      'garments',
      'footwear',
      'shoes',
      'croma',
      'reliance digital',
      'lifestyle',
      'shopping',
      'fashion',
    ],
    'rent': [
      'rent',
      'house rent',
      'monthly rent',
      'lease',
      'landlord',
      'tenancy',
      'apartment rent',
      'flat rent',
      'pg rent',
      'hostel rent',
    ],
    'bills': [
      'electricity',
      'power bill',
      'bescom',
      'tata power',
      'mseb',
      'torrent power',
      'water bill',
      'gas bill',
      'piped gas',
      'broadband',
      'jiofiber',
      'airtel',
      'act fibernet',
      'wifi',
      'internet',
      'recharge',
      'postpaid',
      'prepaid',
      'dth',
      'utility',
      'utilities',
      'electric bill',
    ],
    'health': [
      'pharmacy',
      'medical',
      'medicine',
      'apollo pharmacy',
      'medplus',
      'pharmeasy',
      '1mg',
      'hospital',
      'clinic',
      'doctor',
      'diagnostic',
      'pathology',
      'chemist',
      'healthcare',
      'health',
    ],
    'entertainment': [
      'pvr',
      'inox',
      'bookmyshow',
      'cinema',
      'movie',
      'theatre',
      'theater',
      'netflix',
      'spotify',
      'prime video',
      'hotstar',
      'entertainment',
      'multiplex',
    ],
    'education': [
      'tuition',
      'school',
      'college',
      'university',
      'course',
      'udemy',
      'coursera',
      'stationery',
      'exam fee',
      'education',
      'bookstore',
    ],
    'travel': [
      'hotel',
      'oyo',
      'makemytrip',
      'goibibo',
      'airbnb',
      'resort',
      'booking.com',
      'indigo',
      'air india',
      'flight',
      'boarding pass',
      'travel',
      'lodge',
    ],
    'personal care': [
      'salon',
      'spa',
      'gym',
      'fitness',
      'cult.fit',
      'haircut',
      'grooming',
      'wellness',
      'personal care',
      'parlour',
      'parlor',
    ],
    'insurance': [
      'insurance',
      'premium',
      'policy',
      'lic',
      'mediclaim',
    ],

    // Income groups
    'salary': [
      'salary',
      'payslip',
      'pay slip',
      'payroll',
      'net salary',
      'gross salary',
      'basic pay',
      'hra',
      'ctc',
      'wages',
      'stipend',
      'paycheck',
    ],
    'bonus': [
      'bonus',
      'incentive',
      'performance bonus',
      'annual bonus',
      'ex-gratia',
      'commission',
      'reward',
    ],
    'freelance': [
      'freelance',
      'consulting',
      'retainer',
      'professional fee',
      'client payment',
    ],
    'investment': [
      'dividend',
      'interest credited',
      'fd interest',
      'mutual fund',
      'redemption',
      'capital gain',
      'investment',
    ],
    'gift': [
      'cashback',
      'refund',
      'gift',
      'reimbursement',
    ],
  };

  static const Map<String, List<String>> _groupToCategoryAliases = {
    'food': ['food', 'dining', 'restaurant', 'eat', 'meal', 'cafe'],
    'groceries': ['grocer', 'supermarket', 'mart', 'vegetable', 'fruit'],
    'transport': ['transport', 'travel', 'fuel', 'petrol', 'cab', 'commute', 'vehicle', 'car'],
    'shopping': ['shopping', 'shop', 'cloth', 'apparel', 'fashion', 'retail'],
    'rent': ['rent', 'housing', 'house', 'home', 'apartment', 'flat'],
    'bills': ['bill', 'utility', 'utilities', 'electric', 'water', 'internet', 'wifi', 'recharge', 'phone'],
    'health': ['health', 'medical', 'medicine', 'pharmacy', 'doctor', 'hospital'],
    'entertainment': ['entertain', 'movie', 'cinema', 'ott', 'gaming'],
    'education': ['educat', 'school', 'college', 'tuition', 'course', 'book'],
    'travel': ['travel', 'trip', 'flight', 'hotel', 'vacation', 'holiday'],
    'personal care': ['personal care', 'salon', 'spa', 'gym', 'fitness', 'wellness', 'beauty'],
    'insurance': ['insur', 'policy', 'shield'],
    'salary': ['salary', 'payroll', 'payslip', 'wage', 'paycheck'],
    'bonus': ['bonus', 'incentive', 'reward', 'commission'],
    'freelance': ['freelance', 'consulting', 'work', 'client'],
    'investment': ['invest', 'dividend', 'interest', 'stock', 'mutual'],
    'gift': ['gift', 'cashback', 'refund', 'reimbursement'],
  };

  static const Map<String, ({String label, String icon})> _groupDisplayMeta = {
    'food': (label: 'Food', icon: 'fastfood'),
    'groceries': (label: 'Groceries', icon: 'shopping_cart'),
    'transport': (label: 'Transport', icon: 'directions_car'),
    'shopping': (label: 'Shopping', icon: 'shopping_bag'),
    'rent': (label: 'Rent', icon: 'home'),
    'bills': (label: 'Bills', icon: 'receipt_long'),
    'health': (label: 'Health', icon: 'medical_services'),
    'entertainment': (label: 'Entertainment', icon: 'sports_esports'),
    'education': (label: 'Education', icon: 'school'),
    'travel': (label: 'Travel', icon: 'flight'),
    'personal care': (label: 'Personal Care', icon: 'spa'),
    'insurance': (label: 'Insurance', icon: 'shield'),
    'salary': (label: 'Salary', icon: 'account_balance_wallet'),
    'bonus': (label: 'Bonus', icon: 'stars'),
    'freelance': (label: 'Freelance', icon: 'laptop_mac'),
    'investment': (label: 'Investment', icon: 'trending_up'),
    'gift': (label: 'Gift', icon: 'card_giftcard'),
  };

  /// Parses raw OCR text from a bill/receipt/payslip into [ScannedBillData].
  ScannedBillData parse(String rawText, {String? imagePath}) {
    final normalizedLines = rawText
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    final type = _detectTransactionType(rawText);
    final amount = _extractAmount(normalizedLines);
    final date = _extractDate(normalizedLines, rawText);
    final paymentMode = _extractPaymentMode(rawText);
    final merchantOrNote = _extractMerchantOrNote(normalizedLines, type);
    final categoryHints = _extractCategoryHints(rawText, type);
    final topMeta = categoryHints.isNotEmpty
        ? _groupDisplayMeta[categoryHints.first]
        : null;

    return ScannedBillData(
      amount: amount,
      type: type,
      date: date,
      paymentMode: paymentMode,
      merchantOrNote: merchantOrNote,
      categoryHints: categoryHints,
      suggestedCategoryName: topMeta?.label,
      suggestedCategoryIcon: topMeta?.icon,
      imagePath: imagePath,
      rawText: rawText,
    );
  }

  /// Matches [billData] against the user's [availableCategories].
  ///
  /// Returns the best matching [CategoryModel] if present, or `null` if no
  /// matching category exists in [availableCategories].
  CategoryModel? matchCategory(
    ScannedBillData billData,
    List<CategoryModel> availableCategories,
  ) {
    if (availableCategories.isEmpty) return null;

    final sanitizedText = _sanitizeBoilerplate(billData.rawText.toLowerCase());
    final targetType = billData.type ?? TransactionType.expense;

    final filteredCategories = availableCategories.where((cat) {
      if (cat.type == CategoryType.both) return true;
      return targetType == TransactionType.income
          ? cat.type == CategoryType.income
          : cat.type == CategoryType.expense;
    }).toList();

    if (filteredCategories.isEmpty) return null;

    // 1. Direct match against category hints (inferred groups).
    for (final hint in billData.categoryHints) {
      // 1a. Exact case-insensitive category name match.
      for (final cat in filteredCategories) {
        if (cat.name.trim().toLowerCase() == hint.toLowerCase()) {
          return cat;
        }
      }

      // 1b. Alias match against existing category names (handles custom names
      // such as "Food & Dining", "Medical & Pharmacy", "Electricity Bill").
      final aliases = _groupToCategoryAliases[hint] ?? [hint];
      for (final cat in filteredCategories) {
        final catName = cat.name.trim().toLowerCase();
        if (_isGenericOtherCategory(catName)) continue;
        for (final alias in aliases) {
          if (_containsWordOrStem(catName, alias)) {
            return cat;
          }
        }
      }
    }

    // 2. Direct word-boundary match of a user's existing category name
    // inside the sanitized OCR text (helpful for custom categories like "Gym", "Coffee").
    CategoryModel? bestDirectMatch;
    var bestLength = 0;
    for (final cat in filteredCategories) {
      final catName = cat.name.trim().toLowerCase();
      if (catName.length < 3 || _isGenericOtherCategory(catName)) continue;
      final pattern = RegExp(
        '(?<![a-z0-9])${RegExp.escape(catName)}(?![a-z0-9])',
        caseSensitive: false,
      );
      if (pattern.hasMatch(sanitizedText) && catName.length > bestLength) {
        bestDirectMatch = cat;
        bestLength = catName.length;
      }
    }

    return bestDirectMatch;
  }

  bool _isGenericOtherCategory(String lowerName) {
    return lowerName == 'other' ||
        lowerName == 'others' ||
        lowerName == 'misc' ||
        lowerName == 'miscellaneous';
  }

  bool _containsWordOrStem(String text, String token) {
    if (token.contains(' ')) {
      return text.contains(token);
    }
    return text.contains(token);
  }

  String _sanitizeBoilerplate(String lowerText) {
    return lowerText
        .replaceAll(RegExp(r'thank\s+you\s+for\s+shopping\b[^\n]*'), ' ')
        .replaceAll(RegExp(r'thanks\s+for\s+shopping\b[^\n]*'), ' ')
        .replaceAll(RegExp(r'happy\s+shopping\b[^\n]*'), ' ')
        .replaceAll(RegExp(r'visit\s+again\b[^\n]*'), ' ');
  }

  TransactionType _detectTransactionType(String rawText) {
    final lower = rawText.toLowerCase();

    var incomeScore = 0;
    var expenseScore = 0;

    const strongIncomeTerms = [
      'payslip',
      'pay slip',
      'salary slip',
      'net salary',
      'gross salary',
      'net pay',
      'salary credited',
      'amount credited',
      'payment received',
      'credit advice',
      'earnings',
      'deductions',
      'employer',
      'employee id',
      'bonus payout',
      'dividend',
      'interest credited',
      'refund processed',
    ];

    const strongExpenseTerms = [
      'tax invoice',
      'cash memo',
      'grand total',
      'sub total',
      'subtotal',
      'cgst',
      'sgst',
      'igst',
      'gstin',
      'mrp',
      'qty',
      'bill no',
      'receipt no',
      'order id',
      'paid via',
      'amount paid',
      'change due',
      'table no',
      'waiter',
    ];

    for (final term in strongIncomeTerms) {
      if (lower.contains(term)) incomeScore += 2;
    }
    if (RegExp(r'\b(salary|credited|payout|stipend|reimbursement)\b')
        .hasMatch(lower)) {
      incomeScore += 1;
    }

    for (final term in strongExpenseTerms) {
      if (lower.contains(term)) expenseScore += 2;
    }
    if (RegExp(r'\b(total|bill|invoice|receipt|tax|discount)\b')
        .hasMatch(lower)) {
      expenseScore += 1;
    }

    if (incomeScore > expenseScore && incomeScore >= 2) {
      return TransactionType.income;
    }
    return TransactionType.expense;
  }

  double? _extractAmount(List<String> lines) {
    double? bestAmount;
    var bestScore = -1;

    final amountRegex = RegExp(
      r'(?:(?:₹|rs\.?|inr|\$|€|£)\s*)?(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{1,2}))?',
      caseSensitive: false,
    );

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final lower = line.toLowerCase();

      // Skip lines that obviously hold IDs, phone numbers, GSTIN, or dates only.
      if (_isNonAmountMetadataLine(lower)) continue;

      final lineWeight = _scoreAmountLine(lower);

      // Handle case where label is on this line and amount is on the next line.
      var targetLine = line;
      var effectiveWeight = lineWeight;
      if (lineWeight >= 5 && !_hasNumericCandidate(line) && i + 1 < lines.length) {
        targetLine = lines[i + 1];
      }

      final matches = amountRegex.allMatches(targetLine);
      for (final match in matches) {
        final fullMatch = match.group(0) ?? '';
        final intPart = (match.group(1) ?? '').replaceAll(',', '');
        final decPart = match.group(2);

        // Skip percentages (e.g., 18%, 5.0%).
        final endIndex = match.end;
        if (endIndex < targetLine.length &&
            targetLine.substring(endIndex).trimLeft().startsWith('%')) {
          continue;
        }

        // Skip date/time fragments (e.g., 08/12/2026 or 14:30).
        if (_isPartOfDateOrTime(targetLine, match.start, match.end)) {
          continue;
        }

        // Skip plain long integers (>= 6 digits) without decimal or currency symbol
        // (typically invoice numbers, phone numbers, PIN codes).
        final hasCurrencySymbol = RegExp(
          r'(₹|rs\.?|inr|\$|€|£)',
          caseSensitive: false,
        ).hasMatch(fullMatch);
        if (decPart == null && !hasCurrencySymbol && intPart.length >= 6) {
          continue;
        }

        final valueStr = decPart != null ? '$intPart.$decPart' : intPart;
        final value = double.tryParse(valueStr);
        if (value == null || value <= 0 || value > 10000000) continue;

        var score = effectiveWeight;
        if (hasCurrencySymbol) score += 2;
        if (decPart != null) score += 1;
        // Prefer amounts appearing later in the bill when scores tie
        // (totals are typically near the bottom).
        if (score > bestScore ||
            (score == bestScore && bestAmount != null && value >= bestAmount)) {
          bestScore = score;
          bestAmount = value;
        }
      }
    }

    return bestAmount;
  }

  bool _isNonAmountMetadataLine(String lower) {
    if (RegExp(r'\b(gstin|tin|fssai|pan|cin|hsn|sac|ifsc|utr|rrn)\b')
        .hasMatch(lower)) {
      return true;
    }
    if (RegExp(r'\b(tel|ph|phone|mob|mobile|call|helpline)\b')
        .hasMatch(lower)) {
      return true;
    }
    if (RegExp(r'\b(invoice no|bill no|receipt no|order id|order no|txn id|ref no)\b')
        .hasMatch(lower)) {
      return true;
    }
    return false;
  }

  bool _hasNumericCandidate(String line) {
    return RegExp(r'\d').hasMatch(line);
  }

  bool _isPartOfDateOrTime(String line, int start, int end) {
    final before = start > 0 ? line[start - 1] : '';
    final after = end < line.length ? line[end] : '';
    if (before == '/' ||
        before == '-' ||
        before == ':' ||
        after == '/' ||
        after == '-' ||
        after == ':') {
      return true;
    }
    return false;
  }

  int _scoreAmountLine(String lower) {
    // Disqualify / heavily penalize subtotal, tax, savings, or quantity lines.
    if (RegExp(
      r'\b(subtotal|sub total|sub-total|discount|saved|savings|you save|cgst|sgst|igst|vat|qty|quantity|items|units|round off|rounding)\b',
    ).hasMatch(lower)) {
      return 0;
    }

    if (RegExp(
      r'\b(grand total|net payable|total payable|amount payable|amount paid|net salary|net pay|take home|final amount|bill amount|total amount|you paid|balance due|net total)\b',
    ).hasMatch(lower)) {
      return 10;
    }

    if (RegExp(r'\b(total|payable|paid|amount|net|gross)\b').hasMatch(lower)) {
      return 6;
    }

    return 2;
  }

  DateTime? _extractDate(List<String> lines, String rawText) {
    // Prioritize lines mentioning "date" or "dated".
    final prioritizedLines = <String>[
      ...lines.where((l) => l.toLowerCase().contains('date')),
      rawText,
    ];

    for (final text in prioritizedLines) {
      final parsed = _tryParseDateFromText(text);
      if (parsed != null) return parsed;
    }
    return null;
  }

  DateTime? _tryParseDateFromText(String text) {
    // 1. yyyy-MM-dd or yyyy/MM/dd
    final isoMatch = RegExp(
      r'\b(20\d{2})[-/](0?[1-9]|1[0-2])[-/](0?[1-9]|[12]\d|3[01])\b',
    ).firstMatch(text);
    if (isoMatch != null) {
      final year = int.parse(isoMatch.group(1)!);
      final month = int.parse(isoMatch.group(2)!);
      final day = int.parse(isoMatch.group(3)!);
      final candidate = _validDate(year, month, day);
      if (candidate != null) return candidate;
    }

    // 2. dd/MM/yyyy, dd-MM-yyyy, dd.MM.yyyy (or 2-digit year yy)
    final dmyMatch = RegExp(
      r'\b(0?[1-9]|[12]\d|3[01])[-/.](0?[1-9]|1[0-2])[-/.]((?:20)?\d{2})\b',
    ).firstMatch(text);
    if (dmyMatch != null) {
      final day = int.parse(dmyMatch.group(1)!);
      final month = int.parse(dmyMatch.group(2)!);
      final rawYear = dmyMatch.group(3)!;
      final year = rawYear.length == 2 ? 2000 + int.parse(rawYear) : int.parse(rawYear);
      final candidate = _validDate(year, month, day);
      if (candidate != null) return candidate;
    }

    // 3. dd MMM yyyy or dd-MMM-yyyy (e.g., 08 Dec 2026, 8 December 2026)
    const months = {
      'jan': 1,
      'january': 1,
      'feb': 2,
      'february': 2,
      'mar': 3,
      'march': 3,
      'apr': 4,
      'april': 4,
      'may': 5,
      'jun': 6,
      'june': 6,
      'jul': 7,
      'july': 7,
      'aug': 8,
      'august': 8,
      'sep': 9,
      'sept': 9,
      'september': 9,
      'oct': 10,
      'october': 10,
      'nov': 11,
      'november': 11,
      'dec': 12,
      'december': 12,
    };

    final namedMonthFirst = RegExp(
      r'\b(0?[1-9]|[12]\d|3[01])[\s,-]+([A-Za-z]{3,9})[\s,-]+((?:20)?\d{2})\b',
    ).firstMatch(text);
    if (namedMonthFirst != null) {
      final day = int.parse(namedMonthFirst.group(1)!);
      final monthName = namedMonthFirst.group(2)!.toLowerCase();
      final rawYear = namedMonthFirst.group(3)!;
      final month = months[monthName];
      if (month != null) {
        final year = rawYear.length == 2 ? 2000 + int.parse(rawYear) : int.parse(rawYear);
        final candidate = _validDate(year, month, day);
        if (candidate != null) return candidate;
      }
    }

    // 4. MMM dd, yyyy (e.g., Dec 08, 2026)
    final mdyNamed = RegExp(
      r'\b([A-Za-z]{3,9})\s+(0?[1-9]|[12]\d|3[01])[\s,]+((?:20)?\d{2})\b',
    ).firstMatch(text);
    if (mdyNamed != null) {
      final monthName = mdyNamed.group(1)!.toLowerCase();
      final day = int.parse(mdyNamed.group(2)!);
      final rawYear = mdyNamed.group(3)!;
      final month = months[monthName];
      if (month != null) {
        final year = rawYear.length == 2 ? 2000 + int.parse(rawYear) : int.parse(rawYear);
        final candidate = _validDate(year, month, day);
        if (candidate != null) return candidate;
      }
    }

    return null;
  }

  DateTime? _validDate(int year, int month, int day) {
    if (year < 2000 || year > 2100) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    final dt = DateTime(year, month, day);
    if (dt.year != year || dt.month != month || dt.day != day) return null;
    return dt;
  }

  PaymentMode? _extractPaymentMode(String rawText) {
    final lower = rawText.toLowerCase();
    if (RegExp(r'\b(upi|gpay|google\s*pay|phonepe|paytm|bhim|qr\s*pay|vpa)\b')
        .hasMatch(lower)) {
      return PaymentMode.upi;
    }
    if (RegExp(
      r'\b(credit\s*card|debit\s*card|visa|mastercard|rupay|amex|card\s*payment|paid\s*by\s*card|pos)\b',
    ).hasMatch(lower)) {
      return PaymentMode.card;
    }
    if (RegExp(
      r'\b(neft|imps|rtgs|net\s*banking|netbanking|bank\s*transfer|a/c|account\s*transfer|cheque)\b',
    ).hasMatch(lower)) {
      return PaymentMode.bank;
    }
    if (RegExp(r'\b(cash\s*tendered|paid\s*in\s*cash|by\s*cash|cash\s*memo|cash)\b')
        .hasMatch(lower)) {
      return PaymentMode.cash;
    }
    return null;
  }

  String? _extractMerchantOrNote(List<String> lines, TransactionType type) {
    for (final line in lines.take(6)) {
      final trimmed = line.trim();
      final lower = trimmed.toLowerCase();

      if (trimmed.length < 3) continue;
      if (RegExp(
        r'^(tax\s*invoice|invoice|receipt|cash\s*memo|bill\s*of\s*supply|welcome|original|duplicate|customer\s*copy)$',
      ).hasMatch(lower)) {
        continue;
      }
      if (RegExp(r'\b(gstin|fssai|tel|phone|mob|date|bill\s*no|invoice\s*no)\b')
          .hasMatch(lower)) {
        continue;
      }
      if (RegExp(r'^[\d\s\-/+().:]+$').hasMatch(trimmed)) continue;
      if (!RegExp(r'[a-zA-Z]').hasMatch(trimmed)) continue;

      final cleaned = trimmed.length > 60 ? trimmed.substring(0, 60).trim() : trimmed;
      return cleaned;
    }
    return type == TransactionType.income ? 'Scanned income document' : null;
  }

  List<String> _extractCategoryHints(String rawText, TransactionType type) {
    final sanitized = _sanitizeBoilerplate(rawText.toLowerCase());
    final scores = <String, int>{};

    const expenseGroups = {
      'food',
      'groceries',
      'transport',
      'shopping',
      'rent',
      'bills',
      'health',
      'entertainment',
      'education',
      'travel',
      'personal care',
      'insurance',
    };
    const incomeGroups = {
      'salary',
      'bonus',
      'freelance',
      'investment',
      'gift',
    };

    final allowedGroups =
        type == TransactionType.income ? incomeGroups : expenseGroups;

    for (final entry in _categoryKeywordGroups.entries) {
      if (!allowedGroups.contains(entry.key)) continue;
      var groupScore = 0;
      for (final keyword in entry.value) {
        final pattern = RegExp(
          '(?<![a-z0-9])${RegExp.escape(keyword)}(?![a-z0-9])',
          caseSensitive: false,
        );
        final matches = pattern.allMatches(sanitized).length;
        if (matches > 0) {
          groupScore += matches;
        }
      }
      if (groupScore > 0) {
        scores[entry.key] = groupScore;
      }
    }

    final sorted = scores.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return sorted.map((e) => e.key).toList();
  }
}
