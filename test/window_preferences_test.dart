import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:clock_calendar_app/services/window_preferences.dart';

void main() {
  test('窗口配置保存恢复', () {
    const prefs = WindowPreferences(
        closeToTray: true,
        alwaysOnTop: true,
        holidayAutoUpdate: false,
        use24Hour: false,
        showSeconds: false,
        mini: false,
        bounds: Rect.fromLTWH(10, 20, 1000, 700),
        fullBounds: Rect.fromLTWH(10, 20, 1000, 700));
    final copy = WindowPreferences.fromMap(prefs.toMap());
    expect(copy.closeToTray, true);
    expect(copy.alwaysOnTop, true);
    expect(copy.holidayAutoUpdate, false);
    expect(copy.use24Hour, false);
    expect(copy.showSeconds, false);
    expect(copy.bounds, prefs.bounds);
  });
  test('逐秒与显示秒独立保存，关闭秒后保留表针偏好', () {
    for (final smooth in [false, true]) {
      for (final show in [true, false]) {
        final original = WindowPreferences(
            smoothSeconds: smooth,
            showSeconds: show,
            capsule: true,
            capsulePomodoro: true,
            autoCapsule: true,
            fullBounds: const Rect.fromLTWH(-930, 10, 920, 600));
        final settings = original.toMap();
        expect(settings['smoothSeconds'], smooth);
        final loaded = WindowPreferences.fromMap(settings);
        expect(loaded.toMap(), settings);
        expect(loaded.smoothSeconds, smooth);
        expect(loaded.showSeconds, show);
        expect(loaded.fullBounds, original.fullBounds);
      }
    }
  });

  test('旧窗口设置及无效秒针类型保留平滑默认值，不原地改写设置', () {
    const older = {
      'alwaysOnTop': true,
      'showSeconds': false,
      'use24Hour': false,
      'holidayAutoUpdate': false,
      'bounds': {'x': -500, 'y': 12, 'w': 495, 'h': 600},
      'otherOption': '保留原值'
    };
    expect(const WindowPreferences().smoothSeconds, isTrue);
    expect(WindowPreferences.fromMap(older).smoothSeconds, isTrue);
    expect(older.containsKey('smoothSeconds'), isFalse);
    for (final invalid in <Object?>[
      null,
      'false',
      0,
      1,
      ['true'],
      {'value': true}
    ]) {
      final readOnly = Map<String, dynamic>.unmodifiable(
          {...older, 'smoothSeconds': invalid});
      final parsed = WindowPreferences.fromMap(readOnly);
      expect(parsed.smoothSeconds, isTrue);
      expect(parsed.showSeconds, isFalse);
      expect(parsed.use24Hour, isFalse);
      expect(parsed.holidayAutoUpdate, isFalse);
      expect(parsed.alwaysOnTop, isTrue);
      expect(parsed.bounds, const Rect.fromLTWH(-500, 12, 495, 600));
      expect(readOnly['smoothSeconds'], invalid);
      expect(readOnly['otherOption'], '保留原值');
    }
  });
  test('损坏配置回退默认值', () {
    final prefs = WindowPreferences.fromMap({
      'closeToTray': 'bad',
      'bounds': {'x': double.nan, 'y': 0, 'w': -1, 'h': 8}
    });
    expect(prefs.closeToTray, false);
    expect(prefs.bounds, isNull);
  });
  test('新版偏好不强制改写旧数据，并可保存秒表胶囊和已选城市', () {
    final legacy = {'mini': true, 'capsule': true, 'capsulePomodoro': true};
    final old = WindowPreferences.fromMap(legacy);
    expect(old.capsulePomodoro, isTrue);
    expect(old.capsuleStopwatch, isFalse);
    expect(old.worldTimeCityKey, isNull);
    expect(old.toMap().containsKey('worldTimeCityKey'), isFalse);
    expect(legacy.keys, hasLength(3));
    const upgraded = WindowPreferences(
      mini: true,
      capsule: true,
      capsuleStopwatch: true,
      worldTimeCityKey: 'GMT Standard Time',
    );
    final restored = WindowPreferences.fromMap(upgraded.toMap());
    expect(restored.capsuleStopwatch, isTrue);
    expect(restored.capsulePomodoro, isFalse);
    expect(restored.worldTimeCityKey, 'GMT Standard Time');
    expect(
        WindowPreferences.fromMap({
          'worldTimeCityKey': 123,
          'capsuleStopwatch': 'yes',
        }).toMap().containsKey('worldTimeCityKey'),
        isFalse);
    expect(
        WindowPreferences.fromMap({'worldTimeCityKey': 'x' * 105})
            .worldTimeCityKey,
        isNull);
  });
}
