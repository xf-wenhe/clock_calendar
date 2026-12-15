import 'dart:async';
import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';

import '../services/clipboard_writer.dart';
import '../theme/glass_theme.dart';
import 'world_time_model.dart';

part 'world_time_picker.dart';

// Specify the variable font axis: some Windows Flutter builds otherwise
// select the thinnest weight for small CJK labels.
const _bodyAxis = [FontVariation('wght', 450)];

/// Only exact Windows zone IDs in the curated catalog may be persisted.
bool isWorldTimeCityKey(String? key) =>
    worldCities.any((city) => city.zone == key);

Future<void> showWorldTimeDialog(
  BuildContext context, {
  String? initialCityKey,
  ValueChanged<String>? onCityChanged,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => WorldTimeDialog(
        initialCityKey: initialCityKey,
        onCityChanged: onCityChanged,
      ),
    );

/// The two optional clock inputs are for deterministic and offline UI tests.
class WorldTimeDialog extends StatefulWidget {
  const WorldTimeDialog({
    super.key,
    this.initialCityKey,
    this.onCityChanged,
    this.now,
    this.localOffset,
  });

  /// Initial comparison city only; an exact time preview never survives closing.
  final String? initialCityKey;

  /// Reports a different, explicitly selected catalog city, not the default.
  final ValueChanged<String>? onCityChanged;

  final DateTime Function()? now;
  final Duration Function(DateTime utc)? localOffset;

  @override
  State<WorldTimeDialog> createState() => _WorldTimeDialogState();
}

class _WorldTimeDialogState extends State<WorldTimeDialog> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late DateTime _instant;
  late CityReading _local;
  late WorldCity _pinned;
  late Timer _ticker;
  Timer? _feedbackTimer;
  final _offsets = <String, int>{};
  bool _preview = false;
  bool _loading = true;
  int _ticket = 0;
  String? _feedback;

  DateTime _now() => (widget.now?.call() ?? DateTime.now()).toUtc();
  int _offset(DateTime utc) =>
      (widget.localOffset?.call(utc) ?? utc.toLocal().timeZoneOffset).inMinutes;

  static DateTime _minute(DateTime utc) =>
      DateTime.utc(utc.year, utc.month, utc.day, utc.hour, utc.minute);

  @override
  void initState() {
    super.initState();
    _instant = _minute(_now());
    _local = CityReading(_instant, _offset(_instant));
    final defaultZone = _local.offsetMinutes == 480
        ? 'GMT Standard Time'
        : 'China Standard Time';
    _pinned = worldCities.firstWhere(
      (city) => city.zone == widget.initialCityKey,
      orElse: () => worldCities.firstWhere((city) => city.zone == defaultZone),
    );
    _request();
    _ticker = Timer.periodic(const Duration(seconds: 4), (_) {
      if (_preview) return;
      final actual = _minute(_now());
      if (actual != _instant || _offset(actual) != _local.offsetMinutes) {
        _setInstant(actual, preview: false);
      }
    });
  }

  Future<void> _request() async {
    final ticket = ++_ticket;
    final offsets = await WorldTimeSource.offsets(_instant);
    // A late platform reply must not overwrite a newer time or expired dialog.
    if (!mounted || ticket != _ticket) return;
    setState(() {
      _offsets
        ..clear()
        ..addAll(offsets);
      _loading = false;
    });
  }

  void _setInstant(DateTime utc, {required bool preview}) {
    setState(() {
      _preview = preview;
      _feedback = null;
      _instant = _minute(utc);
      _local = CityReading(_instant, _offset(_instant));
      _loading = true;
      _offsets.clear();
    });
    _request();
  }

  void _step(int minutes) {
    final next = _instant.add(Duration(minutes: minutes));
    if (!WorldTimeInput.supported(next)) return;
    _setInstant(next, preview: true);
  }

  void _resume() {
    _setInstant(_now(), preview: false);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _chooseTime() async {
    final instant = await showDialog<DateTime>(
      context: context,
      builder: (_) => _WorldTimePicker(local: _local, offsetAt: _offset),
    );
    if (!mounted || instant == null) return;
    _setInstant(instant, preview: true);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _pin(WorldCity city) {
    final changed = _pinned.zone != city.zone;
    setState(() {
      _pinned = city;
      _feedback = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (changed) widget.onCityChanged?.call(city.zone);
  }

  CityReading? _reading(WorldCity city) {
    final minutes = _offsets[city.zone];
    return minutes == null ? null : CityReading(_instant, minutes);
  }

  Future<void> _copy(CityReading other) async {
    final ticket = _ticket;
    final city = _pinned;
    final local = _local;
    String message;
    try {
      await writeClipboardText(
        '本机 ${local.copyText}\n${city.name} ${other.copyText}',
      );
      message = '已复制两地时间';
    } catch (_) {
      message = '未能写入剪贴板，请重试';
    }
    if (!mounted || ticket != _ticket || city != _pinned) return;
    _feedbackTimer?.cancel();
    setState(() => _feedback = message);
    _feedbackTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _feedback = null);
    });
  }

  @override
  void dispose() {
    _feedbackTimer?.cancel();
    _ticker.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Widget _title(ColorScheme colors, bool compact) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 8, 4),
      child: Row(
        children: [
          if (!compact) ...[
            Icon(Icons.public_rounded, color: colors.primary),
            const SizedBox(width: 9),
          ],
          Expanded(
            child: Text('世界时钟',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: compact ? 17 : 21,
                      fontWeight: FontWeight.w600,
                    )),
          ),
          if (compact && _preview)
            IconButton(
              key: const Key('world-now'),
              tooltip: '回到现在',
              onPressed: _resume,
              icon: const Icon(Icons.restore_rounded),
            )
          else if (_preview)
            TextButton.icon(
              key: const Key('world-now'),
              onPressed: _resume,
              label: const Text('回到现在',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              icon: const Icon(Icons.restore_rounded, size: 18),
            )
          else if (!compact) ...[
            Icon(Icons.circle, size: 7, color: colors.primary),
            const SizedBox(width: 6),
            Text('实时',
                style: TextStyle(
                    color: colors.primary, fontVariations: _bodyAxis)),
            const SizedBox(width: 10),
          ],
          IconButton(
            tooltip: '关闭世界时钟',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _clocks(CityReading? city, double width) {
    return Wrap(spacing: 10, runSpacing: 6, children: [
      SizedBox(
          width: width,
          child: _Comparison(
            name: '本机',
            reading: _local,
            loading: false,
            caption: _preview ? '预览 · 24 小时制' : '当前 · 24 小时制',
          )),
      SizedBox(
          width: width,
          child: _Comparison(
            name: _pinned.name,
            reading: city,
            loading: _loading,
            caption: city == null
                ? '无可用时差'
                : '${city.relativeDay(_local)} · ${city.difference(_local)}',
            selected: true,
          )),
    ]);
  }

  Widget _warning(ColorScheme colors) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            _offsets.isEmpty
                ? '未读到 Windows 时区，仅显示本机时间。'
                : '部分城市缺少时区数据，不显示估算时间。',
            style: TextStyle(color: colors.error, fontVariations: _bodyAxis),
          ),
          TextButton(
              onPressed: () =>
                  _setInstant(_preview ? _instant : _now(), preview: _preview),
              child: const Text('重试',
                  style: TextStyle(fontVariations: _bodyAxis))),
        ],
      ),
    );
  }

  Widget _controls(CityReading? city) {
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final step in const [-1440, -60, -15, 15, 60, 1440])
          _Step(minutes: step, instant: _instant, onStep: _step),
        TextButton.icon(
          key: const Key('world-choose'),
          onPressed: _chooseTime,
          icon: const Icon(Icons.edit_calendar_rounded, size: 16),
          label:
              const Text('指定时间', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
        TextButton.icon(
          key: const Key('world-copy'),
          onPressed: city == null ? null : () => _copy(city),
          icon: const Icon(Icons.copy_rounded, size: 15),
          label: const Text('复制两地时间',
              style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }

  Widget _searchField(ColorScheme colors) {
    return TextField(
      key: const Key('world-search'),
      controller: _search,
      style: const TextStyle(fontVariations: _bodyAxis),
      decoration: InputDecoration(
        isDense: true,
        labelText: '查找城市',
        labelStyle: TextStyle(
            color: colors.onSurfaceVariant, fontVariations: _bodyAxis),
        hintText: '城市、国家或英文名',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: '清空城市搜索',
                onPressed: () => setState(_search.clear),
                icon: const Icon(Icons.clear_rounded),
              ),
      ),
      onChanged: (_) => setState(() {}),
      onSubmitted: (text) {
        final matches = worldCities.where((c) => c.matches(text));
        if (matches.isNotEmpty) _pin(matches.first);
      },
    );
  }

  String _status(CityReading? city) {
    if (!_preview) return '点选城市对照时间。时差按 Windows 当地夏令时规则计算。';
    final other = city == null
        ? ''
        : ' → ${_pinned.name} ${city.clock}（${city.relativeDay(_local)}）';
    return '预览 · 本机 ${_local.clock}$other · 不改变系统时间';
  }

  Widget _cities(double width) {
    final results = worldCities.where((c) => c.matches(_search.text));
    if (results.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(10),
        child: Text('没有匹配的城市，试试「纽约」或「Sydney」。',
            style: TextStyle(fontVariations: _bodyAxis)),
      );
    }
    return Wrap(spacing: 10, runSpacing: 6, children: [
      for (final result in results)
        SizedBox(
          width: width,
          child: _CityRow(
            city: result,
            reading: _reading(result),
            local: _local,
            selected: _pinned == result,
            loading: _loading,
            onTap: () => _pin(result),
          ),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final city = _reading(_pinned);
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final compact = MediaQuery.sizeOf(context).width < 220 + 160 * scale;
    return Dialog(
      key: const Key('chrono-world-time-dialog'),
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 732, maxHeight: 700),
        child: Column(children: [
          _title(colors, compact),
          Expanded(
            child: Scrollbar(
              controller: _scroll,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                child: LayoutBuilder(builder: (context, size) {
                  final twoColumns = size.maxWidth >= 560 * scale;
                  final width =
                      twoColumns ? (size.maxWidth - 10) / 2 : size.maxWidth;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _clocks(city, width),
                      if (!_loading && _offsets.length < worldCities.length)
                        _warning(colors),
                      const SizedBox(height: 8),
                      _controls(city),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _feedback ?? _status(city),
                          style:
                              Theme.of(context).textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontVariations: _bodyAxis,
                                  ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _searchField(colors),
                      const SizedBox(height: 10),
                      _cities(width),
                    ],
                  );
                }),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(
      {required this.minutes, required this.instant, required this.onStep});

  final int minutes;
  final DateTime instant;
  final ValueChanged<int> onStep;

  @override
  Widget build(BuildContext context) {
    final value = minutes.abs();
    final unit = value < 60 ? '15 分' : '${value ~/ 60} 时';
    final next = instant.add(Duration(minutes: minutes));
    return Tooltip(
      message: '${minutes < 0 ? '往前' : '往后'} $unit',
      child: OutlinedButton(
        key: Key('world-step-$minutes'),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 35),
          padding: const EdgeInsets.symmetric(horizontal: 9),
        ),
        onPressed:
            WorldTimeInput.supported(next) ? () => onStep(minutes) : null,
        child: Text('${minutes < 0 ? '−' : '+'}$unit'),
      ),
    );
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison({
    required this.name,
    required this.reading,
    required this.caption,
    required this.loading,
    this.selected = false,
  });

  final String name;
  final CityReading? reading;
  final String caption;
  final bool loading;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final data = reading;
    final colors = Theme.of(context).colorScheme;
    final foreground = selected ? colors.onPrimary : colors.onSurface;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? colors.primary : colors.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: LayoutBuilder(builder: (context, size) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          return Row(children: [
            Expanded(
                child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 9,
                  children: [
                    Text(name,
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: foreground)),
                    if (data != null)
                      Text(data.offset,
                          style: TextStyle(
                              fontSize: 12,
                              color: foreground,
                              fontVariations: _bodyAxis)),
                  ],
                ),
                const SizedBox(height: 3),
                Text(data?.clock ?? '—',
                    style: TextStyle(
                      fontSize: 30,
                      color: foreground,
                      height: 1.2,
                      fontFamily: GlassTheme.clockFontFamily,
                      fontWeight: FontWeight.w600,
                    )),
                const SizedBox(height: 4),
                Text(
                    data == null
                        ? (loading ? '正在读取…' : '时区不可用')
                        : '${data.wall.year}年${data.day}',
                    style: TextStyle(
                        fontSize: 13,
                        color: foreground,
                        fontVariations: _bodyAxis)),
                Text(loading ? '' : caption,
                    style: TextStyle(
                        fontSize: 12,
                        color: foreground,
                        fontVariations: _bodyAxis)),
              ],
            )),
            if (data != null && size.maxWidth >= 80 + 214 * scale) ...[
              const SizedBox(width: 8),
              _DayRing(
                  reading: data,
                  color: selected ? colors.onPrimary : colors.primary),
            ],
          ]);
        }),
      ),
    );
  }
}

