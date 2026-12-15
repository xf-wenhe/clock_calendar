import 'dart:async';

import 'package:clock_calendar_app/pomodoro/pomodoro_phase.dart';
import 'package:clock_calendar_app/services/tray_timer_status.dart';
import 'package:clock_calendar_app/timing/countdown_core.dart';
import 'package:clock_calendar_app/timing/stopwatch_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const idle = TrayTimerSnapshot.idleText;
  const running = TrayTimerSnapshot(
      countdown: CountdownStatus.running, countdownMs: 125000);
  const paused =
      TrayTimerSnapshot(countdown: CountdownStatus.paused, countdownMs: 125000);
  const blank = TrayTimerSnapshot();
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('无计时或已结束显示默认提示，正计时向下、倒计时向上取秒', () {
    expect(blank.text, idle);
    expect(const TrayTimerSnapshot(countdown: CountdownStatus.completed).text,
        idle);
    expect(
        const TrayTimerSnapshot(
                countdown: CountdownStatus.running,
                countdownMs: 1,
                focusRunning: true,
                focusMs: 60001,
                stopwatch: StopwatchStatus.running,
                elapsedMs: 999)
            .text,
        'CHRONO · 倒计时 00:01；专注 01:01；秒表 00:00');
    expect(
        const TrayTimerSnapshot(
                countdown: CountdownStatus.running,
                countdownMs: 3599999,
                stopwatch: StopwatchStatus.running,
                elapsedMs: 360100999)
            .text,
        'CHRONO · 倒计时 1:00:00；秒表 100:01:40');
  });

  test('先运行再暂停，三路并存与长短休息无任务字段，长时长不溢出系统提示', () {
    expect(
        const TrayTimerSnapshot(
                countdown: CountdownStatus.paused,
                countdownMs: 250000,
                focusRunning: true,
                focusMs: 300000,
                phase: PomodoroPhase.shortBreak,
                stopwatch: StopwatchStatus.running,
                elapsedMs: 62345)
            .text,
        'CHRONO · 短休息 05:00；秒表 01:02；倒计时 04:10（暂停）');
    const longest = TrayTimerSnapshot(
        countdown: CountdownStatus.paused,
        countdownMs: 86399000,
        focusPaused: true,
        focusMs: 86400000,
        phase: PomodoroPhase.longBreak,
        stopwatch: StopwatchStatus.paused,
        elapsedMs: 0x7FFFFFFFFFFFFFFF);
    expect(
        longest.text
            .startsWith('CHRONO · 倒计时 23:59:59（暂停）；长休息 1440:00（暂停）；秒表 '),
        true);
    expect(longest.text.length < 80, true);
    expect(longest.text.contains('\n'), false);
  });

  test('静态初始化不重复，真实开始、暂停、继续、结束和休息转换立即刷新', () async {
    var snapshot = blank;
    final tips = <String>[];
    var reads = 0;
    final status = TrayTimerStatus(
        read: () {
          reads++;
          return snapshot;
        },
        write: (text) async => tips.add(text),
        nowMs: () => 0,
        autoTick: false);
    status.refresh();
    expect(reads, 0);
    status.setReady(true, initialText: idle);
    expect(tips.isEmpty, true);
    for (final next in [
      running,
      paused,
      running,
      blank,
      const TrayTimerSnapshot(focusRunning: true, focusMs: 1500000),
      const TrayTimerSnapshot(
          focusRunning: true, phase: PomodoroPhase.shortBreak, focusMs: 300000),
      const TrayTimerSnapshot(
          focusRunning: true, phase: PomodoroPhase.longBreak, focusMs: 1200000),
      const TrayTimerSnapshot(
          focusPaused: true, phase: PomodoroPhase.longBreak, focusMs: 1199000),
      blank
    ]) {
      snapshot = next;
      status.refresh();
      await settle();
      expect(tips.last, next.text);
      for (var i = 0; i < 30; i++) {
        status.refresh();
      }
    }
    expect(tips.length, 9);
    status.dispose();
  });

  test('正常 5 秒、最后一分钟 1 秒；旧时基回拨只保留剩余延迟，休眠前跳不追帧', () async {
    var now = 100000;
    var remaining = 68000;
    final tips = <String>[];
    final status = TrayTimerStatus(
        read: () => TrayTimerSnapshot(
            countdown: CountdownStatus.running, countdownMs: remaining),
        write: (text) async => tips.add(text),
        nowMs: () => now,
        autoTick: false)
      ..setReady(true);
    Future<void> sample(int t, int ms) async {
      now = t;
      remaining = ms;
      status.refresh();
      await settle();
    }

    await sample(103000, 65000);
    await sample(10, 65000);
    await sample(2009, 63001);
    expect(tips.length, 1);
    await sample(2010, 63000);
    expect(tips.last, 'CHRONO · 倒计时 01:03');
    await sample(5009, 60001);
    expect(tips.length, 2);
    await sample(5010, 60000);
    await sample(6009, 59001);
    expect(tips.length, 3);
    await sample(6010, 59000);
    expect(tips.last, 'CHRONO · 倒计时 00:59');
    await sample(999999999, 1000);
    expect(tips.length, 5);
    expect(tips.last, 'CHRONO · 倒计时 00:01');
    await sample(1000000999, 1000);
    expect(tips.length, 5);
    status.dispose();
  });

  test('写入未返回的 1000 次状态变化只留最新值；已成功 A、在途 B、再回 A', () async {
    final tips = <String>[];
    var snapshot = running;
    final hold = Completer<void>();
    final status = TrayTimerStatus(
        read: () => snapshot,
        write: (text) async {
          tips.add(text);
          if (tips.length == 2) await hold.future;
        },
        nowMs: () => 0,
        autoTick: false)
      ..setReady(true);
    await settle();
    snapshot = paused;
    status.refresh();
    for (var i = 0; i < 1000; i++) {
      snapshot = i.isEven ? blank : running;
      status.refresh();
    }
    expect(tips.length, 2);
    hold.complete();
    await settle();
    expect(tips.join('|'), '${running.text}|${paused.text}|${running.text}');
    status.dispose();
  });

  test('在途 A 后 B 被 A 覆盖，迟到回执不能重复 A', () async {
    final hold = Completer<void>();
    final tips = <String>[];
    var snapshot = running;
    final status = TrayTimerStatus(
        read: () => snapshot,
        write: (text) {
          tips.add(text);
          return hold.future;
        },
        nowMs: () => 0,
        autoTick: false)
      ..setReady(true);
    snapshot = blank;
    status.refresh();
    snapshot = running;
    status.refresh();
    hold.complete();
    await settle();
    expect(tips.single, running.text);
    status.dispose();
  });

  test('失去托盘后旧失败不污染新一代；当前失败必须等显式 ready 才恢复', () async {
    var snapshot = running;
    final hold = Completer<void>();
    final tips = <String>[];
    var broken = false;
    final status = TrayTimerStatus(
        read: () => snapshot,
        write: (text) async {
          tips.add(text);
          if (tips.length == 1) await hold.future;
          if (broken) throw StateError('simulated unavailable');
        },
        nowMs: () => 0,
        autoTick: false)
      ..setReady(true);
    status.setReady(false);
    snapshot = paused;
    status.refresh();
    status.setReady(true);
    hold.completeError(StateError('old tray disappeared'));
    await settle();
    expect(status.ready, true);
    expect(tips.last, paused.text);
    broken = true;
    snapshot = blank;
    status.refresh();
    await settle();
    expect(status.ready, false);
    for (var i = 0; i < 1000; i++) {
      status.refresh();
    }
    expect(tips.length, 3);
    broken = false;
    status.setReady(true);
    await settle();
    expect(tips.length, 4);
    expect(tips.last, idle);
    status.dispose();
  });

  test('关闭丢弃候发和迟到成功，重复关闭和恢复均无效', () async {
    var snapshot = running;
    final hold = Completer<void>();
    final tips = <String>[];
    final status = TrayTimerStatus(
        read: () => snapshot,
        write: (text) {
          tips.add(text);
          return hold.future;
        },
        nowMs: () => 0,
        autoTick: false)
      ..setReady(true);
    snapshot = paused;
    status.refresh();
    status
      ..dispose()
      ..dispose()
      ..setReady(true)
      ..refresh();
    hold.complete();
    await settle();
    expect(status.ready, false);
    expect(tips.single, running.text);
  });

  test('三路并行每 20ms 推一次事件，专注进入最后一分钟才提频，不逐事件调用', () async {
    var now = 0;
    final writes = <int>[];
    final status = TrayTimerStatus(
        read: () => TrayTimerSnapshot(
              countdown: CountdownStatus.running,
              countdownMs: 180000 - now,
              focusRunning: now < 120000,
              focusMs: 120000 - now,
              stopwatch: StopwatchStatus.running,
              elapsedMs: now,
            ),
        write: (_) async => writes.add(now),
        nowMs: () => now,
        autoTick: false)
      ..setReady(true);
    for (now = 20; now <= 120000; now += 20) {
      status.refresh();
      await Future<void>.value();
    }
    expect(writes.length, 73);
    for (var i = 0; i < writes.length; i++) {
      expect(writes[i], i <= 12 ? i * 5000 : 60000 + (i - 12) * 1000);
    }
    status.dispose();
  });

  testWidgets('只为运行计时保留单个唤醒，暂停、掉线、关闭不再采样', (t) async {
    var now = 0;
    var active = true;
    var reads = 0;
    final tips = <String>[];
    final status = TrayTimerStatus(
        read: () {
          reads++;
          return TrayTimerSnapshot(
            stopwatch:
                active ? StopwatchStatus.running : StopwatchStatus.paused,
            elapsedMs: now,
          );
        },
        write: (text) async => tips.add(text),
        nowMs: () => now)
      ..setReady(true);
    Future<void> advance(int ms) async {
      now += ms;
      await t.pump(Duration(milliseconds: ms));
    }

    await advance(4999);
    expect(reads, 1);
    await advance(1);
    expect(reads, 2);
    expect(tips.last, 'CHRONO · 秒表 00:05');
    active = false;
    status.refresh();
    await advance(900000);
    expect(reads, 3);
    active = true;
    status.refresh();
    status.setReady(false);
    await advance(60000);
    expect(reads, 4);
    status.setReady(true);
    status.dispose();
    await advance(60000);
    expect(reads, 5);
  });
}
