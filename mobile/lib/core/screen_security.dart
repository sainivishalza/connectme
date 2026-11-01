import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Blocks screenshots and screen recording while something private is on
/// screen. Android does this for real (FLAG_SECURE); on other platforms the
/// call does nothing, and the app says so instead of promising protection it
/// cannot give.
class ScreenSecurity {
  static const _channel = MethodChannel('connectme/screen_security');

  /// True when the platform can actually block capture.
  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> enable() => _call('enable');
  static Future<void> disable() => _call('disable');

  static Future<void> _call(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } on MissingPluginException {
      // Not Android (or a test): nothing to do.
    } on PlatformException {
      // The screen stays unprotected; the viewer still says so.
    }
  }
}
