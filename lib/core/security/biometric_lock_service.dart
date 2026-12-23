import 'package:local_auth/local_auth.dart';

/// Biometric / device passcode app lock wrapper.
///
/// IMPORTANT: App lock only gates UI entry on this device. It is SEPARATE from
/// AES-256-GCM file-level encryption and key recovery.
class BiometricLockService {
  BiometricLockService({LocalAuthentication? auth})
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  Future<bool> isSupported() async {
    try {
      final supported = await _auth.isDeviceSupported();
      final canCheck = await _auth.canCheckBiometrics;
      return supported || canCheck;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticate({
    String reason = 'Unlock Creative Scan to access your local documents',
  }) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
      );
    } catch (_) {
      return false;
    }
  }
}
