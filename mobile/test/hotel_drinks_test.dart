import 'package:connectme/features/hotel_mode/hotel_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  test('a drink is listed by its own id; the app never reads or keeps a sender', () async {
    final api = fakeClient((o) async {
      expect(o.path, '/geo/hotels/h1/drinks');
      return Reply(200, {
        'drinks': [
          {'id': 'd1', 'created_at': '2026-01-01T00:00:00Z'},
          {'id': 'd2', 'created_at': '2026-01-01T00:05:00Z', 'from_ref': 'someone-else'},
        ],
      });
    });
    expect(await HotelRepository(api).receivedDrinks('h1'), ['d1', 'd2'], reason: 'ids only, even if a sender reference ever arrived');
  });
}