/// 24-hour clock position rather than the elapsed duration of a DST day.
class _DayRing extends StatelessWidget {
  const _DayRing({required this.reading, required this.color});

  final CityReading reading;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final minute = reading.wall.hour * 60 + reading.wall.minute;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 70,
        child: Stack(alignment: Alignment.center, children: [
          Positioned.fill(
            child: CircularProgressIndicator(
              value: minute / 1440,
              strokeWidth: 3,
              strokeCap: StrokeCap.round,
              color: color,
              backgroundColor: color.withOpacity(.20),
            ),
          ),
          Icon(
            reading.nightHours
                ? Icons.nights_stay_outlined
                : Icons.wb_sunny_outlined,
            color: color,
            size: 30,
          ),
        ]),
      ),
    );
  }
}

class _CityRow extends StatelessWidget {
  const _CityRow({
    required this.city,
    required this.reading,
    required this.local,
    required this.selected,
    required this.loading,
    required this.onTap,
  });

  final WorldCity city;
  final CityReading? reading;
  final CityReading local;
  final bool selected;
  final bool loading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final data = reading;
    final colors = Theme.of(context).colorScheme;
    final muted = colors.onSurfaceVariant;
    final night = data?.nightHours ?? false;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? colors.primary.withOpacity(.12) : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
          ),
        ),
        child: InkWell(
          key: Key('world-city-${city.zone}'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: LayoutBuilder(builder: (context, constraint) {
              final horizontal = constraint.maxWidth >=
                  210 * (MediaQuery.textScalerOf(context).scale(14) / 14);
              final place = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(city.name,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600)),
                  Text(data?.offset ?? '',
                      style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontVariations: _bodyAxis)),
                ],
              );
              final time = Column(
                crossAxisAlignment: horizontal
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  Text(data?.clock ?? '—',
                      style: TextStyle(
                        color: colors.primary,
                        fontSize: 19,
                        fontWeight: FontWeight.w500,
                        fontFamily: GlassTheme.clockFontFamily,
                      )),
                  Text(
                    data?.relativeDay(local) ?? (loading ? '读取中' : '暂无数据'),
                    style: TextStyle(
                        color: muted, fontSize: 12, fontVariations: _bodyAxis),
                  ),
                ],
              );
              return Row(children: [
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : data == null
                          ? Icons.help_outline_rounded
                          : night
                              ? Icons.nights_stay_outlined
                              : Icons.wb_sunny_outlined,
                  color: selected ? colors.primary : muted,
                  size: 19,
                ),
                const SizedBox(width: 10),
                if (horizontal) ...[
                  Expanded(child: place),
                  time,
                ] else
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [place, time],
                    ),
                  ),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}
