import 'dart:typed_data';

import 'package:connectme/core/network/api_client.dart';
import 'package:connectme/core/network/connection.dart';
import 'package:connectme/core/network/token_store.dart';
import 'package:connectme/core/providers.dart';
import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/shared/widgets/offline_banner.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// A client whose server can be switched on and off, reporting reachability like the real one.
class _Server {
  bool up = true;
  int status = 200;
  final List<bool> reports = [];
  int pings = 0;

  late final ApiClient client = ApiClient(
    baseUrl: 'http://test',
    tokens: MemoryTokenStore(),
    onReachability: reports.add,
    dio: Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = _Adapter(this, ping: false),
    refreshDio: Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = _Adapter(this, ping: true),
  );
}

class _Adapter extends FakeAdapter {
  _Adapter(this.s, {required this.ping}) : super((o) async => Reply(s.status, {'ok': true}));
  final _Server s;
  final bool ping;

  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) {
    if (ping) s.pings++;
    if (!s.up) throw DioException.connectionError(requestOptions: o, reason: 'down');
    return super.fetch(o, body, cancel);
  }
}

ProviderContainer _container(_Server s) {
  final c = ProviderContainer(overrides: [apiClientProvider.overrideWith((ref) => ApiClient(
        baseUrl: 'http://test',
        tokens: MemoryTokenStore(),
        onReachability: (ok) => ref.read(connectionProvider.notifier).report(ok),
        dio: Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = _Adapter(s, ping: false),
        refreshDio: Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = _Adapter(s, ping: true),
      ))]);
  addTearDown(c.dispose);
  return c;
}

