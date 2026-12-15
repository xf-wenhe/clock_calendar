import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

part 'agenda_disk.dart';

/// A day means the printed date on a calendar, not an instant on a timeline.
/// Keep the fields as entered even for UTC-labelled input. Never add 24 hours.
DateTime _day(DateTime date) => DateTime(date.year, date.month, date.day);

String _key(DateTime date) => '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

@immutable
class AgendaEntry {
  const AgendaEntry._(this.id, this.date, this.title, this.note, this.done);

  final String id;
  final DateTime date;
  final String title;
  final String note;
  final bool done;

  static const titleLimit = 120;
  static const noteLimit = 640;

  static DateTime? parseDate(String text) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) return null;
    final date = DateTime(int.parse(text.substring(0, 4)),
        int.parse(text.substring(5, 7)), int.parse(text.substring(8)));
    if (date.year < 1 || date.year > 9999 || _key(date) != text) return null;
    return date;
  }

  static String dayKey(DateTime date) => _key(date);

  static bool validTitle(String text) =>
      text.trim().isNotEmpty &&
      !RegExp(r'[\u0000-\u001f\u007f]').hasMatch(text) &&
      text.characters.length <= titleLimit;

  static bool _validNote(String text) =>
      !RegExp(r'[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]')
          .hasMatch(text) &&
      text.characters.length <= noteLimit;

  /// Done state is not part of the editor; a concurrent toggle is retained.
  bool hasSameContent(AgendaEntry item) =>
      id == item.id &&
      date == item.date &&
      title == item.title &&
      note == item.note;

  // The disk format permits surrounding whitespace. A move is not an edit.
  AgendaEntry _onDay(DateTime day) => AgendaEntry._(id, day, title, note, done);

  Map<String, Object> _encode() => {
        'id': id,
        'date': _key(date),
        'title': title,
        'note': note,
        'done': done,
      };

  static AgendaEntry? _decode(Object? input) {
    if (input is! Map<String, dynamic>) return null;
    final id = input['id'];
    final date = input['date'];
    final title = input['title'];
    final note = input['note'];
    final done = input['done'];
    if (id is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id) ||
        date is! String ||
        title is! String ||
        !validTitle(title) ||
        note is! String ||
        !_validNote(note) ||
        done is! bool) {
      return null;
    }
    final local = parseDate(date);
    return local == null ? null : AgendaEntry._(id, local, title, note, done);
  }
}

/// A frozen, single-session preview. A successful move installs these exact
/// immutable replacements, so the same object can serve as the undo receipt.
@immutable
class AgendaPostponement {
  AgendaPostponement._(
      this.source, this.target, this._before, this._existing, this.pending)
      : _moved = {
          for (final item in pending) item.id: item._onDay(target),
        };

  final DateTime source;
  final DateTime target;
  final List<AgendaEntry> pending;
  final List<AgendaEntry> _before;
  final List<AgendaEntry> _existing;
  final Map<String, AgendaEntry> _moved;
  int get existingCount => _existing.length;
}

/// UI changes are published only after a durable commit. Mutations are
/// serialized, so two quick actions cannot drop one another's writes.
/// A false result is explained by [message]; no implicit recovery overwrites
/// a corrupt, newer, or externally edited file.
class AgendaController extends ChangeNotifier {
  AgendaController(File? file)
      : _disk = file == null ? null : _AgendaDisk(file);
  AgendaController.memory() : this(null);

  final _AgendaDisk? _disk;
  late Future<void> _tail = Future<void>.value();
  bool _disposed = false;
  bool _loaded = false;
  bool _readOnly = false;
  String? _message;
  int _serial = 0;
  List<AgendaEntry> _entries = const [];
  Map<String, List<AgendaEntry>> _days = const {};

  bool get loaded => _loaded;
  bool get readOnly => _readOnly;
  String? get message => _message;
  List<AgendaEntry> get entries => _entries;
  List<AgendaEntry> entriesFor(DateTime date) => _days[_key(date)] ?? const [];
  int countFor(DateTime date) => entriesFor(date).length;
  int pendingFor(DateTime date) =>
      entriesFor(date).where((entry) => !entry.done).length;

  /// Earliest day first. Equal days retain entry order.
  List<AgendaEntry> get pending => timeline(includeDone: false);

