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

  test('迷你窗口切换独立于原生磨砂背景', () async {
    final requests = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      requests.add(call);
      return true;
    });

    expect(await windowGlass.setMiniMode(true), isTrue);
    expect(await windowGlass.setMiniMode(false), isTrue);
    expect(requests.map((call) => call.method), ['setMiniMode', 'setMiniMode']);
    expect(requests.map((call) => call.arguments), [true, false]);
  });

  test('默认背景申请不启用 legacy Acrylic', () async {
    final requests = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      requests.add(call);
      return true;
    });

    expect(await windowGlass.apply(enabled: true), isTrue);
    expect(requests, hasLength(1));
    expect(requests.single.method, 'apply');
    expect(requests.single.arguments, <String, Object>{
      'enabled': true,
      'legacyAccentAcrylic': false,
    });
  });

  test('可选择 legacy Accent Acrylic 实验路径', () async {
    final requests = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      requests.add(call);
      return true;
    });

    expect(
      await windowGlass.apply(enabled: true, legacyAccentAcrylic: true),
      isTrue,
    );
    expect(requests.single.arguments, <String, Object>{
      'enabled': true,
      'legacyAccentAcrylic': true,
    });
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
    expect(await windowGlass.setMiniMode(true), isFalse);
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
