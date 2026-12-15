import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:clock_calendar_app/timing/alarm_controller.dart';
import 'package:clock_calendar_app/timing/alarm_core.dart';
import 'package:clock_calendar_app/timing/countdown_controller.dart';
import 'package:clock_calendar_app/timing/countdown_core.dart';
import 'package:clock_calendar_app/widgets/alarm_view.dart';
import 'package:clock_calendar_app/widgets/countdown_view.dart';
import 'package:clock_calendar_app/widgets/timer_capsule.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void _viewport(WidgetTester t, double w, double h,
    {double dpr = 1, double scale = 1}) {
  t.view.devicePixelRatio = dpr;
  t.view.physicalSize = Size(w, h) * dpr;
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

Widget _panel(Widget child) =>
    MaterialApp(theme: GlassTheme.light, home: Material(child: child));

Finder _field(String label) => find.widgetWithText(TextField, label);

String _input(WidgetTester t, String label) =>
    t.widget<TextField>(_field(label)).controller!.text;

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final body = FontLoader('Noto Sans SC')
      ..addFont(rootBundle.load('assets/fonts/NotoSansSC-VF.ttf'));
    final mono = FontLoader('Cascadia Mono')
      ..addFont(rootBundle.load('assets/fonts/CascadiaMono.ttf'));
    await body.load();
    await mono.load();
  });

  final daily = AlarmRule(hour: 8, minute: 1, repeat: AlarmRepeat.daily);
  final once = AlarmRule(hour: 8, minute: 1, repeat: AlarmRepeat.once);
  DateTime at(int minute) => DateTime(2026, 12, 14, 8, minute);

  test('单条残损、重复与越界日期不应拖累其他闹钟；恢复时不写回，后续仍保留原值', () {
    var now = at(0);
    final original = AlarmController(autoTick: false, now: () => now)
      ..add('晨会', once)
      ..add('接人', daily);
    addTearDown(original.dispose);
    final raw = original.snapshot();
    final rows = raw['alarms'] as List;
    final invalid = <String, Object?>{...rows.first, 'minute': 60};
    rows.insert(0, invalid); // bad row precedes a valid alarm with the same ID
    rows.add(rows.last);
    rows.add(<String, Object?>{
      ...rows.last,
      'id': 'bad-date',
      'nextFireAt': '2026-02-31T08:00:00.000'
    });
    var writes = 0;
    final current = AlarmController(
        autoTick: false, now: () => now, onChanged: (_) => writes++);
    addTearDown(current.dispose);
    current.restore(raw);
    expect(writes, 0);
    expect(current.recoveryCount, 3);
    expect(current.alarms.map((a) => a.name), ['晨会', '接人']);
    current.add('出发', daily);
    expect(writes, 1);
    final updated = current.snapshot();
    expect((updated['recovery'] as List).first, {'alarm': invalid});
    final after = AlarmController(autoTick: false, now: () => now)
      ..restore(updated);
    addTearDown(after.dispose);
    expect(after.recoveryCount, 3);
    now = at(1);
    after.check();
    expect(after.queue.map((a) => a.name), ['晨会', '接人', '出发']);
  });

  test('改名沿用原贪睡时间与最新名称；改时或改星期会撤回旧的贪睡', () {
    var now = at(0);
    final c = AlarmController(autoTick: false, now: () => now)
      ..add('日报', daily)
      ..add('旧行程', daily)
      ..add('旧日', daily);
    addTearDown(c.dispose);
    final ids = c.alarms.map((a) => a.id).toList();
    now = at(1);
    c
      ..check()
      ..snooze()
      ..snooze()
      ..snooze();
    c.update(ids[0], '晨报', daily);
    c.update(ids[1], '新行程',
        AlarmRule(hour: 10, minute: 25, repeat: AlarmRepeat.daily));
    c.update(
        ids[2],
        '周末',
        AlarmRule(
            hour: 8,
            minute: 1,
            repeat: AlarmRepeat.weekdays,
            weekdays: {6, 7}));
    expect(c.snoozeDueFor(ids[0]), at(10));
    expect(c.snoozeDueFor(ids[1]), isNull);
    expect(c.snoozeDueFor(ids[2]), isNull);
    now = at(10);
    c.check();
    expect(c.queue.single.name, '晨报');
    expect(c.alarms[1].nextFireAt, DateTime(2026, 12, 14, 10, 25));
    expect(c.alarms[2].nextFireAt, DateTime(2026, 12, 19, 8, 1));
  });

  test('关闭或删除撤回延时，单次响过后仍可贪睡；坏贪睡不影响有效条目', () {
    var now = at(0);
    final c = AlarmController(autoTick: false, now: () => now)
      ..add('单次', once)
      ..add('停用', daily)
      ..add('删除', daily);
    addTearDown(c.dispose);
    now = at(1);
    c
      ..check()
      ..snooze()
      ..snooze()
      ..snooze();
    c.setEnabled(c.alarms[1].id, false);
    c.delete(c.alarms.last.id);
    expect(c.alarms.first.enabled, isFalse);
    final raw = c.snapshot();
    final snoozes = raw['snoozes'] as List;
    expect(snoozes, hasLength(1));
    snoozes.add(snoozes.first);
    snoozes.add(
        <String, String>{'id': 'unknown', 'due': at(10).toIso8601String()});
    final next = AlarmController(autoTick: false, now: () => now)..restore(raw);
    addTearDown(next.dispose);
    expect(next.recoveryCount, 2);
    now = at(10);
    next.check();
    expect(next.queue.single.name, '单次');
  });

  test('已显示的闹钟被移除，迟来的贪睡动作不可误伤下一个提醒', () {
    var now = at(0);
    var rings = 0;
    final c =
        AlarmController(autoTick: false, now: () => now, onRing: () => rings++)
          ..add('A', daily)
          ..add('B', daily)
          ..add('C', daily);
    addTearDown(c.dispose);
    now = at(1);
    c.check();
    expect(rings, 1);
    c.delete(c.alarms.first.id);
    c.setEnabled(c.alarms.last.id, false);
    c.snooze();
    expect(c.queue.single.name, 'B');
    expect(c.snapshot()['snoozes'], isEmpty);
    c.snooze();
    now = at(10);
    c.check();
    expect(c.queue.single.name, 'B');
    expect(rings, 2);
  });

  testWidgets('单次闹钟贪睡后可以直接取消，删除需二次确认', (t) async {
    var now = at(0);
    final c = AlarmController(autoTick: false, now: () => now)..add('晨会', once);
    addTearDown(c.dispose);
    now = at(1);
    c
      ..check()
      ..snooze();
    await t.pumpWidget(_panel(AlarmView(controller: c)));
    expect(find.text('08:10'), findsOneWidget);
    await _tap(t, find.text('取消贪睡'));
    expect(c.snoozeDueFor(c.alarms.single.id), isNull);
    expect(find.text('08:10'), findsNothing);
    await _tap(t, find.byTooltip('删除'));
    await _tap(t, find.text('取消'));
    expect(c.alarms, hasLength(1));
    await _tap(t, find.byTooltip('删除'));
    await _tap(t, find.widgetWithText(FilledButton, '删除'));
    expect(c.alarms, isEmpty);
  });

  testWidgets('窄窗指定星期：无选择不能保存，周末快捷选取按下次触发日期预览', (t) async {
    _viewport(t, 400, 406, scale: 1.5, dpr: 1.5);
    final c = AlarmController(autoTick: false, now: () => at(0));
    addTearDown(c.dispose);
    await t.pumpWidget(_panel(AlarmView(controller: c)));
    await _tap(t, find.text('新建闹钟'));
    await _tap(t, find.text('单次'));
    await _tap(t, find.text('指定星期').last);
    expect(find.text('请至少选择一天'), findsOneWidget);
    expect(
        t
            .widget<FilledButton>(find.widgetWithText(FilledButton, '保存'))
            .onPressed,
        isNull);
    await _tap(t, find.text('仅周末'));
    expect(find.textContaining('12月19日 周六 08:00'), findsOneWidget);
    await _tap(t, find.text('保存'));
    expect(c.alarms.single.rule.weekdays, {6, 7});
    expect(c.alarms.single.nextFireAt, DateTime(2026, 12, 19, 8));
    expect(t.takeException(), isNull);
  });

  testWidgets('嵌入无 Scaffold 的倒计时显示就地错误，修正后可直接开始', (t) async {
    final c = CountdownController(autoTick: false, now: () => 0);
    addTearDown(c.dispose);
    await t.pumpWidget(_panel(CountdownView(controller: c)));
    await t.enterText(_field('分'), '0');
    await _tap(t, find.text('设置时长'));
    expect(t.takeException(), isNull);
    expect(find.textContaining('23:59:59'), findsOneWidget);
    await _tap(t, find.text('开始'));
    expect(c.state.status, CountdownStatus.idle);
    await t.enterText(_field('秒'), '20');
    await t.pump();
    expect(find.textContaining('23:59:59'), findsNothing);
    await _tap(t, find.text('开始'));
    expect(c.state.durationMs, 20000);
    expect(c.state.status, CountdownStatus.running);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('预设后微调秒数、重复选择同一预设以及恢复旧计时都同步编辑值', (t) async {
    final c = CountdownController(autoTick: false, now: () => 0);
    addTearDown(c.dispose);
    await t.pumpWidget(_panel(CountdownView(controller: c)));
    await _tap(t, find.text('5 分钟'));
    expect(_input(t, '分'), '5');
    await t.enterText(_field('秒'), '30');
    await _tap(t, find.text('5 分钟'));
    expect(_input(t, '秒'), '0');
    await t.enterText(_field('秒'), '30');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    expect(c.remainingMs, 330000);
    c.restore(
        {'durationMs': 4302000, 'remainingMs': 20000, 'status': 'running'});
    await t.pump();
    expect([_input(t, '时'), _input(t, '分'), _input(t, '秒')], ['1', '11', '42']);
    expect(c.state.status, CountdownStatus.paused);
    expect(c.remainingMs, 20000);
  });

  testWidgets('紧凑高度的预设弹窗可滚动修改，保存后生效', (t) async {
    _viewport(t, 760, 406, dpr: 1.5);
    final c = CountdownController(autoTick: false, now: () => 0);
    addTearDown(c.dispose);
    await t.pumpWidget(_panel(CountdownView(controller: c)));
    await _tap(t, find.byTooltip('编辑预设'));
    final third = _field('预设 3（分钟）');
    await t.ensureVisible(third);
    await t.enterText(third, '1439');
    await _tap(t, find.text('保存'));
    expect(c.presets.last, 1439);
    expect(t.takeException(), isNull);
  });

  testWidgets('跨日预计结束只在运行中显示，修改展示墙钟不改变单调计时', (t) async {
    var millis = 0;
    var wall = DateTime(2026, 12, 31, 23, 58);
    final c = CountdownController(autoTick: false, now: () => millis)
      ..setDuration(300000);
    addTearDown(c.dispose);
    await t.pumpWidget(
        _panel(CountdownView(controller: c, wallClock: () => wall)));
    expect(find.textContaining('预计'), findsNothing);
    await _tap(t, find.text('开始'));
    expect(find.text('预计 明天 00:03:00 结束'), findsOneWidget);
    millis = 30000;
    wall = DateTime(2027, 1, 1, 8, 20);
    await t.pump(const Duration(milliseconds: 300));
    expect(c.remainingMs, 270000);
    expect(find.text('预计 08:24:30 结束'), findsOneWidget);
    await _tap(t, find.text('暂停'));
    expect(find.textContaining('预计'), findsNothing);
    expect(find.text('已暂停'), findsOneWidget);
  });

  testWidgets('重置需确认，取消保留实际经过的单调时间；暂停取消仍停在旧读数', (t) async {
    var millis = 0;
    final c = CountdownController(autoTick: false, now: () => millis)
      ..setDuration(30000)
      ..start();
    addTearDown(c.dispose);
    await t.pumpWidget(_panel(CountdownView(controller: c)));
    millis = 1500;
    await _tap(t, find.text('重置'));
    expect(c.state.status, CountdownStatus.running);
    millis = 4500;
    await _tap(t, find.text('取消'));
    expect(c.state.status, CountdownStatus.running);
    expect(c.remainingMs, 25500);
    await _tap(t, find.text('暂停'));
    await _tap(t, find.text('重置'));
    millis = 7500;
    await _tap(t, find.text('取消'));
    expect(c.state.status, CountdownStatus.paused);
    expect(c.remainingMs, 25500);
    await _tap(t, find.text('重置'));
    await _tap(t, find.text('确认重置'));
    expect(c.state.status, CountdownStatus.idle);
    expect(c.remainingMs, 30000);
  });

  testWidgets('对话框打开期间自然到期，过时的确认不清除完成状态、也不重复提醒', (t) async {
    var millis = 0;
    var completed = 0;
    final c = CountdownController(
        autoTick: false, now: () => millis, onComplete: () => completed++)
      ..setDuration(5000)
      ..start();
    addTearDown(c.dispose);
    await t.pumpWidget(_panel(CountdownView(controller: c)));
    millis = 4999;
    await _tap(t, find.text('重置'));
    millis = 5000;
    await _tap(t, find.text('确认重置'));
    expect(c.state.status, CountdownStatus.completed);
    expect(c.remainingMs, 0);
    expect(find.text('时间到'), findsOneWidget);
    expect(completed, 1);
    await _tap(t, find.text('重置'));
    expect(find.text('确认重置'), findsNothing);
    expect(c.state.status, CountdownStatus.idle);
    expect(completed, 1);
  });

  testWidgets('刚开始无进度直接重置，不弹确认框', (t) async {
    final c = CountdownController(autoTick: false, now: () => 0)..start();
    addTearDown(c.dispose);
    await t.pumpWidget(_panel(CountdownView(controller: c)));
    await _tap(t, find.text('重置'));
    expect(find.text('确认重置'), findsNothing);
    expect(c.state.status, CountdownStatus.idle);
  });
  testWidgets('胶囊在 200% 文字下容纳最长读数，载入中禁用计时按钮但可展开', (t) async {
    _viewport(t, 360, 100, dpr: 1.5, scale: 2);
    var expanded = 0;
    final c = CountdownController(autoTick: false, now: () => 0)
      ..setDuration(86399000);
    addTearDown(c.dispose);
    Widget capsule(bool ready) => _panel(TimerCapsule(
          countdown: c,
          onExpand: () => expanded++,
          controlsEnabled: ready,
        ));
    await t.pumpWidget(capsule(false));
    expect(t.takeException(), isNull);
    expect(find.text('23:59:59'), findsOneWidget);
    await t.tap(find.byTooltip('继续'));
    await t.pump();
    expect(c.state.status, CountdownStatus.idle);
    await t.tap(find.byTooltip('展开'));
    expect(expanded, 1);
    await t.pumpWidget(capsule(true));
    await t.tap(find.byTooltip('继续'));
    await t.pump();
    expect(c.state.status, CountdownStatus.running);
    await t.pumpWidget(capsule(false));
    await t.tap(find.byTooltip('暂停'));
    await t.pump();
    expect(c.state.status, CountdownStatus.running);
    await t.pumpWidget(const SizedBox.shrink());
  });
}
