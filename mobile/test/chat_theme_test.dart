import 'package:connectme/features/chat/chat_providers.dart';
import 'package:connectme/features/chat/crypto/secret_store.dart';
import 'package:connectme/features/chat/data/chat_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

ProviderContainer _c(MemorySecretStore s) => ProviderContainer(overrides: [secretStoreProvider.overrideWithValue(s)]);

void main() {
  test('every wallpaper has a unique id, and only Plain has no colours', () {
    final ids = chatWallpapers.map((w) => w.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    expect(chatWallpapers.where((w) => w.light.isEmpty).map((w) => w.id), ['none']);
    for (final w in chatWallpapers.skip(1)) {
      expect(w.light, hasLength(2), reason: w.id);
      expect(w.dark, hasLength(2), reason: w.id);
    }
  });

  test('an unknown or missing id means the plain background', () {
    expect(wallpaperById(null).id, 'none');
    expect(wallpaperById('does-not-exist').id, 'none');
    expect(wallpaperById('ocean').id, 'ocean');
  });

  test('dark mode uses the dark colours so text stays readable', () {
    final w = wallpaperById('blush');
    final light = (w.gradient(Brightness.light) as LinearGradient).colors.first;
    final dark = (w.gradient(Brightness.dark) as LinearGradient).colors.first;
    expect(light.computeLuminance(), greaterThan(0.7));
    expect(dark.computeLuminance(), lessThan(0.1));
    expect(wallpaperById('none').gradient(Brightness.dark), isNull);
  });

  test('each conversation has its own wallpaper, kept on this phone', () async {
    final store = MemorySecretStore();
    final c = _c(store);
    await c.read(chatWallpaperProvider('a').future);
    await c.read(chatWallpaperProvider('a').notifier).choose('sunset');
    await c.read(chatWallpaperProvider('b').future);
    expect(c.read(chatWallpaperProvider('a')).value, 'sunset');
    expect(c.read(chatWallpaperProvider('b')).value, 'none');
    c.dispose();

    final again = _c(store); // after a restart
    addTearDown(again.dispose);
    expect(await again.read(chatWallpaperProvider('a').future), 'sunset');
    expect(await again.read(chatWallpaperProvider('b').future), 'none');

    await again.read(chatWallpaperProvider('a').notifier).choose('none');
    expect(store.data.containsKey('chat.wallpaper.a'), isFalse, reason: 'plain stores nothing');
  });

  testWidgets('the background paints the chosen colours behind the chat, and nothing when plain', (t) async {
    final store = MemorySecretStore();
    final c = _c(store);
    addTearDown(c.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: ChatWallpaperBackground(convId: 'x', child: Text('chat'))),
    ));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wallpaper_bg_ocean')), findsNothing);
    await c.read(chatWallpaperProvider('x').notifier).choose('ocean');
    await t.pumpAndSettle();
    expect(find.byKey(const Key('wallpaper_bg_ocean')), findsOneWidget);
    expect(find.text('chat'), findsOneWidget);
  });

  testWidgets('the picker marks the current theme and returns the one tapped', (t) async {
    String? picked;
    await t.pumpWidget(MaterialApp(
      home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () async => picked = await showWallpaperSheet(c, current: 'forest'), child: const Text('open')))),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Only you see this.'), findsOneWidget);
    expect(find.text('Forest'), findsOneWidget);
    await t.tap(find.byKey(const Key('wallpaper_lavender')));
    await t.pumpAndSettle();
    expect(picked, 'lavender');
  });
}
