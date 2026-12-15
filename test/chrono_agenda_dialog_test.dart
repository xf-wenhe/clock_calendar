import 'dart:io';

import 'package:clock_calendar_app/agenda/agenda.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const dialog = Key('chrono-agenda-dialog');
const title = Key('agenda-title');
const save = Key('agenda-save');
const note = Key('agenda-note');
const day = Key('agenda-date');
const search = Key('agenda-search');
final dec31 = DateTime(2026, 12, 31, 10, 35);
final jan1 = DateTime(2027);

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> launch(WidgetTester tester, AgendaController controller,
    {DateTime? date,
    DateTime Function()? now,
    double scale = 1,
    ThemeData? theme}) async {
  await tester.pumpWidget(MaterialApp(
    theme: theme ?? GlassTheme.light,
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: Scaffold(
      body: Builder(builder: (context) {
        return TextButton(
          onPressed: () => showAgendaDialog(context,
              controller: controller,
              initialDate: date ?? dec31,
              now: now ?? () => dec31),
          child: const Text('打开'),
        );
      }),
    ),
  ));
  await tap(tester, find.text('打开'));
  expect(find.byKey(dialog), findsOneWidget);
}

void main() {
  late AgendaController store;
  setUp(() => store = AgendaController.memory());
  tearDown(() => store.dispose());

  testWidgets('默认聚焦；回车新增、当日计数、完成后可恢复、确认后才删除', (tester) async {
    await launch(tester, store);
    expect(find.text('这天还没有安排'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(title)).focusNode!.hasFocus,
        isTrue);
    await tester.enterText(find.byKey(title), '  取外套  ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(store.countFor(dec31), 1);
    expect(find.text('取外套'), findsOneWidget);
    expect(find.textContaining('已完成 0/1'), findsOneWidget);
    await tap(tester, find.byType(Checkbox));
    expect(store.pendingFor(dec31), 0);
    expect(find.textContaining('已完成 1/1'), findsOneWidget);
    await tap(tester, find.byType(Checkbox));
    expect(store.pendingFor(dec31), 1);
    await tap(tester, find.byTooltip('删除日程'));
    expect(find.text('删除这条日程？'), findsOneWidget);
    await tap(tester, find.text('取消'));
    expect(store.countFor(dec31), 1);
    await tap(tester, find.byTooltip('删除日程'));
    await tap(tester, find.text('删除'));
    expect(store.countFor(dec31), 0);
    await tap(tester, find.byTooltip('关闭日程'));
    expect(find.byKey(dialog), findsNothing);
  });

  testWidgets('跨年不丢草稿；备注折叠仍保存，改期保留完成状态，拒绝不合法日期', (tester) async {
    await launch(tester, store);
    await tap(tester, find.byKey(save));
    expect(find.text('请输入日程标题。'), findsOneWidget);
    await tester.enterText(find.byKey(title), '订酒店');
    await tap(tester, find.byTooltip('展开备注'));
    await tester.enterText(find.byKey(note), '靠近地铁\n含早餐');
    await tap(tester, find.byTooltip('收起备注'));
    await tap(tester, find.text('明天'));
    expect(find.textContaining('1月1日'), findsOneWidget);
    await tap(tester, find.byKey(save));
    expect(store.countFor(jan1), 1);
    expect(store.entries.single.note, '靠近地铁\n含早餐');
    await tap(tester, find.byType(Checkbox));
    await tap(tester, find.byTooltip('编辑日程'));
    await tester.enterText(find.byKey(title), '退房');
    await tester.enterText(find.byKey(day), '2027-02-29');
    await tap(tester, find.byKey(save));
    expect(find.textContaining('日期格式'), findsOneWidget);
    expect(store.entries.single.title, '订酒店');
    await tester.enterText(find.byKey(day), '2028-02-29');
    await tester.enterText(find.byKey(note), '12:00 之前');
    await tap(tester, find.byKey(save));
    final entry = store.entries.single;
    expect(entry.title, '退房');
    expect(entry.note, '12:00 之前');
    expect(entry.done, isTrue);
    expect(entry.date, DateTime(2028, 2, 29));
    expect(find.textContaining('2月29日'), findsOneWidget);
    await tap(tester, find.text('今天'));
    expect(find.textContaining('12月31日'), findsOneWidget);
    expect(find.text('退房'), findsNothing);
  });

  testWidgets('搜索所有日期支持标题、备注和日期；已完成显式包含；可返回指定日期', (tester) async {
    await store.add(DateTime(2026, 12, 30), '寄给阿姨');
    await store.add(dec31, '设计稿', note: 'Final Review');
    await store.add(jan1, '交稿');
    await store.toggle(store.entries.first.id);
    await launch(tester, store);
    await tap(tester, find.text('全部待办'));
    expect(find.text('寄给阿姨'), findsOneWidget);
    expect(find.text('交稿'), findsNothing);
    await tester.enterText(find.byKey(search), 'review');
    await tester.pumpAndSettle();
    expect(find.text('寄给阿姨'), findsNothing);
    expect(find.text('设计稿'), findsOneWidget);
    await tester.enterText(find.byKey(search), '寄给');
    await tester.pumpAndSettle();
    expect(find.text('寄给阿姨'), findsOneWidget);
    await tester.enterText(find.byKey(search), '2027-01');
    await tester.pumpAndSettle();
    expect(find.text('没有找到匹配的日程'), findsOneWidget);
    await tap(tester, find.text('包含已完成'));
    expect(find.text('交稿'), findsOneWidget);
    await tap(tester, find.textContaining('2027-01-01'));
    expect(find.byKey(search), findsNothing);
    expect(find.text('交稿'), findsOneWidget);
    await tap(tester, find.byTooltip('前一天'));
    expect(find.text('设计稿'), findsOneWidget);
    await tap(tester, find.byTooltip('后一天'));
    expect(find.text('交稿'), findsOneWidget);
  });

  testWidgets('Ctrl+F 查找所有日期，并能再次聚焦及全选检索词', (tester) async {
    Future<void> shortcut() async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await store.add(jan1, '跨年');
    await launch(tester, store);
    await shortcut();
    expect(tester.widget<TextField>(find.byKey(search)).focusNode!.hasFocus,
        isTrue);
    await tester.enterText(find.byKey(search), '跨年');
    await shortcut();
    final field = tester.widget<TextField>(find.byKey(search)).controller!;
    expect(field.selection.textInside(field.text), '跨年');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(title), findsOneWidget);
  });

  testWidgets('键盘 Esc 和外侧点按保护草稿，取消后焦点恢复；Ctrl+Enter 不重复提交', (tester) async {
    await launch(tester, store);
    await tester.enterText(find.byKey(title), '跨年计划');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的内容？'), findsOneWidget);
    await tap(tester, find.text('取消'));
    expect(
        tester.widget<TextField>(find.byKey(title)).controller!.text, '跨年计划');
    await tap(tester, find.byTooltip('展开备注'));
    await tester.enterText(find.byKey(note), '文字草稿');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(store.entries.single.title, '跨年计划');
    expect(store.entries.single.note, '文字草稿');
    await tester.enterText(find.byKey(title), '需要放弃');
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.text('放弃未保存的内容？'), findsOneWidget);
    await tap(tester, find.text('放弃'));
    expect(find.byKey(dialog), findsNothing);
    expect(store.entries.length, 1);
  });

  testWidgets('进入编辑前提醒未提交的标题，编辑取消不会修改原记录', (tester) async {
    await store.add(dec31, '当日安排');
    await launch(tester, store);
    await tester.enterText(find.byKey(title), '新内容');
    await tap(tester, find.byTooltip('编辑日程'));
    await tap(tester, find.text('取消'));
    expect(tester.widget<TextField>(find.byKey(title)).controller!.text, '新内容');
    await tap(tester, find.byTooltip('编辑日程'));
    await tap(tester, find.text('放弃'));
    expect(find.byKey(day), findsOneWidget);
    await tester.enterText(find.byKey(title), '修改之前');
    await tap(tester, find.byTooltip('返回日程'));
    await tap(tester, find.text('放弃'));
    expect(find.byKey(day), findsNothing);
    expect(store.entries.single.title, '当日安排');
  });

  testWidgets('日程窗口跨午夜保留明确选中的日期，今天/明天按实际点击时刻判断', (tester) async {
    var now = dec31;
    await launch(tester, store, now: () => now);
    await tester.enterText(find.byKey(title), '新年');
    now = jan1;
    await tap(tester, find.text('今天'));
    expect(find.textContaining('1月1日'), findsOneWidget);
    await tap(tester, find.byKey(save));
    expect(store.countFor(jan1), 1);
    await tap(tester, find.text('明天'));
    expect(find.textContaining('1月2日'), findsOneWidget);
    expect(store.countFor(dec31), 0);
  });

  testWidgets('临近输入上限时显示剩余容量，过长标题不会保存不可回读的文本', (tester) async {
    await launch(tester, store);
    await tester.enterText(find.byKey(title), '早');
    await tester.pump();
    expect(find.text('1 / 120'), findsNothing);
    await tester.enterText(find.byKey(title), '在' * 121);
    await tester.pumpAndSettle();
    expect(find.text('120 / 120'), findsOneWidget);
    await tap(tester, find.byKey(save));
    expect(store.entries.single.title, '在' * 120);
  });

  testWidgets('中文输入法仍组字时不提交，结束组字后保存一次', (tester) async {
    await launch(tester, store);
    await tester.showKeyboard(find.byKey(title));
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'ji',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    ));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(store.entries, isEmpty);
    await tester.showKeyboard(find.byKey(title));
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '计划',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange.collapsed(2),
    ));
    await tap(tester, find.byKey(save));
    expect(store.entries.single.title, '计划');
  });

  testWidgets('编辑期间记录另有变动时，不覆盖原记录，保留草稿可另存', (tester) async {
    await store.add(dec31, '原记录');
    final id = store.entries.single.id;
    await launch(tester, store);
    await tap(tester, find.byTooltip('编辑日程'));
    await tester.enterText(find.byKey(title), '我的修改');
    await store.update(id, jan1, '别处的修改', note: '另一个窗口');
    await tester.pumpAndSettle();
    expect(find.textContaining('原记录已变更'), findsOneWidget);
    await tap(tester, find.text('另存'));
    expect(store.entriesFor(jan1).single.title, '别处的修改');
    expect(store.entriesFor(jan1).single.note, '另一个窗口');
    expect(store.entriesFor(dec31).single.title, '我的修改');
    expect(store.entriesFor(dec31).single.id, isNot(id));
  });

  testWidgets('跨天编辑取消返回原检索页面；长备注可展开收回', (tester) async {
    final detail = '甲\n乙\n丙\n丁\n${'设置说明' * 15}';
    await store.add(dec31, '长备注', note: detail);
    await launch(tester, store);
    expect(find.text(detail), findsNothing);
    await tap(tester, find.text('展开全文'));
    expect(find.text(detail), findsOneWidget);
    await tap(tester, find.text('收起全文'));
    await tap(tester, find.text('全部待办'));
    await tester.enterText(find.byKey(search), '丁');
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('编辑日程'));
    await tap(tester, find.text('明天'));
    await tap(tester, find.byTooltip('返回日程'));
    await tap(tester, find.text('放弃'));
    expect(tester.widget<TextField>(find.byKey(search)).controller!.text, '丁');
    expect(store.entries.single.note, detail);
    expect(store.countFor(jan1), 0);
  });

  testWidgets('真实临时文件并行写入：冲突后重读、另存，重开两处修改都在', (tester) async {
    final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('chrono_agenda_race_')))!;
    final file = File('${dir.path}/agenda.json');
    final first = AgendaController(file);
    final second = AgendaController(file);
    // Let the host process disk operations while the widget tree uses fake
    // time. Blind pumpAndSettle would never wait for host file events.
    Future<void> completeWrite() async {
      await tester.pump();
      final busy = find.byType(LinearProgressIndicator);
      for (var i = 0; i < 400 && busy.evaluate().isNotEmpty; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(busy, findsNothing);
      await tester.pumpAndSettle();
    }

    try {
      await tester.runAsync(() async {
        await first.add(dec31, '原始');
        await second.load();
      });
      await launch(tester, first);
      await tap(tester, find.byTooltip('编辑日程'));
      await tester.enterText(find.byKey(title), '我的输入');
      await tester.runAsync(() async {
        await second.update(second.entries.single.id, jan1, '另一处修改',
            note: '另一条备注');
      });

      await tester.tap(find.byKey(save));
      await completeWrite();
      expect(first.readOnly, isTrue);
      expect(find.text('重新加载'), findsOneWidget);
      expect(
          tester.widget<TextField>(find.byKey(title)).controller!.text, '我的输入');
      await tester.tap(find.text('重新加载'));
      await completeWrite();
      expect(first.readOnly, isFalse);
      expect(find.text('另存'), findsOneWidget);
      await tester.tap(find.byKey(save));
      await completeWrite();
      await tap(tester, find.byTooltip('关闭日程'));
      await tester.runAsync(second.reload);
      expect(second.entriesFor(dec31).single.title, '我的输入');
      expect(second.entriesFor(jan1).single.title, '另一处修改');
      expect(second.entriesFor(jan1).single.note, '另一条备注');
    } finally {
      first.dispose();
      second.dispose();
      await tester.runAsync(() => dir.delete(recursive: true));
    }
  });

  testWidgets('未知版本不可编辑，原文保留并能清楚看到重试入口', (tester) async {
    final dir = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('chrono_agenda_gui_')))!;
    final file = File('${dir.path}/agenda.json');
    final disk = AgendaController(file);
    const raw = '{"version":9,"entries":[]}';
    try {
      await tester.runAsync(() async {
        await file.writeAsString(raw);
        await disk.load();
      });
      await launch(tester, disk);
      expect(find.textContaining('日程版本不兼容'), findsOneWidget);
      expect(find.byKey(save), findsNothing);
      expect(find.text('重新加载'), findsOneWidget);
      await tap(tester, find.byTooltip('关闭日程'));
      expect(await tester.runAsync(file.readAsString), raw);
    } finally {
      disk.dispose();
      await tester.runAsync(() => dir.delete(recursive: true));
    }
  });

  for (final params in <(double, double, double, double)>[
    (1120, 760, 1, 1),
    (450, 372, 1.25, 1.2),
    (380, 280, 1.5, 1.45),
    (260, 260, 1.25, 1.4),
    (260, 180, 1.25, 2.0),
    (360, 100, 1.25, 1.0),
  ]) {
    testWidgets('深色 / 小窗 / 缩放及长标题无溢出 $params', (tester) async {
      tester.view.physicalSize =
          Size(params.$1 * params.$3, params.$2 * params.$3);
      tester.view.devicePixelRatio = params.$3;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await store.add(dec31, '完整内容' * 30, note: 'abcdef ' * 70);
      await launch(tester, store,
          theme: ThemeData.dark(useMaterial3: true), scale: params.$4);
      expect(tester.takeException(), isNull);
      await tap(tester, find.byTooltip('展开备注'));
      await tester.enterText(find.byKey(note), '一行\n两行\n三行\n四行');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView), const Offset(0, -430));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
