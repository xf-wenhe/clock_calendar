import 'dart:math' as math;
import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../pomodoro/pomodoro_controller.dart';
import '../pomodoro/pomodoro_history.dart';
import '../pomodoro/pomodoro_phase.dart';
import '../pomodoro/settings_state.dart';
import '../theme/glass_theme.dart';
import 'pomodoro_history_view.dart';

// Explicit axes keep the bundled Noto variable face legible on Windows.
const _bodyAxis = [FontVariation('wght', 440)];
const _headingAxis = [FontVariation('wght', 600)];
const _body = TextStyle(fontVariations: _bodyAxis);

class PomodoroView extends StatefulWidget {
  const PomodoroView(
      {super.key, required this.controller, this.persistenceNotice});
  final PomodoroController controller;
  final String? persistenceNotice;
  @override
  State<PomodoroView> createState() => _PomodoroViewState();
}

class _PomodoroViewState extends State<PomodoroView> {
  final _task = TextEditingController();
  final _taskFocus = FocusNode();
  final _planner = ScrollController();

  @override
  void dispose() {
    _task.dispose();
    _taskFocus.dispose();
    _planner.dispose();
    super.dispose();
  }

  void _addTask() {
    if (_task.text.trim().isEmpty) {
      _taskFocus.requestFocus();
      return;
    }
    widget.controller.addTask(_task.text);
    _task.clear();
    _taskFocus.requestFocus();
  }

