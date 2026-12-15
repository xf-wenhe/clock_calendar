import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/glass_theme.dart';
import '../timing/alarm_controller.dart';
import '../timing/alarm_core.dart';

String _two(int n) => n.toString().padLeft(2, '0');
String _hm(int hour, int minute) => '${_two(hour)}:${_two(minute)}';
String _date(DateTime value) =>
    '${value.month}月${value.day}日 周${'一二三四五六日'[value.weekday - 1]}';

String _repeat(AlarmRule rule) {
  if (rule.repeat == AlarmRepeat.once) return '单次';
  if (rule.repeat == AlarmRepeat.daily) return '每天';
  if (rule.weekdays.length == 7) return '每天';
  if (rule.weekdays.length == 5 && rule.weekdays.every((d) => d <= 5)) {
    return '周一至周五';
  }
  if (rule.weekdays.length == 2 && rule.weekdays.containsAll({6, 7})) {
    return '周六、周日';
  }
  return [
    for (var day = 1; day <= 7; day++)
      if (rule.weekdays.contains(day)) '周${'一二三四五六日'[day - 1]}'
  ].join('、');
}

class AlarmView extends StatelessWidget {
  const AlarmView({super.key, required this.controller});
  final AlarmController controller;

  Future<void> _edit(BuildContext context, [AlarmEntry? alarm]) async {
    final edited = await showDialog<_AlarmDraft>(
      context: context,
      builder: (_) => _AlarmEditor(alarm: alarm, controller: controller),
    );
    if (edited == null || !context.mounted) return;
    if (alarm == null) {
      controller.add(edited.name, edited.rule);
    } else {
      controller.update(alarm.id, edited.name, edited.rule);
    }
  }

  Future<void> _delete(BuildContext context, AlarmEntry alarm) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('删除闹钟？'),
        content:
            Text('${_hm(alarm.rule.hour, alarm.rule.minute)}  ${alarm.name}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirm == true && context.mounted) controller.delete(alarm.id);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final alarms = controller.alarms;
          DateTime? first;
          for (final alarm in alarms) {
            final due = controller.snoozeDueFor(alarm.id);
            for (final at in [if (alarm.enabled) alarm.nextFireAt, due]) {
              if (at != null && (first == null || at.isBefore(first))) {
                first = at;
              }
            }
          }
          final next = first;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
                itemCount: alarms.isEmpty ? 2 : alarms.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 18,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('闹钟',
                                style: TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.bold,
                                )),
                            FilledButton.icon(
                              onPressed: () => _edit(context),
                              icon: const Icon(Icons.add),
                              label: const Text('新建闹钟'),
                            ),
                          ],
                        ),
                        if (next != null) ...[
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 14,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(_hm(next.hour, next.minute),
                                  style: const TextStyle(
                                      fontFamily: GlassTheme.clockFontFamily,
                                      fontSize: 34,
                                      height: 1.15,
                                      color: GlassPalette.accentDeep,
                                      fontWeight: FontWeight.w700)),
                              Text('下次提醒  ·  ${_date(next)}'),
                            ],
                          ),
                        ],
                        const SizedBox(height: 10),
                        const Text('应用完全退出或电脑关机时不会响铃。恢复后仅提醒 5 分钟内漏响的闹钟。',
                            style: TextStyle(
                                fontSize: 12, color: GlassPalette.mutedInk)),
                        if (controller.recoveryCount > 0) ...[
                          const SizedBox(height: 8),
                          Text(
                              '有 ${controller.recoveryCount} 条异常记录已单独保留，不会响铃。请核对闹钟列表。',
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                        ],
                        const SizedBox(height: 14),
                      ],
                    );
                  }
                  if (alarms.isEmpty) {
                    return const Padding(
                      padding: EdgeInsets.symmetric(vertical: 20),
                      child: Column(children: [
                        Icon(Icons.alarm_add_rounded,
                            size: 42, color: GlassPalette.mutedInk),
                        SizedBox(height: 12),
                        Text('暂无闹钟'),
                        SizedBox(height: 6),
                        Text('新建一个单次提醒，或选定每周响铃的日子。',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 13, color: GlassPalette.mutedInk)),
                      ]),
                    );
                  }
                  final alarm = alarms[index - 1];
                  final due = controller.snoozeDueFor(alarm.id);
                  final time = _hm(alarm.rule.hour, alarm.rule.minute);
                  final nextDate = alarm.enabled ? alarm.nextFireAt : null;
                  return Container(
                    key: ValueKey('alarm-${alarm.id}'),
                    padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: GlassPalette.fallbackRaised.withAlpha(165),
                      border: Border.all(color: GlassPalette.edgeSoft),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Switch(
                                value: alarm.enabled,
                                onChanged: (v) =>
                                    controller.setEnabled(alarm.id, v)),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('$time   ${alarm.name}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700)),
                                Text(
                                    [
                                      _repeat(alarm.rule),
                                      if (nextDate != null)
                                        _date(nextDate)
                                      else if (due != null)
                                        '贪睡中'
                                      else
                                        '已关闭'
                                    ].join('  ·  '),
                                    style: const TextStyle(
                                        fontSize: 13,
                                        color: GlassPalette.mutedInk)),
                              ],
                            )),
                            IconButton(
                                tooltip: '编辑',
                                onPressed: () => _edit(context, alarm),
                                icon: const Icon(Icons.edit_outlined)),
                            IconButton(
                                tooltip: '删除',
                                onPressed: () => _delete(context, alarm),
                                icon: const Icon(Icons.delete_outline)),
                          ]),
                          if (due != null)
                            Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                    '贪睡至 ${_date(due)} ${_hm(due.hour, due.minute)}'),
                                TextButton(
                                    onPressed: () =>
                                        controller.cancelSnooze(alarm.id),
                                    child: const Text('取消贪睡')),
                              ],
                            ),
                        ]),
                  );
                },
              ),
            ),
          );
        },
      );
}

