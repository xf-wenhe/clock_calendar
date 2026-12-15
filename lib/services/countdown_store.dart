import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Errors are reported after flush without throwing through timer callbacks.
enum CountdownWriteIssue implements Exception {
  invalidData,
  tooLarge,
  busy,
  unavailable,
  backupUnavailable,
}

typedef _Snapshot = ({Uint8List bytes, Map<String, dynamic> value});

class _Write {
  _Write(this.bytes);
  final Uint8List? bytes;
  Uint8List? original;
  (int, DateTime)? stamp;
  bool retrying = false;
}

/// Bare legacy JSON object, plus one previous readable generation. Each clock
/// feature validates its own fields. An empty object or unknown key is not
/// evidence of corruption; there was never a schema marker or checksum here.
class CountdownStore {
  CountdownStore(this.file);
  final File file;

  static const _maxBytes = 16 * 1024 * 1024;
  static final _writers = <String, Future<void>>{};
  static final _failed = <String, WeakReference<CountdownStore>>{};
  _Write? _retry;
  late final _target = File(file.absolute.uri.normalizePath().toFilePath());
  late final _key =
      Platform.isWindows ? _target.path.toLowerCase() : _target.path;
  File get _backup => File('${_target.path}.bak');
  late Future<void> _pending = Future<void>.value();

  bool _usedBackup = false;
  CountdownWriteIssue? _lastWriteIssue;
  bool? _lastWritePersisted;

  /// True when the most recent load returned the previous generation.
  bool get usedBackup => _usedBackup;
  CountdownWriteIssue? get lastWriteIssue => _lastWriteIssue;

  /// Check after [flush]. Null before any attempt. True if the primary
  /// already matched or was replaced, even if backup repair then failed.
  bool? get lastWritePersisted => _lastWritePersisted;

  Future<Map<String, dynamic>?> load() async {
    _usedBackup = false;
    try {
      await _writers[_key];
      if (!await _parents(create: false)) return null;
    } catch (_) {
      return null;
    }
    for (final source in [_target, _backup]) {
      try {
        final snapshot = await _read(source);
        if (snapshot == null) continue;
        _usedBackup = source != _target;
        return snapshot.value;
      } catch (_) {
        // A read-only fallback is safe even on I/O errors. A write is not.
      }
    }
    return null;
  }

  void save(Map<String, Object?> data) {
    // Callers can mutate a nested list as soon as this method returns.
    Uint8List? bytes;
    try {
      bytes = utf8.encode(jsonEncode(data));
    } catch (_) {
      // Queue invalid input too, so status reflects actual submission order.
    }
    _enqueue(_Write(bytes));
  }

  void _enqueue(_Write write) {
    // Any newer submission, even from a second instance, supersedes a retry.
    _failed.remove(_key)?.target?._retry = null;
    // Order independent instances in this isolate. Different files never
    // block each other. The file lock additionally covers cooperating Windows
    // writers; it cannot merge stale snapshots or coordinate unrelated tools.
    final prior = _writers[_key] ?? Future<void>.value();
    late final Future<void> next;
    next = prior.then((_) async {
      bool superseded() => !identical(_writers[_key], next);
      await _save(write, superseded);
      if (superseded()) return;
      _writers.remove(_key);
      if (_lastWritePersisted == false &&
          write.bytes != null &&
          write.bytes!.length <= _maxBytes) {
        _retry = write;
        _failed.removeWhere((_, ref) => ref.target == null);
        _failed[_key] = WeakReference(this);
      }
    });
    _pending = _writers[_key] = next;
  }

  /// Waits for this instance's queued writes; see [lastWritePersisted] and
  /// [lastWriteIssue] for the outcome. This is not a multi-file transaction.
  Future<void> flush() => _pending;

  /// Explicitly retry just the newest failed, encodable payload. A second
  /// click, an intervening save or a successful primary causes no extra write.
  Future<void> retryLastFailedWrite() async {
    final barrier = _pending;
    await barrier;
    final write = _retry;
    if (!identical(barrier, _pending) ||
        write == null ||
        _lastWritePersisted != false) return;
    write.retrying = true;
    _enqueue(write);
    await _pending;
  }

  Future<void> _save(_Write write, bool Function() superseded) async {
    final bytes = write.bytes;
    _lastWritePersisted = false;
    _lastWriteIssue = null;
    try {
      if (bytes == null) throw CountdownWriteIssue.invalidData;
      if (bytes.length > _maxBytes) throw CountdownWriteIssue.tooLarge;
      await _parents(create: true);
      final guard = File('${_target.path}.lock');
      var guardType = await _type(guard);
      if (guardType == FileSystemEntityType.notFound) {
        try {
          await guard.create(exclusive: true);
        } on PathExistsException {
          // Another instance initialized the guard first. Check it below.
        }
        guardType = await _type(guard);
      }
      if (guardType != FileSystemEntityType.file) {
        throw CountdownWriteIssue.unavailable;
      }
      final handle = await guard.open(mode: FileMode.append);
      try {
        // Timer checkpoints should outlive a short collision, but a wedged
        // owner must not block app shutdown forever.
        const delays = [0, 15, 40, 90, 160];
        for (final delay in delays) {
          if (delay > 0) {
            await Future<void>.delayed(Duration(milliseconds: delay));
          }
          try {
            await handle.lock(FileLock.exclusive);
            break;
          } on FileSystemException {
            if (superseded() || delay == delays.last) {
              throw CountdownWriteIssue.busy;
            }
          }
        }
        if (write.retrying && superseded()) throw CountdownWriteIssue.busy;
        await _update(bytes, write);
      } finally {
        await handle.close();
      }
    } on CountdownWriteIssue catch (issue) {
      _lastWriteIssue = issue;
    } catch (_) {
      _lastWriteIssue = CountdownWriteIssue.unavailable;
    }
    // If the file itself was locked, a byte snapshot was impossible.
    // Keep a best-effort size/mtime guard for the explicit retry instead.
    if (_lastWritePersisted == false &&
        !write.retrying &&
        write.original == null &&
        bytes != null &&
        bytes.length <= _maxBytes) {
      try {
        if (await _parents(create: false)) write.stamp = await _stamp();
      } catch (_) {
        // Do not give the retry permission to replace an unseen valid file.
      }
    }
  }

