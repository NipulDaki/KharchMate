import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kharch_mate/services/app_lock_service.dart';
import 'package:kharch_mate/services/secure_storage_service.dart';
import 'package:local_auth/local_auth.dart';
// ignore: depend_on_referenced_packages
import 'package:local_auth_platform_interface/local_auth_platform_interface.dart';

class _FakeLocalAuthentication extends LocalAuthentication {
  bool canCheck = true;
  bool deviceSupported = true;
  List<BiometricType> availableBiometrics = [BiometricType.fingerprint];
  bool authResult = true;
  bool throwOnAuth = false;

  @override
  Future<bool> get canCheckBiometrics async => canCheck;

  @override
  Future<bool> isDeviceSupported() async => deviceSupported;

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async =>
      availableBiometrics;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<AuthMessages> authMessages = const <AuthMessages>[],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async {
    if (throwOnAuth) {
      throw Exception('Biometric failure');
    }
    return authResult;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SecureStorageService storageService;
  late _FakeLocalAuthentication fakeAuth;
  late AppLockService lockService;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    storageService = SecureStorageService();
    fakeAuth = _FakeLocalAuthentication();
    lockService = AppLockService(
      storageService: storageService,
      localAuth: fakeAuth,
    );
  });

  test('defaults to disabled and unlocked on fresh install', () async {
    await lockService.init();

    expect(lockService.isEnabled, isFalse);
    expect(lockService.isBiometricEnabled, isFalse);
    expect(lockService.isLocked, isFalse);
    expect(lockService.hasPin, isFalse);
  });

  test('enableWithPin persists PIN and locks on subsequent cold start', () async {
    await lockService.init();
    await lockService.enableWithPin('1234', enableBiometric: true);

    expect(lockService.isEnabled, isTrue);
    expect(lockService.isBiometricEnabled, isTrue);
    expect(lockService.isLocked, isFalse);
    expect(lockService.hasPin, isTrue);

    // Simulate cold restart with a new AppLockService instance
    final restarted = AppLockService(
      storageService: storageService,
      localAuth: fakeAuth,
    );
    await restarted.init();

    expect(restarted.isEnabled, isTrue);
    expect(restarted.isBiometricEnabled, isTrue);
    expect(restarted.isLocked, isTrue);
  });

  test('enableWithPin rejects non-4-digit PINs', () async {
    await lockService.init();

    expect(
      () => lockService.enableWithPin('123'),
      throwsArgumentError,
    );
    expect(
      () => lockService.enableWithPin('12ab'),
      throwsArgumentError,
    );
  });

  test('verifyPin unlocks on correct PIN and rejects wrong PIN', () async {
    await lockService.init();
    await lockService.enableWithPin('2580');
    lockService.lockIfEnabled();

    expect(lockService.isLocked, isTrue);
    expect(lockService.verifyPin('0000'), isFalse);
    expect(lockService.isLocked, isTrue);

    expect(lockService.verifyPin('2580'), isTrue);
    expect(lockService.isLocked, isFalse);
  });

  test('updatePin replaces stored PIN', () async {
    await lockService.init();
    await lockService.enableWithPin('1111');

    await lockService.updatePin('9999');

    expect(lockService.verifyPin('1111'), isFalse);
    expect(lockService.verifyPin('9999'), isTrue);
  });

  test('authenticateWithBiometrics unlocks on success and handles failure', () async {
    await lockService.init();
    await lockService.enableWithPin('4321', enableBiometric: true);
    lockService.lockIfEnabled();

    fakeAuth.authResult = false;
    expect(await lockService.authenticateWithBiometrics(), isFalse);
    expect(lockService.isLocked, isTrue);

    fakeAuth.throwOnAuth = true;
    expect(await lockService.authenticateWithBiometrics(), isFalse);
    expect(lockService.isLocked, isTrue);

    fakeAuth.throwOnAuth = false;
    fakeAuth.authResult = true;
    expect(await lockService.authenticateWithBiometrics(), isTrue);
    expect(lockService.isLocked, isFalse);
  });

  test('canUseBiometrics checks hardware, support, and enrolled biometrics', () async {
    expect(await lockService.canUseBiometrics(), isTrue);

    fakeAuth.availableBiometrics = [];
    expect(await lockService.canUseBiometrics(), isFalse);

    fakeAuth.availableBiometrics = [BiometricType.face];
    fakeAuth.canCheck = false;
    expect(await lockService.canUseBiometrics(), isFalse);
  });

  test('disable clears PIN, biometric flag, and unlocks', () async {
    await lockService.init();
    await lockService.enableWithPin('5678', enableBiometric: true);
    lockService.lockIfEnabled();

    await lockService.disable();

    expect(lockService.isEnabled, isFalse);
    expect(lockService.isBiometricEnabled, isFalse);
    expect(lockService.isLocked, isFalse);
    expect(lockService.hasPin, isFalse);
    expect(
      await storageService.getString(SecureStorageService.keyAppLockPin),
      isNull,
    );
  });
}
