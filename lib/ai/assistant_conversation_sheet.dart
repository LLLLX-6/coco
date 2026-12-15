import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'assistant_conversations.dart';

class AssistantConversationSheet extends StatefulWidget {
  const AssistantConversationSheet({
    super.key,
    required this.load,
    required this.open,
    required this.pin,
    required this.delete,
    required this.activeId,
  });

  final Future<List<AssistantConversation>> Function() load;
  final Future<void> Function(String id) open;
  final Future<void> Function(String id, bool pinned) pin;
  final Future<void> Function(String id) delete;
  final String activeId;

  @override
  State<AssistantConversationSheet> createState() =>
      _AssistantConversationSheetState();
}

class _AssistantConversationSheetState
    extends State<AssistantConversationSheet> {
  late Future<List<AssistantConversation>> _conversations;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _conversations = widget.load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _reload() {
    final updated = widget.load();
    setState(() {
      _conversations = updated;
    });
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(error.toString().replaceFirst('Bad state: ', ''))),
    );
  }

  Future<void> _delete(AssistantConversation conversation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这段对话？'),
        content: const Text('这段聊天将从电脑和已同步的设备中删除，无法撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.delete(conversation.id);
      if (mounted) _reload();
    } catch (error) {
      _showError(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: SafeArea(
        child: SizedBox(
          height: (MediaQuery.sizeOf(context).height - keyboard) * .78,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '历史对话',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      tooltip: '刷新历史对话',
                      onPressed: _reload,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: '搜索对话内容',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: FutureBuilder<List<AssistantConversation>>(
                    future: _conversations,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '历史对话暂时无法加载',
                                style: TextStyle(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 8),
                              TextButton.icon(
                                onPressed: _reload,
                                icon: const Icon(Icons.refresh_rounded),
                                label: const Text('重试'),
                              ),
                            ],
                          ),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final conversations = snapshot.data!
                          .where((item) => item.matches(_search.text))
                          .toList();
                      if (conversations.isEmpty) {
                        return Center(
                          child: Text(
                            _search.text.isEmpty ? '还没有历史对话' : '没有找到相关对话',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                        );
                      }
                      return ListView.separated(
                        itemCount: conversations.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final item = conversations[index];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              item.isPinned
                                  ? Icons.push_pin_rounded
                                  : Icons.chat_bubble_outline_rounded,
                              size: 19,
                              color: item.id == widget.activeId
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                            ),
                            title: Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${DateFormat('M月d日 HH:mm').format(item.updatedAt.toLocal())} · ${item.messages.length} 条消息',
                              style: TextStyle(color: scheme.onSurfaceVariant),
                            ),
                            selected: item.id == widget.activeId,
                            onTap: () async {
                              try {
                                await widget.open(item.id);
                                if (context.mounted) Navigator.pop(context);
                              } catch (error) {
                                _showError(error);
                              }
                            },
                            trailing: PopupMenuButton<String>(
                              tooltip: '对话选项',
                              onSelected: (action) async {
                                if (action == 'delete') {
                                  await _delete(item);
                                } else {
                                  try {
                                    await widget.pin(item.id, !item.isPinned);
                                    if (mounted) _reload();
                                  } catch (error) {
                                    _showError(error);
                                  }
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'pin',
                                  child: Text(item.isPinned ? '取消置顶' : '置顶'),
                                ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text('删除对话'),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
