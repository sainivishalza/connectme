import 'package:connectme/core/app_lock.dart';
import 'package:connectme/core/biometrics.dart';
import 'package:connectme/features/app_lock/app_lock_screen.dart';
import 'package:connectme/features/app_lock/lock_screen.dart';
import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Sensor implements BiometricAuth {
  _Sensor({this.isAvailable = true});
  bool isAvailable;
  bool accepts = true;
  final prompts = <String>[];
  @override
  Future<bool> available() async => isAvailable;
  @override
  Future<bool> authenticate(String reason) async {
    prompts.add(reason);
    return accepts;
  }
}

class _FastLock extends AppLockController {
  @override
  Future<void> storePin(String pin) => ref.read(secretStoreProvider).write('applock.pin', 'plain:$pin');
  @override
  Future<bool> matches(String pin) async => await ref.read(secretStoreProvider).read('applock.pin') == 'plain:$pin';
}

ProviderContainer _c(MemorySecretStore s, _Sensor sensor, {DateTime Function()? clock}) {
  final c = ProviderContainer(overrides: [
    secretStoreProvider.overrideWithValue(s),
    biometricProvider.overrideWithValue(sensor),
    appLockProvider.overrideWith(_FastLock.new),
    if (clock != null) appLockClockProvider.overrideWithValue(clock),
  ]);
  c.listen(appLockProvider, (_, _) {});
  return c;
}

Future<AppLockController> _ready(ProviderContainer c) async {
  for (var i = 0; i < 50 && !c.read(appLockProvider).loaded; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  return c.read(appLockProvider.notifier);
}

Widget _gate(ProviderContainer c) => UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: AppLockGate(child: Scaffold(body: Text('secret', key: Key('private'))))),
    );

