import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'journal_layout.dart';

/// Shared Windows/PWA scrapbook canvas. Layout coordinates are saved in the
/// same 600-unit page space on both devices; screen scaling is visual only.
class JournalScrapbookEditor extends StatefulWidget {
  const JournalScrapbookEditor({
    super.key,
    required this.layout,
    required this.onChanged,
    required this.loadPhoto,
    this.onAddPhoto,
    this.onRemovePhoto,
    this.onPageChanged,
  });

  final JournalLayout layout;
  final VoidCallback onChanged;
  final Future<Uint8List?> Function(int index) loadPhoto;
  final Future<void> Function(int pageIndex)? onAddPhoto;
  final void Function(int photoIndex)? onRemovePhoto;
  final void Function(int pageIndex)? onPageChanged;

  @override
  State<JournalScrapbookEditor> createState() => _JournalScrapbookEditorState();
}

class _JournalScrapbookEditorState extends State<JournalScrapbookEditor> {
  int _pageIndex = 0;
  String? _selectedId;
  bool _editing = true;
  double _zoom = 1;
  Offset? _gestureStart;
  Offset? _transformStart;
  double _startX = 0;
  double _startY = 0;
  double _startWidth = 0;
  double _startHeight = 0;
  double _startRotation = 0;
  double? _guideX;
  double? _guideY;
  final Map<int, Future<Uint8List?>> _photoLoads = {};
  final List<(String, int)> _undoHistory = [];