  Future<(int, DateTime)?> _stamp() async {
    if (await _type(_target) != FileSystemEntityType.file) return null;
    final info = await _target.stat();
    if (info.type != FileSystemEntityType.file) return null;
    return (info.size, info.modified);
  }

  Future<_Snapshot?> _inspectPrimary(Uint8List bytes, _Write write) async {
    final active = await _read(_target);
    final same = active != null && _same(active.bytes, bytes);
    _lastWritePersisted = same;
    if (write.retrying && !same) {
      final old = write.original;
      final bool unchanged;
      if (old != null) {
        unchanged = active != null && _same(old, active.bytes);
      } else if (write.stamp != null) {
        unchanged = write.stamp == await _stamp();
      } else {
        unchanged = active == null;
      }
      if (!unchanged) throw CountdownWriteIssue.unavailable;
    }
    write.original = active?.bytes;
    return active;
  }

  Future<void> _update(Uint8List bytes, _Write write) async {
    // Read both generations under the same lock before changing either.
    final pair =
        await Future.wait([_inspectPrimary(bytes, write), _read(_backup)]);
    final active = pair.first, previous = pair.last;
    final same = _lastWritePersisted == true;
    if (!same) {
      // Keep the old primary in place until the backup is fully committed.
      // A broken primary must never displace the only good copy.
      if (active != null &&
          (previous == null || !_same(previous.bytes, active.bytes))) {
        await _replace(_backup, active.bytes);
      }
      await _replace(_target, bytes);
      _lastWritePersisted = true;
    }
    // Seed or repair a missing/corrupt backup only from a committed primary.
    if (previous == null && (same || active == null)) {
      try {
        await _replace(_backup, bytes);
      } catch (_) {
        throw CountdownWriteIssue.backupUnavailable;
      }
    }
  }

  static bool _same(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static Future<FileSystemEntityType> _type(FileSystemEntity item) =>
      FileSystemEntity.type(item.path, followLinks: false);

  // Walk from the root down, rejecting links (including junctions reported
  // as links by dart:io) before traversing their children.
  Future<bool> _parents({required bool create}) async {
    final path = <Directory>[];
    for (var d = _target.parent; d.path != d.parent.path; d = d.parent) {
      path.add(d);
    }
    for (final dir in path.reversed) {
      var type = await _type(dir);
      if (type == FileSystemEntityType.notFound) {
        if (!create) return false;
        await dir.create();
        type = await _type(dir);
      }
      if (type != FileSystemEntityType.directory) {
        throw CountdownWriteIssue.unavailable;
      }
    }
    return true;
  }

  static Future<bool> _regularOrMissing(File source) async {
    final type = await _type(source);
    if (type == FileSystemEntityType.file) return true;
    if (type != FileSystemEntityType.notFound) {
      throw CountdownWriteIssue.unavailable;
    }
    // type() also returns notFound on some permission failures. Only a
    // definite missing-path error authorizes creating a replacement.
    try {
      await source.length();
    } on PathNotFoundException {
      return false;
    }
    throw CountdownWriteIssue.unavailable;
  }

  static Future<_Snapshot?> _read(File source) async {
    if (!await _regularOrMissing(source)) return null;
    final handle = await source.open();
    late Uint8List bytes;
    try {
      final length = await handle.length();
      if (length > _maxBytes) throw CountdownWriteIssue.tooLarge;
      bytes = await handle.read(length + 1);
      if (bytes.length != length) throw CountdownWriteIssue.unavailable;
    } finally {
      await handle.close();
    }
    try {
      final value = jsonDecode(utf8.decode(bytes));
      if (value is Map<String, dynamic>) return (bytes: bytes, value: value);
    } on FormatException {
      // Invalid UTF-8 or truncated JSON. Do not treat I/O failures as junk.
    }
    return null;
  }

  static Future<void> _replace(File target, Uint8List bytes) async {
    // One reserved staging name per generation, under the same writer lock.
    // Never use orphaned stages or the old app's .tmp as a source on load.
    final stage = File('${target.path}.next');
    try {
      await stage.create(exclusive: true);
    } on PathExistsException {
      if (await _type(stage) != FileSystemEntityType.file) rethrow;
      await stage.delete();
      await stage.create(exclusive: true);
    }
    try {
      await stage.writeAsBytes(bytes, flush: true);
      await stage.rename(target.path);
    } catch (_) {
      try {
        await stage.delete();
      } catch (_) {
        // A leftover stage is uncommitted and will be ignored on restart.
      }
      rethrow;
    }
  }
}
