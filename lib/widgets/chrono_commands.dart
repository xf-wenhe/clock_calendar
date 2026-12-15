import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// A single, explicit workspace action. Searching never changes app state.
class ChronoCommand {
  const ChronoCommand({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.invoke,
    this.keywords = '',
    this.shortcut,
  });

  final String title;
  final String subtitle;
  final String keywords;
  final IconData icon;
  final VoidCallback invoke;
  final String? shortcut;
}

List<ChronoCommand> matchChronoCommands(
    Iterable<ChronoCommand> commands, String query) {
  final words = query.toLowerCase().trim().split(RegExp(r'\s+'));
  if (words.length == 1 && words.first.isEmpty) return commands.toList();
  final ranked = <({ChronoCommand command, int score, int index})>[];
  var index = 0;
  for (final command in commands) {
    final title = command.title.toLowerCase();
    final corpus =
        '$title ${command.subtitle} ${command.keywords}'.toLowerCase();
    if (words.every(corpus.contains)) {
      var score = 0;
      for (final word in words) {
        score += title == word
            ? 6
            : title.startsWith(word)
                ? 4
                : title.contains(word)
                    ? 2
                    : 0;
      }
      ranked.add((command: command, score: score, index: index));
    }
    index++;
  }
  ranked.sort((a, b) => b.score.compareTo(a.score) != 0
      ? b.score.compareTo(a.score)
      : a.index.compareTo(b.index));
  return [for (final entry in ranked) entry.command];
}

/// Parses a full date as a civil, local day. Month/day overflow is not accepted.
DateTime? parseChronoDate(String query) {
  final cleaned = query.trim().replaceAll(RegExp(r'\s+'), '');
  final match =
      RegExp(r'^(\d{4})(?:[-./]|年)(\d{1,2})(?:[-./]|月)(\d{1,2})(?:日)?$')
          .firstMatch(cleaned);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  if (year < 1900 || year > 2100 || month < 1 || month > 12 || day < 1) {
    return null;
  }
  final date = DateTime(year, month, day);
  return date.year == year && date.month == month && date.day == day
      ? date
      : null;
}

Future<ChronoCommand?> showChronoCommands(
  BuildContext context, {
  required List<ChronoCommand> commands,
  ChronoCommand Function(DateTime)? commandForDate,
}) =>
    showDialog<ChronoCommand>(
      context: context,
      builder: (_) =>
          _CommandDialog(commands: commands, commandForDate: commandForDate),
    );

class _CommandDialog extends StatefulWidget {
  const _CommandDialog({required this.commands, this.commandForDate});
  final List<ChronoCommand> commands;
  final ChronoCommand Function(DateTime)? commandForDate;

  @override
  State<_CommandDialog> createState() => _CommandDialogState();
}

class _CommandDialogState extends State<_CommandDialog> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  final _focus = FocusNode(debugLabel: 'Chrono command input');
  var _index = 0;
  List<GlobalKey> _rows = [];

  List<ChronoCommand> get _results {
    final date = parseChronoDate(_search.text);
    return [
      if (date != null && widget.commandForDate != null)
        widget.commandForDate!(date),
      ...matchChronoCommands(widget.commands, _search.text),
    ];
  }

  bool get _composing {
    final composing = _search.value.composing;
    return composing.isValid && !composing.isCollapsed;
  }

  void _submit(ChronoCommand? command) {
    if (command != null) Navigator.of(context).pop(command);
  }

  void _move(int by) {
    final count = _rows.length;
    if (count < 1) return;
    final previous = _index;
    setState(() => _index = (_index + by) % count);
    final row = _rows[_index].currentContext;
    if (row != null) {
      Scrollable.ensureVisible(row,
          alignmentPolicy: _index >= previous
              ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
              : ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    }
  }

  KeyEventResult _handle(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (_composing) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final results = _results;
      if (event is KeyDownEvent && _index < results.length) {
        _submit(results[_index]);
      }
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
        event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _move(event.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _queryChanged() {
    setState(() => _index = 0);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _focus.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final results = _results;
    if (_rows.length != results.length) {
      _rows = List<GlobalKey>.generate(results.length, (_) => GlobalKey());
    }
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: LayoutBuilder(
        builder: (context, constraints) => ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540, maxHeight: 479),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 10, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('快捷面板',
                          style: Theme.of(context).textTheme.titleLarge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    IconButton(
                      tooltip: '关闭快捷面板',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: _handle,
                  child: TextField(
                    key: const ValueKey('chrono-command-query'),
                    autofocus: true,
                    focusNode: _focus,
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      labelText: '搜索功能或日期',
                      hintText: '例如：专注、倒计时、2028-02-29',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清空搜索',
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () {
                                _search.clear();
                                _queryChanged();
                                _focus.requestFocus();
                              },
                            ),
                    ),
                    onChanged: (_) => _queryChanged(),
                    onSubmitted: (_) {
                      final current = _results;
                      if (!_composing && _index < current.length) {
                        _submit(current[_index]);
                      }
                    },
                  ),
                ),
              ),
              if (constraints.maxHeight >= 268)
                Padding(
                  padding: const EdgeInsets.fromLTRB(19, 0, 19, 8),
                  child: Text('↑ ↓ 移动 · Enter 打开 · Esc 关闭',
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: colors.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ),
              Flexible(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                  child: results.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            '没有匹配项。试试「日历」「计时」，或输入有效的年月日。',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        )
                      : Column(
                          children: [
                            for (var i = 0; i < results.length; i++)
                              ListTile(
                                key: _rows[i],
                                dense: true,
                                visualDensity: VisualDensity.compact,
                                selected: i == _index,
                                selectedTileColor:
                                    colors.primary.withOpacity(.10),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10)),
                                leading: Icon(results[i].icon),
                                title: Text(results[i].title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                subtitle: Text(results[i].subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                trailing: constraints.maxWidth >= 344 &&
                                        results[i].shortcut != null
                                    ? Text(results[i].shortcut!,
                                        style: Theme.of(context)
                                            .textTheme
                                            .labelSmall)
                                    : null,
                                onTap: () => _submit(results[i]),
                              ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
