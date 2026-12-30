import 'package:material_ui/material_ui.dart';
import 'package:kharch_mate/extension/theme_extension.dart';
import 'package:kharch_mate/resources/app_colors.dart';

/// Displays 4 circular PIN indicator dots with optional error highlighting.
class PinDotsRow extends StatelessWidget {
  const PinDotsRow({
    super.key,
    required this.length,
    this.maxLength = 4,
    this.hasError = false,
  });

  final int length;
  final int maxLength;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(maxLength, (index) {
        final isFilled = index < length;
        final activeColor = hasError ? AppColors.expense : colors.primary;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          margin: const EdgeInsets.symmetric(horizontal: 10),
          width: isFilled ? 16 : 14,
          height: isFilled ? 16 : 14,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isFilled ? activeColor : Colors.transparent,
            border: Border.all(
              color: hasError
                  ? AppColors.expense
                  : (isFilled ? activeColor : colors.cardBorder),
              width: 2,
            ),
          ),
        );
      }),
    );
  }
}

/// Reusable 3x4 numeric keypad with backspace and optional biometric trigger.
class NumericPinPad extends StatelessWidget {
  const NumericPinPad({
    super.key,
    required this.onDigitPressed,
    required this.onBackspacePressed,
    this.onBiometricPressed,
    this.showBiometric = false,
    this.biometricIcon = Icons.fingerprint_rounded,
  });

  final ValueChanged<String> onDigitPressed;
  final VoidCallback onBackspacePressed;
  final VoidCallback? onBiometricPressed;
  final bool showBiometric;
  final IconData biometricIcon;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 300),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildRow(context, const ['1', '2', '3']),
          const SizedBox(height: 14),
          _buildRow(context, const ['4', '5', '6']),
          const SizedBox(height: 14),
          _buildRow(context, const ['7', '8', '9']),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              if (showBiometric && onBiometricPressed != null)
                _buildActionKey(
                  context,
                  icon: biometricIcon,
                  color: context.colors.primary,
                  onTap: onBiometricPressed!,
                  tooltip: 'Use biometrics',
                )
              else
                const SizedBox(width: 72, height: 64),
              _buildDigitKey(context, '0'),
              _buildActionKey(
                context,
                icon: Icons.backspace_outlined,
                color: context.colors.textPrimary,
                onTap: onBackspacePressed,
                tooltip: 'Delete',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context, List<String> digits) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: digits.map((digit) => _buildDigitKey(context, digit)).toList(),
    );
  }

  Widget _buildDigitKey(BuildContext context, String digit) {
    final colors = context.colors;

    return Material(
      color: colors.cardBackground,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: () => onDigitPressed(digit),
        customBorder: const CircleBorder(),
        child: Container(
          width: 72,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: colors.cardBorder),
          ),
          child: Text(
            digit,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionKey(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
    required String tooltip,
  }) {
    return Semantics(
      button: true,
      label: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 72,
            height: 64,
            child: Icon(icon, size: 28, color: color),
          ),
        ),
      ),
    );
  }
}
