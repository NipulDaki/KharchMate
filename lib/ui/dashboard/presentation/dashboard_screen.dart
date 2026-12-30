import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/helper/coach_mark_helper.dart';
import 'package:kharch_mate/helper/currency_helper.dart';
import 'package:kharch_mate/models/budget_item.dart';
import 'package:kharch_mate/models/financial_summary.dart';
import 'package:kharch_mate/extension/theme_extension.dart';
import 'package:kharch_mate/models/recurring_transaction.dart';
import 'package:kharch_mate/models/transaction_item.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/resources/app_colors.dart';
import 'package:kharch_mate/resources/app_dimension.dart';
import 'package:kharch_mate/router/app_routes.dart';
import 'package:kharch_mate/services/ad_service.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/services/quick_action_service.dart';
import 'package:kharch_mate/services/recurring_transaction_service.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';
import 'package:kharch_mate/services/sms_draft_service.dart';
import 'package:kharch_mate/services/sms_transaction_parser.dart';
import 'package:kharch_mate/ui/transaction/presentation/add_transaction_screen.dart';
import 'package:kharch_mate/widgets/dashboard_banner_ad_widget.dart';
import 'package:kharch_mate/widgets/month_year_picker_sheet.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late final DatabaseService _dbService;
  StreamSubscription<void>? _transactionSubscription;
  StreamSubscription<void>? _recurringSubscription;
  StreamSubscription<UserProfile>? _userProfileSubscription;
  UserProfile? _userProfile;
  FinancialSummary _summary = FinancialSummary.empty();
  List<TransactionItem> _recentTransactions = [];
  BudgetItem? _overallBudget;
  List<BudgetItem> _categoryBudgets = [];
  List<RecurringTransaction> _upcomingBills = [];
  List<SmsTransactionDraft> _pendingSmsDrafts = [];
  final bool _isBalanceVisible = true;
  DateTime _selectedDate = DateTime.now();
  int _touchedPieIndex = -1;

  String get _currencySymbol =>
      CurrencyHelper.normalizeSymbol(_userProfile?.currencySymbol);

  // Coach Mark Targets
  final GlobalKey _keyTotalBalance = GlobalKey();
  final GlobalKey _keyMonthSelector = GlobalKey();
  final GlobalKey _keyFabAdd = GlobalKey();
  final GlobalKey _keyNavReports = GlobalKey();

  @override
  void initState() {
    super.initState();
    _dbService = serviceLocator<DatabaseService>();
    _processRecurringAndLoad();
    _transactionSubscription = _dbService.onTransactionChanged.listen((_) {
      if (mounted) {
        _loadDashboardData();
      }
    });
    _recurringSubscription = _dbService.onRecurringChanged.listen((_) {
      if (mounted) {
        _loadDashboardData();
      }
    });
    _userProfileSubscription = _dbService.onUserProfileChanged.listen((
      profile,
    ) {
      if (mounted) {
        setState(() {
          _userProfile = profile;
        });
      }
    });

    // Show App Open Ad & Coach Mark tutorial on first install
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showAppOpenAdIfAvailable();
      _initDashboardCoachMark();
      _handlePendingQuickAction();
    });
  }

  Future<void> _handlePendingQuickAction() async {
    if (!serviceLocator.isRegistered<QuickActionService>()) return;
    final quickActionService = serviceLocator<QuickActionService>();
    final pendingAction = quickActionService.consumePendingAction();
    if (pendingAction != null && mounted) {
      await quickActionService.navigateForAction(pendingAction);
    }
  }

  void _initDashboardCoachMark() {
    CoachMarkHelper.showTutorial(
      context: context,
      storageKey: SecureStorageService.keyCoachMarkDashboard,
      targets: [
        CoachMarkHelper.createTarget(
          identify: 'dashboard_balance',
          keyTarget: _keyTotalBalance,
          title: 'Total Balance Overview',
          description:
              'View your real-time net balance calculated automatically from all your income and expenses.',
          stepIndex: 1,
          totalSteps: 4,
          icon: Icons.account_balance_wallet_rounded,
          align: ContentAlign.bottom,
        ),
        CoachMarkHelper.createTarget(
          identify: 'dashboard_month',
          keyTarget: _keyMonthSelector,
          title: 'Month & Year Filter',
          description:
              'Tap here anytime to filter transactions, inspect previous months, or plan ahead.',
          stepIndex: 2,
          totalSteps: 4,
          icon: Icons.calendar_today_rounded,
          align: ContentAlign.bottom,
        ),
        CoachMarkHelper.createTarget(
          identify: 'dashboard_fab',
          keyTarget: _keyFabAdd,
          title: 'Quick Add Income & Expense',
          description:
              'Tap this center "+" button to record an expense or log income in under 5 seconds.',
          stepIndex: 3,
          totalSteps: 4,
          icon: Icons.add_circle_rounded,
          shape: ShapeLightFocus.Circle,
          align: ContentAlign.top,
        ),
        CoachMarkHelper.createTarget(
          identify: 'dashboard_reports',
          keyTarget: _keyNavReports,
          title: 'Visual Reports & Analytics',
          description:
              'Analyze your monthly spending patterns, category charts, and income vs expense ratios.',
          stepIndex: 4,
          totalSteps: 4,
          icon: Icons.bar_chart_rounded,
          align: ContentAlign.top,
        ),
      ],
    );
  }

  void _showAppOpenAdIfAvailable() {
    if (serviceLocator.isRegistered<AdService>()) {
      final adService = serviceLocator<AdService>();
      // Suppress App Open ad if Coach Mark tutorial is actively showing
      if (!CoachMarkHelper.isShowing) {
        adService.showAppOpenAdOnDashboard();
      }
    }
  }

  @override
  void dispose() {
    CoachMarkHelper.dismissActiveTutorial();
    _transactionSubscription?.cancel();
    _recurringSubscription?.cancel();
    _userProfileSubscription?.cancel();
    super.dispose();
  }

  Future<void> _processRecurringAndLoad() async {
    if (serviceLocator.isRegistered<RecurringTransactionService>()) {
      try {
        await serviceLocator<RecurringTransactionService>()
            .processDueRecurringTransactions();
      } catch (_) {}
    }
    await _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    try {
      final user = await _dbService.getUserProfile();
      final summary = await _dbService.getMonthlySummary(
        _selectedDate.month,
        _selectedDate.year,
      );
      final recent = await _dbService.getRecentTransactions(limit: 5);
      final overallBudget = await _dbService.getOverallBudget(
        _selectedDate.month,
        _selectedDate.year,
      );
      final categoryBudgets = await _dbService.getCategoryBudgets(
        _selectedDate.month,
        _selectedDate.year,
      );
      final upcomingBills = await _dbService.getUpcomingRecurringTransactions(
        withinDays: 30,
        limit: 3,
      );
      final smsDrafts = serviceLocator.isRegistered<SmsDraftService>()
          ? await serviceLocator<SmsDraftService>().fetchPendingDrafts()
          : const <SmsTransactionDraft>[];

      if (mounted) {
        setState(() {
          _userProfile = user;
          _summary = summary;
          _recentTransactions = recent.take(5).toList();
          _overallBudget = overallBudget;
          _categoryBudgets = categoryBudgets;
          _upcomingBills = upcomingBills;
          _pendingSmsDrafts = smsDrafts;
          _touchedPieIndex = -1;
        });
      }
    } catch (_) {}
  }

  Widget _buildSmsDraftCard(ThemeData theme) {
    final colors = context.colors;
    final draft = _pendingSmsDrafts.first;
    final subtitleParts = <String>[
      if (draft.merchant != null && draft.merchant!.isNotEmpty) draft.merchant!,
      if (draft.sender.isNotEmpty) draft.sender,
      DateFormat('dd MMM, hh:mm a').format(draft.date),
    ];

    return Container(
      padding: const EdgeInsets.all(AppDimens.dimen16),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppDimens.dimen16),
        border: Border.all(color: colors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colors.primaryBackground,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.sms_outlined,
                  color: colors.primary,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      draft.headline,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitleParts.join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => _dismissSmsDraft(draft),
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: colors.textHint,
                ),
                tooltip: 'Dismiss',
                constraints: const BoxConstraints(),
                padding: const EdgeInsets.all(4),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => _editSmsDraft(draft),
                child: Text(
                  'Edit',
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: AppColors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: () => _confirmSmsDraft(draft),
                icon: const Icon(Icons.check_rounded, size: 16),
                label: const Text(
                  'Log Now',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmSmsDraft(SmsTransactionDraft draft) async {
    final categories = draft.type == TransactionType.income
        ? await _dbService.getIncomeCategories()
        : await _dbService.getExpenseCategories();

    if (categories.isEmpty) {
      await _editSmsDraft(draft);
      return;
    }

    final category = categories.first;
    final now = DateTime.now();
    await _dbService.insertTransaction(
      TransactionItem(
        title: draft.merchant ?? category.name,
        amount: draft.amount,
        type: draft.type,
        categoryId: category.id ?? 0,
        categoryName: category.name,
        categoryIcon: category.icon,
        categoryColor: category.color,
        paymentMethodName: draft.paymentMode.displayName,
        date: draft.date,
        note: draft.merchant ?? 'Logged from SMS draft',
        createdAt: now,
        updatedAt: now,
      ),
    );

    if (serviceLocator.isRegistered<SmsDraftService>()) {
      await serviceLocator<SmsDraftService>().markDraftHandled(draft.id);
    }

    if (mounted) {
      setState(() {
        _pendingSmsDrafts.removeWhere((d) => d.id == draft.id);
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${draft.headline.replaceAll('?', '')} logged!'),
          backgroundColor: AppColors.income,
          duration: const Duration(seconds: 2),
        ),
      );
      _loadDashboardData();
    }
  }

  Future<void> _editSmsDraft(SmsTransactionDraft draft) async {
    final now = DateTime.now();
    final prefilled = TransactionItem(
      title: draft.merchant,
      amount: draft.amount,
      type: draft.type,
      categoryId: 0,
      paymentMethodName: draft.paymentMode.displayName,
      date: draft.date,
      note: draft.merchant,
      createdAt: now,
      updatedAt: now,
    );

    await context.push(
      AppRoutes.addTransaction.path,
      extra: AddTransactionLaunchArgs(
        initialTransaction: prefilled,
        initialType: draft.type,
      ),
    );

    if (serviceLocator.isRegistered<SmsDraftService>()) {
      await serviceLocator<SmsDraftService>().markDraftHandled(draft.id);
    }
    if (mounted) {
      setState(() {
        _pendingSmsDrafts.removeWhere((d) => d.id == draft.id);
      });
    }
  }

  Future<void> _dismissSmsDraft(SmsTransactionDraft draft) async {
    if (serviceLocator.isRegistered<SmsDraftService>()) {
      await serviceLocator<SmsDraftService>().markDraftHandled(draft.id);
    }
    if (mounted) {
      setState(() {
        _pendingSmsDrafts.removeWhere((d) => d.id == draft.id);
      });
    }
  }

  Future<void> _quickLogUpcomingBill(RecurringTransaction rule) async {
    if (serviceLocator.isRegistered<RecurringTransactionService>()) {
      await serviceLocator<RecurringTransactionService>().logRecurringNow(rule);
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
          content: Text('Logged "${rule.title}"'),
          backgroundColor: context.colors.income,
        ),
      );
    }
    await _loadDashboardData();
  }

  String get _greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning,';
    if (hour < 17) return 'Good Afternoon,';
    return 'Good Evening,';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    final userName = _userProfile?.name.trim().isNotEmpty == true
        ? _userProfile!.name.split(' ').first
        : 'User';
    final userInitials = _userProfile?.initials ?? 'U';

    return Scaffold(
      backgroundColor: colors.scaffoldBackground,
      bottomNavigationBar: _buildBottomNav(context),
      floatingActionButton: FloatingActionButton(
        key: _keyFabAdd,
        backgroundColor: colors.primary,
        shape: const CircleBorder(),
        elevation: 4,
        onPressed: () async {
          final result = await context.push<dynamic>(
            AppRoutes.addTransaction.path,
          );
          if (result != null && mounted) {
            _loadDashboardData();
          }
        },
        child: const Icon(Icons.add, color: AppColors.white, size: 28),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      body: Stack(
        children: [
          SafeArea(
            child: RefreshIndicator(
              color: colors.primary,
              onRefresh: _loadDashboardData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppDimens.dimen16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: AppDimens.dimen12),

                    // Top Header: Greeting, User Name, Notification, Avatar
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _greeting,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              userName,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: colors.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            GestureDetector(
                              onTap: () {
                                context.push(AppRoutes.userProfile.path);
                              },
                              child: CircleAvatar(
                                radius: 20,
                                backgroundColor: AppColors.primaryLight,
                                child: Text(
                                  userInitials,
                                  style: const TextStyle(
                                    color: AppColors.primaryDark,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 16,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),

                    const SizedBox(height: AppDimens.dimen16),

                    // Month Selector Dropdown
                    _buildMonthSelector(context),

                    const SizedBox(height: AppDimens.dimen16),

                    // Total Balance Card
                    _buildTotalBalanceCard(theme),

                    const SizedBox(height: AppDimens.dimen12),

                    // Income & Expenses Summary Row
                    _buildIncomeExpenseRow(theme),

                    const SizedBox(height: AppDimens.dimen12),

                    // Savings Card
                    _buildSavingsCard(theme),

                    const SizedBox(height: AppDimens.dimen12),

                    // Monthly Budget Summary Card
                    _buildBudgetSummaryCard(theme),

                    const SizedBox(height: AppDimens.dimen12),

                    // Upcoming Bills & Recurring Schedules Card
                    _buildUpcomingBillsCard(theme),

                    if (_pendingSmsDrafts.isNotEmpty) ...[
                      const SizedBox(height: AppDimens.dimen12),
                      _buildSmsDraftCard(theme),
                    ],

                    const SizedBox(height: AppDimens.dimen16),

                    // Inline Banner Ad (above Pie Chart)
                    const DashboardBannerAdWidget(),

                    const SizedBox(height: AppDimens.dimen8),

                    // Expense by Category Section
                    _buildExpenseByCategory(theme),

                    const SizedBox(height: AppDimens.dimen24),

                    // Recent Transactions
                    _buildRecentTransactions(theme),

                    const SizedBox(height: AppDimens.dimen40),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMonthSelector(BuildContext context) {
    final monthLabel = DateFormat('MMMM yyyy').format(_selectedDate);

    return InkWell(
      key: _keyMonthSelector,
      onTap: () async {
        final result = await showMonthYearPickerSheet(
          context: context,
          initialDate: _selectedDate,
        );
        if (result != null && result.date != null) {
          setState(() => _selectedDate = result.date!);
          _loadDashboardData();
        }
      },
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: context.colors.cardBackground,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: context.colors.cardBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.calendar_today_rounded,
              size: 16,
              color: context.colors.primary,
            ),
            const SizedBox(width: 8),
            Text(
              monthLabel,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.colors.textPrimary,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: context.colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTotalBalanceCard(ThemeData theme) {
    final colors = context.colors;
    return Container(
      key: _keyTotalBalance,
      width: double.infinity,
      padding: const EdgeInsets.all(AppDimens.dimen20),
      decoration: BoxDecoration(
        gradient: colors.linearGradient,
        borderRadius: BorderRadius.circular(AppDimens.dimen16),
        boxShadow: [
          BoxShadow(
            color: colors.primary.withValues(alpha: 0.3),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(
                    "Total Balance",
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: AppColors.white.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppDimens.dimen8),
          Text(
            _isBalanceVisible
                ? _summary.formattedBalance(symbol: _currencySymbol)
                : '••••••••',
            style: theme.textTheme.headlineMedium?.copyWith(
              color: AppColors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIncomeExpenseRow(ThemeData theme) {
    final colors = context.colors;
    return Row(
      children: [
        // Income
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(AppDimens.dimen16),
            decoration: BoxDecoration(
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(AppDimens.dimen16),
              border: Border.all(color: colors.cardBorder),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: colors.incomeContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.arrow_upward_rounded,
                    color: colors.income,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Income",
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _summary.formattedIncome(symbol: _currencySymbol),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.income,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        // Expenses
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(AppDimens.dimen16),
            decoration: BoxDecoration(
              color: colors.cardBackground,
              borderRadius: BorderRadius.circular(AppDimens.dimen16),
              border: Border.all(color: colors.cardBorder),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: colors.expenseContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.arrow_downward_rounded,
                    color: colors.expense,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Expenses",
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _summary.formattedExpense(symbol: _currencySymbol),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.expense,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSavingsCard(ThemeData theme) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppDimens.dimen16,
        vertical: AppDimens.dimen14,
      ),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppDimens.dimen16),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: colors.savingsContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.savings_rounded,
              color: colors.savings,
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  "Savings",
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _summary.formattedSavings(symbol: _currencySymbol),
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.savings,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBudgetSummaryCard(ThemeData theme) {
    final colors = context.colors;
    final overall = _overallBudget;
    final alertCount = [
      ?overall,
      ..._categoryBudgets,
    ].where((b) => b.amountLimit > 0 && (b.isAtOrOverLimit || b.isNearLimit)).length;

    Color progressColor = colors.income;
    if (overall != null) {
      if (overall.isAtOrOverLimit) {
        progressColor = colors.expense;
      } else if (overall.isNearLimit) {
        progressColor = colors.primary;
      }
    }

    return InkWell(
      onTap: () async {
        await context.push(AppRoutes.budget.path, extra: _selectedDate);
        if (mounted) {
          _loadDashboardData();
        }
      },
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(AppDimens.dimen16),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: alertCount > 0
                ? colors.primary.withValues(alpha: 0.4)
                : colors.cardBorder,
          ),
        ),
        child: overall == null
            ? Row(
                children: [
                  Container(
                    width: AppDimens.dimen40,
                    height: AppDimens.dimen40,
                    decoration: BoxDecoration(
                      color: colors.primaryBackground,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.pie_chart_outline_rounded,
                      color: colors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: AppDimens.dimen12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _categoryBudgets.isNotEmpty
                              ? 'Category Budgets (${_categoryBudgets.length})'
                              : 'Set Monthly Budget',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          alertCount > 0
                              ? '$alertCount budget alert${alertCount > 1 ? 's' : ''} active'
                              : 'Track spending limits & get overspend alerts',
                          style: TextStyle(
                            fontSize: 12,
                            color: alertCount > 0
                                ? colors.expense
                                : colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.textSecondary,
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.account_balance_wallet_outlined,
                        color: colors.primary,
                        size: 18,
                      ),
                      const SizedBox(width: AppDimens.dimen8),
                      Expanded(
                        child: Text(
                          'Monthly Budget',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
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
                          '${overall.spentPercentageInt}%',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: progressColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppDimens.dimen4),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colors.textSecondary,
                        size: 20,
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDimens.dimen8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${overall.formattedSpent(symbol: _currencySymbol)} / ${overall.formattedLimit(symbol: _currencySymbol)}',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      Text(
                        overall.isExceeded
                            ? 'Over by ${CurrencyHelper.formatAmount(overall.overspentAmount, symbol: _currencySymbol)}'
                            : '${overall.formattedRemaining(symbol: _currencySymbol)} left',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: overall.isExceeded
                              ? colors.expense
                              : colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppDimens.dimen8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: overall.spentPercentage,
                      minHeight: 7,
                      backgroundColor: colors.elevatedSurface,
                      valueColor: AlwaysStoppedAnimation<Color>(progressColor),
                    ),
                  ),
                  if (alertCount > 0) ...[
                    const SizedBox(height: AppDimens.dimen6),
                    Text(
                      '$alertCount budget alert${alertCount > 1 ? 's' : ''} active — tap to review',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: overall.isAtOrOverLimit
                            ? colors.expense
                            : colors.primaryDark,
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _buildUpcomingBillsCard(ThemeData theme) {
    final colors = context.colors;

    return Container(
      padding: const EdgeInsets.all(AppDimens.dimen16),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.event_repeat_rounded,
                color: colors.primary,
                size: 18,
              ),
              const SizedBox(width: AppDimens.dimen8),
              Expanded(
                child: Text(
                  'Upcoming Bills',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              InkWell(
                onTap: () async {
                  await context.push(AppRoutes.recurringTransactions.path);
                  if (mounted) _loadDashboardData();
                },
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppDimens.dimen6,
                    vertical: AppDimens.dimen4,
                  ),
                  child: Text(
                    _upcomingBills.isEmpty ? 'Schedule' : 'Manage',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppDimens.dimen10),
          if (_upcomingBills.isEmpty)
            InkWell(
              onTap: () async {
                await context.push(AppRoutes.recurringTransactions.path);
                if (mounted) _loadDashboardData();
              },
              borderRadius: BorderRadius.circular(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'No upcoming bills due in 30 days. Tap to schedule Salary, Rent, EMI, Wi-Fi or OTT.',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.textSecondary,
                    size: 20,
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _upcomingBills.length,
              separatorBuilder: (_, _) => Divider(
                height: 14,
                color: colors.divider,
              ),
              itemBuilder: (_, index) {
                final bill = _upcomingBills[index];
                final isDue = bill.isDueOrOverdue();
                return Row(
                  children: [
                    Container(
                      width: AppDimens.dimen34,
                      height: AppDimens.dimen34,
                      decoration: BoxDecoration(
                        color: bill.categoryColorValue.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        bill.categoryIconData,
                        color: bill.categoryColorValue,
                        size: 17,
                      ),
                    ),
                    const SizedBox(width: AppDimens.dimen10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            bill.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            '${bill.dueStatusText()} • ${bill.frequency.displayName}',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: isDue
                                  ? colors.expense
                                  : colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppDimens.dimen8),
                    Text(
                      bill.formattedAmount(currencySymbol: _currencySymbol),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: bill.type.isIncome
                            ? colors.income
                            : colors.expense,
                      ),
                    ),
                    const SizedBox(width: AppDimens.dimen8),
                    InkWell(
                      onTap: () => _quickLogUpcomingBill(bill),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppDimens.dimen10,
                          vertical: AppDimens.dimen4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryBackground,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: colors.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          'Log',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildExpenseByCategory(ThemeData theme) {
    final colors = context.colors;
    final breakdown = _summary.categoryBreakdown;
    final hasExpenses = breakdown.isNotEmpty && _summary.totalExpense > 0;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppDimens.dimen16),
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppDimens.dimen16),
        border: Border.all(color: colors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                "Expense by Category",
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (hasExpenses)
                Text(
                  _summary.formattedExpense(symbol: _currencySymbol),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.expense,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppDimens.dimen16),
          if (!hasExpenses)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  "No expense recorded for this month",
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.textHint,
                  ),
                ),
              ),
            )
          else ...[
            // Pie Chart
            Center(
              child: SizedBox(
                height: 190,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    PieChart(
                      PieChartData(
                        pieTouchData: PieTouchData(
                          touchCallback:
                              (FlTouchEvent event, pieTouchResponse) {
                                setState(() {
                                  if (!event.isInterestedForInteractions ||
                                      pieTouchResponse == null ||
                                      pieTouchResponse.touchedSection == null) {
                                    _touchedPieIndex = -1;
                                    return;
                                  }
                                  _touchedPieIndex = pieTouchResponse
                                      .touchedSection!
                                      .touchedSectionIndex;
                                });
                              },
                        ),
                        borderData: FlBorderData(show: false),
                        sectionsSpace: 2,
                        centerSpaceRadius: 46,
                        startDegreeOffset: -90,
                        sections: _buildPieChartSections(breakdown),
                      ),
                    ),
                    _buildPieCenterInfo(theme, breakdown),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppDimens.dimen16),
            // Category breakdown items
            Column(
              children: breakdown.asMap().entries.map((entry) {
                final index = entry.key;
                final item = entry.value;
                final isSelected = _touchedPieIndex == index;

                return InkWell(
                  onTap: () {
                    setState(() {
                      _touchedPieIndex = _touchedPieIndex == index ? -1 : index;
                    });
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 6,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? item.colorValue.withValues(alpha: 0.1)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 12,
                          height: 12,
                          decoration: BoxDecoration(
                            color: item.colorValue,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            item.categoryName,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.textPrimary,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        Text(
                          item.formattedAmount(symbol: _currencySymbol),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.textSecondary,
                            fontWeight: isSelected
                                ? FontWeight.w600
                                : FontWeight.normal,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          item.formattedPercentage,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: isSelected
                                ? item.colorValue
                                : colors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPieCenterInfo(
    ThemeData theme,
    List<CategorySpending> breakdown,
  ) {
    if (_touchedPieIndex >= 0 && _touchedPieIndex < breakdown.length) {
      final touchedItem = breakdown[_touchedPieIndex];
      return Padding(
        padding: const EdgeInsets.all(4.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              touchedItem.categoryName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: touchedItem.colorValue,
                fontWeight: FontWeight.w700,
                fontSize: 11,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              touchedItem.formattedAmount(symbol: _currencySymbol),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
                fontSize: 13,
              ),
            ),
            Text(
              touchedItem.formattedPercentage,
              style: theme.textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontSize: 10,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          "Total",
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          _summary.formattedExpense(symbol: _currencySymbol),
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  List<PieChartSectionData> _buildPieChartSections(
    List<CategorySpending> breakdown,
  ) {
    return breakdown.asMap().entries.map((entry) {
      final index = entry.key;
      final item = entry.value;
      final isTouched = index == _touchedPieIndex;
      final radius = isTouched ? 34.0 : 26.0;
      final showTitle = isTouched || item.percentage >= 8.0;

      return PieChartSectionData(
        color: item.colorValue,
        value: item.amount > 0 ? item.amount : 0.001,
        title: showTitle ? '${item.percentage.toStringAsFixed(0)}%' : '',
        radius: radius,
        titleStyle: TextStyle(
          fontSize: isTouched ? 12.0 : 10.0,
          fontWeight: FontWeight.bold,
          color: Colors.white,
          shadows: const [Shadow(color: Colors.black38, blurRadius: 2)],
        ),
        titlePositionPercentageOffset: 0.55,
      );
    }).toList();
  }

  Widget _buildRecentTransactions(ThemeData theme) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              "Recent Transactions",
              style: theme.textTheme.titleMedium?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
            TextButton(
              onPressed: () {
                context.go(AppRoutes.transaction.path);
              },
              child: Text(
                "View All",
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: AppColors.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppDimens.dimen8),
        if (_recentTransactions.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.white,
              borderRadius: BorderRadius.circular(AppDimens.dimen16),
              border: Border.all(color: AppColors.borderColor),
            ),
            child: Column(
              children: [
                Text(
                  "No transactions yet. Tap '+' below to add your first expense or income!",
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textHint,
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () {
                    context.push(
                      AppRoutes.appTutorial.path,
                      extra: true,
                    );
                  },
                  icon: const Icon(
                    Icons.menu_book_rounded,
                    size: 16,
                    color: AppColors.primary,
                  ),
                  label: const Text(
                    'View App Tutorial',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: AppColors.primaryLight),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          ..._recentTransactions
              .take(5)
              .map((tx) => _buildTransactionCard(tx, theme)),
      ],
    );
  }

  Widget _buildTransactionCard(TransactionItem tx, ThemeData theme) {
    final colors = context.colors;
    final isIncome = tx.type.isIncome;

    return InkWell(
      onTap: () async {
        final result = await context.push<dynamic>(
          AppRoutes.transactionDetails.path,
          extra: tx,
        );
        if (result != null && mounted) {
          _loadDashboardData();
        }
      },
      borderRadius: BorderRadius.circular(AppDimens.dimen16),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(AppDimens.dimen12),
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppDimens.dimen16),
          border: Border.all(color: colors.cardBorder),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tx.categoryColorValue.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                tx.categoryIconData,
                color: tx.categoryColorValue,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tx.displayTitle,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${isIncome ? "Income" : "Expense"} • ${tx.formattedDate}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.textHint,
                    ),
                  ),
                ],
              ),
            ),
            Text(
              tx.formattedAmount(currencySymbol: _currencySymbol),
              style: theme.textTheme.titleSmall?.copyWith(
                color: isIncome ? colors.income : colors.expense,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNav(BuildContext context) {
    return BottomAppBar(
      shape: const CircularNotchedRectangle(),
      notchMargin: 8.0,
      color: context.colors.bottomNavBackground,
      elevation: 8,
      child: SizedBox(
        height: 60,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _buildNavItem(Icons.home_rounded, "Home", true, () {}),
            _buildNavItem(
              Icons.receipt_long_rounded,
              "Transactions",
              false,
              () {
                context.go(AppRoutes.transaction.path);
              },
            ),
            const SizedBox(width: 48), // Spacer for FAB
            _buildNavItem(
              Icons.bar_chart_rounded,
              "Reports",
              false,
              () {
                context.go(AppRoutes.report.path);
              },
              key: _keyNavReports,
            ),
            _buildNavItem(Icons.settings_rounded, "Settings", false, () {
              context.go(AppRoutes.settings.path);
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem(
    IconData icon,
    String label,
    bool isSelected,
    VoidCallback onTap, {
    Key? key,
  }) {
    final color = isSelected
        ? context.colors.bottomNavSelected
        : context.colors.bottomNavUnselected;

    return InkWell(
      key: key,
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
