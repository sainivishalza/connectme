// The socket library retries a lost connection by itself, but not a refusal and
// not a disconnect the relay asked for. These tests run the real client against a
// small stand-in relay, because the difference only shows on the wire.
import 'dart:async';
import 'dart:io';

import 'package:connectme/features/chat/data/realtime_client.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// Just enough Engine.IO and Socket.IO to accept, refuse and drop a client.
class _Relay {
  _Relay._(this._server);
  final HttpServer _server;
  final refusals = <String>[]; // answers for the next connects, then accept
  final tries = <DateTime>[];
  final events = <String>[];
  WebSocket? _live;
  var accepted = 0;

  static Future<_Relay> start() async {
    final relay = _Relay._(await HttpServer.bind('127.0.0.1', 0));
    relay._server.listen((request) async {
      final ws = await WebSocketTransformer.upgrade(request);
      ws.add('0{"sid":"e${relay.tries.length}","upgrades":[],"pingInterval":25000,"pingTimeout":20000,"maxPayload":100000}');
      ws.listen((data) {
        final text = '$data';
        if (text.startsWith('40')) {
          relay.tries.add(DateTime.now());
          if (relay.refusals.isNotEmpty) {
            ws.add('44{"message":"${relay.refusals.removeAt(0)}"}');
          } else {
            relay.accepted++;
            relay._live = ws;
            ws.add('40{"sid":"s${relay.accepted}"}');
          }
        } else if (text.startsWith('42')) {
          relay.events.add(text);
        }
      }, onError: (_) {});
    });
    return relay;
  }

  String get url => 'http://127.0.0.1:${_server.port}';
  void disconnectClient() => _live!.add('41');
  Future<void> dropTransport() => _live!.close();
  Future<void> stop() => _server.close(force: true);
}

Future<void> _until(String what, bool Function() done) async {
  final end = DateTime.now().add(const Duration(seconds: 8));
  while (!done()) {
    if (DateTime.now().isAfter(end)) fail('timed out waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

void main() {
  late _Relay relay;
  late SocketRealtimeClient client;

  setUp(() async {
    relay = await _Relay.start();
    client = SocketRealtimeClient(
      accessToken: () async => 'token',
      api: fakeClient((_) async => Reply(404), refresh: (_) async => Reply(500)),
      url: relay.url,
      retryAfter: const Duration(milliseconds: 100),
    );
  });
  tearDown(() async {
    client.dispose();
    await relay.stop();
  });

  test('a refused connection is tried again until the relay accepts it', () async {
    relay.refusals.addAll(['rate_limited', 'rate_limited', 'too_many_connections']);
    await client.connect();
    await _until('a connection', () => client.connected);
    expect(relay.tries, hasLength(4));
    final firstWait = relay.tries[1].difference(relay.tries[0]);
    final thirdWait = relay.tries[3].difference(relay.tries[2]);
    expect(thirdWait, greaterThan(firstWait * 2), reason: 'it backs off');
  });

  test('after the relay disconnects the app it comes back and rejoins its chat', () async {
    await client.connect();
    await _until('a connection', () => client.connected);
    unawaited(client.join('m1'));
    await _until('the join', () => relay.events.where((e) => e.contains('join_match')).length == 1);

    relay.disconnectClient();
    await _until('a second connection', () => relay.accepted == 2 && client.connected);
    await _until('the rejoin', () => relay.events.where((e) => e.contains('join_match')).length == 2);

    // The library's own retrying still works after one of ours.
    await relay.dropTransport();
    await _until('a third connection', () => relay.accepted == 3 && client.connected);
  });

  test('after a reconnect each open chat is told to catch up, but not on the first connect', () async {
    final signals = <String>[];
    final sub = client.signals.listen(signals.add);
    addTearDown(sub.cancel);
    await client.connect();
    unawaited(client.join('m1'));
    await _until('the join', () => relay.events.any((e) => e.contains('join_match')));
    expect(signals, isEmpty, reason: 'nothing was missed yet');

    await relay.dropTransport();
    await _until('a second connection', () => relay.accepted == 2 && client.connected);
    await _until('the catch-up signal', () => signals.isNotEmpty);
    expect(signals, ['match:m1']);
  });

  test('a token refusal that a refresh cannot fix right now is tried again later', () async {
    relay.refusals.add('unauthorized');
    await client.connect();
    await _until('a connection', () => client.connected);
    expect(relay.tries, hasLength(2));
  });

  test('closing the client stops the retrying', () async {
    relay.refusals.addAll(List.filled(20, 'rate_limited'));
    await client.connect();
    await _until('a first refusal', () => relay.tries.isNotEmpty);
    client.dispose();
    final seen = relay.tries.length;
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(relay.tries.length, seen);
  });

  test('a topic two screens watch stays watched until both let go', () async {
    await client.connect();
    await _until('a connection', () => client.connected);
    int sent(String event) => relay.events.where((e) => e.startsWith('42') && e.contains('["$event"')).length;

    unawaited(client.watch('game', 'm1')); // the chat
    unawaited(client.watch('game', 'm1')); // the game screen on top of it
    client.unwatch('game', 'm1'); // the game screen closes
    unawaited(client.join('marker'));
    await _until('the join', () => sent('join_match') == 1);
    expect(sent('unwatch'), 0, reason: 'the chat is still watching');

    client.unwatch('game', 'm1');
    await _until('the unwatch', () => sent('unwatch') == 1);
  });
}