  @override
  void didUpdateWidget(covariant JournalScrapbookEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.layout, widget.layout)) {
      _pageIndex = 0;
      _selectedId = null;
      _photoLoads.clear();
      _undoHistory.clear();
    }
  }

  void _changePage(int index) {
    if (index < 0 || index >= widget.layout.pages.length) return;
    setState(() {
      _pageIndex = index;
      _selectedId = null;
    });
    widget.onPageChanged?.call(index);
  }

  void _addText() {
    _remember();
    final block = widget.layout.addText(_pageIndex);
    setState(() => _selectedId = block.id);
    widget.onChanged();
    _editText(block);
  }

  void _addPage() {
    _remember();
    widget.layout.addPage();
    widget.onChanged();
    _changePage(widget.layout.pages.length - 1);
  }

  void _addDecoration(String value) {
    _remember();
    final block = value.startsWith('tape:')
        ? widget.layout.addTape(_pageIndex, value.substring(5))
        : widget.layout.addSticker(
            _pageIndex,
            value.startsWith('sticker:') ? value.substring(8) : value,
          );
    setState(() => _selectedId = block.id);
    widget.onChanged();
  }

  JournalBlock? get _selectedBlock {
    if (_selectedId == null || widget.layout.pages.isEmpty) return null;
    return widget.layout.pages[_pageIndex].blocks
        .where((block) => block.id == _selectedId)
        .firstOrNull;
  }

  void _applyBlockCommand(String command) {
    final block = _selectedBlock;
    if (block == null) return;
    if (command == 'toggle-lock') {
      _remember();
      setState(() => block.locked = !block.locked);
      widget.onChanged();
      return;
    }
    if (block.locked) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('先解锁卡片再调整')));
      return;
    }
    if (command == 'duplicate') {
      _remember();
      final copy = widget.layout.duplicateBlock(_pageIndex, block.id);
      if (copy == null) {
        _undoHistory.removeLast();
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('照片可重新添加，暂不支持复制同一照片卡片')));
        return;
      }
      setState(() => _selectedId = copy.id);
    } else if (command == 'delete') {
      _deleteBlock(block);
      return;
    } else {
      _remember();
      setState(() {
        if (command == 'rotate-left') {
          block.rotation = (block.rotation - 5).clamp(-30, 30);
        } else if (command == 'rotate-right') {
          block.rotation = (block.rotation + 5).clamp(-30, 30);
        } else if (command == 'rotate-reset') {
          block.rotation = 0;
        } else if (command.startsWith('style:')) {
          block.style = command.substring(6);
        }
      });
    }
    widget.onChanged();
  }

  Future<void> _applyTemplate(String template) async {
    final page = widget.layout.pages[_pageIndex];
    if (page.blocks.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('重新排版这一页？'),
        content: const Text('文字和照片不会删除，但卡片的位置和大小会重新排列。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('应用排版'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _remember();
    setState(() => widget.layout.arrangePage(_pageIndex, template));
    widget.onChanged();
  }

  void _deleteBlock(JournalBlock block) {
    if (block.locked) return;
    if (block.type == 'photo') {
      _undoHistory.clear();
    } else {
      _remember();
    }
    final removedPhoto = widget.layout.removeBlock(block.id);
    if (removedPhoto != null) {
      widget.onRemovePhoto?.call(removedPhoto);
      _photoLoads.clear();
    }
    setState(() => _selectedId = null);
    widget.onChanged();
  }

  Future<void> _editText(JournalBlock block) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _TextBlockEditorSheet(initialText: block.text),
    );
    if (!mounted || result == null) return;
    _remember();
    block.text = result;
    block.height = max(
      block.height,
      JournalLayout.estimatedTextHeight(result, block.width),
    );
    JournalLayout.fitBlock(widget.layout.pages[_pageIndex], block);
    setState(() => _selectedId = block.id);
    widget.onChanged();
  }

  void _remember() {
    _undoHistory.add((widget.layout.toJson(), widget.layout.photoCount));
    if (_undoHistory.length > 10) _undoHistory.removeAt(0);
  }

  void _undo() {
    if (_undoHistory.isEmpty) return;
    final (source, photoCount) = _undoHistory.removeLast();
    if (photoCount != widget.layout.photoCount) {
      setState(_undoHistory.clear);
      return;
    }
    final restored = JournalLayout.fromJson(
      source,
      legacyContent: '',
      imageCount: photoCount,
    );
    setState(() {
      widget.layout.pages
        ..clear()
        ..addAll(restored.pages);
      _pageIndex = min(_pageIndex, widget.layout.pages.length - 1);
      _selectedId = null;
    });
    widget.onPageChanged?.call(_pageIndex);
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.layout.pages.isEmpty) return const SizedBox.shrink();
    final page = widget.layout.pages[_pageIndex];
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.chrome_reader_mode_outlined, size: 17),
                  label: Text('阅读'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.edit_outlined, size: 17),
                  label: Text('编辑'),
                ),
              ],
              selected: {_editing},
              showSelectedIcon: false,
              onSelectionChanged: (value) => setState(() {
                _editing = value.first;
                if (!_editing) _selectedId = null;
              }),
            ),
            const Spacer(),
            if (!_editing)
              Text(
                '阅读模式',
                style: TextStyle(fontSize: 11.5, color: scheme.outline),
              ),
          ],
        ),
        if (_editing) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: _addText,
                icon: const Icon(Icons.text_fields_rounded, size: 18),
                label: const Text('文字'),
              ),
              OutlinedButton.icon(
                onPressed: widget.onAddPhoto == null
                    ? null
                    : () {
                        _undoHistory.clear();
                        widget.onAddPhoto!(_pageIndex);
                      },
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: const Text('照片'),
              ),
              PopupMenuButton<String>(
                tooltip: '添加贴纸或纸胶带',
                onSelected: _addDecoration,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'sticker:🌼', child: Text('🌼  小花贴纸')),
                  PopupMenuItem(value: 'sticker:⭐', child: Text('⭐  星星贴纸')),
                  PopupMenuItem(value: 'sticker:🐚', child: Text('🐚  夏日贝壳')),
                  PopupMenuItem(value: 'sticker:☀️', child: Text('☀️  阳光贴纸')),
                  PopupMenuItem(
                    value: 'sticker:TODAY',
                    child: Text('TODAY 日期标签'),
                  ),
                  PopupMenuDivider(),
                  PopupMenuItem(value: 'tape:rose', child: Text('粉色纸胶带')),
                  PopupMenuItem(value: 'tape:sky', child: Text('蓝色纸胶带')),
                  PopupMenuItem(value: 'tape:lemon', child: Text('黄色纸胶带')),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.interests_outlined, size: 18),
                      SizedBox(width: 5),
                      Text('装饰'),
                    ],
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '更换纸张',
                onSelected: (value) {
                  _remember();
                  setState(() => page.paper = value);
                  widget.onChanged();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'cream', child: Text('奶油素纸')),
                  PopupMenuItem(value: 'grid', child: Text('浅色方格')),
                  PopupMenuItem(value: 'blush', child: Text('粉色信纸')),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.palette_outlined, size: 18),
                      SizedBox(width: 5),
                      Text('纸张'),
                    ],
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '选择排版',
                onSelected: _applyTemplate,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'story', child: Text('纵向叙事')),
                  PopupMenuItem(value: 'columns', child: Text('双栏拼贴')),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.dashboard_customize_outlined, size: 18),
                      SizedBox(width: 5),
                      Text('排版'),
                    ],
                  ),
                ),
              ),
              PopupMenuButton<int>(
                tooltip: '调整卡片层级',
                enabled: _selectedId != null,
                onSelected: (direction) {
                  final id = _selectedId;
                  if (id == null) {
                    return;
                  }
                  _remember();
                  if (!widget.layout.shiftLayer(_pageIndex, id, direction)) {
                    _undoHistory.removeLast();
                    return;
                  }
                  setState(() {});
                  widget.onChanged();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 1, child: Text('上移一层')),
                  PopupMenuItem(value: -1, child: Text('下移一层')),
                ],
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.layers_outlined, size: 18),
                      SizedBox(width: 5),
                      Text('图层'),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '撤销上一步排版',
                onPressed: _undoHistory.isEmpty ? null : _undo,
                icon: const Icon(Icons.undo_rounded),
              ),
              IconButton(
                tooltip: _zoom == 1 ? '放大画布' : '适合屏幕',
                onPressed: () => setState(() => _zoom = _zoom == 1 ? 1.5 : 1),
                icon: Icon(
                  _zoom == 1 ? Icons.zoom_in_rounded : Icons.fit_screen_rounded,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 2,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            IconButton(
              tooltip: '上一页',
              onPressed: _pageIndex == 0
                  ? null
                  : () => _changePage(_pageIndex - 1),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Text('第 ${_pageIndex + 1} / ${widget.layout.pages.length} 页'),
            IconButton(
              tooltip: '下一页',
              onPressed: _pageIndex + 1 >= widget.layout.pages.length
                  ? null
                  : () => _changePage(_pageIndex + 1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
            TextButton.icon(
              onPressed: _addPage,
              icon: const Icon(Icons.note_add_outlined, size: 17),
              label: const Text('加一页'),
            ),
            if (widget.layout.pages.length > 1 && page.blocks.isEmpty)
              TextButton.icon(
                onPressed: () {
                  _remember();
                  widget.layout.pages.removeAt(_pageIndex);
                  widget.onChanged();
                  _changePage(min(_pageIndex, widget.layout.pages.length - 1));
                },
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('删空白页'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        if (_selectedBlock case final block?) ...[
          _buildSelectionToolbar(block),
          const SizedBox(height: 6),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final viewport = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : JournalLayout.pageWidth;
            final scale =
                max(.64, min(1.0, viewport / JournalLayout.pageWidth)) * _zoom;
            return SizedBox(
              width: viewport,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: JournalLayout.pageWidth * scale,
                  height: page.height * scale,
                  child: FittedBox(
                    fit: BoxFit.fill,
                    child: SizedBox(
                      width: JournalLayout.pageWidth,
                      height: page.height,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          boxShadow: [
                            BoxShadow(
                              color: scheme.shadow.withValues(alpha: .13),
                              blurRadius: 18,
                              offset: const Offset(0, 7),
                            ),
                          ],
                        ),
                        child: CustomPaint(
                          painter: _PaperPainter(page.paper),
                          child: Stack(
                            clipBehavior: Clip.hardEdge,
                            children: [
                              const Positioned(
                                top: 28,
                                left: 38,
                                child: Text(
                                  'COCO  ·  MEMORY BOOK',
                                  style: TextStyle(
                                    color: Color(0xFFB0A69D),
                                    fontSize: 10,
                                    letterSpacing: 2.2,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              for (final block in page.blocks)
                                _buildBlock(page, block, scale),
                              if (_editing &&
                                  (_guideX != null || _guideY != null))
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _AlignmentGuidePainter(
                                        x: _guideX,
                                        y: _guideY,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 7),
        Text(
          _editing
              ? '拖动卡片可移动；双指缩放与旋转，靠近边缘或其他卡片时会自动对齐。'
              : '阅读模式会隐藏编辑控件，保留手账原本的样子。',
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _buildSelectionToolbar(JournalBlock block) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(switch (block.type) {
            'photo' => '已选照片',
            'sticker' => '已选贴纸',
            'tape' => '已选纸胶带',
            _ => '已选文字',
          }, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          IconButton(
            tooltip: block.locked ? '解锁卡片' : '锁定卡片',
            onPressed: () => _applyBlockCommand('toggle-lock'),
            icon: Icon(
              block.locked ? Icons.lock_rounded : Icons.lock_open_rounded,
              size: 18,
            ),
          ),
          if (block.type == 'text')
            PopupMenuButton<String>(
              tooltip: '文字样式',
              enabled: !block.locked,
              onSelected: _applyBlockCommand,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'style:plain', child: Text('正文便笺')),
                PopupMenuItem(value: 'style:title', child: Text('醒目标题')),
                PopupMenuItem(value: 'style:quote', child: Text('引用纸条')),
                PopupMenuItem(value: 'style:mint', child: Text('薄荷便笺')),
                PopupMenuItem(value: 'style:blush', child: Text('樱粉便笺')),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.format_paint_outlined, size: 17),
                    SizedBox(width: 4),
                    Text('文字样式'),
                  ],
                ),
              ),
            ),
          if (block.type == 'photo')
            PopupMenuButton<String>(
              tooltip: '照片边框',
              enabled: !block.locked,
              onSelected: _applyBlockCommand,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'style:plain', child: Text('简洁相框')),
                PopupMenuItem(value: 'style:polaroid', child: Text('拍立得相框')),
                PopupMenuItem(value: 'style:soft', child: Text('柔和圆角')),
              ],
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.photo_filter_outlined, size: 17),
                    SizedBox(width: 4),
                    Text('照片边框'),
                  ],
                ),
              ),
            ),
          IconButton(
            tooltip: '向左旋转',
            onPressed: block.locked
                ? null
                : () => _applyBlockCommand('rotate-left'),
            icon: const Icon(Icons.rotate_left_rounded, size: 19),
          ),
          IconButton(
            tooltip: '向右旋转',
            onPressed: block.locked
                ? null
                : () => _applyBlockCommand('rotate-right'),
            icon: const Icon(Icons.rotate_right_rounded, size: 19),
          ),
          IconButton(
            tooltip: '复制卡片',
            onPressed: block.locked
                ? null
                : () => _applyBlockCommand('duplicate'),
            icon: const Icon(Icons.content_copy_rounded, size: 18),
          ),
          IconButton(
            tooltip: '删除卡片',
            onPressed: block.locked ? null : () => _applyBlockCommand('delete'),
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 19,
              color: scheme.error,
            ),
          ),
          TextButton(
            onPressed: () => setState(() => _selectedId = null),
            child: const Text('完成'),
          ),
        ],
      ),
    );
  }

  ({double x, double y, double? guideX, double? guideY}) _snapPosition(
    JournalSheet page,
    JournalBlock moving,
    double rawX,
    double rawY,
    double width,
    double height,
  ) {
    const threshold = 9.0;
    final xTargets = <(double, double)>[
      (0, 0),
      (38, 38),
      (JournalLayout.pageWidth / 2 - width / 2, JournalLayout.pageWidth / 2),
      (JournalLayout.pageWidth - 38 - width, JournalLayout.pageWidth - 38),
      (JournalLayout.pageWidth - width, JournalLayout.pageWidth),
    ];
    final yTargets = <(double, double)>[(65, 65), (112, 112)];
    for (final other in page.blocks) {
      if (identical(other, moving)) continue;
      xTargets.addAll([
        (other.x, other.x),
        (other.x + other.width / 2 - width / 2, other.x + other.width / 2),
        (other.x + other.width - width, other.x + other.width),
      ]);
      yTargets.addAll([
        (other.y, other.y),
        (other.y + other.height / 2 - height / 2, other.y + other.height / 2),
        (other.y + other.height - height, other.y + other.height),
      ]);
    }

    var x = rawX.clamp(0, JournalLayout.pageWidth - width).toDouble();
    var y = max(65.0, rawY);
    double? guideX;
    double? guideY;
    var xDistance = threshold + 1;
    var yDistance = threshold + 1;
    for (final target in xTargets) {
      final distance = (x - target.$1).abs();
      if (distance <= threshold && distance < xDistance) {
        x = target.$1.clamp(0, JournalLayout.pageWidth - width).toDouble();
        guideX = target.$2;
        xDistance = distance;
      }
    }
    for (final target in yTargets) {
      final distance = (y - target.$1).abs();
      if (distance <= threshold && distance < yDistance) {
        y = max(65.0, target.$1);
        guideY = target.$2;
        yDistance = distance;
      }
    }
    return (x: x, y: y, guideX: guideX, guideY: guideY);
  }

  Widget _buildBlock(JournalSheet page, JournalBlock block, double scale) {
    final selected = _editing && _selectedId == block.id;
    final decoration = block.type == 'sticker' || block.type == 'tape';
    final minWidth = decoration ? 72.0 : 185.0;

    void startMove(DragStartDetails details) {
      if (block.locked) return;
      _remember();
      _gestureStart = details.globalPosition;
      _startX = block.x;
      _startY = block.y;
      setState(() => _selectedId = block.id);
    }

    void updateMove(DragUpdateDetails details) {
      final start = _gestureStart;
      if (start == null || block.locked) return;
      final snapped = _snapPosition(
        page,
        block,
        _startX + (details.globalPosition.dx - start.dx) / scale,
        _startY + (details.globalPosition.dy - start.dy) / scale,
        block.width,
        block.height,
      );
      setState(() {
        block
          ..x = snapped.x
          ..y = snapped.y;
        _guideX = snapped.guideX;
        _guideY = snapped.guideY;
        JournalLayout.fitBlock(page, block);
      });
    }

    void startTransform(ScaleStartDetails details) {
      if (!_editing || block.locked) return;
      _remember();
      _transformStart = details.focalPoint;
      _startX = block.x;
      _startY = block.y;
      _startWidth = block.width;
      _startHeight = block.height;
      _startRotation = block.rotation;
      setState(() => _selectedId = block.id);
    }

    void updateTransform(ScaleUpdateDetails details) {
      final start = _transformStart;
      if (start == null || block.locked) return;
      final delta = (details.focalPoint - start) / scale;
      var width = _startWidth;
      var height = _startHeight;
      var rotation = _startRotation;
      if (details.pointerCount > 1 || (details.scale - 1).abs() > .01) {
        width = (_startWidth * details.scale).clamp(
          minWidth,
          JournalLayout.pageWidth - _startX,
        );
        height = max(95, _startHeight * details.scale);
        rotation = (_startRotation + details.rotation * 180 / pi).clamp(
          -30,
          30,
        );
      }
      final snapped = _snapPosition(
        page,
        block,
        _startX + delta.dx,
        _startY + delta.dy,
        width,
        height,
      );
      setState(() {
        block
          ..width = width
          ..height = height
          ..rotation = rotation
          ..x = snapped.x
          ..y = snapped.y;
        _guideX = snapped.guideX;
        _guideY = snapped.guideY;
        JournalLayout.fitBlock(page, block);
      });
    }

    void endTransform(ScaleEndDetails _) {
      if (_transformStart == null) return;
      _transformStart = null;
      setState(() {
        _guideX = null;
        _guideY = null;
      });
      widget.onChanged();
    }

    void startResize(DragStartDetails details) {
      _remember();
      _gestureStart = details.globalPosition;
      _startX = block.width;
      _startY = block.height;
      setState(() => _selectedId = block.id);
    }

    void updateResize(DragUpdateDetails details) {
      final start = _gestureStart;
      if (start == null) return;
      setState(() {
        block.width = (_startX + (details.globalPosition.dx - start.dx) / scale)
            .clamp(minWidth, JournalLayout.pageWidth - block.x);
        block.height = max(
          95,
          _startY + (details.globalPosition.dy - start.dy) / scale,
        );
        JournalLayout.fitBlock(page, block);
      });
    }

    void endGesture(DragEndDetails _) {
      _gestureStart = null;
      setState(() {
        _guideX = null;
        _guideY = null;
      });
      widget.onChanged();
    }

    return Positioned(
      left: block.x,
      top: block.y,
      width: block.width,
      height: block.height,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onScaleStart: _editing && !block.locked && !decoration
            ? startTransform
            : null,
        onScaleUpdate: _editing && !block.locked && !decoration
            ? updateTransform
            : null,
        onScaleEnd: _editing && !block.locked && !decoration
            ? endTransform
            : null,
        child: Transform.rotate(
          angle: block.rotation * pi / 180,
          child: Material(
            elevation: decoration ? 0 : (selected ? 7 : 3),
            color: _blockColor(block),
            borderRadius: BorderRadius.circular(11),
            clipBehavior: Clip.antiAlias,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: selected
                      ? Theme.of(context).colorScheme.primary
                      : decoration
                      ? Colors.transparent
                      : const Color(0xFFE7DED5),
                  width: selected ? 2 : 1,
                ),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    top: !_editing || decoration ? 0 : 29,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: !_editing
                          ? null
                          : block.type == 'text' && !block.locked
                          ? () => _editText(block)
                          : () => setState(() => _selectedId = block.id),
                      onScaleStart: decoration && !block.locked
                          ? startTransform
                          : null,
                      onScaleUpdate: decoration && !block.locked
                          ? updateTransform
                          : null,
                      onScaleEnd: decoration && !block.locked
                          ? endTransform
                          : null,
                      child: _blockContent(block),
                    ),
                  ),
                  if (_editing && !decoration)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 31,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: block.locked ? null : startMove,
                        onHorizontalDragUpdate: block.locked
                            ? null
                            : updateMove,
                        onHorizontalDragEnd: block.locked ? null : endGesture,
                        onVerticalDragStart: block.locked ? null : startMove,
                        onVerticalDragUpdate: block.locked ? null : updateMove,
                        onVerticalDragEnd: block.locked ? null : endGesture,
                        child: Row(
                          children: [
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.drag_indicator_rounded,
                              size: 18,
                              color: Color(0xFF9B8D93),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              block.type == 'photo' ? '照片' : '文字',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF887C82),
                              ),
                            ),
                            const Spacer(),
                            if (block.type == 'text')
                              IconButton(
                                tooltip: '编辑文字',
                                visualDensity: VisualDensity.compact,
                                iconSize: 17,
                                onPressed: block.locked
                                    ? null
                                    : () => _editText(block),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                            IconButton(
                              tooltip: '移除卡片',
                              visualDensity: VisualDensity.compact,
                              iconSize: 17,
                              onPressed: block.locked
                                  ? () => setState(() => _selectedId = block.id)
                                  : () => _deleteBlock(block),
                              icon: Icon(
                                block.locked
                                    ? Icons.lock_rounded
                                    : Icons.close_rounded,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (selected && !block.locked)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      width: 32,
                      height: 32,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: startResize,
                        onHorizontalDragUpdate: updateResize,
                        onHorizontalDragEnd: endGesture,
                        onVerticalDragStart: startResize,
                        onVerticalDragUpdate: updateResize,
                        onVerticalDragEnd: endGesture,
                        child: Icon(
                          Icons.open_in_full_rounded,
                          size: 17,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _blockColor(JournalBlock block) {
    if (block.type == 'photo') return Colors.white;
    if (block.type == 'sticker' || block.type == 'tape') {
      return Colors.transparent;
    }
    return switch (block.style) {
      'mint' => const Color(0xFFEAF7EF),
      'blush' => const Color(0xFFFFEBEE),
      'quote' => const Color(0xFFFFF4D8),
      _ => const Color(0xFFFFFEFA),
    };
  }

  Widget _blockContent(JournalBlock block) => switch (block.type) {
    'photo' => _photo(block),
    'sticker' => Center(
      child: FittedBox(
        fit: BoxFit.contain,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(
            block.text,
            style: TextStyle(
              fontSize: block.text.runes.length > 5 ? 30 : 72,
              fontWeight: block.text.runes.length > 5
                  ? FontWeight.w900
                  : FontWeight.normal,
              letterSpacing: block.text.runes.length > 5 ? 3 : 0,
              color: const Color(0xFF8D6678),
            ),
          ),
        ),
      ),
    ),
    'tape' => _TapeDecoration(style: block.style),
    _ => Padding(
      padding: const EdgeInsets.fromLTRB(13, 7, 13, 9),
      child: Text(
        block.text.isEmpty ? '轻点卡片，写下文字…' : block.text,
        overflow: TextOverflow.clip,
        textAlign: block.style == 'title' ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          fontSize: block.style == 'title' ? 25 : 17,
          height: block.style == 'title' ? 1.35 : 1.56,
          fontWeight: block.style == 'title'
              ? FontWeight.w800
              : block.style == 'quote'
              ? FontWeight.w600
              : FontWeight.normal,
          fontStyle: block.style == 'quote'
              ? FontStyle.italic
              : FontStyle.normal,
          color: block.text.isEmpty
              ? const Color(0xFFB8ACA7)
              : const Color(0xFF3E3838),
        ),
      ),
    ),
  };

  Widget _photo(JournalBlock block) {
    final index = block.photoIndex;
    if (index < 0) {
      return const Center(child: Icon(Icons.broken_image_outlined));
    }
    final future = _photoLoads.putIfAbsent(
      index,
      () => widget.loadPhoto(index),
    );
    return FutureBuilder<Uint8List?>(
      future: future,
      builder: (_, snapshot) => snapshot.data == null
          ? const Center(
              child: Icon(
                Icons.image_outlined,
                size: 42,
                color: Color(0xFFB5ACB4),
              ),
            )
          : Padding(
              padding: block.style == 'polaroid'
                  ? const EdgeInsets.fromLTRB(8, 8, 8, 25)
                  : block.style == 'soft'
                  ? const EdgeInsets.all(6)
                  : EdgeInsets.zero,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  block.style == 'soft' ? 18 : 4,
                ),
                child: Image.memory(
                  snapshot.data!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                ),
              ),
            ),
    );
  }
}

class _AlignmentGuidePainter extends CustomPainter {
  const _AlignmentGuidePainter({this.x, this.y});

  final double? x;
  final double? y;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF315C91).withValues(alpha: .72)
      ..strokeWidth = 1.2;
    if (x case final value?) {
      canvas.drawLine(Offset(value, 56), Offset(value, size.height), paint);
    }
    if (y case final value?) {
      canvas.drawLine(
        Offset.zero.translate(0, value),
        Offset(size.width, value),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _AlignmentGuidePainter oldDelegate) =>
      oldDelegate.x != x || oldDelegate.y != y;
}

class _TapeDecoration extends StatelessWidget {
  const _TapeDecoration({required this.style});
  final String style;

  @override
  Widget build(BuildContext context) {
    final colors = switch (style) {
      'sky' => const [Color(0xBFA8DADC), Color(0xBFC6E8E8)],
      'lemon' => const [Color(0xBFFFF0A6), Color(0xBFFFF7CC)],
      _ => const [Color(0xBFF2B7C1), Color(0xBFFFF0F2)],
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: colors),
        border: Border.symmetric(
          horizontal: BorderSide(
            color: colors.first.withValues(alpha: .8),
            width: 1,
          ),
        ),
      ),
      child: CustomPaint(painter: _TapeStripePainter()),
    );
  }
}

