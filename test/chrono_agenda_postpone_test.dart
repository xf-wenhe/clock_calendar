import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock_calendar_app/agenda/agenda.dart';
import 'package:clock_calendar_app/theme/glass_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final _day = DateTime(2026, 12, 31);
final _next = DateTime(2027);
final _other = DateTime(2026, 12, 20);
const _action = ValueKey('agenda-postpone');
const _preview = ValueKey('agenda-postpone-preview');
const _confirm = ValueKey('agenda-postpone-confirm');
const _undo = ValueKey('agenda-undo-postpone');
const _title = ValueKey('agenda-title');

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, AgendaController store,
    {DateTime? day, double scale = 1, Key? capture}) async {
  await tester.pumpWidget(MaterialApp(
    debugShowCheckedModeBanner: false,
    scrollBehavior: const MaterialScrollBehavior().copyWith(scrollbars: false),
    theme: GlassTheme.light.copyWith(platform: TargetPlatform.windows),
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: RepaintBoundary(key: capture, child: child!),
    ),
    home: Material(
      child: Builder(
        builder: (context) => TextButton(
          onPressed: () => showAgendaDialog(context,
              controller: store, initialDate: day ?? _day, now: () => _other),
          child: const Text('打开'),
        ),
      ),
    ),
  ));
  await _tap(tester, find.text('打开'));
}

Future<Directory> _fixture() async {
  final parent = await Directory('build').create(recursive: true);
  return parent.createTemp('qa_agenda_postpone_');
}

