import 'dart:convert';
import 'dart:io';

import 'package:connectme/features/picks/picks_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

/// The app's picks code, run on what the server really sent. The files in
/// test/fixtures/picks_*.json are captured from the real router by the backend
/// test TestPicksResponsesMatchWhatTheAppParses, which also fails when the
/// server's response changes shape, so these two tests cannot drift apart.
Object _fixture(String name) => jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Object;

PicksRepository _serving(String name) => PicksRepository(fakeClient((o) async => Reply(200, _fixture(name))));

void main() {
  group('today, as the server sends it', () {
    late PickDay day;
    setUp(() async => day = await _serving('picks_today.json').today());

    test('has the day, the next time and three open picks', () {
      expect(day.day, '2026-11-09');
      expect(day.nextAt, DateTime.utc(2026, 11, 10, 6));
      expect(day.hint, isNull);
      expect(day.picks, hasLength(3));
      for (final p in day.picks) {
        expect(p.state, 'new');
        expect(p.open, isTrue);
        expect(p.shown, isTrue);
        expect(p.id, isNotEmpty);
      }
    });

    test('a member shown in full has a name and no scoped handle', () {
      final full = day.picks.where((p) => !p.card.anonymous).toList();
      expect(full, hasLength(2));
      for (final p in full) {
        expect(p.card.displayName, isNotEmpty);
        expect(p.card.ref, isNot(startsWith('pick:')));
      }
    });

    test('an anonymous member is only a veil: no name, no photo, and a handle that is the pick\'s own', () {
      final veiled = day.picks.where((p) => p.card.anonymous).toList();
      expect(veiled, hasLength(1));
      final p = veiled.single;
      expect(p.card.displayName, isEmpty);
      expect(p.card.photos, isEmpty);
      expect(p.card.mode, 'incognito');
      expect(p.card.ref, 'pick:${p.id}');
      expect(p.card.title, 'Anonymous');
    });

    test('every pick has its own id', () {
      expect({for (final p in day.picks) p.id}, hasLength(3));
    });
  });

  group('today, after some decisions', () {
    test('a like is "liked", a like that made a match is "matched", the rest are still new', () async {
      final day = await _serving('picks_today_decided.json').today();
      final states = [for (final p in day.picks) p.state]..sort();
      expect(states, ['liked', 'matched', 'new']);
      for (final p in day.picks) {
        expect(p.shown, isTrue);
        expect(p.open, p.state == 'new');
      }
    });
  });

  group('a member with nothing to be picked from', () {
    test('gets a hint, no picks and still a next time', () async {
      final day = await _serving('picks_hint.json').today();
      expect(day.hint, 'no_goal');
      expect(day.picks, isEmpty);
      expect(day.nextAt, DateTime.utc(2026, 11, 10, 6));
    });
  });

  group('a swipe through a pick', () {
    test('a like that is not yet a match', () async {
      final r = await _serving('picks_swipe_like.json').swipe('p', 'like');
      expect(r.matched, isFalse);
      expect(r.matchId, isNull);
    });

    test('a like that makes a match carries the match id', () async {
      final r = await _serving('picks_swipe_match.json').swipe('p', 'like');
      expect(r.matched, isTrue);
      expect(r.matchId, isNotEmpty);
    });
  });
}
