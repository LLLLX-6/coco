import '../ui/widgets/polished_widgets.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import 'cloud_controller.dart';
import 'cloud_vault.dart';

class CloudPanel extends StatelessWidget {
  const CloudPanel(this.controller, {super.key, this.canCreate = false});
  final CloudController controller;
  final bool canCreate;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final account = controller.account;
      final time = controller.lastSuccess;
      final scheme = Theme.of(context).colorScheme;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            account == null
                ? '使用坚果云同步日程、日记、照片、健康记录、收集箱、复习和聊天。电脑关机时手机也能同步。'
                : '坚果云 · ${account.email}',
          ),
          if (account != null || controller.busy) ...[
            const SizedBox(height: 8),
            Text(
              controller.busy
                  ? '正在同步…'
                  : time == null
                  ? '等待首次同步'
                  : '最近同步  ${DateFormat("M月d日 HH:mm").format(time)}',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
          if (controller.error != null) ...[
            const SizedBox(height: 8),
            Text(controller.error!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (account == null)
                FilledButton.icon(
                  onPressed: controller.busy ? null : () => _setup(context),
                  icon: const Icon(Icons.cloud_outlined, size: 18),
                  label: const Text('连接坚果云'),
                )
              else ...[
                FilledButton.tonalIcon(
                  onPressed: controller.busy ? null : controller.sync,
                  icon: const Icon(Icons.sync, size: 18),
                  label: const Text('立即同步'),
                ),
                TextButton(
                  onPressed: controller.busy ? null : () => _setup(context),
                  child: const Text('管理连接'),
                ),
              ],
            ],
          ),
        ],
      );
    },
  );

  Future<void> _setup(BuildContext context) async {
    final account = controller.account;
    final email = TextEditingController(text: account?.email);
    final password = TextEditingController();
    final key = TextEditingController(text: account?.key);
    final device = account?.device ?? randomCode(16);
    var create = false;
    var visible = false;
    String? error;
    final route = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) {
          final busy = controller.busy;
          return PopScope(
            canPop: !busy,
            child: AlertDialog(
              title: const Text('私人云同步'),
              scrollable: true,
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (account == null && canCreate)
                      ThingsTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('首次使用，创建私人云'),
                        value: create,
                        onChanged: busy
                            ? null
                            : (v) => change(() {
                                create = v == true;
                                key.text = create ? randomCode(32) : '';
                                visible = create;
                                error = null;
                              }),
                      ),
                    Text(
                      create ? '请先把密钥保存在密码管理器中。其他设备需要它来解密，丢失后无法找回。' : '在坚果云网页版「账户信息 → 安全选项」生成第三方应用密码。使用首次创建私人云时保存的 Coco 密钥。',
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: email,
                      readOnly: busy || account != null,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      decoration: const InputDecoration(labelText: '坚果云账号'),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: password,
                      readOnly: busy,
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: InputDecoration(
                        labelText: account == null
                            ? '第三方应用密码'
                            : '新应用密码（仅更换时填写）',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: key,
                      readOnly: busy || create || account != null,
                      autocorrect: false,
                      enableSuggestions: false,
                      obscureText: !visible,
                      decoration: InputDecoration(
                        labelText: 'Coco 同步密钥',
                        suffixIcon: IconButton(
                          tooltip: visible ? '隐藏密钥' : '显示密钥',
                          onPressed: () => change(() => visible = !visible),
                          icon: Icon(
                            visible
                                ? Icons.visibility_off_outlined
                                : Icons.visibility_outlined,
                          ),
                        ),
                      ),
                    ),
                    if (create || account != null)
                      TextButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(
                            ClipboardData(text: key.text),
                          );
                          if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              const SnackBar(content: Text('密钥已复制，请妥善保存')),
                            );
                          }
                        },
                        icon: const Icon(Icons.copy, size: 16),
                        label: const Text('复制密钥'),
                      ),
                    const SizedBox(height: 10),
                    const Text(
                      '连接后会自动合并本机和云端数据。照片和记录在本机加密后上传。',
                      style: TextStyle(fontSize: 13),
                    ),
                    if (busy)
                      const Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: LinearProgressIndicator(),
                      ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                if (account != null)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            final confirmed = await showDialog<bool>(
                              context: ctx,
                              builder: (dialog) => AlertDialog(
                                title: const Text('断开本机的私人云？'),
                                content: const Text(
                                  '将移除本机保存的账号和密钥。云端和本机记录都会保留，请先备份密钥。',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(dialog, false),
                                    child: const Text('取消'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(dialog, true),
                                    child: const Text('断开'),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed != true || !ctx.mounted) return;
                            await controller.disconnect();
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                    child: const Text('断开连接'),
                  ),
                TextButton(
                  onPressed: busy ? null : () => Navigator.pop(ctx),
                  child: const Text('关闭'),
                ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          try {
                            final config = CloudAccount(
                              email.text.trim().toLowerCase(),
                              password.text.trim().isEmpty
                                  ? account?.password ?? ''
                                  : password.text.trim(),
                              key.text.trim(),
                              device,
                            );
                            final task = controller.connect(
                              config,
                              create: create,
                            );
                            change(() => error = null);
                            await task;
                            if (!ctx.mounted) return;
                            if (controller.error == null) {
                              Navigator.pop(ctx);
                            } else {
                              change(() => error = controller.error);
                            }
                          } on CloudFailure catch (e) {
                            change(() => error = e.message);
                          }
                        },
                  child: Text(
                    busy
                        ? '正在同步…'
                        : create
                        ? '创建并同步'
                        : '连接并同步',
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    email.dispose();
    password.dispose();
    key.dispose();
  }
}
