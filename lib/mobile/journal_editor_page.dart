import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../journal/journal_layout.dart';
import '../journal/journal_scrapbook_editor.dart';

/// A journal editor that stays usable when the iPhone keyboard is open.
class MobileJournalEditorPage extends StatefulWidget {
  const MobileJournalEditorPage({
    super.key,
    this.record,
    this.onAssist,
    required this.onSave,
    this.onDelete,
    this.onSaveAsset,
    this.onLoadAsset,
    this.onListCachedAssets,
    this.draftKey = 'new',
    this.onLoadDraft,
    this.onSaveDraft,
    this.onClearDraft,
    this.onLoadVersions,
    this.onAddVersion,
  });

  final Map<String, dynamic>? record;
  final Future<String> Function(String)? onAssist;
  final Future<void> Function(Map<String, dynamic> payload, String? syncId)
  onSave;
  final Future<void> Function(String syncId)? onDelete;
  final Future<String> Function(Uint8List bytes)? onSaveAsset;
  final Future<Uint8List?> Function(String hash)? onLoadAsset;
  final Future<List<String>> Function()? onListCachedAssets;
  final String draftKey;
  final Future<Map<String, dynamic>?> Function(String key)? onLoadDraft;
  final Future<void> Function(String key, Map<String, dynamic> draft)?
  onSaveDraft;
  final Future<void> Function(String key)? onClearDraft;
  final Future<List<Map<String, dynamic>>> Function(String key)? onLoadVersions;
  final Future<void> Function(String key, Map<String, dynamic> version)?
  onAddVersion;

  @override
  State<MobileJournalEditorPage> createState() =>
      _MobileJournalEditorPageState();
}

class _MobileJournalEditorPageState extends State<MobileJournalEditorPage> {
  late final TextEditingController _title;
  late final TextEditingController _content;
  late final Map<String, dynamic> _old;
  late final List<String> _assets;
  late JournalLayout _layout;
  int _activePage = 0;
  late DateTime _date;
  late String _mood;
  String? weather;
  bool _busy = false;
  String? _error;
  Timer? _draftTimer;
  bool _draftDirty = false;

