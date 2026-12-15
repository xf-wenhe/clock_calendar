import 'package:flutter/services.dart';

/// Only for explicit copy actions. Clipboard.setData normally uses an
/// OptionalMethodChannel, which silently accepts an absent platform handler.
/// Require a reply and propagate PlatformException or MissingPluginException
/// to the caller. Never read the user's clipboard to verify a write.
Future<void> writeClipboardText(String text) async {
  const platform = SystemChannels.platform;
  final channel =
      MethodChannel(platform.name, platform.codec, platform.binaryMessenger);
  await channel.invokeMethod<void>('Clipboard.setData', {'text': text});
}
