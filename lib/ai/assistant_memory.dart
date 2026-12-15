/// Only explicitly saved, editable preferences enter Coco's long-term context.
/// Do not infer memories from chat or journal content automatically.
class AssistantMemory {
  AssistantMemory._();

  static const maxItems = 12;
  static const maxLength = 120;

  static List<String> normalize(Object? raw) {
    if (raw is! List) return const [];
    final result = <String>[];
    for (final value in raw) {
      if (value is! String) continue;
      final text = value.replaceAll(RegExp(r'[\x00-\x1f\x7f]'), ' ').trim();
      if (text.isEmpty) continue;
      final limited = text.length > maxLength
          ? text.substring(0, maxLength)
          : text;
      if (!result.contains(limited)) result.add(limited);
      if (result.length >= maxItems) break;
    }
    return result;
  }
}
