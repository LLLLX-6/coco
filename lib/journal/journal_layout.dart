import 'dart:convert';
import 'dart:math';

/// A device-independent scrapbook layout. Photo blocks point into the
/// journal's ordered image list, so local filenames never enter sync data.
class JournalLayout {
  JournalLayout(this.pages);

  static const double pageWidth = 600;
  static const double defaultPageHeight = 840;
  final List<JournalSheet> pages;
  static int _nextId = 0;

  static JournalLayout fromJson(
    String? source, {
    required String legacyContent,
    required int imageCount,
  }) {
    if (source != null && source.isNotEmpty) {
      try {
        final decoded = jsonDecode(source);
        if (decoded is Map &&
            decoded['version'] == 1 &&
            decoded['pages'] is List) {
          final pages = (decoded['pages'] as List)
              .whereType<Map>()
              .map(JournalSheet.fromJson)
              .toList();
          if (pages.isNotEmpty) {
            final layout = JournalLayout(pages);
            for (final page in pages) {
              for (final block in page.blocks) {
                block.width = min(block.width, pageWidth - block.x);
                _fitPage(page, block);
              }
            }
            final usedPhotos = pages
                .expand((page) => page.blocks)
                .where((block) => block.type == 'photo')
                .map((block) => block.photoIndex)
                .toSet();
            for (var index = 0; index < imageCount; index++) {
              if (!usedPhotos.contains(index)) {
                layout.addPhoto(pages.length - 1, index);
              }
            }
            return layout;
          }
        }
      } catch (_) {
        // Old and malformed layouts fall back to their intact text and photos.
      }
    }
    return JournalLayout.fromLegacy(legacyContent, imageCount);
  }

  factory JournalLayout.fromLegacy(String content, int imageCount) {
    final sheet = JournalSheet(id: _id(), blocks: []);
    var bottom = 120.0;
    if (content.trim().isNotEmpty || imageCount == 0) {
      final height = max(190.0, estimatedTextHeight(content, 524));
      sheet.blocks.add(
        JournalBlock(
          id: _id(),
          type: 'text',
          x: 38,
          y: 112,
          width: 524,
          height: height,
          text: content,
        ),
      );
      bottom = 112 + height + 28;
    }
    for (var index = 0; index < imageCount; index++) {
      final row = index ~/ 2;
      sheet.blocks.add(
        JournalBlock(
          id: _id(),
          type: 'photo',
          x: index.isEven ? 38 : 308,
          y: bottom + row * 208,
          width: 254,
          height: 190,
          photoIndex: index,
        ),
      );
    }
    if (imageCount > 0) bottom += ((imageCount + 1) ~/ 2) * 208;
    sheet.height = max(defaultPageHeight, bottom + 44);
    return JournalLayout([sheet]);
  }

  String toJson() => jsonEncode({
    'version': 1,
    'pages': pages.map((page) => page.toJson()).toList(),
  });

  String get plainText => pages
      .expand((page) => page.blocks)
      .where((block) => block.type == 'text' && block.text.trim().isNotEmpty)
      .map((block) => block.text)
      .join('\n\n');

  int get photoCount => pages
      .expand((page) => page.blocks)
      .where((block) => block.type == 'photo')
      .length;

  JournalSheet addPage() {
    final page = JournalSheet(id: _id(), blocks: []);
    pages.add(page);
    return page;
  }

  JournalBlock addText(int pageIndex, {String text = ''}) {
    final page = pages[pageIndex];
    final block = JournalBlock(
      id: _id(),
      type: 'text',
      x: 38,
      y: _nextY(page),
      width: 524,
      height: max(150, estimatedTextHeight(text, 524)),
      text: text,
    );
    page.blocks.add(block);
    _fitPage(page, block);
    return block;
  }

  JournalBlock addPhoto(int pageIndex, int photoIndex) {
    final page = pages[pageIndex];
    final block = JournalBlock(
      id: _id(),
      type: 'photo',
      x: page.blocks.length.isEven ? 38 : 308,
      y: _nextY(page),
      width: 254,
      height: 190,
      photoIndex: photoIndex,
    );
    page.blocks.add(block);
    _fitPage(page, block);
    return block;
  }

