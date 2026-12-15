import 'dart:async';
import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'agenda_controller.dart';

/// The caller owns [controller]. Save actions finish on disk before the
/// corresponding day badge or list is updated.
Future<void> showAgendaDialog(
  BuildContext context, {
  required AgendaController controller,
  required DateTime initialDate,
  DateTime Function()? now,
}) {
  return showDialog<void>(
    context: context,
    routeSettings: const RouteSettings(name: 'chrono/agenda'),
    builder: (context) {
      // Match the calendar's variable font. The bundled Noto face otherwise
      // falls back to its thinnest master on some Flutter desktop builds.
      final theme = Theme.of(context);
      final styles = theme.textTheme;
      const caption = [FontVariation('wght', 440)];
      return Theme(
        data: theme.copyWith(
            inputDecorationTheme: theme.inputDecorationTheme.copyWith(
              hintStyle: (theme.inputDecorationTheme.hintStyle ??
                      const TextStyle())
                  .copyWith(fontVariations: const [FontVariation('wght', 385)]),
            ),
            textTheme: styles.copyWith(
              bodyLarge: styles.bodyLarge?.copyWith(fontVariations: caption),
              bodyMedium: styles.bodyMedium?.copyWith(fontVariations: caption),
              bodySmall: styles.bodySmall?.copyWith(fontVariations: caption),
              labelLarge: styles.labelLarge?.copyWith(fontVariations: caption),
            )),
        child: _AgendaDialog(
          controller: controller,
          initialDate: initialDate,
          now: now ?? DateTime.now,
        ),
      );
    },
  );
}

DateTime _shift(DateTime date, int days) =>
    DateTime(date.year, date.month, date.day + days);

String _weekday(DateTime date) => '周${'一二三四五六日'[date.weekday - 1]}';

class _AgendaDialog extends StatefulWidget {
  const _AgendaDialog({
    required this.controller,
    required this.initialDate,
    required this.now,
  });
  final AgendaController controller;
  final DateTime initialDate;
  final DateTime Function() now;

  @override
  State<_AgendaDialog> createState() => _AgendaDialogState();
}

class _AgendaDialogState extends State<_AgendaDialog> {
  final _title = TextEditingController();
  final _note = TextEditingController();
  final _search = TextEditingController();
  final _date = TextEditingController();
  final _nameFocus = FocusNode();
  final _searchFocus = FocusNode();
  final _postponeFocus = FocusNode();
  AgendaPostponement? _postponed;
  final _scroll = ScrollController();
  late DateTime _day;
  AgendaEntry? _editing;
  bool _all = false;
  bool _withDone = false;
  bool _notes = false;
  String? _expandedNote;
  bool _saving = false;
  bool _confirming = false;
  String? _error;
  AgendaController get _store => widget.controller;
  DateTime get _today => _shift(widget.now(), 0);
  bool get _locked => _saving || _store.readOnly;
  bool get _browse => _all && _editing == null;
  // A reload after a cross-window conflict must not turn an old draft into
  // an overwrite of freshly loaded data, even if the same id still exists.
  bool get _copyOnly {
    final original = _editing;
    return original != null && !_store.entries.any(original.hasSameContent);
  }

  bool get _dirty {
    final entry = _editing;
    if (entry == null) {
      return _title.text.trim().isNotEmpty || _note.text.trim().isNotEmpty;
    }
    return _title.text != entry.title ||
        _note.text != entry.note ||
        _date.text != AgendaEntry.dayKey(entry.date);
  }

  @override
  void initState() {
    super.initState();
    _setDay(widget.initialDate);
    unawaited(_store.load());
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _search.dispose();
    _date.dispose();
    _scroll.dispose();
    _nameFocus.dispose();
    _searchFocus.dispose();
    _postponeFocus.dispose();
    super.dispose();
  }

  void _setDay(DateTime value) {
    final chosen = value.year < 1 || value.year > 9999 ? _today : value;
    _day = _shift(chosen, 0);
    _expandedNote = null;
    _date.text = AgendaEntry.dayKey(_day);
    _error = null;
  }

