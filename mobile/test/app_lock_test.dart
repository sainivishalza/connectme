import 'package:connectme/core/app_lock.dart';
import 'package:connectme/features/app_lock/app_lock_screen.dart';
import 'package:connectme/features/app_lock/lock_screen.dart';
import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Clock {
  DateTime now = DateTime(2026, 1, 1, 12);
  DateTime call() => now;
  void add(Duration d) => now = now.add(d);
}

ProviderContainer _container(MemorySecretStore store, _Clock clock) {
  final c = ProviderContainer(overrides: [
    secretStoreProvider.overrideWithValue(store),
    appLockClockProvider.overrideWithValue(clock.call),
  ]);
  c.listen(appLockProvider, (_, _) {});
  return c;
}

Future<AppLockController> _ready(ProviderContainer c) async {
  for (var i = 0; i < 50 && !c.read(appLockProvider).loaded; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  expect(c.read(appLockProvider).loaded, isTrue);
  return c.read(appLockProvider.notifier);
}

/// Same counting, waiting and locking as the real thing, with the PIN kept as
/// plain text so a widget test does not depend on real-time hashing.
class _FastLock extends AppLockController {
  @override
  Future<void> storePin(String pin) => ref.read(secretStoreProvider).write('applock.pin', 'plain:$pin');

  @override
  Future<bool> matches(String pin) async => await ref.read(secretStoreProvider).read('applock.pin') == 'plain:$pin';
}

void main() {
  setUp(() => AppLockController.iterations = 50); // the real work factor is for phones, not tests
  tearDown(() => AppLockController.iterations = 120000);

  group('the lock', () {
    test('a PIN is exactly six digits', () {
      expect(AppLockController.validPin('123456'), isTrue);
      for (final bad in ['', '12345', '1234567', '12345a', '12 456', '１２３４５６']) {
        expect(AppLockController.validPin(bad), isFalse, reason: bad);
      }
    });

    test('setting a PIN turns the lock on; the PIN itself is never stored', () async {
      final store = MemorySecretStore();
      final c = _container(store, _Clock());
      addTearDown(c.dispose);
      final lock = await _ready(c);
      expect(c.read(appLockProvider).enabled, isFalse);
      await expectLater(lock.setPin('12ab'), throwsArgumentError);

      await lock.setPin('482913');
      expect(c.read(appLockProvider).enabled, isTrue);
      expect(c.read(appLockProvider).locked, isFalse, reason: 'you just set it, so you are in');
      final saved = store.data['applock.pin']!;
      expect(saved.contains('482913'), isFalse);
      expect(saved, contains('"s"'), reason: 'salted');

      // The same PIN twice gives different hashes (the salt differs).
      final first = saved;
      await lock.setPin('482913');
      expect(store.data['applock.pin'], isNot(first));
    });

    test('a cold start with a PIN begins locked; without one it does not', () async {
      final store = MemorySecretStore();
      final c1 = _container(store, _Clock());
      addTearDown(c1.dispose);
      expect(c1.read(appLockProvider).locked, isFalse);
      await (await _ready(c1)).setPin('111222');

      final c2 = _container(store, _Clock());
      addTearDown(c2.dispose);
      await _ready(c2);
      expect(c2.read(appLockProvider).enabled, isTrue);
      expect(c2.read(appLockProvider).locked, isTrue);

      final c3 = _container(MemorySecretStore(), _Clock());
      addTearDown(c3.dispose);
      await _ready(c3);
      expect(c3.read(appLockProvider).locked, isFalse);
    });

    test('the right PIN unlocks, a wrong one counts down five free tries then makes you wait', () async {
      final clock = _Clock();
      final c = _container(MemorySecretStore(), clock);
      addTearDown(c.dispose);
      final lock = await _ready(c);
      await lock.setPin('135790');
      lock.left();
      clock.add(const Duration(minutes: 5));
      lock.returned();
      expect(c.read(appLockProvider).locked, isTrue);

      for (final left in [4, 3, 2, 1]) {
        final r = await lock.unlock('000000');
        expect(r, isA<WrongPin>());
        expect((r as WrongPin).triesBeforeWait, left);
      }
      final fifth = await lock.unlock('000000');
      expect((fifth as WrongPin).triesBeforeWait, 0);
      expect(c.read(appLockProvider).blockedUntil, clock.now.add(const Duration(seconds: 30)));

      // During the wait even the right PIN is refused.
      final during = await lock.unlock('135790');
      expect(during, isA<TooManyTries>());
      expect(c.read(appLockProvider).locked, isTrue);

      clock.add(const Duration(seconds: 31));
      expect(await lock.unlock('135790'), isA<Unlocked>());
      expect(c.read(appLockProvider).locked, isFalse);
      expect(c.read(appLockProvider).blockedUntil, isNull);
    });

    test('each further wrong PIN doubles the wait, up to 15 minutes', () async {
      final clock = _Clock();
      final c = _container(MemorySecretStore(), clock);
      addTearDown(c.dispose);
      final lock = await _ready(c);
      await lock.setPin('135790');
      final waits = <int>[];
      for (var i = 0; i < 14; i++) {
        final r = await lock.unlock('000000');
        if (r is WrongPin && r.triesBeforeWait == 0) {
          waits.add(c.read(appLockProvider).blockedUntil!.difference(clock.now).inSeconds);
          clock.add(const Duration(minutes: 16));
        }
      }
      expect(waits.take(5), [30, 60, 120, 240, 480]);
      expect(waits.last, 900, reason: 'capped at 15 minutes');
    });

    test('wrong tries survive restarting the app', () async {
      final store = MemorySecretStore();
      final clock = _Clock();
      final c1 = _container(store, clock);
      final lock = await _ready(c1);
      await lock.setPin('135790');
      for (var i = 0; i < 5; i++) {
        await lock.unlock('000000');
      }
      c1.dispose();

      final c2 = _container(store, clock);
      addTearDown(c2.dispose);
      final again = await _ready(c2);
      expect(c2.read(appLockProvider).blockedUntil, isNotNull);
      expect(await again.unlock('135790'), isA<TooManyTries>(), reason: 'quitting does not reset the wait');
    });

    test('it locks only after the chosen time away', () async {
      final clock = _Clock();
      final c = _container(MemorySecretStore(), clock);
      addTearDown(c.dispose);
      final lock = await _ready(c);
      await lock.setPin('135790');
      await lock.setTimeout(60);

      lock.left();
      clock.add(const Duration(seconds: 30));
      lock.returned();
      expect(c.read(appLockProvider).locked, isFalse, reason: 'back within a minute');

      lock.left();
      clock.add(const Duration(seconds: 61));
      lock.returned();
      expect(c.read(appLockProvider).locked, isTrue);

      await lock.unlock('135790');
      await lock.setTimeout(0);
      lock.left();
      lock.returned();
      expect(c.read(appLockProvider).locked, isTrue, reason: 'right away means right away');
    });

    test('with the lock off, being away never locks', () async {
      final clock = _Clock();
      final c = _container(MemorySecretStore(), clock);
      addTearDown(c.dispose);
      final lock = await _ready(c);
      lock.left();
      clock.add(const Duration(hours: 5));
      lock.returned();
      expect(c.read(appLockProvider).locked, isFalse);
    });

    test('turning it off needs the PIN; a wrong one leaves it on', () async {
      final store = MemorySecretStore();
      final c = _container(store, _Clock());
      addTearDown(c.dispose);
      final lock = await _ready(c);
      await lock.setPin('135790');
      expect(await lock.disable('999999'), isA<WrongPin>());
      expect(c.read(appLockProvider).enabled, isTrue);
      expect(await lock.disable('135790'), isA<Unlocked>());
      expect(c.read(appLockProvider).enabled, isFalse);
      expect(store.data.containsKey('applock.pin'), isFalse);
    });

    test('signing out removes the lock', () async {
      final store = MemorySecretStore();
      final c = _container(store, _Clock());
      addTearDown(c.dispose);
      final lock = await _ready(c);
      await lock.setPin('135790');
      await lock.reset();
      expect(c.read(appLockProvider).enabled, isFalse);
      expect(store.data.keys.where((k) => k.startsWith('applock.')), isEmpty);
    });
  });

  group('screens', () {
    /// Lets pending work finish, then redraws.
    Future<void> settle(WidgetTester t) async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
    }

    Future<ProviderContainer> pumpGate(WidgetTester t, {required bool lockOn, MemorySecretStore? store, _Clock? clock}) async {
      final s = store ?? MemorySecretStore();
      if (lockOn) {
        final c = ProviderContainer(overrides: [
          secretStoreProvider.overrideWithValue(s),
          appLockClockProvider.overrideWithValue((clock ?? _Clock()).call),
          appLockProvider.overrideWith(_FastLock.new),
        ]);
        await t.runAsync(() async {
          final lock = c.read(appLockProvider.notifier);
          await Future<void>.delayed(Duration.zero);
          await lock.setPin('246810');
        });
        c.dispose(); // a fresh start follows: locked
      }
      final c2 = ProviderContainer(overrides: [
        secretStoreProvider.overrideWithValue(s),
        appLockClockProvider.overrideWithValue((clock ?? _Clock()).call),
        appLockProvider.overrideWith(_FastLock.new),
      ]);
      addTearDown(c2.dispose);
      await t.pumpWidget(UncontrolledProviderScope(
        container: c2,
        child: const MaterialApp(home: AppLockGate(child: Scaffold(body: Text('secret chats', key: Key('private'))))),
      ));
      await t.pumpAndSettle();
      return c2;
    }

    Future<void> type(WidgetTester t, String pin) async {
      for (final d in pin.split('')) {
        await t.tap(find.byKey(Key('pin_key_$d')));
        await t.pump();
      }
      await t.pumpAndSettle(); // also lets a closing sheet finish leaving
    }

    testWidgets('with no lock the app is simply visible', (t) async {
      await pumpGate(t, lockOn: false);
      expect(find.byKey(const Key('private')), findsOneWidget);
      expect(find.byKey(const Key('lock_screen')), findsNothing);
    });

    testWidgets('a locked app shows only the PIN screen, a wrong PIN says so, the right one opens it', (t) async {
      await pumpGate(t, lockOn: true);
      expect(find.byKey(const Key('lock_screen')), findsOneWidget);
      expect(find.byKey(const Key('private')), findsNothing, reason: 'nothing private is on screen while locked');

      await type(t, '000000');
      expect(find.textContaining('Wrong PIN. 4 tries left'), findsOneWidget);
      expect(find.byKey(const Key('private')), findsNothing);

      await type(t, '246810');
      expect(find.byKey(const Key('lock_screen')), findsNothing);
      expect(find.byKey(const Key('private')), findsOneWidget);
    });

    testWidgets('after five wrong PINs the keypad stops and says how long to wait', (t) async {
      await pumpGate(t, lockOn: true);
      for (var i = 0; i < 4; i++) {
        await type(t, '000000');
      }
      for (final d in '000000'.split('')) {
        await t.tap(find.byKey(Key('pin_key_$d')));
        await t.pump();
      }
      await settle(t);
      expect(find.textContaining('Please wait'), findsOneWidget);
      for (final d in '246810'.split('')) {
        await t.tap(find.byKey(Key('pin_key_$d')), warnIfMissed: false);
        await t.pump();
      }
      await settle(t);
      expect(find.byKey(const Key('lock_screen')), findsOneWidget, reason: 'the right PIN is refused during the wait');
      // Remove the ticking wait timer before the test ends.
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('leaving the app covers the screen so nothing shows in the app switcher', (t) async {
      final c = await pumpGate(t, lockOn: true);
      await type(t, '246810');
      expect(find.byKey(const Key('private')), findsOneWidget);

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(find.byKey(const Key('privacy_cover')), findsOneWidget);
      expect(find.byKey(const Key('private')), findsNothing);

      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(find.byKey(const Key('privacy_cover')), findsNothing);
      expect(find.byKey(const Key('private')), findsOneWidget, reason: 'back within the minute: no PIN needed');
      expect(c.read(appLockProvider).locked, isFalse);
    });

    testWidgets('with no lock there is no cover either', (t) async {
      await pumpGate(t, lockOn: false);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(find.byKey(const Key('privacy_cover')), findsNothing);
      expect(find.byKey(const Key('private')), findsOneWidget);
    });

    testWidgets('the number pad fills six dots, backspace removes one, and it clears after a try', (t) async {
      final tries = <String>[];
      await t.pumpWidget(MaterialApp(home: Scaffold(body: PinPad(title: 'PIN', onComplete: (p) async => tries.add(p)))));
      await t.tap(find.byKey(const Key('pin_key_1')));
      await t.tap(find.byKey(const Key('pin_key_2')));
      await t.tap(find.byKey(const Key('pin_backspace')));
      await t.pump();
      for (final d in '987654'.split('')) {
        await t.tap(find.byKey(Key('pin_key_$d')));
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(tries, ['198765'], reason: 'the 2 was taken back, six digits are submitted');
      await t.tap(find.byKey(const Key('pin_key_5')));
      await t.pump();
      expect(tries, hasLength(1), reason: 'one new digit is not a try');
    });

    group('settings', () {
      Future<ProviderContainer> pumpSettings(WidgetTester t, {MemorySecretStore? store}) async {
        final c = ProviderContainer(overrides: [
          secretStoreProvider.overrideWithValue(store ?? MemorySecretStore()),
          appLockClockProvider.overrideWithValue(_Clock().call),
          appLockProvider.overrideWith(_FastLock.new),
        ]);
        addTearDown(c.dispose);
        c.listen(appLockProvider, (_, _) {});
        await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: AppLockScreen())));
        await t.pumpAndSettle();
        return c;
      }

      testWidgets('turning it on asks for the PIN twice', (t) async {
        final c = await pumpSettings(t);
        await t.tap(find.byKey(const Key('applock_switch')));
        await t.pumpAndSettle();
        await type(t, '314159');
        expect(find.text('Enter it again'), findsOneWidget);
        await type(t, '314159');
        expect(c.read(appLockProvider).enabled, isTrue);
        expect(find.byKey(const Key('applock_change')), findsOneWidget);
      });

      testWidgets('two different PINs do not turn it on', (t) async {
        final c = await pumpSettings(t);
        await t.tap(find.byKey(const Key('applock_switch')));
        await t.pumpAndSettle();
        await type(t, '314159');
        await type(t, '314158');
        expect(c.read(appLockProvider).enabled, isFalse);
        expect(find.textContaining("didn't match"), findsOneWidget);
      });

      testWidgets('turning it off needs the PIN', (t) async {
        final store = MemorySecretStore();
        final c = await pumpSettings(t, store: store);
        await t.runAsync(() => c.read(appLockProvider.notifier).setPin('314159'));
        await t.pumpAndSettle();

        await t.tap(find.byKey(const Key('applock_switch')));
        await t.pumpAndSettle();
        await type(t, '000000');
        expect(c.read(appLockProvider).enabled, isTrue, reason: 'a wrong PIN leaves it on');

        await t.tap(find.byKey(const Key('applock_switch')));
        await t.pumpAndSettle();
        await type(t, '314159');
        expect(c.read(appLockProvider).enabled, isFalse);
      });

      testWidgets('the lock time can be changed', (t) async {
        final c = await pumpSettings(t);
        await t.runAsync(() => c.read(appLockProvider.notifier).setPin('314159'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const Key('applock_timeout_300')));
        await t.pumpAndSettle();
        expect(c.read(appLockProvider).timeoutS, 300);
      });
    });
  });
}
