part of 'mobile_app.dart';

const _types = {
  'course': ('课程', Color(0xff557fc7)),
  'homework': ('作业', Color(0xffbc812e)),
  'exam': ('考试', Color(0xffdb6078)),
  'life': ('生活', Color(0xff379581)),
  'custom': ('其他', Color(0xff916ab9)),
};
String _clock(DateTime date) => DateFormat('HH:mm').format(date);
typedef _Item = MobileScheduleOccurrence;

class _FocusSeconds extends ValueNotifier<int> {
  _FocusSeconds() : super(0);
  void notifyListenersSafe() => notifyListeners();
}

class _Agenda extends StatefulWidget {
  const _Agenda(this.page, this.records);
  final MobileTodayPage page;
  final List<Map<String, dynamic>> records;
  @override
  State<_Agenda> createState() => _AgendaState();
}

class _AgendaState extends State<_Agenda> {
  final seconds = _FocusSeconds();
  DateTime? until;
  int sessionMinutes = 25;
  int minute = DateTime.now().minute;
  String task = '';
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    widget.page.controller.ignite = (step) {
      if (!mounted) return;
      if (seconds.value != 0) throw StateError('请先结束当前专注');
      setState(() {
        task = step;
        sessionMinutes = 5;
        seconds.value = 300;
        until = DateTime.now().add(const Duration(minutes: 5));
      });
    };
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (until != null) {
        seconds.value =
            (until!.difference(DateTime.now()).inMilliseconds / 1000)
                .ceil()
                .clamp(0, 1500);
        if (seconds.value == 0) {
          unawaited(widget.page.controller.store.logFocus(sessionMinutes));
          if (sessionMinutes == 5) {
            sessionMinutes = 25;
            seconds.value = 1500;
            until = DateTime.now().add(const Duration(minutes: 25));
            return;
          }
          until = null;
          HapticFeedback.mediumImpact();
          _snack(context, '专注结束 · $task');
          setState(() {});
        }
      }
      if (DateTime.now().minute != minute) {
        minute = DateTime.now().minute;
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    timer.cancel();
    seconds.dispose();
    super.dispose();
  }

  void start(_Item item) {
    setState(() {
      sessionMinutes = 25;
      task = item.payload['title'].toString();
      seconds.value = 1500;
      until = DateTime.now().add(const Duration(minutes: 25));
    });
  }