  void _toTop({FocusNode? focus}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      focus?.requestFocus();
    });
  }

  void _jump(DateTime date) {
    if (_saving) return;
    setState(() {
      _setDay(date);
      if (_editing == null) _all = false;
    });
    _toTop(focus: _store.readOnly ? null : _nameFocus);
  }

  void _clearDraft() {
    _title.clear();
    _note.clear();
    _notes = false;
    _editing = null;
    _error = null;
  }

  Future<bool> _confirmDialog(WidgetBuilder builder) async {
    if (_saving || _confirming || ModalRoute.of(context)?.isCurrent != true) {
      return false;
    }
    _confirming = true;
    try {
      return await showDialog<bool>(context: context, builder: builder) ??
          false;
    } finally {
      _confirming = false;
    }
  }

  Future<bool> _confirm(String title, String detail, String action) =>
      _confirmDialog((context) => AlertDialog(
            scrollable: true,
            insetPadding: const EdgeInsets.all(12),
            title: Text(title),
            content: Text(detail, maxLines: 5, overflow: TextOverflow.ellipsis),
            actions: [
              TextButton(
                autofocus: true,
                onPressed: () => Navigator.pop(context, false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error),
                onPressed: () => Navigator.pop(context, true),
                child: Text(action),
              ),
            ],
          ));

  Future<bool> _discard() async {
    if (!_dirty) return !_saving;
    return _confirm('放弃未保存的内容？', '这次输入还没有保存。', '放弃');
  }

  Future<void> _back() async {
    if (_saving || _confirming || ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (_editing != null) {
      await _cancelEdit();
    } else if (_browse) {
      _jump(_day);
    } else if (await _discard() &&
        mounted &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context);
    }
  }

  void _find() {
    if (_saving || _confirming || _editing != null) return;
    if (!_browse) {
      unawaited(_browseAll());
      return;
    }
    _search.selection =
        TextSelection(baseOffset: 0, extentOffset: _search.text.length);
    _toTop(focus: _searchFocus);
  }

  Future<void> _browseAll() async {
    if (!await _discard() || !mounted) return;
    setState(() {
      _clearDraft();
      _all = true;
      _search.clear();
      _withDone = false;
    });
    _toTop(focus: _searchFocus);
  }

  Future<void> _cancelEdit() async {
    if (!await _discard() || !mounted) return;
    setState(() {
      _setDay(_editing!.date);
      _clearDraft();
    });
    _toTop(focus: _browse ? _searchFocus : _nameFocus);
  }

  Future<void> _edit(AgendaEntry entry) async {
    if (!await _discard() || !mounted) return;
    setState(() {
      _editing = entry;
      _title.text = entry.title;
      _note.text = entry.note;
      _notes = true;
      _setDay(entry.date);
    });
    _toTop(focus: _nameFocus);
  }

  Future<void> _commit() async {
    if (_locked || _browse) return;
    // The candidate being composed by a Chinese IME is not the final text.
    for (final field in [_title, _note, _date]) {
      final range = field.value.composing;
      if (range.isValid && !range.isCollapsed) return;
    }
    final date = AgendaEntry.parseDate(_date.text.trim());
    if (date == null) {
      setState(() => _error = '日期格式：年-月-日，例如 2026-12-15。');
      _toTop();
      return;
    }
    if (!AgendaEntry.validTitle(_title.text.trim())) {
      setState(() => _error =
          _title.text.trim().isEmpty ? '请输入日程标题。' : '标题需要是 1 到 120 个字的单行文本。');
      _nameFocus.requestFocus();
      return;
    }
    final entry = _copyOnly ? null : _editing;
    setState(() {
      _saving = true;
      _error = null;
    });
    final ok = entry == null
        ? await _store.add(date, _title.text, note: _note.text)
        : await _store.update(entry.id, date, _title.text,
            note: _note.text, expected: entry);
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) {
        _clearDraft();
        _setDay(date);
        _all = false;
      }
    });
    _toTop(focus: _store.readOnly ? null : _nameFocus);
  }

  Future<void> _delete(AgendaEntry entry) async {
    if (!await _confirm('删除这条日程？', entry.title, '删除') || !mounted) return;
    await _run(() => _store.delete(entry.id, expected: entry));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await action();
    } finally {
      if (mounted) {
        setState(() => _saving = false);
        if (_store.message != null) _toTop();
      }
    }
  }

  bool get _mayPostpone =>
      !_store.readOnly &&
      !_browse &&
      _editing == null &&
      _day != DateTime(9999, 12, 31) &&
      _store.pendingFor(_day) > 0;

  void _returnToDay() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (_mayPostpone && _postponeFocus.context != null) {
        _postponeFocus.requestFocus();
      } else if (!_store.readOnly) {
        _nameFocus.requestFocus();
      }
    });
  }

  Future<void> _postpone() async {
    if (_saving || _confirming || !_mayPostpone) return;
    final plan = _store.previewPostpone(_day);
    if (plan == null) return;
    final confirmed =
        await _confirmDialog((context) => _PostponePreview(plan: plan));
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (!confirmed) {
      _returnToDay();
      return;
    }
    await _move(plan, undo: false);
  }

  Future<void> _move(AgendaPostponement plan, {required bool undo}) async {
    if (_locked || _confirming) return;
    await _run(() async {
      _error = null;
      final saved =
          undo ? await _store.undoPostpone(plan) : await _store.postpone(plan);
      if (mounted && saved) {
        // Deliberately keep both the chosen day and any unsubmitted draft.
        _postponed = undo ? null : plan;
        _expandedNote = null;
      }
    });
    if (!mounted) return;
    _toTop();
    _returnToDay();
  }

  List<AgendaEntry> _items() {
    if (!_browse) {
      final list = _store.entriesFor(_day);
      return [
        ...list.where((item) => !item.done),
        ...list.where((item) => item.done),
      ];
    }
    final term = _search.text.trim().toLowerCase();
    return _store
        .timeline(includeDone: _withDone)
        .where((item) =>
            term.isEmpty ||
            item.title.toLowerCase().contains(term) ||
            item.note.toLowerCase().contains(term) ||
            AgendaEntry.dayKey(item.date).contains(term))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme;
    return PopScope(
      canPop: false,
      onPopInvoked: (popped) {
        if (!popped) unawaited(_back());
      },
      child: Dialog(
        key: const Key('chrono-agenda-dialog'),
        insetPadding: const EdgeInsets.all(12),
        backgroundColor: color.surface,
        clipBehavior: Clip.antiAlias,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyF,
                control: true, includeRepeats: false): _find,
          },
          child: SizedBox(
            width: 516,
            height: 542,
            child: AnimatedBuilder(
              animation: _store,
              builder: (context, _) {
                if (!_store.loaded) {
                  return const Center(child: CircularProgressIndicator());
                }
                final items =
                    _editing == null ? _items() : const <AgendaEntry>[];
                final rows =
                    _editing != null ? 0 : (items.isEmpty ? 1 : items.length);
                return LayoutBuilder(builder: (context, size) {
                  // A main window can be resized while a dialog is open.
                  final scale = MediaQuery.textScalerOf(context);
                  final short = size.maxHeight < 128 + scale.scale(40);
                  final compact = size.maxHeight < 180 + scale.scale(80);
                  return Column(children: [
                    if (!short) _header(color, compact: compact),
                    Expanded(
                      child: Scrollbar(
                        controller: _scroll,
                        child: ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                          itemCount: 1 + rows,
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (short) _header(color),
                                    _controls(color, items.length),
                                  ]);
                            }
                            if (items.isEmpty) return _empty(color);
                            return _row(color, items[index - 1]);
                          },
                        ),
                      ),
                    ),
                  ]);
                });
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(ColorScheme color, {bool compact = false}) {
    final count = _store.countFor(_day);
    final done = count - _store.pendingFor(_day);
    final title =
        _browse ? '查找日程' : '${_day.month}月${_day.day}日  ${_weekday(_day)}';
    final label = _browse
        ? '所有日期 · 本机日程'
        : _editing != null
            ? '${_day.year} 年    编辑日程'
            : '${_day.year} 年    日程${count == 0 ? '' : '    已完成 $done/$count'}';
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            color.primary.withOpacity(.13),
            color.primary.withOpacity(.035)
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Padding(
        padding: compact
            ? const EdgeInsets.fromLTRB(16, 5, 8, 5)
            : const EdgeInsets.fromLTRB(18, 14, 8, 12),
        child: Row(children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: compact ? 11 : 12,
                        color: color.primary,
                        fontWeight: FontWeight.w600)),
                SizedBox(height: compact ? 0 : 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(title,
                      style: TextStyle(
                          fontVariations: const [FontVariation('wght', 615)],
                          fontSize: compact ? 19 : 23,
                          color: color.onSurface,
                          fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
          if (!_browse) ...[
            _icon(
                '前一天',
                Icons.chevron_left_rounded,
                _saving || _day == DateTime(1)
                    ? null
                    : () => _jump(_shift(_day, -1))),
            _icon(
                '后一天',
                Icons.chevron_right_rounded,
                _saving || _day == DateTime(9999, 12, 31)
                    ? null
                    : () => _jump(_shift(_day, 1))),
          ],
          _icon(
              _browse || _editing != null ? '返回日程' : '关闭日程',
              _browse || _editing != null
                  ? Icons.arrow_back_rounded
                  : Icons.close_rounded,
              _saving ? null : _back),
        ]),
      ),
    );
  }

  Widget _icon(String text, IconData icon, VoidCallback? action) {
    return IconButton(
      tooltip: text,
      onPressed: action,
      icon: Icon(icon, size: 19),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _controls(ColorScheme color, int visible) {
    final receipt = _postponed;
    final message = _error ??
        _store.message ??
        (_copyOnly && !_saving ? '原记录已变更。当前内容可另存为新日程，不会覆盖原记录。' : null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (message != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(message,
                        style: TextStyle(color: color.error, fontSize: 13)),
                    if (_store.readOnly)
                      TextButton(
                        onPressed: _saving ? null : () => _run(_store.reload),
                        child: const Text('重新加载'),
                      ),
                  ]),
            ),
          ),
        if (_browse) ...[
          TextField(
            key: const ValueKey('agenda-search'),
            controller: _search,
            focusNode: _searchFocus,
            decoration: InputDecoration(
              hintText: '搜索标题、备注或日期',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : _icon('清除搜索', Icons.close_rounded,
                      () => setState(_search.clear)),
            ),
            onChanged: (_) => setState(() {}),
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('$visible 条记录',
                  style: TextStyle(color: color.onSurfaceVariant)),
              Semantics(
                checked: _withDone,
                child: TextButton.icon(
                  onPressed: () => setState(() => _withDone = !_withDone),
                  icon: Icon(
                      _withDone
                          ? Icons.check_box
                          : Icons.check_box_outline_blank,
                      size: 16),
                  label: const Text('包含已完成'),
                ),
              ),
            ],
          ),
        ] else ...[
          Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final offset in [0, 1])
                _jumpChip(offset == 0 ? '今天' : '明天', offset, color),
              if (_editing == null)
                Tooltip(
                  message: '查找所有日期的日程  Ctrl+F',
                  child: TextButton.icon(
                    onPressed: _saving ? null : _browseAll,
                    icon: const Icon(Icons.search_rounded, size: 17),
                    label: const Text('全部待办'),
                  ),
                ),
              if (_mayPostpone)
                TextButton.icon(
                  key: const ValueKey('agenda-postpone'),
                  focusNode: _postponeFocus,
                  onPressed: _saving ? null : _postpone,
                  icon: const Icon(Icons.redo_rounded, size: 17),
                  label: const Text('顺延未完成'),
                ),
            ],
          ),
          if (receipt != null &&
              _editing == null &&
              receipt.source == _day &&
              _store.canUndoPostpone(receipt))
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    '已顺延 ${receipt.pending.length} 项至 ${AgendaEntry.dayKey(receipt.target)}',
                    style: TextStyle(color: color.primary, fontSize: 13),
                  ),
                ),
                TextButton(
                  key: const ValueKey('agenda-undo-postpone'),
                  onPressed: _saving ? null : () => _move(receipt, undo: true),
                  child: const Text('撤销'),
                ),
              ],
            ),
          if (!_store.readOnly || _dirty || _editing != null) ...[
            const SizedBox(height: 6),
            _editor(),
            const SizedBox(height: 10),
          ],
          if (_store.readOnly && !_dirty && _editing == null)
            const SizedBox(height: 8),
        ],
        if (_saving) const LinearProgressIndicator(minHeight: 2),
      ],
    );
  }

  Widget _jumpChip(String label, int offset, ColorScheme color) {
    final selected = _day == _shift(_today, offset);
    return Semantics(
      selected: selected,
      child: TextButton(
        // Resolve at activation, not build time: the dialog may span midnight.
        onPressed: _saving ? null : () => _jump(_shift(_today, offset)),
        style: TextButton.styleFrom(
          backgroundColor: selected ? color.primary.withOpacity(.13) : null,
          minimumSize: const Size(56, 34),
          visualDensity: VisualDensity.compact,
        ),
        child: Text(label),
      ),
    );
  }

  Widget? _counter(
    BuildContext context, {
    required int currentLength,
    required bool isFocused,
    required int? maxLength,
  }) {
    if (maxLength == null || currentLength < maxLength * .9) return null;
    return Text('$currentLength / $maxLength');
  }

  Widget _editor() {
    final editing = _editing != null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _commit,
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Expanded(
              child: TextField(
                autofocus: true,
                focusNode: _nameFocus,
                key: const ValueKey('agenda-title'),
                controller: _title,
                enabled: !_locked,
                maxLength: AgendaEntry.titleLimit,
                buildCounter: _counter,
                textInputAction: TextInputAction.done,
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => _commit(),
                decoration: InputDecoration(
                  hintText: '添加日程，回车保存',
                  labelText: editing ? '日程标题' : null,
                  suffixIcon: _icon(
                      _notes ? '收起备注' : '展开备注',
                      _notes ? Icons.expand_less_rounded : Icons.notes_rounded,
                      _locked ? null : () => setState(() => _notes = !_notes)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: const ValueKey('agenda-save'),
              onPressed: _locked ? null : _commit,
              style: FilledButton.styleFrom(
                  minimumSize: const Size(54, 42),
                  padding: const EdgeInsets.symmetric(horizontal: 12)),
              child: Text(_copyOnly
                  ? '另存'
                  : editing
                      ? '保存'
                      : '添加'),
            ),
          ]),
          if (_notes) ...[
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('agenda-note'),
              controller: _note,
              enabled: !_locked,
              maxLength: AgendaEntry.noteLimit,
              buildCounter: _counter,
              minLines: 1,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: '备注（可选）',
                hintText: 'Ctrl + Enter 保存',
              ),
            ),
          ],
          if (editing) ...[
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('agenda-date'),
                  controller: _date,
                  enabled: !_locked,
                  decoration: const InputDecoration(
                    labelText: '日期',
                    hintText: 'YYYY-MM-DD',
                  ),
                  onChanged: (text) {
                    final day = AgendaEntry.parseDate(text.trim());
                    if (day == null && _error == null) return;
                    setState(() {
                      if (day != null) _day = day;
                      _error = null;
                    });
                  },
                  onSubmitted: (_) => _commit(),
                ),
              ),
              TextButton(
                onPressed: _saving ? null : _cancelEdit,
                child: const Text('取消'),
              ),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _empty(ColorScheme color) {
    final label = _browse
        ? _search.text.trim().isEmpty
            ? _withDone
                ? '还没有日程'
                : '没有未完成的日程'
            : '没有找到匹配的日程'
        : _store.readOnly
            ? '暂无可查看的日程'
            : '这天还没有安排';
    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Column(children: [
        Icon(_browse ? Icons.search_rounded : Icons.event_available_outlined,
            size: 32, color: color.primary.withOpacity(.65)),
        const SizedBox(height: 10),
        Text(label,
            textAlign: TextAlign.center,
            style: TextStyle(color: color.onSurfaceVariant)),
        if (!_browse && !_store.readOnly) ...[
          const SizedBox(height: 4),
          Text('仅保存在本机，不触发闹钟',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: color.onSurfaceVariant)),
        ],
      ]),
    );
  }

  Widget _row(ColorScheme color, AgendaEntry item) {
    final enabled = !_locked && _editing == null;
    final date = AgendaEntry.dayKey(item.date);
    final overdue = !item.done && item.date.isBefore(_today);
    final expanded = _expandedNote == item.id;
    final preview =
        item.note.split('\n').take(3).join('\n').characters.take(48).toString();
    final entry = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_browse)
          TextButton(
            style: TextButton.styleFrom(
              minimumSize: const Size(20, 32),
              padding: const EdgeInsets.symmetric(horizontal: 2),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: _saving ? null : () => _jump(item.date),
            child: Text('$date   ${_weekday(item.date)}',
                style: TextStyle(
                    fontSize: 12,
                    color: overdue ? color.error : color.primary)),
          ),
        Text(item.title,
            style: TextStyle(
              fontVariations: const [FontVariation('wght', 535)],
              fontWeight: FontWeight.w600,
              color: item.done ? color.onSurfaceVariant : color.onSurface,
              decoration: item.done ? TextDecoration.lineThrough : null,
            )),
        if (item.note.isNotEmpty)
          Text(expanded || preview == item.note ? item.note : '$preview…',
              style: TextStyle(
                  fontSize: 13,
                  color: color.onSurfaceVariant,
                  fontWeight: FontWeight.w500)),
        if (preview != item.note)
          TextButton(
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(48, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () =>
                setState(() => _expandedNote = expanded ? null : item.id),
            child: Text(expanded ? '收起全文' : '展开全文'),
          ),
      ],
    );
    return DecoratedBox(
      key: ValueKey('agenda-entry-${item.id}'),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: color.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Checkbox(
            value: item.done,
            semanticLabel: item.title,
            visualDensity: VisualDensity.compact,
            onChanged:
                enabled ? (_) => _run(() => _store.toggle(item.id)) : null,
          ),
          Expanded(
              child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Align(alignment: Alignment.centerLeft, child: entry),
          )),
          _icon(
              '编辑日程', Icons.edit_outlined, enabled ? () => _edit(item) : null),
          _icon('删除日程', Icons.delete_outline_rounded,
              enabled ? () => _delete(item) : null),
        ]),
      ),
    );
  }
}

