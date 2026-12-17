import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/enum/payment_mode.dart';
import 'package:kharch_mate/extension/theme_extension.dart';
import 'package:kharch_mate/helper/currency_helper.dart';
import 'package:kharch_mate/models/category.dart';
import 'package:kharch_mate/models/recurring_transaction.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/resources/app_dimension.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/services/recurring_transaction_service.dart';
import 'package:kharch_mate/widgets/app_text_button.dart';

class RecurringTransactionsScreen extends StatefulWidget {
  const RecurringTransactionsScreen({super.key});

  @override
  State<RecurringTransactionsScreen> createState() =>
      _RecurringTransactionsScreenState();
}

class _RecurringTransactionsScreenState
    extends State<RecurringTransactionsScreen> {
  late final DatabaseService _dbService;
  RecurringTransactionService? _recurringService;

  List<RecurringTransaction> _items = [];
  List<CategoryModel> _expenseCategories = [];
  List<CategoryModel> _incomeCategories = [];
  String _currencySymbol = '₹';
  bool _isLoading = true;

  StreamSubscription<void>? _recurringSub;
  StreamSubscription<UserProfile>? _profileSub;

  static const List<({String label, TransactionType type, String categoryHint})>
  _quickTemplates = [
    (label: 'Salary', type: TransactionType.income, categoryHint: 'salary'),
    (label: 'Rent', type: TransactionType.expense, categoryHint: 'rent'),
    (label: 'EMI', type: TransactionType.expense, categoryHint: 'loan'),
    (label: 'Wi-Fi', type: TransactionType.expense, categoryHint: 'bill'),
    (label: 'OTT', type: TransactionType.expense, categoryHint: 'entertain'),
  ];

  @override
  void initState() {
    super.initState();
    _dbService = serviceLocator<DatabaseService>();
    if (serviceLocator.isRegistered<RecurringTransactionService>()) {
      _recurringService = serviceLocator<RecurringTransactionService>();
    }
    _loadData();
    _recurringSub = _dbService.onRecurringChanged.listen((_) {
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
    _recurringSub?.cancel();
    _profileSub?.cancel();
    super.dispose();
  }

  Future<void> _loadData() async {
    try {
      final user = await _dbService.getUserProfile();
      await _dbService.ensurePredefinedCategories();
      final expenseCats = await _dbService.getExpenseCategories();
      final incomeCats = await _dbService.getIncomeCategories();
      final items = await _dbService.getAllRecurringTransactions();

      if (mounted) {
        setState(() {
          _currencySymbol = CurrencyHelper.normalizeSymbol(
            user?.currencySymbol,
          );
          _expenseCategories = expenseCats;
          _incomeCategories = incomeCats;
          _items = items;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _openForm({
    RecurringTransaction? existing,
    String? presetTitle,
    TransactionType? presetType,
    String? categoryHint,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.colors.cardBackground,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return _RecurringFormSheet(
          existing: existing,
          presetTitle: presetTitle,
          presetType: presetType,
          categoryHint: categoryHint,
          expenseCategories: _expenseCategories,
          incomeCategories: _incomeCategories,
          currencySymbol: _currencySymbol,
          onSave: (rule) async {
            if (existing != null) {
              await _dbService.updateRecurringTransaction(rule);
            } else {
              await _dbService.insertRecurringTransaction(rule);
            }
            if (ctx.mounted) Navigator.of(ctx).pop();
            await _loadData();
          },
        );
      },
    );
  }

  Future<void> _logNow(RecurringTransaction rule) async {
    if (_recurringService != null) {
      await _recurringService!.logRecurringNow(rule);
    } else {
      final now = DateTime.now();
      await _dbService.insertTransaction(
        TransactionItem(
          title: rule.title,
          amount: rule.amount,
          type: rule.type,
          categoryId: rule.categoryId,
          categoryName: rule.categoryName,
          categoryIcon: rule.categoryIcon,
          categoryColor: rule.categoryColor,
          paymentMethodName: rule.paymentMethodName ?? 'Bank',
          date: now,
          note: rule.note ?? '${rule.title} (Recurring)',
          createdAt: now,
          updatedAt: now,
        ),
      );
      final nextDue = rule.frequency.nextDateAfter(
        rule.nextDueDate,
        anchorDay: rule.startDate.day,
      );
      await _dbService.updateRecurringTransaction(
        rule.copyWith(lastLoggedDate: now, nextDueDate: nextDue, updatedAt: now),
      );
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Logged "${rule.title}" successfully'),
          backgroundColor: context.colors.income,
        ),
      );
    }
    await _loadData();
  }

  Future<void> _skipCycle(RecurringTransaction rule) async {
    if (_recurringService != null) {
      await _recurringService!.skipNextOccurrence(rule);
    } else {
      final nextDue = rule.frequency.nextDateAfter(
        rule.nextDueDate,
        anchorDay: rule.startDate.day,
      );
      await _dbService.updateRecurringTransaction(
        rule.copyWith(nextDueDate: nextDue, updatedAt: DateTime.now()),
      );
    }
    await _loadData();
  }

  Future<void> _toggleActive(RecurringTransaction rule, bool value) async {
    await _dbService.updateRecurringTransaction(
      rule.copyWith(isActive: value, updatedAt: DateTime.now()),
    );
    await _loadData();
  }

  Future<void> _deleteRule(RecurringTransaction rule) async {
    if (rule.id == null) return;
    await _dbService.deleteRecurringTransaction(rule.id!);
    await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;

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
          'Recurring & Bills',
          style: theme.textTheme.titleLarge?.copyWith(
            color: colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Add Recurring',
            icon: Icon(Icons.add_circle_outline_rounded, color: colors.primary),
            onPressed: () => _openForm(),
          ),
        ],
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
                      Text(
                        'Quick Add Common Schedules',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppDimens.dimen10),
                      Wrap(
                        spacing: AppDimens.dimen8,
                        runSpacing: AppDimens.dimen8,
                        children: _quickTemplates.map((tpl) {
                          return ActionChip(
                            backgroundColor: colors.primaryBackground,
                            side: BorderSide(
                              color: colors.primary.withValues(alpha: 0.3),
                            ),
                            avatar: Icon(
                              Icons.add_rounded,
                              size: 16,
                              color: colors.primary,
                            ),
                            label: Text(
                              tpl.label,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: colors.primary,
                              ),
                            ),
                            onPressed: () => _openForm(
                              presetTitle: tpl.label,
                              presetType: tpl.type,
                              categoryHint: tpl.categoryHint,
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: AppDimens.dimen20),
                      if (_items.isEmpty)
                        _buildEmptyState()
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: _items.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: AppDimens.dimen12),
                          itemBuilder: (_, index) =>
                              _buildRecurringCard(_items[index]),
                        ),
                      const SizedBox(height: AppDimens.dimen30),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildEmptyState() {
    final colors = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDimens.dimen24),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        children: [
          Icon(
            Icons.event_repeat_rounded,
            size: 40,
            color: colors.primary,
          ),
          const SizedBox(height: AppDimens.dimen12),
          Text(
            'No recurring bills or income yet',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          const SizedBox(height: AppDimens.dimen6),
          Text(
            'Automate Salary, Rent, EMI, Wi-Fi, or OTT subscriptions with auto-log or due reminders.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: colors.textSecondary),
          ),
          const SizedBox(height: AppDimens.dimen16),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: AppTextButton(
              title: 'Add Recurring Schedule',
              borderRadius: 12,
              onPressed: () => _openForm(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecurringCard(RecurringTransaction item) {
    final colors = context.colors;
    final isIncome = item.type.isIncome;
    final isDue = item.isDueOrOverdue();
    final statusColor = !item.isActive
        ? colors.textHint
        : (isDue ? colors.expense : colors.primary);

    return Container(
      padding: const EdgeInsets.all(AppDimens.dimen14),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: item.isActive && isDue
              ? colors.expense.withValues(alpha: 0.35)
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
                  color: item.categoryColorValue.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  item.categoryIconData,
                  color: item.categoryColorValue,
                  size: 20,
                ),
              ),
              const SizedBox(width: AppDimens.dimen12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: item.isActive
                            ? colors.textPrimary
                            : colors.textHint,
                      ),
                    ),
                    Text(
                      '${item.categoryName ?? (isIncome ? 'Income' : 'Expense')} • ${item.frequency.displayName}',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                item.formattedAmount(currencySymbol: _currencySymbol),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: isIncome ? colors.income : colors.expense,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.dimen10),
          Wrap(
            spacing: AppDimens.dimen8,
            runSpacing: AppDimens.dimen6,
            children: [
              _buildPill(
                label: item.isActive ? item.dueStatusText() : 'Paused',
                color: statusColor,
              ),
              _buildPill(
                label: item.autoLog ? 'Auto-log' : '1-tap Prompt',
                color: colors.textSecondary,
              ),
              if (item.reminderEnabled)
                _buildPill(label: 'Reminder On', color: colors.income),
            ],
          ),
          const SizedBox(height: AppDimens.dimen10),
          Row(
            children: [
              if (item.isActive) ...[
                OutlinedButton.icon(
                  onPressed: () => _logNow(item),
                  icon: const Icon(Icons.check_circle_outline_rounded, size: 16),
                  label: const Text('Log Now'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: colors.primary,
                    side: BorderSide(color: colors.primary),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppDimens.dimen10,
                      vertical: AppDimens.dimen4,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
                const SizedBox(width: AppDimens.dimen8),
                TextButton(
                  onPressed: () => _skipCycle(item),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.textSecondary,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Skip'),
                ),
              ],
              const Spacer(),
              Switch.adaptive(
                value: item.isActive,
                activeTrackColor: colors.primary,
                onChanged: (val) => _toggleActive(item, val),
              ),
              IconButton(
                tooltip: 'Edit',
                icon: Icon(
                  Icons.edit_outlined,
                  size: 19,
                  color: colors.textSecondary,
                ),
                onPressed: () => _openForm(existing: item),
              ),
              IconButton(
                tooltip: 'Delete',
                icon: Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: colors.expense,
                ),
                onPressed: () => _deleteRule(item),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPill({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.dimen8,
        vertical: AppDimens.dimen4,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }
}

class _RecurringFormSheet extends StatefulWidget {
  final RecurringTransaction? existing;
  final String? presetTitle;
  final TransactionType? presetType;
  final String? categoryHint;
  final List<CategoryModel> expenseCategories;
  final List<CategoryModel> incomeCategories;
  final String currencySymbol;
  final Future<void> Function(RecurringTransaction rule) onSave;

  const _RecurringFormSheet({
    required this.existing,
    this.presetTitle,
    this.presetType,
    this.categoryHint,
    required this.expenseCategories,
    required this.incomeCategories,
    required this.currencySymbol,
    required this.onSave,
  });

  @override
  State<_RecurringFormSheet> createState() => _RecurringFormSheetState();
}

class _RecurringFormSheetState extends State<_RecurringFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;

  late TransactionType _type;
  late RecurringFrequency _frequency;
  late DateTime _nextDueDate;
  late PaymentMode _paymentMode;
  late bool _autoLog;
  late bool _reminderEnabled;
  CategoryModel? _selectedCategory;
  bool _isSaving = false;

  List<CategoryModel> get _activeCategories =>
      _type == TransactionType.income
          ? widget.incomeCategories
          : widget.expenseCategories;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _type = existing?.type ?? widget.presetType ?? TransactionType.expense;
    _frequency = existing?.frequency ?? RecurringFrequency.monthly;
    _nextDueDate = existing?.nextDueDate ?? DateTime.now();
    _paymentMode = existing?.paymentMethodName != null
        ? PaymentMode.fromString(existing!.paymentMethodName!)
        : PaymentMode.bank;
    _autoLog = existing?.autoLog ?? true;
    _reminderEnabled = existing?.reminderEnabled ?? true;

    _titleController = TextEditingController(
      text: existing?.title ?? widget.presetTitle ?? '',
    );
    _amountController = TextEditingController(
      text: existing != null
          ? existing.amount.toStringAsFixed(
              existing.amount.truncateToDouble() == existing.amount ? 0 : 2,
            )
          : '',
    );

    _resolveInitialCategory(existing?.categoryId, widget.categoryHint);
  }

  void _resolveInitialCategory(int? existingCategoryId, String? hint) {
    final cats = _activeCategories;
    if (cats.isEmpty) {
      _selectedCategory = null;
      return;
    }
    if (existingCategoryId != null) {
      _selectedCategory = cats.firstWhere(
        (c) => c.id == existingCategoryId,
        orElse: () => cats.first,
      );
      return;
    }
    if (hint != null) {
      final match = cats.cast<CategoryModel?>().firstWhere(
        (c) => c!.name.toLowerCase().contains(hint.toLowerCase()),
        orElse: () => null,
      );
      if (match != null) {
        _selectedCategory = match;
        return;
      }
    }
    _selectedCategory = cats.first;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _pickDueDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextDueDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _nextDueDate = picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cats = _activeCategories;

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
                  widget.existing != null
                      ? 'Edit Recurring Schedule'
                      : 'New Recurring Schedule',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppDimens.dimen14),
                Row(
                  children: TransactionType.values.map((t) {
                    final selected = _type == t;
                    return Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: t == TransactionType.expense ? 8 : 0,
                        ),
                        child: ChoiceChip(
                          label: SizedBox(
                            width: double.infinity,
                            child: Text(
                              t.isIncome ? 'Income' : 'Expense',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          selected: selected,
                          selectedColor: colors.primary,
                          labelStyle: TextStyle(
                            color: selected ? Colors.white : colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                          onSelected: (_) {
                            setState(() {
                              _type = t;
                              _resolveInitialCategory(null, null);
                            });
                          },
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppDimens.dimen12),
                TextFormField(
                  controller: _titleController,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Title (e.g., Rent, Salary, Wi-Fi, OTT)',
                    filled: true,
                    fillColor: colors.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  validator: (val) => (val == null || val.trim().isEmpty)
                      ? 'Please enter a title'
                      : null,
                ),
                const SizedBox(height: AppDimens.dimen12),
                TextFormField(
                  controller: _amountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Amount',
                    prefixText: '${widget.currencySymbol} ',
                    filled: true,
                    fillColor: colors.inputFill,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  validator: (val) {
                    final parsed = double.tryParse(val?.trim() ?? '');
                    if (parsed == null || parsed <= 0) {
                      return 'Enter a valid amount greater than 0';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: AppDimens.dimen12),
                if (cats.isNotEmpty)
                  DropdownButtonFormField<CategoryModel>(
                    initialValue: _selectedCategory,
                    dropdownColor: colors.cardBackground,
                    decoration: InputDecoration(
                      labelText: 'Category',
                      filled: true,
                      fillColor: colors.inputFill,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    items: cats
                        .map(
                          (cat) => DropdownMenuItem(
                            value: cat,
                            child: Row(
                              children: [
                                Icon(
                                  cat.iconData,
                                  color: cat.colorValue,
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(cat.name),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) => setState(() => _selectedCategory = val),
                    validator: (val) =>
                        val == null ? 'Please select a category' : null,
                  ),
                const SizedBox(height: AppDimens.dimen12),
                Text(
                  'Frequency',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: AppDimens.dimen6),
                Wrap(
                  spacing: AppDimens.dimen8,
                  children: RecurringFrequency.values.map((freq) {
                    final selected = _frequency == freq;
                    return ChoiceChip(
                      label: Text(freq.displayName),
                      selected: selected,
                      selectedColor: colors.primary,
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : colors.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => setState(() => _frequency = freq),
                    );
                  }).toList(),
                ),
                const SizedBox(height: AppDimens.dimen12),
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: _pickDueDate,
                        borderRadius: BorderRadius.circular(14),
                        child: InputDecorator(
                          decoration: InputDecoration(
                            labelText: 'Next Due Date',
                            filled: true,
                            fillColor: colors.inputFill,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: Text(
                            DateFormat('dd MMM yyyy').format(_nextDueDate),
                            style: TextStyle(
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: AppDimens.dimen10),
                    Expanded(
                      child: DropdownButtonFormField<PaymentMode>(
                        initialValue: _paymentMode,
                        dropdownColor: colors.cardBackground,
                        decoration: InputDecoration(
                          labelText: 'Method',
                          filled: true,
                          fillColor: colors.inputFill,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        items: PaymentMode.values
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(m.displayName),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          if (val != null) setState(() => _paymentMode = val);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppDimens.dimen8),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: colors.primary,
                  title: Text(
                    'Auto-log on due date',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    _autoLog
                        ? 'Automatically creates transaction on due date'
                        : 'Sends a reminder so you can tap "Log Now"',
                    style: TextStyle(fontSize: 11, color: colors.textSecondary),
                  ),
                  value: _autoLog,
                  onChanged: (val) => setState(() => _autoLog = val),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: colors.primary,
                  title: Text(
                    'Bill Due Reminder',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'Notify when due or auto-logged',
                    style: TextStyle(fontSize: 11, color: colors.textSecondary),
                  ),
                  value: _reminderEnabled,
                  onChanged: (val) => setState(() => _reminderEnabled = val),
                ),
                const SizedBox(height: AppDimens.dimen14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: AppTextButton(
                    title: 'Save Recurring',
                    borderRadius: 14,
                    onPressed: _isSaving
                        ? null
                        : () async {
                            if (!(_formKey.currentState?.validate() ?? false) ||
                                _selectedCategory?.id == null) {
                              return;
                            }
                            setState(() => _isSaving = true);
                            final now = DateTime.now();
                            final existing = widget.existing;
                            final rule = RecurringTransaction(
                              id: existing?.id,
                              title: _titleController.text.trim(),
                              amount: double.parse(
                                _amountController.text.trim(),
                              ),
                              type: _type,
                              categoryId: _selectedCategory!.id!,
                              categoryName: _selectedCategory!.name,
                              categoryIcon: _selectedCategory!.icon,
                              categoryColor: _selectedCategory!.color,
                              paymentMethodName: _paymentMode.displayName,
                              frequency: _frequency,
                              startDate: existing?.startDate ?? _nextDueDate,
                              nextDueDate: _nextDueDate,
                              lastLoggedDate: existing?.lastLoggedDate,
                              autoLog: _autoLog,
                              reminderEnabled: _reminderEnabled,
                              isActive: existing?.isActive ?? true,
                              createdAt: existing?.createdAt ?? now,
                              updatedAt: now,
                            );
                            await widget.onSave(rule);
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
