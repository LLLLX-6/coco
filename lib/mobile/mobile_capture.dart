part of 'mobile_app.dart';

const _reschedule = '从现在起重排今天未完成的日程，避开固定安排，先给我可确认的方案。';
Future<bool?> _capture(
  BuildContext context,
  MobileSyncController controller, {
  bool quick = false,
  DateTime? at,
  String? inbox,
  String? prompt,
  String? seed,
}) {
  if (!quick && at == null) {
    return Navigator.of(context).push<bool>(
      CupertinoPageRoute(
        builder: (_) => _ConversationPage(
          controller: controller,
          inbox: inbox,
          prompt: prompt,
        ),
      ),
    );
  }
  return showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      padding: MediaQuery.viewInsetsOf(context),
      child: LayoutBuilder(
        builder: (_, box) => SizedBox(
          height: box.maxHeight < 480 ? box.maxHeight : box.maxHeight * .68,
          child: Column(
            children: [
              const Text(
                '快速记录',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
              ),
              const SizedBox(height: 8),
              Expanded(child: _Rapid(controller, seed, at)),
            ],
          ),
        ),
      ),
    ),
  );
}

class _Rapid extends StatefulWidget {
  const _Rapid(this.controller, this.field, this.at);
  final MobileSyncController controller;
  final String? field;
  final DateTime? at;
  @override
  State<_Rapid> createState() => _RapidState();
}

class _RapidState extends State<_Rapid> {
  late final field = TextEditingController(text: widget.field);
  @override
  void dispose() {
    field.dispose();
    super.dispose();
  }

  late bool schedule = widget.at != null;
  late DateTime start = widget.at ?? DateTime.now();
  int duration = 60;
  String category = 'custom';
  bool saving = false;
  Future<void> save() async {
    final title = field.text.trim();
    if (title.isEmpty || saving) return;
    setState(() => saving = true);
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      if (schedule) {
        await widget.controller.upsert('schedule', {
          'title': title,
          'start': start.toUtc().toIso8601String(),
          'durationMinutes': duration,
          'repeat': 'once',
          'category': category,
          'reminder': 'atTime',
          'isDone': false,
        });
      } else {
        await widget.controller.upsert('inbox', {
          'text': title,
          'createdAt': now,
          'updatedAt': now,
          'processed': false,
        });
      }
      if (mounted) {
        HapticFeedback.lightImpact();
        Navigator.pop(context, true);
        _snack(context, schedule ? '已加入日历' : '已保存到收集箱');
      }
    } catch (e) {
      if (mounted) {
        setState(() => saving = false);
        _snack(context, '保存失败 $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          TextField(
            autofocus: true,
            controller: field,
            maxLength: 4000,
            onSubmitted: (_) => save(),
            style: const TextStyle(fontSize: 20),
            decoration: InputDecoration.collapsed(
              hintText: schedule ? '日程标题' : '记下此刻想到的事…',
            ).copyWith(counterText: ''),
          ),
          Row(
            children: [
              Expanded(
                child: CupertinoSlidingSegmentedControl<int>(
                  children: const {0: Text('收集箱'), 1: Text('新建日程')},
                  groupValue: schedule ? 1 : 0,
                  onValueChanged: (v) => setState(() => schedule = v == 1),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: saving ? null : save,
                child: const Text('保存'),
              ),
            ],
          ),
          if (schedule) ...[
            Row(
              children: [
                TextButton(
                  onPressed: () async {
                    final day = await showDatePicker(
                      context: context,
                      initialDate: start,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2101),
                    );
                    if (day != null && mounted) {
                      setState(
                        () => start = DateTime(
                          day.year,
                          day.month,
                          day.day,
                          start.hour,
                          start.minute,
                        ),
                      );
                    }
                  },
                  child: Text(DateFormat('M月d日').format(start)),
                ),
                TextButton(
                  onPressed: () async {
                    final t = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay.fromDateTime(start),
                    );
                    if (t != null && mounted) {
                      setState(
                        () => start = DateTime(
                          start.year,
                          start.month,
                          start.day,
                          t.hour,
                          t.minute,
                        ),
                      );
                    }
                  },
                  child: Text(_clock(start)),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final t in [
                  ('现在', now),
                  ('今晚', DateTime(now.year, now.month, now.day, 20)),
                  ('明天', DateTime(now.year, now.month, now.day + 1, 9)),
                ])
                  ActionChip(
                    label: Text(t.$1),
                    onPressed: () => setState(() => start = t.$2),
                  ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final n in [30, 60, 90])
                  ChoiceChip(
                    showCheckmark: false,
                    label: Text('${n}m'),
                    selected: duration == n,
                    onSelected: (_) => setState(() => duration = n),
                  ),
              ],
            ),
            Wrap(
              children: [
                for (final t in _types.entries)
                  Tooltip(
                    message: t.value.$1,
                    child: Touch(
                      CircleAvatar(
                        radius: 13,
                        backgroundColor: t.value.$2,
                        child: category == t.key
                            ? const Icon(
                                Icons.check,
                                size: 16,
                                color: Colors.white,
                              )
                            : null,
                      ),
                      () => setState(() => category = t.key),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
