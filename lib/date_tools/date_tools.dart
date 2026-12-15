import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'civil_date.dart';

/// Returns a civil date only after the user explicitly chooses the calendar.
/// Pass its year/month/day to the calendar as-is; this isn't a UTC instant.
Future<DateTime?> showDateToolsDialog(
  BuildContext context, {
  DateTime? initialDate,
  DateTime Function()? now,
}) =>
    showDialog<DateTime>(
      context: context,
      builder: (_) => _DateToolsDialog(initialDate: initialDate, now: now),
    );

const _regular = [FontVariation('wght', 455)];
const _bold = [FontVariation('wght', 620)];

class _DateToolsDialog extends StatefulWidget {
  const _DateToolsDialog({this.initialDate, this.now});

  final DateTime? initialDate;
  final DateTime Function()? now;

  @override
  State<_DateToolsDialog> createState() => _DateToolsDialogState();
}

class _DateToolsDialogState extends State<_DateToolsDialog> {
  final _start = TextEditingController();
  final _target = TextEditingController();
  final _amount = TextEditingController();
  late final _inputs = Listenable.merge([_start, _target, _amount]);
  final _first = FocusNode();
  final _second = FocusNode();
  final _scroll = ScrollController();
  final _summary = GlobalKey();
  bool _offset = false;

  DateTime get _today => CivilDate.day(widget.now?.call() ?? DateTime.now());
  DateTime? get _from => CivilDate.parse(_start.text);
  int? get _days => CivilDate.parseDays(_amount.text);

  CivilSpan? get _span {
    if (_composing) return null;
    final start = _from;
    if (start == null) return null;
    final amount = _days;
    final target = !_offset
        ? CivilDate.parse(_target.text)
        : amount == null
            ? null
            : CivilDate.shift(start, amount);
    return target == null ? null : CivilSpan(start, target);
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.initialDate;
    final today = _today;
    _setPair(initial != null && CivilDate.allowed(initial)
        ? initial
        : CivilDate.allowed(today)
            ? today
            : CivilDate.first);
  }

  void _setPair(DateTime start) {
    final next = CivilDate.shift(start, 1);
    _start.text = CivilDate.format(start);
    _target.text = CivilDate.format(next ?? start);
    _amount.text = next == null ? '0' : '+1';
  }

