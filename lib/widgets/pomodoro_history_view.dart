import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../pomodoro/focus_summary.dart';
import '../pomodoro/pomodoro_controller.dart';
import '../pomodoro/pomodoro_history.dart';
import '../services/clipboard_writer.dart';

const _bodyAxis = [FontVariation('wght', 440)];
const _headingAxis = [FontVariation('wght', 600)];
const _body = TextStyle(fontVariations: _bodyAxis);

String _date(DateTime d) => '${d.month} 月 ${d.day} 日';

const _labels = ['一', '二', '三', '四', '五', '六', '日'];

class PomodoroToday extends StatelessWidget {
  const PomodoroToday(
      {super.key, required this.controller, required this.onSettings});
  final PomodoroController controller;
  final VoidCallback onSettings;

  void _open(BuildContext context, DateTime day) {
    showDialog<void>(
      context: context,
      builder: (_) => _HistoryDialog(controller: controller, initialDay: day),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final today = controller.focusDay(controller.today);
    final goal = controller.dailyGoal;
    final enabled = controller.recordsFocus;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colors.surface.withOpacity(.91),
            colors.surface.withOpacity(.54)
          ],
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: colors.surface.withOpacity(.83)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                  child: Text('今日专注',
                      style: TextStyle(
                          fontSize: 16,
                          fontVariations: _headingAxis,
                          color: colors.onSurface))),
              IconButton(
                onPressed: () => _open(context, today.date),
                tooltip: '专注记录',
                icon: const Icon(Icons.history_rounded, size: 20),
              ),
            ]),
            if (!enabled)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    onPressed: onSettings,
                    icon: const Icon(Icons.pause_circle_outline),
                    label: const Text('已暂停记录 · 前往设置')),
              )
            else ...[
              Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(focusDurationLabel(today.duration),
                        style: TextStyle(
                            fontSize: 25,
                            fontVariations: _headingAxis,
                            color: colors.primary)),
                    Text(
                        today.count >= goal
                            ? '已达标 · ${today.count} 次'
                            : '已完成 ${today.count} / $goal 次',
                        style: TextStyle(
                            color: colors.onSurfaceVariant,
                            fontSize: 13,
                            fontVariations: _bodyAxis)),
                  ]),
              const SizedBox(height: 10),
              ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    minHeight: 5,
                    value: math.min(1.0, today.count / goal),
                    color: colors.primary,
                    backgroundColor: colors.primary.withOpacity(.13),
                    semanticsLabel: '每日目标',
                    semanticsValue: '已完成 ${today.count} 次，目标 $goal 次',
                  )),
              if (controller.settings.autoStartPomodoros)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('自动轮转计入，长时间中断的阶段除外。',
                      style: TextStyle(
                          fontVariations: _bodyAxis,
                          color: colors.onSurfaceVariant,
                          fontSize: 13)),
                ),
            ],
            const SizedBox(height: 12),
            _Week(
                controller: controller,
                end: today.date,
                selected: today.date,
                onTap: (day) => _open(context, day)),
          ],
        ),
      ),
    );
  }
}