  JournalBlock addSticker(int pageIndex, String sticker) {
    final page = pages[pageIndex];
    final block = JournalBlock(
      id: _id(),
      type: 'sticker',
      x: 230,
      y: _nextY(page),
      width: 140,
      height: 140,
      text: sticker,
    );
    page.blocks.add(block);
    _fitPage(page, block);
    return block;
  }

  JournalBlock addTape(int pageIndex, String style) {
    final page = pages[pageIndex];
    final block = JournalBlock(
      id: _id(),
      type: 'tape',
      x: 175,
      y: _nextY(page),
      width: 250,
      height: 72,
      style: style,
      rotation: -4,
    );
    page.blocks.add(block);
    _fitPage(page, block);
    return block;
  }

  JournalBlock? duplicateBlock(int pageIndex, String blockId) {
    final page = pages[pageIndex];
    final source = page.blocks
        .where((block) => block.id == blockId)
        .firstOrNull;
    // A duplicated photo would share one asset index, making later deletion
    // ambiguous. Decorations and text can be copied safely.
    if (source == null || source.type == 'photo') return null;
    final block = JournalBlock(
      id: _id(),
      type: source.type,
      x: min(source.x + 24, pageWidth - source.width),
      y: source.y + 24,
      width: source.width,
      height: source.height,
      text: source.text,
      style: source.style,
      rotation: source.rotation,
    );
    page.blocks.add(block);
    _fitPage(page, block);
    return block;
  }

  /// Rearranges only geometry; text and photo references remain untouched.
  void arrangePage(int pageIndex, String template) {
    final page = pages[pageIndex];
    if (template == 'story') {
      var y = 112.0;
      for (final block in page.blocks) {
        if (block.locked) {
          y = max(y, block.y + block.height + 18);
          continue;
        }
        block.x = 38;
        block.y = y;
        if (block.type == 'sticker') {
          block.width = 130;
          block.height = 130;
        } else if (block.type == 'tape') {
          block.width = 250;
          block.height = 72;
        } else {
          block.width = 524;
          block.height = block.type == 'text'
              ? max(150, estimatedTextHeight(block.text, block.width))
              : 280;
        }
        y += block.height + 18;
      }
      page.height = max(defaultPageHeight, y + 25);
    } else if (template == 'columns') {
      final bottoms = [112.0, 112.0];
      for (final block in page.blocks) {
        if (block.locked) {
          final column = block.x < pageWidth / 2 ? 0 : 1;
          bottoms[column] = max(bottoms[column], block.y + block.height + 18);
          continue;
        }
        final column = bottoms[0] <= bottoms[1] ? 0 : 1;
        block.x = column == 0 ? 38 : 308;
        block.y = bottoms[column];
        if (block.type == 'sticker') {
          block.width = 125;
          block.height = 125;
        } else if (block.type == 'tape') {
          block.width = 220;
          block.height = 68;
        } else {
          block.width = 254;
          block.height = block.type == 'text'
              ? max(165, estimatedTextHeight(block.text, block.width))
              : 198;
        }
        bottoms[column] += block.height + 18;
      }
      page.height = max(defaultPageHeight, max(bottoms[0], bottoms[1]) + 25);
    }
  }

  bool shiftLayer(int pageIndex, String blockId, int direction) {
    final blocks = pages[pageIndex].blocks;
    final index = blocks.indexWhere((block) => block.id == blockId);
    if (index < 0) return false;
    final next = (index + direction).clamp(0, blocks.length - 1);
    if (next == index) return false;
    blocks.insert(next, blocks.removeAt(index));
    return true;
  }

  /// Returns the removed photo's index so its owner can remove the bytes too.
  int? removeBlock(String id) {
    for (final page in pages) {
      final index = page.blocks.indexWhere((block) => block.id == id);
      if (index < 0) continue;
      final removed = page.blocks.removeAt(index);
      if (removed.type != 'photo') return null;
      final photoIndex = removed.photoIndex;
      for (final block in pages.expand((sheet) => sheet.blocks)) {
        if (block.type == 'photo' && block.photoIndex > photoIndex) {
          block.photoIndex--;
        }
      }
      return photoIndex;
    }
    return null;
  }

