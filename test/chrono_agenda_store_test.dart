import 'dart:convert';
import 'dart:io';

import 'package:clock_calendar_app/agenda/agenda.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late File file;
  late File backup;
  late AgendaController agenda;
  final tomorrow = DateTime(2027);
  final date = DateTime(2026, 12, 31, 23, 58);

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('chrono_agenda_');
    file = File('${temp.path}/日程 测试/agenda_v1.json');
    backup = File('${file.path}.bak');
    agenda = AgendaController(file);
  });
  tearDown(() async {
    await agenda.flush();
    agenda.dispose();
    await temp.delete(recursive: true);
  });

  Map<String, dynamic> row(String id) => {
        'id': id,
        'date': '2026-12-31',
        'title': '提交方案',
        'note': '确认附件',
        'done': false,
      };
  Future<void> writeRaw(File target, String text) async {
    await target.parent.create(recursive: true);
    await target.writeAsString(text, flush: true);
  }

  String encode(List<Object?> entries) =>
      jsonEncode({'version': 1, 'entries': entries});

  test('读取空日程不创建文件，记录与备份通过逐次编辑、移动、完成和删除持久化', () async {
    await agenda.load();
    expect(agenda.loaded, isTrue);
    expect(await file.parent.exists(), isFalse);
    expect(await agenda.add(date, '  写好文档 ', note: ' 上午排版\n下午交付 '), isTrue);
    final id = agenda.entries.single.id;
    final first = await file.readAsString();
    expect(jsonDecode(first)['entries'].first['date'], '2026-12-31');
    expect(agenda.entriesFor(date).single.title, '写好文档');
    expect(agenda.entries.first.note, '上午排版\n下午交付');
    expect(agenda.entries.first.date.hour, 0);
    expect(agenda.entries.first.date.isUtc, isFalse);
    expect(agenda.pendingFor(date), 1);
    expect(await agenda.toggle(id), isTrue);
    expect(await backup.readAsString(), first);
    expect(agenda.pendingFor(date), 0);
    expect(agenda.countFor(date), 1);
    expect(await agenda.update(id, tomorrow, '出门', note: '☕'), isTrue);
    expect(agenda.countFor(date), 0);
    expect(agenda.entriesFor(tomorrow).single.done, isTrue);
    final other = AgendaController(file);
    addTearDown(other.dispose);
    await other.load();
    expect(other.entries.single.id, id);
    expect(other.entries.single.note, '☕');
    expect(other.entries.single.done, isTrue);
    expect(await other.delete(id), isTrue);
    await agenda.reload();
    expect(agenda.entries, isEmpty);
    expect(agenda.readOnly, isFalse);
    expect(
        await file.parent.list().where((f) => f.path.endsWith('.tmp')).isEmpty,
        isTrue);
  });

  test('日历日期保留输入年月日，闰日和跨年不受时间偏移影响', () async {
    final a = AgendaController.memory();
    addTearDown(a.dispose);
    expect(await a.add(DateTime.utc(2024, 2, 29, 23), '闰日'), isTrue);
    expect(a.countFor(DateTime(2024, 2, 29)), 1);
    expect(a.countFor(DateTime(2024, 3, 1)), 0);
    for (final bad in [
      '0000-01-01',
      '2026-02-29',
      '2027-01-00',
      '2027-13-05',
      '2027-01-32',
      '2027-1-10',
      ' 2027-01-10',
      '2027-01-10T00:00:00Z',
    ]) {
      expect(AgendaEntry.parseDate(bad), isNull, reason: bad);
    }
    expect(AgendaEntry.parseDate('0001-01-01'), DateTime(1));
    expect(AgendaEntry.parseDate('9999-12-31'), DateTime(9999, 12, 31));
    expect(AgendaEntry.parseDate('2024-02-29'), DateTime(2024, 2, 29));
  });

  test('写入前校验长度、空白、控制符和异常日期；标题按用户可见字符计数', () async {
    for (final title in ['', ' ', '\t', 'a\nb', 'a\u0000b', '读' * 121]) {
      expect(await agenda.add(date, title), isFalse, reason: title);
      expect(agenda.message, isNotNull);
    }
    expect(await agenda.add(date, '有效', note: '字' * 641), isFalse);
    expect(await agenda.add(date, '有效', note: '字\u0000'), isFalse);
    expect(await agenda.add(DateTime(10000), '有效'), isFalse);
    expect(await agenda.delete('unknown'), isFalse);
    expect(await agenda.toggle('unknown'), isFalse);
    expect(await file.exists(), isFalse);
    expect(
        await agenda.add(date, '👨‍👩‍👧‍👦' * 120, note: '字' * 640), isTrue);
    expect(agenda.message, isNull);
    expect(() => agenda.entries.clear(), throwsUnsupportedError);
    expect(() => agenda.entriesFor(date).clear(), throwsUnsupportedError);
    final before = await file.readAsString();
    expect(await agenda.update(agenda.entries.first.id, date, ' ', note: ''),
        isFalse);
    expect(await file.readAsString(), before);
  });

  test('串行保存并在控件销毁后排空队列，完成数和未完成跨日顺序正确', () async {
    final future = AgendaController(file);
    final pending = [
      future.add(tomorrow, '明天'),
      future.add(date, '今天 A'),
      future.add(date, '今天 B'),
      future.add(DateTime(2020, 1, 1), '过去'),
    ];
    future.dispose();
    await future.flush();
    expect(await Future.wait(pending), everyElement(isTrue));
    await agenda.load();
    expect(agenda.entries.map((entry) => entry.id).toSet(), hasLength(4));
    expect(agenda.pending.map((entry) => entry.title),
        ['过去', '今天 B', '今天 A', '明天']);
    final id = agenda.entriesFor(date).first.id;
    expect(
        await Future.wait(
            [agenda.toggle(id), agenda.toggle(id), agenda.toggle(id)]),
        everyElement(isTrue));
    expect(agenda.pendingFor(date), 1);
    await agenda.reload();
    expect(agenda.pending.map((entry) => entry.title), ['过去', '今天 A', '明天']);
  });

  test('跨日检索与包含已完成的结果在同一天内稳定排序', () async {
    final memory = AgendaController.memory();
    addTearDown(memory.dispose);
    for (var i = 0; i < 65; i++) {
      await memory.add(i.isEven ? date : tomorrow, '任务 $i');
      if (i % 5 == 0) await memory.toggle(memory.entries.first.id);
    }
    final all = memory.timeline(includeDone: true);
    expect(all, [...memory.entriesFor(date), ...memory.entriesFor(tomorrow)]);
    expect(all.where((item) => !item.done), memory.pending);
  });

  test('超出读取上限不覆盖文件，不自动迁移或删除旧备份', () async {
    await agenda.add(date, '上次');
    await agenda.add(date, '本次');
    final old = await backup.readAsString();
    final oversized = await file.open(mode: FileMode.append);
    try {
      await oversized.truncate(4 * 1024 * 1024 + 1);
    } finally {
      await oversized.close();
    }
    await agenda.reload();
    expect(agenda.readOnly, isTrue);
    expect(agenda.entries.single.title, '上次');
    expect(await agenda.add(date, '不允许覆盖'), isFalse);
    expect(await file.length(), 4 * 1024 * 1024 + 1);
    expect(await backup.readAsString(), old);
  });

  test('旧窗口不能覆盖新记录；显式重新加载后可继续', () async {
    await agenda.add(date, '原始');
    final other = AgendaController(file);
    addTearDown(other.dispose);
    await other.load();
    await agenda.add(tomorrow, '第一处修改');
    final primary = await file.readAsString();
    final previous = await backup.readAsString();
    expect(await other.add(date, '冲突的修改'), isFalse);
    expect(other.readOnly, isTrue);
    expect(await file.readAsString(), primary);
    expect(await backup.readAsString(), previous);
    await other.reload();
    expect(other.entries, hasLength(2));
    expect(other.readOnly, isFalse);
    expect(await other.add(date, '第二处修改'), isTrue);
  });

  test('单条异常或重号不丢掉其余记录，原文件只读', () async {
    final raw = encode([
      null,
      1,
      row('a'),
      {...row('x'), 'date': '2023-02-29'},
      {...row('b'), 'id': ''},
      {...row('c'), 'title': '  '},
      {...row('d'), 'note': '意' * 641},
      {...row('e'), 'done': 1},
      {...row('f'), 'date': 20260101},
      row('a'),
      {...row('g'), 'done': true},
    ]);
    await writeRaw(file, raw);
    await agenda.load();
    expect(agenda.entries.map((e) => e.id), ['a', 'g']);
    expect(agenda.pendingFor(date), 1);
    expect(agenda.readOnly, isTrue);
    expect(agenda.message, contains('9 条'));
    expect(await agenda.toggle('a'), isFalse);
    expect(await agenda.delete('g'), isFalse);
    expect(await file.readAsString(), raw);
    expect(await backup.exists(), isFalse);
  });

  for (final raw in [
    '{',
    '[]',
    '{}',
    '{"version":1,"entries":{}}',
    '{"version":99,"entries":[]}',
    '{"version":1.0,"entries":[]}',
    '{"version":1,"entries":[],"external":1}',
    encode([
      {...row('id'), 'newField': 1}
    ]),
  ]) {
    test('不覆盖非兼容数据 $raw', () async {
      await writeRaw(file, raw);
      await agenda.load();
      expect(agenda.readOnly, isTrue);
      expect(agenda.message, isNotNull);
      expect(await agenda.add(date, '拒绝覆盖'), isFalse);
      expect(await file.readAsString(), raw);
    });
  }

  test('主档损坏或缺失只读恢复上一代；不以过去记录替换新版本', () async {
    await agenda.add(date, '上一次');
    await agenda.add(date, '本次');
    final bytes = await backup.readAsString();
    await writeRaw(file, '{');
    await agenda.reload();
    expect(agenda.entries.single.title, '上一次');
    expect(agenda.message, contains('备份'));
    expect(await agenda.add(date, '拒绝'), isFalse);
    expect(await file.readAsString(), '{');
    expect(await backup.readAsString(), bytes);
    await file.delete();
    await agenda.reload();
    expect(agenda.entries.single.title, '上一次');
    expect(agenda.readOnly, isTrue);
    const future = '{"version":42,"entries":[]}';
    await writeRaw(file, future);
    await agenda.reload();
    expect(agenda.entries, isEmpty);
    expect(agenda.message, contains('版本'));
    expect(await agenda.add(date, '不允许'), isFalse);
    expect(await file.readAsString(), future);
    expect(await backup.readAsString(), bytes);
  });

  test('非 UTF-8 的受损主档不会覆盖备份；仅显示上次成功写入', () async {
    await agenda.add(date, '有效');
    await agenda.add(tomorrow, '待校验');
    final bytes = await backup.readAsBytes();
    final damage = [0xff, 0xfe, 0x80];
    await file.writeAsBytes(damage, flush: true);
    expect(await agenda.add(date, '不覆盖损坏'), isFalse);
    expect(agenda.readOnly, isTrue);
    await agenda.reload();
    expect(agenda.readOnly, isTrue);
    expect(agenda.entries.single.title, '有效');
    expect(agenda.message, contains('备份'));
    expect(await agenda.delete(agenda.entries.single.id), isFalse);
    expect(await backup.readAsBytes(), bytes);
    expect(await file.readAsBytes(), damage);
  });

  test('同一队列内的过期编辑与删除不得覆盖新版本；单独勾选不会丢失', () async {
    await agenda.add(date, '原记录');
    final original = agenda.entries.single;
    final id = original.id;
    expect(
        await Future.wait([
          agenda.toggle(id),
          agenda.update(id, date, '新标题', note: '变更', expected: original),
          agenda.update(id, date, '旧稿', note: '', expected: original),
          agenda.delete(id, expected: original),
        ]),
        [true, true, false, false]);
    await agenda.reload();
    expect(agenda.entries.single.title, '新标题');
    expect(agenda.entries.single.note, '变更');
    expect(agenda.entries.single.done, isTrue);
  });

  test('备份不兼容时不覆盖备份；外部变更后也拒绝覆盖', () async {
    await agenda.add(date, '有效记录');
    final primary = await file.readAsString();
    const future = '{"version":2,"entries":[]}';
    await writeRaw(backup, future);
    expect(await agenda.add(date, '不允许'), isFalse);
    await agenda.reload();
    expect(agenda.entries.single.title, '有效记录');
    expect(agenda.readOnly, isTrue);
    expect(await agenda.add(date, '不允许'), isFalse);
    expect(await file.readAsString(), primary);
    expect(await backup.readAsString(), future);
  });

  test('文件写入失败可见，已确认快照不作假，重试不重复', () async {
    await agenda.add(date, '已有');
    final lock = File('${file.path}.lock');
    await lock.delete();
    final blocked = await Directory(lock.path).create();
    expect(await agenda.add(date, '待写'), isFalse);
    expect(agenda.message, contains('未保存'));
    expect(agenda.entries.single.title, '已有');
    await blocked.delete();
    expect(await agenda.add(date, '待写'), isTrue);
    await agenda.reload();
    expect(agenda.entries, hasLength(2));
    expect(agenda.message, isNull);
  });
}
