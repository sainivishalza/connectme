import 'package:connectme/core/theme/app_theme.dart';
import 'package:connectme/shared/widgets/glass.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host({bool highContrast = false}) => MaterialApp(
      theme: AppTheme.light(),
      builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(highContrast: highContrast), child: w!),
      home: const Scaffold(
        body: Center(child: GlassPanel(tint: Color(0xFF17172E), padding: EdgeInsets.all(12), child: Text('bar'))),
      ),
    );

void main() {
  testWidgets('blurs what is behind it and shows its content', (t) async {
    await t.pumpWidget(_host());
    expect(find.byKey(const Key('glass_blur')), findsOneWidget);
    expect(find.text('bar'), findsOneWidget);
  });

  testWidgets('is solid, with no blur, when the phone asks for high contrast', (t) async {
    await t.pumpWidget(_host(highContrast: true));
    expect(find.byKey(const Key('glass_blur')), findsNothing);
    final box = t.widget<Container>(find.descendant(of: find.byType(GlassPanel), matching: find.byType(Container)).first);
    final color = (box.decoration as BoxDecoration).color!;
    expect(color.a, 1.0, reason: 'text must sit on an opaque surface');
  });

  testWidgets('is translucent normally, so it reads as glass', (t) async {
    await t.pumpWidget(_host());
    final box = t.widget<Container>(find.descendant(of: find.byType(GlassPanel), matching: find.byType(Container)).first);
    final color = (box.decoration as BoxDecoration).color!;
    expect(color.a, lessThan(1.0));
    expect(color.a, greaterThan(0.5), reason: 'still dark enough for white text');
  });
}
