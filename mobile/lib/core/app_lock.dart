import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/chat/chat_providers.dart' show secretStoreProvider;
import 'biometrics.dart';
import '../features/chat/crypto/secret_store.dart';

/// Where the app lock stands. The PIN itself is never kept, only a salted hash.
class AppLockState {
  const AppLockState({this.loaded = false, this.enabled = false, this.locked = false, this.timeoutS = 60, this.blockedUntil, this.biometric = false});

  /// Fingerprint or face may be used instead of the PIN. The PIN always still works.
  final bool biometric;

  /// False until the saved settings have been read (the app shows nothing private before then).
  final bool loaded;
  final bool enabled;
  final bool locked;

  /// How long the app may be away before it locks. 0 = lock as soon as it is left.
  final int timeoutS;

  /// Too many wrong PINs: no attempts until this time.
  final DateTime? blockedUntil;

  AppLockState copyWith({bool? loaded, bool? enabled, bool? locked, int? timeoutS, DateTime? blockedUntil, bool clearBlock = false, bool? biometric}) =>
      AppLockState(
        biometric: biometric ?? this.biometric,
        loaded: loaded ?? this.loaded,
        enabled: enabled ?? this.enabled,
        locked: locked ?? this.locked,
        timeoutS: timeoutS ?? this.timeoutS,
        blockedUntil: clearBlock ? null : (blockedUntil ?? this.blockedUntil),
      );
}

/// What happened when a PIN was tried.
sealed class UnlockResult {
  const UnlockResult();
}

class Unlocked extends UnlockResult {
  const Unlocked();
}

class WrongPin extends UnlockResult {
  const WrongPin(this.triesBeforeWait);

  /// How many more wrong PINs are allowed before a wait starts (0 = a wait has started).
  final int triesBeforeWait;
}

class TooManyTries extends UnlockResult {
  const TooManyTries(this.wait);
  final Duration wait;
}

/// The app's clock, replaceable in tests.
final appLockClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final appLockProvider = NotifierProvider<AppLockController, AppLockState>(AppLockController.new);

/// A PIN that locks the whole app when it has been left for a while.
///
/// The PIN is six digits. It is stored as PBKDF2-HMAC-SHA256 with a random
/// salt in the phone's keystore. Wrong guesses are slowed down (five free, then
/// 30 seconds, doubling to 15 minutes) and the count survives restarting the
/// app. This protects the screen from someone holding the phone; it does not
/// replace the phone's own lock, and "Forgot PIN" means signing out.
class AppLockController extends Notifier<AppLockState> {
  /// Work factor of the hash. Lowered in tests only.
  static int iterations = 120000;

  static const freeTries = 5;
  static const _firstWait = Duration(seconds: 30);
  static const _maxWait = Duration(minutes: 15);
  static final _digits = RegExp(r'^\d{6}$');

  static const _kPin = 'applock.pin';
  static const _kTimeout = 'applock.timeout';
  static const _kFails = 'applock.fails';
  static const _kBio = 'applock.bio';

  SecretStore get _s => ref.read(secretStoreProvider);
  DateTime _now() => ref.read(appLockClockProvider)();
  DateTime? _leftAt;

  @override
  AppLockState build() {
    _load();
    return const AppLockState();
  }

  Future<void> _load() async {
    try {
      final pin = await _s.read(_kPin);
      final t = int.tryParse(await _s.read(_kTimeout) ?? '');
      final bio = pin != null && await _s.read(_kBio) == '1';
      final until = (await _failures()).$2;
      state = AppLockState(
        loaded: true,
        enabled: pin != null,
        locked: pin != null, // a cold start always begins locked
        timeoutS: t ?? 60,
        biometric: bio,
        blockedUntil: until != null && until.isAfter(_now()) ? until : null,
      );
    } catch (_) {
      // No keystore (a bare test, an unsupported platform): there is no lock to apply.
      state = const AppLockState(loaded: true);
    }
  }

  // --- the PIN ---------------------------------------------------------

  static bool validPin(String pin) => _digits.hasMatch(pin);

