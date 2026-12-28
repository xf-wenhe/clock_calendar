import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:clock_calendar_app/services/window_glass.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('clock_calendar_app/window_glass');
  final windowGlass = WindowGlass();

  tearDown(() {
    windowGlass.setChangedListener(null);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('成功申请原生背景并发送 enabled 参数', () async {
    final requests = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      requests.add(call);
      return true;
    });

    expect(await windowGlass.apply(enabled: true), isTrue);
    expect(requests, hasLength(1));
    expect(requests.single.method, 'apply');
    expect(requests.single.arguments, <String, Object>{'enabled': true});
  });

  test('原生拒绝申请时返回 false', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => false);

    expect(await windowGlass.apply(enabled: true), isFalse);
  });

  test('原生返回 null 时返回 false', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);

    expect(await windowGlass.apply(enabled: true), isFalse);
  });

  test('通道尚未注册时返回 false', () async {
    expect(await windowGlass.apply(enabled: true), isFalse);
  });

  test('原生申请报错时返回 false', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'dwm_failed');
    });

    expect(await windowGlass.apply(enabled: true), isFalse);
  });

  test('原生 DWM 状态变化通知 listener', () async {
    bool? changedState;
    windowGlass.setChangedListener((enabled) => changedState = enabled);
    const codec = StandardMethodCodec();

    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
      channel.name,
      codec.encodeMethodCall(const MethodCall('changed', true)),
      (_) {},
    );

    expect(changedState, isTrue);
  });
}