  void _showTimer(bool wide) {
    _taskFocus.unfocus();
    if (wide || !_planner.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context)) {
      _planner.jumpTo(0);
    } else {
      _planner.animateTo(0,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic);
    }
  }

  Widget _taskEditor(bool wide) {
    final c = widget.controller;
    void quickStart() {
      final value = _task.value;
      if (!c.canStartTask ||
          value.text.trim().isEmpty ||
          (value.isComposingRangeValid && !value.composing.isCollapsed)) {
        return;
      }
      c.addTask(value.text, andStart: true);
      _task.clear();
      _showTimer(wide);
    }

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            quickStart,
        const SingleActivator(LogicalKeyboardKey.numpadEnter, control: true):
            quickStart,
      },
      child: TextField(
          controller: _task,
          style: _body,
          focusNode: _taskFocus,
          textInputAction: TextInputAction.done,
          maxLength: 80,
          decoration: InputDecoration(
              labelText: '新任务',
              labelStyle: _body,
              counterText: '',
              suffixIcon: Row(mainAxisSize: MainAxisSize.min, children: [
                if (c.canStartTask)
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _task,
                    builder: (_, value, __) => value.text.trim().isEmpty
                        ? const SizedBox.shrink()
                        : IconButton(
                            tooltip: '添加并开始 · Ctrl+Enter',
                            onPressed: quickStart,
                            icon: Icon(Icons.play_circle_outline_rounded,
                                color: Theme.of(context).colorScheme.primary)),
                  ),
                IconButton(
                    tooltip: '新增任务',
                    onPressed: _addTask,
                    icon: const Icon(Icons.add_circle_outline)),
              ])),
          onSubmitted: (_) => _addTask()),
    );
  }

  Future<void> _rename(PomodoroTask task) async {
    final controller = widget.controller;
    final text = TextEditingController(text: task.title);
    final route = DialogRoute<void>(
        context: context,
        builder: (ctx) {
          void save() {
            if (text.text.trim().isEmpty) return;
            controller.renameTask(task.id, text.text);
            Navigator.pop(ctx);
          }

          return AlertDialog(
            scrollable: true,
            title: const Text('编辑任务'),
            content: TextField(
              controller: text,
              style: _body,
              autofocus: true,
              maxLength: 80,
              onSubmitted: (_) => save(),
              decoration:
                  const InputDecoration(labelText: '任务名称', labelStyle: _body),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消', style: _body)),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: text,
                builder: (context, value, _) => FilledButton(
                  onPressed: value.text.trim().isEmpty ? null : save,
                  child: const Text('保存'),
                ),
              ),
            ],
          );
        });
    await Navigator.of(context).push(route);
    await route.completed;
    text.dispose();
  }

  Future<void> _delete(PomodoroTask task) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              scrollable: true,
              title: const Text('删除任务？'),
              content: Text('将移除「${task.title}」。计时和已完成的专注时长不会改变。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('取消', style: _body)),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('删除')),
              ],
            ));
    if (confirmed == true && mounted) widget.controller.deleteTask(task.id);
  }

  Future<void> _settings() async {
    final c = widget.controller, cfg = c.settings;
    final work = TextEditingController(text: '${cfg.workDurationMinutes}'),
        short = TextEditingController(text: '${cfg.shortBreakDurationMinutes}'),
        long = TextEditingController(text: '${cfg.longBreakDurationMinutes}'),
        interval =
            TextEditingController(text: '${cfg.sessionsBeforeLongBreak}'),
        goal = TextEditingController(text: '${c.dailyGoal}');
    var autoBreak = cfg.autoStartBreaks;
    var autoWork = cfg.autoStartPomodoros;
    var record = c.recordsFocus;
    final form = GlobalKey<FormState>();
    final fields = {
      for (final editor in [work, short, long, interval, goal])
        editor: GlobalKey<FormFieldState<String>>(),
    };

    void revealError() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final key in fields.values) {
          final field = key.currentState;
          if (field == null || !field.hasError) continue;
          Scrollable.ensureVisible(field.context, alignment: .3);
          break;
        }
      });
    }

    Widget field(String label, TextEditingController t, {int maximum = 1440}) =>
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: TextFormField(
            key: fields[t],
            style: _body,
            controller: t,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4)
            ],
            decoration: InputDecoration(
                labelText: label, labelStyle: _body, errorMaxLines: 3),
            validator: (text) {
              final value = int.tryParse(text ?? '');
              if (value == null || value < 1 || value > maximum) {
                return '请输入 1–$maximum';
              }
              return null;
            },
          ),
        );
    final route = DialogRoute<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (context, update) {
        final paired = MediaQuery.sizeOf(context).width >= 540 &&
            MediaQuery.textScalerOf(context).scale(14) <= 17;
        Widget pair(Widget first, Widget second) => paired
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: first),
                const SizedBox(width: 16),
                Expanded(child: second),
              ])
            : Column(children: [first, second]);
        Widget toggle(String label, bool value, ValueChanged<bool> onChanged) =>
            InkWell(
              onTap: () => onChanged(!value),
              child: Row(children: [
                Expanded(child: Text(label, style: _body)),
                Switch(value: value, onChanged: onChanged),
              ]),
            );
        return AlertDialog(
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          contentPadding: const EdgeInsets.fromLTRB(22, 12, 22, 0),
          content: SizedBox(
            width: paired ? 460 : 380,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('番茄钟设置',
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontVariations: _headingAxis)),
                      pair(field('专注时长（分钟）', work), field('短休息（分钟）', short)),
                      pair(field('长休息（分钟）', long),
                          field('长休息间隔（次）', interval, maximum: 20)),
                      const SizedBox(height: 8),
                      toggle('专注结束自动休息', autoBreak,
                          (v) => update(() => autoBreak = v)),
                      toggle('休息结束自动专注', autoWork,
                          (v) => update(() => autoWork = v)),
                      const Divider(height: 18),
                      pair(
                        Padding(
                          padding: EdgeInsets.only(top: paired ? 17 : 0),
                          child: toggle('在本机记录专注', record,
                              (v) => update(() => record = v)),
                        ),
                        record
                            ? field('每日目标（次）', goal,
                                maximum: PomodoroHistory.maxGoal)
                            : const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 10),
                      Text(
                          record
                              ? '只记录完成的专注阶段，含自动轮转。计时中断超过 1 分钟的阶段不计。每日目标与长休息间隔互相独立。'
                              : '关闭后不再新增记录；已有记录可在「专注记录」中清除。',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontVariations: _bodyAxis)),
                      const SizedBox(height: 12),
                      Text('时长更改从下一阶段开始生效。退出应用后，再次打开会从上次保存的时间暂停。',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(fontVariations: _bodyAxis)),
                    ]),
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消', style: _body)),
            FilledButton(
                onPressed: () {
                  if (!form.currentState!.validate()) {
                    revealError();
                    return;
                  }
                  c.configure(
                      SettingsState(
                          workDurationMinutes: int.parse(work.text),
                          shortBreakDurationMinutes: int.parse(short.text),
                          longBreakDurationMinutes: int.parse(long.text),
                          sessionsBeforeLongBreak: int.parse(interval.text),
                          autoStartBreaks: autoBreak,
                          autoStartPomodoros: autoWork),
                      dailyGoal: record ? int.parse(goal.text) : c.dailyGoal,
                      recordsFocus: record);
                  Navigator.pop(ctx);
                },
                child: const Text('保存')),
          ],
        );
      }),
    );
    await Navigator.of(context).push(route);
    await route.completed;
    for (final editor in fields.keys) {
      editor.dispose();
    }
  }

  Widget _timer(BuildContext context, double diameter) {
    final colors = Theme.of(context).colorScheme;
    final c = widget.controller, state = c.state;
    final breakTime = state.phase.isBreak;
    final phase = state.phase == PomodoroPhase.work
        ? '专注'
        : state.phase == PomodoroPhase.shortBreak
            ? '短休息'
            : '长休息';
    final now = state.isPaused
        ? '已暂停'
        : state.isRunning
            ? '进行中'
            : '准备好后开始';
    final accent = breakTime ? colors.tertiary : colors.primary;
    final task = state.currentTaskName;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        Expanded(
            child: Text('番茄钟',
                style: TextStyle(
                    fontSize: 19,
                    fontVariations: _headingAxis,
                    color: colors.onSurface))),
        IconButton(
            tooltip: '番茄钟设置',
            onPressed: _settings,
            icon: const Icon(Icons.tune_rounded)),
      ]),
      const SizedBox(height: 8),
      Semantics(
        label: '$phase，$now，剩余 ${state.formattedTime}',
        excludeSemantics: true,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _FocusDial(
                progress: state.progress,
                accent: accent,
                surface: colors.surface,
                paused: state.isPaused),
            child: SizedBox.square(
              dimension: diameter,
              child: Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: diameter * .135, vertical: diameter * .155),
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(
                          breakTime
                              ? Icons.coffee_outlined
                              : Icons.spa_outlined,
                          size: 30,
                          color: accent),
                      const SizedBox(height: 7),
                      Text(phase,
                          style: TextStyle(
                              fontSize: 19,
                              fontVariations: _headingAxis,
                              color: accent)),
                      const SizedBox(height: 7),
                      Text(state.formattedTime,
                          style: TextStyle(
                              fontSize: 64,
                              fontWeight: FontWeight.w600,
                              height: 1.15,
                              letterSpacing: -2.2,
                              fontFamily: GlassTheme.clockFontFamily,
                              color: colors.onSurface)),
                      const SizedBox(height: 10),
                      Text(now,
                          style: TextStyle(
                              fontSize: 14,
                              fontVariations: _bodyAxis,
                              color: colors.onSurfaceVariant)),
                    ])),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 16),
      Tooltip(
        message: task.isEmpty ? '可从任务列表选择本次专注内容' : task,
        child: Text(task.isEmpty ? '自由专注' : task,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
                fontSize: 17,
                fontVariations: _headingAxis,
                color: colors.onSurface)),
      ),
      const SizedBox(height: 5),
      Text(
          state.phase == PomodoroPhase.longBreak
              ? '已完成一轮，休息后进入下一轮'
              : '本轮已完成 ${state.completedPomodorosInCycle} / ${c.settings.sessionsBeforeLongBreak} 次',
          textAlign: TextAlign.center,
          style: TextStyle(
              fontSize: 13,
              fontVariations: _bodyAxis,
              color: colors.onSurfaceVariant)),
      if (c.recordsFocus && c.interruptedWork)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('计时中断超过 1 分钟，本次不计入专注记录。',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 13,
                  fontVariations: _bodyAxis,
                  color: colors.onSurfaceVariant)),
        ),
      const SizedBox(height: 16),
      Wrap(
          alignment: WrapAlignment.center,
          spacing: 10,
          runSpacing: 6,
          children: [
            FilledButton.icon(
                icon: Icon(state.isRunning
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded),
                onPressed: state.isRunning ? c.pause : c.start,
                label: Text(state.isRunning
                    ? '暂停'
                    : state.isPaused
                        ? (breakTime ? '继续休息' : '继续')
                        : (breakTime ? '开始休息' : '开始'))),
            OutlinedButton(onPressed: c.reset, child: const Text('重置')),
            if (breakTime)
              TextButton(
                  onPressed: c.skipBreak,
                  child: const Text('跳过休息', style: _body)),
          ]),
      if (widget.persistenceNotice != null)
        Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(widget.persistenceNotice!,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.error, fontSize: 12))),
    ]);
  }

  Widget _taskHeader(
      BuildContext context, int remaining, int total, bool wide) {
    final c = widget.controller;
    final colors = Theme.of(context).colorScheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PomodoroToday(controller: c, onSettings: _settings),
      const SizedBox(height: 18),
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('我的任务',
                style: TextStyle(
                    fontSize: 16,
                    fontVariations: _headingAxis,
                    color: colors.onSurface)),
            if (total > 0)
              Text('$remaining 项待办',
                  style: TextStyle(
                      fontSize: 13,
                      fontVariations: _bodyAxis,
                      color: colors.onSurfaceVariant)),
          ]),
      const SizedBox(height: 12),
      _taskEditor(wide),
      const SizedBox(height: 8),
      if (c.selectedTaskId != null)
        Align(
            alignment: Alignment.centerRight,
            child: TextButton(
                onPressed: () => c.selectTask(null),
                child: const Text('取消当前任务', style: _body))),
      if (total == 0)
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 4),
            child: Column(children: [
              Icon(Icons.playlist_add_check_rounded,
                  color: colors.primary, size: 32),
              const SizedBox(height: 6),
              const Text('暂无任务', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Text(
                  c.canStartTask
                      ? '回车添加任务，Ctrl+Enter 添加并开始专注。'
                      : '回车添加下一项任务，不会打断当前计时。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13,
                      fontVariations: _bodyAxis,
                      color: colors.onSurfaceVariant)),
            ])),
    ]);
  }

  Widget _taskRow(BuildContext context, PomodoroTask task, bool wide) {
    final c = widget.controller;
    final selected = c.selectedTaskId == task.id;
    final colors = Theme.of(context).colorScheme;
    final startable = c.canStartTask && !task.completed;
    return Padding(
      key: ValueKey(task.id),
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: selected
            ? colors.primary.withOpacity(.12)
            : colors.surface.withOpacity(.54),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(
                color: selected
                    ? colors.primary.withOpacity(.60)
                    : colors.surface.withOpacity(.5))),
        child: Row(children: [
          Checkbox(
              value: task.completed,
              semanticLabel: '完成任务 ${task.title}',
              onChanged: (v) => c.setTaskCompleted(task.id, v ?? false)),
          Expanded(
            child: Semantics(
              selected: selected,
              button: true,
              child: Tooltip(
                message: selected ? '当前任务' : '设为当前任务',
                child: InkWell(
                  onTap: () => c.selectTask(task.id),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(task.title,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          decoration: task.completed
                              ? TextDecoration.lineThrough
                              : null,
                          fontVariations: selected ? _headingAxis : _bodyAxis,
                          color: selected
                              ? colors.primary
                              : task.completed
                                  ? colors.onSurfaceVariant
                                  : colors.onSurface,
                        )),
                  ),
                ),
              ),
            ),
          ),
          if (startable)
            IconButton(
                tooltip: '开始此任务',
                onPressed: () {
                  c.startTask(task.id);
                  _showTimer(wide);
                },
                icon: Icon(Icons.play_circle_outline_rounded,
                    color: colors.primary)),
          PopupMenuButton<String>(
              tooltip: '任务操作',
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (action) {
                if (action == 'edit') _rename(task);
                if (action == 'delete') _delete(task);
              },
              itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('编辑任务')),
                    PopupMenuItem(value: 'delete', child: Text('删除任务')),
                  ]),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: widget.controller,
        builder: (context, _) {
          final tasks = widget.controller.tasks;
          final remaining = tasks.where((task) => !task.completed).length;
          return LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth;
            final wide = width >= 760 &&
                MediaQuery.textScalerOf(context).scale(14) <= 21;
            final gap = width < 500 ? 14.0 : 24.0;
            final diameter = wide
                ? (math.min(constraints.maxHeight - 245, width * .35))
                    .clamp(210.0, 326.0)
                    .toDouble()
                : (width * .74).clamp(150.0, 280.0).toDouble();
            final header = _taskHeader(context, remaining, tasks.length, wide);
            final dial = _timer(context, diameter);
            final planner = CustomScrollView(
              controller: _planner,
              primary: false,
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(gap, 18, gap, 0),
                  sliver: SliverToBoxAdapter(
                    child: Column(children: [
                      if (!wide) ...[dial, const SizedBox(height: 26)],
                      header,
                    ]),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(gap, 0, gap, 24),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                        (context, index) =>
                            _taskRow(context, tasks[index], wide),
                        childCount: tasks.length),
                  ),
                ),
              ],
            );
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: wide ? 1120 : 620),
                child: wide
                    ? Row(children: [
                        Expanded(
                            flex: 48,
                            child: SingleChildScrollView(
                                primary: false,
                                padding: EdgeInsets.fromLTRB(gap, 12, gap, 24),
                                child: dial)),
                        Expanded(flex: 52, child: planner),
                      ])
                    : planner,
              ),
            );
          });
        },
      );
}

