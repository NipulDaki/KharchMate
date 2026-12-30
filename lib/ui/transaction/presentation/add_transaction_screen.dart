import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/enum/payment_mode.dart';
import 'package:kharch_mate/extension/theme_extension.dart';
import 'package:kharch_mate/helper/coach_mark_helper.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/recurring_transaction.dart';
import 'package:kharch_mate/models/scanned_bill_data.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/resources/app_colors.dart';
import 'package:kharch_mate/resources/app_dimension.dart';
import 'package:kharch_mate/router/app_routes.dart';
import 'package:kharch_mate/services/analytics_service.dart';
import 'package:kharch_mate/services/bill_scanner_service.dart';
import 'package:kharch_mate/services/budget_alert_service.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';
import 'package:kharch_mate/widgets/app_text_button.dart';
import 'package:kharch_mate/widgets/dashboard_banner_ad_widget.dart';
import 'package:kharch_mate/widgets/receipt_preview_dialog.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';

/// Optional launch arguments for [AddTransactionScreen] when opened from
/// app shortcuts, home screen widgets, or prefilled SMS drafts.
class AddTransactionLaunchArgs {
  const AddTransactionLaunchArgs({
    this.initialTransaction,
    this.initialType,
    this.autoScanBill = false,
  });

  final TransactionItem? initialTransaction;
  final TransactionType? initialType;
  final bool autoScanBill;
}

class AddTransactionScreen extends StatefulWidget {
  final TransactionItem? initialTransaction;
  final TransactionType? initialType;
  final bool autoScanBill;

  const AddTransactionScreen({
    super.key,
    this.initialTransaction,
    this.initialType,
    this.autoScanBill = false,
  });

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _recurringTitleController =
      TextEditingController();
  final FocusNode _amountFocusNode = FocusNode();
  final FocusNode _noteFocusNode = FocusNode();

  late final DatabaseService _dbService;
  late final BillScannerService _billScannerService;

  bool get isEditing => widget.initialTransaction != null;

  TransactionType _selectedType = TransactionType.expense;
  CategoryModel? _selectedCategory;
  List<CategoryModel> _categories = [];
  DateTime _selectedDate = DateTime.now();
  PaymentMode? _selectedPaymentMode;
  String _currencySymbol = '₹';
  StreamSubscription<UserProfile>? _userProfileSubscription;

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isScanningBill = false;
  String? _receiptImagePath;
  String? _scanBannerMessage;
  bool _scanCategoryMissing = false;
  String? _suggestedCategoryName;
  String? _suggestedCategoryIcon;
  bool _isRecurring = false;
  RecurringFrequency _recurringFrequency = RecurringFrequency.monthly;
  bool _recurringAutoLog = true;
  bool _recurringReminder = true;
  String? _categoryError;
  String? _paymentMethodError;

  // Coach Mark Targets
  final GlobalKey _keyTypeToggle = GlobalKey();
  final GlobalKey _keyAmount = GlobalKey();
  final GlobalKey _keyCategory = GlobalKey();
  final GlobalKey _keyPaymentMode = GlobalKey();
  final GlobalKey _keySaveButton = GlobalKey();

