import 'dart:async';
import 'dart:math';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../../../core/config.dart';
import '../../../core/network/api_client.dart';

/// The real-time relay as the chat UI sees it. Abstract so the controller is
/// testable without a network.
abstract class RealtimeClient {
  Stream<Map<String, dynamic>> get messages;
  Stream<Map<String, dynamic>> get typing;
  Stream<Map<String, dynamic>> get receipts;
  Stream<String> get closed; // match ids the server cut us off from

  /// Topics (game, live, masked, event rooms) whose state changed, and
  /// `match:<id>` for a chat that may have missed messages while offline. A signal
  /// carries no data: the screen refetches through the normal API.
  Stream<String> get signals;

  bool get connected;
  Future<void> connect();
  Future<bool> join(String matchId);
  void leave(String matchId);

  /// Asks to be told when a room or game changes; false if the relay is
  /// unreachable or this person may not watch it (callers keep polling).
  Future<bool> watch(String kind, String id);
  void unwatch(String kind, String id);

  /// Sends through the relay; returns the stored message, or null if it
  /// could not be delivered that way (caller falls back to REST).
  Future<Map<String, dynamic>?> sendMessage(
    String matchId,
    Map<String, dynamic> body,
  );
  void setTyping(String matchId, bool typing);
  Future<bool> readReceipt(String matchId);
  void dispose();
}

typedef TokenSource = Future<String?> Function();

/// True when the relay refused the connection because the token is not good.
/// Anything else (the relay is down, the address is wrong, there is no network)
/// is not helped by a new token.
bool isAuthRefusal(Object? error) => error.toString().toLowerCase().contains('unauthorized');

/// Lets an action through at most once per [gap]. Every refresh rotates the
/// session's refresh token, so a loop that refreshes on each failure would burn
/// through the server's rate limit within seconds.
class ReauthThrottle {
  ReauthThrottle(this.gap, [DateTime Function()? now]) : _now = now ?? DateTime.now;
  final Duration gap;
  final DateTime Function() _now;
  DateTime? _last;

  bool allow() {
    final n = _now();
    if (_last != null && n.difference(_last!) < gap) return false;
    _last = n;
    return true;
  }
}

class SocketRealtimeClient implements RealtimeClient {
  SocketRealtimeClient({
    required this.accessToken,
    required this.api,
    String? url,
    this.retryAfter = const Duration(seconds: 5),
  }) : _url = url ?? AppConfig.realtimeBase;

  final TokenSource accessToken;
  final ApiClient api;
  final Duration retryAfter; // the first wait after a refusal
  final String _url;
  io.Socket? _socket;
  final _joined = <String>{};
  /// Topics being watched, with how many screens want each: a screen opened on
  /// top of another may watch the same one, and closing it must not cut the other off.
  final _watched = <String, int>{};

  final _messages = StreamController<Map<String, dynamic>>.broadcast();
  final _typing = StreamController<Map<String, dynamic>>.broadcast();
  final _receipts = StreamController<Map<String, dynamic>>.broadcast();
  final _closed = StreamController<String>.broadcast();
  final _signals = StreamController<String>.broadcast();

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;
  @override
  Stream<Map<String, dynamic>> get typing => _typing.stream;
  @override
  Stream<Map<String, dynamic>> get receipts => _receipts.stream;
  @override
  Stream<String> get closed => _closed.stream;
  @override
  Stream<String> get signals => _signals.stream;

  @override
  bool get connected => _socket?.connected ?? false;

  Map<String, dynamic> _asMap(dynamic d) =>
      d is Map ? Map<String, dynamic>.from(d) : <String, dynamic>{};

