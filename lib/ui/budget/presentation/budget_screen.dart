import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/extension/theme_extension.dart';
import 'package:kharch_mate/helper/currency_helper.dart';
import 'package:kharch_mate/models/budget_item.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/resources/app_dimension.dart';
import 'package:kharch_mate/services/budget_alert_service.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/widgets/app_text_button.dart';
import 'package:kharch_mate/widgets/month_year_picker_sheet.dart';

class BudgetScreen extends StatefulWidget {
  final DateTime? initialDate;

  const BudgetScreen({super.key, this.initialDate});

  @override
  State<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends State<BudgetScreen> {
  late final DatabaseService _dbService;
  BudgetAlertService? _budgetAlertService;

  late DateTime _selectedDate;
  String _currencySymbol = '₹';
  bool _isLoading = true;
  BudgetItem? _overallBudget;
  List<BudgetItem> _categoryBudgets = [];
  List<CategoryModel> _expenseCategories = [];

  StreamSubscription<void>? _transactionSub;
  StreamSubscription<UserProfile>? _profileSub;

  @override
  void initState() {
    super.initState();
    _dbService = serviceLocator<DatabaseService>();
    if (serviceLocator.isRegistered<BudgetAlertService>()) {
      _budgetAlertService = serviceLocator<BudgetAlertService>();
    }
    _selectedDate = widget.initialDate ?? DateTime.now();
    _loadData();

    _transactionSub = _dbService.onTransactionChanged.listen((_) {
      if (mounted) _loadData();
    });
    _profileSub = _dbService.onUserProfileChanged.listen((profile) {
      if (mounted && profile.currencySymbol.isNotEmpty) {
        setState(() {
          _currencySymbol =
              CurrencyHelper.normalizeSymbol(profile.currencySymbol);
        });
      }
    });
  }

  @override
  void dispose() {
    _transactionSub?.cancel();
    _profileSub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final user = await _dbService.getUserProfile();
      await _dbService.ensurePredefinedCategories();
      final categories = await _dbService.getExpenseCategories();
      final overall = await _dbService.getOverallBudget(
        _selectedDate.month,
        _selectedDate.year,
      );
      final categoryBudgets = await _dbService.getCategoryBudgets(
        _selectedDate.month,
        _selectedDate.year,
      );

      if (mounted) {
        setState(() {
          _currencySymbol = CurrencyHelper.normalizeSymbol(
            user?.currencySymbol,
          );
          _expenseCategories = categories;
          _overallBudget = overall;
          _categoryBudgets = categoryBudgets;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  List<CategoryModel> get _availableCategoriesForNewBudget {
    final usedIds = _categoryBudgets.map((b) => b.categoryId).toSet();
    return _expenseCategories
        .where((c) => c.id != null && !usedIds.contains(c.id))
        .toList();
  }

  List<BudgetItem> get _activeAlerts {
    final all = <BudgetItem>[
      ?_overallBudget,
      ..._categoryBudgets,
    ];
    return all
        .where((b) => b.amountLimit > 0 && (b.isAtOrOverLimit || b.isNearLimit))
        .toList();
  }

  Color _progressColor(BudgetItem item) {
    if (item.isAtOrOverLimit) return context.colors.expense;
    if (item.isNearLimit) return context.colors.primary;
    return context.colors.income;
  }

  Future<void> _pickMonth() async {
    final result = await showMonthYearPickerSheet(
      context: context,
      initialDate: _selectedDate,
    );
    if (result != null && result.date != null) {
      setState(() {
        _selectedDate = result.date!;
        _isLoading = true;
      });
      await _loadData();
    }
  }

  Future<void> _openBudgetForm({
    required bool isOverall,
    BudgetItem? existing,
  }) async {
    final availableCategories = _availableCategoriesForNewBudget;
    if (!isOverall && existing == null && availableCategories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('All expense categories already have budgets this month.'),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return _BudgetFormSheet(
          isOverall: isOverall,
          existing: existing,
          availableCategories: availableCategories,
          currencySymbol: _currencySymbol,
          onSave: (limit, categoryId) async {
            final BudgetItem saved;
            if (isOverall) {
              saved = await _dbService.setOverallBudget(
                amountLimit: limit,
                month: _selectedDate.month,
                year: _selectedDate.year,
              );
            } else {
              final targetCatId = existing?.categoryId ?? categoryId!;
              saved = await _dbService.setCategoryBudget(
                categoryId: targetCatId,
                amountLimit: limit,
                month: _selectedDate.month,
                year: _selectedDate.year,
              );
            }
            await _budgetAlertService?.resetAlertFlagsForBudget(saved);
            if (ctx.mounted) Navigator.of(ctx).pop();
            await _loadData();
          },
        );
      },
    );
  }

  Future<void> _deleteBudget(BudgetItem budget) async {
    if (budget.id == null) return;
    await _dbService.deleteBudget(budget.id!);
    await _budgetAlertService?.resetAlertFlagsForBudget(budget);
    await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    final monthLabel = DateFormat('MMMM yyyy').format(_selectedDate);
    final alerts = _activeAlerts;

    return Scaffold(
      backgroundColor: colors.scaffoldBackground,
      appBar: AppBar(
        backgroundColor: colors.scaffoldBackground,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: colors.textPrimary),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Monthly Budgets',
          style: theme.textTheme.titleLarge?.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      body: SafeArea(
        child: _isLoading
            ? Center(child: CircularProgressIndicator(color: colors.primary))
            : RefreshIndicator(
                color: colors.primary,
                onRefresh: _loadData,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimens.dimen16,
                    vertical: AppDimens.dimen12,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Month Picker Pill
                      InkWell(
                        onTap: _pickMonth,
                        borderRadius: BorderRadius.circular(20),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppDimens.dimen14,
                            vertical: AppDimens.dimen8,
                          ),
                          decoration: BoxDecoration(
                            color: colors.cardBackground,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: colors.cardBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.calendar_today_rounded,
                                size: 16,
                                color: colors.primary,
                              ),
                              const SizedBox(width: AppDimens.dimen8),
                              Text(
                                monthLabel,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(width: AppDimens.dimen4),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                size: 18,
                                color: colors.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),

                      if (alerts.isNotEmpty) ...[
                        const SizedBox(height: AppDimens.dimen14),
                        _buildAlertBanner(alerts),
                      ],

                      const SizedBox(height: AppDimens.dimen16),
                      _buildOverallBudgetCard(),

                      const SizedBox(height: AppDimens.dimen24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Category Budgets',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          InkWell(
                            onTap: () => _openBudgetForm(isOverall: false),
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppDimens.dimen12,
                                vertical: AppDimens.dimen6,
                              ),
                              decoration: BoxDecoration(
                                color: colors.primaryBackground,
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: colors.primary.withValues(alpha: 0.35),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.add_rounded,
                                    size: 16,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(width: AppDimens.dimen4),
                                  Text(
                                    'Add Category',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: colors.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: AppDimens.dimen12),
                      if (_categoryBudgets.isEmpty)
                        _buildEmptyCategoryBudgetsCard()
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _categoryBudgets.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppDimens.dimen12),
                          itemBuilder: (_, index) {
                            return _buildBudgetProgressCard(
                              _categoryBudgets[index],
                              isOverall: false,
                            );
                          },
                        ),
                      const SizedBox(height: AppDimens.dimen30),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildAlertBanner(List<BudgetItem> alerts) {
    final hasExceeded = alerts.any((b) => b.isAtOrOverLimit);
    final accent =
        hasExceeded ? context.colors.expense : context.colors.primaryDark;
    final bg = hasExceeded
        ? context.colors.expenseContainer
        : context.colors.primaryBackground;
    final primaryAlert = alerts.first;
    final name = primaryAlert.isOverall
        ? 'Monthly Budget'
        : (primaryAlert.categoryName ?? 'Category');
    final msg = primaryAlert.isAtOrOverLimit
        ? '$name has reached ${primaryAlert.spentPercentageInt}% of its limit!'
        : '$name is at ${primaryAlert.spentPercentageInt}% of its limit.';

    return Container(
      padding: const EdgeInsets.all(AppDimens.dimen12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            hasExceeded
                ? Icons.warning_amber_rounded
                : Icons.notifications_active_outlined,
            color: accent,
          ),
          const SizedBox(width: AppDimens.dimen10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasExceeded ? 'Budget Limit Alert' : 'Approaching Budget Limit',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  alerts.length > 1
                      ? '$msg (+${alerts.length - 1} more)'
                      : msg,
                  style: TextStyle(
                    fontSize: 12,
                    color: context.colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOverallBudgetCard() {
    final overall = _overallBudget;
    if (overall == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(AppDimens.dimen20),
        decoration: BoxDecoration(
          color: context.colors.cardBackground,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.colors.cardBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: AppDimens.dimen40,
                  height: AppDimens.dimen40,
                  decoration: BoxDecoration(
                    color: context.colors.primaryBackground,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.account_balance_wallet_outlined,
                    color: context.colors.primary,
                  ),
                ),
                const SizedBox(width: AppDimens.dimen12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Overall Monthly Budget',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: context.colors.textPrimary,
                        ),
                      ),
                      Text(
                        'Track total monthly spending against one goal',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppDimens.dimen16),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: AppTextButton(
                title: 'Set Monthly Budget',
                borderRadius: 12,
                onPressed: () => _openBudgetForm(isOverall: true),
              ),
            ),
          ],
        ),
      );
    }

    return _buildBudgetProgressCard(overall, isOverall: true);
  }

  Widget _buildBudgetProgressCard(
    BudgetItem item, {
    required bool isOverall,
  }) {
    final colors = context.colors;
    final progressColor = _progressColor(item);
    final statusText = item.isExceeded
        ? 'Overspent by ${CurrencyHelper.formatAmount(item.overspentAmount, symbol: _currencySymbol)}'
        : '${item.formattedRemaining(symbol: _currencySymbol)} remaining';

    return Container(
      padding: const EdgeInsets.all(AppDimens.dimen16),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: item.isAtOrOverLimit
              ? colors.expense.withValues(alpha: 0.4)
              : colors.cardBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: AppDimens.dimen40,
                height: AppDimens.dimen40,
                decoration: BoxDecoration(
                  color: (isOverall
                          ? colors.primary
                          : item.categoryColorValue)
                      .withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isOverall
                      ? Icons.account_balance_wallet_rounded
                      : item.categoryIconData,
                  color: isOverall ? colors.primary : item.categoryColorValue,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppDimens.dimen12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isOverall
                          ? 'Overall Monthly Budget'
                          : (item.categoryName ?? 'Category'),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      '${item.formattedSpent(symbol: _currencySymbol)} of ${item.formattedLimit(symbol: _currencySymbol)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimens.dimen8,
                  vertical: AppDimens.dimen4,
                ),
                decoration: BoxDecoration(
                  color: progressColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${item.spentPercentageInt}%',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: progressColor,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Edit budget',
                icon: Icon(
                  Icons.edit_outlined,
                  size: 19,
                  color: colors.textSecondary,
                ),
                onPressed: () => _openBudgetForm(
                  isOverall: isOverall,
                  existing: item,
                ),
              ),
              IconButton(
                tooltip: 'Delete budget',
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: colors.expense,
                ),
                onPressed: () => _deleteBudget(item),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.dimen12),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: item.spentPercentage,
              minHeight: 8,
              backgroundColor: colors.elevatedSurface,
              valueColor: AlwaysStoppedAnimation<Color>(progressColor),
            ),
          ),
          const SizedBox(height: AppDimens.dimen8),
          Text(
            statusText,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: item.isExceeded ? colors.expense : colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyCategoryBudgetsCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDimens.dimen20),
      decoration: BoxDecoration(
        color: context.colors.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.cardBorder),
      ),
      child: Column(
        children: [
          Icon(
            Icons.pie_chart_outline_rounded,
            size: 36,
            color: context.colors.textHint,
          ),
          const SizedBox(height: AppDimens.dimen8),
          Text(
            'No category budgets set',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: context.colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppDimens.dimen4),
          Text(
            'Tap "Add Category" above to set spending limits per category.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              color: context.colors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _BudgetFormSheet extends StatefulWidget {
  final bool isOverall;
  final BudgetItem? existing;
  final List<CategoryModel> availableCategories;
  final String currencySymbol;
  final Future<void> Function(double limit, int? categoryId) onSave;

  const _BudgetFormSheet({
    required this.isOverall,
    required this.existing,
    required this.availableCategories,
    required this.currencySymbol,
    required this.onSave,
  });

  @override
  State<_BudgetFormSheet> createState() => _BudgetFormSheetState();
}

class _BudgetFormSheetState extends State<_BudgetFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  CategoryModel? _selectedCategory;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _amountController = TextEditingController(
      text: existing != null
          ? existing.amountLimit.toStringAsFixed(
              existing.amountLimit.truncateToDouble() == existing.amountLimit
                  ? 0
                  : 2,
            )
          : '',
    );
    if (!widget.isOverall && existing == null) {
      _selectedCategory = widget.availableCategories.first;
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final existing = widget.existing;

    return SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.only(
            left: AppDimens.dimen20,
            right: AppDimens.dimen20,
            top: AppDimens.dimen20,
            bottom: MediaQuery.of(context).viewInsets.bottom + AppDimens.dimen20,
          ),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: AppDimens.dimen40,
                    height: AppDimens.dimen4,
                    decoration: BoxDecoration(
                      color: colors.cardBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: AppDimens.dimen16),
                Text(
                  widget.isOverall
                      ? (existing != null
                          ? 'Edit Monthly Budget'
                          : 'Set Monthly Budget')
                      : (existing != null
                          ? 'Edit ${existing.categoryName ?? 'Category'} Budget'
                          : 'Add Category Budget'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppDimens.dimen16),
                if (!widget.isOverall && existing == null) ...[
                  Text(
                    'Category',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppDimens.dimen8),
                  DropdownButtonFormField<CategoryModel>(
                    initialValue: _selectedCategory,
                    dropdownColor: colors.cardBackground,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: colors.inputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: colors.inputBorder),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: colors.inputBorder),
                      ),
                    ),
                    items: widget.availableCategories.map((cat) {
                      return DropdownMenuItem<CategoryModel>(
                        value: cat,
                        child: Row(
                          children: [
                            Icon(
                              cat.iconData,
                              color: cat.colorValue,
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              cat.name,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (val) => setState(() => _selectedCategory = val),
                    validator: (val) =>
                        val == null ? 'Please select a category' : null,
                  ),
                  const SizedBox(height: AppDimens.dimen16),
                ],
                Text(
                  'Monthly Limit',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppDimens.dimen8),
                TextFormField(
                  controller: _amountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  autofocus: true,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Enter budget limit',
                    hintStyle: TextStyle(color: colors.textHint),
                    prefixText: '${widget.currencySymbol} ',
                    prefixStyle: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                    filled: true,
                    fillColor: colors.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: colors.inputBorder),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: colors.inputBorder),
                    ),
                  ),
                  validator: (value) {
                    final parsed = double.tryParse(value?.trim() ?? '');
                    if (parsed == null || parsed <= 0) {
                      return 'Enter a valid budget greater than 0';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppDimens.dimen20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: AppTextButton(
                    title: 'Save Budget',
                    borderRadius: 14,
                    onPressed: _isSaving
                        ? null
                        : () async {
                            if (!(_formKey.currentState?.validate() ?? false)) {
                              return;
                            }
                            setState(() => _isSaving = true);
                            final limit = double.parse(
                              _amountController.text.trim(),
                            );
                            await widget.onSave(limit, _selectedCategory?.id);
                          },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
