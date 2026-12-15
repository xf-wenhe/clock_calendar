part of 'agenda_controller.dart';

class _Conflict implements Exception {}

class _AgendaSnapshot {
  const _AgendaSnapshot(this.entries, [this.warning]);
  final List<AgendaEntry> entries;
  final String? warning;
}

/// One UTF-8 JSON file and the previous successfully read generation. All
/// renames happen within a single directory on the same volume. No write
/// happens during load, including when the primary record is unreadable.
class _AgendaDisk {
  _AgendaDisk(this.file);
  final File file;
  File get _backup => File('${file.path}.bak');
  static const _maxSize = 4 * 1024 * 1024;
  String? _previous;
  String? _previousBackup;

  Future<String?> _get(File source) async {
    final type = await FileSystemEntity.type(source.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file) throw const FileSystemException();
    if (await source.length() > _maxSize) {
      throw const FormatException('日程文件过大。');
    }
    // Explicit decoding treats invalid UTF-8 like invalid JSON, so a valid
    // previous generation is still available in read-only mode.
    return utf8.decode(await source.readAsBytes());
  }

  static _AgendaSnapshot _decode(String text) {
    final data = jsonDecode(text);
    if (data is! Map<String, dynamic> || data['version'] is! int) {
      throw const FormatException();
    }
    if (data['version'] != 1) {
      return const _AgendaSnapshot([], '日程版本不兼容，原文件已保留。请使用支持该版本的应用。');
    }
    final rows = data['entries'];
    if (rows is! List) throw const FormatException();
    var unknown = data.length != 2;
    final items = <AgendaEntry>[];
    final ids = <String>{};
    for (final row in rows) {
      final item = AgendaEntry._decode(row);
      if (item != null && ids.add(item.id)) {
        items.add(item);
        if (row.length != 5) unknown = true;
      }
    }
    final skipped = rows.length - items.length;
    return _AgendaSnapshot(
      items,
      skipped != 0
          ? '有 $skipped 条日程无法识别。仅显示有效记录，原文件只读。'
          : unknown
              ? '发现未知字段。原文件已保留，当前仅供查看。'
              : null,
    );
  }

  Future<_AgendaSnapshot> read() async {
    _previous = null;
    _previousBackup = null;
    _AgendaSnapshot? active;
    var broken = false;
    try {
      _previous = await _get(file);
      if (_previous != null) active = _decode(_previous!);
    } on FormatException {
      broken = true;
    }
    try {
      _previousBackup = await _get(_backup);
      if (_previousBackup != null) {
        final last = _decode(_previousBackup!);
        if (last.warning != null) throw const FormatException();
        if (active == null) {
          return _AgendaSnapshot(last.entries, '日程文件缺失或损坏。正在只读显示上次备份。');
        }
      }
    } catch (_) {
      return _AgendaSnapshot(
          active?.entries ?? const [], '日程备份无法识别。已暂停写入并保留原文件。');
    }
    if (broken) return const _AgendaSnapshot([], '日程文件损坏，原文件已保留。');
    return active ?? const _AgendaSnapshot([]);
  }

  Future<void> _replace(File target, String text) async {
    final stage = File(
        '${target.path}.${pid}_${DateTime.now().microsecondsSinceEpoch}.tmp');
    await stage.create(exclusive: true);
    try {
      await stage.writeAsString(text, flush: true);
      await stage.rename(target.path);
    } finally {
      try {
        if (await stage.exists()) await stage.delete();
      } catch (_) {
        // Never turn a successfully renamed write into a reported failure.
      }
    }
  }

  Future<void> save(List<AgendaEntry> entries) async {
    final text = jsonEncode({
      'version': 1,
      'entries': entries.map((entry) => entry._encode()).toList(),
    });
    if (utf8.encode(text).length > _maxSize) {
      throw const FormatException('日程已满，请先精简较早的记录。');
    }
    await file.parent.create(recursive: true);
    final lock = await File('${file.path}.lock').open(mode: FileMode.append);
    try {
      // Fail without blocking the UI if another app instance is writing.
      await lock.lock(FileLock.exclusive);
      try {
        if (await _get(file) != _previous ||
            await _get(_backup) != _previousBackup) {
          throw _Conflict();
        }
      } on FormatException {
        // A previously valid file was replaced by unreadable data.
        throw _Conflict();
      }
      if (_previous != null && _previousBackup != _previous) {
        await _replace(_backup, _previous!);
        _previousBackup = _previous;
      }
      await _replace(file, text);
      _previous = text;
    } finally {
      await lock.close();
    }
  }
}
