import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_lock.dart';
import '../auth/auth_controller.dart';

/// A row of six dots and a number pad. Calls [onComplete] with the six digits,
/// then clears itself so the next try starts empty.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.title, required this.onComplete, this.message, this.enabled = true});
  final String title;
  final String? message;
  final bool enabled;
  final Future<void> Function(String pin) onComplete;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  bool _busy = false;

  Future<void> _digit(String d) async {
    if (!widget.enabled || _busy || _pin.length >= 6) return;
    HapticFeedback.selectionClick();
    setState(() => _pin += d);
    if (_pin.length == 6) {
      final pin = _pin;
      _busy = true;
      try {
        await widget.onComplete(pin);
      } finally {
        if (mounted) {
          setState(() {
            _pin = '';
            _busy = false;
          });
        }
      }
    }
  }

  void _back() {
    if (_pin.isNotEmpty && !_busy) setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Widget _key(String label, {VoidCallback? onTap, Key? key, IconData? icon}) => SizedBox(
        width: 76,
        height: 64,
        child: onTap == null
            ? const SizedBox.shrink()
            : InkResponse(
                key: key,
                radius: 36,
                onTap: widget.enabled ? onTap : null,
                child: Center(
                  child: icon != null ? Icon(icon, size: 26) : Text(label, style: Theme.of(context).textTheme.headlineMedium),
                ),
              ),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(widget.title, textAlign: TextAlign.center, style: t.textTheme.titleLarge),
        const SizedBox(height: 18),
        Row(
          key: const Key('pin_dots'),
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 6; i++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 7),
                width: 14,
                height: 14,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < _pin.length ? t.colorScheme.primary : Colors.transparent,
                  border: Border.all(color: t.colorScheme.primary, width: 1.5),
                ),
              ),
          ],
        ),
        SizedBox(
          height: 48,
          child: Center(
            child: Text(
              widget.message ?? '',
              key: const Key('pin_message'),
              textAlign: TextAlign.center,
              style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.error),
            ),
          ),
        ),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row) _key(d, key: Key('pin_key_$d'), onTap: () => _digit(d))]),
        Row(mainAxisSize: MainAxisSize.min, children: [
          _key(''),
          _key('0', key: const Key('pin_key_0'), onTap: () => _digit('0')),
          _key('', key: const Key('pin_backspace'), icon: Icons.backspace_outlined, onTap: _back),
        ]),
      ],
    );
  }
}

/// Words for a wrong or blocked try.
String describeUnlock(UnlockResult r) => switch (r) {
      Unlocked() => '',
      WrongPin(:final triesBeforeWait) when triesBeforeWait > 0 => 'Wrong PIN. $triesBeforeWait ${triesBeforeWait == 1 ? 'try' : 'tries'} left before a short wait.',
      WrongPin() => 'Wrong PIN. Please wait before trying again.',
      TooManyTries(:final wait) => 'Too many tries. Try again in ${_wait(wait)}.',
    };

String _wait(Duration d) => d.inSeconds < 90 ? '${d.inSeconds.clamp(1, 90)} seconds' : '${(d.inSeconds / 60).ceil()} minutes';

/// Covers the app until the right PIN is entered. "Forgot PIN" signs out,
/// which also removes the lock and the chats kept on this phone.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String? _message;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Offer the fingerprint straight away; the PIN pad stays underneath if it fails.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(appLockProvider).biometric) _bio();
    });
  }

  Future<void> _bio() => ref.read(appLockProvider.notifier).unlockWithBiometric();

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _try(String pin) async {
    final r = await ref.read(appLockProvider.notifier).unlock(pin);
    if (!mounted) return;
    setState(() => _message = describeUnlock(r));
    // Count the wait down only while there is one; a plain wrong try keeps its message.
    final waiting = r is TooManyTries || (r is WrongPin && r.triesBeforeWait == 0);
    if (waiting) {
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        final until = ref.read(appLockProvider).blockedUntil;
        final now = ref.read(appLockClockProvider)();
        if (!mounted) return;
        if (until == null || !until.isAfter(now)) {
          _tick?.cancel();
          setState(() => _message = null);
        } else {
          setState(() => _message = describeUnlock(TooManyTries(until.difference(now))));
        }
      });
    }
  }

  Future<void> _forgot() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Forgot your PIN?'),
        content: const Text('The only way back in is to sign out. This removes the PIN, and the messages kept on this phone, from this phone. You can sign in again afterwards.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(key: const Key('forgot_signout'), onPressed: () => Navigator.pop(c, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(authControllerProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked = ref.watch(appLockProvider.select((s) => s.blockedUntil != null && s.blockedUntil!.isAfter(ref.read(appLockClockProvider)())));
    return Material(
      key: const Key('lock_screen'),
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 40, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 12),
                PinPad(title: 'Enter your PIN', message: _message, enabled: !blocked, onComplete: _try),
                if (ref.watch(appLockProvider.select((s) => s.biometric)))
                  TextButton.icon(key: const Key('lock_biometric'), onPressed: _bio, icon: const Icon(Icons.fingerprint), label: const Text('Use fingerprint')),
                const SizedBox(height: 8),
                TextButton(key: const Key('forgot_pin'), onPressed: _forgot, child: const Text('Forgot PIN?')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Wraps the whole app. While the lock is on and the app is locked, only the
/// PIN screen is visible; whenever the app is not in front (switching apps), a
/// plain cover hides the screen so nothing private shows in the app switcher.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate> with WidgetsBindingObserver {
  bool _away = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    final lock = ref.read(appLockProvider.notifier);
    if (s == AppLifecycleState.resumed) {
      lock.returned();
      if (_away) setState(() => _away = false);
    } else {
      lock.left();
      if (!_away) setState(() => _away = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appLockProvider);
    final locked = s.enabled && s.locked;
    // Until the saved settings are read, show nothing private.
    final cover = !s.loaded || (!locked && s.enabled && _away);
    return Stack(
      children: [
        Visibility(visible: !locked && !cover, maintainState: true, child: widget.child),
        if (locked) const Positioned.fill(child: LockScreen()),
        if (cover)
          Positioned.fill(
            child: ColoredBox(
              key: const Key('privacy_cover'),
              color: Theme.of(context).colorScheme.surface,
              child: Center(child: Icon(Icons.lock_outline, size: 40, color: Theme.of(context).colorScheme.primary)),
            ),
          ),
      ],
    );
  }
}