  void _reset() {
    final today = _today;
    if (!CivilDate.allowed(today)) return;
    _setPair(today);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _mode(bool offset) {
    if (_offset == offset || _composing) return;
    final span = _span;
    setState(() {
      // Carry valid work across the two views, not a stale result.
      if (span != null) {
        if (offset) {
          _amount.text = _signed(span.signedDays);
        } else {
          _target.text = CivilDate.format(span.target);
        }
      }
      _offset = offset;
    });
  }

  String _signed(int days) => days > 0 ? '+$days' : '$days';

  void _swap() {
    final span = _span;
    if (span == null) return;
    _start.text = CivilDate.format(span.target);
    _target.text = CivilDate.format(span.start);
  }

  bool _pending(TextEditingController input) {
    final range = input.value.composing;
    return range.isValid && !range.isCollapsed;
  }

  // A focus change alone does not mean the IME has committed a candidate.
  bool get _composing =>
      _pending(_start) || _pending(_offset ? _amount : _target);

  void _submit(bool first) {
    if (_composing) return;
    if (first) {
      if (_from == null) return;
      _second.requestFocus();
      final input = _offset ? _amount : _target;
      input.selection =
          TextSelection(baseOffset: 0, extentOffset: input.text.length);
      return;
    }
    if (_span == null) return;
    _second.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final current = _summary.currentContext;
      if (mounted && current != null) {
        // The card itself may exceed the viewport at 200% text scale.
        // Reveal the computed date before its supporting totals.
        Scrollable.ensureVisible(current);
      }
    });
  }

  void _openCalendar() {
    // Re-read including composition state rather than capturing a stale result.
    final span = _span;
    if (span != null && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(span.target);
    }
  }

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    _start.dispose();
    _target.dispose();
    _amount.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _title(bool narrow) {
    final enabled = CivilDate.allowed(_today);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 8, 6),
      child: Row(children: [
        if (!narrow) ...[
          Icon(Icons.date_range_rounded,
              color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 9),
        ],
        Expanded(
            child: Text('日期计算',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: narrow ? 17 : 21, fontVariations: _bold))),
        if (narrow)
          IconButton(
              key: const Key('dates-reset'),
              tooltip: '回到今天',
              onPressed: enabled ? _reset : null,
              icon: const Icon(Icons.today_rounded))
        else
          TextButton.icon(
              key: const Key('dates-reset'),
              onPressed: enabled ? _reset : null,
              icon: const Icon(Icons.today_rounded, size: 18),
              label: const Text('回到今天',
                  style: TextStyle(fontVariations: _regular))),
        IconButton(
            tooltip: '关闭日期计算',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded)),
      ]),
    );
  }

  Widget _modeButton(String label, bool offset) {
    final colors = Theme.of(context).colorScheme;
    final active = _offset == offset;
    return ChoiceChip(
      label: Text(label),
      selected: active,
      selectedColor: colors.primary,
      checkmarkColor: colors.onPrimary,
      labelStyle: TextStyle(
          fontVariations: _bold,
          color: active ? colors.onPrimary : colors.onSurface),
      onSelected: _composing ? null : (_) => _mode(offset),
    );
  }

  Widget _entry(
      {required String name,
      required String label,
      required TextEditingController input,
      String? error,
      bool first = false,
      bool signed = false}) {
    return TextField(
      key: Key('dates-$name'),
      controller: input,
      focusNode: first ? _first : _second,
      style: const TextStyle(fontSize: 17, fontVariations: _regular),
      keyboardType: signed
          ? const TextInputType.numberWithOptions(signed: true)
          : TextInputType.datetime,
      textInputAction: first ? TextInputAction.next : TextInputAction.done,
      autocorrect: false,
      enableSuggestions: false,
      onEditingComplete: () {},
      onSubmitted: (_) => _submit(first),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontVariations: _regular),
        errorText: _pending(input) ? null : error,
        errorMaxLines: 4,
        errorStyle: TextStyle(
            fontVariations: _regular,
            color: Theme.of(context).colorScheme.error),
        hintText: signed ? '例如 +30 或 -7' : '年-月-日',
      ),
    );
  }

  Widget _dateField(bool first) {
    final input = first ? _start : _target;
    final date = CivilDate.parse(input.text);
    final key = first ? 'start' : 'target';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _entry(
          name: key,
          input: input,
          first: first,
          label: first ? '起始日期' : '目标日期',
          error: date == null ? '请输入有效日期，如 2024-02-29' : null),
      Wrap(
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final i in [0, 1])
              TextButton(
                key: Key('dates-$key-$i'),
                onPressed: CivilDate.shift(_today, i) == null
                    ? null
                    : () {
                        final preset = CivilDate.shift(_today, i);
                        if (preset != null) {
                          input.text = CivilDate.format(preset);
                        }
                      },
                child: Text(i == 0 ? '今天' : '明天',
                    semanticsLabel:
                        '${first ? '起始日期' : '目标日期'}设为${i == 0 ? '今天' : '明天'}',
                    style: const TextStyle(fontVariations: _regular)),
              ),
            if (date != null)
              Text(CivilDate.weekday(date),
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontVariations: _regular)),
          ]),
    ]);
  }

  Widget _daysField() {
    final start = _from;
    final days = _days;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _entry(
          name: 'days',
          label: '偏移天数',
          input: _amount,
          signed: true,
          error: days == null
              ? '请输入整数，如 +30 或 -7'
              : start != null && CivilDate.shift(start, days) == null
                  ? '推算结果超出 1900 至 2100 年'
                  : null),
      Wrap(spacing: 4, children: [
        for (final preset in [-7, 7, 30])
          TextButton(
            key: Key('dates-offset-$preset'),
            onPressed: start == null || CivilDate.shift(start, preset) == null
                ? null
                : () => _amount.text = _signed(preset),
            child: Text('${_signed(preset)} 天',
                style: const TextStyle(fontVariations: _regular)),
          ),
      ]),
    ]);
  }

  // onChanged misses commits that preserve the text and change only the
  // composing range. Listen to the full editing values instead.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _inputs,
        builder: (context, _) => _dialog(context),
      );

  Widget _dialog(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final span = _span;
    final hint = TextStyle(
        fontSize: 13, fontVariations: _regular, color: colors.onSurfaceVariant);
    return Dialog(
      key: const Key('chrono-date-tools'),
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 650, maxHeight: 680),
        child: Focus(
          skipTraversal: true,
          onKeyEvent: (_, event) =>
              _composing && event.logicalKey == LogicalKeyboardKey.escape
                  ? KeyEventResult.skipRemainingHandlers
                  : KeyEventResult.ignored,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _title(MediaQuery.sizeOf(context).width < 220 + 160 * scale),
            Flexible(
                child: Scrollbar(
              controller: _scroll,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                child: LayoutBuilder(builder: (context, size) {
                  final width = size.maxWidth >= 495 * scale
                      ? (size.maxWidth - 14) / 2
                      : size.maxWidth;
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                            spacing: 8,
                            runSpacing: 5,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _modeButton('日期相隔', false),
                              _modeButton('推算日期', true),
                              if (!_offset)
                                TextButton.icon(
                                    onPressed: span == null ? null : _swap,
                                    icon: const Icon(Icons.swap_horiz_rounded),
                                    label: const Text('对调起止',
                                        style: TextStyle(
                                            fontVariations: _regular))),
                            ]),
                        const SizedBox(height: 6),
                        Text(
                            _offset
                                ? '范围 1900–2100 年。正数向后，负数向前，0 为当天。'
                                : '范围 1900–2100 年。可输入 2024-02-29 或 20240229。',
                            style: hint),
                        const SizedBox(height: 16),
                        Wrap(spacing: 14, runSpacing: 12, children: [
                          SizedBox(width: width, child: _dateField(true)),
                          SizedBox(
                              width: width,
                              child:
                                  _offset ? _daysField() : _dateField(false)),
                        ]),
                        const SizedBox(height: 8),
                        if (span != null)
                          _Result(key: _summary, span: span, offset: _offset)
                        else
                          Text(_composing ? '请先确认输入法中的文字。' : '请先修正输入再计算。',
                              style: const TextStyle(fontVariations: _regular)),
                        const SizedBox(height: 10),
                        Text('按先后顺序，不含较早日，含较晚日；同一天计 0 天。', style: hint),
                        Text('周一至周五的天数未扣除法定节假日，也不计周末调休上班。', style: hint),
                        const SizedBox(height: 12),
                        Align(
                            alignment: Alignment.centerRight,
                            child: FilledButton.icon(
                              key: const Key('dates-open-calendar'),
                              onPressed: span == null ? null : _openCalendar,
                              icon: const Icon(Icons.calendar_today_rounded,
                                  size: 17),
                              label: const Text('在日历中查看'),
                            )),
                      ]);
                }),
              ),
            )),
          ]),
        ),
      ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required super.key, required this.span, required this.offset});
  final CivilSpan span;
  final bool offset;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final date =
        '${CivilDate.format(span.target)} ${CivilDate.weekday(span.target)}';
    final signed = span.signedDays;
    final difference = signed == 0
        ? '目标与起始同日（0 天）'
        : '目标比起始${signed > 0 ? '晚' : '早'} ${span.days} 天（${signed > 0 ? '+' : ''}$signed）';
    final detail = TextStyle(
        fontSize: 14, fontVariations: _regular, color: colors.onPrimary);
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
            color: colors.primary, borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(offset ? '推算结果' : '目标日期 · $date', style: detail),
            Text(offset ? date : '相隔 ${span.days} 天',
                style: detail.copyWith(
                    fontSize: offset ? 22 : 26, fontVariations: _bold)),
            Text(difference, style: detail),
            Divider(color: colors.onPrimary.withOpacity(.35), height: 20),
            Wrap(spacing: 24, runSpacing: 4, children: [
              Text('周一至周五：${span.weekdays} 天', style: detail),
              Text('周末：${span.weekendDays} 天', style: detail),
            ]),
          ]),
        ),
      ),
    );
  }
}
