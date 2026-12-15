import '../ui/widgets/polished_widgets.dart';

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../ai/timetable_models.dart';
import 'mobile_sync_controller.dart';
import 'timetable_import_logic.dart';

class TimetableImportPage extends StatefulWidget {
  const TimetableImportPage({super.key, required this.controller});
  final MobileSyncController controller;

  @override
  State<TimetableImportPage> createState() => _TimetableImportPageState();
}

class _CourseDraft {
  _CourseDraft(this.source)
    : title = source.title,
      weekday = source.weekday,
      startTime = source.startTime ?? '',
      endTime = source.endTime ?? '',
      location = source.location,
      weeksText = source.weeks.isEmpty ? '' : source.weeks.join(',');
  final TimetableCourse source;
  bool selected = true;
  String title;
  int weekday;
  String startTime;
  String endTime;
  String location;
  String weeksText;
}

class _TimetableImportPageState extends State<TimetableImportPage> {
  Uint8List? photo;
  String mime = 'image/jpeg';
  DateTime? termMonday;
  List<_CourseDraft> drafts = [];
  List<String> warnings = [];
  bool busy = false;
  String? error;

  Future<void> _pickImage() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (!mounted || picked == null) return;
    final file = picked.files.single;
    if (file.bytes == null) {
      setState(() => error = '照片读取失败，请重新选择');
      return;
    }
    if (file.bytes!.length > 15 * 1024 * 1024) {
      setState(() => error = '图片不能超过 15 MB');
      return;
    }
    final extension = file.extension?.toLowerCase();
    if (extension != null &&
        !const {'jpg', 'jpeg', 'png', 'webp', 'gif'}.contains(extension)) {
      setState(() => error = '暂不支持此图片格式，请先截屏为 PNG 或选择 JPEG 照片');
      return;
    }
    setState(() {
      photo = Uint8List.fromList(file.bytes!);
      mime = switch (extension) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => 'image/jpeg',
      };
      drafts = [];
      error = null;
    });
  }

  Future<void> _recognize() async {
    if (photo == null || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = TimetableAnalysis.fromJson(
        await widget.controller.analyzeTimetable(photo!, mime),
      );
      if (!mounted) return;
      setState(() {
        drafts = result.courses.map(_CourseDraft.new).toList();
        warnings = result.warnings;
        if (drafts.isEmpty) error = '没有识别出课程。请换一张更清晰的完整课程表。';
      });
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString().replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _pickTerm() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: termMonday ?? now.subtract(Duration(days: now.weekday - 1)),
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 3),
      helpText: '选择学期第一周的任意一天',
    );
    if (picked == null) return;
    setState(
      () => termMonday = DateTime(
        picked.year,
        picked.month,
        picked.day - picked.weekday + 1,
      ),
    );
  }

  Future<void> _import() async {
    if (busy) return;
    setState(() => error = null);
    try {
      if (termMonday == null) throw const FormatException('请先选择学期第一周');
      final selected = drafts.where((draft) => draft.selected).toList();
      if (selected.isEmpty) throw const FormatException('请至少选择一门课程');
      final payloads = <Map<String, dynamic>>[];
      for (final draft in selected) {
        try {
          payloads.add(
            courseSchedulePayload(
              course: draft.source,
              termMonday: termMonday!,
              weeksText: draft.weeksText,
              title: draft.title,
              startTime: draft.startTime,
              endTime: draft.endTime,
              location: draft.location,
              weekday: draft.weekday,
            ),
          );
        } on FormatException catch (e) {
          throw FormatException('「${draft.title}」：${e.message}');
        }
      }
      final existing = await widget.controller.records('schedule');
      final duplicates = <String>[];
      final collisions = <String>[];
      for (final incoming in payloads) {
        final start = DateTime.parse(incoming['start'] as String).toLocal();
        for (final record in existing) {
          final p = record['payload'];
          if (p is! Map || p['category'] != 'course') continue;
          final oldStart = DateTime.tryParse('${p['start']}')?.toLocal();
          if (oldStart == null ||
              p['termStart'] != incoming['termStart'] ||
              oldStart.weekday != start.weekday) {
            continue;
          }
          final overlap = (p['courseWeeks'] as List? ?? const [])
              .whereType<num>()
              .map((value) => value.toInt())
              .toSet()
              .intersection((incoming['courseWeeks'] as List<int>).toSet());
          if (overlap.isEmpty) continue;
          final sameTime =
              oldStart.hour == start.hour && oldStart.minute == start.minute;
          if (sameTime && p['title'] == incoming['title']) {
            duplicates.add(incoming['title'] as String);
          } else if (sameTime) {
            collisions.add('${incoming['title']} 与 ${p['title']}');
          }
        }
      }
      if (duplicates.isNotEmpty) {
        throw FormatException(
          '已有相同课程：${duplicates.toSet().join('、')}。请取消勾选，避免重复导入',
        );
      }
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('确认导入课程'),
          content: Text(
            '将保存 ${payloads.length} 门课程，只在所选周次出现。'
            '${collisions.isEmpty ? '' : '\n\n可能的时间冲突：${collisions.toSet().join('、')}'}'
            '\n\n照片和识别结果不会自动加入日程。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('继续检查'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('确认导入'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      setState(() => busy = true);
      await widget.controller.importSchedules(payloads);
      if (mounted) Navigator.pop(context, payloads.length);
    } catch (e) {
      if (mounted) {
        setState(() => error = e is FormatException ? e.message : e.toString());
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('识别课程表')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Text('从照片整理到日程', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          const Text('先识别，再逐门核对名称、时间、教室与周次。只有你确认后才保存。'),
          const SizedBox(height: 16),
          if (photo != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.memory(photo!, height: 190, fit: BoxFit.contain),
            ),
          OutlinedButton.icon(
            onPressed: busy ? null : _pickImage,
            icon: const Icon(Icons.add_photo_alternate_outlined),
            label: Text(photo == null ? '选择或拍摄课程表' : '更换照片'),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: photo == null || busy ? null : _recognize,
            icon: const Icon(Icons.auto_awesome_outlined),
            label: Text(busy ? '处理中…' : '用 Coco 识别'),
          ),
          const SizedBox(height: 8),
          Text(
            '需要电脑在线。照片会发送至电脑配置的视觉模型服务，API Key 不会发送到手机。',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (drafts.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('核对课程', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _pickTerm,
              icon: const Icon(Icons.event_outlined),
              label: Text(
                termMonday == null
                    ? '选择学期第一周'
                    : '第一周：${DateFormat('yyyy/M/d').format(termMonday!)} 周一',
              ),
            ),
            const SizedBox(height: 4),
            const Text('看不清的时间或周次不会猜测，请手动补全。周次支持 1-16、1-16单、2,4,6。'),
            for (var i = 0; i < drafts.length; i++) _draftCard(i),
            for (final warning in warnings)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('提醒：$warning'),
              ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy ? null : _import,
              child: const Text('检查并导入所选课程'),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _draftCard(int index) {
    final draft = drafts[index];
    Widget field(
      String label,
      String value,
      ValueChanged<String> onChanged, {
      String? hint,
    }) => TextFormField(
      key: ValueKey('$index:$label'),
      initialValue: value,
      onChanged: onChanged,
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ThingsTile(
              contentPadding: EdgeInsets.zero,
              title: Text('课程 ${index + 1}'),
              value: draft.selected,
              onChanged: (value) =>
                  setState(() => draft.selected = value ?? false),
            ),
            field('课程名称', draft.title, (value) => draft.title = value),
            DropdownButtonFormField<int>(
              initialValue: draft.weekday,
              decoration: const InputDecoration(labelText: '星期'),
              items: [
                for (var day = 1; day <= 7; day++)
                  DropdownMenuItem(
                    value: day,
                    child: Text('星期${'一二三四五六日'[day - 1]}'),
                  ),
              ],
              onChanged: (value) {
                if (value != null) draft.weekday = value;
              },
            ),
            Row(
              children: [
                Expanded(
                  child: field(
                    '开始时间',
                    draft.startTime,
                    (value) => draft.startTime = value,
                    hint: '08:00',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: field(
                    '结束时间',
                    draft.endTime,
                    (value) => draft.endTime = value,
                    hint: '09:40',
                  ),
                ),
              ],
            ),
            field(
              '上课周次',
              draft.weeksText,
              (value) => draft.weeksText = value,
              hint: '1-16 或 1-16单',
            ),
            field('教室 / 地点', draft.location, (value) => draft.location = value),
            if (draft.source.note.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('识别备注：${draft.source.note}'),
              ),
            if (draft.source.weekText.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('原图周次：${draft.source.weekText}'),
              ),
          ],
        ),
      ),
    );
  }
}