/// The buttons stay reachable even when a very long note or a large text
/// scale requires scrolling through the preview. Nothing is saved here.
class _PostponePreview extends StatelessWidget {
  const _PostponePreview({required this.plan});
  final AgendaPostponement plan;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      key: const ValueKey('agenda-postpone-preview'),
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      backgroundColor: colors.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Scrollbar(
                  thumbVisibility: true,
                  child: ListView.builder(
                    primary: true,
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
                    itemCount: plan.pending.length + 1,
                    itemBuilder: (context, index) {
                      if (index == 0) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              header: true,
                              namesRoute: true,
                              child: Text('顺延 ${plan.pending.length} 项至次日？',
                                  style: TextStyle(
                                    fontSize: 19,
                                    color: colors.onSurface,
                                    fontVariations: const [
                                      FontVariation('wght', 615)
                                    ],
                                  )),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '${AgendaEntry.dayKey(plan.source)} → ${AgendaEntry.dayKey(plan.target)}',
                              style: TextStyle(color: colors.primary),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '已完成的日程留在原日，次日已有 ${plan.existingCount} 项不受影响。',
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                            const SizedBox(height: 10),
                          ],
                        );
                      }
                      final item = plan.pending[index - 1];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('$index. ${item.title}',
                                style: const TextStyle(fontVariations: [
                                  FontVariation('wght', 535)
                                ])),
                            if (item.note.isNotEmpty)
                              Text(item.note,
                                  style: TextStyle(
                                      color: colors.onSurfaceVariant,
                                      fontSize: 13)),
                          ],
                        ),
                      );
                    },
                  )),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Flexible(
                  child: TextButton(
                    autofocus: true,
                    onPressed: () => Navigator.pop(context, false),
                    child: const FittedBox(
                        fit: BoxFit.scaleDown, child: Text('取消')),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  flex: 2,
                  child: FilledButton(
                    key: const ValueKey('agenda-postpone-confirm'),
                    onPressed: () => Navigator.pop(context, true),
                    style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12)),
                    child: const FittedBox(
                        fit: BoxFit.scaleDown, child: Text('确认顺延')),
                  ),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