  List<AgendaEntry> timeline({required bool includeDone}) {
    final keys = _days.keys.toList()..sort();
    return [
      for (final key in keys)
        for (final entry in _days[key]!)
          if (includeDone || !entry.done) entry,
    ];
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  void _publish(List<AgendaEntry> entries) {
    _entries = List.unmodifiable(entries);
    final grouped = <String, List<AgendaEntry>>{};
    for (final item in entries) {
      (grouped[_key(item.date)] ??= []).add(item);
    }
    _days =
        grouped.map((key, value) => MapEntry(key, List.unmodifiable(value)));
  }

  Future<void> _read() async {
    try {
      if (_disk != null) {
        final snapshot = await _disk.read();
        _publish(snapshot.entries);
        _message = snapshot.warning;
      } else {
        _message = null;
      }
    } catch (_) {
      _message = '无法读取日程，已暂停写入。请检查文件权限后重新加载。';
    }
    _readOnly = _message != null;
    _loaded = true;
    _emit();
  }

  /// Safe to call from both the app shell and the dialog.
  Future<void> load() => _tail = _tail.then((_) async {
        if (!_loaded) await _read();
      });
  Future<void> reload() => _tail = _tail.then((_) => _read());
  Future<void> flush() => _tail;

  Future<bool> add(DateTime date, String title, {String note = ''}) =>
      _change((items) {
        String id;
        do {
          id = '${DateTime.now().microsecondsSinceEpoch}-${_serial++}';
        } while (items.any((item) => item.id == id));
        items.insert(0, _validated(id, date, title, note, false));
      });

  Future<bool> update(String id, DateTime date, String title,
          {required String note, AgendaEntry? expected}) =>
      _change((items) {
        final index = _index(items, id, expected);
        items[index] = _validated(id, date, title, note, items[index].done);
      });

  Future<bool> toggle(String id) => _change((items) {
        final index = _index(items, id);
        final item = items[index];
        items[index] = AgendaEntry._(
            item.id, item.date, item.title, item.note, !item.done);
      });

  Future<bool> delete(String id, {AgendaEntry? expected}) =>
      _change((items) => items.removeAt(_index(items, id, expected)));

  /// Use the selected civil date, not the device's current day or a 24h span.
  AgendaPostponement? previewPostpone(DateTime date) {
    if (!_loaded ||
        _disposed ||
        _readOnly ||
        date.year < 1 ||
        date.year > 9999) {
      return null;
    }
    final source = _day(date);
    final target = DateTime(date.year, date.month, date.day + 1);
    if (target.year > 9999) return null;
    final before = entriesFor(source);
    final pending =
        List<AgendaEntry>.unmodifiable(before.where((entry) => !entry.done));
    if (pending.isEmpty) return null;
    return AgendaPostponement._(
        source, target, before, entriesFor(target), pending);
  }

  // Compare inside the serialized mutation, not just while the preview is
  // open. Edits, toggles and disk reloads all replace immutable instances.
  bool _unchanged(DateTime day, List<AgendaEntry> snapshot) {
    final current = entriesFor(day);
    if (snapshot.length != current.length) return false;
    for (var i = 0; i < snapshot.length; i++) {
      if (!identical(snapshot[i], current[i])) return false;
    }
    return true;
  }

  Future<bool> postpone(AgendaPostponement plan) => _change((items) {
        if (!_unchanged(plan.source, plan._before) ||
            !_unchanged(plan.target, plan._existing)) {
          throw const FormatException('日程已变更，请重新预览后再顺延。');
        }
        // In-place replacement retains global order (including same-title
        // entries on the destination day) and commits only one generation.
        for (var i = 0; i < items.length; i++) {
          items[i] = plan._moved[items[i].id] ?? items[i];
        }
      });

  bool canUndoPostpone(AgendaPostponement plan) =>
      !_disposed && !_readOnly && _movedEntriesIntact(plan);

  bool _movedEntriesIntact(AgendaPostponement plan) =>
      entriesFor(plan.target)
          .where((entry) => identical(plan._moved[entry.id], entry))
          .length ==
      plan._moved.length;

  Future<bool> undoPostpone(AgendaPostponement plan) => _change((items) {
        // _change rejects new requests after disposal. A request that was
        // already queued must still flush just like a pending add or edit.
        if (!_movedEntriesIntact(plan)) {
          throw const FormatException('顺延的日程已变更，无法撤销。');
        }
        for (var i = 0; i < items.length; i++) {
          if (plan._moved.containsKey(items[i].id)) {
            // A fresh instance also invalidates any pre-move preview.
            items[i] = items[i]._onDay(plan.source);
          }
        }
      });

  static int _index(List<AgendaEntry> items, String id,
      [AgendaEntry? expected]) {
    final index = items.indexWhere((entry) => entry.id == id);
    if (index < 0) throw const FormatException('日程已不存在。');
    if (expected != null && !items[index].hasSameContent(expected)) {
      throw const FormatException('记录已变更，请检查当前内容后重试。');
    }
    return index;
  }

  static AgendaEntry _validated(
      String id, DateTime date, String title, String note, bool done) {
    if (date.year < 1 || date.year > 9999) {
      throw const FormatException('请选择有效日期。');
    }
    if (!AgendaEntry.validTitle(title.trim())) {
      throw const FormatException('请输入 1 到 120 个字的单行标题。');
    }
    if (!AgendaEntry._validNote(note.trim())) {
      throw const FormatException('备注需在 640 字以内且不含控制符。');
    }
    return AgendaEntry._(id, _day(date), title.trim(), note.trim(), done);
  }

  Future<bool> _change(void Function(List<AgendaEntry>) edit) {
    if (_disposed) return Future.value(false);
    final result = _tail.then((_) async {
      if (!_loaded) await _read();
      if (_readOnly) return false;
      try {
        final items = _entries.toList();
        edit(items);
        await _disk?.save(items);
        _publish(items);
        _message = null;
        _emit();
        return true;
      } on FormatException catch (error) {
        _message = error.message;
      } on _Conflict {
        _readOnly = true;
        _message = '日程已被其他窗口修改。请重新加载后再保存。';
      } catch (_) {
        _message = '未保存。请检查可用空间、文件权限，或关闭其他窗口后重试。';
      }
      _emit();
      return false;
    });
    _tail = result.then<void>((_) {});
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
