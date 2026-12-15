import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:clock_calendar_app/pomodoro/app_clock.dart';
import 'package:clock_calendar_app/pomodoro/pomodoro_controller.dart';
import 'package:clock_calendar_app/pomodoro/settings_state.dart';
import 'package:clock_calendar_app/pomodoro/task_hive.dart';

void main() {
  test('只有新增、改名、勾选、删除发出一次不可变任务快照，计时和恢复不触发', () {
    final clock = TestClock(DateTime(2026, 12, 14, 9));
    final writes = <List<PomodoroTask>>[];
    final backups = <Map<String, Object?>>[];
    final c = PomodoroController(
        clock: clock,
        autoTick: false,
        onChanged: backups.add,
        onTasksChanged: writes.add);
    addTearDown(c.dispose);
    c.addTask('  ');
    c.deleteTask('missing');
    expect(writes, isEmpty);
    c.addTask('草稿');
    final id = c.tasks.single.id;
    c.addTask('审核');
    c.renameTask(id, '草稿');
    c.renameTask(id, '  ');
    c.renameTask(id, '定稿');
    c.renameTask(id, ' 定稿 ');
    c.setTaskCompleted(id, false);
    c.setTaskCompleted(id, true);
    c.setTaskCompleted(id, true);
    c.setTaskCompleted(id, false);
    expect(writes, hasLength(5));
    expect(writes.first.single.title, '草稿');
    expect(() => writes.first.clear(), throwsUnsupportedError);
    expect(writes[2].first.title, '定稿');
    expect(writes[3].first.completed, isTrue);
    expect(writes[4].first.completed, isFalse);
    writes.clear();
    c.configure(const SettingsState(workDurationMinutes: 1), dailyGoal: 2);
    c.selectTask(id);
    c.start();
    backups.clear();
    for (var tick = 0; tick < 60; tick++) {
      clock.advance(const Duration(seconds: 1));
      c.tick();
    }
    expect(c.focusDay(c.today).count, 1);
    expect(backups, hasLength(60));
    expect(backups.last['tasks'] as List, hasLength(2));
    c.skipBreak();
    c.startTask(id);
    c.pause();
    c.reset();
    c.clearFocusRecords();
    c.configure(const SettingsState(), recordsFocus: false);
    expect(writes, isEmpty);
    final backup = c.snapshot();
    backups.clear();
    c.restore(backup);
    c.replaceTasksFromHive(c.tasks, selectedId: id);
    expect(writes, isEmpty);
    expect(backups, isEmpty);
    c.deleteTask(id);
    c.deleteTask(id);
    c.deleteTask(c.tasks.single.id);
    expect(writes, hasLength(2));
    expect(writes.first.single.title, '审核');
    expect(writes.last, isEmpty);
    expect(backups.last['tasks'], isEmpty);
  });

  test('快捷新增并启动是单个原子动作，运行和暂停时拒绝覆盖', () {
    final clock = TestClock(DateTime(2026, 12, 14, 9));
    final writes = <List<PomodoroTask>>[];
    final backups = <Map<String, Object?>>[];
    final c = PomodoroController(
        clock: clock,
        autoTick: false,
        onChanged: backups.add,
        onTasksChanged: writes.add);
    addTearDown(c.dispose);
    c.addTask('  快速整理  ', andStart: true);
    final id = writes.single.single.id;
    expect(backups.single['selected'], id);
    expect((backups.single['state'] as Map)['running'], isTrue);
    c.addTask('不可抢占', andStart: true);
    expect(backups, hasLength(1));
    c.pause();
    c.addTask('保留暂停', andStart: true);
    expect(c.tasks.single.title, '快速整理');
    expect(c.state.isPaused, isTrue);
    expect(writes, hasLength(1));
    expect(backups, hasLength(2));
  });

  test('没有可用 Hive 时仍可通过 JSON 快照恢复最新任务和当前计时', () async {
    final dir = await Directory.systemTemp.createTemp('chrono-hive-unopened-');
    addTearDown(() => dir.delete(recursive: true));
    final store = TaskHiveStore(dir.path);
    final clock = TestClock(DateTime.utc(2026, 1, 1));
    final backups = <Map<String, Object?>>[];
    final c = PomodoroController(
        clock: clock,
        autoTick: false,
        onChanged: backups.add,
        onTasksChanged: store.saveTasks);
    addTearDown(c.dispose);
    c.addTask('草稿');
    c.renameTask(c.tasks.single.id, '阅读');
    c.startTask(c.tasks.single.id);
    clock.advance(const Duration(minutes: 1));
    c.tick();
    await store.flush();
    final r = PomodoroController(clock: clock, autoTick: false);
    addTearDown(r.dispose);
    r.restore(backups.last);
    expect(r.tasks.single.title, '阅读');
    expect(r.state.isPaused, true);
    expect(r.state.remainingDuration, const Duration(minutes: 24));
    expect(r.selectedTaskId, r.tasks.single.id);
    expect(dir.listSync(), isEmpty);
  });

  test('连续快照只落盘有差异的任务，排队增删按顺序恢复', () async {
    final dir = await Directory.systemTemp.createTemp('chrono-hive-delta-');
    final store = TaskHiveStore(dir.path);
    addTearDown(() async {
      await store.close();
      if (dir.existsSync()) await dir.delete(recursive: true);
    });
    await store.open();
    final changes = <String>[];
    final db = Hive.box<HivePomodoroTask>('pomodoro_tasks_v1');
    final observer = db.watch().listen((event) {
      changes.add(event.key.toString() + (event.deleted ? ':delete' : ':save'));
    });
    addTearDown(observer.cancel);
    PomodoroTask entry(String id,
            {bool done = false, String? title, int day = 1}) =>
        PomodoroTask(
            id: id,
            title: title ?? id,
            completed: done,
            createdAt: DateTime(2026, 1, day));
    final base = [entry('a'), entry('b')];
    store.saveTasks(base);
    for (var tick = 0; tick < 60; tick++) {
      // Guard the store itself against callers submitting equivalent objects.
      store.saveTasks([entry('a'), entry('b')]);
    }
    store.saveTasks([entry('a', title: '校稿'), entry('b')]);
    store.saveTasks([entry('a', title: '校稿', done: true), entry('b')]);
    store.saveTasks([entry('a', title: '校稿', done: true), entry('b', day: 2)]);
    store.saveTasks([entry('b', day: 2)]);
    store.saveTasks([entry('b', day: 2), entry('a')]);
    await store.flush();
    await Future<void>.delayed(Duration.zero);
    expect(changes, [
      'a:save',
      'b:save',
      'a:save',
      'a:save',
      'b:save',
      'a:delete',
      'a:save'
    ]);
    await observer.cancel();
    await store.close();
    await store.open();
    expect(store.loadTasks().length, 2);
    final restored = store.loadTasks().firstWhere((t) => t.id == 'a');
    expect(restored.completed, false);
    expect(restored.title, 'a');
    expect(store.loadTasks().firstWhere((t) => t.id == 'b').createdAt,
        DateTime(2026, 1, 2));
  });
}
