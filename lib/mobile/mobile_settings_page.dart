import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../ai/assistant_memory.dart';
import '../cloud/cloud_panel.dart';
import '../ui/widgets/coco_mascot.dart';
import 'mobile_sync_controller.dart';

Future<bool> showPhoneAI(
  BuildContext context,
  MobileSyncController controller,
) async {
  final field = TextEditingController();
  var busy = false;
  String? error = controller.keyError;
  final dialog = DialogRoute<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        Future<void> save(bool remove) async {
          if (busy) return;
          if (!remove && field.text.trim().isEmpty) {
            update(() => error = '请输入 DeepSeek API Key');
            return;
          }
          update(() {
            busy = true;
            error = null;
          });
          try {
            await controller.configureAI(remove ? '' : field.text);
            if (ctx.mounted) Navigator.pop(ctx, true);
          } catch (e) {
            if (ctx.mounted) {
              update(() {
                busy = false;
                error = e is MobileApiException
                    ? e.message
                    : e is FormatException
                    ? e.message
                    : '钥匙串写入失败，请检查应用签名和设备锁定状态';
              });
            }
          }
        }

        return PopScope(
          canPop: !busy,
          child: AlertDialog(
            scrollable: true,
            title: const Text('Coco AI'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('手机直连 DeepSeek Flash，按你的 API 账户用量计费。密钥仅保存在本机钥匙串。'),
                const SizedBox(height: 12),
                TextField(
                  controller: field,
                  autocorrect: false,
                  enableSuggestions: false,
                  obscureText: true,
                  enabled: !busy,
                  decoration: InputDecoration(
                    labelText: controller.directAI
                        ? '更换 API Key'
                        : 'DeepSeek API Key',
                    hintText: 'sk-…',
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '请求会包含近期日程、偏好、当天心情和天气，以及当前会话的最近消息。识图和润色时会发送你选择的照片或正文。',
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                  ),
              ],
            ),
            actions: [
              if (controller.directAI)
                TextButton(
                  onPressed: busy ? null : () => save(true),
                  child: const Text('移除密钥'),
                ),
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: busy ? null : () => save(false),
                child: Text(busy ? '测试中…' : '测试并保存'),
              ),
            ],
          ),
        );
      },
    ),
  );
  final result = await Navigator.of(context).push(dialog);
  await dialog.completed;
  field.dispose();
  return result == true;
}

class MobileSettingsPage extends StatefulWidget {
  const MobileSettingsPage({
    super.key,
    required this.controller,
    required this.onThemeModeChanged,
    required this.onOpenNotifications,
    required this.onOpenSync,
  });

  final MobileSyncController controller;
  final ValueChanged<ThemeMode> onThemeModeChanged;
  final VoidCallback onOpenNotifications;
  final VoidCallback onOpenSync;

  @override
  State<MobileSettingsPage> createState() => _MobileSettingsPageState();
}