class _TapeStripePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: .23)
      ..strokeWidth = 10;
    for (double x = -size.height; x < size.width; x += 34) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PaperPainter extends CustomPainter {
  const _PaperPainter(this.paper);
  final String paper;

  @override
  void paint(Canvas canvas, Size size) {
    final color = switch (paper) {
      'blush' => const Color(0xFFFFF1F1),
      'grid' => const Color(0xFFF8F9F4),
      _ => const Color(0xFFFFFCF5),
    };
    canvas.drawRect(Offset.zero & size, Paint()..color = color);
    if (paper == 'grid') {
      final grid = Paint()
        ..color = const Color(0xFFDDE5DF)
        ..strokeWidth = 1;
      for (double x = 0; x < size.width; x += 24) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      }
      for (double y = 0; y < size.height; y += 24) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
      }
    } else {
      final line = Paint()
        ..color = paper == 'blush'
            ? const Color(0xFFF3DCDC)
            : const Color(0xFFECE8DE)
        ..strokeWidth = 1;
      for (double y = 94; y < size.height; y += 32) {
        canvas.drawLine(Offset(25, y), Offset(size.width - 25, y), line);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PaperPainter oldDelegate) =>
      oldDelegate.paper != paper;
}

class _TextBlockEditorSheet extends StatefulWidget {
  const _TextBlockEditorSheet({required this.initialText});
  final String initialText;

  @override
  State<_TextBlockEditorSheet> createState() => _TextBlockEditorSheetState();
}

class _TextBlockEditorSheetState extends State<_TextBlockEditorSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: SizedBox(
        height: min(MediaQuery.sizeOf(context).height * .64, 550),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '编辑文字',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _controller.text),
                    child: const Text('完成'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(
                child: TextField(
                  controller: _controller,
                  autofocus: true,
                  expands: true,
                  minLines: null,
                  maxLines: null,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: const InputDecoration(
                    hintText: '写下想留在这一页的话…',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