class _AlarmDraft {
  const _AlarmDraft(this.name, this.rule);
  final String name;
  final AlarmRule rule;
}

class _AlarmEditor extends StatefulWidget {
  const _AlarmEditor({required this.alarm, required this.controller});
  final AlarmEntry? alarm;
  final AlarmController controller;
  @override
  State<_AlarmEditor> createState() => _AlarmEditorState();
}

class _AlarmEditorState extends State<_AlarmEditor> {
  late final TextEditingController _name;
  late final TextEditingController _hours;
  late final TextEditingController _minutes;
  late AlarmRepeat _repeat;
  final Set<int> _days = {};
  bool _validate = false;

  @override
  void initState() {
    super.initState();
    final original = widget.alarm;
    final now = widget.controller.referenceTime;
    _name = TextEditingController(text: original?.name ?? '');
    _hours = TextEditingController(text: _two(original?.rule.hour ?? now.hour));
    _minutes =
        TextEditingController(text: _two(original?.rule.minute ?? now.minute));
    _repeat = original?.rule.repeat ?? AlarmRepeat.once;
    _days.addAll(original?.rule.weekdays ?? const <int>{});
  }

  @override
  void dispose() {
    _hours.dispose();
    _minutes.dispose();
    _name.dispose();
    super.dispose();
  }

  Widget _field(String label, TextEditingController editor) => TextField(
        controller: editor,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(2)
        ],
        decoration: InputDecoration(labelText: label),
        onChanged: (_) => setState(() {}),
      );

  void _choose(Set<int> selected) {
    setState(() {
      _days
        ..clear()
        ..addAll(selected);
    });
  }

  AlarmRule? _readRule() {
    final h = int.tryParse(_hours.text);
    final m = int.tryParse(_minutes.text);
    return h != null && h >= 0 && h <= 23 && m != null && m >= 0 && m <= 59
        ? AlarmRule(hour: h, minute: m, repeat: _repeat, weekdays: _days)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final rule = _readRule();
    final noDays = _repeat == AlarmRepeat.weekdays && _days.isEmpty;
    final next = rule?.nextOccurrence(widget.controller.referenceTime);
    final old = widget.alarm;
    return AlertDialog(
      title: Text(old == null ? '新建闹钟' : '编辑闹钟'),
      scrollable: true,
      content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                  controller: _name,
                  maxLength: 40,
                  decoration: const InputDecoration(labelText: '名称')),
              Row(children: [
                Expanded(child: _field('时', _hours)),
                const SizedBox(width: 16),
                Expanded(child: _field('分', _minutes)),
              ]),
              const SizedBox(height: 6),
              if (rule == null && _validate)
                Text('时间须在 00:00 至 23:59 之间',
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              DropdownButton<AlarmRepeat>(
                value: _repeat,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: AlarmRepeat.once, child: Text('单次')),
                  DropdownMenuItem(value: AlarmRepeat.daily, child: Text('每天')),
                  DropdownMenuItem(
                      value: AlarmRepeat.weekdays, child: Text('指定星期')),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _repeat = value);
                },
              ),
              if (_repeat == AlarmRepeat.weekdays) ...[
                Wrap(spacing: 4, children: [
                  TextButton(
                      onPressed: () => _choose({1, 2, 3, 4, 5}),
                      child: const Text('周一至周五')),
                  TextButton(
                      onPressed: () => _choose({6, 7}),
                      child: const Text('仅周末')),
                ]),
                Wrap(spacing: 4, children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text('周${'一二三四五六日'[d - 1]}'),
                      selected: _days.contains(d),
                      onSelected: (value) => setState(() {
                        if (value) {
                          _days.add(d);
                        } else {
                          _days.remove(d);
                        }
                      }),
                    ),
                ]),
                if (noDays)
                  Text('请至少选择一天',
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ],
              if (next != null)
                Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                        '${old?.enabled == false ? "启用后" : "下次提醒"}  ·  ${_date(next)} ${_hm(next.hour, next.minute)}',
                        style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: GlassPalette.accentDeep))),
              if (old != null && widget.controller.snoozeDueFor(old.id) != null)
                const Text('更改时间或重复规则会取消这次贪睡。'),
            ],
          )),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
            onPressed: noDays
                ? null
                : () {
                    // Text edits can be committed before the next preview frame.
                    final current = _readRule();
                    if (current == null ||
                        current.nextOccurrence(
                                widget.controller.referenceTime) ==
                            null) {
                      setState(() => _validate = true);
                      return;
                    }
                    Navigator.pop(context, _AlarmDraft(_name.text, current));
                  },
            child: const Text('保存')),
      ],
    );
  }
}