class _FocusDial extends CustomPainter {
  const _FocusDial(
      {required this.progress,
      required this.accent,
      required this.surface,
      required this.paused});
  final double progress;
  final Color accent, surface;
  final bool paused;

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final center = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: center, radius: r * .93);
    final wash = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [surface, surface.withOpacity(.55)],
      ).createShader(rect);
    canvas.drawCircle(center, r * .91, wash);
    final tick = Paint()..strokeCap = StrokeCap.round;
    for (var i = 0; i < 60; i++) {
      final turn = -math.pi / 2 + i * math.pi / 30;
      final radial = Offset(math.cos(turn), math.sin(turn));
      final hour = i % 5 == 0;
      tick.color = accent.withOpacity(hour ? .54 : .23);
      tick.strokeWidth = hour ? 2 : 1;
      canvas.drawLine(
        center + radial * (r * (hour ? .78 : .812)),
        center + radial * (r * .84),
        tick,
      );
    }
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r * .058
      ..strokeCap = StrokeCap.round
      ..color = accent.withOpacity(.15);
    canvas.drawOval(rect, stroke);
    if (progress > 0) {
      stroke.color = accent.withOpacity(paused ? .60 : 1);
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, stroke);
    }
    final angle = -math.pi / 2 + math.pi * 2 * progress;
    final point = center + Offset(math.cos(angle), math.sin(angle)) * (r * .93);
    canvas.drawCircle(point, r * .055, Paint()..color = surface);
    canvas.drawCircle(point, r * .036, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(_FocusDial oldDelegate) =>
      progress != oldDelegate.progress ||
      paused != oldDelegate.paused ||
      accent != oldDelegate.accent ||
      surface != oldDelegate.surface;
}
