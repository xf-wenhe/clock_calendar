part of 'world_time.dart';

/// Select an exact local meeting time. This route returns a UTC instant and
/// never edits the computer's time or creates calendar entries.
class _WorldTimePicker extends StatefulWidget {
  const _WorldTimePicker({
    required this.local,
    required this.offsetAt,
  });

  final CityReading local;
  final int Function(DateTime utc) offsetAt;

  @override
  State<_WorldTimePicker> createState() => _WorldTimePickerState();
}

class _WorldTimePickerState extends State<_WorldTimePicker> {
  late final TextEditingController _text;
  final _feedbackEnd = GlobalKey();
  List<DateTime> _choices = const [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _text = TextEditingController(
      text: '${widget.local.date} ${widget.local.clock}',
    );
    _text.selection =
        TextSelection(baseOffset: 0, extentOffset: _text.text.length);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  // AlertDialog's actions stay fixed even when the content scrolls. Bring
  // the new error or repeated-hour choices into view on short windows.
  void _revealFeedback() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _feedbackEnd.currentContext;
      if (!mounted || target == null) return;
      Scrollable.ensureVisible(
        target,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  void _submit() {
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final wall = WorldTimeInput.parse(_text.text);
    if (wall == null) {
      setState(() => _error = '请输入 1970–2100 年间的有效日期和 24 小时制时间。');
      _revealFeedback();
      return;
    }
    final matches = WorldTimeInput.matches(wall, widget.offsetAt);
    final choices = matches.where(WorldTimeInput.supported).toList();
    if (choices.length == 1) {
      Navigator.of(context).pop(choices.single);
      return;
    }
    setState(() {
      _choices = choices;
      _error = matches.isEmpty
          ? '本机时区跳过了这个时刻，请换个时间。'
          : choices.isEmpty
              ? '超出 1970–2100 年的 UTC 对照范围。'
              : null;
    });
    _revealFeedback();
  }

  @override
  Widget build(BuildContext context) {
    const textStyle = TextStyle(fontVariations: _bodyAxis);
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.all(12),
      title: const Text('指定本机时间'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('按本机时区换算，仅用于对照。', style: textStyle),
            const SizedBox(height: 12),
            TextField(
              key: const Key('world-moment'),
              controller: _text,
              style: textStyle,
              autofocus: true,
              keyboardType: TextInputType.datetime,
              autocorrect: false,
              onSubmitted: (_) => _submit(),
              onChanged: (_) {
                if (_choices.isEmpty && _error == null) return;
                setState(() {
                  _choices = const [];
                  _error = null;
                });
              },
              decoration: InputDecoration(
                labelText: '年-月-日 时:分',
                labelStyle: textStyle,
                errorStyle: textStyle.copyWith(
                    color: Theme.of(context).colorScheme.error),
                hintText: '2026-05-01 09:30',
                errorText: _error,
                errorMaxLines: 5,
              ),
            ),
            if (_choices.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text('本机时区有两个相同的时刻，请选择：', style: textStyle),
              for (final (i, utc) in _choices.indexed)
                OutlinedButton(
                  key: Key('world-occurrence-$i'),
                  onPressed: () => Navigator.of(context).pop(utc),
                  child: Text(
                      '第 ${i + 1} 次 · ${CityReading(utc, widget.offsetAt(utc)).offset}'),
                ),
            ],
            if (_error != null || _choices.isNotEmpty)
              SizedBox(key: _feedbackEnd, height: 6),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消', style: textStyle),
        ),
        if (_choices.isEmpty)
          FilledButton(
            key: const Key('world-preview'),
            onPressed: _submit,
            child: const Text('对照'),
          ),
      ],
    );
  }
}
