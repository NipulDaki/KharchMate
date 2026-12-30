import 'package:material_ui/material_ui.dart';
import 'package:kharch_mate/extension/theme_extension.dart';
import 'package:kharch_mate/resources/app_colors.dart';
import 'package:kharch_mate/services/app_lock_service.dart';
import 'package:kharch_mate/ui/lock/presentation/pin_pad_widget.dart';

enum PinSheetMode {
  create,
  verify,
  change,
}

/// Shows a modal bottom sheet for creating, verifying, or changing a 4-digit PIN.
///
/// Returns the entered/confirmed 4-digit PIN string on success, or `null` if dismissed.
Future<String?> showPinSetupSheet({
  required BuildContext context,
  required PinSheetMode mode,
  AppLockService? appLockService,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.colors.cardBackground,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (ctx) => _PinSetupSheet(
      mode: mode,
      appLockService: appLockService,
    ),
  );
}

enum _PinStep {
  verifyCurrent,
  enterNew,
  confirmNew,
}

class _PinSetupSheet extends StatefulWidget {
  const _PinSetupSheet({
    required this.mode,
    this.appLockService,
  });

  final PinSheetMode mode;
  final AppLockService? appLockService;

  @override
  State<_PinSetupSheet> createState() => _PinSetupSheetState();
}

class _PinSetupSheetState extends State<_PinSetupSheet> {
  late _PinStep _step;
  String _currentInput = '';
  String? _firstNewPin;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _step = switch (widget.mode) {
      PinSheetMode.create => _PinStep.enterNew,
      PinSheetMode.verify => _PinStep.verifyCurrent,
      PinSheetMode.change => _PinStep.verifyCurrent,
    };
  }

  String get _title => switch (_step) {
        _PinStep.verifyCurrent => 'Enter Current PIN',
        _PinStep.enterNew => widget.mode == PinSheetMode.change
            ? 'Enter New 4-Digit PIN'
            : 'Set 4-Digit PIN',
        _PinStep.confirmNew => 'Confirm 4-Digit PIN',
      };

  String get _subtitle => switch (_step) {
        _PinStep.verifyCurrent =>
          'Verify your current 4-digit PIN to continue',
        _PinStep.enterNew =>
          'Choose a 4-digit PIN to protect your financial data & receipts',
        _PinStep.confirmNew => 'Re-enter your 4-digit PIN to confirm',
      };

  void _onDigitPressed(String digit) {
    if (_currentInput.length >= 4) return;
    final next = '$_currentInput$digit';
    setState(() {
      _currentInput = next;
      _errorMessage = null;
    });

    if (next.length == 4) {
      _handleCompletedPin(next);
    }
  }

  void _handleCompletedPin(String pin) {
    switch (_step) {
      case _PinStep.verifyCurrent:
        final isValid = widget.appLockService?.verifyPin(pin) ?? false;
        if (!isValid) {
          setState(() {
            _currentInput = '';
            _errorMessage = 'Incorrect PIN. Please try again.';
          });
          return;
        }
        if (widget.mode == PinSheetMode.verify) {
          Navigator.of(context).pop(pin);
        } else {
          setState(() {
            _step = _PinStep.enterNew;
            _currentInput = '';
            _errorMessage = null;
          });
        }

      case _PinStep.enterNew:
        setState(() {
          _firstNewPin = pin;
          _step = _PinStep.confirmNew;
          _currentInput = '';
          _errorMessage = null;
        });

      case _PinStep.confirmNew:
        if (pin == _firstNewPin) {
          Navigator.of(context).pop(pin);
        } else {
          setState(() {
            _firstNewPin = null;
            _step = _PinStep.enterNew;
            _currentInput = '';
            _errorMessage = 'PINs did not match. Please try again.';
          });
        }
    }
  }

  void _onBackspacePressed() {
    if (_currentInput.isEmpty) return;
    setState(() {
      _currentInput = _currentInput.substring(0, _currentInput.length - 1);
      _errorMessage = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colors.cardBorder,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _title,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 22),
            PinDotsRow(
              length: _currentInput.length,
              hasError: _errorMessage != null,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 20,
              child: _errorMessage != null
                  ? Text(
                      _errorMessage!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.expense,
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: 16),
            NumericPinPad(
              onDigitPressed: _onDigitPressed,
              onBackspacePressed: _onBackspacePressed,
            ),
          ],
        ),
      ),
    );
  }
}
