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
  int mode = quick || at != null ? 1 : 0;
  final key = GlobalKey<_AssistantTabState>();

  bool opened = mode == 1;
  return showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    showDragHandle: false,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final c = Theme.of(context).colorScheme;
        final keyboard = MediaQuery.viewInsetsOf(context).bottom;
        return AnimatedPadding(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          padding: EdgeInsets.only(bottom: keyboard),
          child: LayoutBuilder(
            builder: (_, box) {
              final short = box.maxHeight < 480;
              return DraggableScrollableSheet(
                expand: false,
                minChildSize: short ? .88 : .55,
                initialChildSize: short ? .94 : .68,
                maxChildSize: .94,
                snap: true,
                builder: (context, scroll) {
                  return Container(
                    decoration: BoxDecoration(
                      color: c.surface,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(22),
                      ),
                      border: Border.all(color: c.frame),
                    ),
                    child: Column(
                      children: [
                        SizedBox(
                          height: 62,
                          child: ListView(
                            controller: scroll,
                            padding: EdgeInsets.zero,
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              Center(
                                child: Container(
                                  margin: const EdgeInsets.symmetric(
                                    vertical: 7,
                                  ),
                                  height: 4,
                                  width: 36,
                                  decoration: BoxDecoration(
                                    color: c.outlineVariant,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                              Center(
                                child: CupertinoSlidingSegmentedControl<int>(
                                  groupValue: mode,
                                  children: const {
                                    0: Text('问 Coco'),
                                    1: Text('快速记录'),
                                  },
                                  onValueChanged: (v) {
                                    FocusScope.of(context).unfocus();
                                    update(() {
                                      mode = v ?? 0;
                                      if (mode == 1) opened = true;
                                    });
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Offstage(
                                offstage: mode != 0,
                                child: _AssistantTab(
                                  key: key,
                                  controller: controller,
                                  inbox: inbox,
                                  prompt: prompt,
                                ),
                              ),
                              if (opened)
                                Offstage(
                                  offstage: mode != 1,
                                  child: _Rapid(controller, seed, at),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        );
      },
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