void main() {
  group('fingerprint unlock', () {
    test('it cannot be turned on without the PIN lock, without a sensor, or if the sensor says no', () async {
      final sensor = _Sensor();
      final c = _c(MemorySecretStore(), sensor);
      addTearDown(c.dispose);
      final lock = await _ready(c);
      expect(await lock.enableBiometric(), isFalse, reason: 'no PIN lock yet');
      await lock.setPin('135790');
      sensor.isAvailable = false;
      expect(await lock.enableBiometric(), isFalse, reason: 'no sensor');
      sensor.isAvailable = true;
      sensor.accepts = false;
      expect(await lock.enableBiometric(), isFalse, reason: 'it must work once before it is trusted');
      expect(c.read(appLockProvider).biometric, isFalse);
      sensor.accepts = true;
      expect(await lock.enableBiometric(), isTrue);
      expect(c.read(appLockProvider).biometric, isTrue);
    });

    test('a good touch unlocks, a bad one leaves it locked, and the PIN still works', () async {
      final sensor = _Sensor();
      final store = MemorySecretStore();
      final c = _c(store, sensor);
      addTearDown(c.dispose);
      final lock = await _ready(c);
      await lock.setPin('135790');
      await lock.enableBiometric();

      final cold = _c(store, sensor); // the app starts again: locked
      addTearDown(cold.dispose);
      final l2 = await _ready(cold);
      expect(cold.read(appLockProvider).locked, isTrue);
      expect(cold.read(appLockProvider).biometric, isTrue, reason: 'remembered across restarts');

      sensor.accepts = false;
      expect(await l2.unlockWithBiometric(), isFalse);
      expect(cold.read(appLockProvider).locked, isTrue);
      expect(await l2.unlock('135790'), isA<Unlocked>());
      expect(cold.read(appLockProvider).locked, isFalse);
    });

    test('a good touch unlocks even in the middle of a PIN wait', () async {
      final sensor = _Sensor();
      var now = DateTime(2026, 1, 1, 12);
      final c = _c(MemorySecretStore(), sensor, clock: () => now);
      addTearDown(c.dispose);
      final lock = await _ready(c);
      await lock.setPin('135790');
      await lock.enableBiometric();
      lock.left();
      now = now.add(const Duration(minutes: 5));
      lock.returned();
      for (var i = 0; i < 5; i++) {
        await lock.unlock('000000');
      }
      expect(c.read(appLockProvider).blockedUntil, isNotNull);
      expect(await lock.unlock('135790'), isA<TooManyTries>());
      expect(await lock.unlockWithBiometric(), isTrue);
      expect(c.read(appLockProvider).locked, isFalse);
      expect(c.read(appLockProvider).blockedUntil, isNull);
    });

    test('it does nothing when it is off, or the app is not locked', () async {
      final sensor = _Sensor();
      final c = _c(MemorySecretStore(), sensor);
      addTearDown(c.dispose);
      final lock = await _ready(c);
      expect(await lock.unlockWithBiometric(), isFalse);
      await lock.setPin('135790');
      expect(await lock.unlockWithBiometric(), isFalse, reason: 'not locked');
      expect(sensor.prompts, isEmpty, reason: 'the sensor is not even asked');
    });

    test('turning the lock off or signing out also turns fingerprint unlock off', () async {
      final store = MemorySecretStore();
      final c = _c(store, _Sensor());
      addTearDown(c.dispose);
      final lock = await _ready(c);
      await lock.setPin('135790');
      await lock.enableBiometric();
      expect(await lock.disable('135790'), isA<Unlocked>());
      expect(c.read(appLockProvider).biometric, isFalse);
      expect(store.data.containsKey('applock.bio'), isFalse);

      await lock.setPin('135790');
      await lock.enableBiometric();
      await lock.reset();
      expect(store.data.keys.where((k) => k.startsWith('applock.')), isEmpty);
    });

    testWidgets('the lock screen asks for the fingerprint straight away', (t) async {
      final sensor = _Sensor();
      final store = MemorySecretStore();
      final seed = _c(store, sensor);
      await t.runAsync(() async {
        final l = await _ready(seed);
        await l.setPin('246810');
        await l.enableBiometric();
      });
      seed.dispose();
      sensor.prompts.clear();

      final c = _c(store, sensor);
      addTearDown(c.dispose);
      await t.pumpWidget(_gate(c));
      await t.pumpAndSettle();
      expect(sensor.prompts, ['Unlock ConnectMe']);
      expect(find.byKey(const Key('private')), findsOneWidget, reason: 'the touch opened it');
    });

    testWidgets('after a failed touch the PIN pad is still there, with a button to try again', (t) async {
      final sensor = _Sensor();
      final store = MemorySecretStore();
      final seed = _c(store, sensor);
      await t.runAsync(() async {
        final l = await _ready(seed);
        await l.setPin('246810');
        await l.enableBiometric();
      });
      seed.dispose();
      sensor.accepts = false;

      final c = _c(store, sensor);
      addTearDown(c.dispose);
      await t.pumpWidget(_gate(c));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('lock_screen')), findsOneWidget);
      expect(find.byKey(const Key('pin_key_1')), findsOneWidget);
      sensor.accepts = true;
      await t.tap(find.byKey(const Key('lock_biometric')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('private')), findsOneWidget);
    });

    testWidgets('the settings switch shows only when the phone has a sensor, and turns it on and off', (t) async {
      final sensor = _Sensor();
      final c = _c(MemorySecretStore(), sensor);
      addTearDown(c.dispose);
      await t.runAsync(() async => (await _ready(c)).setPin('135790'));
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: AppLockScreen())));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('applock_biometric')), findsOneWidget);
      await t.tap(find.byKey(const Key('applock_biometric')));
      await t.pumpAndSettle();
      expect(c.read(appLockProvider).biometric, isTrue);
      await t.tap(find.byKey(const Key('applock_biometric')));
      await t.pumpAndSettle();
      expect(c.read(appLockProvider).biometric, isFalse);
    });

    testWidgets('without a sensor the switch is not offered', (t) async {
      final c = _c(MemorySecretStore(), _Sensor(isAvailable: false));
      addTearDown(c.dispose);
      await t.runAsync(() async => (await _ready(c)).setPin('135790'));
      await t.pumpWidget(UncontrolledProviderScope(container: c, child: const MaterialApp(home: AppLockScreen())));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('applock_biometric')), findsNothing);
    });
  });
}