  @override
  void initState() {
    super.initState();
    final raw = widget.record?['payload'];
    _old = raw is Map ? Map<String, dynamic>.from(raw) : {};
    _title = TextEditingController(text: _old['title']?.toString() ?? '');
    _content = TextEditingController(text: _old['content']?.toString() ?? '');
    _assets = (_old['imageAssets'] as List? ?? const [])
        .map((value) => value.toString())
        .toList();
    _layout = JournalLayout.fromJson(
      _old['layout']?.toString(),
      legacyContent: _old['content']?.toString() ?? '',
      imageCount: _assets.length,
    );
    final firstText = _layout.pages
        .expand((page) => page.blocks)
        .where((block) => block.type == 'text')
        .firstOrNull;
    _content.text = firstText?.text ?? '';
    _date = DateTime.tryParse('${_old['date']}')?.toLocal() ?? DateTime.now();
    weather = _old['weather']?.toString();
    _mood = _old['mood']?.toString() ?? 'calm';
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerDraft());
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    if (_draftDirty) unawaited(_persistDraft());
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final title = _title.text.trim();
    final content = _layout.plainText.trim();
    if (title.isEmpty && content.isEmpty && _assets.isEmpty) {
      setState(() => _error = '请先写一点内容、填写标题或添加照片');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final now = DateTime.now();
      if (_old.isNotEmpty && widget.onAddVersion != null) {
        await widget.onAddVersion!(widget.draftKey, {
          'savedAt': _old['updatedAt'] ?? _old['createdAt'],
          'title': _old['title'],
          'content': _old['content'] ?? '',
          'layout': _old['layout'],
          'imageAssets': List<String>.from(
            (_old['imageAssets'] as List? ?? const []).map(
              (value) => value.toString(),
            ),
          ),
          'date': _old['date'],
          'mood': _old['mood'] ?? 'calm',
        });
      }
      await widget.onSave(
        journalPayload(
          previous: {..._old, if (weather != null) 'weather': weather},
          date: _date,
          title: title,
          content: _layout.plainText,
          mood: _mood,
          imageAssets: _assets,
          layout: _layout.toJson(),
          now: now,
        ),
        widget.record?['syncId']?.toString(),
      );
      await _clearDraft();
      if (mounted) Navigator.pop(context, 'saved');
    } catch (error) {
      if (mounted) setState(() => _error = '保存失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _queueDraft() {
    _draftDirty = true;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 350), _persistDraft);
  }

  Map<String, dynamic> _draftPayload() => {
    'savedAt': DateTime.now().toUtc().toIso8601String(),
    'title': _title.text,
    'content': _layout.plainText,
    'layout': _layout.toJson(),
    'imageAssets': List<String>.from(_assets),
    'date': _date.toUtc().toIso8601String(),
    'mood': _mood,
    'weather': weather,
  };

  Future<void> _persistDraft() async {
    final save = widget.onSaveDraft;
    if (!_draftDirty || save == null) return;
    try {
      await save(widget.draftKey, _draftPayload());
      _draftDirty = false;
    } catch (_) {
      // A failed draft write must never interrupt editing.
    }
  }

  Future<void> _clearDraft() async {
    _draftTimer?.cancel();
    _draftDirty = false;
    try {
      await widget.onClearDraft?.call(widget.draftKey);
    } catch (_) {}
  }

  Future<void> _offerDraft() async {
    final load = widget.onLoadDraft;
    if (load == null) return;
    Map<String, dynamic>? draft;
    try {
      draft = await load(widget.draftKey);
    } catch (_) {
      return;
    }
    if (!mounted || draft == null) return;
    final draftAt = DateTime.tryParse('${draft['savedAt']}');
    final recordAt = DateTime.tryParse('${_old['updatedAt']}');
    if (draftAt != null && recordAt != null && !draftAt.isAfter(recordAt)) {
      await _clearDraft();
      return;
    }
    final restore = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('恢复未完成的手账？'),
        content: const Text('发现上次退出前自动保存的内容，可以继续编辑。'),
        actions: [
          if (widget.record != null && widget.onDelete != null)
            IconButton(
              tooltip: '删除手账',
              onPressed: _busy ? null : _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('丢弃草稿'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (restore != true) {
      await _clearDraft();
      return;
    }
    final assets = (draft['imageAssets'] as List? ?? const [])
        .map((value) => value.toString())
        .toList();
    final layout = JournalLayout.fromJson(
      draft['layout']?.toString(),
      legacyContent: draft['content']?.toString() ?? '',
      imageCount: assets.length,
    );
    setState(() {
      _title.text = draft?['title']?.toString() ?? '';
      _assets
        ..clear()
        ..addAll(assets);
      _layout = layout;
      _content.text = layout.plainText;
      _date = DateTime.tryParse('${draft?['date']}')?.toLocal() ?? _date;
      weather = draft?['weather']?.toString() ?? weather;
      _mood = draft?['mood']?.toString() ?? _mood;
      _draftDirty = true;
    });
    _queueDraft();
  }

  Future<void> _pickPhotos([int? pageIndex]) async {
    final saveAsset = widget.onSaveAsset;
    if (_busy || saveAsset == null) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: true,
        withData: true,
      );
      if (result == null || !mounted) return;
      setState(() {
        _busy = true;
        _error = null;
      });
      for (final file in result.files) {
        final bytes = file.bytes;
        if (bytes == null) throw StateError('无法读取 ${file.name}');
        final hash = await saveAsset(bytes);
        if (mounted && !_assets.contains(hash)) {
          setState(() {
            _assets.add(hash);
            _layout.addPhoto(pageIndex ?? _activePage, _assets.length - 1);
          });
          _queueDraft();
        }
      }
    } catch (error) {
      if (mounted) setState(() => _error = '添加照片失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final syncId = widget.record?['syncId']?.toString();
    if (syncId == null || widget.onDelete == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这篇日记？'),
        content: const Text('删除后会同步到电脑和其他设备。'),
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
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDelete!(syncId);
      await _clearDraft();
      if (mounted) Navigator.pop(context, 'deleted');
    } catch (error) {
      if (mounted) setState(() => _error = '删除失败：$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreCachedPhoto() async {
    final listAssets = widget.onListCachedAssets;
    final loadAsset = widget.onLoadAsset;
    if (_busy || listAssets == null || loadAsset == null) return;
    try {
      final candidates = (await listAssets())
          .where((hash) => !_assets.contains(hash))
          .toList();
      if (!mounted) return;
      if (candidates.isEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('没有可找回的缓存照片')));
        return;
      }
      final chosen = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height * 0.6,
            child: Column(
              children: [
                const ListTile(
                  title: Text('找回手机缓存照片'),
                  subtitle: Text('选择先前拍过但未显示在日记中的照片'),
                ),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: 8,
                          crossAxisSpacing: 8,
                        ),
                    itemCount: candidates.length,
                    itemBuilder: (context, index) {
                      final hash = candidates[index];
                      return InkWell(
                        onTap: () => Navigator.pop(sheetContext, hash),
                        child: FutureBuilder<Uint8List?>(
                          future: loadAsset(hash),
                          builder: (context, snapshot) => snapshot.data == null
                              ? ColoredBox(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainer,
                                  child: const Icon(Icons.image_outlined),
                                )
                              : Image.memory(snapshot.data!, fit: BoxFit.cover),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      if (chosen != null && mounted) {
        setState(() {
          _assets.add(chosen);
          _layout.addPhoto(_activePage, _assets.length - 1);
        });
        _queueDraft();
      }
    } catch (error) {
      if (mounted) setState(() => _error = '找回照片失败：$error');
    }
  }

  void _syncContentFromLayout() {
    final firstText = _layout.pages
        .expand((page) => page.blocks)
        .where((block) => block.type == 'text')
        .firstOrNull;
    _content.text = firstText?.text ?? '';
    if (mounted) setState(() {});
    _queueDraft();
  }

  void _removePhoto(int index) {
    if (index < 0 || index >= _assets.length) return;
    setState(() => _assets.removeAt(index));
    _queueDraft();
  }

  Future<void> _openFullscreenCanvas() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (routeContext) => StatefulBuilder(
          builder: (routeContext, setRouteState) => Scaffold(
            appBar: AppBar(
              title: const Text('手账画布'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(routeContext),
                  child: const Text('完成'),
                ),
                const SizedBox(width: 8),
              ],
            ),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                child: JournalScrapbookEditor(
                  layout: _layout,
                  onChanged: _syncContentFromLayout,
                  loadPhoto: (index) async {
                    if (index < 0 || index >= _assets.length) return null;
                    return widget.onLoadAsset?.call(_assets[index]);
                  },
                  onAddPhoto: widget.onSaveAsset == null || _busy
                      ? null
                      : (pageIndex) async {
                          await _pickPhotos(pageIndex);
                          setRouteState(() {});
                        },
                  onRemovePhoto: (index) {
                    _removePhoto(index);
                    setRouteState(() {});
                  },
                  onPageChanged: (index) => _activePage = index,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _showVersions() async {
    final load = widget.onLoadVersions;
    if (load == null) return;
    final versions = await load(widget.draftKey);
    if (!mounted) return;
    if (versions.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('还没有可恢复的历史版本')));
      return;
    }
    final selected = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .65,
          child: Column(
            children: [
              const ListTile(
                leading: Icon(Icons.history_rounded),
                title: Text('历史版本'),
                subtitle: Text('选择一个版本恢复到画布'),
              ),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  itemCount: versions.length,
                  itemBuilder: (context, index) {
                    final version = versions[versions.length - 1 - index];
                    final content = version['content']?.toString() ?? '';
                    final time = DateTime.tryParse('${version['savedAt']}')
                        ?.toLocal();
                    final timeLabel = time == null
                        ? '时间未知'
                        : '${time.month}月${time.day}日 '
                              '${time.hour.toString().padLeft(2, '0')}:'
                              '${time.minute.toString().padLeft(2, '0')}';
                    return ListTile(
                      title: Text(
                        version['title']?.toString().trim().isNotEmpty == true
                            ? version['title'].toString()
                            : '未命名版本',
                      ),
                      subtitle: Text(
                        '$timeLabel\n${content.length > 48 ? '${content.substring(0, 48)}…' : content}',
                        maxLines: 3,
                      ),
                      trailing: const Icon(Icons.restore_rounded),
                      onTap: () => Navigator.pop(sheetContext, version),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    final assets = (selected['imageAssets'] as List? ?? const [])
        .map((value) => value.toString())
        .toList();
    final layout = JournalLayout.fromJson(
      selected['layout']?.toString(),
      legacyContent: selected['content']?.toString() ?? '',
      imageCount: assets.length,
    );
    setState(() {
      _title.text = selected['title']?.toString() ?? '';
      _assets
        ..clear()
        ..addAll(assets);
      _layout = layout;
      _content.text = layout.plainText;
      _date = DateTime.tryParse('${selected['date']}')?.toLocal() ?? _date;
      _mood = selected['mood']?.toString() ?? _mood;
    });
    _queueDraft();
  }

  Future<void> assist(bool polish) async {
    final original = _content.text;
    if (_busy || widget.onAssist == null) return;
    if (polish && original.trim().isEmpty) {
      setState(() => _error = '请先写一点正文');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final answer = await widget.onAssist!(
        polish
            ? '请只润色这段日记，保留细节与语气，直接输出正文：\n$original'
            : '根据今天实际完成的日程，生成自然克制的日记草稿，不虚构，直接输出正文。',
      );
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('预览正文'),
          content: SingleChildScrollView(child: SelectableText(answer)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(polish ? '替换正文' : '追加草稿'),
            ),
          ],
        ),
      );
      if (accepted == true && mounted) {
        setState(() {
          _content.text = polish || _content.text.isEmpty
              ? answer
              : '${_content.text}\n\n$answer';
          _layout.replaceFirstText(_content.text);
        });
        _queueDraft();
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: scheme.surface,
      appBar: AppBar(
        backgroundColor: scheme.surface,
        toolbarHeight: 48,
        elevation: 0,
        scrolledUnderElevation: 0,
        actions: [
          if (widget.onAssist != null) ...[
            IconButton(
              tooltip: '合成今日草稿',
              onPressed: _busy ? null : () => assist(false),
              icon: const Icon(Icons.auto_awesome_outlined),
            ),
            IconButton(
              tooltip: 'AI 润色',
              onPressed: _busy ? null : () => assist(true),
              icon: const Icon(Icons.draw_outlined),
            ),
          ],
          if (widget.record != null && widget.onDelete != null)
            IconButton(
              tooltip: '删除',
              onPressed: _busy ? null : _delete,
              icon: const Icon(Icons.delete_outline),
            ),
          TextButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? '保存中' : '保存日记'),
          ),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () async {
                            final value = await showDatePicker(
                              context: context,
                              initialDate: _date,
                              firstDate: DateTime(2000),
                              lastDate: DateTime(2100),
                            );
                            if (value != null && mounted) {
                              setState(() => _date = value);
                              _queueDraft();
                            }
                          },
                    icon: const Icon(Icons.event_outlined),
                    label: Text('${_date.year}年${_date.month}月${_date.day}日'),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _title,
                  onChanged: (_) => _queueDraft(),
                  textInputAction: TextInputAction.next,
                  maxLength: 80,
                  style: const TextStyle(
                    fontSize: 25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.5,
                  ),
                  decoration: const InputDecoration(
                    hintText: '给今天起个名字',
                    counterText: '',
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _content,
                  onChanged: (value) {
                    setState(() => _layout.replaceFirstText(value));
                    _queueDraft();
                  },
                  minLines: 7,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  scrollPadding: const EdgeInsets.only(bottom: 150),
                  decoration: const InputDecoration(
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    hintText: '写下今天的故事…',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: 20),
                Text('今天的心情', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children:
                      const [
                            ('happy', '😊 开心'),
                            ('calm', '🙂 平静'),
                            ('fulfilled', '🥰 充实'),
                            ('tired', '😮‍💨 疲惫'),
                            ('anxious', '😰 焦虑'),
                            ('sad', '😔 低落'),
                          ]
                          .map(
                            (item) => ChoiceChip(
                              label: Text(item.$2),
                              selected: _mood == item.$1,
                              onSelected: (_) {
                                setState(() => _mood = item.$1);
                                _queueDraft();
                              },
                            ),
                          )
                          .toList(),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Text(
                      '手账画布',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const Spacer(),
                    if (widget.onListCachedAssets != null)
                      TextButton(
                        onPressed: _busy ? null : _restoreCachedPhoto,
                        child: const Text('找回缓存'),
                      ),
                    if (widget.onLoadVersions != null)
                      IconButton(
                        tooltip: '历史版本',
                        onPressed: _showVersions,
                        icon: const Icon(Icons.history_rounded),
                      ),
                    IconButton(
                      tooltip: '全屏编辑手账',
                      onPressed: _openFullscreenCanvas,
                      icon: const Icon(Icons.fullscreen_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_assets.isNotEmpty || _old['layout'] != null)
                  JournalScrapbookEditor(
                    layout: _layout,
                    onChanged: _syncContentFromLayout,
                    loadPhoto: (index) async {
                      if (index < 0 || index >= _assets.length) return null;
                      return widget.onLoadAsset?.call(_assets[index]);
                    },
                    onAddPhoto: widget.onSaveAsset == null || _busy
                        ? null
                        : (_) => _pickPhotos(),
                    onRemovePhoto: _removePhoto,
                    onPageChanged: (index) => _activePage = index,
                  ),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null)
                Text(
                  _error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: scheme.error),
                ),
              SizedBox(
                height: 44,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: '添加照片',
                      onPressed: _busy || widget.onSaveAsset == null
                          ? null
                          : () => _pickPhotos(),
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                    ),
                    PopupMenuButton<String>(
                      tooltip: '心情',
                      icon: const Icon(Icons.mood_outlined),
                      onSelected: (v) {
                        setState(() => _mood = v);
                        _queueDraft();
                      },
                      itemBuilder: (_) => [
                        for (final m in const {
                          'happy': '开心',
                          'calm': '平静',
                          'fulfilled': '充实',
                          'sad': '低落',
                          'tired': '疲惫',
                          'anxious': '焦虑',
                        }.entries)
                          CheckedPopupMenuItem(
                            value: m.key,
                            checked: _mood == m.key,
                            child: Text(m.value),
                          ),
                      ],
                    ),
                    PopupMenuButton<String>(
                      tooltip: '天气',
                      icon: const Icon(Icons.cloud_outlined),
                      onSelected: (v) {
                        setState(() => weather = v);
                        _queueDraft();
                      },
                      itemBuilder: (_) => [
                        for (final v in ['晴', '多云', '阴', '雨', '雪'])
                          CheckedPopupMenuItem(
                            value: v,
                            checked: weather == v,
                            child: Text(v),
                          ),
                      ],
                    ),
                    IconButton(
                      tooltip: '收起键盘',
                      onPressed: () => FocusScope.of(context).unfocus(),
                      icon: const Icon(Icons.keyboard_hide_outlined),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Map<String, dynamic> journalPayload({
  required Map<String, dynamic> previous,
  required DateTime date,
  required String title,
  required String content,
  required String mood,
  required List<String> imageAssets,
  required DateTime now,
  String? layout,
}) => {
  ...previous,
  'date': DateTime(date.year, date.month, date.day).toUtc().toIso8601String(),
  'type': previous['type'] ?? 'daily',
  'title': title.isEmpty ? null : title,
  'content': content,
  'mood': mood,
  'imageAssets': List<String>.from(imageAssets),
  if (layout != null || previous['layout'] != null)
    'layout': layout ?? previous['layout'],
  'createdAt': previous['createdAt'] ?? now.toUtc().toIso8601String(),
  'updatedAt': now.toUtc().toIso8601String(),
};
