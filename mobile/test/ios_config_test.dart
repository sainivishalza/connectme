import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The iPhone project is built on a Mac we do not have here, so these tests
/// read its files and hold them to what the app really does. Apple reviews the
/// permission texts, and a wrong one is a rejection.
String _plist() => File('ios/Runner/Info.plist').readAsStringSync();

/// The string value of a top-level key in Info.plist, or null.
String? _string(String key) {
  final m = RegExp('<key>$key</key>\\s*<string>([^<]*)</string>').firstMatch(_plist());
  return m?.group(1);
}

void main() {
  group('the permission texts', () {
    for (final key in [
      'NSLocationWhenInUseUsageDescription',
      'NSCameraUsageDescription',
      'NSMicrophoneUsageDescription',
      'NSPhotoLibraryUsageDescription',
      'NSFaceIDUsageDescription',
      'NSLocalNetworkUsageDescription',
    ]) {
      test('$key is written, in plain words', () {
        final s = _string(key);
        expect(s, isNotNull, reason: '$key is missing');
        expect(s!.trim().length, greaterThan(30), reason: 'too short to explain anything');
      });
    }

    test('the microphone text names everything the microphone is used for', () {
      final s = _string('NSMicrophoneUsageDescription')!.toLowerCase();
      for (final use in ['voice', 'call', 'live']) {
        expect(s, contains(use), reason: 'the app uses the microphone for $use, so the text has to say so');
      }
    }, );

    test('the camera text names everything the camera is used for', () {
      final s = _string('NSCameraUsageDescription')!.toLowerCase();
      for (final use in ['photo', 'video', 'call', 'live']) {
        expect(s, contains(use), reason: 'the app uses the camera for $use, so the text has to say so');
      }
    });

    test('the location text says only a rounded distance is shown', () {
      expect(_string('NSLocationWhenInUseUsageDescription')!.toLowerCase(), contains('rounded'));
    });
  });

  group('how the app is named and linked', () {
    test('the name under the icon is ConnectMe', () {
      expect(_string('CFBundleDisplayName'), 'ConnectMe');
    });

    test('connectme:// links open the app', () {
      expect(RegExp(r'<key>CFBundleURLSchemes</key>\s*<array>\s*<string>connectme</string>').hasMatch(_plist()), isTrue, reason: 'connectme:// must be in the list of URL schemes');
    });

    test('the iPhone and Android apps have the same id', () {
      final ios = RegExp(r'PRODUCT_BUNDLE_IDENTIFIER = ([\w.]+);').allMatches(File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync()).map((m) => m.group(1)!).where((id) => !id.endsWith('.RunnerTests')).toSet();
      final android = RegExp(r'applicationId = "([\w.]+)"').firstMatch(File('android/app/build.gradle.kts').existsSync() ? File('android/app/build.gradle.kts').readAsStringSync() : File('android/app/build.gradle').readAsStringSync())!.group(1);
      expect(ios, {android});
    });

    test('the oldest iPhone software it supports is new enough for the Firebase and LiveKit plugins', () {
      final targets = RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ([\d.]+);').allMatches(File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync()).map((m) => double.parse(m.group(1)!)).toSet();
      expect(targets.every((v) => v >= 15.0), isTrue, reason: 'iOS 15 is what firebase_core 5 needs: $targets');
    });
  });

  group('talking to the server', () {
    test('plain http is allowed only on the local network, never everywhere', () {
      final p = _plist();
      expect(p, contains('NSAppTransportSecurity'), reason: 'a test build on the Wi-Fi uses http://192.168..., which iOS blocks unless this says it is local');
      expect(RegExp(r'<key>NSAllowsLocalNetworking</key>\s*<true/>').hasMatch(p), isTrue);
      expect(p, isNot(contains('NSAllowsArbitraryLoads')), reason: 'that switch would allow unencrypted traffic to anywhere');
    });
  });

  group('push notifications', () {
    test('background push and its entitlement are added together or not at all', () {
      final background = _plist().contains('remote-notification');
      final entitlements = Directory('ios/Runner').listSync().whereType<File>().where((f) => f.path.endsWith('.entitlements')).toList();
      final hasAps = entitlements.any((f) => f.readAsStringSync().contains('aps-environment'));
      expect(background, hasAps, reason: 'one without the other makes App Store upload warn or fail; add both when the Apple account exists (docs/IOS.md)');
    });

    test('no Firebase key file is committed for iPhone', () {
      expect(File('ios/Runner/GoogleService-Info.plist').existsSync(), isFalse, reason: 'it is added at build time from the Apple/Firebase setup, see docs/IOS.md');
    });
  });
}
