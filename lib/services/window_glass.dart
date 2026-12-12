import 'package:flutter/services.dart';

/// Applies DWM backdrop attributes and reports whether Windows accepted them.
/// A successful response does not query or certify the final rendered pixels.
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

  Future<bool> apply({required bool enabled}) async {
    try {
      return await _channel.invokeMethod<bool>(
            'apply',
            <String, Object>{'enabled': enabled},
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
