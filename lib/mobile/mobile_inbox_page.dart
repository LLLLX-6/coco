import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../journal/journal_layout.dart';
import 'mobile_surface.dart';
import '../core/theme/app_strokes.dart';
import 'mobile_sync_controller.dart';

class MobileInboxPage extends StatefulWidget {
  const MobileInboxPage({
    super.key,
    required this.controller,
    required this.onOrganize,
    this.onSchedule,
    required this.onRecordDiet,
  });

  final MobileSyncController controller;
  final ValueChanged<String> onOrganize;
  final Future<bool?> Function(String)? onSchedule;
  final Future<bool> Function(Uint8List bytes, DateTime capturedAt)
  onRecordDiet;

  @override
  State<MobileInboxPage> createState() => _MobileInboxPageState();
}

class _MobileInboxPageState extends State<MobileInboxPage> {
  final _input = TextEditingController();
  late Future<List<Map<String, dynamic>>> _records;
  Uint8List? _photo;
  bool _saving = false;
  String? open;

  @override
  void initState() {
    super.initState();
    _records = widget.controller.records('inbox');
    widget.controller.addListener(_reload);
  }

  @override
  void didUpdateWidget(covariant MobileInboxPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_reload);
      widget.controller.addListener(_reload);
      _reload();
    }
  }

  void _reload() {
    if (!mounted) return;
    final updated = widget.controller.records('inbox');
    setState(() {
      _records = updated;
    });
  }

  @override
  void dispose() {
    widget.controller.removeListener(_reload);
    _input.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final selected = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (!mounted || selected == null) return;
    final bytes = selected.files.single.bytes;
    if (bytes == null) return _message('照片读取失败，请重新选择');
    if (bytes.length > 15 * 1024 * 1024) {
      return _message('照片不能超过 15 MB');
    }
    setState(() => _photo = Uint8List.fromList(bytes));
  }

  Future<void> _save() async {
    final text = _input.text.trim();
    if (_saving || (text.isEmpty && _photo == null)) return;
    setState(() => _saving = true);
    try {
      final hash = _photo == null
          ? null
          : await widget.controller.saveAsset(_photo!);
      final now = DateTime.now().toUtc().toIso8601String();
      await widget.controller.upsert('inbox', {
        'text': text,
        'imageAsset': hash,
        'createdAt': now,
        'updatedAt': now,
        'processed': false,
      });
      if (!mounted) return;
      _input.clear();
      setState(() => _photo = null);
      _message('已保存，离线时也会保留');
    } catch (error) {
      if (mounted) _message('保存失败：$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _setProcessed(Map<String, dynamic> record, bool value) async {
    final payload = Map<String, dynamic>.from(record['payload'] as Map);
    await widget.controller.upsert('inbox', {
      ...payload,
      'processed': value,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    }, syncId: record['syncId']?.toString());
  }

  Future<void> _edit(Map<String, dynamic> record) async {
    final payload = Map<String, dynamic>.from(record['payload'] as Map);
    final input = TextEditingController(
      text: payload['text']?.toString() ?? '',
    );
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改收集内容'),
        content: TextField(
          controller: input,
          autofocus: true,
          maxLines: 5,
          maxLength: 4000,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, input.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value == null ||
        (value.isEmpty &&
            payload['imageAsset']?.toString().isNotEmpty != true)) {
      return;
    }
    await widget.controller.upsert('inbox', {
      ...payload,
      'text': value,
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    }, syncId: record['syncId']?.toString());
  }

  Future<void> _delete(Map<String, dynamic> record) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条收集？'),
        content: const Text('删除后，其他设备同步时也会移除它。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (yes == true) {
      final id = record['syncId']?.toString();
      if (id != null) await widget.controller.delete('inbox', id);
    }
  }

  Future<void> _addToJournal(Map<String, dynamic> record) async {
    final payload = Map<String, dynamic>.from(record['payload'] as Map);
    final at = DateTime.now();
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('放进手账？'),
        content: Text('这条文字和照片会加入 ${DateFormat('M月d日').format(at)} 的手账。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('归入今日日记'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      final journals = await widget.controller.records('journal');
      final existing = journals.where((item) {
        final p = item['payload'] as Map;
        final date = DateTime.tryParse('${p['date']}')?.toLocal();
        return p['type'] == 'daily' &&
            date != null &&
            date.year == at.year &&
            date.month == at.month &&
            date.day == at.day;
      }).firstOrNull;
      final old = existing?['payload'] is Map
          ? Map<String, dynamic>.from(existing!['payload'] as Map)
          : <String, dynamic>{};
      final assets = (old['imageAssets'] as List? ?? const [])
          .map((value) => value.toString())
          .toList();
      final layout = JournalLayout.fromJson(
        old['layout']?.toString(),
        legacyContent: old['content']?.toString() ?? '',
        imageCount: assets.length,
      );
      final text = payload['text']?.toString().trim() ?? '';
      if (text.isNotEmpty) layout.addText(layout.pages.length - 1, text: text);
      final hash = payload['imageAsset']?.toString();
      if (hash != null && hash.isNotEmpty) {
        assets.add(hash);
        layout.addPhoto(layout.pages.length - 1, assets.length - 1);
      }
      final now = DateTime.now().toUtc().toIso8601String();
      await widget.controller.upsert('journal', {
        ...old,
        'title': old['title'] ?? '${at.month}月${at.day}日的手账',
        'date':
            (old['date'] ??
            DateTime(at.year, at.month, at.day).toUtc().toIso8601String()),
        'type': 'daily',
        'content': layout.plainText,
        'layout': layout.toJson(),
        'imageAssets': assets,
        'mood': old['mood'] ?? 'calm',
        'createdAt': old['createdAt'] ?? now,
        'updatedAt': now,
      }, syncId: existing?['syncId']?.toString());
      await _setProcessed(record, true);
      if (mounted) _message('已加入手账，联网后自动同步');
    } catch (error) {
      if (mounted) _message('整理失败：$error');
    }
  }

  Future<void> _recordDiet(Map<String, dynamic> record) async {
    final payload = record['payload'] as Map;
    final hash = payload['imageAsset']?.toString();
    if (hash == null || hash.isEmpty) return;
    final bytes = await widget.controller.asset(hash);
    if (!mounted) return;
    if (bytes == null) return _message('照片尚未缓存，连接电脑后重试');
    try {
      final capturedAt =
          DateTime.tryParse('${payload['createdAt']}')?.toLocal() ??
          DateTime.now();
      if (await widget.onRecordDiet(bytes, capturedAt)) {
        await _setProcessed(record, true);
        if (mounted) _message('饮食已记录');
      }
    } catch (error) {
      if (mounted) _message('饮食记录失败：$error');
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<List<Map<String, dynamic>>>(
        future: _records,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final items = snapshot.data!
            ..sort((a, b) {
              final ap = a['payload'] as Map;
              final bp = b['payload'] as Map;
              return '${bp['createdAt']}'.compareTo('${ap['createdAt']}');
            });
          final pending = items.where(
            (item) => (item['payload'] as Map)['processed'] != true,
          );
          final done = items.where(
            (item) => (item['payload'] as Map)['processed'] == true,
          );
          return RefreshIndicator(
            onRefresh: widget.controller.sync,
            child: CustomScrollView(
              slivers: [
                MobileTitle('收集箱', subtitle: '待整理 ${pending.length}'),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    4,
                    16,
                    112 + MediaQuery.paddingOf(context).bottom,
                  ),
                  sliver: SliverList.list(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.hairline,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextField(
                                controller: _input,
                                maxLines: 3,
                                maxLength: 4000,
                                decoration: const InputDecoration(
                                  hintText: '记下一件事、一个想法…',
                                  border: InputBorder.none,
                                ),
                              ),
                              if (_photo != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.memory(
                                      _photo!,
                                      height: 96,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                              Row(
                                children: [
                                  TextButton.icon(
                                    onPressed: _saving ? null : _pickPhoto,
                                    icon: const Icon(
                                      Icons.add_a_photo_outlined,
                                      size: 18,
                                    ),
                                    label: const Text('照片'),
                                  ),
                                  if (_photo != null)
                                    IconButton(
                                      tooltip: '移除照片',
                                      onPressed: () =>
                                          setState(() => _photo = null),
                                      icon: const Icon(Icons.close_rounded),
                                    ),
                                  const Spacer(),
                                  FilledButton(
                                    onPressed: _saving ? null : _save,
                                    child: const Text('收进来'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        '待整理 ${pending.length}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      if (pending.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Text('这里很清爽。想到什么随时记下来。'),
                        ),
                      for (final item in pending) _tile(item),
                      if (done.isNotEmpty)
                        ExpansionTile(
                          title: Text('已整理 ${done.length}'),
                          children: [for (final item in done) _tile(item)],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );

  Widget _tile(Map<String, dynamic> record) {
    final payload = Map<String, dynamic>.from(record['payload'] as Map);
    final text = payload['text']?.toString() ?? '';
    final hash = payload['imageAsset']?.toString();
    final processed = payload['processed'] == true;
    final date = DateTime.tryParse('${payload['createdAt']}')?.toLocal();
    final id = record['syncId'].toString();
    return Dismissible(
      key: ValueKey(id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        color: Colors.teal.withValues(alpha: .1),
        child: Text(processed ? '放回待整理' : '标记已整理'),
      ),
      confirmDismiss: (_) async {
        await _setProcessed(record, !processed);
        return false;
      },
      child: InkWell(
        onTap: () => setState(() => open = open == id ? null : id),
        borderRadius: BorderRadius.circular(8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Theme.of(context).colorScheme.hairline),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (hash != null && hash.isNotEmpty)
                  _InboxImage(controller: widget.controller, hash: hash),
                if (text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      text,
                      style: const TextStyle(fontSize: 15, height: 1.55),
                    ),
                  ),
                const SizedBox(height: 4),
                Text(
                  date == null ? '' : DateFormat('M月d日 HH:mm').format(date),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (open == id)
                  Wrap(
                    spacing: 2,
                    runSpacing: 0,
                    alignment: WrapAlignment.end,
                    children: [
                      if (!processed &&
                          widget.onSchedule != null &&
                          text.trim().isNotEmpty)
                        TextButton(
                          onPressed: () async {
                            final ok = await widget.onSchedule!(text);
                            if (ok == true && mounted) {
                              await _setProcessed(record, true);
                            }
                          },
                          child: const Text('转为日程'),
                        ),
                      if (!processed && text.trim().isNotEmpty)
                        TextButton(
                          onPressed: () => widget.onOrganize(text),
                          child: Text(hash == null ? '请 Coco 整理' : '按文字整理'),
                        ),
                      if (!processed)
                        TextButton(
                          onPressed: () => _addToJournal(record),
                          child: const Text('归入今日日记'),
                        ),
                      if (!processed && hash != null && hash.isNotEmpty)
                        TextButton(
                          onPressed: () => _recordDiet(record),
                          child: const Text('记为饮食'),
                        ),
                      IconButton(
                        tooltip: '编辑',
                        onPressed: () => _edit(record),
                        icon: const Icon(Icons.edit_outlined),
                      ),
                      IconButton(
                        tooltip: processed ? '放回待整理' : '标记已整理',
                        onPressed: () => _setProcessed(record, !processed),
                        icon: Icon(
                          processed
                              ? Icons.undo_rounded
                              : Icons.check_circle_outline_rounded,
                        ),
                      ),
                      IconButton(
                        tooltip: '删除',
                        onPressed: () => _delete(record),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InboxImage extends StatefulWidget {
  const _InboxImage({required this.controller, required this.hash});

  final MobileSyncController controller;
  final String hash;

  @override
  State<_InboxImage> createState() => _InboxImageState();
}

class _InboxImageState extends State<_InboxImage> {
  late Future<Uint8List?> _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = widget.controller.asset(widget.hash);
  }

  @override
  void didUpdateWidget(covariant _InboxImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hash != widget.hash ||
        oldWidget.controller != widget.controller) {
      _bytes = widget.controller.asset(widget.hash);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: _bytes,
    builder: (context, snapshot) => snapshot.hasData
        ? ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(snapshot.data!, height: 136, fit: BoxFit.cover),
          )
        : const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text('照片暂未缓存，连接电脑后可查看'),
          ),
  );
}
