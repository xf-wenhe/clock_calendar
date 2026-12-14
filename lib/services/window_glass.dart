import 'package:flutter/services.dart';

/// Requests a native Windows backdrop. A successful response does not certify
/// that the final Flutter pixels visibly contain the desktop material.
class WindowGlass {
  static const _channel = MethodChannel('clock_calendar_app/window_glass');

  void setChangedListener(void Function(bool configured)? listener) {
    if (listener == null) {
      _channel.setMethodCallHandler(null);
      return;
    }

    _channel.setMethodCallHandler((call) async {
      if (call.method != 'changed' || call.arguments is! bool) {
        throw PlatformException(
          code: 'invalid_notification',
          message: 'Expected a changed notification with a boolean value.',
        );
      }
      listener(call.arguments as bool);
    });
  }

  /// Keep native clipping independent of whether Windows supports acrylic.
  Future<bool> setMiniMode(bool enabled) async {
    try {
      return await _channel.invokeMethod<bool>('setMiniMode', enabled) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> apply({
    required bool enabled,
    bool legacyAccentAcrylic = false,
  }) async {
    try {
      return await _channel.invokeMethod<bool>(
            'apply',
            <String, Object>{
              'enabled': enabled,
              'legacyAccentAcrylic': legacyAccentAcrylic,
            },
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
