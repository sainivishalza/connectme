import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_lock.dart';
import '../../core/biometrics.dart';
import '../../shared/widgets/app_snack.dart';
import 'lock_screen.dart';

const _timeouts = [
  (0, 'Right away'),
  (60, 'After 1 minute'),
  (300, 'After 5 minutes'),
  (900, 'After 15 minutes'),
];

/// Turn the app lock on or off, change the PIN, and choose how soon it locks.
class AppLockScreen extends ConsumerWidget {
  const AppLockScreen({super.key});

  /// Asks for six digits in a sheet; null if dismissed.
  static Future<String?> askPin(BuildContext context, String title, {String? message}) => showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: PinPad(title: title, message: message, onComplete: (pin) async => Navigator.pop(c, pin)),
          ),
        ),
      );

  /// Two matching entries make a new PIN.
  Future<bool> _newPin(BuildContext context, AppLockController lock) async {
    final a = await askPin(context, 'Choose a 6-digit PIN');
    if (a == null || !context.mounted) return false;
    final b = await askPin(context, 'Enter it again');
    if (b == null || !context.mounted) return false;
    if (a != b) {
      showMessage(context, "Those didn't match. Try again.");
      return false;
    }
    await lock.setPin(a);
    return true;
  }

  Future<bool> _checkCurrent(BuildContext context, AppLockController lock, String title, {bool turnOff = false}) async {
    final pin = await askPin(context, title);
    if (pin == null || !context.mounted) return false;
    final r = turnOff ? await lock.disable(pin) : await lock.confirm(pin);
    if (r is! Unlocked && context.mounted) showMessage(context, describeUnlock(r));
    return r is Unlocked;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appLockProvider);
    final lock = ref.read(appLockProvider.notifier);
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('App lock')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Ask for a PIN when you open ConnectMe, so someone holding your phone cannot read your chats. It works alongside your phone\'s own lock.',
            style: t.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            key: const Key('applock_switch'),
            title: const Text('App lock'),
            subtitle: Text(s.enabled ? 'On' : 'Off'),
            value: s.enabled,
            onChanged: (on) async {
              if (on) {
                await _newPin(context, lock);
              } else {
                await _checkCurrent(context, lock, 'Enter your PIN to turn off', turnOff: true);
              }
            },
          ),
          if (s.enabled && (ref.watch(biometricAvailableProvider).value ?? false))
            SwitchListTile(
              key: const Key('applock_biometric'),
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Unlock with fingerprint'),
              subtitle: const Text('Your PIN still works if the fingerprint does not'),
              value: s.biometric,
              onChanged: (on) async {
                if (!on) return lock.disableBiometric();
                final ok = await lock.enableBiometric();
                if (!ok && context.mounted) showMessage(context, "Couldn't turn on fingerprint unlock.");
              },
            ),
          if (s.enabled) ...[
            ListTile(
              key: const Key('applock_change'),
              leading: const Icon(Icons.password),
              title: const Text('Change PIN'),
              onTap: () async {
                if (await _checkCurrent(context, lock, 'Enter your current PIN') && context.mounted) {
                  if (await _newPin(context, lock) && context.mounted) showMessage(context, 'PIN changed.');
                }
              },
            ),
            const Divider(),
            Padding(padding: const EdgeInsets.only(top: 8, bottom: 4), child: Text('Lock', style: t.textTheme.titleMedium)),
            RadioGroup<int>(
              groupValue: s.timeoutS,
              onChanged: (v) {
                if (v != null) lock.setTimeout(v);
              },
              child: Column(
                children: [
                  for (final (secs, label) in _timeouts) RadioListTile<int>(key: Key('applock_timeout_$secs'), value: secs, title: Text(label)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
