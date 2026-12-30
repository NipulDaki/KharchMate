import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:kharch_mate/di/service_locator.dart';
import 'package:kharch_mate/extension/theme_extension.dart';
import 'package:kharch_mate/helper/coach_mark_helper.dart';
import 'package:kharch_mate/helper/currency_helper.dart';
import 'package:kharch_mate/models/user_profile.dart';
import 'package:kharch_mate/resources/app_colors.dart';
import 'package:kharch_mate/resources/app_dimension.dart';
import 'package:kharch_mate/router/app_routes.dart';
import 'package:kharch_mate/services/ad_service.dart';
import 'package:kharch_mate/services/analytics_service.dart';
import 'package:kharch_mate/services/app_lock_service.dart';
import 'package:kharch_mate/services/database_service.dart';
import 'package:kharch_mate/services/notification_service.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';
import 'package:kharch_mate/services/sms_draft_service.dart';
import 'package:kharch_mate/services/theme_service.dart';
import 'package:kharch_mate/ui/lock/presentation/pin_setup_sheet.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final DatabaseService _dbService;
  late final ThemeService _themeService;
  AdService? _adService;
  AppLockService? _appLockService;
  SmsDraftService? _smsDraftService;
  UserProfile? _userProfile;
  bool _isDarkMode = false;
  bool _canUseBiometrics = false;
  String _appVersion = '1.0';
  StreamSubscription<UserProfile>? _userProfileSubscription;
  StreamSubscription<bool>? _adFreeSubscription;

  @override
  void initState() {
    super.initState();
    _dbService = serviceLocator<DatabaseService>();
    _themeService = serviceLocator<ThemeService>();
    _isDarkMode = _themeService.isDarkMode;
    _loadUserProfile();
    _loadAppVersion();
    _userProfileSubscription = _dbService.onUserProfileChanged.listen((
      profile,
    ) {
      if (mounted) {
        setState(() {
          _userProfile = profile;
          _isDarkMode = profile.isDarkMode;
        });
      }
    });

    if (serviceLocator.isRegistered<AdService>()) {
      _adService = serviceLocator<AdService>();
      _adFreeSubscription = _adService!.onAdFreeChanged.listen((_) {
        if (mounted) {
          setState(() {});
        }
      });
      // Preload rewarded ad so it's ready when user wants to watch
      _adService!.loadRewardedAd();
    }

    if (serviceLocator.isRegistered<AppLockService>()) {
      _appLockService = serviceLocator<AppLockService>();
      _loadBiometricSupport();
    }

    if (serviceLocator.isRegistered<SmsDraftService>()) {
      _smsDraftService = serviceLocator<SmsDraftService>();
    }

    // Show coach mark tutorial on first install/visit
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initSettingsCoachMarks();
    });
  }

  // Coach Mark Targets
  final GlobalKey _keyAdFreeCard = GlobalKey();
  final GlobalKey _keyCategoriesTile = GlobalKey();
  final GlobalKey _keyCurrencyTile = GlobalKey();

  void _initSettingsCoachMarks({bool force = false}) {
    CoachMarkHelper.showTutorial(
      context: context,
      storageKey: SecureStorageService.keyCoachMarkSettingsAdFree,
      forceShow: force,
      targets: [
        CoachMarkHelper.createTarget(
          identify: 'settings_ad_free',
          keyTarget: _keyAdFreeCard,
          title: '1-Day Ad-Free Pass (Remove Ads)',
          description:
              'Watch a quick rewarded ad anytime to enjoy KharchMate completely ad-free for 1 whole day! You can renew it whenever it expires.',
          stepIndex: 1,
          totalSteps: 3,
          icon: Icons.workspace_premium_rounded,
          align: ContentAlign.bottom,
        ),
        CoachMarkHelper.createTarget(
          identify: 'settings_currency',
          keyTarget: _keyCurrencyTile,
          title: 'Select Currency',
          description:
              'Choose your preferred currency symbol (₹, \$, €, £, and more) to match your local format.',
          stepIndex: 2,
          totalSteps: 3,
          icon: Icons.currency_exchange_rounded,
          align: ContentAlign.bottom,
        ),
        CoachMarkHelper.createTarget(
          identify: 'settings_categories',
          keyTarget: _keyCategoriesTile,
          title: 'Manage Categories',
          description:
              'Manage predefined categories and create custom ones with unique icons and vibrant colors.',
          stepIndex: 3,
          totalSteps: 3,
          icon: Icons.grid_view_rounded,
          align: ContentAlign.bottom,
        ),
      ],
    );
  }

  @override
  void dispose() {
    CoachMarkHelper.dismissActiveTutorial();
    _userProfileSubscription?.cancel();
    _adFreeSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadUserProfile() async {
    try {
      final user = await _dbService.getUserProfile();
      if (mounted) {
        setState(() {
          _userProfile = user;
          _isDarkMode = user?.isDarkMode ?? false;
        });
      }
    } catch (_) {}
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (mounted) {
        final parts = info.version.split('.');
        final formattedVersion =
            parts.length >= 2 ? '${parts[0]}.${parts[1]}' : info.version;
        setState(() {
          _appVersion = formattedVersion;
        });
      }
    } catch (_) {}
  }

  Future<void> _toggleDarkMode(bool value) async {
    setState(() => _isDarkMode = value);
    try {
      await _themeService.toggleDarkMode(value);
      _userProfile = _userProfile?.copyWith(isDarkMode: value);
    } catch (_) {}
  }

  Future<void> _toggleSmsDrafts(bool enable) async {
    final smsService = _smsDraftService;
    if (smsService == null) return;

    final updated = await smsService.setEnabled(enable);
    if (!mounted) return;
    setState(() {});

    if (enable && !updated) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'SMS permission is required to detect local bank/UPI drafts.',
          ),
          backgroundColor: AppColors.expense,
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          enable
              ? 'Offline Bank/UPI SMS drafts enabled.'
              : 'Bank/UPI SMS drafts disabled.',
        ),
        backgroundColor: enable ? AppColors.income : null,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _loadBiometricSupport() async {
    final canUse = await _appLockService?.canUseBiometrics() ?? false;
    if (mounted) {
      setState(() => _canUseBiometrics = canUse);
    }
  }

  Future<void> _toggleAppLock(bool enable) async {
    final lockService = _appLockService;
    if (lockService == null) return;

    if (enable) {
      final pin = await showPinSetupSheet(
        context: context,
        mode: PinSheetMode.create,
      );
      if (pin == null || !mounted) return;

      bool enableBiometric = false;
      if (_canUseBiometrics) {
        enableBiometric = await _askEnableBiometrics();
      }

      await lockService.enableWithPin(pin, enableBiometric: enableBiometric);
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('App Lock enabled to protect your data & receipts.'),
            backgroundColor: AppColors.income,
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    // Verify identity before disabling App Lock.
    bool verified = false;
    if (lockService.isBiometricEnabled && _canUseBiometrics) {
      verified = await lockService.authenticateWithBiometrics(
        reason: 'Authenticate to disable App Lock',
      );
    }
    if (!verified && mounted) {
      final pin = await showPinSetupSheet(
        context: context,
        mode: PinSheetMode.verify,
        appLockService: lockService,
      );
      verified = pin != null;
    }

    if (!verified || !mounted) return;
    await lockService.disable();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('App Lock disabled.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<bool> _askEnableBiometrics() async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final colors = ctx.colors;
        return AlertDialog(
          backgroundColor: colors.cardBackground,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Enable Biometric Unlock?',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
          content: Text(
            'Use Fingerprint or Face ID for faster access alongside your 4-digit PIN.',
            style: TextStyle(color: colors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                'PIN Only',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.primary,
                foregroundColor: AppColors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Enable'),
            ),
          ],
        );
      },
    );
    if (result != true) return false;
    return await _appLockService?.authenticateWithBiometrics(
          reason: 'Verify biometrics to enable unlock',
        ) ??
        false;
  }

  Future<void> _toggleBiometricUnlock(bool enable) async {
    final lockService = _appLockService;
    if (lockService == null || !lockService.isEnabled) return;

    if (enable) {
      final verified = await lockService.authenticateWithBiometrics(
        reason: 'Verify biometrics to enable unlock',
      );
      if (!verified) return;
    }

    await lockService.setBiometricEnabled(enable);
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _changeAppLockPin() async {
    final lockService = _appLockService;
    if (lockService == null || !lockService.isEnabled) return;

    final newPin = await showPinSetupSheet(
      context: context,
      mode: PinSheetMode.change,
      appLockService: lockService,
    );
    if (newPin == null || !mounted) return;

    await lockService.updatePin(newPin);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('4-digit PIN updated successfully.'),
          backgroundColor: AppColors.income,
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _showCurrencyPicker() async {
    final currencies = CurrencyHelper.supportedCurrencies;

    final colors = context.colors;

    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      backgroundColor: colors.cardBackground,
      builder: (ctx) {
        final sheetColors = ctx.colors;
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
                      color: sheetColors.cardBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Select Currency',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: sheetColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: currencies.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: sheetColors.divider),
                    itemBuilder: (context, index) {
                      final item = currencies[index];
                      final isSelected =
                          (_userProfile?.currencyCode ?? 'INR') == item.code;

                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: isSelected
                              ? sheetColors.primaryBackground
                              : sheetColors.cardBorder.withValues(alpha: 0.25),
                          child: Text(
                            item.symbol,
                            style: TextStyle(
                              fontSize: item.symbol.length > 2 ? 11 : 14,
                              color: isSelected
                                  ? sheetColors.primary
                                  : sheetColors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        title: Text(
                          '${item.name} (${item.code})',
                          style: TextStyle(
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: sheetColors.textPrimary,
                          ),
                        ),
                        trailing: isSelected
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: sheetColors.primary,
                              )
                            : null,
                        onTap: () async {
                          Navigator.of(context).pop();
                          final current =
                              _userProfile ??
                              await _dbService.getUserProfile() ??
                              UserProfile.empty();
                          final updated = current.copyWith(
                            currencyCode: item.code,
                            currencySymbol: item.symbol,
                          );
                          final saved = await _dbService.saveUserProfile(
                            updated,
                          );
                          if (mounted) {
                            setState(() => _userProfile = saved);
                          }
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
  }

  void _showLogoutDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Logout',
          style: TextStyle(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: const Text(
          'Are you sure you want to log out? Your recorded transactions and categories remain securely saved.',
          style: TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.expense,
              foregroundColor: AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _dbService.deleteUser();
              if (mounted) {
                context.go(AppRoutes.welcome.path);
              }
            },
            child: const Text('Logout'),
          ),
        ],
      ),
    );
  }

  void _showDeleteMyDataDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: AppColors.expense,
              size: 24,
            ),
            SizedBox(width: 8),
            Text(
              'Delete My Data',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
        content: const Text(
          'Are you sure you want to delete all your data? This will permanently remove all your transactions, budgets, custom categories, and personal profile from this device. Default categories will be preserved.\n\nThis action cannot be undone.',
          style: TextStyle(color: AppColors.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textSecondary),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.expense,
              foregroundColor: AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              Navigator.of(ctx).pop();
              await _appLockService?.disable();
              await _dbService.deleteMyData();
              if (mounted) {
                context.go(AppRoutes.welcome.path);
              }
            },
            child: const Text('Delete Data'),
          ),
        ],
      ),
    );
  }

  // ignore: unused_element
  void _showInfoDialog(String title, String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            color: AppColors.textPrimary,
          ),
        ),
        content: Text(
          message,
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK', style: TextStyle(color: AppColors.primary)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final userName = _userProfile?.name.trim().isNotEmpty == true
        ? _userProfile!.name
        : 'Nexora Lab';
    final userEmail = _userProfile?.email?.trim().isNotEmpty == true
        ? _userProfile!.email!
        : 'supportnexoralab@gmail.com';
    final currencyDisplay =
        '${_userProfile?.currencyCode ?? 'INR'} (${CurrencyHelper.normalizeSymbol(_userProfile?.currencySymbol ?? '₹')})';
    final colors = context.colors;

    return Scaffold(
      backgroundColor: colors.scaffoldBackground,
      bottomNavigationBar: _buildBottomNav(context),
      floatingActionButton: FloatingActionButton(
        backgroundColor: colors.primary,
        shape: const CircleBorder(),
        elevation: 4,
        onPressed: () {
          context.push(AppRoutes.addTransaction.path);
        },
        child: const Icon(Icons.add, color: AppColors.white, size: 28),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: AppDimens.dimen16,
            vertical: AppDimens.dimen16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Title
              Text(
                'Settings',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),

              const SizedBox(height: AppDimens.dimen16),

              // User Profile Card
              _buildUserProfileCard(userName, userEmail),

              const SizedBox(height: AppDimens.dimen16),

              // 3-Day Ad-Free Pass Card
              _buildAdFreeCard(),

              const SizedBox(height: AppDimens.dimen16),

              // Settings Options Group Card
              Container(
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: colors.cardBorder),
                ),
                child: Column(
                  children: [
                    // 1. Currency
                    _buildSettingsTile(
                      key: _keyCurrencyTile,
                      icon: Icons.currency_exchange_rounded,
                      title: 'Currency',
                      subtitle: currencyDisplay,
                      onTap: _showCurrencyPicker,
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 2. Categories -> Opens Categories Page!
                    _buildSettingsTile(
                      key: _keyCategoriesTile,
                      icon: Icons.grid_view_rounded,
                      title: 'Categories',
                      onTap: () {
                        context.push(AppRoutes.categories.path);
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 2b. Monthly Budgets -> Opens Budget Screen!
                    _buildSettingsTile(
                      icon: Icons.pie_chart_outline_rounded,
                      title: 'Monthly Budgets',
                      subtitle: 'Set overall & category spending limits',
                      onTap: () {
                        context.push(AppRoutes.budget.path);
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 2c. Recurring & Bills -> Opens Recurring Screen!
                    _buildSettingsTile(
                      icon: Icons.event_repeat_rounded,
                      title: 'Recurring & Bills',
                      subtitle: 'Salary, Rent, EMI, Wi-Fi & OTT schedules',
                      onTap: () {
                        context.push(AppRoutes.recurringTransactions.path);
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 3. Notifications & Reminders
                    _buildSettingsTile(
                      icon: Icons.notifications_none_rounded,
                      title: 'Notifications & Reminders',
                      subtitle: 'Daily reminders at 9:00 AM & 7:00 PM',
                      onTap: () async {
                        if (serviceLocator.isRegistered<NotificationService>()) {
                          await serviceLocator<NotificationService>().scheduleDailyReminders();
                        }
                        if (serviceLocator.isRegistered<AnalyticsService>()) {
                          serviceLocator<AnalyticsService>().logReminderEnabled(
                            reminderType: 'daily',
                          );
                        }
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Daily expense reminders enabled (9:00 AM & 7:00 PM)!'),
                              backgroundColor: AppColors.income,
                              duration: Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 4. Dark Mode Switch
                    _buildSwitchTile(
                      icon: _isDarkMode
                          ? Icons.nightlight_round
                          : Icons.light_mode_rounded,
                      title: 'Dark Mode',
                      value: _isDarkMode,
                      onChanged: _toggleDarkMode,
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 4b. App Lock (Biometric / 4-digit PIN)
                    if (_appLockService != null) ...[
                      _buildSwitchTile(
                        icon: Icons.lock_outline_rounded,
                        title: 'App Lock (PIN & Biometrics)',
                        subtitle: _appLockService!.isEnabled
                            ? (_appLockService!.isBiometricEnabled
                                ? 'Protected with Fingerprint / Face ID & PIN'
                                : 'Protected with 4-digit PIN')
                            : 'Protect financial data & scanned receipts',
                        value: _appLockService!.isEnabled,
                        onChanged: _toggleAppLock,
                      ),
                      if (_appLockService!.isEnabled && _canUseBiometrics) ...[
                        const Divider(
                          height: 1,
                          indent: 64,
                          color: AppColors.dividerColor,
                        ),
                        _buildSwitchTile(
                          icon: Icons.fingerprint_rounded,
                          title: 'Fingerprint / Face ID',
                          subtitle: 'Use biometrics to unlock KharchMate',
                          value: _appLockService!.isBiometricEnabled,
                          onChanged: _toggleBiometricUnlock,
                        ),
                      ],
                      if (_appLockService!.isEnabled) ...[
                        const Divider(
                          height: 1,
                          indent: 64,
                          color: AppColors.dividerColor,
                        ),
                        _buildSettingsTile(
                          icon: Icons.pin_outlined,
                          title: 'Change 4-Digit PIN',
                          onTap: _changeAppLockPin,
                        ),
                      ],
                      const Divider(
                        height: 1,
                        indent: 64,
                        color: AppColors.dividerColor,
                      ),
                    ],

                    // 4c. Android Bank / UPI SMS Drafts (Opt-in)
                    if (_smsDraftService != null &&
                        _smsDraftService!.isSupported) ...[
                      _buildSwitchTile(
                        icon: Icons.sms_outlined,
                        title: 'Bank / UPI SMS Drafts',
                        subtitle:
                            'Opt-in offline regex parser for quick expense drafts',
                        value: _smsDraftService!.isEnabled,
                        onChanged: _toggleSmsDrafts,
                      ),
                      const Divider(
                        height: 1,
                        indent: 64,
                        color: AppColors.dividerColor,
                      ),
                    ],

                    // 5. Export Data (Commented out)
                    /*
                    _buildSettingsTile(
                      icon: Icons.credit_card_outlined,
                      title: 'Export Data',
                      onTap: () {
                        _showInfoDialog(
                          'Export Data',
                          'Export your financial transactions and monthly reports as CSV or PDF documents.',
                        );
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),
                    */

                    // 7. Privacy Policy
                    _buildSettingsTile(
                      icon: Icons.shield_outlined,
                      title: 'Privacy Policy',
                      onTap: () {
                        context.push(AppRoutes.privacyPolicy.path);
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 8. Terms of Use
                    _buildSettingsTile(
                      icon: Icons.description_outlined,
                      title: 'Terms of Use',
                      onTap: () {
                        context.push(AppRoutes.termsOfUse.path);
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // App Tutorial & How-To Guide
                    _buildSettingsTile(
                      icon: Icons.menu_book_rounded,
                      iconColor: const Color(0xFF1E88E5),
                      iconBackgroundColor: const Color(0xFFE3F2FD),
                      title: 'App Tutorial & Guide',
                      subtitle: 'Learn how to add categories, income & expenses',
                      onTap: () {
                        context.push(
                          AppRoutes.appTutorial.path,
                          extra: true,
                        );
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // Replay Interactive Tours
                    _buildSettingsTile(
                      icon: Icons.replay_circle_filled_rounded,
                      iconColor: const Color(0xFF00897B),
                      iconBackgroundColor: const Color(0xFFE0F2F1),
                      title: 'Replay Screen Tours',
                      subtitle: 'Reset interactive coach marks for all pages',
                      onTap: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final storage = serviceLocator<SecureStorageService>();
                        await storage.resetAllCoachMarks();
                        if (!mounted) return;
                        messenger.showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Interactive tours reset! Showing Settings tour...',
                            ),
                            backgroundColor: AppColors.primary,
                            duration: Duration(seconds: 2),
                          ),
                        );
                        _initSettingsCoachMarks(force: true);
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 7. Help & Support
                    _buildSettingsTile(
                      icon: Icons.help_outline_rounded,
                      title: 'Help & Support',
                      onTap: () {
                        context.push(AppRoutes.helpSupport.path);
                      },
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 8. Rate & Review Us
                    _buildSettingsTile(
                      icon: Icons.star_rounded,
                      iconColor: const Color(0xFFF57C00),
                      iconBackgroundColor: const Color(0xFFFFF3E0),
                      title: 'Rate & Review Us',
                      subtitle: 'Support us with a review on Google Play',
                      onTap: _showReviewDialog,
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 9. App Version
                    _buildSettingsTile(
                      icon: Icons.info_outline_rounded,
                      title: 'App Version',
                      showChevron: false,
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F4F8),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _appVersion,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 9. Delete My Data
                    _buildSettingsTile(
                      icon: Icons.delete_forever_rounded,
                      iconColor: AppColors.expense,
                      iconBackgroundColor: const Color(0xFFFDECEA),
                      title: 'Delete My Data',
                      titleColor: AppColors.expense,
                      showChevron: false,
                      onTap: _showDeleteMyDataDialog,
                    ),
                    const Divider(
                      height: 1,
                      indent: 64,
                      color: AppColors.dividerColor,
                    ),

                    // 10. Logout
                    _buildSettingsTile(
                      icon: Icons.logout_rounded,
                      iconColor: AppColors.expense,
                      iconBackgroundColor: const Color(0xFFFDECEA),
                      title: 'Logout',
                      titleColor: AppColors.expense,
                      showChevron: false,
                      onTap: _showLogoutDialog,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 24),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'KharchMate',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Version $_appVersion',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textHint,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Powered by',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.textHint,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Image.asset(
                          'assets/images/nexora_lab_icon.png',
                          width: 20,
                          height: 20,
                          cacheWidth:
                              (20 * MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          fit: BoxFit.contain,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Nexora Lab',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: AppDimens.dimen40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildUserProfileCard(String name, String email) {
    final colors = context.colors;
    return Material(
      color: colors.cardBackground,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: () {
          context.push(AppRoutes.userProfile.path);
        },
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.cardBorder),
          ),
          child: Row(
            children: [
              // Blue circle avatar with user silhouette
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(
                  color: Color(0xFF1E88E5),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.person,
                  color: AppColors.white,
                  size: 32,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      email,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: colors.textHint,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAdFreeCard() {
    final isAdFree = _adService?.isAdFree ?? false;
    final remainingText = _adService?.remainingAdFreeText ?? '';

    return Container(
      key: _keyAdFreeCard,
      decoration: BoxDecoration(
        color: AppColors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isAdFree
              ? AppColors.income.withValues(alpha: 0.35)
              : AppColors.borderColor,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: _showWatchRewardedAdDialog,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: isAdFree
                        ? AppColors.incomeLight
                        : AppColors.primaryBackground,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isAdFree
                        ? Icons.verified_rounded
                        : Icons.card_giftcard_rounded,
                    color: isAdFree ? AppColors.income : AppColors.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              isAdFree
                                  ? 'Ad-Free Pass Active'
                                  : 'Go Ad-Free for 1 Day',
                              style: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            isAdFree ? '✨' : '🎁',
                            style: const TextStyle(fontSize: 13),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isAdFree
                            ? '$remainingText • Ads are hidden'
                            : 'Watch a short video to remove banner ads',
                        style: TextStyle(
                          fontSize: 12,
                          color: isAdFree
                              ? AppColors.income
                              : AppColors.textSecondary,
                          fontWeight:
                              isAdFree ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: isAdFree ? AppColors.incomeLight : AppColors.primary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    isAdFree ? 'Active' : 'Watch',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: isAdFree ? AppColors.income : AppColors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showWatchRewardedAdDialog() {
    final isAdFree = _adService?.isAdFree ?? false;
    final remainingText = _adService?.remainingAdFreeText ?? '';

    if (isAdFree) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Text('✨ ', style: TextStyle(fontSize: 22)),
              Expanded(
                child: Text(
                  'Ad-Free Pass Active',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                    fontSize: 18,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'You currently have an active ad-free pass ($remainingText).\n\nBanner ads are hidden. You can still watch a sponsor video, but it will not increase your current pass validity. Once your 1-day pass completes, watching a video will grant 1 day again.',
            style: const TextStyle(
              color: AppColors.textSecondary,
              height: 1.45,
              fontSize: 14,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text(
                'Cancel',
                style: TextStyle(color: AppColors.textHint),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: AppColors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                _playRewardedAd();
              },
              child: const Text('Watch Video'),
            ),
          ],
        ),
      );
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Text('🎁 ', style: TextStyle(fontSize: 22)),
            Expanded(
              child: Text(
                'Unlock 1-Day Ad-Free Pass',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                  fontSize: 18,
                ),
              ),
            ),
          ],
        ),
        content: const Text(
          'Watch a short sponsor video to completely remove all banner ads across KharchMate for the next 1 day (24 hours).',
          style: TextStyle(
            color: AppColors.textSecondary,
            height: 1.45,
            fontSize: 14,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Cancel',
              style: TextStyle(color: AppColors.textHint),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: AppColors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () {
              Navigator.of(ctx).pop();
              _playRewardedAd();
            },
            child: const Text('Watch Video'),
          ),
        ],
      ),
    );
  }

  void _playRewardedAd() {
    if (_adService == null) return;

    if (serviceLocator.isRegistered<AnalyticsService>()) {
      serviceLocator<AnalyticsService>().logRewardedAdClicked(
        placement: 'settings',
      );
    }

    if (!_adService!.isRewardedAdReady) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => const Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: AppColors.primary),
                  SizedBox(height: 16),
                  Text(
                    'Loading video ad...',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      _adService!.loadRewardedAd(
        onLoaded: () {
          if (mounted && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
            _playRewardedAd();
          }
        },
        onFailed: (error) {
          if (mounted && Navigator.of(context).canPop()) {
            Navigator.of(context).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Video ad could not be loaded. Please check your internet.'),
                backgroundColor: AppColors.expense,
                duration: Duration(seconds: 3),
              ),
            );
          }
        },
      );
      return;
    }

    final wasAdFree = _adService!.isAdFree;

    _adService!.showRewardedAd(
      onUserEarnedReward: () {
        if (mounted) {
          setState(() {});
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                wasAdFree
                    ? '🎉 Thank you for watching! Ad-free pass remains active (${_adService!.remainingAdFreeText}).'
                    : '🎉 Congratulations! 1 Day of Ad-Free experience activated!',
              ),
              backgroundColor: AppColors.income,
              duration: const Duration(seconds: 3),
            ),
          );
        }
      },
      onFailedToShow: (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Could not play video: ${error.message}'),
              backgroundColor: AppColors.expense,
            ),
          );
        }
      },
    );
  }

  void _showReviewDialog() {
    int selectedRating = 5;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            backgroundColor: AppColors.white,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFF3E0),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.star_rounded,
                    color: Color(0xFFF57C00),
                    size: 32,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Enjoying KharchMate?',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your review on Google Play helps us improve and helps others take control of their expenses!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(5, (index) {
                    final starIndex = index + 1;
                    return IconButton(
                      onPressed: () {
                        setDialogState(() {
                          selectedRating = starIndex;
                        });
                      },
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      constraints: const BoxConstraints(),
                      icon: Icon(
                        starIndex <= selectedRating
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: const Color(0xFFF57C00),
                        size: 32,
                      ),
                    );
                  }),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _launchPlayStoreReview();
                    },
                    icon: const Icon(Icons.rate_review_rounded, size: 18),
                    label: const Text(
                      'Rate on Google Play',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text(
                    'Maybe Later',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _launchPlayStoreReview() async {
    final playStoreUri = Uri.parse(
      'https://play.google.com/store/apps/details?id=com.nipuldaki.kharchamate',
    );

    try {
      final launched = await launchUrl(
        playStoreUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        await launchUrl(
          playStoreUri,
          mode: LaunchMode.platformDefault,
        );
      }
    } catch (_) {
      try {
        await launchUrl(
          playStoreUri,
          mode: LaunchMode.platformDefault,
        );
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not open Google Play Store.'),
            ),
          );
        }
      }
    }
  }

  Widget _buildSettingsTile({
    Key? key,
    required IconData icon,
    required String title,
    String? subtitle,
    Color? iconColor,
    Color? iconBackgroundColor,
    Color? titleColor,
    bool showChevron = true,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    final colors = context.colors;
    final defaultIconBg =
        context.isDarkMode ? const Color(0xFF1E2B40) : const Color(0xFFF0F4F8);

    return InkWell(
      key: key,
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBackgroundColor ?? defaultIconBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 20,
                color: iconColor ?? colors.textPrimary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: titleColor ?? colors.textPrimary,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null)
              trailing
            else if (showChevron)
              Icon(
                Icons.chevron_right_rounded,
                color: colors.textHint,
                size: 22,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSwitchTile({
    required IconData icon,
    required String title,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final colors = context.colors;
    final defaultIconBg =
        context.isDarkMode ? const Color(0xFF1E2B40) : const Color(0xFFF0F4F8);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: defaultIconBg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: colors.textPrimary),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          CupertinoSwitch(
            value: value,
            activeTrackColor: colors.primary,
            onChanged: onChanged,
          ),
        ],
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
            _buildNavItem(Icons.home_rounded, "Home", false, () {
              context.go(AppRoutes.dashboard.path);
            }),
            _buildNavItem(
              Icons.receipt_long_rounded,
              "Transactions",
              false,
              () {
                context.go(AppRoutes.transaction.path);
              },
            ),
            const SizedBox(width: 48), // FAB center space
            _buildNavItem(Icons.bar_chart_rounded, "Reports", false, () {
              context.go(AppRoutes.report.path);
            }),
            _buildNavItem(Icons.settings_rounded, "Settings", true, () {}),
          ],
        ),
      ),
    );
  }

  Widget _buildNavItem(
    IconData icon,
    String label,
    bool isSelected,
    VoidCallback onTap,
  ) {
    final color = isSelected
        ? context.colors.bottomNavSelected
        : context.colors.bottomNavUnselected;

    return InkWell(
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
