import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The page the browser loads before the app does. It must not be blank while
/// the app starts, must say something when JavaScript is off, and must describe
/// the site for browsers and link previews.
void main() {
  final html = File('web/index.html').readAsStringSync();

  test('a quiet splash covers the start-up and is removed at the first frame', () {
    expect(html, contains('id="boot"'));
    expect(html, contains("'flutter-first-frame'"), reason: 'the splash must go once the app has drawn');
    expect(html, contains('prefers-reduced-motion'), reason: 'the splash fade stops for reduced motion');
  });

  test('with JavaScript off the page says so', () {
    expect(html, contains('<noscript>'));
    expect(html, contains('needs JavaScript'));
  });

  test('the page names and describes the site, and fits both colour schemes', () {
    expect(html, contains('<title>ConnectMe</title>'));
    expect(html, contains('name="description"'));
    expect(html, contains('prefers-color-scheme: light'));
    expect(html, contains('prefers-color-scheme: dark'));
    expect(html, contains('viewport-fit=cover'));
  });

  test('the manifest installs the site as an app with maskable icons', () {
    final m = jsonDecode(File('web/manifest.json').readAsStringSync()) as Map<String, dynamic>;
    expect(m['display'], 'standalone');
    final icons = (m['icons'] as List).cast<Map<String, dynamic>>();
    expect(icons.any((i) => i['purpose'] == 'maskable'), isTrue);
    for (final i in icons) {
      expect(File('web/${i['src']}').existsSync(), isTrue, reason: '${i['src']} must exist');
    }
  });
}