class _MobileSettingsPageState extends State<MobileSettingsPage> {
  final calories = TextEditingController();
  final protein = TextEditingController();
  String themeName = 'system';
  String? preferencesSyncId;
  bool proactiveAssistant = true;
  List<String> memories = [];
  Map<String, String> rhythm = {};
  bool loading = true;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    _load();
    widget.controller.cloud.addListener(_onCloudChanged);
  }

  void _onCloudChanged() {
    if (!mounted || widget.controller.cloud.busy) return;
    setState(() {});
    if (preferencesSyncId == null) _load();
  }

  @override
  void dispose() {
    widget.controller.cloud.removeListener(_onCloudChanged);
    calories.dispose();
    protein.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      rhythm = await widget.controller.store.rhythm();
      final savedTheme = await widget.controller.themeModeName;
      final records = await widget.controller.records('preferences');
      if (!mounted) return;
      final record = records.firstOrNull;
      final payload = record?['payload'];
      final preferences = payload is Map
          ? Map<String, dynamic>.from(payload)
          : <String, dynamic>{};
      setState(() {
        themeName = savedTheme;
        preferencesSyncId = record?['syncId']?.toString();
        calories.text = '${preferences['dailyCaloriesTarget'] ?? 2000}';
        protein.text = '${preferences['dailyProteinTarget'] ?? 100}';
        proactiveAssistant = preferences['proactiveAssistant'] != false;
        memories = AssistantMemory.normalize(preferences['assistantMemories']);
        loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => loading = false);
      _show('设置读取失败：$error');
    }
  }

  Future<void> _setTheme(String value) async {
    try {
      await widget.controller.setThemeModeName(value);
      if (!mounted) return;
      setState(() => themeName = value);
      widget.onThemeModeChanged(switch (value) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      });
    } catch (error) {
      _show('外观设置未保存：$error');
    }
  }

  Future<void> _savePreferences() async {
    final calorieValue = int.tryParse(calories.text.trim());
    final proteinValue = double.tryParse(protein.text.trim());
    if (calorieValue == null || calorieValue < 800 || calorieValue > 6000) {
      _show('每日热量目标请输入 800–6000 千卡');
      return;
    }
    if (proteinValue == null || proteinValue < 0 || proteinValue > 500) {
      _show('每日蛋白质目标请输入 0–500 克');
      return;
    }

    setState(() => saving = true);
    try {
      final records = await widget.controller.records('preferences');
      final current = records.firstOrNull?['payload'];
      final payload = current is Map
          ? Map<String, dynamic>.from(current)
          : <String, dynamic>{};
      await widget.controller.upsert(
        'preferences',
        {
          ...payload,
          'dailyCaloriesTarget': calorieValue,
          'dailyProteinTarget': proteinValue,
          'proactiveAssistant': proactiveAssistant,
        },
        syncId:
            preferencesSyncId ??
            records.firstOrNull?['syncId']?.toString() ??
            'phone-preferences',
      );
      _show('目标已保存；离线修改会在恢复连接后同步');
    } catch (error) {
      _show('保存失败：$error');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _saveMemories(List<String> values) async {
    final normalized = AssistantMemory.normalize(values);
    try {
      final records = await widget.controller.records('preferences');
      final existing = records.firstOrNull?['payload'];
      final payload = existing is Map
          ? Map<String, dynamic>.from(existing)
          : <String, dynamic>{};
      await widget.controller.upsert(
        'preferences',
        {...payload, 'assistantMemories': normalized},
        syncId:
            preferencesSyncId ??
            records.firstOrNull?['syncId']?.toString() ??
            'phone-preferences',
      );
      if (mounted) setState(() => memories = normalized);
      _show('Coco 的记忆已保存；离线修改会在恢复连接后同步');
    } catch (error) {
      _show('记忆保存失败：$error');
    }
  }

  Future<void> _editMemory([int? index]) async {
    final input = TextEditingController(
      text: index == null ? '' : memories[index],
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(index == null ? '让 Coco 记住' : '修改 Coco 的记忆'),
        content: TextField(
          controller: input,
          autofocus: true,
          maxLength: AssistantMemory.maxLength,
          maxLines: 3,
          decoration: const InputDecoration(hintText: '例如：我习惯晚上七点后训练'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    final value = input.text.trim();
    input.dispose();
    if (saved != true || value.isEmpty) return;
    final next = [...memories];
    if (index == null) {
      next.add(value);
    } else {
      next[index] = value;
    }
    await _saveMemories(next);
  }

  Future<void> _forgetDevice() async {
    if (widget.controller.connection != MobileConnectionState.online) {
      _show('请先连接电脑，再解除配对；这样才能同时停用直连同步和通知权限');
      return;
    }
    if (widget.controller.pending > 0) {
      _show('还有待上传的修改，请先同步完成再解除配对');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('解除这台手机的配对？'),
        content: const Text('手机将不能继续直接与电脑同步，重新连接需要在电脑上生成新的配对码。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('解除配对'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.controller.revokeThisDevice();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      _show('解除配对失败：$error');
    }
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 36),
          children: [
            Row(
              children: [
                const CocoMascot(mood: MascotMood.greeting, size: 68),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '让 Coco 更适合你',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '这些选项只影响你的私人 Coco。',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            _SettingsCard(
              title: '外观',
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final option in const [
                    ('system', '跟随系统'),
                    ('light', '浅色'),
                    ('dark', '深色'),
                  ])
                    ChoiceChip(
                      label: Text(option.$2),
                      selected: themeName == option.$1,
                      onSelected: loading ? null : (_) => _setTheme(option.$1),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (!kIsWeb) ...[
              _SettingsCard(
                title: 'Coco AI',
                child: ListenableBuilder(
                  listenable: widget.controller,
                  builder: (_, _) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('DeepSeek Flash'),
                    subtitle: Text(
                      widget.controller.directAI ? '已配置 · 手机直连' : '设置 API Key',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showPhoneAI(context, widget.controller),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _SettingsCard(
                title: '私人云同步',
                child: ListenableBuilder(
                  listenable: widget.controller,
                  builder: (context, _) => IgnorePointer(
                    ignoring:
                        !widget.controller.cloud.enabled &&
                        widget.controller.connection ==
                            MobileConnectionState.syncing,
                    child: CloudPanel(widget.controller.cloud, canCreate: true),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            AnimatedBuilder(
              animation: widget.controller,
              builder: (context, _) {
                if (widget.controller.cloud.enabled) {
                  return const SizedBox.shrink();
                }
                final online =
                    widget.controller.connection ==
                    MobileConnectionState.online;
                final last = DateTime.tryParse(
                  widget.controller.lastSyncAt ?? '',
                )?.toLocal();
                return _SettingsCard(
                  title: '同步与设备',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.controller.localOnly
                            ? '仅保存在此设备'
                            : online
                            ? '电脑已连接'
                            : '离线使用中',
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '上次同步：${last == null ? '尚未同步' : DateFormat('M月d日 HH:mm').format(last)} · 待上传 ${widget.controller.pending} 项',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                      if (widget.controller.error != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          widget.controller.error!,
                          style: TextStyle(color: scheme.error),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        children: [
                          if (widget.controller.localOnly)
                            TextButton.icon(
                              icon: const Icon(Icons.link),
                              label: const Text('连接电脑'),
                              onPressed: () {
                                Navigator.pop(context);
                                widget.controller.forgetDevice();
                              },
                            )
                          else
                            FilledButton.tonalIcon(
                              onPressed: () async {
                                await widget.controller.sync();
                                if (widget.controller.connection ==
                                    MobileConnectionState.online) {
                                  await _load();
                                  _show('同步完成');
                                } else {
                                  _show(widget.controller.error ?? '暂时无法连接电脑');
                                }
                              },
                              icon: const Icon(Icons.sync_rounded),
                              label: const Text('立即同步'),
                            ),
                          TextButton(
                            onPressed: widget.onOpenSync,
                            child: const Text('更多同步选项'),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            if (kIsWeb)
              _SettingsCard(
                title: '提醒',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.notifications_none_rounded),
                  title: const Text('手机通知'),
                  subtitle: const Text('设置日程和复习的到期提醒'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: widget.onOpenNotifications,
                ),
              ),
            const SizedBox(height: 12),
            _SettingsCard(
              title: '营养目标',
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: calories,
                          enabled: !loading,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: '每日热量',
                            suffixText: '千卡',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: protein,
                          enabled: !loading,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: '每日蛋白质',
                            suffixText: '克',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: loading || saving ? null : _savePreferences,
                      child: Text(saving ? '保存中…' : '保存目标'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _SettingsCard(
              title: '个人节律画像 · 本机',
              child: Column(
                children: [
                  for (final e in rhythm.entries)
                    Row(
                      children: [
                        Checkbox(
                          value: !e.value.startsWith('~'),
                          onChanged: (v) async {
                            rhythm[e.key] = v == true
                                ? e.value.substring(1)
                                : '~${e.value}';
                            await widget.controller.store.saveRhythm(rhythm);
                            if (mounted) setState(() {});
                          },
                        ),
                        Expanded(
                          child: TextFormField(
                            initialValue: e.value.replaceFirst(
                              RegExp(r'^~'),
                              '',
                            ),
                            key: ValueKey((e.key, e.value)),
                            decoration: InputDecoration(labelText: e.key),
                            onFieldSubmitted: (v) async {
                              rhythm[e.key] = v.trim();
                              await widget.controller.store.saveRhythm(rhythm);
                              if (mounted) setState(() {});
                            },
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.clear),
                          onPressed: () async {
                            rhythm[e.key] = '';
                            await widget.controller.store.saveRhythm(rhythm);
                            if (mounted) setState(() {});
                          },
                        ),
                      ],
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _SettingsCard(
              title: 'Coco 的记忆',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Coco 只记住你主动写下的偏好，可随时修改或删除。使用 AI 时，这些偏好会发送给模型服务；日记正文不会自动加入。',
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (var index = 0; index < memories.length; index++)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(memories[index]),
                      onTap: () => _editMemory(index),
                      trailing: IconButton(
                        tooltip: '删除这条记忆',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () =>
                            _saveMemories([...memories]..removeAt(index)),
                      ),
                    ),
                  if (memories.length < AssistantMemory.maxItems)
                    TextButton.icon(
                      onPressed: loading ? null : () => _editMemory(),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('添加一条偏好'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (!widget.controller.localOnly &&
                !widget.controller.cloud.enabled)
              TextButton.icon(
                onPressed: _forgetDevice,
                icon: const Icon(Icons.link_off_rounded),
                label: const Text('解除这台手机的配对'),
              ),
          ],
        ),
      ),
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}