void main() {
  late AgendaController store;
  setUp(() => store = AgendaController.memory());
  tearDown(() => store.dispose());

  test('按选中的年月日顺延，覆盖闰日和跨年；空日、已全部完成、日期上界不提供预览', () async {
    expect(store.previewPostpone(_day), isNull);
    await store.load();
    expect(store.previewPostpone(_day), isNull);
    final leap = DateTime.utc(2028, 2, 28, 23, 59);
    await store.add(leap, '同步');
    final proposal = store.previewPostpone(leap)!;
    expect(proposal.source, DateTime(2028, 2, 28));
    expect(proposal.target, DateTime(2028, 2, 29));
    expect(() => proposal.pending.clear(), throwsUnsupportedError);
    expect(store.canUndoPostpone(proposal), isFalse);
    expect(await store.postpone(proposal), isTrue);
    expect(await store.postpone(proposal), isFalse);
    expect(store.entries.single.date, DateTime(2028, 2, 29));
    expect(await store.undoPostpone(proposal), isTrue);
    expect(await store.undoPostpone(proposal), isFalse);
    expect(await store.postpone(proposal), isFalse);
    await store.toggle(store.entries.single.id);
    expect(store.previewPostpone(leap), isNull);
    await store.add(DateTime(9999, 12, 31), '上界');
    expect(store.previewPostpone(DateTime(9999, 12, 31)), isNull);
  });

  test('原位只改日期，次日同名项、原顺序、旧字段空白、完成项保留；一代备份且只能在同会话撤销', () async {
    final dir = await _fixture();
    final file = File('${dir.path}/agenda.json');
    final disk = AgendaController(file);
    final other = AgendaController(file);
    addTearDown(() async {
      disk.dispose();
      other.dispose();
      await dir.delete(recursive: true);
    });
    final backup = File('${file.path}.bak');
    final rows = [
      for (final id in ['A', 'B', 'C', 'D', 'E', 'F'])
        {
          'id': id,
          'date': AgendaEntry.dayKey(['B', 'E'].contains(id) ? _next : _day),
          'title': ' 同名 ',
          'note': '  $id\r\n😺\t  ',
          'done': ['C', 'E'].contains(id),
        },
    ];
    final before = jsonEncode({'version': 1, 'entries': rows});
    await file.writeAsString(before);
    await disk.load();
    var signals = 0;
    disk.addListener(() => signals++);
    final plan = disk.previewPostpone(_day)!;
    expect(plan.existingCount, 2);
    expect(plan.pending.map((e) => e.id), ['A', 'D', 'F']);
    expect(await file.readAsString(), before);
    expect(await backup.exists(), isFalse);
    expect(await disk.postpone(plan), isTrue);
    expect(signals, 1);
    expect(disk.countFor(_day), 1);
    expect(disk.pendingFor(_day), 0);
    expect(disk.pendingFor(_next), 4);
    final moved = await file.readAsString();
    expect(jsonDecode(moved)['entries'], [
      for (final row in rows)
        if (['A', 'D', 'F'].contains(row['id']))
          {...row, 'date': '2027-01-01'}
        else
          row,
    ]);
    expect(await backup.readAsString(), before);
    await other.load();
    expect(other.canUndoPostpone(plan), isFalse);
    expect(await other.undoPostpone(plan), isFalse);
    expect(await file.readAsString(), moved);
    expect(await disk.undoPostpone(plan), isTrue);
    expect(signals, 2);
    expect(await backup.readAsString(), moved);
    expect(await file.readAsString(), before);
    final newer = disk.previewPostpone(_day)!;
    expect(await disk.postpone(newer), isTrue);
    await disk.reload();
    expect(disk.canUndoPostpone(newer), isFalse);
  });

  test('顺延与撤销在同一写队列内复核；预览期间源或目标变化全部拒绝，旁日新增不受影响', () async {
    await store.add(_day, '甲');
    await store.add(_day, '乙');
    final original = store.entries.last;
    for (final change in <Future<bool> Function()>[
      () => store.toggle(original.id),
      () => store.update(original.id, _day, '修改', note: '勾选仍在'),
      () => store.add(_day, '丙'),
      () => store.add(_next, '次日新增'),
    ]) {
      final plan = store.previewPostpone(_day)!;
      expect(
          await Future.wait([change(), store.postpone(plan)]), [true, false]);
      expect(store.message, contains('重新预览'));
      expect(store.entriesFor(_day).firstWhere((e) => e.title == '乙').done,
          isFalse);
    }
    final plan = store.previewPostpone(_day)!;
    expect(await Future.wait([store.add(_other, '旁日'), store.postpone(plan)]),
        [true, true]);
    expect(store.entriesFor(_next).map((e) => e.title), ['次日新增', '丙', '乙']);
    await store.add(_next, '事后添');
    await store.add(_day, '当前写');
    expect(await store.undoPostpone(plan), isTrue);
    expect(store.entriesFor(_next).map((e) => e.title), ['事后添', '次日新增']);
    expect(store.entriesFor(_day).map((e) => e.title), ['当前写', '丙', '乙', '修改']);
    expect(store.entriesFor(_other).single.title, '旁日');
  });

  test('关闭时已经入队的撤销仍能完成，关闭后不接受新操作', () async {
    final dir = await _fixture();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/agenda.json');
    final closing = AgendaController(file);
    await closing.add(_day, '排队写入');
    final plan = closing.previewPostpone(_day)!;
    expect(await closing.postpone(plan), isTrue);
    var notifications = 0;
    closing.addListener(() => notifications++);
    final undo = closing.undoPostpone(plan);
    closing.dispose();
    await closing.flush();
    expect(await undo, isTrue);
    expect(notifications, 0);
    expect(closing.canUndoPostpone(plan), isFalse);
    expect(await closing.postpone(plan), isFalse);
    final reopened = AgendaController(file);
    addTearDown(reopened.dispose);
    await reopened.load();
    expect(reopened.entries.single.date, _day);
  });

  for (final op in ['勾选', '改后复原', '删除', '改期']) {
    test('撤销时一条已$op，拒绝全批且保留该操作', () async {
      await store.add(_day, '甲');
      await store.add(_day, '乙');
      final id = store.entries.first.id;
      final plan = store.previewPostpone(_day)!;
      expect(await store.postpone(plan), isTrue);
      expect(store.canUndoPostpone(plan), isTrue);
      if (op == '改后复原') {
        await store.update(id, _next, '新', note: '临时');
      }
      final change = switch (op) {
        '勾选' => store.toggle(id),
        '改后复原' => store.update(id, _next, '乙', note: ''),
        '删除' => store.delete(id),
        _ => store.update(id, _other, '改期', note: ''),
      };
      expect(
          await Future.wait([change, store.undoPostpone(plan)]), [true, false]);
      expect(store.canUndoPostpone(plan), isFalse);
      expect(store.entriesFor(_day), isEmpty);
      expect(store.entriesFor(_next).last.title, '甲');
      expect(store.message, contains('无法撤销'));
    });
  }

  test('顺延后另一窗口编辑，旧窗口撤销不能覆盖真实磁盘', () async {
    final dir = await _fixture();
    final file = File('${dir.path}/agenda.json');
    final backup = File('${file.path}.bak');
    final a = AgendaController(file);
    final b = AgendaController(file);
    try {
      expect(await a.add(_day, '原标题', note: '原说明'), isTrue);
      final receipt = a.previewPostpone(_day)!;
      expect(await a.postpone(receipt), isTrue);
      await b.load();
      final moved = b.entriesFor(_next).single;
      expect(await b.update(moved.id, _next, '另一窗改动', note: '另一窗说明'), isTrue);
      final externalMain = await file.readAsBytes();
      final externalBackup = await backup.readAsBytes();

      // The request is still apparently valid in A's in-memory snapshot.
      expect(a.canUndoPostpone(receipt), isTrue);
      expect(await a.undoPostpone(receipt), isFalse);
      expect(a.readOnly, isTrue);
      expect(await file.readAsBytes(), externalMain);
      expect(await backup.readAsBytes(), externalBackup);
      await a.reload();
      expect(a.entriesFor(_day), isEmpty);
      expect(a.entriesFor(_next).single.title, '另一窗改动');
      expect(a.entriesFor(_next).single.note, '另一窗说明');
      expect(a.canUndoPostpone(receipt), isFalse);
    } finally {
      a.dispose();
      b.dispose();
    }
  });

  testWidgets('极窄大字预览默认取消，Tab 到确认后 Enter 才落盘', (tester) async {
    tester.view.devicePixelRatio = 1.5;
    tester.view.physicalSize = const Size(390, 270);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await store.add(_day, '仅用于测试的次日事项');
    await _open(tester, store, scale: 2);
    await _tap(tester, find.byKey(_action));
    expect(find.byKey(_preview), findsOneWidget);
    expect(Focus.of(tester.element(find.text('取消'))).hasFocus, isTrue);
    expect(store.pendingFor(_day), 1);
    expect(store.pendingFor(_next), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    final confirmText =
        find.descendant(of: find.byKey(_confirm), matching: find.byType(Text));
    expect(confirmText, findsOneWidget);
    expect(Focus.of(tester.element(confirmText)).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(_preview), findsNothing);
    expect(store.pendingFor(_day), 0);
    expect(store.pendingFor(_next), 1);
    await tester.ensureVisible(find.byKey(_undo));
    await tester.pumpAndSettle();
    expect(find.byKey(_undo).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('外部写后顺延拒绝覆盖，读到未知字段仍只读', () async {
    final dir = await _fixture();
    final file = File('${dir.path}/agenda.json');
    final a = AgendaController(file);
    final b = AgendaController(file);
    try {
      await a.add(_day, '甲');
      await b.load();
      final plan = a.previewPostpone(_day)!;
      await b.add(_next, '另一窗口');
      final external = await file.readAsString();
      expect(await a.postpone(plan), isFalse);
      expect(a.readOnly, isTrue);
      expect(a.entries.single.title, '甲');
      expect(await file.readAsString(), external);
      final data = jsonDecode(external);
      data['entries'].first['external'] = true;
      final raw = jsonEncode(data);
      await file.writeAsString(raw);
      await a.reload();
      expect(a.readOnly, isTrue);
      expect(a.previewPostpone(_day), isNull);
      expect(await a.postpone(plan), isFalse);
      expect(await file.readAsString(), raw);
    } finally {
      a.dispose();
      b.dispose();
      await dir.delete(recursive: true);
    }
  });

  testWidgets('预览按明确选中的日期，默认焦点取消，保留草稿/完成项并能撤销', (tester) async {
    await store.add(_next, '原有');
    await store.add(_day, '已完成');
    await store.toggle(store.entries.first.id);
    await store.add(_day, '买花', note: '向日葵');
    await store.add(_day, '取快递');
    await _open(tester, store);
    await tester.enterText(find.byKey(_title), '输入中');
    await _tap(tester, find.byKey(_action));
    expect(find.text('顺延 2 项至次日？'), findsOneWidget);
    expect(find.text('2026-12-31 → 2027-01-01'), findsOneWidget);
    expect(find.textContaining('次日已有 1 项'), findsOneWidget);
    final modal = find.byKey(_preview);
    expect(find.descendant(of: modal, matching: find.text('1. 取快递')),
        findsOneWidget);
    expect(find.descendant(of: modal, matching: find.text('2. 买花')),
        findsOneWidget);
    expect(
        find.descendant(of: modal, matching: find.text('向日葵')), findsOneWidget);
    expect(store.pendingFor(_day), 2);
    expect(store.pendingFor(_next), 1);
    expect(Focus.of(tester.element(find.text('取消'))).hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(modal, findsNothing);
    expect(store.pendingFor(_day), 2);
    expect(Focus.of(tester.element(find.text('顺延未完成'))).hasFocus, isTrue);
    await _tap(tester, find.byKey(_action));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(modal, findsNothing);
    expect(store.pendingFor(_next), 1);
    await _tap(tester, find.byKey(_action));
    await tester.tapAt(const Offset(3, 3));
    await tester.pumpAndSettle();
    expect(modal, findsNothing);
    expect(store.pendingFor(_next), 1);
    await _tap(tester, find.byKey(_action));
    await _tap(tester, find.byKey(_confirm));
    expect(store.pendingFor(_next), 3);
    expect(store.entriesFor(_day).single.title, '已完成');
    expect(find.byKey(_action), findsNothing);
    expect(find.text('已顺延 2 项至 2027-01-01'), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(_title)).focusNode!.hasFocus,
        isTrue);
    expect(
        tester.widget<TextField>(find.byKey(_title)).controller!.text, '输入中');
    await _tap(tester, find.byKey(_undo));
    expect(store.pendingFor(_day), 2);
    expect(store.entriesFor(_next).single.title, '原有');
    expect(find.byKey(_undo), findsNothing);
    expect(
        tester.widget<TextField>(find.byKey(_title)).controller!.text, '输入中');
    expect(Focus.of(tester.element(find.text('顺延未完成'))).hasFocus, isTrue);
  });

  testWidgets('编辑、搜索和无次日场景不提供批量操作', (tester) async {
    final max = DateTime(9999, 12, 31);
    await store.add(max, '上界');
    await store.add(DateTime(9999, 12, 30), '前日');
    await _open(tester, store, day: max);
    expect(find.byKey(_action), findsNothing);
    await _tap(tester, find.byTooltip('前一天'));
    expect(find.byKey(_action), findsOneWidget);
    await _tap(tester, find.byTooltip('编辑日程'));
    expect(find.byKey(_action), findsNothing);
    await _tap(tester, find.byTooltip('返回日程'));
    await _tap(tester, find.text('全部待办'));
    expect(find.byKey(_action), findsNothing);
  });

  testWidgets('预览后另一条变动需要重新预览；已移动项被勾选后清掉撤销', (tester) async {
    await store.add(_day, '两处');
    final id = store.entries.first.id;
    await _open(tester, store);
    await _tap(tester, find.byKey(_action));
    await store.add(_next, '另一处');
    await _tap(tester, find.byKey(_confirm));
    expect(find.textContaining('重新预览'), findsOneWidget);
    expect(find.textContaining('已顺延'), findsNothing);
    expect(find.byKey(_undo), findsNothing);
    expect(store.entriesFor(_day).single.id, id);
    await _tap(tester, find.byKey(_action));
    await _tap(tester, find.byKey(_confirm));
    expect(find.byKey(_undo), findsOneWidget);
    await store.toggle(id);
    await tester.pumpAndSettle();
    expect(find.byKey(_undo), findsNothing);
    expect(store.entriesFor(_next).last.done, isTrue);
  });

  testWidgets('落盘失败不改日历也不展示成功，重试仅保存一次；撤销写失败可重试', (tester) async {
    final dir = (await tester.runAsync(_fixture))!;
    final file = File('${dir.path}/agenda.json');
    final disk = AgendaController(file);
    final blocker = Directory('${file.path}.lock');
    Future<void> block() async {
      await tester.runAsync(() async {
        await File(blocker.path).delete();
        await blocker.create();
      });
    }

    Future<void> save(Key key) async {
      await tester.tap(find.byKey(key));
      await tester.pump();
      for (var i = 0;
          i < 300 && find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
          i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)));
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.pumpAndSettle();
    }

    try {
      await tester.runAsync(() => disk.add(_day, '只提交一项'));
      final before = await tester.runAsync(file.readAsString);
      await block();
      await _open(tester, disk);
      await _tap(tester, find.byKey(_action));
      await save(_confirm);
      expect(find.textContaining('未保存'), findsOneWidget);
      expect(find.textContaining('已顺延'), findsNothing);
      expect(find.byKey(_undo), findsNothing);
      expect(disk.pendingFor(_day), 1);
      expect(await tester.runAsync(file.readAsString), before);
      await tester.runAsync(() => blocker.delete());
      await _tap(tester, find.byKey(_action));
      await save(_confirm);
      expect(find.byKey(_undo), findsOneWidget);
      expect(disk.pendingFor(_next), 1);
      final after = await tester.runAsync(file.readAsString);
      expect(after, isNot(before));
      await block();
      await save(_undo);
      expect(find.textContaining('未保存'), findsOneWidget);
      expect(disk.pendingFor(_next), 1);
      expect(await tester.runAsync(file.readAsString), after);
      await tester.runAsync(() => blocker.delete());
      await save(_undo);
      expect(find.byKey(_undo), findsNothing);
      expect(disk.pendingFor(_day), 1);
      expect(await tester.runAsync(file.readAsString), before);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      disk.dispose();
      await tester.runAsync(() => dir.delete(recursive: true));
    }
  });

  for (final size in [
    const Size(760, 406),
    const Size(380, 280),
    const Size(260, 180)
  ]) {
    testWidgets('两倍文字长内容预览可滚，取消与确认均可点 $size', (tester) async {
      tester.view.devicePixelRatio = 1.5;
      tester.view.physicalSize = size * 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await store.add(_day, '末项');
      await store.add(_day, '大字' * 60, note: '很长的多行文字\n' * 35);
      await _open(tester, store, scale: 2);
      await _tap(tester, find.byKey(_action));
      expect(tester.takeException(), isNull);
      final scroll = find.descendant(
          of: find.byKey(_preview), matching: find.byType(Scrollable));
      final position = tester.state<ScrollableState>(scroll.first).position;
      expect(position.maxScrollExtent, greaterThan(0));
      for (var i = 0; i < 6; i++) {
        position.jumpTo(position.maxScrollExtent);
        await tester.pumpAndSettle();
        if (find.text('2. 末项').evaluate().isNotEmpty) break;
      }
      expect(find.text('2. 末项'), findsOneWidget);
      expect(find.text('取消').hitTestable(), findsOneWidget);
      expect(find.byKey(_confirm).hitTestable(), findsOneWidget);
      await _tap(tester, find.byKey(_confirm));
      expect(store.pendingFor(_next), 2);
      expect(tester.takeException(), isNull);
      await _tap(tester, find.byKey(_undo));
      expect(store.pendingFor(_day), 2);
      expect(tester.takeException(), isNull);
    });
  }

  const capture = String.fromEnvironment('CHRONO_POSTPONE_PREVIEW');
  if (capture.isNotEmpty) {
    testWidgets('可选：项目字体离屏复核顺延预览和撤销', (tester) async {
      expect(RegExp(r'^[a-z0-9-]+$').hasMatch(capture), isTrue);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.runAsync(() async {
        for (final (family, path) in const [
          (GlassTheme.bodyFontFamily, 'assets/fonts/NotoSansSC-VF.ttf'),
          (
            'MaterialIcons',
            'build/unit_test_assets/fonts/MaterialIcons-Regular.otf'
          )
        ]) {
          final loader = FontLoader(family)
            ..addFont(
                File(path).readAsBytes().then((b) => ByteData.sublistView(b)));
          await loader.load();
        }
      });
      await store.add(_next, '回程车票');
      await store.add(_day, '取快递');
      await store.toggle(store.entries.first.id);
      await store.add(_day, '确认宠物寄养时间', note: '春节期间提前问清有没有空位。');
      await store.add(_day, '买一束向日葵');
      for (final (width, height, dpr, scale) in const [
        (580, 610, 1.0, 1.0),
        (380, 280, 1.5, 1.5)
      ]) {
        tester.view.physicalSize = Size(width * dpr, height * dpr);
        tester.view.devicePixelRatio = dpr;
        final root = GlobalKey();
        Future<void> snap(String phase) async {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final layer =
              tester.renderObject<RenderRepaintBoundary>(find.byKey(root));
          await tester.runAsync(() async {
            final image = await layer.toImage(pixelRatio: dpr);
            try {
              final bytes =
                  await image.toByteData(format: ui.ImageByteFormat.png);
              final file = File(
                  'build/qa-chrono-home/$capture-${width}x$height-$phase.png');
              await file.parent.create(recursive: true);
              await file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
            } finally {
              image.dispose();
            }
          });
        }

        await _open(tester, store, scale: scale, capture: root);
        await snap('day');
        await _tap(tester, find.byKey(_action));
        await snap('preview');
        await _tap(tester, find.byKey(_confirm));
        await snap('receipt');
        await _tap(tester, find.byKey(_undo));
        await tester.pumpWidget(const SizedBox.shrink());
      }
    });
  }
}
