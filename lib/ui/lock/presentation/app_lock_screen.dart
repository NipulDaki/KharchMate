import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kharch_mate/extension/theme_extension.dart';
import 'package:kharch_mate/resources/app_colors.dart';
import 'package:kharch_mate/resources/app_dimension.dart';
import 'package:kharch_mate/services/app_lock_service.dart';
import 'package:kharch_mate/ui/lock/presentation/pin_pad_widget.dart';

/// Full-screen lock overlay protecting financial data and scanned receipts
/// until the user authenticates via Fingerprint / Face ID or 4-digit PIN.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({super.key, required this.appLockService});

  final AppLockService appLockService;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  String _enteredPin = '';
  String? _errorMessage;
  bool _canUseBiometrics = false;
  IconData _biometricIcon = Icons.fingerprint_rounded;

  @override
  void initState() {
    super.initState();
    _initBiometrics();
  }

  Future<void> _initBiometrics() async {
    if (!widget.appLockService.isBiometricEnabled) return;

    final canUse = await widget.appLockService.canUseBiometrics();
    if (!mounted || !canUse) return;

    final biometrics = await widget.appLockService.getAvailableBiometrics();
    if (!mounted) return;

    setState(() {
      _canUseBiometrics = true;
      _biometricIcon = biometrics.contains(BiometricType.face)
          ? Icons.face_rounded
          : Icons.fingerprint_rounded;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.appLockService.isLocked) {
        _triggerBiometrics();
      }
    });
  }

  Future<void> _triggerBiometrics() async {
    await widget.appLockService.authenticateWithBiometrics(
      reason: 'Unlock KharchMate to view your financial data and receipts',
    );
  }

  void _onDigitPressed(String digit) {
    if (_enteredPin.length >= 4) return;

    final nextPin = '$_enteredPin$digit';
    setState(() {
      _enteredPin = nextPin;
      _errorMessage = null;
    });

    if (nextPin.length == 4) {
      final isValid = widget.appLockService.verifyPin(nextPin);
      if (!isValid && mounted) {
        setState(() {
          _enteredPin = '';
          _errorMessage = 'Incorrect PIN. Please try again.';
        });
      }
    }
  }

  void _onBackspacePressed() {
    if (_enteredPin.isEmpty) return;
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      _errorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: colors.scaffoldBackground,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                horizontal: AppDimens.dimen24,
                vertical: AppDimens.dimen24,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: colors.primaryBackground,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.lock_rounded,
                      size: 32,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(height: AppDimens.dimen20),
                  Text(
                    'KharchMate Locked',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _canUseBiometrics
                        ? 'Enter your 4-digit PIN or use biometrics to unlock'
                        : 'Enter your 4-digit PIN to unlock',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13.5,
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 28),
                  PinDotsRow(
                    length: _enteredPin.length,
                    hasError: _errorMessage != null,
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 20,
                    child: _errorMessage != null
                        ? Text(
                            _errorMessage!,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: AppColors.expense,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(height: 20),
                  NumericPinPad(
                    onDigitPressed: _onDigitPressed,
                    onBackspacePressed: _onBackspacePressed,
                    showBiometric: _canUseBiometrics,
                    biometricIcon: _biometricIcon,
                    onBiometricPressed: _triggerBiometrics,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
