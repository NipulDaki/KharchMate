import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';

/// Manages optional Fingerprint / Face ID and 4-digit PIN app lock state
/// to protect personal financial data and scanned receipts.
class AppLockService extends ChangeNotifier {
  AppLockService({
    required this.storageService,
    LocalAuthentication? localAuth,
  }) : _localAuth = localAuth ?? LocalAuthentication();

  final SecureStorageService storageService;
  final LocalAuthentication _localAuth;

  bool _isEnabled = false;
  bool _isBiometricEnabled = false;
  bool _isLocked = false;
  bool _isAuthenticating = false;
  String? _storedPin;

  bool get isEnabled => _isEnabled;
  bool get isBiometricEnabled => _isBiometricEnabled;
  bool get isLocked => _isLocked;
  bool get isAuthenticating => _isAuthenticating;
  bool get hasPin => _storedPin != null && _storedPin!.length == 4;

  /// Loads persisted lock configuration and locks the app on cold start if enabled.
  Future<void> init() async {
    final enabled =
        await storageService.getBool(SecureStorageService.keyAppLockEnabled) ??
        false;
    final biometricEnabled =
        await storageService.getBool(
          SecureStorageService.keyAppLockBiometricEnabled,
        ) ??
        false;
    final pin = await storageService.getString(
      SecureStorageService.keyAppLockPin,
    );

    _storedPin = (pin != null && _isValidPinFormat(pin)) ? pin : null;
    _isEnabled = enabled && _storedPin != null;
    _isBiometricEnabled = _isEnabled && biometricEnabled;
    _isLocked = _isEnabled;
    notifyListeners();
  }

  /// Returns true if the device has biometric hardware and enrolled biometrics.
  Future<bool> canUseBiometrics() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      if (!canCheck || !isSupported) return false;
      final enrolled = await _localAuth.getAvailableBiometrics();
      return enrolled.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Returns the list of biometric types enrolled on the device.
  Future<List<BiometricType>> getAvailableBiometrics() async {
    try {
      return await _localAuth.getAvailableBiometrics();
    } catch (_) {
      return const [];
    }
  }

  /// Enables App Lock with a 4-digit PIN and optional biometric unlock.
  Future<void> enableWithPin(
    String pin, {
    bool enableBiometric = false,
  }) async {
    if (!_isValidPinFormat(pin)) {
      throw ArgumentError('PIN must be exactly 4 numeric digits.');
    }

    _storedPin = pin;
    _isEnabled = true;
    _isBiometricEnabled = enableBiometric;
    _isLocked = false;

    await storageService.writeSecureData(
      SecureStorageService.keyAppLockPin,
      pin,
    );
    await storageService.writeSecureData(
      SecureStorageService.keyAppLockEnabled,
      true,
    );
    await storageService.writeSecureData(
      SecureStorageService.keyAppLockBiometricEnabled,
      enableBiometric,
    );
    notifyListeners();
  }

  /// Updates the stored 4-digit PIN while keeping App Lock enabled.
  Future<void> updatePin(String newPin) async {
    if (!_isValidPinFormat(newPin)) {
      throw ArgumentError('PIN must be exactly 4 numeric digits.');
    }

    _storedPin = newPin;
    await storageService.writeSecureData(
      SecureStorageService.keyAppLockPin,
      newPin,
    );
    notifyListeners();
  }

  /// Enables or disables biometric unlock (requires App Lock to be enabled).
  Future<void> setBiometricEnabled(bool enabled) async {
    if (!_isEnabled) return;
    _isBiometricEnabled = enabled;
    await storageService.writeSecureData(
      SecureStorageService.keyAppLockBiometricEnabled,
      enabled,
    );
    notifyListeners();
  }

  /// Disables App Lock and clears the stored PIN and biometric preference.
  Future<void> disable() async {
    _isEnabled = false;
    _isBiometricEnabled = false;
    _isLocked = false;
    _storedPin = null;

    await storageService.writeSecureData(
      SecureStorageService.keyAppLockEnabled,
      false,
    );
    await storageService.writeSecureData(
      SecureStorageService.keyAppLockBiometricEnabled,
      false,
    );
    await storageService.deleteKey(SecureStorageService.keyAppLockPin);
    notifyListeners();
  }

  /// Verifies the entered 4-digit PIN and unlocks the app if it matches.
  bool verifyPin(String pin) {
    if (!_isValidPinFormat(pin) || _storedPin == null) return false;
    if (!_constantTimeEquals(pin, _storedPin!)) return false;

    if (_isLocked) {
      _isLocked = false;
      notifyListeners();
    }
    return true;
  }

  /// Prompts the user for Fingerprint / Face ID authentication and unlocks on success.
  Future<bool> authenticateWithBiometrics({
    String reason = 'Authenticate to unlock KharchMate',
  }) async {
    if (_isAuthenticating) return false;
    _isAuthenticating = true;
    try {
      final authenticated = await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
      if (authenticated && _isLocked) {
        _isLocked = false;
        notifyListeners();
      }
      return authenticated;
    } catch (_) {
      return false;
    } finally {
      _isAuthenticating = false;
    }
  }

  /// Locks the app when backgrounded if App Lock is enabled and not currently
  /// showing a system biometric prompt.
  void lockIfEnabled() {
    if (_isEnabled && !_isAuthenticating && !_isLocked) {
      _isLocked = true;
      notifyListeners();
    }
  }

  /// Marks the app as unlocked.
  void unlock() {
    if (_isLocked) {
      _isLocked = false;
      notifyListeners();
    }
  }

  bool _isValidPinFormat(String pin) {
    return RegExp(r'^\d{4}$').hasMatch(pin);
  }

  bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