  Widget focus(bool full) => ValueListenableBuilder<int>(
    valueListenable: seconds,
    builder: (context, n, _) {
      final time =
          '${(n ~/ 60).toString().padLeft(2, '0')}:${(n % 60).toString().padLeft(2, '0')}';
      final controls = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: until == null ? '继续' : '暂停',
            onPressed: () {
              until = until == null
                  ? DateTime.now().add(Duration(seconds: n))
                  : null;
              seconds.notifyListenersSafe();
            },
            icon: Icon(
              until == null ? Icons.play_arrow_outlined : Icons.pause_outlined,
            ),
          ),
          IconButton(
            tooltip: '结束专注',
            onPressed: () {
              until = null;
              seconds.value = 0;
              setState(() {});
              if (full) Navigator.pop(context);
            },
            icon: const Icon(Icons.stop_circle_outlined),
          ),
        ],
      );
      if (full && n == 0) return const Center(child: Text('专注结束'));
      if (full) {
        return Center(
          child: SingleChildScrollView(
            child: Column(
              children: [
                Text(task, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 24),
                SizedBox.square(
                  dimension: 210,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: n / 1500,
                        strokeCap: StrokeCap.round,
                      ),
                      Center(
                        child: Text(
                          time,
                          style: const TextStyle(
                            fontSize: 44,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                controls,
              ],
            ),
          ),
        );
      }
      return ListTile(
        contentPadding: EdgeInsets.zero,
        leading: SizedBox.square(
          dimension: 24,
          child: CircularProgressIndicator(value: n / 1500),
        ),
        title: Text(task, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          time,
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
        trailing: controls,
        onTap: () => Navigator.push(
          context,
          CupertinoPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('专注')),
              body: focus(true),
            ),
          ),
        ),
      );
    },
  );
  @override
  Widget build(BuildContext context) {
    final page = widget.page,
        controller = page.controller,
        c = Theme.of(context).colorScheme,
        now = DateTime.now();
    final items = occurrencesForDay(widget.records, now);
    final pending = items.where((e) => !e.isDone);
    final next = pending.where((e) => e.end.isAfter(now)).firstOrNull;
    final deadline =
        [
              for (var d = 0; d <= 3; d++)
                ...occurrencesForDay(
                  widget.records,
                  now.add(Duration(days: d)),
                ),
            ]
            .where(
              (e) =>
                  !e.isDone &&
                  e.payload['isDeadline'] == true &&
                  !e.start.isBefore(now) &&
                  e.start.difference(now) <= const Duration(days: 3),
            )
            .firstOrNull;
    Widget row(_Item item) {
      final main = item == next;
      final title = item.payload['title'].toString();
      final type = _types[item.payload['category']] ?? _types['custom']!;
      return Dismissible(
        key: ValueKey('${item.syncId}-${item.start}'),
        direction: item.isDone || item.isRecurring
            ? DismissDirection.startToEnd
            : DismissDirection.horizontal,
        background: Container(
          alignment: Alignment.centerLeft,
          color: Colors.teal.withValues(alpha: .1),
          child: const Text('  开始专注'),
        ),
        secondaryBackground: Container(
          alignment: Alignment.centerRight,
          color: Colors.orange.withValues(alpha: .1),
          child: const Text('推迟到明天  '),
        ),
        confirmDismiss: (d) async {
          HapticFeedback.lightImpact();
          if (d == DismissDirection.startToEnd) {
            start(item);
          } else {
            await _moveScheduleToTomorrow(context, controller, item.record);
          }
          return false;
        },
        child: Container(
          margin: EdgeInsets.only(bottom: main ? 20 : 0),
          constraints: const BoxConstraints(minHeight: 50),
          padding: EdgeInsets.symmetric(vertical: main ? 12 : 0),
          decoration: main
              ? BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: c.paperShadow,
                  border: Border.all(color: c.frame),
                )
              : null,
          child: Column(
            children: [
              Row(
                children: [
                  if (main)
                    Container(
                      width: 3,
                      height: 44,
                      margin: const EdgeInsets.only(left: 8),
                      decoration: BoxDecoration(
                        color: type.$2,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  SizedBox.square(
                    dimension: 44,
                    child: Center(
                      child: Transform.scale(
                        scale: 19 / 17,
                        child: ThingsCheckbox(
                          value: item.isDone,
                          semanticLabel: '完成 $title',
                          onChanged: (_) async {
                            HapticFeedback.lightImpact();
                            try {
                              await controller.upsert(
                                'schedule',
                                toggleOccurrencePayload(item),
                                syncId: item.syncId,
                              );
                            } catch (e) {
                              if (context.mounted) _snack(context, '保存失败 $e');
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: InkWell(
                      onTap: () => _editSchedule(
                        context,
                        controller,
                        record: item.record,
                        isRecurringOccurrence: item.isRecurring,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: main ? 17 : 15,
                                fontWeight: main
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                decoration: item.isDone
                                    ? TextDecoration.lineThrough
                                    : null,
                                color: item.isDone
                                    ? c.onSurfaceVariant
                                    : c.onSurface,
                              ),
                            ),
                            Text(
                              [
                                type.$1,
                                if (main)
                                  '${_clock(item.start)} – ${_clock(item.end)}',
                                if ((item.payload['location'] ?? '') != '')
                                  item.payload['location'],
                              ].join(' · '),
                              style: TextStyle(
                                fontSize: 12,
                                color: c.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (main)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Touch(
                        StatusTag('专注', c.primary, dot: false),
                        () => start(item),
                      ),
                    )
                  else
                    Text(
                      _clock(item.start),
                      style: TextStyle(
                        color: c.onSurfaceVariant,
                        fontSize: 13,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                ],
              ),
              if (!main) Divider(height: 1, indent: 44, color: c.hairline),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: controller.sync,
      child: CustomScrollView(
        slivers: [
          MobileTitle(
            DateFormat('M月d日').format(now),
            subtitle: '星期${'一二三四五六日'[now.weekday - 1]}',
            actions: [
              IconButton(
                tooltip: '从现在起重排',
                icon: const Icon(Icons.low_priority_outlined),
                onPressed: () =>
                    _capture(context, controller, prompt: _reschedule),
              ),
              IconButton(
                tooltip: '设置',
                icon: const Icon(Icons.settings_outlined),
                onPressed: page.onSettings,
              ),
            ],
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              112 + MediaQuery.paddingOf(context).bottom,
            ),
            sliver: SliverList.list(
              children: [
                if (seconds.value > 0) focus(false),
                if (deadline != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Touch(
                      StatusTag(
                        'DDL · ${deadline.payload['title']} · 剩 ${(deadline.start.difference(now).inMinutes / 60).ceil()} 小时',
                        const Color(0xffdb4267),
                      ),
                      page.onOpenSchedule,
                    ),
                  ),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        next != null && next.start.isBefore(now)
                            ? '进行中'
                            : '接下来',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: page.onOpenSchedule,
                      child: const Text('查看日历 ›'),
                    ),
                  ],
                ),
                if (next != null)
                  row(next)
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      items.isEmpty
                          ? '今天还没有安排'
                          : pending.isEmpty
                          ? '今天的安排都完成了。'
                          : '今天没有更多安排',
                      style: TextStyle(color: c.onSurfaceVariant),
                    ),
                  ),
                if (items.any((e) => e != next)) ...[
                  Text('今日清单', style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  for (final e in items.where((e) => e != next)) row(e),
                ],
                const SizedBox(height: 20),
                _TodayCapture(
                  onTap: () => _capture(context, controller, quick: true),
                  onPhoto: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => _QuickCaptureSheet(
                      controller: controller,
                      startWithPhoto: true,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _ConnectionButton(
                      controller: controller,
                      onTap: () => _showSyncSheet(context, controller),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: page.onOpenFitness,
                      child: const Text('健康'),
                    ),
                    IconButton(
                      tooltip: '更多',
                      onPressed: page.onMore,
                      icon: const Icon(Icons.more_horiz),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Calendar extends StatefulWidget {
  const _Calendar({
    required this.controller,
    required this.records,
    required this.selected,
    required this.select,
    required this.onList,
  });
  final MobileSyncController controller;
  final List<Map<String, dynamic>> records;
  final DateTime selected;
  final ValueChanged<DateTime> select;
  final VoidCallback onList;
  @override
  State<_Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<_Calendar> {
  int count = 1, position = 5000;
  bool expanded = false;
  late final Timer timer;
  final pager = PageController(initialPage: 5000);
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    timer.cancel();
    pager.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected,
        c = Theme.of(context).colorScheme,
        now = DateTime.now();
    final first = expanded ? DateTime(selected.year, selected.month) : selected;
    final start = first.subtract(Duration(days: first.weekday - 1));
    final weeks = expanded
        ? ((DateTime(first.year, first.month + 1, 0).day + first.weekday - 1) /
                  7)
              .ceil()
        : 1;
    void jump(int sign) => widget.select(
      expanded
          ? DateTime(first.year, first.month + sign)
          : first.add(Duration(days: 7 * sign)),
    );
    Widget date(DateTime d) {
      final today = sameDay(d, now);
      final has = occurrencesForDay(widget.records, d).isNotEmpty;
      return Expanded(
        child: Touch(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: today
                      ? c.todayTint
                      : sameDay(d, selected)
                      ? c.onSurface.withValues(alpha: .1)
                      : Colors.transparent,
                ),
                child: FittedBox(
                  child: Text(
                    '${d.day}',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: today
                          ? Colors.white
                          : d.month != selected.month
                          ? c.outline
                          : c.onSurface,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 3),
              Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: has ? c.primary : Colors.transparent,
                ),
              ),
            ],
          ),
          () {
            widget.select(d);
            setState(() => expanded = false);
          },
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              Expanded(
                child: Touch(
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${scheduleMonthLabel(selected)} ﹀',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  () => setState(() => expanded = !expanded),
                ),
              ),
              const SizedBox(width: 8),
              CupertinoSlidingSegmentedControl<int>(
                groupValue: count,
                children: const {1: Text('日'), 3: Text('3日')},
                onValueChanged: (v) => setState(() => count = v ?? 1),
              ),
              Touch(const Text('今'), () => widget.select(now)),
              IconButton(
                onPressed: widget.onList,
                tooltip: '日程列表、历史与课表导入',
                icon: const Icon(Icons.format_list_bulleted),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * .42,
            ),
            child: SingleChildScrollView(
              physics: expanded
                  ? const ClampingScrollPhysics()
                  : const NeverScrollableScrollPhysics(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragEnd: (d) =>
                    jump(d.primaryVelocity! < 0 ? 1 : -1),
                onVerticalDragEnd: (d) =>
                    setState(() => expanded = d.primaryVelocity! > 0),
                child: Column(
                  children: [
                    Row(
                      children: [
                        for (final label in '一二三四五六日'.split(''))
                          Expanded(
                            child: Center(
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: c.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    for (var w = 0; w < weeks; w++)
                      Row(
                        children: [
                          for (var d = 0; d < 7; d++)
                            date(start.add(Duration(days: 7 * w + d))),
                        ],
                      ),
                    Container(
                      width: 32,
                      height: 3,
                      decoration: BoxDecoration(
                        color: c.frame,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
        Divider(height: 1, color: c.structure),
        Expanded(
          child: Stack(
            children: [
              PageView.builder(
                controller: pager,
                onPageChanged: (i) {
                  final delta = i - position;
                  position = i;
                  widget.select(selected.add(Duration(days: count * delta)));
                },
                itemBuilder: (_, i) {
                  final days = [
                    for (int j = 0; j < count; j++)
                      selected.add(Duration(days: (i - position) * count + j)),
                  ];
                  return _Hours(key: ValueKey(i), days: days, calendar: widget);
                },
              ),
              Positioned(
                right: 20,
                bottom: 88 + MediaQuery.paddingOf(context).bottom,
                child: IconButton.filled(
                  tooltip: '新建日程',
                  onPressed: () => _capture(
                    context,
                    widget.controller,
                    at: DateTime(
                      selected.year,
                      selected.month,
                      selected.day,
                      now.hour,
                      now.minute,
                    ),
                  ),
                  icon: const Icon(Icons.add),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Hours extends StatefulWidget {
  const _Hours({super.key, required this.days, required this.calendar});
  final List<DateTime> days;
  final _Calendar calendar;
  @override
  State<_Hours> createState() => _HoursState();
}

class _HoursState extends State<_Hours> {
  static const h = 72.0;
  final scroll = ScrollController(
    initialScrollOffset: 7.75 * h,
    keepScrollOffset: false,
  );
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final now = DateTime.now();
    Widget column(DateTime day) {
      final items = occurrencesForDay(widget.calendar.records, day);
      final blocks = <Widget>[];
      final lanes = <_Item, int>{};
      for (final e in items) {
        final occupied = lanes.entries
            .where((x) => x.key.end.isAfter(e.start))
            .map((x) => x.value);
        int lane = 0;
        while (occupied.contains(lane)) {
          lane++;
        }
        lanes[e] = lane;
      }
      final widths = <_Item, int>{};
      final group = <_Item>[];
      DateTime? edge;
      void finish() {
        final width = group.fold<int>(
          1,
          (n, item) => lanes[item]! >= n ? lanes[item]! + 1 : n,
        );
        for (final item in group) {
          widths[item] = width;
        }
        group.clear();
      }

      for (final e in items) {
        if (edge != null && !e.start.isBefore(edge)) finish();
        group.add(e);
        if (edge == null || e.end.isAfter(edge)) edge = e.end;
      }
      finish();
      for (final e in items) {
        final span = widths[e]!;
        final tint = e.isDone
            ? c.outline
            : (_types[e.payload['category']] ?? _types['custom']!).$2;
        final height = (e.end.difference(e.start).inMinutes * h / 60 - 2).clamp(
          18.0,
          h * 24,
        );
        blocks.add(
          Positioned(
            top: (e.start.hour + e.start.minute / 60) * h,
            height: height,
            left: 0,
            right: 0,
            child: Align(
              alignment: span == 1
                  ? Alignment.center
                  : Alignment(-1 + 2 * lanes[e]! / (span - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / span,
                child: GestureDetector(
                  onTap: () => _editSchedule(
                    context,
                    widget.calendar.controller,
                    record: e.record,
                    isRecurringOccurrence: e.isRecurring,
                  ),
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.fromLTRB(3, 0, 3, 0),
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(
                        tint.withValues(alpha: c.isNight ? .26 : .15),
                        c.surface,
                      ),
                      border: Border.all(
                        width: .5,
                        color: tint.withValues(alpha: .35),
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Stack(
                      children: [
                        Positioned(
                          left: 0,
                          top: 2,
                          bottom: 2,
                          width: 3,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: tint,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          left: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.topLeft,
                                  child: Text(
                                    '${e.payload['title']}',
                                    maxLines: height > 68 ? 3 : 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: widget.days.length > 1
                                          ? 12
                                          : 13,
                                      decoration: e.isDone
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                              if (height >= 44)
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${_clock(e.start)}–${_clock(e.end)}',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
      return Expanded(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPressStart: (d) {
            HapticFeedback.mediumImpact();
            _capture(
              context,
              widget.calendar.controller,
              at: day.add(
                Duration(minutes: (d.localPosition.dy / h * 4).floor() * 15),
              ),
            );
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(left: BorderSide(color: c.hairline)),
                  ),
                ),
              ),
              ...blocks,
              if (sameDay(day, now))
                Positioned(
                  top: (now.hour + now.minute / 60) * h - 3.5,
                  left: -3.5,
                  right: 0,
                  child: const IgnorePointer(
                    child: Row(
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xffef4444),
                          ),
                          child: SizedBox.square(dimension: 7),
                        ),
                        Expanded(
                          child: Divider(
                            height: 1.5,
                            thickness: 1.5,
                            color: Color(0xffef4444),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        if (widget.days.length > 1)
          Row(
            children: [
              const SizedBox(width: 44),
              for (final d in widget.days)
                Expanded(
                  child: Center(child: Text(DateFormat('M/d').format(d))),
                ),
            ],
          ),
        Expanded(
          child: SingleChildScrollView(
            controller: scroll,
            padding: EdgeInsets.only(
              top: 12,
              bottom: 112 + MediaQuery.paddingOf(context).bottom,
            ),
            child: SizedBox(
              height: h * 24,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (int i = 0; i < 24; i++)
                    Positioned(
                      top: h * i - 9,
                      left: 0,
                      right: 0,
                      height: 18,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 44,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${i.toString().padLeft(2, '0')}:00',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: c.onSurfaceVariant,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Divider(color: c.hairline, height: 1),
                          ),
                        ],
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(width: 44),
                      for (final day in widget.days) column(day),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
