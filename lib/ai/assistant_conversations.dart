import 'dart:math';

/// Conversation grouping shared by desktop Isar records and the phone cache.
/// Older messages have no session ID, so they remain available by calendar day.
class AssistantConversationEntry {
  const AssistantConversationEntry({
    required this.role,
    required this.content,
    required this.createdAt,
    this.sessionId = '',
    this.isPinned = false,
    this.recordId,
    this.syncId,
    this.scheduleIds = const [],
  });

  final String role;
  final String content;
  final DateTime createdAt;
  final String sessionId;
  final bool isPinned;
  final int? recordId;
  final String? syncId;
  final List<int> scheduleIds;
}

String newAssistantConversationId() {
  final random = Random.secure();
  final suffix = List.generate(
    12,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
  return 'chat-$suffix';
}

class AssistantConversation {
  const AssistantConversation({
    required this.id,
    required this.title,
    required this.updatedAt,
    required this.entries,
    required this.isPinned,
  });

  final String id;
  final String title;
  final DateTime updatedAt;
  final List<AssistantConversationEntry> entries;
  final bool isPinned;

  List<AssistantConversationEntry> get messages =>
      entries.where((entry) => entry.role != 'session').toList();

  bool matches(String query) {
    final text = query.trim().toLowerCase();
    return text.isEmpty ||
        title.toLowerCase().contains(text) ||
        messages.any((entry) => entry.content.toLowerCase().contains(text));
  }
}

String assistantConversationId(AssistantConversationEntry entry) {
  if (entry.sessionId.trim().isNotEmpty) return entry.sessionId.trim();
  final day = entry.createdAt.toLocal();
  return 'legacy-${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';
}

List<AssistantConversation> groupAssistantConversations(
  Iterable<AssistantConversationEntry> source,
) {
  final grouped = <String, List<AssistantConversationEntry>>{};
  for (final entry in source) {
    grouped.putIfAbsent(assistantConversationId(entry), () => []).add(entry);
  }
  final result = <AssistantConversation>[];
  for (final group in grouped.entries) {
    final entries = group.value
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    final marker = entries
        .where((entry) => entry.role == 'session')
        .firstOrNull;
    final firstUser = entries
        .where(
          (entry) => entry.role == 'user' && entry.content.trim().isNotEmpty,
        )
        .firstOrNull;
    final titleText = marker?.content.trim().isNotEmpty == true
        ? marker!.content.trim()
        : firstUser?.content.trim() ?? '新对话';
    final title = titleText.replaceAll(RegExp(r'\s+'), ' ');
    result.add(
      AssistantConversation(
        id: group.key,
        title: title.length > 30 ? '${title.substring(0, 30)}…' : title,
        updatedAt:
            entries
                .where((entry) => entry.role != 'session')
                .lastOrNull
                ?.createdAt ??
            entries.last.createdAt,
        entries: List.unmodifiable(entries),
        isPinned: marker?.isPinned ?? false,
      ),
    );
  }
  result.sort((a, b) {
    if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
    return b.updatedAt.compareTo(a.updatedAt);
  });
  return result;
}
