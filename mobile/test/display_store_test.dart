import 'package:connectme/core/settings/display_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// What is written to the phone's storage and read back on the next start.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every display choice survives a restart, including the number of columns', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = SecureDisplayStore(const FlutterSecureStorage());
    await store.write(const DisplayPrefs(theme: ThemeMode.dark, textScale: 1.3, reduceMotion: true, language: 'es', browseColumns: 3));

    FlutterSecureStorage.setMockInitialValues(await const FlutterSecureStorage().readAll());
    final back = await SecureDisplayStore(const FlutterSecureStorage()).read();
    expect(back.theme, ThemeMode.dark);
    expect(back.textScale, 1.3);
    expect(back.reduceMotion, isTrue);
    expect(back.language, 'es');
    expect(back.browseColumns, 3);
  });

  test('nothing stored gives two columns', () async {
    FlutterSecureStorage.setMockInitialValues({});
    expect((await SecureDisplayStore(const FlutterSecureStorage()).read()).browseColumns, 2);
  });

  for (final bad in ['0', '4', '-1', 'three', '']) {
    test('a stored "$bad" is read as two columns', () async {
      FlutterSecureStorage.setMockInitialValues({'ui_browse_columns': bad});
      expect((await SecureDisplayStore(const FlutterSecureStorage()).read()).browseColumns, 2);
    });
  }
}