  @override
  void initState() {
    super.initState();
    _dbService = serviceLocator<DatabaseService>();
    _billScannerService = serviceLocator.isRegistered<BillScannerService>()
        ? serviceLocator<BillScannerService>()
        : BillScannerService();
    if (widget.initialTransaction != null) {
      final tx = widget.initialTransaction!;
      _selectedType = tx.type;
      _amountController.text = tx.amount.toStringAsFixed(
        tx.amount.truncateToDouble() == tx.amount ? 0 : 2,
      );
      _selectedDate = tx.date;
      _noteController.text = tx.note ?? '';
      _receiptImagePath = tx.receiptImagePath;
      if (tx.paymentMethodName != null) {
        _selectedPaymentMode = PaymentMode.fromString(tx.paymentMethodName!);
      }
    } else if (widget.initialType != null) {
      _selectedType = widget.initialType!;
    }
    _loadInitialData();
    _userProfileSubscription = _dbService.onUserProfileChanged.listen((
      profile,
    ) {
      if (mounted && profile.currencySymbol.isNotEmpty) {
        setState(() {
          _currencySymbol = profile.currencySymbol;
        });
      }
    });

    if (widget.autoScanBill) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _showScanSourceSheet();
        }
      });
    } else if (!isEditing) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _initTransactionCoachMarks();
      });
    }
  }

  void _initTransactionCoachMarks({bool force = false}) {
    CoachMarkHelper.showTutorial(
      context: context,
      storageKey: SecureStorageService.keyCoachMarkAddTransaction,
      forceShow: force,
      targets: [
        CoachMarkHelper.createTarget(
          identify: 'tx_type_toggle',
          keyTarget: _keyTypeToggle,
          title: 'Expense or Income Switcher',
          description: 'Select Expense (red) to record daily spending, or switch to Income (green) to log salary, gifts, or investments.',
          stepIndex: 1,
          totalSteps: 5,
          icon: Icons.swap_horiz_rounded,
          align: ContentAlign.bottom,
        ),
        CoachMarkHelper.createTarget(
          identify: 'tx_amount',
          keyTarget: _keyAmount,
          title: 'Enter Transaction Amount',
          description: 'Type how much you spent or received. Your configured currency symbol updates automatically.',
          stepIndex: 2,
          totalSteps: 5,
          icon: Icons.currency_rupee_rounded,
          align: ContentAlign.bottom,
        ),
        CoachMarkHelper.createTarget(
          identify: 'tx_category',
          keyTarget: _keyCategory,
          title: 'Choose Category',
          description: 'Pick an expense or income category. You can also scroll to the end and tap "+ Add" to create a custom category.',
          stepIndex: 3,
          totalSteps: 5,
          icon: Icons.category_rounded,
          align: ContentAlign.bottom,
        ),
        CoachMarkHelper.createTarget(
          identify: 'tx_payment_mode',
          keyTarget: _keyPaymentMode,
          title: 'Payment Method',
          description: 'Select how money was transferred: Cash, UPI (GPay/PhonePe), Bank Transfer, or Debit/Credit Card.',
          stepIndex: 4,
          totalSteps: 5,
          icon: Icons.payment_rounded,
          align: ContentAlign.top,
        ),
        CoachMarkHelper.createTarget(
          identify: 'tx_save',
          keyTarget: _keySaveButton,
          title: 'Save Transaction',
          description: 'Tap Save to record this entry and immediately update your wallet balance, monthly budget, and reports.',
          stepIndex: 5,
          totalSteps: 5,
          icon: Icons.check_circle_rounded,
          align: ContentAlign.top,
        ),
      ],
    );
  }

  @override
  void dispose() {
    CoachMarkHelper.dismissActiveTutorial();
    _amountController.dispose();
    _noteController.dispose();
    _recurringTitleController.dispose();
    _amountFocusNode.dispose();
    _noteFocusNode.dispose();
    _userProfileSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    try {
      final user = await _dbService.getUserProfile();
      if (user != null && user.currencySymbol.isNotEmpty) {
        if (mounted) {
          setState(() {
            _currencySymbol = user.currencySymbol;
          });
        } else {
          _currencySymbol = user.currencySymbol;
        }
      }
      await _dbService.ensurePredefinedCategories();
      await _loadCategoriesForType(_selectedType);
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _loadCategoriesForType(TransactionType type) async {
    setState(() => _isLoading = true);
    try {
      final list = type == TransactionType.expense
          ? await _dbService.getExpenseCategories()
          : await _dbService.getIncomeCategories();

      CategoryModel? preselected;
      if (widget.initialTransaction != null &&
          _selectedCategory == null &&
          widget.initialTransaction!.type == type) {
        final tx = widget.initialTransaction!;
        preselected = list.cast<CategoryModel?>().firstWhere(
          (c) =>
              c?.id == tx.categoryId ||
              c?.name.toLowerCase() == tx.categoryName?.toLowerCase(),
          orElse: () => null,
        );
        if (preselected == null && tx.categoryName != null) {
          preselected = CategoryModel(
            id: tx.categoryId,
            name: tx.categoryName!,
            type: CategoryType.fromString(tx.type.toDbString()),
            icon: tx.categoryIcon ?? 'category',
            color: tx.categoryColor ?? '#4A6CF7',
            isDefault: false,
            createdAt: DateTime.now(),
          );
        }
      }

      if (mounted) {
        setState(() {
          _categories = list;
          if (preselected != null) {
            _selectedCategory = preselected;
          }
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _unfocusInputs() {
    FocusScope.of(context).unfocus();
    _amountFocusNode.unfocus();
    _noteFocusNode.unfocus();
  }

  Future<void> _showScanSourceSheet() async {
    _unfocusInputs();
    if (_isScanningBill) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppDimens.dimen20,
                horizontal: AppDimens.dimen16,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: AppDimens.dimen40,
                      height: AppDimens.dimen4,
                      decoration: BoxDecoration(
                        color: ctx.colors.cardBorder,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDimens.dimen16),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimens.dimen8,
                    ),
                    child: Text(
                      'Scan Bill or Receipt',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: ctx.colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDimens.dimen4),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimens.dimen8,
                    ),
                    child: Text(
                      'Processed 100% on your device. Prefills amount, date, category & note.',
                      style: TextStyle(
                        fontSize: 12,
                        color: ctx.colors.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppDimens.dimen14),
                  ListTile(
                    leading: Container(
                      width: AppDimens.dimen40,
                      height: AppDimens.dimen40,
                      decoration: BoxDecoration(
                        color: ctx.colors.primaryBackground,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.camera_alt_rounded,
                        color: ctx.colors.primary,
                      ),
                    ),
                    title: Text(
                      'Take Photo',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: ctx.colors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      'Capture a bill, receipt, or payslip using camera',
                      style: TextStyle(
                        fontSize: 12,
                        color: ctx.colors.textSecondary,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _handleScanBill(BillScanSource.camera);
                    },
                  ),
                  Divider(height: 1, color: ctx.colors.divider),
                  ListTile(
                    leading: Container(
                      width: AppDimens.dimen40,
                      height: AppDimens.dimen40,
                      decoration: BoxDecoration(
                        color: ctx.colors.elevatedSurface,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.photo_library_rounded,
                        color: ctx.colors.textPrimary,
                      ),
                    ),
                    title: Text(
                      'Choose from Gallery',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: ctx.colors.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      'Select an existing bill photo or screenshot',
                      style: TextStyle(
                        fontSize: 12,
                        color: ctx.colors.textSecondary,
                      ),
                    ),
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _handleScanBill(BillScanSource.gallery);
                    },
                  ),
                  // Divider(height: 1, color: ctx.colors.divider),
                  // ListTile(
                  //   leading: Container(
                  //     width: AppDimens.dimen40,
                  //     height: AppDimens.dimen40,
                  //     decoration: BoxDecoration(
                  //       color: ctx.colors.elevatedSurface,
                  //       shape: BoxShape.circle,
                  //     ),
                  //     child: Icon(
                  //       Icons.picture_as_pdf_rounded,
                  //       color: ctx.colors.expense,
                  //     ),
                  //   ),
                  //   title: Text(
                  //   das  'Choose PDF File',
                  //     style: TextStyle(
                  //       fontWeight: FontWeight.w600,
                  //       color: ctx.colors.textPrimary,
                  //     ),
                  //   ),
                  //   subtitle: Text(
                  //     'Extract details from a PDF bill, invoice, or payslip',
                  //     style: TextStyle(
                  //       fontSize: 12,
                  //       color: ctx.colors.textSecondary,
                  //     ),
                  //   ),
                  //   onTap: () {
                  //     Navigator.of(ctx).pop();
                  //     _handleScanBill(BillScanSource.pdf);
                  //   },
                  // ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleScanBill(BillScanSource source) async {
    if (_isScanningBill) return;
    setState(() {
      _isScanningBill = true;
      _scanBannerMessage = null;
    });

    try {
      final scanned = await _billScannerService.scanBill(source);
      if (!mounted) return;

      if (scanned == null) {
        setState(() => _isScanningBill = false);
        return;
      }

      await _applyScannedBillData(scanned, source);
    } catch (_) {
      if (!mounted) return;
      setState(() => _isScanningBill = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Unable to scan bill image. Please try again or enter manually.',
          ),
          backgroundColor: context.colors.expense,
        ),
      );
    }
  }

  Future<void> _applyScannedBillData(
    ScannedBillData scanned,
    BillScanSource source,
  ) async {
    final targetType = scanned.type ?? _selectedType;
    if (targetType != _selectedType) {
      setState(() {
        _selectedType = targetType;
        _selectedCategory = null;
        _categoryError = null;
      });
      await _loadCategoriesForType(targetType);
    } else if (_categories.isEmpty) {
      await _loadCategoriesForType(_selectedType);
    }

    if (!mounted) return;

    final matchedCategory = _billScannerService.matchCategory(
      scanned,
      _categories,
    );

    setState(() {
      _isScanningBill = false;
      if (scanned.imagePath != null) {
        _receiptImagePath = scanned.imagePath;
      }
      if (scanned.amount != null && scanned.amount! > 0) {
        final amount = scanned.amount!;
        _amountController.text = amount.toStringAsFixed(
          amount.truncateToDouble() == amount ? 0 : 2,
        );
      }
      if (scanned.date != null) {
        _selectedDate = scanned.date!;
      }
      if (scanned.paymentMode != null) {
        _selectedPaymentMode = scanned.paymentMode;
        _paymentMethodError = null;
      }
      if (scanned.merchantOrNote != null &&
          scanned.merchantOrNote!.trim().isNotEmpty) {
        _noteController.text = scanned.merchantOrNote!.trim();
      }

      // Select matched category if present in DB; otherwise leave it empty.
      _selectedCategory = matchedCategory;
      _categoryError = null;
      _suggestedCategoryName = matchedCategory == null
          ? scanned.suggestedCategoryName
          : null;
      _suggestedCategoryIcon = matchedCategory == null
          ? scanned.suggestedCategoryIcon
          : null;

      if (scanned.hasUsefulData) {
        _scanCategoryMissing = matchedCategory == null;
        _scanBannerMessage = matchedCategory != null
            ? 'Bill scanned • Category "${matchedCategory.name}" auto-selected'
            : 'Bill scanned • Category not found, please select one';
      } else {
        _scanBannerMessage = null;
        _scanCategoryMissing = false;
        _suggestedCategoryName = null;
        _suggestedCategoryIcon = null;
      }
    });

    if (serviceLocator.isRegistered<AnalyticsService>()) {
      serviceLocator<AnalyticsService>().logBillScanned(
        source: source.name,
        success: scanned.hasUsefulData,
        categoryMatched: matchedCategory != null,
      );
    }

    if (!scanned.hasUsefulData && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No clear bill details detected. Please fill in the fields manually.',
          ),
          duration: Duration(seconds: 3),
        ),
      );
    }
  }

  void _showReceiptPreviewDialog() {
    final path = _receiptImagePath;
    if (path == null) return;
    showReceiptPreviewDialog(context, imagePath: path);
  }

  void _onTypeChanged(TransactionType newType) {
    if (_selectedType == newType) return;
    _unfocusInputs();
    setState(() {
      _selectedType = newType;
      _selectedCategory = null;
      _categoryError = null;
      _suggestedCategoryName = null;
      _suggestedCategoryIcon = null;
    });
    _loadCategoriesForType(newType);
  }

  Future<void> _selectDate() async {
    _unfocusInputs();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      builder: (ctx, child) {
        return Theme(
          data: Theme.of(ctx).copyWith(
            colorScheme: ColorScheme(
              brightness: Theme.of(ctx).brightness,
              primary: ctx.colors.primary,
              onPrimary: Colors.white,
              surface: ctx.colors.cardBackground,
              onSurface: ctx.colors.textPrimary,
              secondary: ctx.colors.primary,
              onSecondary: Colors.white,
              error: ctx.colors.expense,
              onError: Colors.white,
            ),
            dialogTheme: DialogThemeData(
              backgroundColor: ctx.colors.cardBackground,
            ),
          ),
          child: child!,
        );
      },
    );

    if (mounted) {
      _unfocusInputs();
    }

    if (picked != null && picked != _selectedDate) {
      setState(() => _selectedDate = picked);
    }
  }

  Future<void> _openAddCategory({
    String? suggestedName,
    String? suggestedIcon,
  }) async {
    _unfocusInputs();
    final targetCategoryType = _selectedType.isIncome
        ? CategoryType.income
        : CategoryType.expense;

    final extraPayload = suggestedName != null
        ? <String, dynamic>{
            'type': targetCategoryType,
            'name': suggestedName,
            'icon': ?suggestedIcon,
          }
        : targetCategoryType;

    final result = await context.push<dynamic>(
      AppRoutes.addCategory.path,
      extra: extraPayload,
    );

    if (mounted) {
      _unfocusInputs();
    }

    if (result != null) {
      await _loadCategoriesForType(_selectedType);
      if (result is CategoryModel) {
        setState(() {
          _selectedCategory = result;
          _categoryError = null;
          _suggestedCategoryName = null;
          _suggestedCategoryIcon = null;
          _scanCategoryMissing = false;
        });
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Category "${result.name}" added successfully.'),
              backgroundColor: AppColors.income,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } else if (_categories.isNotEmpty) {
        setState(() {
          _selectedCategory = _categories.first;
          _categoryError = null;
        });
      }
    }
  }

  Future<void> _showCategoryDropdown() async {
    _unfocusInputs();

    final isIncome = _selectedType.isIncome;
    final typeLabel = isIncome ? "Income" : "Expense";

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ctx.colors.cardBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Title + Add Category Button
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Select $typeLabel Category',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: ctx.colors.textPrimary,
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        Navigator.of(ctx).pop();
                        _openAddCategory();
                      },
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: ctx.colors.primaryBackground,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: ctx.colors.primaryLight,
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.add_circle_outline_rounded,
                              size: 15,
                              color: ctx.colors.primary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Add New',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: ctx.colors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                // Prominent Add Category Action Banner
                InkWell(
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _openAddCategory();
                  },
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isIncome
                          ? ctx.colors.incomeContainer
                          : ctx.colors.primaryBackground,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: isIncome
                            ? ctx.colors.income.withValues(alpha: 0.35)
                            : ctx.colors.primary.withValues(alpha: 0.35),
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: isIncome
                                ? ctx.colors.income
                                : ctx.colors.primary,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.add_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '+ Add New $typeLabel Category',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: isIncome
                                      ? ctx.colors.income
                                      : ctx.colors.primary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Customize name, icon, and colors for fast tracking',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: ctx.colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 14,
                          color: isIncome
                              ? ctx.colors.income
                              : ctx.colors.primary,
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                if (_categories.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: Text(
                        'No categories found. Tap "+ Add New $typeLabel Category" above!',
                        style: TextStyle(color: ctx.colors.textHint),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _categories.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: ctx.colors.divider),
                      itemBuilder: (context, index) {
                        final cat = _categories[index];
                        final isSelected = _selectedCategory?.id == cat.id;

                        return ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          leading: Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: cat.colorValue.withValues(alpha: 0.15),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              cat.iconData,
                              color: cat.colorValue,
                              size: 20,
                            ),
                          ),
                          title: Text(
                            cat.name,
                            style: TextStyle(
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: ctx.colors.textPrimary,
                            ),
                          ),
                          trailing: isSelected
                              ? Icon(
                                  Icons.check_circle_rounded,
                                  color: ctx.colors.primary,
                                )
                              : null,
                          onTap: () {
                            setState(() {
                              _selectedCategory = cat;
                              _categoryError = null;
                            });
                            Navigator.of(ctx).pop();
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );

    if (mounted) {
      _unfocusInputs();
    }
  }

  Future<void> _showPaymentModeDropdown() async {
    _unfocusInputs();
    final modes = PaymentMode.values;

    await showModalBottomSheet(
      context: context,
      backgroundColor: context.colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ctx.colors.cardBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Select Payment Method',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: ctx.colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: modes.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: ctx.colors.divider),
                  itemBuilder: (context, index) {
                    final mode = modes[index];
                    final isSelected = _selectedPaymentMode == mode;

                    return ListTile(
                      leading: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: ctx.colors.elevatedSurface,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          mode.icon,
                          color: ctx.colors.textPrimary,
                          size: 20,
                        ),
                      ),
                      title: Text(
                        mode.displayName,
                        style: TextStyle(
                          fontWeight: isSelected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: ctx.colors.textPrimary,
                        ),
                      ),
                      trailing: isSelected
                          ? Icon(
                              Icons.check_circle_rounded,
                              color: ctx.colors.primary,
                            )
                          : null,
                      onTap: () {
                        setState(() {
                          _selectedPaymentMode = mode;
                          _paymentMethodError = null;
                        });
                        Navigator.of(ctx).pop();
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );

    if (mounted) {
      _unfocusInputs();
    }
  }

  Future<void> _saveTransaction() async {
    final isFormValid = _formKey.currentState?.validate() ?? false;

    setState(() {
      _categoryError = _selectedCategory == null
          ? 'Please select a category'
          : null;
      _paymentMethodError = _selectedPaymentMode == null
          ? 'Please select a payment method'
          : null;
    });

    if (!isFormValid ||
        _selectedCategory == null ||
        _selectedPaymentMode == null) {
      return;
    }

    final amount = double.tryParse(_amountController.text.trim()) ?? 0.0;
    if (amount <= 0) return;

    setState(() => _isSaving = true);

    try {
      final now = DateTime.now();
      if (isEditing) {
        final updated = widget.initialTransaction!.copyWith(
          title: _selectedCategory!.name,
          amount: amount,
          type: _selectedType,
          categoryId:
              _selectedCategory!.id ?? widget.initialTransaction!.categoryId,
          categoryName: _selectedCategory!.name,
          categoryIcon: _selectedCategory!.icon,
          categoryColor: _selectedCategory!.color,
          paymentMethodName: _selectedPaymentMode!.displayName,
          date: _selectedDate,
          note: _noteController.text.trim().isNotEmpty
              ? _noteController.text.trim()
              : null,
          receiptImagePath: _receiptImagePath,
          clearReceiptImage: _receiptImagePath == null,
          updatedAt: now,
        );

        await _dbService.updateTransaction(updated);
        if (serviceLocator.isRegistered<BudgetAlertService>()) {
          await serviceLocator<BudgetAlertService>()
              .checkAndNotifyForTransaction(
                date: _selectedDate,
                type: _selectedType,
              );
        }

        if (mounted) {
          setState(() => _isSaving = false);
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop(updated);
          }
        }
      } else {
        final item = TransactionItem(
          title: _selectedCategory!.name,
          amount: amount,
          type: _selectedType,
          categoryId: _selectedCategory!.id!,
          categoryName: _selectedCategory!.name,
          categoryIcon: _selectedCategory!.icon,
          categoryColor: _selectedCategory!.color,
          paymentMethodName: _selectedPaymentMode!.displayName,
          date: _selectedDate,
          note: _noteController.text.trim().isNotEmpty
              ? _noteController.text.trim()
              : null,
          receiptImagePath: _receiptImagePath,
          createdAt: now,
          updatedAt: now,
        );

        final created = await _dbService.insertTransaction(item);
        if (_isRecurring) {
          final customTitle = _recurringTitleController.text.trim();
          final noteTitle = _noteController.text.trim();
          final resolvedTitle = customTitle.isNotEmpty
              ? customTitle
              : (noteTitle.isNotEmpty ? noteTitle : _selectedCategory!.name);
          final nextDue = _recurringFrequency.nextDateAfter(
            _selectedDate,
            anchorDay: _selectedDate.day,
          );
          await _dbService.insertRecurringTransaction(
            RecurringTransaction(
              title: resolvedTitle,
              amount: amount,
              type: _selectedType,
              categoryId: _selectedCategory!.id!,
              categoryName: _selectedCategory!.name,
              categoryIcon: _selectedCategory!.icon,
              categoryColor: _selectedCategory!.color,
              paymentMethodName: _selectedPaymentMode!.displayName,
              frequency: _recurringFrequency,
              startDate: _selectedDate,
              nextDueDate: nextDue,
              lastLoggedDate: _selectedDate,
              autoLog: _recurringAutoLog,
              reminderEnabled: _recurringReminder,
              isActive: true,
              note: noteTitle.isNotEmpty ? noteTitle : null,
              createdAt: now,
              updatedAt: now,
            ),
          );
        }
        if (serviceLocator.isRegistered<BudgetAlertService>()) {
          await serviceLocator<BudgetAlertService>()
              .checkAndNotifyForTransaction(
                date: _selectedDate,
                type: _selectedType,
              );
        }

        if (serviceLocator.isRegistered<AnalyticsService>()) {
          final analytics = serviceLocator<AnalyticsService>();
          if (_selectedType == TransactionType.income) {
            analytics.logIncomeAdded(
              amount: amount,
              category: _selectedCategory!.name,
              paymentMethod: _selectedPaymentMode?.displayName,
            );
          } else {
            analytics.logExpenseAdded(
              amount: amount,
              category: _selectedCategory!.name,
              paymentMethod: _selectedPaymentMode?.displayName,
            );
          }
        }

        if (mounted) {
          setState(() => _isSaving = false);
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop(created);
          }
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateFormatted = DateFormat('dd MMM yyyy').format(_selectedDate);

    return Scaffold(
      backgroundColor: context.colors.scaffoldBackground,
      appBar: AppBar(
        backgroundColor: context.colors.scaffoldBackground,
        elevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_rounded,
            color: context.colors.textPrimary,
          ),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        ),
        title: Text(
          isEditing ? 'Edit Transaction' : 'Add Transaction',
          style: theme.textTheme.titleLarge?.copyWith(
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: false,
        actions: [
          IconButton(
            icon: Icon(
              Icons.document_scanner_outlined,
              color: context.colors.primary,
            ),
            tooltip: 'Scan Bill',
            onPressed: _isScanningBill ? null : _showScanSourceSheet,
          ),
          IconButton(
            icon: Icon(
              Icons.help_outline_rounded,
              color: context.colors.primary,
            ),
            tooltip: 'Interactive Tour',
            onPressed: () {
              _initTransactionCoachMarks(force: true);
            },
          ),
          const SizedBox(width: AppDimens.dimen4),
        ],
      ),
      body: SafeArea(
        child: GestureDetector(
          onTap: _unfocusInputs,
          behavior: HitTestBehavior.opaque,
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(
              horizontal: AppDimens.dimen20,
              vertical: AppDimens.dimen12,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 0. Scan Bill / Receipt Quick Prefill Card
                  _buildScanBillCard(),
                  if (_scanBannerMessage != null) ...[
                    const SizedBox(height: AppDimens.dimen10),
                    _buildScanStatusBanner(),
                  ],
                  const SizedBox(height: AppDimens.dimen16),

                  // 1. Expense / Income Segmented Toggle
                  _buildTypeSegmentedToggle(),

                  const SizedBox(height: AppDimens.dimen20),

                  // 2. Amount Field (Numpad Keyboard)
                  _buildLabel('Amount'),
                  const SizedBox(height: AppDimens.dimen8),
                  _buildAmountInput(),

                  const SizedBox(height: AppDimens.dimen20),

                  // 3. Category Selector Dropdown
                  _buildLabel('Category'),

                  const SizedBox(height: AppDimens.dimen8),
                  _buildCategorySelector(),
                  if (_selectedCategory == null &&
                      _scanCategoryMissing &&
                      _suggestedCategoryName != null) ...[
                    const SizedBox(height: AppDimens.dimen8),
                    _buildQuickCreateCategoryChip(),
                  ],
                  if (_categoryError != null) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        _categoryError!,
                        style: TextStyle(
                          color: context.colors.expense,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: AppDimens.dimen20),

                  // 4. Date Picker Field
                  _buildLabel('Date'),
                  const SizedBox(height: AppDimens.dimen8),
                  _buildDatePicker(dateFormatted),

                  const SizedBox(height: AppDimens.dimen20),

                  // 5. Payment Method Dropdown (using PaymentMode enum)
                  _buildLabel('Payment Method'),
                  const SizedBox(height: AppDimens.dimen8),
                  _buildPaymentMethodSelector(),
                  if (_paymentMethodError != null) ...[
                    const SizedBox(height: 6),
                    Padding(
                      padding: const EdgeInsets.only(left: 4),
                      child: Text(
                        _paymentMethodError!,
                        style: TextStyle(
                          color: context.colors.expense,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: AppDimens.dimen20),

                  // 6. Note (Optional)
                  _buildLabel('Note (Optional)'),
                  const SizedBox(height: AppDimens.dimen8),
                  _buildNoteInput(),

                  if (_receiptImagePath != null) ...[
                    const SizedBox(height: AppDimens.dimen16),
                    _buildAttachedReceiptCard(),
                  ],

                  if (!isEditing) ...[
                    const SizedBox(height: AppDimens.dimen16),
                    _buildRecurringSection(),
                  ],

                  const SizedBox(height: AppDimens.dimen36),

                  // 7. Gradient Save Button
                  SizedBox(
                    key: _keySaveButton,
                    width: double.infinity,
                    height: 52,
                    child: AppTextButton(
                      title: isEditing ? 'Save Changes' : 'Save',
                      borderRadius: 14,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      textStyle: theme.textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                      ),
                      onPressed: _isSaving ? null : _saveTransaction,
                    ),
                  ),

                  const SizedBox(height: AppDimens.dimen15),
                  // Inline Banner Ad (above Pie Chart)
                  const DashboardBannerAdWidget(),
                  const SizedBox(height: AppDimens.dimen30),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLabel(String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        color: context.colors.textPrimary,
      ),
    );
  }

  Widget _buildTypeSegmentedToggle() {
    return Container(
      key: _keyTypeToggle,
      height: 48,
      decoration: BoxDecoration(
        color: context.colors.elevatedSurface,
        borderRadius: BorderRadius.circular(24),
      ),
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          // Expense Tab
          Expanded(
            child: GestureDetector(
              onTap: () => _onTypeChanged(TransactionType.expense),
              child: Container(
                decoration: BoxDecoration(
                  color: _selectedType == TransactionType.expense
                      ? context.colors.primary
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Expense',
                  style: TextStyle(
                    color: _selectedType == TransactionType.expense
                        ? Colors.white
                        : context.colors.textSecondary,
                    fontWeight: _selectedType == TransactionType.expense
                        ? FontWeight.w700
                        : FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
          // Income Tab
          Expanded(
            child: GestureDetector(
              onTap: () => _onTypeChanged(TransactionType.income),
              child: Container(
                decoration: BoxDecoration(
                  color: _selectedType == TransactionType.income
                      ? context.colors.primary
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Income',
                  style: TextStyle(
                    color: _selectedType == TransactionType.income
                        ? Colors.white
                        : context.colors.textSecondary,
                    fontWeight: _selectedType == TransactionType.income
                        ? FontWeight.w700
                        : FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAmountInput() {
    return Container(
      key: _keyAmount,
      decoration: BoxDecoration(
        color: context.colors.inputFill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.inputBorder),
      ),
      child: TextFormField(
        controller: _amountController,
        focusNode: _amountFocusNode,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: context.colors.textPrimary,
        ),
        decoration: InputDecoration(
          hintText: 'Enter amount',
          hintStyle: TextStyle(
            color: context.colors.textHint,
            fontSize: 15,
            fontWeight: FontWeight.w400,
          ),
          prefixIcon: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              _currencySymbol,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: context.colors.textPrimary,
              ),
            ),
          ),
          prefixIconConstraints: const BoxConstraints(
            minWidth: 0,
            minHeight: 0,
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
        validator: (value) {
          if (value == null || value.trim().isEmpty) {
            return 'Please enter an amount';
          }
          final parsed = double.tryParse(value.trim());
          if (parsed == null || parsed <= 0) {
            return 'Please enter a valid amount greater than 0';
          }
          return null;
        },
      ),
    );
  }

  Widget _buildCategorySelector() {
    final hasSelection = _selectedCategory != null;

    return InkWell(
      key: _keyCategory,
      onTap: _isLoading ? null : _showCategoryDropdown,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: context.colors.inputFill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _categoryError != null
                ? context.colors.expense
                : context.colors.inputBorder,
          ),
        ),
        child: Row(
          children: [
            if (hasSelection)
              Icon(
                _selectedCategory!.iconData,
                color: _selectedCategory!.colorValue,
                size: 22,
              )
            else
              Icon(
                Icons.work_outline_rounded,
                color: context.colors.textPrimary,
                size: 22,
              ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                hasSelection ? _selectedCategory!.name : 'Select category',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: hasSelection ? FontWeight.w600 : FontWeight.w400,
                  color: hasSelection
                      ? context.colors.textPrimary
                      : context.colors.textHint,
                ),
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: context.colors.textSecondary,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDatePicker(String dateFormatted) {
    return InkWell(
      onTap: _selectDate,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: context.colors.inputFill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: context.colors.inputBorder),
        ),
        child: Row(
          children: [
            Icon(
              Icons.calendar_today_outlined,
              color: context.colors.textPrimary,
              size: 20,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                dateFormatted,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: context.colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentMethodSelector() {
    final hasSelection = _selectedPaymentMode != null;

    return InkWell(
      key: _keyPaymentMode,
      onTap: _showPaymentModeDropdown,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: context.colors.inputFill,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _paymentMethodError != null
                ? context.colors.expense
                : context.colors.inputBorder,
          ),
        ),
        child: Row(
          children: [
            Icon(
              hasSelection
                  ? _selectedPaymentMode!.icon
                  : Icons.credit_card_outlined,
              color: context.colors.textPrimary,
              size: 22,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                hasSelection
                    ? _selectedPaymentMode!.displayName
                    : 'Select method',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: hasSelection ? FontWeight.w600 : FontWeight.w400,
                  color: hasSelection
                      ? context.colors.textPrimary
                      : context.colors.textHint,
                ),
              ),
            ),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              color: context.colors.textSecondary,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoteInput() {
    return Container(
      decoration: BoxDecoration(
        color: context.colors.inputFill,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.inputBorder),
      ),
      child: TextFormField(
        controller: _noteController,
        focusNode: _noteFocusNode,
        textCapitalization: TextCapitalization.sentences,
        style: TextStyle(fontSize: 15, color: context.colors.textPrimary),
        decoration: InputDecoration(
          hintText: 'Add note',
          hintStyle: TextStyle(
            color: context.colors.textHint,
            fontSize: 15,
            fontWeight: FontWeight.w400,
          ),
          prefixIcon: Icon(
            Icons.edit_outlined,
            color: context.colors.textSecondary,
            size: 20,
          ),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
      ),
    );
  }

  Widget _buildScanBillCard() {
    return InkWell(
      onTap: _isScanningBill ? null : _showScanSourceSheet,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimens.dimen14,
          vertical: AppDimens.dimen12,
        ),
        decoration: BoxDecoration(
          color: context.colors.primaryBackground,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: context.colors.primary.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: AppDimens.dimen40,
              height: AppDimens.dimen40,
              decoration: BoxDecoration(
                color: context.colors.primary,
                shape: BoxShape.circle,
              ),
              child: _isScanningBill
                  ? const Padding(
                      padding: EdgeInsets.all(10),
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(
                      Icons.document_scanner_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
            ),
            const SizedBox(width: AppDimens.dimen12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isScanningBill
                        ? 'Scanning Bill...'
                        : 'Scan Bill / Receipt',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: context.colors.primary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Auto-fill from photo or PDF offline',
                    style: TextStyle(
                      fontSize: 11,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimens.dimen10,
                vertical: AppDimens.dimen6,
              ),
              decoration: BoxDecoration(
                color: context.colors.cardBackground,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: context.colors.primary.withValues(alpha: 0.35),
                ),
              ),
              child: Text(
                'Scan',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: context.colors.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickCreateCategoryChip() {
    final suggested = _suggestedCategoryName!;
    return InkWell(
      onTap: () => _openAddCategory(
        suggestedName: suggested,
        suggestedIcon: _suggestedCategoryIcon,
      ),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppDimens.dimen12,
          vertical: AppDimens.dimen8,
        ),
        decoration: BoxDecoration(
          color: context.colors.primaryBackground,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: context.colors.primary.withValues(alpha: 0.4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.add_circle_outline_rounded,
              size: 16,
              color: context.colors.primary,
            ),
            const SizedBox(width: AppDimens.dimen6),
            Text(
              '+ Create "$suggested" Category',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: context.colors.primary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScanStatusBanner() {
    final isWarning = _scanCategoryMissing;
    final accentColor = isWarning
        ? context.colors.primaryDark
        : context.colors.income;
    final bgColor = isWarning
        ? context.colors.primaryBackground
        : context.colors.incomeContainer;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.dimen12,
        vertical: AppDimens.dimen8,
      ),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accentColor.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(
            isWarning
                ? Icons.info_outline_rounded
                : Icons.check_circle_outline_rounded,
            size: 18,
            color: accentColor,
          ),
          const SizedBox(width: AppDimens.dimen8),
          Expanded(
            child: Text(
              _scanBannerMessage!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: context.colors.textPrimary,
              ),
            ),
          ),
          InkWell(
            onTap: () => setState(() => _scanBannerMessage = null),
            child: Icon(
              Icons.close_rounded,
              size: 16,
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAttachedReceiptCard() {
    final path = _receiptImagePath;
    if (path == null) return const SizedBox.shrink();
    final file = File(path);
    final fileExists = file.existsSync();

    return Container(
      padding: const EdgeInsets.all(AppDimens.dimen10),
      decoration: BoxDecoration(
        color: context.colors.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: context.colors.cardBorder),
      ),
      child: Row(
        children: [
          GestureDetector(
            onTap: fileExists ? _showReceiptPreviewDialog : null,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: fileExists
                  ? Image.file(
                      file,
                      width: AppDimens.dimen45,
                      height: AppDimens.dimen45,
                      cacheWidth: (AppDimens.dimen45 *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                      cacheHeight: (AppDimens.dimen45 *
                              MediaQuery.devicePixelRatioOf(context))
                          .round(),
                      fit: BoxFit.cover,
                    )
                  : Container(
                      width: AppDimens.dimen45,
                      height: AppDimens.dimen45,
                      color: context.colors.elevatedSurface,
                      child: Icon(
                        Icons.receipt_long_rounded,
                        color: context.colors.textSecondary,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: AppDimens.dimen12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Attached Bill Image',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.colors.textPrimary,
                  ),
                ),
                Text(
                  fileExists
                      ? 'Tap thumbnail to preview'
                      : 'Saved receipt path',
                  style: TextStyle(
                    fontSize: 11,
                    color: context.colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Rescan',
            icon: Icon(
              Icons.refresh_rounded,
              color: context.colors.primary,
              size: 20,
            ),
            onPressed: _isScanningBill ? null : _showScanSourceSheet,
          ),
          IconButton(
            tooltip: 'Remove receipt',
            icon: Icon(
              Icons.delete_outline_rounded,
              color: context.colors.expense,
              size: 20,
            ),
            onPressed: () {
              setState(() => _receiptImagePath = null);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildRecurringSection() {
    final colors = context.colors;
    const presetLabels = ['Salary', 'Rent', 'EMI', 'Wi-Fi', 'OTT'];

    return Container(
      padding: const EdgeInsets.all(AppDimens.dimen14),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: _isRecurring
              ? colors.primary.withValues(alpha: 0.4)
              : colors.cardBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.event_repeat_rounded,
                color: _isRecurring ? colors.primary : colors.textSecondary,
                size: 20,
              ),
              const SizedBox(width: AppDimens.dimen10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Make Recurring',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      'Salary, Rent, EMI, Wi-Fi or OTT schedule',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: _isRecurring,
                activeTrackColor: colors.primary,
                onChanged: (val) => setState(() => _isRecurring = val),
              ),
            ],
          ),
          if (_isRecurring) ...[
            const SizedBox(height: AppDimens.dimen12),
            Wrap(
              spacing: AppDimens.dimen6,
              runSpacing: AppDimens.dimen6,
              children: presetLabels.map((label) {
                return ActionChip(
                  label: Text(label),
                  labelStyle: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.primary,
                  ),
                  backgroundColor: colors.primaryBackground,
                  side: BorderSide(
                    color: colors.primary.withValues(alpha: 0.3),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    setState(() {
                      _recurringTitleController.text = label;
                    });
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: AppDimens.dimen10),
            TextFormField(
              controller: _recurringTitleController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                hintText: 'Schedule title (defaults to note/category)',
                hintStyle: TextStyle(fontSize: 13, color: colors.textHint),
                filled: true,
                fillColor: colors.inputFill,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: AppDimens.dimen12,
                  vertical: AppDimens.dimen10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: colors.inputBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: colors.inputBorder),
                ),
              ),
            ),
            const SizedBox(height: AppDimens.dimen10),
            Text(
              'Repeat Frequency',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: AppDimens.dimen6),
            Wrap(
              spacing: AppDimens.dimen8,
              children: RecurringFrequency.values.map((freq) {
                final selected = _recurringFrequency == freq;
                return ChoiceChip(
                  label: Text(freq.displayName),
                  selected: selected,
                  selectedColor: colors.primary,
                  labelStyle: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: selected ? Colors.white : colors.textPrimary,
                  ),
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _recurringFrequency = freq),
                );
              }).toList(),
            ),
            const SizedBox(height: AppDimens.dimen6),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              activeTrackColor: colors.primary,
              title: Text(
                'Auto-log on due date',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              subtitle: Text(
                _recurringAutoLog
                    ? 'Logs automatically when due'
                    : 'Sends reminder prompt instead',
                style: TextStyle(fontSize: 11, color: colors.textSecondary),
              ),
              value: _recurringAutoLog,
              onChanged: (val) => setState(() => _recurringAutoLog = val),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              activeTrackColor: colors.primary,
              title: Text(
                'Due reminder notification',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              value: _recurringReminder,
              onChanged: (val) => setState(() => _recurringReminder = val),
            ),
          ],
        ],
      ),
    );
  }
}
