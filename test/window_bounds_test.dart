import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:clock_calendar_app/services/window_bounds.dart';

void main() {
  test('缩到迷你阈值时保留最近的完整窗口尺寸', () {
    const previous = Rect.fromLTWH(7, 74, 1266, 713);
    const narrow = Rect.fromLTWH(1144, 74, 136, 720);
    expect(
      updateFullWindowBounds(previous, narrow),
      previous,
    );
  });
  test('连续收到窄窗口和短窗口尺寸时仍保留完整窗口尺寸', () {
    const previous = Rect.fromLTWH(40, 60, 1100, 720);
    const narrow = Rect.fromLTWH(40, 60, 360, 720);
    const short = Rect.fromLTWH(40, 60, 1100, 120);

    final afterNarrow = updateFullWindowBounds(previous, narrow);
    final afterShort = updateFullWindowBounds(afterNarrow, short);

    expect(afterNarrow, previous);
    expect(afterShort, previous);
  });
  test('当前尺寸无效且旧尺寸也无效时不产生可恢复主窗口', () {
    const invalidPrevious = Rect.fromLTWH(0, 0, 360, 120);
    const invalidCurrent = Rect.fromLTWH(0, 0, 340, 100);

    expect(
      updateFullWindowBounds(invalidPrevious, invalidCurrent),
      isNull,
    );
  });
  test('拒绝把过窄的损坏尺寸当作可恢复主窗口', () {
    const corrupted = Rect.fromLTWH(1144, 74, 136, 720);
    expect(isRestorableFullWindowBounds(corrupted), isFalse);
    expect(updateFullWindowBounds(corrupted, corrupted), isNull);
    expect(canRestoreSavedWindowBounds(corrupted, miniMode: false), isFalse);
    expect(canRestoreSavedWindowBounds(corrupted, miniMode: true), isTrue);
  });
  test('拒绝恢复几乎没有客户区高度的主窗口', () {
    const corrupted = Rect.fromLTWH(20, 30, 900, 1);
    expect(isRestorableFullWindowBounds(corrupted), isFalse);
    expect(updateFullWindowBounds(corrupted, corrupted), isNull);
  });
  test('迷你模式可以恢复较小的已保存边界', () {
    const miniBounds = Rect.fromLTWH(1660, 0, 260, 260);
    expect(
      canRestoreSavedWindowBounds(miniBounds, miniMode: true),
      isTrue,
    );
  });
  test('正常窗口尺寸可作为最新主窗口位置', () {
    const current = Rect.fromLTWH(20, 30, 900, 700);
    expect(updateFullWindowBounds(null, current), current);
  });

  test('拔除显示器后窗口移回主工作区', () {
    final result = keepWindowVisible(const Rect.fromLTWH(2000, 50, 900, 700),
        [const Rect.fromLTWH(0, 0, 1920, 1040)]);
    expect(result, const Rect.fromLTWH(1020, 50, 900, 700));
  });
  test('缩小工作区时限制窗口尺寸和位置', () {
    final result = keepWindowVisible(const Rect.fromLTWH(-200, -100, 1200, 900),
        [const Rect.fromLTWH(0, 0, 800, 600)]);
    expect(result, const Rect.fromLTWH(0, 0, 800, 600));
  });
  test('保留其他显示器的有效位置', () {
    const bounds = Rect.fromLTWH(-1500, 40, 800, 600);
    final result = keepWindowVisible(bounds, [
      const Rect.fromLTWH(0, 0, 1920, 1040),
      const Rect.fromLTWH(-1920, 0, 1920, 1040)
    ]);
    expect(result, bounds);
  });
}
