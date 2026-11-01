import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

/// Fingerprint or face unlock, behind an interface so the lock screen and its
/// tests never touch the phone's sensor.
abstract class BiometricAuth {
  /// True when this phone has a fingerprint or face sensor with something enrolled.
  Future<bool> available();

  /// Shows the phone's own prompt. False if it was cancelled, failed or is
  /// unavailable: the caller then falls back to the PIN.
  Future<bool> authenticate(String reason);
}

class PhoneBiometrics implements BiometricAuth {
  PhoneBiometrics([LocalAuthentication? auth]) : _auth = auth ?? LocalAuthentication();
  final LocalAuthentication _auth;

  @override
  Future<bool> available() async {
    try {
      if (!await _auth.isDeviceSupported() || !await _auth.canCheckBiometrics) return false;
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      // Biometrics only: the phone's own PIN or pattern is not accepted here,
      // because this app has a PIN of its own.
      return await _auth.authenticate(localizedReason: reason, biometricOnly: true);
    } catch (_) {
      return false;
    }
  }
}

final biometricProvider = Provider<BiometricAuth>((_) => PhoneBiometrics());

/// Whether this phone can do fingerprint or face unlock at all.
final biometricAvailableProvider = FutureProvider<bool>((ref) => ref.watch(biometricProvider).available());