  void replaceFirstText(String text) {
    for (final page in pages) {
      for (final block in page.blocks) {
        if (block.type != 'text') continue;
        block.text = text;
        block.height = max(
          block.height,
          estimatedTextHeight(text, block.width),
        );
        _fitPage(page, block);
        return;
      }
    }
    addText(0, text: text);
  }

  static double estimatedTextHeight(String text, double width) {
    final charsPerLine = max(12, ((width - 28) / 17).floor());
    final lines = text.split('\n').fold<int>(0, (total, line) {
      return total + max(1, (line.runes.length / charsPerLine).ceil());
    });
    return (lines * 27 + 62).toDouble();
  }

  static void fitBlock(JournalSheet page, JournalBlock block) =>
      _fitPage(page, block);

  static double _nextY(JournalSheet page) {
    if (page.blocks.isEmpty) return 112;
    final bottom = page.blocks
        .map((block) => block.y + block.height)
        .reduce(max);
    return max(112, bottom + 22);
  }

  static void _fitPage(JournalSheet page, JournalBlock block) {
    page.height = max(page.height, block.y + block.height + 38);
  }

  static String _id() =>
      '${DateTime.now().microsecondsSinceEpoch}-${_nextId++}';
}

class JournalSheet {
  JournalSheet({
    required this.id,
    required this.blocks,
    this.height = JournalLayout.defaultPageHeight,
    this.paper = 'cream',
  });

  final String id;
  double height;
  String paper;
  final List<JournalBlock> blocks;

  factory JournalSheet.fromJson(Map raw) {
    final height = _number(raw['height'], JournalLayout.defaultPageHeight);
    return JournalSheet(
      id: raw['id']?.toString() ?? JournalLayout._id(),
      height: height.clamp(500, 32000),
      paper: {'cream', 'grid', 'blush'}.contains(raw['paper'])
          ? raw['paper'].toString()
          : 'cream',
      blocks: (raw['blocks'] as List? ?? const [])
          .whereType<Map>()
          .map(JournalBlock.fromJson)
          .toList(),
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'height': height,
    'paper': paper,
    'blocks': blocks.map((block) => block.toJson()).toList(),
  };
}

class JournalBlock {
  JournalBlock({
    required this.id,
    required this.type,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.text = '',
    this.photoIndex = -1,
    this.style = 'plain',
    this.rotation = 0,
    this.locked = false,
  });

  final String id;
  final String type;
  double x;
  double y;
  double width;
  double height;
  String text;
  int photoIndex;
  String style;
  double rotation;
  bool locked;

  factory JournalBlock.fromJson(Map raw) => JournalBlock(
    id: raw['id']?.toString() ?? JournalLayout._id(),
    type: {'text', 'photo', 'sticker', 'tape'}.contains(raw['type'])
        ? raw['type'].toString()
        : 'text',
    x: _number(raw['x'], 38).clamp(0, 415),
    y: _number(raw['y'], 112).clamp(0, 30000),
    width: _number(
      raw['width'],
      254,
    ).clamp({'sticker', 'tape'}.contains(raw['type']) ? 72 : 185, 600),
    height: _number(raw['height'], 190).clamp(70, 30000),
    text: raw['text']?.toString() ?? '',
    photoIndex: _number(raw['photoIndex'], -1).toInt(),
    style: raw['style']?.toString() ?? 'plain',
    rotation: _number(raw['rotation'], 0).clamp(-180, 180),
    locked: raw['locked'] == true,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type,
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    if (type == 'text' || type == 'sticker') 'text': text,
    if (type == 'photo') 'photoIndex': photoIndex,
    if (style != 'plain') 'style': style,
    if (rotation != 0) 'rotation': rotation,
    if (locked) 'locked': true,
  };
}

double _number(Object? value, double fallback) =>
    value is num && value.isFinite ? value.toDouble() : fallback;