class _Week extends StatelessWidget {
  const _Week(
      {required this.controller,
      required this.end,
      required this.selected,
      required this.onTap});
  final PomodoroController controller;
  final DateTime end, selected;
  final ValueChanged<DateTime> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final days = [
      for (var i = 6; i >= 0; i--)
        controller.focusDay(end.subtract(Duration(days: i)))
    ];
    final peak = days.fold<int>(
        1, (prior, day) => math.max(prior, day.duration.inMilliseconds));
    return Row(children: [
      for (final day in days)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Material(
              color: day.date == selected
                  ? colors.primary.withOpacity(.10)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(9),
              child: Tooltip(
                message:
                    '${_date(day.date)}，${day.count} 次，${focusDurationLabel(day.duration)}',
                child: Semantics(
                  selected: day.date == selected,
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: () => onTap(day.date),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        children: [
                          SizedBox(
                              height: 32,
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: Container(
                                  width: 10,
                                  height: day.count == 0
                                      ? 3
                                      : 4 +
                                          28 *
                                              day.duration.inMilliseconds /
                                              peak,
                                  decoration: BoxDecoration(
                                      color: day.count == 0
                                          ? colors.onSurfaceVariant
                                              .withOpacity(.23)
                                          : day.date == selected
                                              ? colors.primary
                                              : colors.secondary,
                                      borderRadius: BorderRadius.circular(6)),
                                ),
                              )),
                          const SizedBox(height: 4),
                          FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                day.date == controller.today
                                    ? '今'
                                    : _labels[day.date.weekday - 1],
                                style: TextStyle(
                                    color: day.date == selected
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                    fontSize: 12,
                                    fontVariations: day.date == selected
                                        ? _headingAxis
                                        : _bodyAxis),
                              )),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

// Sharing has no dependency on task data, persistence or the timer. Replacing
// this widget's key invalidates old feedback when dates or totals change.
class _SummaryActions extends StatefulWidget {
  const _SummaryActions({required super.key, this.day, this.week});
  final String? day, week;

  @override
  State<_SummaryActions> createState() => _SummaryActionsState();
}

class _SummaryActionsState extends State<_SummaryActions> {
  // Even if the dialog is closed and reopened, at most one platform write
  // can be pending. Only the busy flag lives beyond the dialog, not its text.
  static final _writing = ValueNotifier<bool>(false);
  Timer? _timer;
  String? _feedback;
  String? _manual;

  void _reset() {
    _timer?.cancel();
    _feedback = null;
    _manual = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context)?.isCurrent != true) _reset();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _copy(String summary, String confirmation) async {
    if (!mounted ||
        _writing.value ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _reset();
    _writing.value = true;
    var failed = false;
    try {
      await writeClipboardText(summary);
    } on PlatformException {
      failed = true;
    } on MissingPluginException {
      failed = true;
    } finally {
      _writing.value = false;
    }
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    setState(() {
      _feedback = failed ? '复制失败，请重试或手动选择下方文字。' : confirmation;
      _manual = failed ? summary : null;
    });
    if (!failed) {
      _timer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(_reset);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: _writing,
      builder: (context, busy, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 8, runSpacing: 2, children: [
            OutlinedButton.icon(
                onPressed: busy || widget.day == null
                    ? null
                    : () => _copy(widget.day!, '已复制当天摘要'),
                icon: const Icon(Icons.content_copy_rounded, size: 16),
                label: const Text('复制当天摘要')),
            OutlinedButton.icon(
                onPressed: busy || widget.week == null
                    ? null
                    : () => _copy(widget.week!, '已复制这 7 天的摘要'),
                icon: const Icon(Icons.date_range_rounded, size: 16),
                label: const Text('复制这 7 天')),
          ]),
          Semantics(
            liveRegion: _feedback != null,
            child: Text(
              _feedback ?? (busy ? '正在复制…' : '为保护隐私，摘要不含任务名称。'),
              style: TextStyle(
                  fontSize: 12,
                  fontVariations: _bodyAxis,
                  color:
                      _manual != null ? colors.error : colors.onSurfaceVariant),
            ),
          ),
          if (_manual != null) SelectableText(_manual!, style: _body),
        ],
      ),
    );
  }
}

class _HistoryDialog extends StatefulWidget {
  const _HistoryDialog({required this.controller, required this.initialDay});
  final PomodoroController controller;
  final DateTime initialDay;
  @override
  State<_HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends State<_HistoryDialog> {
  late DateTime _day = widget.initialDay;

  Future<void> _clear() async {
    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              scrollable: true,
              title: const Text('清除专注记录？'),
              content:
                  const Text('将删除所有本地专注明细与每日统计。正在运行的计时、本轮进度和任务保持不变。此操作无法撤销。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('取消')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('清除记录')),
              ],
            ));
    if (confirm == true && mounted) widget.controller.clearFocusRecords();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final controller = widget.controller;
    return AnimatedBuilder(
        animation: controller,
        builder: (_, __) {
          final now = controller.today;
          final offset = now.difference(_day).inDays;
          final day =
              offset < 0 || offset >= PomodoroHistory.dayLimit ? now : _day;
          final week = now.difference(day).inDays ~/ 7;
          final end = now.subtract(Duration(days: week * 7));
          final start = end.subtract(const Duration(days: 6));
          final record = controller.focusDay(day);
          final entries = controller.focusEntries(day);
          final titles = {
            for (final task in controller.tasks) task.id: task.title
          };
          final days = List.generate(7,
              (index) => controller.focusDay(start.add(Duration(days: index))));
          final total =
              days.fold<Duration>(Duration.zero, (sum, d) => sum + d.duration);
          final dayText = focusSummary([record], today: now);
          final weekText = focusSummary(days, today: now);
          final compact = MediaQuery.sizeOf(context).width < 480;
          return AlertDialog(
            insetPadding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 40, vertical: 12),
            contentPadding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
            content: SizedBox(
              width: 430,
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(children: [
                      Expanded(
                          child: Text('专注记录',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(fontVariations: _headingAxis))),
                      IconButton(
                          onPressed: controller.hasFocusRecords ? _clear : null,
                          tooltip: '清除专注记录',
                          icon: const Icon(Icons.delete_outline)),
                    ]),
                    const SizedBox(height: 12),
                    Row(children: [
                      IconButton(
                          onPressed: week < PomodoroHistory.dayLimit ~/ 7 - 1
                              ? () => setState(() =>
                                  _day = day.subtract(const Duration(days: 7)))
                              : null,
                          icon: const Icon(Icons.chevron_left),
                          tooltip: '上一周'),
                      Expanded(
                          child: Text(
                              '${start.month}/${start.day} – ${end.month}/${end.day}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  fontVariations: _headingAxis))),
                      IconButton(
                          onPressed: week > 0
                              ? () => setState(
                                  () => _day = day.add(const Duration(days: 7)))
                              : null,
                          icon: const Icon(Icons.chevron_right),
                          tooltip: '下一周'),
                    ]),
                    Text('这 7 天合计 ${focusDurationLabel(total)}',
                        style: TextStyle(
                            fontSize: 13,
                            fontVariations: _bodyAxis,
                            color: colors.onSurfaceVariant),
                        textAlign: TextAlign.center),
                    const SizedBox(height: 8),
                    _Week(
                        controller: controller,
                        end: end,
                        selected: day,
                        onTap: (d) => setState(() => _day = d)),
                    const Divider(height: 26),
                    Text(
                        '${_date(day)} · ${record.count} 次 · ${focusDurationLabel(record.duration)}',
                        style: TextStyle(
                            color: colors.primary,
                            fontVariations: _headingAxis)),
                    const SizedBox(height: 6),
                    _SummaryActions(
                      key: ValueKey((day, end, dayText, weekText)),
                      day: dayText,
                      week: weekText,
                    ),
                    const SizedBox(height: 10),
                    if (record.count == 0)
                      const Text('这天没有已记录的专注时段。', style: _body),
                    for (final entry in entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Wrap(spacing: 14, runSpacing: 2, children: [
                          Text(entry.timeLabel,
                              style:
                                  const TextStyle(fontVariations: _bodyAxis)),
                          Text(focusDurationLabel(entry.duration),
                              style: _body),
                          Text(
                              entry.taskId == null
                                  ? '自由专注'
                                  : titles[entry.taskId] ?? '已移除的任务',
                              style: TextStyle(
                                  fontVariations: _bodyAxis,
                                  color: colors.onSurfaceVariant)),
                        ]),
                      ),
                    if (record.count > entries.length)
                      Text('另有 ${record.count - entries.length} 次只保留统计。',
                          style: _body),
                    const Divider(height: 26),
                    Text(
                        '仅统计完成的专注阶段，含自动轮转，不代表实际在场时间。计时中断超过 1 分钟的阶段不计。按完成日和结束时所选任务归类，显示任务当前名称。',
                        style: TextStyle(
                            fontSize: 12,
                            fontVariations: _bodyAxis,
                            height: 1.6,
                            color: colors.onSurfaceVariant)),
                    const SizedBox(height: 6),
                    Text(
                        '本机保存近 ${PomodoroHistory.dayLimit} 天的统计与其中最近 ${PomodoroHistory.detailLimit} 条明细。',
                        style: TextStyle(
                            fontSize: 12,
                            fontVariations: _bodyAxis,
                            color: colors.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
            actions: [
              if (day != now)
                TextButton(
                    onPressed: () => setState(() => _day = now),
                    child: const Text('回到今天', style: _body)),
              FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('关闭')),
            ],
          );
        });
  }
}