  @override
  Future<void> connect() async {
    if (_socket != null) return;
    final token = await accessToken();
    if (token == null) return;
    final s = io.io(
      _url,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setAuth({'token': token})
          .disableAutoConnect()
          .enableReconnection()
          .build(),
    );
    _socket = s;
    var wasConnected = false;
    s.onConnect((_) {
      _retry?.cancel();
      _refusals = 0;
      // Re-join rooms after every (re)connect.
      for (final m in _joined) {
        s.emit('join_match', {'match_id': m});
        if (wasConnected) _signals.add('match:$m'); // fetch what was missed
      }
      wasConnected = true;
      for (final w in _watched.keys) {
        final i = w.indexOf(':');
        s.emit('watch', {'kind': w.substring(0, i), 'id': w.substring(i + 1)});
        _signals.add(w); // we may have missed changes while offline
      }
    });
    s.on('message', (d) => _messages.add(_asMap(d)));
    s.on('typing', (d) => _typing.add(_asMap(d)));
    s.on('read_receipt', (d) => _receipts.add(_asMap(d)));
    s.on('match_closed', (d) {
      final id = _asMap(d)['match_id'];
      if (id is String) {
        _joined.remove(id);
        _closed.add(id);
      }
    });
    s.on('signal', (d) {
      final t = _asMap(d)['topic'];
      if (t is String) _signals.add(t);
    });
    s.on('auth_expired', (_) => _reauth());
    // The library retries a lost or unreachable relay by itself, and leaves the
    // socket active while it does. It gives the socket up when the relay refuses
    // it or closes it; trying again then is on us. Only a refusal about the token
    // is helped by a new token.
    s.onConnectError((e) {
      if (isAuthRefusal(e)) {
        _reauth(reconnect: true);
      } else if (!s.active) {
        _retryLater();
      }
    });
    s.onDisconnect((_) {
      if (!s.active) _retryLater();
    });
    s.connect();
  }

  final _reauthGate = ReauthThrottle(const Duration(seconds: 20));

  Timer? _retry;
  var _refusals = 0;

  /// Tries the relay again, waiting twice as long each time, up to 16 times
  /// [retryAfter].
  void _retryLater() {
    if (_retry?.isActive ?? false) return;
    _retry = Timer(retryAfter * (1 << min(_refusals++, 4)), () async {
      final s = _socket;
      if (s == null || s.active) return;
      final t = await accessToken();
      if (t == null || _socket != s) return;
      s.auth = {'token': t};
      s.connect();
    });
  }

  /// Gets a fresh access token and tells the relay (or reconnects with it).
  Future<void> _reauth({bool reconnect = false}) async {
    final s = _socket;
    if (s == null) return;
    // A refused socket that gets no new token now must still be tried later.
    void giveUpForNow() {
      if (reconnect) _retryLater();
    }

    if (!_reauthGate.allow() || !await api.refresh()) return giveUpForNow();
    final t = await accessToken();
    if (t == null) return giveUpForNow();
    if (reconnect) {
      s.auth = {'token': t};
      s.connect();
    } else {
      s.emit('authenticate', {'token': t});
    }
  }

  Future<Map<String, dynamic>?> _ack(String event, Map<String, dynamic> body) {
    final s = _socket;
    final c = Completer<Map<String, dynamic>?>();
    if (s == null || !s.connected) return Future.value(null);
    s.emitWithAck(event, body, ack: (r) => c.complete(_asMap(r)));
    return c.future.timeout(const Duration(seconds: 8), onTimeout: () => null);
  }

  @override
  Future<bool> join(String matchId) async {
    _joined.add(matchId);
    final r = await _ack('join_match', {'match_id': matchId});
    return r?['ok'] == true;
  }

  @override
  void leave(String matchId) {
    _joined.remove(matchId);
    _socket?.emit('leave_match', {'match_id': matchId});
  }

  @override
  Future<bool> watch(String kind, String id) async {
    _watched.update('$kind:$id', (n) => n + 1, ifAbsent: () => 1);
    final r = await _ack('watch', {'kind': kind, 'id': id});
    return r?['ok'] == true;
  }

  @override
  void unwatch(String kind, String id) {
    final left = (_watched['$kind:$id'] ?? 0) - 1;
    if (left > 0) {
      _watched['$kind:$id'] = left;
      return;
    }
    _watched.remove('$kind:$id');
    _socket?.emit('unwatch', {'kind': kind, 'id': id});
  }

  @override
  Future<Map<String, dynamic>?> sendMessage(
    String matchId,
    Map<String, dynamic> body,
  ) async {
    final r = await _ack('message', {'match_id': matchId, ...body});
    if (r == null || r['ok'] != true) return null;
    return _asMap(r['message']);
  }

  @override
  void setTyping(String matchId, bool typing) =>
      _socket?.emit('typing', {'match_id': matchId, 'is_typing': typing});

  @override
  Future<bool> readReceipt(String matchId) async =>
      (await _ack('read_receipt', {'match_id': matchId}))?['ok'] == true;

  @override
  void dispose() {
    _socket?.dispose();
    _socket = null;
    _retry?.cancel(); // after dispose, which itself reports a disconnect
    for (final c in [_messages, _typing, _receipts, _closed, _signals]) {
      c.close();
    }
  }
}