void main() {
  group('the client says whether the server could be reached', () {
    test('a good reply is reachable', () async {
      final s = _Server();
      await s.client.getMap('/x');
      expect(s.reports, [true]);
    });

    test('an error reply still means the server is there', () async {
      final s = _Server()..status = 500;
      await expectLater(s.client.getMap('/x'), throwsA(isA<ApiException>()));
      expect(s.reports, [true]);
    });

    test('no connection is not reachable, and says so in words', () async {
      final s = _Server()..up = false;
      await expectLater(s.client.getMap('/x'), throwsA(isA<ApiException>().having((e) => e.isNetwork, 'isNetwork', true)));
      expect(s.reports, [false]);
    });

    test('a ping reports the same way', () async {
      final s = _Server()..up = false;
      expect(await s.client.ping(), isFalse);
      s.up = true;
      expect(await s.client.ping(), isTrue);
      expect(s.reports, [false, true]);
    });
  });

  group('the connection state', () {
    test('starts online, goes offline on a failed call and back on a good one', () {
      final s = _Server();
      final c = _container(s);
      c.listen(connectionProvider, (_, _) {});
      expect(c.read(connectionProvider), isTrue);
      c.read(connectionProvider.notifier).report(false);
      expect(c.read(connectionProvider), isFalse);
      c.read(connectionProvider.notifier).report(true);
      expect(c.read(connectionProvider), isTrue);
    });

    test('while offline it checks again by itself and recovers when the server is back', () async {
      final every = ConnectionNotifier.probeEvery;
      ConnectionNotifier.probeEvery = const Duration(milliseconds: 40);
      addTearDown(() => ConnectionNotifier.probeEvery = every);
      final s = _Server()..up = false;
      final c = _container(s);
      c.listen(connectionProvider, (_, _) {});
      await expectLater(c.read(apiClientProvider).getMap('/x'), throwsA(isA<ApiException>()));
      expect(c.read(connectionProvider), isFalse);

      s.up = true;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(c.read(connectionProvider), isTrue);
      expect(s.pings, greaterThan(0));
    });
  });

  group('the notice', () {
    Future<ProviderContainer> pump(WidgetTester t, _Server s, {double topInset = 24}) async {
      t.view.physicalSize = const Size(400, 800);
      t.view.devicePixelRatio = 1;
      t.view.padding = FakeViewPadding(top: topInset);
      addTearDown(t.view.reset);
      final c = _container(s);
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const OfflineFrame(child: Scaffold(body: Text('the app'))),
        ),
      ));
      return c;
    }

    testWidgets('is not there while online', (t) async {
      await pump(t, _Server());
      expect(find.byKey(const Key('offline_banner')), findsNothing);
      expect(find.text('the app'), findsOneWidget);
    });

    testWidgets('appears when the connection drops and leaves when it is back', (t) async {
      final c = await pump(t, _Server());
      c.read(connectionProvider.notifier).report(false);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('offline_banner')), findsOneWidget);
      expect(find.text("No connection. We'll keep trying."), findsOneWidget);
      expect(find.text('the app'), findsOneWidget, reason: 'the app stays usable underneath');

      c.read(connectionProvider.notifier).report(true);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('offline_banner')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('Try now checks the connection straight away', (t) async {
      final s = _Server()..up = false;
      final c = await pump(t, s);
      c.read(connectionProvider.notifier).report(false);
      await t.pumpAndSettle();
      s.up = true;
      await t.tap(find.byKey(const Key('offline_retry')));
      await t.pumpAndSettle();
      expect(s.pings, 1);
      expect(find.byKey(const Key('offline_banner')), findsNothing);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('covers the status bar itself, so the screen below is not padded twice', (t) async {
      final c = await pump(t, _Server(), topInset: 40);
      final onlineTop = t.getTopLeft(find.text('the app')).dy;
      c.read(connectionProvider.notifier).report(false);
      await t.pumpAndSettle();
      final banner = t.getSize(find.byKey(const Key('offline_banner')));
      expect(banner.height, greaterThan(40), reason: 'the notice includes the status bar space');
      expect(t.getTopLeft(find.text('the app')).dy, greaterThanOrEqualTo(banner.height));
      expect(onlineTop, isNonNegative);
      c.read(connectionProvider.notifier).report(true); // stops the probe timer
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('is announced to screen readers and its button has a name', (t) async {
      final h = t.ensureSemantics();
      final c = await pump(t, _Server());
      c.read(connectionProvider.notifier).report(false);
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('No connection')), findsOneWidget);
      expect(find.bySemanticsLabel('Try now'), findsOneWidget);
      h.dispose();
      c.read(connectionProvider.notifier).report(true);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('fits at the largest text size on a narrow screen', (t) async {
      t.view.physicalSize = const Size(320, 600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final c = _container(_Server());
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: (ctx, w) => MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(2.4)), child: w!),
          home: const OfflineFrame(child: Scaffold(body: Text('the app'))),
        ),
      ));
      c.read(connectionProvider.notifier).report(false);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      c.read(connectionProvider.notifier).report(true);
      await t.pumpWidget(const SizedBox());
    });

    // The app's root Navigator carries a GlobalKey. Going offline and back changes what wraps it, so
    // this guards that it stays the same navigator with its pages, and that a debug build raises no
    // duplicate-key error while the connection comes and goes.
    testWidgets('the root navigator keeps its place and its pages when the connection goes and comes back', (t) async {
      final c = _container(_Server());
      final key = GlobalKey<NavigatorState>(debugLabel: 'root');
      await t.pumpWidget(UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: OfflineFrame(
            child: HeroControllerScope(
              controller: MaterialApp.createMaterialHeroController(),
              child: Navigator(
                key: key,
                onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('the app'))),
              ),
            ),
          ),
        ),
      ));
      final before = key.currentState;
      expect(before, isNotNull);
      for (var i = 0; i < 3; i++) {
        c.read(connectionProvider.notifier).report(false);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'offline $i');
        c.read(connectionProvider.notifier).report(true);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'online $i');
      }
      expect(identical(key.currentState, before), isTrue, reason: 'the same navigator, not a rebuilt one');
      expect(find.text('the app'), findsOneWidget);
    });
  });
}
