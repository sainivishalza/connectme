import 'package:connectme/features/push/fcm_token_source.dart';
import 'package:connectme/features/push/push_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('without a Firebase project the app starts, with no push channel and nothing pretending otherwise', () async {
    // This is what a build without google-services.json does: Firebase cannot
    // start, and the app must neither crash nor claim push is on.
    final src = await initPush();
    expect(src, isA<NoPushTokenSource>());
    expect(src.available, isFalse, reason: 'the registrar and the Notifications screen both read this');
    expect(await src.isAuthorized(), isFalse);
    expect(await src.token(), isNull);
  });
}
