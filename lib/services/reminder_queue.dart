/// An alarm is a wake-up signal for the head of AlarmController.queue.
/// The host retains the actual alarm, including its snooze/stop semantics.
enum ReminderKind { alarm, countdown, pomodoro }

/// Identity is a lease on the visible panel. A replaced panel can neither
/// acknowledge its successor nor trigger a delayed sound for it.
final class ReminderTicket {
  ReminderTicket._(this.kind, this.count);

  final ReminderKind kind;
  final int count;
}

/// Pure state for one replaceable reminder panel. It never calls a navigator,
/// starts audio or touches a timer. The host rechecks the ticket after awaits.
final class ReminderQueue {
  final _pending = <ReminderKind, int>{};
  final _played = <ReminderKind>{};
  ReminderTicket? _current;
  bool _suspended = false;
  bool _disposed = false;

  bool get hasPending => _pending.isNotEmpty;
  bool get hasAlarm => _pending.containsKey(ReminderKind.alarm);

  void add(ReminderKind kind) {
    if (_disposed) return;
    if (kind == ReminderKind.alarm) {
      if (_pending.containsKey(kind)) return;
      _pending[kind] = 1;
      _current = null; // Preempt the panel, not its unacknowledged count.
    } else {
      _pending[kind] = (_pending[kind] ?? 0) + 1;
    }
  }

  /// Call only when ready to present. Subsequent arrivals of the same kind
  /// are not acknowledged by a button showing an older count.
  ReminderTicket? get current {
    if (_suspended || !hasPending) return null;
    final kind = _pending.containsKey(ReminderKind.alarm)
        ? ReminderKind.alarm
        : _pending.keys.first;
    return _current ??= ReminderTicket._(kind, _pending[kind]!);
  }

  bool isCurrent(ReminderTicket ticket) => identical(_current, ticket);

  /// Claim immediately before playback, never before an asynchronous wait.
  bool claimSound(ReminderTicket ticket) =>
      isCurrent(ticket) && _played.add(ticket.kind);

  /// On success for an alarm, the host synchronously handles its stop/snooze
  /// and adds one new alarm signal if the controller still has a queue.
  bool complete(ReminderTicket ticket) {
    if (!isCurrent(ticket)) return false;
    _current = null;
    final kind = ticket.kind;
    _played.remove(kind);
    final remaining = _pending.remove(kind)! - ticket.count;
    // Keep another waiting kind ahead of subsequent repeats.
    if (remaining > 0) _pending[kind] = remaining;
    return true;
  }

  /// Invalidate callbacks without losing notifications (e.g. a failed quit).
  /// The host stops playback. Only a looping alarm restarts on resume.
  void suspend() {
    _suspended = true;
    _current = null;
    _played.remove(ReminderKind.alarm);
  }

  void resume() {
    if (!_disposed) _suspended = false;
  }

  void dispose() {
    _disposed = true;
    _suspended = true;
    _current = null;
    _pending.clear();
    _played.clear();
  }
}
