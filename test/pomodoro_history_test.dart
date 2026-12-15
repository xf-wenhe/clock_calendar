import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:clock_calendar_app/pomodoro/app_clock.dart';
import 'package:clock_calendar_app/pomodoro/pomodoro_controller.dart';
import 'package:clock_calendar_app/pomodoro/pomodoro_history.dart';
import 'package:clock_calendar_app/pomodoro/pomodoro_phase.dart';
import 'package:clock_calendar_app/pomodoro/settings_state.dart';
import 'package:clock_calendar_app/services/countdown_store.dart';

void main() {
  const minutes = Duration(minutes: 1);
  const auto = SettingsState(
      workDurationMinutes: 1,
      shortBreakDurationMinutes: 1,
      longBreakDurationMinutes: 1,
      autoStartBreaks: true,
      autoStartPomodoros: true);
  late TestClock elapsed, wall;
  late PomodoroController c;
  late List<Map<String, Object?>> writes;
  late int alerts;

  PomodoroController create() {
    final result = PomodoroController(
        clock: elapsed,
        wallClock: wall,
        autoTick: false,
        onChanged: writes.add,
        onCompleted: () => alerts++);
    addTearDown(result.dispose);
    return result;
  }

  void gap(Duration duration) {
    elapsed.advance(duration);
    wall.advance(duration);
  }

  // A continuous foreground timer supplies periodic samples. Leave the last
  // sample to the action being tested (tick/pause/select/clear/etc.).
  void advance(Duration duration) {
    while (c.state.isRunning && duration > minutes) {
      gap(minutes);
      c.tick();
      duration -= minutes;
    }
    gap(duration);
  }

  setUp(() {
    elapsed = TestClock(DateTime.utc(2000));
    wall = TestClock(DateTime(2026, 12, 31, 23, 58, 30));
    writes = [];
    alerts = 0;
    c = create();
  });

  test('跨年连续轮转按完成时刻分日，每个到期阶段一份一致快照和提醒', () {
    c.configure(auto, dailyGoal: 3);
    c.start();
    writes.clear();
    advance(minutes * 6);
    c.tick();
    expect(writes, hasLength(6));
    expect(alerts, 6);
    expect(c.state.totalCompletedPomodoros, 3);
    final yesterday = DateTime.utc(2026, 12, 31);
    expect(c.today, DateTime.utc(2027));
    expect(c.focusDay(yesterday).count, 1);
    expect(c.focusDay(yesterday).duration, minutes);
    expect(c.focusEntries(yesterday).single.timeLabel, '23:59');
    expect(c.focusDay(c.today).count, 2);
    expect(c.focusDay(c.today).duration, minutes * 2);
    expect(c.focusEntries(c.today).map((e) => e.timeLabel), ['00:03', '00:01']);
    c.tick();
    c.pause();
    c.reset();
    expect(c.focusDay(c.today).count, 2);
    final r = create()..restore(writes[5]);
    expect(r.dailyGoal, 3);
    expect(r.state.isPaused, isTrue);
    expect(r.state.totalCompletedPomodoros, 3);
    expect(r.focusDay(yesterday).count, 1);
    expect(r.focusDay(r.today).count, 2);
    r.start();
    r.tick();
    expect(r.focusDay(r.today).count, 2);
  });

  test('休眠 30 天补算 21600 次轮转，保留阶段和循环但不补记专注历史', () {
    wall.setTime(DateTime(2026, 1, 1));
    c.configure(auto);
    c.start();
    writes.clear();
    gap(const Duration(days: 30));
    c.tick();
    expect(c.state.totalCompletedPomodoros, 21600);
    expect(c.state.phase, PomodoroPhase.work);
    expect(writes, hasLength(1));
    expect(alerts, 1);
    expect(c.hasFocusRecords, isFalse);
    final r = create()..restore(jsonDecode(jsonEncode(writes.single)));
    expect(r.hasFocusRecords, isFalse);
    expect(r.state.isPaused, isTrue);
    expect(r.state.totalCompletedPomodoros, 21600);
    // The next phase starts exactly at wake-up and is fully observable.
    gap(minutes);
    c.tick();
    expect(c.focusDay(c.today).count, 1);
    expect(c.focusDay(c.today).duration, minutes);
  });

  test('休眠跨入已经开始的新阶段也不补记，之后正常阶段恢复记录', () {
    c.configure(auto);
    c.start();
    gap(const Duration(minutes: 2, seconds: 1));
    c.tick();
    expect(c.state.phase, PomodoroPhase.work);
    expect(c.state.remainingDuration.inSeconds, 59);
    expect(c.hasFocusRecords, isFalse);
    gap(const Duration(seconds: 59));
    c.tick();
    expect(c.hasFocusRecords, isFalse);
    gap(const Duration(seconds: 45));
    c.tick();
    gap(const Duration(seconds: 30));
    c.tick();
    gap(const Duration(seconds: 45));
    c.tick();
    expect(c.state.totalCompletedPomodoros, 3);
    expect(c.focusDay(c.today).count, 1);
    expect(c.focusEntries(c.today).single.timeLabel, '00:03');
  });

  test('61 秒未观察的工作段暂停和重启仍不计，主动暂停与重置不污染下一次', () {
    const cfg = SettingsState(workDurationMinutes: 2);
    c.configure(cfg);
    c.start();
    gap(const Duration(seconds: 61));
    c.pause();
    expect(c.state.remainingDuration.inSeconds, 59);
    final r = create()..restore(c.snapshot());
    gap(const Duration(days: 1));
    r.start();
    gap(const Duration(seconds: 59));
    r.tick();
    expect(r.hasFocusRecords, isFalse);
    r.skipBreak();
    r.start();
    gap(const Duration(seconds: 61));
    r.tick();
    r.reset();
    r.start();
    gap(minutes);
    r.pause();
    gap(const Duration(days: 2));
    r.start();
    gap(minutes);
    r.tick();
    expect(r.focusDay(r.today).count, 1);
    expect(r.focusDay(r.today).duration, minutes * 2);
  });

  test('不漏掉正常浮动跨午夜结束的专注，但过 60 秒 1 毫秒不计', () {
    c.configure(const SettingsState(workDurationMinutes: 1));
    wall.setTime(DateTime(2026, 12, 31, 23, 58, 59));
    c.start();
    gap(const Duration(seconds: 32));
    c.tick();
    gap(const Duration(seconds: 31));
    c.tick();
    expect(c.focusDay(c.today).count, 0);
    expect(
        c.focusEntries(DateTime.utc(2026, 12, 31)).single.timeLabel, '23:59');
    c.skipBreak();
    c.start();
    gap(minutes + const Duration(milliseconds: 1));
    c.tick();
    expect(c.state.totalCompletedPomodoros, 2);
    expect(c.focusDay(c.today).count, 0);
    expect(c.focusDay(DateTime.utc(2026, 12, 31)).count, 1);
  });

  test('未完成、重置、暂停和休息不计入，调整设置不改正在进行一轮的时长', () {
    c.start();
    advance(minutes);
    c.pause();
    c.reset();
    expect(c.hasFocusRecords, isFalse);
    c.start();
    advance(minutes * 5);
    c.pause();
    advance(const Duration(days: 1));
    c.configure(const SettingsState(workDurationMinutes: 15));
    c.start();
    advance(minutes * 20);
    c.tick();
    expect(c.focusDay(c.today).duration, minutes * 25);
    expect(c.state.phase, PomodoroPhase.shortBreak);
    c.skipBreak();
    expect(c.state.phase, PomodoroPhase.work);
    expect(c.state.totalDuration, minutes * 15);
    c.start();
    c.skipBreak();
    expect(c.state.phase, PomodoroPhase.work);
    advance(minutes * 15);
    c.tick();
    c.start();
    advance(minutes * 5);
    c.tick();
    expect(c.focusDay(c.today).count, 2);
    expect(c.focusDay(c.today).duration, minutes * 40);
    expect(c.state.totalCompletedPomodoros, 2);
  });

  test('本机时钟变化不影响剩余时长；空闲过午夜刷新今日摘要而不写入任务', () {
    c.start();
    wall.setTime(DateTime(2026, 12, 1, 18));
    c.tick();
    expect(c.state.formattedTime, '25:00');
    advance(minutes * 25);
    c.tick();
    expect(c.focusEntries(c.today).single.timeLabel, '18:25');
    writes.clear();
    var notifications = 0;
    c.addListener(() => notifications++);
    advance(const Duration(days: 1));
    c.tick();
    c.tick();
    expect(notifications, 1);
    expect(c.focusDay(c.today).count, 0);
    expect(writes, isEmpty);
  });

  test('任务快启不覆盖正在专注的阶段；结算后换任务不会改写记录', () {
    c.addTask('审批');
    c.addTask('检查');
    final a = c.tasks.first.id, b = c.tasks.last.id;
    c.setTaskCompleted(b, true);
    c.startTask(b);
    expect(c.state.isInitial, isTrue);
    c.setTaskCompleted(b, false);
    writes.clear();
    c.startTask(a);
    expect(writes, hasLength(1));
    c.startTask(b);
    expect(c.state.currentTaskName, '审批');
    advance(minutes * 25);
    // Manual selection races with the delayed periodic timer.
    c.selectTask(b);
    expect(c.state.currentTaskName, '检查');
    expect(c.focusEntries(c.today).single.taskId, a);
    c.startTask(b);
    expect(c.state.isInitial, isTrue);
    c.deleteTask(a);
    expect(jsonEncode(c.snapshot()['focusHistoryV1']), isNot(contains('审批')));
    expect(c.focusDay(c.today).duration, minutes * 25);
  });

  test('过期的自动休息不会跳过新一轮，跨年自动生成的日记录不会在重启时反复记入', () {
    c.configure(auto);
    c.start();
    advance(minutes);
    c.tick();
    expect(c.state.phase, PomodoroPhase.shortBreak);
    advance(minutes);
    c.skipBreak();
    expect(c.state.isRunning, isTrue);
    expect(c.state.phase, PomodoroPhase.work);
    expect(c.state.completedPomodorosInCycle, 1);
    final r = create()..restore(c.snapshot());
    r.start();
    advance(minutes);
    r.tick();
    expect(r.focusDay(DateTime.utc(2026, 12, 31)).count, 1);
    expect(r.focusDay(DateTime.utc(2027)).count, 1);
    expect(r.state.totalCompletedPomodoros, 2);
  });

  test('经过临时 JSON 真正落盘和多次重启，历史、目标与暂停状态一致', () async {
    final dir = await Directory.systemTemp.createTemp('chrono-focus-');
    addTearDown(() => dir.delete(recursive: true));
    final store = CountdownStore(File('${dir.path}/pomodoro.json'));
    c.configure(auto, dailyGoal: 5);
    c.start();
    advance(const Duration(minutes: 2, seconds: 10));
    c.tick();
    for (final entry in writes) {
      store.save(entry);
    }
    await store.flush();
    final saved = await store.load();
    final r = create()..restore(saved!);
    expect(r.dailyGoal, 5);
    expect(r.state.remainingDuration.inSeconds, 50);
    expect(r.state.isPaused, isTrue);
    gap(const Duration(hours: 24));
    r.tick();
    expect(r.focusDay(r.today).count, 0);
    expect(r.focusDay(DateTime.utc(2026, 12, 31)).count, 1);
    r.start();
    advance(const Duration(seconds: 50));
    r.tick();
    store.save(r.snapshot());
    await store.flush();
    final again = create()..restore((await store.load())!);
    expect(again.state.totalCompletedPomodoros, 2);
    expect(again.focusDay(again.today).count, 1);
    expect(again.focusEntries(again.today).single.timeLabel, '00:01');
    expect(again.focusDay(DateTime.utc(2026, 12, 31)).count, 1);
  });

  test('回拨后重启新建任务，不得把已删除任务的记录指给新任务', () {
    final created = wall.now();
    c.addTask('昨天的任务');
    final oldId = c.tasks.single.id;
    c.startTask(oldId);
    advance(minutes * 25);
    c.tick();
    final completed = c.today;
    c.deleteTask(oldId);
    wall.setTime(created);
    final r = create()..restore(c.snapshot());
    r.addTask('新的任务');
    expect(r.tasks.single.id, isNot(oldId));
    expect(r.focusEntries(completed).single.taskId, oldId);
    expect(jsonEncode(r.snapshot()), isNot(contains('昨天的任务')));
  });

  test('调整间隔时只结算到期阶段；暂停至零再恢复不会重复计入', () {
    c.configure(auto);
    c.start();
    advance(minutes);
    c.configure(const SettingsState(), recordsFocus: false);
    expect(c.focusDay(c.today).count, 1);
    expect(c.state.phase, PomodoroPhase.shortBreak);
    final oldState = c.snapshot();
    final state = oldState['state'] as Map;
    state['remaining'] = 0;
    final r = create()..restore(oldState);
    expect(r.state.isPaused, isTrue);
    r.start();
    r.tick();
    r.tick();
    expect(r.state.phase, PomodoroPhase.work);
    expect(r.state.totalCompletedPomodoros, 1);
    expect(r.focusDay(r.today).count, 1);
    expect(r.recordsFocus, isFalse);
  });

  test('旧版累计值不伪装为今天的历史，损坏的可选明细不污染计时', () {
    c.configure(auto);
    c.start();
    advance(minutes * 3);
    c.tick();
    final old = c.snapshot()..remove('focusHistoryV1');
    final r = create()..restore(old);
    expect(r.hasFocusRecords, isFalse);
    expect(r.state.totalCompletedPomodoros, 2);
    final saved = jsonDecode(jsonEncode(c.snapshot())) as Map<String, dynamic>;
    final records = saved['focusHistoryV1'] as Map;
    final days = records['days'] as List;
    final recent = records['recent'] as List;
    final first = days.first as Map;
    days.insert(0, {...first, 'date': 20260230});
    days.insert(0, {...first, 'ms': -1});
    days.insert(0, {...first, 'count': 3});
    days.add(first);
    recent.insert(0, {...recent.first as Map, 'minute': -1});
    recent.insert(0, {...recent.first as Map, 'minute': 0, 'ms': 200000000});
    recent.add(recent.last);
    r.restore(saved);
    expect(r.state.isPaused, isTrue);
    expect(r.focusDay(r.today).count, 1);
    expect(r.focusEntries(r.today), hasLength(1));
    r.restore({...old, 'focusHistoryV1': 'bad'});
    expect(r.hasFocusRecords, isFalse);
    expect(r.state.totalCompletedPomodoros, 2);
  });

  test('明细和滚动天数分开限额，历史可停记、可清除，不清空循环或任务', () {
    c.configure(auto);
    c.addTask('阅读');
    wall.setTime(DateTime(2026, 10, 1, 8));
    c.start();
    advance(minutes * 120);
    c.tick();
    expect(c.focusDay(c.today).count, 60);
    expect(c.focusDay(c.today).duration.inMinutes, 60);
    expect(c.focusEntries(c.today), hasLength(PomodoroHistory.detailLimit));
    for (var d = 0; d < 30; d++) {
      wall.advance(const Duration(days: 1));
      advance(minutes * 2);
      c.tick();
    }
    expect(c.focusDay(DateTime.utc(2026, 10, 1)).count, 0);
    expect((c.snapshot()['focusHistoryV1'] as Map)['days'] as List,
        hasLength(PomodoroHistory.dayLimit));
    c.configure(auto, recordsFocus: false);
    final count = c.focusDay(c.today).count;
    advance(minutes * 2);
    c.tick();
    expect(c.focusDay(c.today).count, count);
    c.clearFocusRecords();
    final r = create()..restore(c.snapshot());
    expect(r.hasFocusRecords, isFalse);
    expect(r.recordsFocus, isFalse);
    expect(r.tasks.single.title, '阅读');
    expect(r.state.totalCompletedPomodoros, 91);
    expect(r.dailyGoal, PomodoroHistory.defaultGoal);
    expect(() => r.configure(auto, dailyGoal: -1), throwsArgumentError);
  });
}
