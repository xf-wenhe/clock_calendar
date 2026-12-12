import 'dart:io';

import 'package:clock_calendar_app/services/countdown_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('倒计时状态按顺序保存并恢复', () async {
    final directory = await Directory.systemTemp.createTemp('countdown-test-');
    addTearDown(() => directory.delete(recursive: true));
    final store = CountdownStore(
      File('${directory.path}${Platform.pathSeparator}timer.json'),
    );
    store.save({'durationMs': 3000, 'remainingMs': 2000, 'status': 'paused'});
    store.save({'durationMs': 3000, 'remainingMs': 1000, 'status': 'paused'});
    await store.flush();
    expect((await store.load())?['remainingMs'], 1000);
  });

  test('损坏文件安全回退', () async {
    final directory = await Directory.systemTemp.createTemp('countdown-test-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}${Platform.pathSeparator}timer.json');
    await file.writeAsString('{bad');
    expect(await CountdownStore(file).load(), isNull);
  });

  test('在已有 JSON 文件上连续保存会替换为最新值', () async {
    final directory =
        await Directory.systemTemp.createTemp('clock-store-test-');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}${Platform.pathSeparator}window.json');
    await file.writeAsString('{"value":"old"}');
    final store = CountdownStore(file);

    store.save({'value': 'first'});
    store.save({'value': 'latest'});
    await store.flush();

    expect(await store.load(), {'value': 'latest'});
    expect(await File('${file.path}.tmp').exists(), isFalse);
  });
}
