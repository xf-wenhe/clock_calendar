import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../timing/countdown_controller.dart';
import '../timing/countdown_core.dart';
import '../theme/glass_theme.dart';

class CountdownView extends StatefulWidget {
  const CountdownView({super.key, required this.controller, this.wallClock});

  /// Presentation only. Actual duration always uses the controller's monotonic clock.
  final DateTime Function()? wallClock;
  final CountdownController controller;
  @override
  State<CountdownView> createState() => _CountdownViewState();
}

class _CountdownViewState extends State<CountdownView> {
  Timer? _ticker;
  final _hours = TextEditingController();
  final _minutes = TextEditingController();
  final _seconds = TextEditingController();
  bool _dirty = false;
  bool _visible = true;
  String? _error;
  int? _editedDuration;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    _syncEditors();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.of(context);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant CountdownView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controller != oldWidget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
      _syncEditors();
      _syncTicker();
    }
  }

  void _syncEditors() {
    final duration = widget.controller.state.durationMs;
    final totalSeconds = (duration + 999) ~/ 1000;
    _editedDuration = duration;
    _hours.text = '${totalSeconds ~/ 3600}';
    _minutes.text = '${(totalSeconds ~/ 60) % 60}';
    _seconds.text = '${totalSeconds % 60}';
    _dirty = false;
    _error = null;
  }

  void _changed() {
    final state = widget.controller.state;
    if (_editedDuration != state.durationMs ||
        state.status == CountdownStatus.running ||
        state.status == CountdownStatus.paused) {
      _syncEditors();
    }
    _syncTicker();
    if (mounted && _visible) setState(() {});
  }

  void _syncTicker() {
    if (_visible && widget.controller.state.status == CountdownStatus.running) {
      _ticker ??= Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (mounted && _visible) setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    widget.controller.removeListener(_changed);
    _hours.dispose();
    _minutes.dispose();
    _seconds.dispose();
    super.dispose();
  }

  String _format(int ms) {
    final n = (ms + 999) ~/ 1000;
    return '${(n ~/ 3600).toString().padLeft(2, '0')}:${((n ~/ 60) % 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
  }

  void _chooseDuration(int milliseconds) {
    widget.controller.setDuration(milliseconds);
    // Selecting the same preset also clears unfinished changes.
    _syncEditors();
    setState(() {});
  }

  bool _apply() {
    final h = int.tryParse(_hours.text) ?? 0,
        m = int.tryParse(_minutes.text) ?? 0,
        s = int.tryParse(_seconds.text) ?? 0;
    if (h < 0 ||
        h > 23 ||
        m < 0 ||
        m > 59 ||
        s < 0 ||
        s > 59 ||
        h + m + s == 0) {
      setState(() => _error = '请输入 00:00:01 至 23:59:59 的时长');
      return false;
    }
    _chooseDuration((h * 3600 + m * 60 + s) * 1000);
    return true;
  }

  Future<void> _editPresets() async {
    final fields = [
      for (final n in widget.controller.presets)
        TextEditingController(text: '$n')
    ];
    String? error;
    final route = DialogRoute<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
            builder: (context, refresh) => AlertDialog(
                  title: const Text('编辑快捷预设'),
                  scrollable: true,
                  content: SizedBox(
                      width: 320,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        for (var i = 0; i < fields.length; i++)
                          TextField(
                            controller: fields[i],
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(4)
                            ],
                            decoration:
                                InputDecoration(labelText: '预设 ${i + 1}（分钟）'),
                          ),
                        if (error != null)
                          Text(error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('取消')),
                    FilledButton(
                        onPressed: () {
                          final values = fields
                              .map((f) => int.tryParse(f.text) ?? 0)
                              .toList();
                          if (values.any((v) => v < 1 || v > 1439)) {
                            refresh(() => error = '预设范围为 1–1439 分钟');
                            return;
                          }
                          widget.controller.setPresets(values);
                          Navigator.pop(dialogContext);
                        },
                        child: const Text('保存')),
                  ],
                )));
    await Navigator.of(context).push(route);
    await route.completed;
    for (final field in fields) {
      field.dispose();
    }
  }

  Future<void> _reset() async {
    final c = widget.controller;
    final before = c.state;
    if (before.status == CountdownStatus.running ||
        before.status == CountdownStatus.paused) {
      // Process a deadline that arrived between the last tick and the tap.
      c.check();
      if (!mounted || !identical(c.state, before)) return;
      if (c.remainingMs < before.durationMs) {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: const Text('重置倒计时？'),
            content: Text('本次进度将清除，时长将恢复为 ${_format(before.durationMs)}。'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('取消')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('确认重置')),
            ],
          ),
        );
        if (!mounted || !identical(widget.controller, c) || confirm != true) {
          return;
        }
        c.check();
        // A completion or another control may have superseded the dialog.
        if (!identical(c.state, before)) return;
      }
    }
    c.reset();
    _syncEditors();
  }

  String _estimate(int remaining) {
    final now = widget.wallClock?.call() ?? DateTime.now();
    final end = now.add(Duration(milliseconds: remaining));
    final day = DateUtils.isSameDay(now, end)
        ? ''
        : DateUtils.isSameDay(DateTime(now.year, now.month, now.day + 1), end)
            ? '明天 '
            : '${end.month}月${end.day}日 ';
    String two(int n) => n.toString().padLeft(2, '0');
    return '预计 $day${two(end.hour)}:${two(end.minute)}:${two(end.second)} 结束';
  }

  Widget _readout(CountdownController c) {
    final remaining = c.remainingMs;
    final state = c.state;
    final running = state.status == CountdownStatus.running;
    final paused = state.status == CountdownStatus.paused;
    final status = switch (state.status) {
      CountdownStatus.idle => _error != null
          ? '请检查时长'
          : _dirty
              ? '开始时采用输入值'
              : '就绪',
      CountdownStatus.completed => '时间到',
      CountdownStatus.paused => '已暂停',
      CountdownStatus.running => _estimate(remaining),
    };
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: GlassPalette.edge),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            GlassPalette.fallbackRaised.withAlpha(224),
            GlassPalette.ice.withAlpha(172),
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: Column(children: [
        Wrap(
          runSpacing: 6,
          spacing: 12,
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('倒计时',
                style: TextStyle(
                    color: GlassPalette.ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w700)),
            DecoratedBox(
              decoration: BoxDecoration(
                color: GlassPalette.today,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(vertical: 5, horizontal: 12),
                child: Text(status,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: GlassPalette.accentDeep,
                        fontWeight: FontWeight.w600,
                        fontSize: 13)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(_format(remaining),
              maxLines: 1,
              style: const TextStyle(
                color: GlassPalette.ink,
                fontFamily: GlassTheme.clockFontFamily,
                fontSize: 68,
                fontWeight: FontWeight.w600,
                height: 1.14,
              )),
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: state.progress((state.endsAt ?? 0) - remaining),
            minHeight: 6,
            backgroundColor: GlassPalette.today,
            color: GlassPalette.selected,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              FilledButton.icon(
                onPressed: running
                    ? c.pause
                    : paused
                        ? c.resume
                        : () {
                            if ((!_dirty && c.state.durationMs > 0) ||
                                _apply()) {
                              c.start();
                            }
                          },
                icon: Icon(
                    running ? Icons.pause_rounded : Icons.play_arrow_rounded),
                label: Text(running
                    ? '暂停'
                    : paused
                        ? '继续'
                        : '开始'),
              ),
              OutlinedButton.icon(
                onPressed: _reset,
                icon: const Icon(Icons.replay_rounded, size: 18),
                label: const Text('重置'),
              ),
            ]),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final editable = c.state.status != CountdownStatus.running &&
        c.state.status != CountdownStatus.paused;
    Widget field(String label, TextEditingController value) => SizedBox(
          width: 85,
          child: TextField(
            controller: value,
            enabled: editable,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(2),
            ],
            onChanged: (_) {
              if (!_dirty || _error != null) {
                setState(() {
                  _dirty = true;
                  _error = null;
                });
              }
            },
            onSubmitted: (_) {
              if (editable) _apply();
            },
            decoration: InputDecoration(
                labelText: label,
                isDense: true,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12)),
          ),
        );

    Widget preset(int minutes) {
      final selected = !_dirty && c.state.durationMs == minutes * 60000;
      return Semantics(
        selected: selected,
        child: OutlinedButton(
          style: selected
              ? OutlinedButton.styleFrom(
                  foregroundColor: GlassPalette.accentDeep,
                  backgroundColor: GlassPalette.fallbackRaised,
                  side: const BorderSide(
                      color: GlassPalette.selected, width: 1.5),
                )
              : null,
          onPressed: editable ? () => _chooseDuration(minutes * 60000) : null,
          child: Text('$minutes 分钟'),
        ),
      );
    }

    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Column(children: [
              _readout(c),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final minutes in c.presets) preset(minutes),
                  IconButton(
                      tooltip: '编辑预设',
                      onPressed: _editPresets,
                      icon: const Icon(Icons.edit_outlined)),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  field('时', _hours),
                  field('分', _minutes),
                  field('秒', _seconds),
                  TextButton(
                      onPressed: editable ? _apply : null,
                      child: const Text('设置时长')),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(_error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.error)),
                  ),
                ),
              const SizedBox(height: 12),
              const Text('退出后计时暂停，下次打开保留上次保存的进度。',
                  style: TextStyle(color: GlassPalette.mutedInk, fontSize: 13),
                  textAlign: TextAlign.center),
            ]),
          ),
        ),
      ),
    );
  }
}
