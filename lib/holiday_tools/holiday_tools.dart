import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../date_tools/civil_date.dart';
import 'holiday_search.dart';

/// Returns a civil day (year/month/day) only after an explicit calendar action.
Future<DateTime?> showHolidayToolsDialog(
  BuildContext context, {
  required DateTime initialDate,
  AssetBundle? bundle,
}) {
  final assets = bundle ?? rootBundle;
  final result = HolidaySearch.load(
      initialDate, (year) => assets.loadString('assets/holidays/$year.json'));
  return showDialog<DateTime>(
    context: context,
    builder: (context) => _HolidayDialog(result: result),
  );
}

const _regular = [FontVariation('wght', 445)];
const _bold = [FontVariation('wght', 615)];
String _date(DateTime day) =>
    '${CivilDate.format(day)} ${CivilDate.weekday(day)}';

class _HolidayDialog extends StatelessWidget {
  const _HolidayDialog({required this.result});
  final Future<HolidaySearch> result;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Dialog(
      key: const Key('chrono-holiday-tools'),
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 490, maxHeight: 580),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 8, 4),
            child: Row(children: [
              const Expanded(
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text('下次放假与补班',
                        style: TextStyle(fontSize: 21, fontVariations: _bold))),
              ),
              IconButton(
                  autofocus: true,
                  tooltip: '关闭放假与补班',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded)),
            ]),
          ),
          Flexible(
              child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
            child: FutureBuilder<HolidaySearch>(
              future: result,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Text('无法读取随附调休资料。');
                }
                final found = snapshot.data;
                if (found == null) return const Text('正在读取随附调休资料…');
                if (!CivilDate.allowed(found.from)) {
                  return const Text('所选年份超出查询范围（1900 至 2100 年）。');
                }
                final rest = found.rest;
                final work = found.work;
                final gap = found.firstGap;
                final hint = TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                    fontVariations: _regular);
                return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('从 ${_date(found.from)} 起，含当天。', style: hint),
                      const SizedBox(height: 12),
                      if (rest.isNotEmpty)
                        _ResultCard(
                          from: found.from,
                          day: rest.first.date,
                          name: rest.map((d) => d.name).toSet().join('、'),
                          detail: found.openEnd
                              ? '已标记至 ${_date(rest.last.date)}，后续未确认。'
                              : '${rest.first.date == found.from ? '从选中日起还休' : '连休'} ${rest.length} 天'
                                  '${rest.length > 1 ? '，至 ${_date(rest.last.date)}' : ''}',
                        )
                      else
                        const Text('未查到放假标记',
                            style: TextStyle(fontVariations: _regular)),
                      const SizedBox(height: 10),
                      if (work != null)
                        _ResultCard(
                            from: found.from, day: work.date, name: work.name)
                      else
                        const Text('未查到补班标记',
                            style: TextStyle(fontVariations: _regular)),
                      const SizedBox(height: 12),
                      if (gap != null)
                        Text('从 ${CivilDate.format(gap)} 起资料不足，已停止查找。',
                            style: hint)
                      else if (rest.isEmpty || work == null || found.openEnd)
                        Text('本次查询截至 ${CivilDate.format(found.through)}。',
                            style: hint),
                      Text('仅按应用随附的调休标记查找，不含普通周末。月历更新后可能与此不同。', style: hint),
                    ]);
              },
            ),
          )),
        ]),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard(
      {required this.from, required this.day, required this.name, this.detail});
  final DateTime from, day;
  final String name;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final off = detail != null;
    // Match the red 休 / blue 班 distinction on the calendar.
    final accent = off ? colors.error : colors.primary;
    final delta = day.difference(from).inDays;
    final caption = TextStyle(
        color: colors.onSurfaceVariant, fontSize: 13, fontVariations: _regular);
    return DecoratedBox(
      decoration: BoxDecoration(
          color: accent.withOpacity(.07),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: accent.withOpacity(.2))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('${off ? '放假' : '补班'} · $name',
                    style: TextStyle(
                        color: accent, fontSize: 16, fontVariations: _bold)),
                Text(delta == 0 ? '选中日当天' : '距选中日 $delta 天', style: caption),
              ]),
          const SizedBox(height: 4),
          Text(_date(day),
              style: TextStyle(
                  color: colors.onSurface,
                  fontSize: 19,
                  fontVariations: _bold)),
          if (detail != null) Text(detail!, style: caption),
          Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                key: Key(off ? 'holiday-open-off' : 'holiday-open-work'),
                onPressed: () {
                  if (ModalRoute.of(context)?.isCurrent == true) {
                    Navigator.of(context).pop(day);
                  }
                },
                child: Text(off ? '查看放假日' : '查看补班日',
                    style: const TextStyle(fontVariations: _bold)),
              )),
        ]),
      ),
    );
  }
}
