import 'dart:convert';
import 'dart:io';

import 'package:clock_calendar_app/services/countdown_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late File primary;
  late File backup;
  late File guard;
  late CountdownStore store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('chrono_store_');
    primary = File('${root.path}/本地 状态/countdown.json');
    backup = File('${primary.path}.bak');
    guard = File('${primary.path}.lock');
    store = CountdownStore(primary);
  });

  tearDown(() async {
    await store.flush();
    await root.delete(recursive: true);
  });

  Future<void> raw(File file, String text) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(text, flush: true);
  }

  Future<void> save(int value) async {
    store.save({'value': value});
    await store.flush();
    expect(store.lastWriteIssue, isNull);
    expect(store.lastWritePersisted, isTrue);
  }

  Future<void> expectPair(int current, int previous) async {
    expect(jsonDecode(await primary.readAsString()), {'value': current});
    expect(jsonDecode(await backup.readAsString()), {'value': previous});
  }

  test('缺失或只有坏 JSON 时读取零写入；未提交的临时文件不是历史', () async {
    expect(await store.load(), isNull);
    expect(await primary.parent.exists(), isFalse);
    await raw(primary, '{"value":');
    await raw(backup, '[]');
    await raw(File('${primary.path}.tmp'), '{"value":1}');
    await raw(File('${primary.path}.next'), '{"value":2}');
    await raw(File('${backup.path}.next'), '{"value":3}');
    expect(await store.load(), isNull);
    expect(store.usedBackup, isFalse);
    expect(await primary.readAsString(), '{"value":');
    expect(await backup.readAsString(), '[]');
    expect(await guard.exists(), isFalse);
    expect(await primary.parent.list().length, 5);
    await save(4);
    await expectPair(4, 4);
    expect(await File('${primary.path}.next').exists(), isFalse);
    expect(await File('${backup.path}.next').exists(), isFalse);
    expect(await File('${primary.path}.tmp').readAsString(), '{"value":1}');
  });

  test('保留旧 JSON 原始结构与备份字节，无额外包装；空对象也是有效主档', () async {
    const legacy = '\ufeff{\r\n"unknown" : [null, true, "中文"], "version": 12 }';
    await raw(primary, legacy);
    final bytes = await primary.readAsBytes();
    await raw(backup, '{"value":2}');
    expect((await store.load())?['unknown'], [null, true, '中文']);
    expect(store.usedBackup, isFalse);
    store.save({});
    await store.flush();
    expect(await primary.readAsString(), '{}');
    expect(await backup.readAsBytes(), bytes);
    expect(await store.load(), isEmpty);
    expect(store.usedBackup, isFalse);
  });

  test('提交时固定嵌套数据；连写按序覆盖，重复保存不推进备份或修改时间', () async {
    final tasks = [
      {'title': '原任务', 'done': false}
    ];
    final snapshot = {
      'tasks': tasks,
      'history': {'count': 2}
    };
    store.save(snapshot);
    tasks[0]['title'] = '改变';
    await store.flush();
    expect((await store.load())?['tasks'][0]['title'], '原任务');
    store.save({'value': 1});
    store.save({'value': 2});
    await store.flush();
    await expectPair(2, 1);
    final old = DateTime(2020, 1, 1);
    await primary.setLastModified(old);
    await backup.setLastModified(old);
    final stamp = await primary.lastModified();
    final backupStamp = await backup.lastModified();
    await save(2);
    expect(await primary.lastModified(), stamp);
    expect(await backup.lastModified(), backupStamp);
    await expectPair(2, 1);
    expect(await primary.parent.list().length, 3);
  });

  test('不完整 JSON、无效 UTF-8、标量和缺失主档只读回退，后续保存不覆盖唯一有效备份', () async {
    const good = '{"settings":{"work":25},"tasks":[{"title":"答复"}]}';
    await raw(backup, good);
    for (final damage in <List<int>?>[
      [],
      [0xff, 0xfe, 0xa1],
      utf8.encode('{"settings":{"work":25},"tasks":['),
      utf8.encode('false'),
      utf8.encode('[]'),
      null,
    ]) {
      if (damage == null) {
        await primary.delete();
      } else {
        await primary.writeAsBytes(damage);
      }
      expect(await store.load(), jsonDecode(good));
      expect(store.usedBackup, isTrue);
      expect(await guard.exists(), isFalse);
      expect(await backup.readAsString(), good);
      if (damage != null) expect(await primary.readAsBytes(), damage);
    }
    await raw(primary, '{');
    await save(3);
    expect(await backup.readAsString(), good);
    expect(await store.load(), {'value': 3});
    expect(store.usedBackup, isFalse);
    await save(4);
    await expectPair(4, 3);
  });

  test('备份写入前失败不触碰主档；备份完成后主档暂存失败仍可重启', () async {
    await save(1);
    await save(2);
    // Inject failures at different atomic rename boundaries, without relying
    // on platform permission bits or simulating an actual machine power loss.
    final beforeBackup = await Directory('${backup.path}.next').create();
    store.save({'value': 3});
    await store.flush();
    expect(store.lastWriteIssue, CountdownWriteIssue.unavailable);
    expect(store.lastWritePersisted, isFalse);
    await expectPair(2, 1);
    await beforeBackup.delete();

    final beforePrimary = await Directory('${primary.path}.next').create();
    store.save({'value': 3});
    await store.flush();
    expect(store.lastWritePersisted, isFalse);
    await expectPair(2, 2);
    expect(await CountdownStore(primary).load(), {'value': 2});
    await beforePrimary.delete();
    await save(3);
    await expectPair(3, 2);
  });

  test('仅备份补写失败可与主档落盘区分；同值保存能修好损坏的备份', () async {
    final block =
        await Directory('${backup.path}.next').create(recursive: true);
    store.save({'value': 7});
    await store.flush();
    expect(store.lastWritePersisted, isTrue);
    expect(store.lastWriteIssue, CountdownWriteIssue.backupUnavailable);
    expect(await store.load(), {'value': 7});
    await block.delete();
    await raw(backup, 'junk');
    await primary.setLastModified(DateTime(2020, 2, 1));
    final stamp = await primary.lastModified();
    await save(7);
    expect(await primary.lastModified(), stamp);
    await expectPair(7, 7);
    await backup.delete();
    await save(7);
    await expectPair(7, 7);
  });

  test('不可序列化数据不写盘，不毒化后续队列；超限输入不替换有效文件', () async {
    await save(1);
    store.save({'value': double.nan});
    await store.flush();
    expect(store.lastWriteIssue, CountdownWriteIssue.invalidData);
    await store.retryLastFailedWrite();
    expect(store.lastWriteIssue, CountdownWriteIssue.invalidData);
    expect(store.lastWritePersisted, isFalse);
    await expectPair(1, 1);
    store.save({'text': 'x' * (16 * 1024 * 1024)});
    await store.flush();
    expect(store.lastWriteIssue, CountdownWriteIssue.tooLarge);
    await expectPair(1, 1);
    await save(2);
    await expectPair(2, 1);
  });

  test('超限主档回退但不覆盖；超限备份也不被重写', () async {
    await save(1);
    const length = 16 * 1024 * 1024 + 1;
    for (final target in [primary, backup]) {
      final handle = await target.open(mode: FileMode.append);
      try {
        await handle.truncate(length);
      } finally {
        await handle.close();
      }
      expect(await store.load(), {'value': 1});
      expect(store.usedBackup, target == primary);
      store.save({'value': 2});
      await store.flush();
      expect(store.lastWriteIssue, CountdownWriteIssue.tooLarge);
      expect(store.lastWritePersisted, isFalse);
      expect(await target.length(), length);
      await raw(target, '{"value":1}');
    }
    await save(2);
    await expectPair(2, 1);
  });

  test('多个实例含 Windows 大小写别名按同一路径串行；load 等待已排队写入', () async {
    final path = '${primary.parent.path}/./countdown.json';
    final other =
        CountdownStore(File(Platform.isWindows ? path.toUpperCase() : path));
    for (int i = 0; i < 20; i++) {
      (i.isEven ? store : other).save({'value': i});
    }
    expect(await CountdownStore(primary).load(), {'value': 19});
    await Future.wait([store.flush(), other.flush()]);
    expect(other.lastWriteIssue, isNull);
    expect(store.lastWriteIssue, isNull);
    await expectPair(19, 18);
    expect(await primary.parent.list().length, 3);
  });

  test('不同状态文件独立；锁路径非文件只让一个键失败，恢复后可重试', () async {
    final bad = await Directory(guard.path).create(recursive: true);
    final others = <CountdownStore>[
      for (final key in ['sound', 'window', 'alarms', 'pomodoro'])
        CountdownStore(File('${primary.parent.path}/$key.json')),
    ];
    store.save({'value': 1});
    for (final other in others) {
      other.save({'key': other.file.uri.pathSegments.last});
      other.save({'updated': true});
    }
    await Future.wait([store.flush(), ...others.map((other) => other.flush())]);
    expect(store.lastWriteIssue, CountdownWriteIssue.unavailable);
    expect(await primary.exists(), isFalse);
    for (final other in others) {
      expect(await other.load(), {'updated': true});
      final prior = File('${other.file.path}.bak');
      expect(jsonDecode(await prior.readAsString()),
          {'key': other.file.uri.pathSegments.last});
    }
    await bad.delete();
    await save(1);
  });

  test('临时锁冲突自动重试；长期锁冲突有限退出并报告，解绑后可保存', () async {
    await save(1);
    final handle = await guard.open(mode: FileMode.append);
    try {
      await handle.lock();
      store.save({'value': 2});
      await Future<void>.delayed(const Duration(milliseconds: 70));
      await expectPair(1, 1);
      await handle.unlock();
      await store.flush().timeout(const Duration(seconds: 5));
      expect(store.lastWriteIssue, isNull);
      await expectPair(2, 1);
      await handle.lock();
      store.save({'value': 3});
      await store.flush().timeout(const Duration(seconds: 5));
      expect(store.lastWriteIssue, CountdownWriteIssue.busy);
      expect(store.lastWritePersisted, isFalse);
      await expectPair(2, 1);
    } finally {
      await handle.close();
    }
    await store.retryLastFailedWrite();
    expect(store.lastWritePersisted, isTrue);
    expect(store.lastWriteIssue, isNull);
    await expectPair(3, 2);
  }, skip: !Platform.isWindows);

  test('Windows 读访问被拒绝时只能回退而不能用备份冒充可覆盖的坏主档', () async {
    await save(1);
    await save(2);
    final handle = await primary.open(mode: FileMode.append);
    try {
      await handle.lock();
      expect(await store.load(), {'value': 1});
      expect(store.usedBackup, isTrue);
      store.save({'value': 3});
      await store.flush();
      expect(store.lastWritePersisted, isFalse);
      expect(store.lastWriteIssue, CountdownWriteIssue.unavailable);
    } finally {
      await handle.close();
    }
    await expectPair(2, 1);
    await store.retryLastFailedWrite();
    expect(store.lastWritePersisted, isTrue);
    expect(store.lastWriteIssue, isNull);
    await expectPair(3, 2);
  }, skip: !Platform.isWindows);

  test('退出重试保留最后一次调用时的值，未尝试、重入和已成功时无副作用', () async {
    await store.retryLastFailedWrite();
    expect(store.lastWritePersisted, isNull);
    expect(await primary.parent.exists(), isFalse);
    final block =
        await Directory('${primary.path}.next').create(recursive: true);
    final payload = {'value': 2};
    store.save({'value': 1});
    store.save(payload);
    payload['value'] = 9;
    await store.flush();
    expect(store.lastWritePersisted, isFalse);
    expect(await primary.exists(), isFalse);
    await block.delete();
    await Future.wait(
        [store.retryLastFailedWrite(), store.retryLastFailedWrite()]);
    expect(store.lastWritePersisted, isTrue);
    expect(store.lastWriteIssue, isNull);
    await expectPair(2, 2);
    await save(3);
    await store.retryLastFailedWrite();
    await expectPair(3, 2);
  });

  test('已排队或已落盘的同路径较新写入取消旧请求重试', () async {
    await save(1);
    final block = await Directory('${primary.path}.next').create();
    store.save({'value': 2});
    await store.flush();
    expect(store.lastWritePersisted, isFalse);
    await block.delete();

    final stale = store.retryLastFailedWrite();
    store.save({'value': 3});
    await stale;
    await store.flush();
    await expectPair(3, 1);

    await block.create();
    store.save({'value': 4});
    await store.flush();
    await block.delete();
    final path = Platform.isWindows ? primary.path.toUpperCase() : primary.path;
    final other = CountdownStore(File(path));
    other.save({'value': 5});
    await other.flush();
    await store.retryLastFailedWrite();
    await expectPair(5, 3);
  });

  test('旧重试在等待锁时被下一次正常保存取代，不挤占最后有效备份', () async {
    await save(1);
    final block = await Directory('${primary.path}.next').create();
    store.save({'value': 2});
    await store.flush();
    await block.delete();
    final handle = await guard.open(mode: FileMode.append);
    late Future<void> retry;
    try {
      await handle.lock();
      retry = store.retryLastFailedWrite();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      store.save({'value': 3});
    } finally {
      await handle.close();
    }
    await retry;
    await store.flush();
    expect(store.lastWritePersisted, isTrue);
    await expectPair(3, 1);
  }, skip: !Platform.isWindows);

  test('失败后主档被外部修改，退出重试不会覆盖更新，即使长度不变', () async {
    await save(1);
    final block = await Directory('${primary.path}.next').create();
    store.save({'value': 2});
    await store.flush();
    await block.delete();
    await raw(primary, '{"value":8}');
    await store.retryLastFailedWrite();
    expect(store.lastWritePersisted, isFalse);
    await expectPair(8, 1);
    await save(9);
    await expectPair(9, 8);
  });

  test('逐秒计时与番茄钟检查点并发：只保留上一代，不因重复退出保存推进', () async {
    final focus = CountdownStore(File('${primary.parent.path}/pomodoro.json'));
    final history = List.generate(
        32, (i) => {'day': '2026-12-14', 'count': i, 'label': '工作计划'});
    final clock = Stopwatch()..start();
    const count = 24;
    for (int i = 1; i <= count; i++) {
      store.save({'value': i});
      focus.save({'phase': 'work', 'remaining': count - i, 'history': history});
      await Future.wait([store.flush(), focus.flush()]);
      expect(store.lastWritePersisted, isTrue);
      expect(focus.lastWritePersisted, isTrue);
    }
    clock.stop();
    await save(count);
    await expectPair(count, count - 1);
    expect((await focus.load())?['remaining'], 0);
    expect(
        jsonDecode(
            await File('${focus.file.path}.bak').readAsString())['remaining'],
        1);
    expect(await primary.parent.list().length, 6);
    if (const bool.fromEnvironment('CHRONO_STORE_PROFILE')) {
      stdout.writeln(
          'STORE_PROFILE: $count pairs, ${clock.elapsedMilliseconds}ms total');
    }
  });

  test('不穿透目录符号链接或 Windows junction', () async {
    final destination = await Directory('${root.path}/别处').create();
    await raw(File('${destination.path}/countdown.json'), '{"untouched":true}');
    final alias = await Link(primary.parent.path).create(destination.path);
    try {
      expect(await store.load(), isNull);
      store.save({'value': 1});
      await store.flush();
      expect(store.lastWriteIssue, CountdownWriteIssue.unavailable);
      expect(await destination.list().length, 1);
      expect(await File('${destination.path}/countdown.json').readAsString(),
          '{"untouched":true}');
    } finally {
      await alias.delete();
    }
  });
}
