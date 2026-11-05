import 'package:connectme/core/network/api_client.dart';
import 'package:connectme/core/network/token_store.dart';
import 'package:connectme/features/chat/data/realtime_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<(ApiClient, MemoryTokenStore, List<String>)> _client(int refreshStatus, {Handler? api}) async {
  final tokens = MemoryTokenStore();
  await tokens.write(Tokens(access: 'old-access', refresh: 'old-refresh'));
  final expired = <String>[];
  final client = fakeClient(
    api ?? (o) async => Reply(401, {'error': 'expired'}),
    tokens: tokens,
    refresh: (o) async => Reply(refreshStatus, refreshStatus == 200 ? {'access_token': 'new-access', 'refresh_token': 'new-refresh'} : {'error': 'x'}),
    onExpired: () => expired.add('expired'),
  );
  return (client, tokens, expired);
}

void main() {
  group('when the session is refreshed', () {
    test('a good reply replaces both tokens', () async {
      final (c, tokens, expired) = await _client(200);
      expect(await c.refresh(), isTrue);
      final t = await tokens.read();
      expect((t!.access, t.refresh), ('new-access', 'new-refresh'));
      expect(expired, isEmpty);
    });

    for (final status in [400, 401, 403]) {
      test('$status is a refusal: the session ends', () async {
        final (c, tokens, expired) = await _client(status);
        expect(await c.refresh(), isFalse);
        expect(await tokens.read(), isNull);
        expect(expired, ['expired']);
      });
    }

    for (final status in [429, 500, 502, 503]) {
      test('$status says nothing about the session: it is kept, and the caller may try again', () async {
        final (c, tokens, expired) = await _client(status);
        expect(await c.refresh(), isFalse);
        final t = await tokens.read();
        expect(t, isNotNull, reason: 'the person must not be signed out for this');
        expect(t!.refresh, 'old-refresh');
        expect(expired, isEmpty);
      });
    }

    test('a rate-limited refresh does not sign the person out of a normal request either', () async {
      final (c, tokens, expired) = await _client(429);
      await expectLater(c.getMap('/anything'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
      expect(await tokens.read(), isNotNull);
      expect(expired, isEmpty);
    });

    test('with no connection the session is kept', () async {
      final tokens = MemoryTokenStore();
      await tokens.write(Tokens(access: 'a', refresh: 'r'));
      final expired = <String>[];
      final c = ApiClient(
        baseUrl: 'http://test',
        tokens: tokens,
        onSessionExpired: () => expired.add('expired'),
        dio: Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = NetworkDown(),
        refreshDio: Dio(BaseOptions(baseUrl: 'http://test'))..httpClientAdapter = NetworkDown(),
      );
      expect(await c.refresh(), isFalse);
      expect(await tokens.read(), isNotNull);
      expect(expired, isEmpty);
    });

    test('a signed-out client has nothing to refresh and does not claim the session expired', () async {
      final expired = <String>[];
      final c = fakeClient((o) async => Reply(200), tokens: MemoryTokenStore(), onExpired: () => expired.add('x'));
      expect(await c.refresh(), isFalse);
      expect(expired, isEmpty);
    });
  });

  group('the realtime socket', () {
    test('only a refusal about the token is answered with a new token', () {
      expect(isAuthRefusal('unauthorized'), isTrue);
      expect(isAuthRefusal(Exception('Unauthorized')), isTrue);
      expect(isAuthRefusal({'message': 'unauthorized'}), isTrue);
      for (final other in ['xhr poll error', 'websocket error', 'rate_limited', 'too_many_connections', 'timeout', null]) {
        expect(isAuthRefusal(other), isFalse, reason: '$other');
      }
    });

    test('a refresh is let through at most once per gap', () {
      var now = DateTime(2026, 1, 1, 12);
      final gate = ReauthThrottle(const Duration(seconds: 20), () => now);
      expect(gate.allow(), isTrue);
      for (var i = 0; i < 100; i++) {
        expect(gate.allow(), isFalse, reason: 'a loop of failures cannot burn the refresh limit');
      }
      now = now.add(const Duration(seconds: 19));
      expect(gate.allow(), isFalse);
      now = now.add(const Duration(seconds: 2));
      expect(gate.allow(), isTrue);
      expect(gate.allow(), isFalse);
    });
  });
}
