import 'dart:async';
import 'dart:math';

import 'package:clock_calendar_app/services/reminder_queue.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const alarm = ReminderKind.alarm;
  const countdown = ReminderKind.countdown;
  const focus = ReminderKind.pomodoro;

  test('同时到达先闹钟；重复唤醒不复制闹钟；新队头独立领取', () {
    final q = ReminderQueue()
      ..add(countdown)
      ..add(alarm)
      ..add(focus);
    final first = q.current!;
    expect(first.kind, alarm);
    q.add(alarm);
    expect(q.current, first);
    expect(q.claimSound(first), true);
    expect(q.claimSound(first), false);
    expect(q.complete(first), true);
    q.add(alarm); // AlarmController reports another head.
    final second = q.current!;
    expect(second.kind, alarm);
    expect(q.complete(first), false);
    expect(q.claimSound(second), true);
    expect(q.complete(second), true);
    expect(q.current!.kind, countdown);
    expect(q.complete(q.current!), true);
    expect(q.current!.kind, focus);
    expect(q.complete(q.current!), true);
    expect(q.hasPending, false);
  });

  test('闹钟换面板时旧按钮立即失效，普通提示恢复不重响，也不丢次数', () {
    final q = ReminderQueue()..add(focus);
    final ordinary = q.current!;
    expect(q.claimSound(ordinary), true);
    q
      ..add(alarm)
      ..add(focus);
    expect(q.isCurrent(ordinary), false);
    expect(q.complete(ordinary), false);
    final ringing = q.current!;
    expect(ringing.kind, alarm);
    expect(q.claimSound(ringing), true);
    expect(q.complete(ringing), true);
    final resumed = q.current!;
    expect(resumed.kind, focus);
    expect(resumed.count, 2);
    expect(q.claimSound(resumed), false);
    expect(q.complete(ordinary), false);
    expect(q.complete(resumed), true);
    expect(q.current, null);
  });

  test('同类提示只消费面板上实际显示的数量，不饿死其他类别', () {
    final q = ReminderQueue()
      ..add(focus)
      ..add(focus);
    final two = q.current!;
    expect(two.count, 2);
    expect(q.claimSound(two), true);
    q
      ..add(countdown)
      ..add(focus)
      ..add(focus)
      ..add(focus);
    expect(q.current, two);
    expect(q.complete(two), true);
    expect(q.complete(two), false);
    expect(q.current!.kind, countdown);
    q.complete(q.current!);
    final rest = q.current!;
    expect(rest.kind, focus);
    expect(rest.count, 3);
    expect(q.claimSound(rest), true);
    expect(q.complete(rest), true);
    expect(q.hasPending, false);
  });

  test('让出前台给未提交草稿：先不生成票据，恢复后按类别汇总', () {
    final q = ReminderQueue()..suspend();
    for (var i = 0; i < 20000; i++) {
      q.add(focus);
    }
    q.add(countdown);
    expect(q.hasPending, true);
    expect(q.current, null);
    q.resume();
    final summary = q.current!;
    expect(summary.kind, focus);
    expect(summary.count, 20000);
    expect(q.complete(summary), true);
    expect(q.current!.kind, countdown);
  });

  test('异步等窗口或停声期间被抢占，旧任务不能再启动声音', () async {
    final q = ReminderQueue()..add(countdown);
    final regular = q.current!;
    final gate = Completer<void>();
    final stalePlay = gate.future.then((_) => q.claimSound(regular));
    q.add(alarm);
    gate.complete();
    expect(await stalePlay, false);
    expect(q.complete(regular), false);
    expect(q.claimSound(q.current!), true);
    q.complete(q.current!);
    expect(q.claimSound(q.current!), true);
  });

  test('退出失败反复返回：重启循环铃而不重播普通消息，过期和外部票无效', () {
    final q = ReminderQueue()..add(countdown);
    final ordinary = q.current!;
    expect(q.claimSound(ordinary), true);
    q.add(alarm);
    for (var i = 0; i < 3; i++) {
      final current = q.current!;
      expect(q.claimSound(current), true);
      q
        ..suspend()
        ..suspend();
      expect(q.current, null);
      expect(q.complete(current), false);
      q
        ..resume()
        ..resume();
      expect(q.current!.kind, alarm);
      expect(q.claimSound(current), false);
      expect(q.complete(current), false);
    }
    final foreign = ReminderQueue()..add(alarm);
    expect(q.complete(foreign.current!), false);
    expect(q.complete(q.current!), true);
    expect(q.claimSound(q.current!), false);
    expect(q.complete(ordinary), false);
    expect(q.complete(q.current!), true);
    expect(q.hasPending, false);
  });

  test('关闭后晚到的完成事件、声音回调和恢复都不能重新激活队列', () async {
    final q = ReminderQueue()..add(alarm);
    final pending = q.current!;
    final late = Future.microtask(() => q.claimSound(pending));
    q
      ..dispose()
      ..dispose()
      ..resume()
      ..add(focus)
      ..add(alarm);
    expect(await late, false);
    expect(q.complete(pending), false);
    expect(q.current, null);
    expect(q.hasPending, false);
  });

  test('固定种子交错 10000 步：普通消息总量与唯一闹钟头守恒', () {
    final q = ReminderQueue();
    final random = Random(907);
    final outstanding = {alarm: 0, countdown: 0, focus: 0};
    var suspended = false;
    void accept(ReminderTicket ticket) {
      expect(q.complete(ticket), true);
      outstanding[ticket.kind] = outstanding[ticket.kind]! - ticket.count;
      expect(outstanding[ticket.kind]! >= 0, true);
      expect(q.complete(ticket), false);
    }

    for (var i = 0; i < 10000; i++) {
      final n = random.nextInt(7);
      if (n < 3) {
        final kind = [alarm, countdown, focus][n];
        q.add(kind);
        outstanding[kind] = kind == alarm ? 1 : outstanding[kind]! + 1;
      } else if (n == 3) {
        q.suspend();
        suspended = true;
      } else if (n == 4) {
        q.resume();
        suspended = false;
      } else {
        final ticket = q.current;
        if (ticket != null) accept(ticket);
      }
      final pending = outstanding.values.any((n) => n > 0);
      expect(q.hasPending, pending);
      expect(q.current == null, suspended || !pending);
      if (!suspended && outstanding[alarm] == 1) expect(q.current!.kind, alarm);
    }
    q.resume();
    while (q.hasPending) {
      accept(q.current!);
    }
    expect(outstanding.values.every((n) => n == 0), true);
  });
}