  Future<Map<String, String>> _hash(String pin, List<int> salt, int iters) async {
    final key = await Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iters, bits: 256)
        .deriveKey(secretKey: SecretKey(utf8.encode(pin)), nonce: salt);
    return {'s': base64.encode(salt), 'h': base64.encode(await key.extractBytes()), 'i': '$iters'};
  }

  /// Turns the lock on, or changes the PIN. The caller has already checked the
  /// old PIN when there was one.
  Future<void> setPin(String pin) async {
    if (!validPin(pin)) throw ArgumentError('The PIN must be six digits.');
    await storePin(pin);
    await _s.delete(_kFails);
    state = state.copyWith(enabled: true, locked: false, clearBlock: true);
  }

  /// Saves the salted hash of [pin]. Widget tests replace this (and [matches])
  /// because real hashing needs real time; the hashing has its own tests.
  @visibleForTesting
  Future<void> storePin(String pin) async {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    await _s.write(_kPin, jsonEncode(await _hash(pin, salt, iterations)));
  }

  @visibleForTesting
  Future<bool> matches(String pin) async {
    final raw = await _s.read(_kPin);
    if (raw == null || !validPin(pin)) return false;
    final m = (jsonDecode(raw) as Map).cast<String, String>();
    final got = await _hash(pin, base64.decode(m['s']!), int.parse(m['i']!));
    final a = base64.decode(got['h']!), b = base64.decode(m['h']!);
    var diff = a.length ^ b.length;
    for (var i = 0; i < a.length && i < b.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  // --- trying a PIN ----------------------------------------------------

  Future<(int, DateTime?)> _failures() async {
    final raw = await _s.read(_kFails);
    if (raw == null) return (0, null);
    final p = raw.split('|');
    final ms = int.tryParse(p.length > 1 ? p[1] : '');
    return (int.tryParse(p[0]) ?? 0, ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms));
  }

  /// Checks a PIN, counting wrong ones. Does not change the lock state.
  Future<UnlockResult> _try(String pin) async {
    final (count, until) = await _failures();
    final now = _now();
    if (until != null && until.isAfter(now)) return TooManyTries(until.difference(now));
    if (await matches(pin)) {
      await _s.delete(_kFails);
      state = state.copyWith(clearBlock: true);
      return const Unlocked();
    }
    final n = count + 1;
    if (n < freeTries) {
      await _s.write(_kFails, '$n|');
      return WrongPin(freeTries - n);
    }
    var wait = _firstWait * pow(2, n - freeTries).toInt();
    if (wait > _maxWait) wait = _maxWait;
    final blocked = now.add(wait);
    await _s.write(_kFails, '$n|${blocked.millisecondsSinceEpoch}');
    state = state.copyWith(blockedUntil: blocked);
    return const WrongPin(0);
  }

  Future<UnlockResult> unlock(String pin) async {
    final r = await _try(pin);
    if (r is Unlocked) state = state.copyWith(locked: false);
    return r;
  }

  /// Turns the lock off. Needs the current PIN.
  Future<UnlockResult> disable(String pin) async {
    final r = await _try(pin);
    if (r is Unlocked) {
      await _s.delete(_kPin);
      await _s.delete(_kFails);
      await _s.delete(_kBio);
      state = state.copyWith(enabled: false, locked: false, clearBlock: true, biometric: false);
    }
    return r;
  }

  /// Checks the current PIN without changing anything (before changing it).
  Future<UnlockResult> confirm(String pin) => _try(pin);

  /// Turns fingerprint / face unlock on, after proving it works by using it
  /// once. Returns false (and changes nothing) if that did not succeed.
  Future<bool> enableBiometric() async {
    if (!state.enabled) return false;
    final bio = ref.read(biometricProvider);
    if (!await bio.available() || !await bio.authenticate('Turn on fingerprint unlock')) return false;
    await _s.write(_kBio, '1');
    state = state.copyWith(biometric: true);
    return true;
  }

  Future<void> disableBiometric() async {
    await _s.delete(_kBio);
    state = state.copyWith(biometric: false);
  }

  /// Tries the fingerprint or face. Success unlocks; anything else leaves the
  /// PIN screen as it is. Allowed even during a PIN wait: a sensor cannot be
  /// guessed at the way a PIN can.
  Future<bool> unlockWithBiometric() async {
    if (!state.enabled || !state.locked || !state.biometric) return false;
    if (!await ref.read(biometricProvider).authenticate('Unlock ConnectMe')) return false;
    await _s.delete(_kFails);
    state = state.copyWith(locked: false, clearBlock: true);
    return true;
  }

  Future<void> setTimeout(int seconds) async {
    await _s.write(_kTimeout, '$seconds');
    state = state.copyWith(timeoutS: seconds);
  }

  // --- leaving and returning -------------------------------------------

  /// The app went to the background.
  void left() => _leftAt ??= _now();

  /// The app came back. It locks if it was away longer than the chosen time.
  void returned() {
    final at = _leftAt;
    _leftAt = null;
    if (!state.enabled || at == null) return;
    if (_now().difference(at).inSeconds >= state.timeoutS) state = state.copyWith(locked: true);
  }

  /// Signing out removes the lock with everything else on this phone.
  Future<void> reset() async {
    await _s.delete(_kPin);
    await _s.delete(_kFails);
    await _s.delete(_kTimeout);
    await _s.delete(_kBio);
    _leftAt = null;
    state = const AppLockState(loaded: true);
  }
}
