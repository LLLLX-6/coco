import '../features/ai_agent/workflow.dart';

import 'package:flutter/cupertino.dart'
    show CupertinoSlidingSegmentedControl, CupertinoPageRoute;

import '../core/theme/app_tokens.dart';
import 'mobile_surface.dart';
import '../ui/widgets/polished_widgets.dart';
import '../core/theme/app_strokes.dart';

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../ai/assistant_conversation_sheet.dart';
import '../ai/assistant_conversations.dart';
import '../core/theme/app_theme.dart';
import '../cloud/cloud_panel.dart';
import '../ui/widgets/coast.dart';
import '../ui/widgets/coco_mascot.dart';
import 'journal_editor_page.dart';
import 'mobile_app_update.dart';
import 'mobile_connectivity.dart';
import 'mobile_foreground_reminders.dart';
import 'mobile_inbox_page.dart';
import 'mobile_local_store.dart';
import 'mobile_pairing.dart';
import 'mobile_reminder_actions.dart';
import 'mobile_notifications.dart';
import 'mobile_settings_page.dart';
import 'mobile_sync_controller.dart';
import 'schedule_view_model.dart';
import 'timetable_import_page.dart';

part 'mobile_agenda.dart';
part 'mobile_capture.dart';

class CocoMobileApp extends StatefulWidget {
  const CocoMobileApp({super.key});

  @override
  State<CocoMobileApp> createState() => _CocoMobileAppState();
}

class _CocoMobileAppState extends State<CocoMobileApp> {
  ThemeMode mode = ThemeMode.system;

  void _setMode(ThemeMode value) {
    setMobileChrome(value.name);
    if (mode != value) setState(() => mode = value);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Coco Mobile',
    scrollBehavior: const MobileScroll(),
    debugShowCheckedModeBanner: false,
    theme: _mobileTheme(AppTheme.light()),
    darkTheme: _mobileTheme(AppTheme.dark()),
    themeMode: mode,
    home: _Bootstrap(onThemeModeLoaded: _setMode, onThemeModeChanged: _setMode),
  );
}

class _Bootstrap extends StatefulWidget {
  const _Bootstrap({
    required this.onThemeModeLoaded,
    required this.onThemeModeChanged,
  });

  final ValueChanged<ThemeMode> onThemeModeLoaded;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> with WidgetsBindingObserver {
  late final Future<MobileSyncController> _future;
  StreamSubscription<void>? _onlineSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _future = MobileSyncController.create().then((controller) async {
      final saved = await controller.themeModeName;
      final mode = switch (saved) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onThemeModeLoaded(mode);
      });
      return controller;
    });
    _onlineSubscription = mobileOnlineEvents.listen(
      (_) => _future.then((value) => value.sync()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _future.then((value) => value.sync());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _onlineSubscription?.cancel();
    _future.then((value) => value.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<MobileSyncController>(
    future: _future,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return _FatalError(error: snapshot.error.toString());
      }
      final controller = snapshot.data;
      if (controller == null) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      }
      return AnimatedBuilder(
        animation: controller,
        builder: (context, _) =>
            controller.connection == MobileConnectionState.unpaired
            ? _PairingPage(controller: controller)
            : MobileShell(
                controller: controller,
                onThemeModeChanged: widget.onThemeModeChanged,
              ),
      );
    },
  );
}

class MobileShell extends StatefulWidget {
  const MobileShell({
    super.key,
    required this.controller,
    required this.onThemeModeChanged,
  });
  final MobileSyncController controller;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<MobileShell> createState() => _MobileShellState();
}

class _MobileShellState extends State<MobileShell> {
  late int index;
  late MobileConnectionState _lastConnection;
  late bool _wasOfflineSinceLastOnline;
  late bool _updateAvailable;
  final _scheduleKey = GlobalKey<_ScheduleTabState>();

  Timer? _reminderTimer;
  StreamSubscription<Uri>? _notificationOpenSubscription;
  StreamSubscription<void>? _appUpdateSubscription;
  bool _checkingReminders = false;
  DateTime? _lastReminderCheck;
  final Set<String> _shownReminders = {};

  @override
  void initState() {
    super.initState();
    _lastConnection = widget.controller.connection;
    _wasOfflineSinceLastOnline =
        _lastConnection == MobileConnectionState.pairedOffline;
    _updateAvailable = mobileAppUpdateAvailable;
    widget.controller.addListener(_onConnectionChanged);
    _appUpdateSubscription = mobileAppUpdateEvents.listen((_) {
      if (mounted && !_updateAvailable) setState(() => _updateAvailable = true);
    });
    index = widget.controller.incomingProposal == null ? 0 : 2;
    if (mobileBrowserUri.queryParameters.containsKey('reminder')) index = 0;
    if (index == 2) {
      index = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _capture(context, widget.controller);
      });
    }
    _notificationOpenSubscription = mobileNotificationOpenEvents.listen(
      (link) => unawaited(_openReminder(link)),
    );
    if (mobileBrowserUri.queryParameters.containsKey('reminder')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openReminder(mobileBrowserUri));
      });
    }
    _reminderTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(_checkForegroundReminders()),
    );
    unawaited(_checkForegroundReminders());
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onConnectionChanged);
    _appUpdateSubscription?.cancel();
    _reminderTimer?.cancel();
    _notificationOpenSubscription?.cancel();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant MobileShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onConnectionChanged);
      widget.controller.addListener(_onConnectionChanged);
      _lastConnection = widget.controller.connection;
      _wasOfflineSinceLastOnline =
          _lastConnection == MobileConnectionState.pairedOffline;
    }
  }

  void _onConnectionChanged() {
    final current = widget.controller.connection;
    final previous = _lastConnection;
    if (current == previous) return;
    _lastConnection = current;
    if (current == MobileConnectionState.pairedOffline) {
      final wasAlreadyOffline = _wasOfflineSinceLastOnline;
      _wasOfflineSinceLastOnline = true;
      if (!wasAlreadyOffline &&
          (previous == MobileConnectionState.online ||
              previous == MobileConnectionState.syncing)) {
        _showConnectionFeedback(
          widget.controller.cloud.enabled
              ? '私人云暂时离线，修改会先保存在手机'
              : '电脑暂时离线，修改会先保存在手机',
        );
      }
    } else if (current == MobileConnectionState.online &&
        _wasOfflineSinceLastOnline) {
      _wasOfflineSinceLastOnline = false;
      _showConnectionFeedback('已重新连接，手机记录会自动同步');
    }
  }

  void _showConnectionFeedback(String message) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.hideCurrentSnackBar();
      messenger.showSnackBar(SnackBar(content: Text(message)));
    });
  }

  Future<void> _checkForegroundReminders() async {
    if (_checkingReminders) return;
    _checkingReminders = true;
    try {
      final now = DateTime.now();
      final elapsed = _lastReminderCheck == null
          ? const Duration(seconds: 45)
          : now.difference(_lastReminderCheck!);
      _lastReminderCheck = now;
      final lookback = elapsed > const Duration(minutes: 15)
          ? const Duration(seconds: 45)
          : elapsed + const Duration(seconds: 5);
      final schedules = await widget.controller.records('schedule');
      final reviews = await widget.controller.records('review');
      final due = dueForegroundReminders(
        schedules: schedules,
        reviews: reviews,
        now: now,
        lookback: lookback,
      ).where((item) => _shownReminders.add(item.key)).toList();
      if (due.isEmpty || !mounted) return;
      final text = due.length == 1
          ? '${due.first.kind == 'review' ? '该复习了' : '日程提醒'}：${due.first.title}'
          : '有 ${due.length} 项安排到时间了';
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(text),
            action: SnackBarAction(
              label: '查看',
              onPressed: () {
                if (due.length != 1) {
                  setState(() => index = 0);
                  return;
                }
                unawaited(
                  _openReminder(
                    Uri(
                      queryParameters: {
                        'entity': due.first.kind,
                        'syncId': due.first.syncId,
                        'at': due.first.eventAt.toUtc().toIso8601String(),
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        );
    } catch (_) {
      // Cached reminders should never prevent the phone UI from opening.
    } finally {
      _checkingReminders = false;
    }
  }

  Future<void> _openReminder(Uri link) async {
    if (!mounted) return;
    final entity = link.queryParameters['entity'];
    final syncId = link.queryParameters['syncId'];
    final at = DateTime.tryParse(link.queryParameters['at'] ?? '')?.toLocal();
    if (!const {'schedule', 'review'}.contains(entity) ||
        syncId == null ||
        syncId.isEmpty ||
        at == null) {
      setState(() => index = 0);
      return;
    }
    final records = await widget.controller.records(entity!);
    final matches = records.where((item) => item['syncId'] == syncId);
    if (matches.isEmpty || !mounted) {
      if (mounted) _snack(context, '这条提醒对应的事项已删除或尚未同步');
      return;
    }
    final record = matches.first;
    final payload = _payload(record);
    final occurrence = entity == 'schedule'
        ? occurrencesForDay([record], at)
              .where(
                (item) =>
                    item.start.millisecondsSinceEpoch ==
                    at.millisecondsSinceEpoch,
              )
              .firstOrNull
        : null;
    final done = entity == 'schedule'
        ? occurrence?.isDone ?? payload['isDone'] == true
        : payload['isArchived'] == true ||
              (DateTime.tryParse('${payload['nextReviewAt']}')
                      ?.toLocal()
                      .isAfter(DateTime.now()) ??
                  false);
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(payload['title']?.toString() ?? '提醒'),
        content: Text(
          '${entity == 'review' ? '复习' : '日程'} · ${DateFormat('M月d日 HH:mm').format(at)}'
          '${entity == 'review' && (payload['note']?.toString().isNotEmpty ?? false) ? '\n${payload['note']}' : ''}'
          '${done ? '\n这项安排已经处理。' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(
              dialogContext,
              entity == 'review' ? null : 'view',
            ),
            child: Text(entity == 'review' ? '关闭' : '查看日程'),
          ),
          if (!done &&
              !widget.controller.cloud.enabled &&
              widget.controller.hasDesktop &&
              widget.controller.connection == MobileConnectionState.online)
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'snooze'),
              child: const Text('10分钟后提醒'),
            ),
          if (!done)
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'complete'),
              child: Text(entity == 'review' ? '完成复习' : '完成'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    try {
      if (action == 'snooze') {
        await widget.controller.snoozeNotification(
          entity: entity,
          syncId: syncId,
          at: at,
        );
        if (mounted) _snack(context, 'Coco 会在 10 分钟后再次提醒');
      } else if (action == 'complete' && entity == 'schedule') {
        if (occurrence == null) throw StateError('日程已经变更，请重新打开查看');
        await widget.controller.upsert(
          'schedule',
          toggleOccurrencePayload(occurrence),
          syncId: syncId,
        );
        if (mounted) _snack(context, '已完成这次日程');
      } else if (action == 'complete' && entity == 'review') {
        await widget.controller.upsert(
          'review',
          completeMobileReview(payload, DateTime.now()),
          syncId: syncId,
        );
        if (mounted) _snack(context, '本次复习已完成');
      } else if (action == 'view') {
        _scheduleKey.currentState?.selectDate(at);
        setState(() => index = 1);
      }
    } catch (error) {
      if (mounted) _snack(context, '操作失败：$error');
    }
  }

  void _openNotifications() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _MobileNotificationsSheet(controller: widget.controller),
  );

  void _openSettings() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MobileSettingsPage(
        controller: widget.controller,
        onThemeModeChanged: widget.onThemeModeChanged,
        onOpenNotifications: _openNotifications,
        onOpenSync: () => _showSyncSheet(context, widget.controller),
      ),
    ),
  );

  void _openMore() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('更多', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.favorite_border_rounded),
              title: const Text('健康'),
              subtitle: const Text('训练、饮食与营养目标'),
              onTap: () {
                Navigator.pop(sheetContext);
                setState(() => index = 3);
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_note_rounded),
              title: const Text('日记'),
              subtitle: const Text('日记与周记'),
              onTap: () {
                Navigator.pop(sheetContext);
                setState(() => index = 4);
              },
            ),
            const Divider(indent: 16, endIndent: 16),
            if (kIsWeb)
              ListTile(
                leading: const Icon(Icons.notifications_none_rounded),
                title: const Text('手机通知'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _openNotifications();
                },
              ),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('设置'),
              onTap: () {
                Navigator.pop(sheetContext);
                _openSettings();
              },
            ),
          ],
        ),
      ),
    ),
  );

  void _openTodaySchedule() {
    _scheduleKey.currentState?.selectDate(DateTime.now());
    setState(() => index = 1);
  }

  @override
  Widget build(BuildContext context) {
    widget.controller.navigate = (v) {
      if (mounted) setState(() => index = v);
    };
    widget.controller.perspective = switch (index) {
      1 =>
        '日历 ${DateFormat("yyyy-MM-dd").format(widget.controller.viewedDate)}',
      4 => '日记',
      5 => '收集箱',
      3 => '健身',
      _ => '今日',
    };
    final pages = [
      MobileTodayPage(
        controller: widget.controller,
        onOpenSchedule: _openTodaySchedule,
        onOpenAssistant: () => _capture(context, widget.controller),
        onSettings: _openSettings,
        onMore: _openMore,
        onOpenInbox: () => setState(() => index = 5),
        onOpenFitness: () => setState(() => index = 3),
        onOpenJournal: () => setState(() => index = 4),
      ),
      _ScheduleTab(key: _scheduleKey, controller: widget.controller),
      const SizedBox.shrink(),
      _FitnessTab(controller: widget.controller),
      _JournalTab(controller: widget.controller),
      MobileInboxPage(
        controller: widget.controller,
        onSchedule: (text) => _capture(
          context,
          widget.controller,
          at: DateTime.now(),
          seed: text,
        ),
        onOrganize: (text) {
          _capture(context, widget.controller, inbox: text);
        },
        onRecordDiet: (bytes, capturedAt) => _addDiet(
          context,
          widget.controller,
          sourceBytes: bytes,
          recordedAt: capturedAt,
        ),
      ),
    ];
    final c = Theme.of(context).colorScheme;
    final canvas = index == 4 ? c.paperCanvas : c.plainCanvas;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      backgroundColor: canvas,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (_updateAvailable)
              MobileUpdateBanner(
                onLater: () => setState(() => _updateAvailable = false),
                onApply: applyMobileAppUpdate,
              ),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IndexedStack(
                    index: index,
                    children: [
                      for (var i = 0; i < pages.length; i++)
                        TickerMode(enabled: i == index, child: pages[i]),
                    ],
                  ),
                  if (!keyboard) ...[
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      height: 96 + MediaQuery.paddingOf(context).bottom,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                canvas.withValues(alpha: 0),
                                canvas.withValues(alpha: .92),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: MediaQuery.paddingOf(context).bottom,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 520),
                          child: MobileDock(
                            index,
                            (v) => setState(() => index = v),
                            () => _capture(context, widget.controller),
                            () => _capture(
                              context,
                              widget.controller,
                              quick: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MobileUpdateBanner extends StatelessWidget {
  const MobileUpdateBanner({
    super.key,
    required this.onLater,
    required this.onApply,
  });

  final VoidCallback onLater;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 6),
        decoration: BoxDecoration(
          color: scheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.auto_awesome_outlined,
                  color: scheme.primary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Coco 已准备好新版本',
                        style: TextStyle(
                          color: scheme.primary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '更新后继续使用，离线记录不会丢失。',
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: onLater, child: const Text('稍后')),
                const SizedBox(width: 4),
                TextButton(onPressed: onApply, child: const Text('现在更新')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileNotificationsSheet extends StatefulWidget {
  const _MobileNotificationsSheet({required this.controller});
  final MobileSyncController controller;

  @override
  State<_MobileNotificationsSheet> createState() =>
      _MobileNotificationsSheetState();
}

class _MobileNotificationsSheetState extends State<_MobileNotificationsSheet> {
  Map<String, dynamic>? status;
  String? message;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.controller.connection != MobileConnectionState.online) {
      if (mounted) setState(() => message = '电脑离线时无法开启系统推送；打开 Coco 时仍可查看到期事项。');
      return;
    }
    try {
      final value = await widget.controller.notificationStatus();
      if (value['registered'] == true &&
          (mobilePushPermission != 'granted' ||
              await mobilePushEndpoint() == null)) {
        value['registered'] = false;
        value['error'] = '手机通知权限或订阅已失效，请重新开启';
      }
      if (mounted) setState(() => status = value);
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    }
  }

  Future<void> _enable() async {
    final key = status?['publicKey']?.toString() ?? '';
    if (key.isEmpty) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      // The permission request starts directly from this button tap.
      final subscription = await subscribeMobilePush(key);
      await widget.controller.registerNotification(
        endpoint: subscription.endpoint,
        p256dh: subscription.p256dh,
        auth: subscription.auth,
      );
      if (mounted) setState(() => message = '通知已开启。可以点“发送测试提醒”验证锁屏横幅。');
      await _load();
    } catch (error) {
      if (mounted) {
        setState(
          () => message = error.toString().replaceFirst('Bad state: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _disable() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.controller.removeNotification();
      await unsubscribeMobilePush();
      if (mounted) setState(() => message = '已关闭这台手机的 Coco 系统通知。');
      await _load();
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _test() async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final result = await widget.controller.sendTestNotification();
      if (mounted) setState(() => message = result);
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _setDisplayMode(String mode) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.controller.setNotificationDisplayMode(mode);
      await _load();
      if (mounted) setState(() => message = '锁屏显示方式已保存');
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _setQuietHours(String? start, String? end) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await widget.controller.setNotificationQuietHours(start, end);
      await _load();
      if (mounted) {
        setState(() => message = start == null ? '夜间免打扰已关闭' : '免打扰时段已保存');
      }
    } catch (error) {
      if (mounted) setState(() => message = '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _pickQuietTime({required bool isStart}) async {
    final current = isStart
        ? (status?['quietStart']?.toString() ?? '22:00')
        : (status?['quietEnd']?.toString() ?? '08:00');
    final parts = current.split(':');
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.tryParse(parts.first) ?? 22,
        minute: int.tryParse(parts.last) ?? 0,
      ),
    );
    if (selected == null || !mounted) return;
    final value =
        '${selected.hour.toString().padLeft(2, '0')}:'
        '${selected.minute.toString().padLeft(2, '0')}';
    await _setQuietHours(
      isStart ? value : (status?['quietStart']?.toString() ?? '22:00'),
      isStart ? (status?['quietEnd']?.toString() ?? '08:00') : value,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ready = status?['available'] == true;
    final registered = status?['registered'] == true;
    final needsUpgrade = registered && status?['hasEncryptionKeys'] != true;
    final displayMode = status?['displayMode']?.toString() ?? 'hidden';
    final quietStart = status?['quietStart']?.toString();
    final quietEnd = status?['quietEnd']?.toString();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('手机通知', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                registered ? '这台手机已开启锁屏提醒。' : '开启后，日程与复习到期时 Coco 会发送锁屏提醒。',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              Text(
                '电脑须保持在线。锁屏上是否显示预览，也受 iPhone 系统通知设置影响。',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (needsUpgrade) ...[
                const SizedBox(height: 8),
                Text(
                  '这台手机已开启旧版通知。点“更新通知”后才能显示事项内容。',
                  style: TextStyle(color: scheme.primary),
                ),
              ],
              if (!mobilePushInstalled) ...[
                const SizedBox(height: 8),
                const Text('请先将 Coco 添加到 iPhone 主屏幕，并从主屏幕图标打开。'),
              ] else if (!mobilePushSupported) ...[
                const SizedBox(height: 8),
                const Text('当前 iOS 或浏览器不支持主屏幕网页通知（需 iOS 16.4 或更新版本）。'),
              ],
              if (status?['error'] != null) ...[
                const SizedBox(height: 8),
                Text(
                  '${status!['error']}',
                  style: TextStyle(color: scheme.error),
                ),
              ],
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(message!, style: TextStyle(color: scheme.primary)),
              ],
              if (registered) ...[
                const SizedBox(height: 16),
                Text('锁屏显示内容', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in const [
                      ('hidden', '隐藏详情'),
                      ('title', '显示标题'),
                      ('titleTime', '标题和时间'),
                    ])
                      ChoiceChip(
                        label: Text(option.$2),
                        selected: displayMode == option.$1,
                        onSelected:
                            busy ||
                                !ready ||
                                (needsUpgrade && option.$1 != 'hidden')
                            ? null
                            : (_) => _setDisplayMode(option.$1),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '默认隐藏详情。仅发送日程或复习标题，不发送日记及 AI 对话。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('免打扰时段'),
                  subtitle: const Text('期间到期的提醒会延后到结束时发送'),
                  value: quietStart != null && quietEnd != null,
                  onChanged: busy || !ready
                      ? null
                      : (enabled) => _setQuietHours(
                          enabled ? '22:00' : null,
                          enabled ? '08:00' : null,
                        ),
                ),
                if (quietStart != null && quietEnd != null)
                  Row(
                    children: [
                      TextButton(
                        onPressed: busy || !ready
                            ? null
                            : () => _pickQuietTime(isStart: true),
                        child: Text('开始 $quietStart'),
                      ),
                      const Text('—'),
                      TextButton(
                        onPressed: busy || !ready
                            ? null
                            : () => _pickQuietTime(isStart: false),
                        child: Text('结束 $quietEnd'),
                      ),
                    ],
                  ),
                Text(
                  '电脑须保持在线；如果结束时电脑已退出，过期提醒不会无限补发。',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!registered || needsUpgrade)
                    FilledButton.icon(
                      onPressed:
                          busy ||
                              !ready ||
                              !mobilePushInstalled ||
                              !mobilePushSupported
                          ? null
                          : _enable,
                      icon: const Icon(Icons.notifications_active_outlined),
                      label: Text(needsUpgrade ? '更新通知' : '开启通知'),
                    ),
                  if (registered) ...[
                    FilledButton.tonal(
                      onPressed: busy ? null : _test,
                      child: const Text('发送测试提醒'),
                    ),
                    TextButton(
                      onPressed: busy ? null : _disable,
                      child: const Text('关闭通知'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class MobileTodayPage extends StatelessWidget {
  const MobileTodayPage({
    super.key,
    required this.controller,
    required this.onOpenSchedule,
    required this.onOpenAssistant,
    required this.onOpenInbox,
    required this.onOpenJournal,
    this.onOpenFitness,
    this.onSettings,
    this.onMore,
  });
  final MobileSyncController controller;
  final VoidCallback onOpenSchedule;
  final VoidCallback onOpenAssistant;
  final VoidCallback onOpenInbox;
  final VoidCallback? onOpenFitness, onSettings, onMore;
  final VoidCallback onOpenJournal;

  @override
  Widget build(BuildContext context) => _RecordsBuilder(
    controller: controller,
    entities: const ['schedule'],
    builder: (_, data) => _Agenda(this, data['schedule']!),
  );
}

class _TodayCapture extends StatelessWidget {
  const _TodayCapture({required this.onTap, required this.onPhoto});
  final VoidCallback onTap;
  final VoidCallback onPhoto;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 56,
      decoration: BoxDecoration(
        color: scheme.hairline,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const SizedBox(width: 16),
          Icon(Icons.edit_outlined, color: scheme.secondary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: onTap,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '记下此刻想到的事…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: '拍照收集',
            onPressed: onPhoto,
            icon: const Icon(Icons.camera_alt_outlined),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: IconButton.filled(
              tooltip: '快速收集',
              onPressed: onTap,
              icon: const Icon(Icons.add_rounded),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickCaptureSheet extends StatefulWidget {
  const _QuickCaptureSheet({
    required this.controller,
    this.startWithPhoto = false,
  });
  final MobileSyncController controller;
  final bool startWithPhoto;

  @override
  State<_QuickCaptureSheet> createState() => _QuickCaptureSheetState();
}

class _QuickCaptureSheetState extends State<_QuickCaptureSheet> {
  final _text = TextEditingController();
  Uint8List? _photo;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.startWithPhoto) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _pickPhoto();
      });
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final selected = await FilePicker.platform.pickFiles(
      type: FileType.image,
      withData: true,
    );
    if (!mounted || selected == null) return;
    final bytes = selected.files.single.bytes;
    if (bytes == null) return _snack(context, '照片读取失败，请重新选择');
    if (bytes.length > 15 * 1024 * 1024) {
      return _snack(context, '照片不能超过 15 MB');
    }
    setState(() => _photo = Uint8List.fromList(bytes));
  }

  Future<void> _save() async {
    final value = _text.text.trim();
    if (_saving || (value.isEmpty && _photo == null)) return;
    setState(() => _saving = true);
    try {
      final hash = _photo == null
          ? null
          : await widget.controller.saveAsset(_photo!);
      final now = DateTime.now().toUtc().toIso8601String();
      await widget.controller.upsert('inbox', {
        'text': value,
        'imageAsset': hash,
        'createdAt': now,
        'updatedAt': now,
        'processed': false,
      });
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(const SnackBar(content: Text('已保存到收集箱，离线时也会保留')));
    } catch (error) {
      if (mounted) _snack(context, '保存失败：$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('快速收集', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                '先记下来，稍后再整理到日程、饮食或手账。',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _text,
                autofocus: !widget.startWithPhoto,
                maxLines: 4,
                minLines: 2,
                maxLength: 4000,
                decoration: const InputDecoration(hintText: '此刻想到了什么？'),
              ),
              if (_photo != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        _photo!,
                        width: 56,
                        height: 56,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('已添加照片')),
                    IconButton(
                      tooltip: '移除照片',
                      onPressed: () => setState(() => _photo = null),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ],
              Row(
                children: [
                  TextButton.icon(
                    onPressed: _saving ? null : _pickPhoto,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: Text(_photo == null ? '添加照片' : '更换照片'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? '保存中…' : '保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScheduleTab extends StatefulWidget {
  const _ScheduleTab({super.key, required this.controller});
  final MobileSyncController controller;

  @override
  State<_ScheduleTab> createState() => _ScheduleTabState();
}

class _ScheduleTabState extends State<_ScheduleTab> {
  DateTime selected = dayStart(DateTime.now());
  bool history = false, listMode = false;
  bool overdueExpanded = false;
  String historyFilter = '全部';
  String historyQuery = '';
  DateTime? historyMonth;

  void selectDate(DateTime date) => setState(() {
    selected = dayStart(date);
    widget.controller.viewedDate = selected;
    widget.controller.perspective =
        '日历 ${DateFormat("yyyy-MM-dd").format(selected)}';
    history = false;
    listMode = false;
  });

  @override
  Widget build(BuildContext context) => _RecordsBuilder(
    controller: widget.controller,
    entities: const ['schedule'],
    builder: (context, data) {
      final records = data['schedule']!;
      final now = DateTime.now();
      if (!listMode) {
        return _Calendar(
          controller: widget.controller,
          records: records,
          selected: selected,
          select: selectDate,
          onList: () => setState(() => listMode = true),
        );
      }
      final selectedItems = occurrencesForDay(records, selected);
      final overdue = overdueOneOffSchedules(records, now)
          .where(
            (item) =>
                item.start.isBefore(dayStart(now)) &&
                !sameDay(item.start, selected),
          )
          .toList();
      final past = <MobileScheduleOccurrence>[];
      for (final record in records) {
        final p = _payload(record);
        if (p['repeat'] != null && p['repeat'] != 'once') {
          for (final value in p['completedOccurrences'] as List? ?? const []) {
            final occurrence = DateTime.tryParse('$value')?.toLocal();
            if (occurrence == null || !occurrence.isBefore(dayStart(now))) {
              continue;
            }
            past.add(
              MobileScheduleOccurrence(
                record: record,
                start: occurrence,
                isDone: true,
                isRecurring: true,
              ),
            );
          }
          continue;
        }
        final start = DateTime.tryParse('${p['start']}')?.toLocal();
        if (start == null || !start.isBefore(dayStart(now))) continue;
        past.add(
          MobileScheduleOccurrence(
            record: record,
            start: start,
            isDone: p['isDone'] == true,
            isRecurring: false,
          ),
        );
      }
      past.sort((a, b) => b.start.compareTo(a.start));
      final filteredPast = past.where((item) {
        if (historyFilter == '已完成' && !item.isDone) return false;
        if (historyFilter == '未完成' && item.isDone) return false;
        if (historyMonth != null &&
            (item.start.year != historyMonth!.year ||
                item.start.month != historyMonth!.month)) {
          return false;
        }
        return item.payload['title']?.toString().toLowerCase().contains(
              historyQuery.toLowerCase(),
            ) ??
            false;
      }).toList();
      return Scaffold(
        body: RefreshIndicator(
          onRefresh: widget.controller.sync,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 16),
                child: PageTitle(
                  '日程',
                  detail: history ? '历史记录' : '${selectedItems.length} 项安排',
                  action: TextButton.icon(
                    onPressed: () async {
                      final count = await Navigator.push<int>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => TimetableImportPage(
                            controller: widget.controller,
                          ),
                        ),
                      );
                      if (count != null && context.mounted) {
                        _snack(context, '已导入 $count 门课程');
                        setState(() {});
                      }
                    },
                    icon: const Icon(Icons.document_scanner_outlined),
                    label: const Text('导入课表'),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => listMode = false),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('返回时间轴'),
                ),
              ),
              _TextTabs(
                labels: const ['安排', '历史'],
                selected: history ? 1 : 0,
                onChanged: (value) => setState(() => history = value == 1),
              ),
              const SizedBox(height: 16),
              if (history) ...[
                TextField(
                  onChanged: (value) => setState(() => historyQuery = value),
                  decoration: const InputDecoration(
                    hintText: '搜索过去的安排',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final filter in const ['全部', '已完成', '未完成'])
                      ChoiceChip(
                        label: Text(filter),
                        selected: historyFilter == filter,
                        onSelected: (_) =>
                            setState(() => historyFilter = filter),
                      ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _pickHistoryMonth(context),
                    icon: const Icon(Icons.filter_alt_outlined, size: 18),
                    label: Text(
                      historyMonth == null
                          ? '筛选月份'
                          : scheduleMonthLabel(historyMonth!),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (filteredPast.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 80),
                    child: _EmptyCard(
                      icon: Icons.history_rounded,
                      text: '这里还没有符合条件的记录',
                    ),
                  )
                else
                  for (final item in filteredPast)
                    _ScheduleTile(
                      controller: widget.controller,
                      occurrence: item,
                      editable: true,
                      showDate: true,
                    ),
              ] else ...[
                MobileScheduleWeekStrip(
                  selected: selected,
                  onSelected: (value) => setState(() => selected = value),
                  onPickDate: () => _pickScheduleDate(context),
                ),
                if (overdue.isNotEmpty) ...[
                  const SizedBox(height: 20),
                  InkWell(
                    onTap: () =>
                        setState(() => overdueExpanded = !overdueExpanded),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Text(
                            '待处理 · ${overdue.length}',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const Spacer(),
                          Text(
                            '过去未完成',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          Icon(
                            overdueExpanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (overdueExpanded)
                    for (final item in overdue)
                      _ScheduleTile(
                        controller: widget.controller,
                        occurrence: item,
                        editable: true,
                        showDate: true,
                      ),
                ],
                const SizedBox(height: 25),
                _SectionTitle(
                  title: sameDay(selected, now)
                      ? '今天的安排'
                      : '${selected.month}月${selected.day}日的安排',
                  caption: '${selectedItems.length} 项',
                ),
                const SizedBox(height: 12),
                if (selectedItems.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 55),
                    child: _EmptyCard(
                      icon: Icons.free_breakfast_rounded,
                      text: '这一天还没有安排',
                    ),
                  )
                else
                  for (final item in selectedItems)
                    _ScheduleTile(
                      controller: widget.controller,
                      occurrence: item,
                      editable: true,
                    ),
              ],
            ],
          ),
        ),
        floatingActionButton: Padding(
          padding: EdgeInsets.only(
            bottom: 80 + MediaQuery.paddingOf(context).bottom,
          ),
          child: FloatingActionButton(
            tooltip: '新增日程',
            onPressed: () => _editSchedule(
              context,
              widget.controller,
              initialDay: history ? null : selected,
            ),
            child: const Icon(Icons.add_rounded),
          ),
        ),
      );
    },
  );

  Future<void> _pickScheduleDate(BuildContext context) async {
    final value = await showDatePicker(
      context: context,
      initialDate: selected,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (value != null && mounted) setState(() => selected = value);
  }

  Future<void> _pickHistoryMonth(BuildContext context) async {
    if (historyMonth != null) {
      final clear = await showModalBottomSheet<bool>(
        context: context,
        builder: (context) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.calendar_month_rounded),
                title: const Text('更换月份'),
                onTap: () => Navigator.pop(context, false),
              ),
              ListTile(
                leading: const Icon(Icons.clear_rounded),
                title: const Text('显示全部月份'),
                onTap: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ),
      );
      if (clear == true && mounted) {
        setState(() => historyMonth = null);
        return;
      }
    }
    if (!context.mounted) return;
    final value = await showDatePicker(
      context: context,
      initialDate: historyMonth ?? DateTime.now(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDatePickerMode: DatePickerMode.year,
    );
    if (value != null && mounted) setState(() => historyMonth = value);
  }
}

class MobileScheduleWeekStrip extends StatelessWidget {
  const MobileScheduleWeekStrip({
    super.key,
    required this.selected,
    required this.onSelected,
    required this.onPickDate,
  });

  final DateTime selected;
  final ValueChanged<DateTime> onSelected;
  final VoidCallback onPickDate;

  @override
  Widget build(BuildContext context) {
    final weekStart = dayStart(selected)
        .subtract(Duration(days: selected.weekday - DateTime.monday));
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Row(
          children: [
            Text(
              scheduleMonthLabel(selected),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const Spacer(),
            TextButton(
              onPressed: () => onSelected(dayStart(DateTime.now())),
              child: const Text('今天'),
            ),
            IconButton(
              tooltip: '选择日期',
              onPressed: onPickDate,
              icon: const Icon(Icons.calendar_today_outlined, size: 19),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            IconButton(
              tooltip: '上一周',
              onPressed: () => onSelected(
                DateTime(selected.year, selected.month, selected.day - 7),
              ),
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: InkWell(
                        onTap: () => onSelected(
                          DateTime(
                            weekStart.year,
                            weekStart.month,
                            weekStart.day + i,
                          ),
                        ),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            color:
                                sameDay(
                                  DateTime(
                                    weekStart.year,
                                    weekStart.month,
                                    weekStart.day + i,
                                  ),
                                  selected,
                                )
                                ? scheme.primary
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Column(
                            children: [
                              Text(
                                const ['一', '二', '三', '四', '五', '六', '日'][i],
                                style: TextStyle(
                                  fontSize: 10,
                                  color:
                                      sameDay(
                                        DateTime(
                                          weekStart.year,
                                          weekStart.month,
                                          weekStart.day + i,
                                        ),
                                        selected,
                                      )
                                      ? scheme.onPrimary
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${DateTime(weekStart.year, weekStart.month, weekStart.day + i).day}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color:
                                      sameDay(
                                        DateTime(
                                          weekStart.year,
                                          weekStart.month,
                                          weekStart.day + i,
                                        ),
                                        selected,
                                      )
                                      ? scheme.onPrimary
                                      : scheme.onSurface,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: '下一周',
              onPressed: () => onSelected(
                DateTime(selected.year, selected.month, selected.day + 7),
              ),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ],
    );
  }
}

class _ConversationPage extends StatefulWidget {
  const _ConversationPage({required this.controller, this.inbox, this.prompt});
  final String? inbox, prompt;
  final MobileSyncController controller;
  @override
  State<_ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends State<_ConversationPage> {
  final input = TextEditingController();
  final scrollController = ScrollController();
  final messages = <({bool user, String text})>[];
  MobileAgentProposal? proposal;
  Set<int> selected = {};
  bool busy = false;
  String? failure;
  bool showEarlierMessages = false;
  String sessionId = '';

  AgentTrace? trace;
  String? suggestion;
  late String view = widget.controller.perspective;
  Future<void> applyAction() async {
    if (busy || proposal == null) return;
    final c = widget.controller, data = proposal!.extra;
    try {
      if (data['tool'] == 'propose_diary_draft') {
        final before = c.undoId;
        await confirm();
        if (mounted && before != c.undoId) {
          final records = await c.records('journal');
          final record = records
              .where(
                (e) => e['payload']['content'].toString().endsWith(
                  data['content_markdown'],
                ),
              )
              .firstOrNull;
          if (mounted && record != null) {
            await _openJournalEditor(context, c, record: record);
          }
        }
        return;
      }
      if (data['tool'] == 'propose_micro_step') {
        if (c.ignite == null) throw StateError('请先打开今日页');
        c.ignite!(data['first_step_action'].toString());
        c.navigate?.call(0);
        c.incomingProposal = null;
        Navigator.pop(context);
        return;
      }
      final row = (await c.records('preferences')).firstOrNull;
      final pref = Map<String, dynamic>.from(row?['payload'] ?? {});
      pref['assistantMemories'] = [
        ...?pref['assistantMemories'] as List?,
        data['suggested_value'],
      ];
      await c.upsert(
        'preferences',
        pref,
        syncId: row?['syncId'] ?? 'phone-preferences',
      );
      c.incomingProposal = null;
      if (mounted) setState(() => proposal = null);
    } catch (e) {
      if (mounted) _snack(context, '$e');
    }
  }

  void prepareInboxText(String text) {
    input.text =
        '请把下面这条收集箱记录整理成适合的日程、训练、饮食、复习或手账。信息足够时生成待确认的创建或记录操作卡；缺少重要信息时先问我。只根据文字判断，不要假设你看到了附带照片：\n$text';
    input.selection = TextSelection.collapsed(offset: input.text.length);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scrollController.hasClients) return;
      scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<List<AssistantConversation>> _conversations({
    bool refresh = false,
  }) async {
    if (refresh &&
        kIsWeb &&
        widget.controller.connection == MobileConnectionState.online) {
      await widget.controller.sync();
      if (widget.controller.connection != MobileConnectionState.online) {
        throw StateError(widget.controller.error ?? '聊天记录同步失败，请稍后重试');
      }
    }
    final records = await widget.controller.records('chat');
    return groupAssistantConversations(
      records.map((record) {
        final payload = _payload(record);
        return AssistantConversationEntry(
          role: payload['role']?.toString() ?? '',
          content: payload['content']?.toString() ?? '',
          createdAt:
              DateTime.tryParse('${payload['createdAt']}')?.toLocal() ??
              DateTime(1970),
          sessionId: payload['sessionId']?.toString() ?? '',
          isPinned: payload['isPinned'] == true,
          syncId: record['syncId']?.toString(),
        );
      }),
    );
  }

  Future<void> _openConversation(String id) async {
    if (busy || proposal?.actions.isNotEmpty == true) {
      throw StateError('请先处理当前待确认的操作');
    }
    final matches = (await _conversations()).where((item) => item.id == id);
    if (matches.isEmpty || !mounted || busy) return;
    setState(() {
      widget.controller.pendingChat = null;
      failure = null;
      input.clear();
      sessionId = id;
      proposal = null;
      trace = null;
      widget.controller.incomingProposal = null;
      showEarlierMessages = false;
      messages
        ..clear()
        ..addAll(
          matches.first.messages.map(
            (entry) => (user: entry.role == 'user', text: entry.content),
          ),
        );
    });
    _scrollToBottom();
  }

  Future<void> _pinConversation(String id, bool pinned) async {
    final matches = (await _conversations()).where((item) => item.id == id);
    if (matches.isEmpty) return;
    final marker = matches.first.entries
        .where((entry) => entry.role == 'session')
        .firstOrNull;
    await widget.controller.upsert('chat', {
      'role': 'session',
      'content': marker?.content ?? '',
      'sessionId': id,
      'isPinned': pinned,
      'scheduleIds': <int>[],
      'createdAt': (marker?.createdAt ?? DateTime.now())
          .toUtc()
          .toIso8601String(),
    }, syncId: marker?.syncId);
  }

  Future<void> _deleteConversation(String id) async {
    if (sessionId == id && (busy || proposal != null)) {
      throw StateError('请先处理当前待确认的操作');
    }
    final matches = (await _conversations()).where((item) => item.id == id);
    if (matches.isEmpty) return;
    for (final entry in matches.first.entries) {
      if (entry.syncId != null) {
        await widget.controller.delete('chat', entry.syncId!);
      }
    }
    if (sessionId == id && mounted) {
      setState(() {
        widget.controller.pendingChat = null;
        failure = null;
        input.clear();
        sessionId = newAssistantConversationId();
        messages.clear();
        showEarlierMessages = false;
      });
    }
  }

  Future<void> _startNewConversation() async {
    if (busy || proposal?.actions.isNotEmpty == true) {
      _snack(context, '请先处理当前待确认的操作');
      return;
    }
    final id = newAssistantConversationId();
    await widget.controller.upsert('chat', {
      'role': 'session',
      'content': '',
      'sessionId': id,
      'isPinned': false,
      'scheduleIds': <int>[],
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    if (!mounted) return;
    setState(() {
      sessionId = id;
      proposal = null;
      trace = null;
      widget.controller.incomingProposal = null;
      widget.controller.pendingChat = null;
      failure = null;
      input.clear();
      messages.clear();
      showEarlierMessages = false;
    });
  }

  void _showHistory() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => AssistantConversationSheet(
      load: () => _conversations(refresh: true),
      open: _openConversation,
      pin: _pinConversation,
      delete: _deleteConversation,
      activeId: sessionId,
    ),
  );

  bool _canSelectAction(Map<String, dynamic> action) {
    final data = action['data'];
    if (data is! Map) return true;

    return !(data['warning']?.toString().startsWith('暂时无法执行：') ?? false);
  }

  Set<int> _defaultSelection(MobileAgentProposal value) => {
    for (var i = 0; i < value.actions.length; i++)
      if (_canSelectAction(value.actions[i]) &&
          value.actions[i]['data']?['warning'] == null)
        i,
  };

  @override
  void initState() {
    super.initState();
    widget.controller.suggestion().then((v) {
      if (mounted) setState(() => suggestion = v);
    });
    final pending = widget.controller.pendingChat;
    trace = pending?.trace;
    if (pending != null) {
      sessionId = pending.session;
      busy = true;
    }
    proposal = widget.controller.incomingProposal;
    if (proposal != null) {
      selected = _defaultSelection(proposal!);
    }
    unawaited(
      _loadHistory().then((_) {
        if (!mounted) return;
        if (pending != null) {
          if (pending.completed &&
              pending.error == null &&
              messages.length >= 2 &&
              !messages.last.user &&
              messages.last.text == pending.reply &&
              messages[messages.length - 2].text == pending.text) {
            widget.controller.pendingChat = null;
            setState(() {
              busy = false;
              proposal = widget.controller.incomingProposal;
              if (proposal != null) selected = _defaultSelection(proposal!);
            });
            return;
          }
          unawaited(_follow(pending));
          return;
        }
        if (widget.inbox != null) prepareInboxText(widget.inbox!);
        if (widget.prompt != null) ask(widget.prompt!);
      }),
    );
  }

  Future<void> _loadHistory() async {
    List<AssistantConversation> conversations;
    try {
      conversations = await _conversations();
    } catch (error) {
      if (mounted) _snack(context, '聊天记录读取失败：$error');
      return;
    }
    if (!mounted ||
        messages.isNotEmpty ||
        (sessionId.isNotEmpty && widget.controller.pendingChat == null)) {
      return;
    }
    final incomingId =
        widget.controller.pendingChat?.session ?? proposal?.sessionId ?? '';
    final matched = conversations
        .where(
          (item) => item.id == (incomingId.isNotEmpty ? incomingId : sessionId),
        )
        .firstOrNull;
    final selected =
        matched ??
        (incomingId.isNotEmpty || conversations.isEmpty
            ? null
            : conversations.reduce(
                (a, b) => a.updatedAt.isAfter(b.updatedAt) ? a : b,
              ));
    final restored =
        selected?.messages
            .map((entry) => (user: entry.role == 'user', text: entry.content))
            .toList() ??
        <({bool user, String text})>[];
    final incoming = proposal?.reply.trim();
    if (incoming != null &&
        incoming.isNotEmpty &&
        !restored.any((message) => message.text == incoming)) {
      restored.add((user: false, text: incoming));
    }
    setState(() {
      sessionId =
          selected?.id ??
          (incomingId.isNotEmpty ? incomingId : newAssistantConversationId());
      messages.addAll(restored);
    });
    _scrollToBottom();
  }

  @override
  void dispose() {
    input.dispose();
    scrollController.dispose();
    super.dispose();
  }

  void ask(String value) {
    if (busy) return;
    if (!widget.controller.canUseAI) {
      if (kIsWeb) {
        _snack(context, widget.controller.aiHint);
      } else {
        showPhoneAI(context, widget.controller).then((saved) {
          if (mounted && saved) {
            setState(() {});
            if (value.isNotEmpty && widget.controller.canUseAI) ask(value);
          }
        });
      }
      return;
    }
    if (value.isEmpty) return;
    input.text = value;
    send();
  }

  Future<void> adjust(int index, {bool end = false}) async {
    final item = proposal!.actions[index];
    if (proposal!.id.startsWith('phone-')) {
      final d = item['data'];
      final start = DateTime.parse(d['start']).toLocal(),
          mins = d['durationMinutes'] as int;
      final original = end ? start.add(Duration(minutes: mins)) : start;
      final day = await showDatePicker(
        context: context,
        initialDate: original,
        firstDate: DateTime(1900),
        lastDate: DateTime(2200),
      );
      if (day == null || !mounted) return;
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(original),
      );
      if (time == null || !mounted || proposal == null) return;
      final value = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      );
      try {
        widget.controller.editTime(
          proposal!.id,
          index,
          end ? start : value,
          end ? value.difference(start).inMinutes : mins,
        );
        setState(() {});
      } catch (e) {
        _snack(context, '$e');
      }
      return;
    }
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (t == null || !mounted || proposal == null) return;
    ask(
      '请把上一份方案中「${proposal!.actions[index]['title']}」的开始时间改为 ${t.format(context)}，保留其他安排和原时长，重新生成完整待确认卡。',
    );
  }

  Future<void> send({String? retry}) async {
    final text = retry ?? input.text.trim();
    if (text.isEmpty || busy) return;
    if (widget.controller.pendingChat?.completed == false) return;
    if (!widget.controller.canUseAI) {
      ask('');
      return;
    }
    if (sessionId.isEmpty) sessionId = newAssistantConversationId();
    if (retry == null) {
      input.clear();
      if (failure != null && messages.isNotEmpty && messages.last.user) {
        messages.removeLast();
      }
    }
    final c = widget.controller;
    final request = c.startChat(text, sessionId, view: view);
    trace = request.trace;
    await _follow(request);
  }

  Future<void> _follow(PendingChat request) async {
    sessionId = request.session;
    setState(() {
      busy = true;
      failure = null;
      if (messages.isEmpty ||
          !messages.last.user ||
          messages.last.text != request.text) {
        messages.add((user: true, text: request.text));
      }
    });
    _scrollToBottom();
    final value = await request.result;
    if (!mounted || ModalRoute.of(context)?.isActive == false) return;
    if (value != null && identical(widget.controller.pendingChat, request)) {
      widget.controller.pendingChat = null;
    }
    setState(() {
      busy = false;
      if (value == null) {
        failure = request.error ?? '未收到回复，请重试';
      } else {
        proposal = widget.controller.incomingProposal;
        selected = _defaultSelection(value);
        messages.add((user: false, text: value.reply));
      }
    });
    _scrollToBottom();
  }

  Future<void> confirm() async {
    final value = proposal;
    if (value == null || busy) return;
    setState(() => busy = true);
    try {
      await widget.controller.confirmProposal(value.id, selected);
      widget.controller.incomingProposal = null;
      if (!mounted) return;
      setState(() {
        messages.add((user: false, text: '已保存 ${selected.length} 项操作。'));
        proposal = null;
      });
      _scrollToBottom();
    } catch (error) {
      if (mounted) _snack(context, '$error');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final compact = MediaQuery.sizeOf(context).height - keyboard < 420;
    final hiddenCount = showEarlierMessages
        ? 0
        : (messages.length - 12).clamp(0, messages.length);
    final entries = <Widget>[
      if (hiddenCount > 0)
        Center(
          child: TextButton(
            onPressed: () => setState(() => showEarlierMessages = true),
            child: Text('查看较早的 $hiddenCount 条消息'),
          ),
        ),
      for (final message in messages.skip(hiddenCount))
        _ChatBubble(user: message.user, text: message.text),
      if (trace != null) TraceView(trace!),
      if (widget.controller.undoId != null && !busy)
        TextButton(
          onPressed: () async {
            try {
              await widget.controller.undoAI(widget.controller.undoId!);
              if (mounted) {
                setState(() => messages.add((user: false, text: '已撤销本次变更')));
              }
            } catch (e) {
              if (context.mounted) _snack(context, '$e');
            }
          },
          child: const Text('已生效 · 撤销本次变更'),
        ),
      if (proposal != null && !busy && failure == null)
        ActionPreview(proposal!.extra, ask, applyAction),
      if (proposal != null &&
          proposal!.extra['tool'] != 'propose_diary_draft' &&
          proposal!.actions.isNotEmpty &&
          failure == null &&
          !busy)
        Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('请确认这些安排', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              for (var i = 0; i < proposal!.actions.length; i++)
                CalendarEventBlock(
                  color: _types.values.elementAt(i % 5).$2,
                  child: ThingsTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    contentPadding: EdgeInsets.zero,
                    value: selected.contains(i),
                    title: Text(
                      proposal!.actions[i]['title']?.toString() ?? '操作',
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (proposal!.actions[i]['before'] != null)
                          Text(
                            DateFormat('M/d HH:mm').format(
                              DateTime.parse(proposal!.actions[i]['before'])
                                  .toLocal(),
                            ),
                            style: const TextStyle(
                              decoration: TextDecoration.lineThrough,
                            ),
                          ),
                        if (proposal!.id.startsWith('phone-') &&
                            proposal!.actions[i]['type'] == 'schedule')
                          Text(
                            proposal!.actions[i]['before'] == null
                                ? '新增'
                                : sameDay(
                                    DateTime.parse(
                                      proposal!.actions[i]['data']['start'],
                                    ).toLocal(),
                                    DateTime.now().add(const Duration(days: 1)),
                                  )
                                ? '→ 顺延至明日'
                                : '→ 修改',
                            style: TextStyle(
                              color: proposal!.actions[i]['before'] == null
                                  ? Colors.green
                                  : Colors.orange,
                            ),
                          ),
                        Text(proposal!.actions[i]['summary']?.toString() ?? ''),
                        if ('${proposal!.actions[i]['type']} ${proposal!.actions[i]['data']}'
                                .toLowerCase()
                                .contains('schedule') ||
                            '${proposal!.actions[i]['data']}'.contains('start'))
                          TextButton(
                            onPressed: busy ? null : () => adjust(i),
                            child: const Text('调整开始'),
                          ),
                        if (proposal!.id.startsWith('phone-') &&
                            proposal!.actions[i]['type'] == 'schedule')
                          TextButton(
                            onPressed: () => adjust(i, end: true),
                            child: const Text('调整结束'),
                          ),
                        if (proposal!.actions[i]['data'] is Map &&
                            (proposal!.actions[i]['data'] as Map)['warning'] !=
                                null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              (proposal!.actions[i]['data'] as Map)['warning']
                                  .toString(),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                    onChanged: !busy && _canSelectAction(proposal!.actions[i])
                        ? (value) => setState(
                            () => value == true
                                ? selected.add(i)
                                : selected.remove(i),
                          )
                        : null,
                  ),
                ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            widget.controller.incomingProposal = null;
                            proposal = null;
                          }),
                    child: const Text('暂不执行'),
                  ),
                  FilledButton(
                    onPressed: selected.isEmpty || busy ? null : confirm,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(double.infinity, 44),
                    ),
                    child: Text(
                      proposal!.actions.any(
                            (e) => e['before'] != null || e['type'] == 'delete',
                          )
                          ? '一键应用变更'
                          : proposal!.actions.every(
                              (a) => '${a['type']} ${a['data']}'
                                  .toLowerCase()
                                  .contains('schedule'),
                            )
                          ? '确认写入 ${selected.length} 项日程'
                          : '确认写入 · ${selected.length} 项',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

      if (proposal != null && !busy)
        Wrap(
          children: [
            TextButton(
              onPressed: () {
                input.text = '请把上一份方案调整为';
              },
              child: const Text('继续和 Coco 聊这个方案'),
            ),
            if (proposal!.actions.isEmpty ||
                proposal!.extra['tool'] == 'propose_diary_draft')
              TextButton(
                onPressed: () => setState(() {
                  widget.controller.incomingProposal = null;
                  proposal = null;
                }),
                child: const Text('放弃'),
              ),
          ],
        ),
      if (failure != null)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.errorContainer.withValues(alpha: .35),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(failure!, style: TextStyle(color: c.onSurface)),
              Wrap(
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.refresh),
                    label: const Text('重新发送'),
                    onPressed: () => send(retry: messages.last.text),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        widget.controller.pendingChat = null;
                        input.text = messages.removeLast().text;
                        failure = null;
                      });
                    },
                    child: const Text('编辑问题'),
                  ),
                ],
              ),
            ],
          ),
        ),
      if (busy && trace == null)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(
            children: [
              const SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 12),
              Text(
                widget.controller.pendingChat != null ? 'Coco 正在思考…' : '正在保存…',
                style: TextStyle(color: c.onSurfaceVariant),
              ),
            ],
          ),
        ),
    ];
    return Scaffold(
      key: const ValueKey('coco-conversation'),
      resizeToAvoidBottomInset: true,
      backgroundColor: c.plainCanvas,
      appBar: AppBar(
        backgroundColor: c.plainCanvas,
        automaticallyImplyLeading: false,
        centerTitle: false,
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.maybePop(context),
        ),
        leadingWidth: 44,
        titleSpacing: 0,
        toolbarHeight: 48,
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CocoPortrait(size: 30),
              SizedBox(width: 8),
              Text(
                'Coco',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        shape: Border(bottom: BorderSide(color: c.structure)),
        actions: [
          IconButton(
            tooltip: '历史对话',
            onPressed: busy ? null : _showHistory,
            icon: const Icon(Icons.history_rounded),
          ),
          IconButton(
            tooltip: '新对话',
            onPressed: busy ? null : _startNewConversation,
            icon: const Icon(Icons.edit_square, size: 19),
          ),
          PopupMenuButton<String>(
            tooltip: '更多操作',
            icon: const Icon(Icons.more_horiz),
            onSelected: (action) async {
              FocusScope.of(context).unfocus();
              if (action == 'quick') {
                await _capture(context, widget.controller, quick: true);
              }
              if (action == 'scan' && context.mounted) {
                await Navigator.push(
                  context,
                  CupertinoPageRoute(
                    builder: (_) =>
                        TimetableImportPage(controller: widget.controller),
                  ),
                );
              }
              if (action == 'key' && context.mounted) {
                await showPhoneAI(context, widget.controller);
                if (mounted) setState(() {});
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'quick', child: Text('快速记录')),
              PopupMenuItem(value: 'scan', child: Text('识别课程表')),
              if (!kIsWeb) PopupMenuItem(value: 'key', child: Text('AI 设置')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Column(
              children: [
                Expanded(
                  child: entries.isEmpty
                      ? Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (!compact) const CocoPortrait(size: 76),
                                const SizedBox(height: 16),
                                Text(
                                  '今天想安排什么？',
                                  style: TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w700,
                                    color: c.onSurface,
                                  ),
                                ),
                                if (!widget.controller.canUseAI && !kIsWeb)
                                  TextButton(
                                    onPressed: () => ask(''),
                                    child: const Text('配置 DeepSeek'),
                                  ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: scrollController,
                          reverse: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                          itemCount: entries.length,
                          itemBuilder: (_, i) =>
                              entries[entries.length - i - 1],
                        ),
                ),
                if (!compact)
                  SizedBox(
                    height: 48,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        if (view.isNotEmpty)
                          InputChip(
                            label: Text(view),
                            onDeleted: () => setState(() => view = ''),
                          ),
                        if (suggestion != null && !busy)
                          ValueListenableBuilder(
                            valueListenable: input,
                            builder: (_, value, _) => value.text.isEmpty
                                ? ActionChip(
                                    label: Text(suggestion!),
                                    onPressed: () => ask(suggestion!),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        for (final t in ['从现在起重排', '帮我排今晚', '拆解第一步', '合成今日日记'])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              label: Text(t),
                              onPressed: () =>
                                  ask(t == '从现在起重排' ? _reschedule : t),
                            ),
                          ),
                      ],
                    ),
                  ),
                Container(
                  margin: EdgeInsets.fromLTRB(12, 4, 12, compact ? 2 : 10),
                  padding: const EdgeInsets.only(left: 12, right: 3),
                  decoration: BoxDecoration(
                    color: c.paperCanvas,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: c.frame),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('chat-input'),
                          controller: input,
                          readOnly: !widget.controller.canUseAI,
                          onTap: widget.controller.canUseAI
                              ? null
                              : () => ask(''),
                          maxLines: compact ? 1 : 5,
                          minLines: 1,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.newline,
                          style: const TextStyle(fontSize: 16, height: 1.4),
                          decoration:
                              InputDecoration.collapsed(
                                hintText: widget.controller.canUseAI
                                    ? '发消息给 Coco'
                                    : kIsWeb
                                    ? widget.controller.aiHint
                                    : '点此配置 DeepSeek',
                                hintMaxLines: 1,
                              ).copyWith(
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 11,
                                ),
                              ),
                        ),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: input,
                        builder: (_, v, child) => IconButton(
                          tooltip: '发送',
                          onPressed: busy || v.text.trim().isEmpty
                              ? null
                              : send,
                          icon: Icon(
                            Icons.arrow_circle_up_rounded,
                            size: 32,
                            color: !busy && v.text.trim().isNotEmpty
                                ? c.primary
                                : c.outlineVariant,
                          ),
                        ),
                      ),
                    ],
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

class _FitnessTab extends StatefulWidget {
  const _FitnessTab({required this.controller});
  final MobileSyncController controller;

  @override
  State<_FitnessTab> createState() => _FitnessTabState();
}

class _FitnessTabState extends State<_FitnessTab> {
  int section = 0;

  @override
  Widget build(BuildContext context) => _RecordsBuilder(
    controller: widget.controller,
    entities: const ['workout', 'workoutPlan', 'diet', 'preferences'],
    builder: (context, data) {
      final entity = ['workout', 'workoutPlan', 'diet'][section];
      final records = data[entity]!;
      return Scaffold(
        body: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: _PageHeading(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                title: '健康',
                subtitle:
                    '${data['workout']!.length} 次训练  ·  ${data['workoutPlan']!.length} 份计划',
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _TextTabs(
                labels: const ['训练', '计划', '饮食'],
                selected: section,
                onChanged: (value) => setState(() => section = value),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: widget.controller.sync,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (section == 2)
                      SliverToBoxAdapter(
                        child: _NutritionSummary(
                          diet: records,
                          preferences: data['preferences']!,
                        ),
                      ),
                    if (records.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _EmptyCard(
                          icon: section == 2
                              ? Icons.restaurant_rounded
                              : Icons.fitness_center_rounded,
                          text: '还没有记录',
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
                        sliver: SliverList.builder(
                          itemCount: records.length,
                          itemBuilder: (_, i) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: _FitnessRecordTile(
                              controller: widget.controller,
                              entity: entity,
                              record: records[i],
                              onDelete: () => widget.controller.delete(
                                entity,
                                records[i]['syncId'].toString(),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        floatingActionButton: Padding(
          padding: EdgeInsets.only(
            bottom: 80 + MediaQuery.paddingOf(context).bottom,
          ),
          child: FloatingActionButton(
            onPressed: () => switch (section) {
              0 => _addWorkout(context, widget.controller),
              1 => _addPlan(context, widget.controller),
              _ => _addDiet(context, widget.controller),
            },
            tooltip: section == 2
                ? '记录饮食'
                : section == 1
                ? '新建计划'
                : '记录训练',
            child: Icon(
              section == 2 ? Icons.add_a_photo_rounded : Icons.add_rounded,
            ),
          ),
        ),
      );
    },
  );
}

class _JournalTab extends StatefulWidget {
  const _JournalTab({required this.controller});
  final MobileSyncController controller;

  @override
  State<_JournalTab> createState() => _JournalTabState();
}

class _JournalTabState extends State<_JournalTab> {
  int filter = 0;
  @override
  Widget build(BuildContext context) => _RecordsBuilder(
    controller: widget.controller,
    entities: const ['journal', 'schedule'],
    builder: (context, data) {
      final controller = widget.controller;
      final records =
          data['journal']!
              .where((r) => (_payload(r)['type'] == 'weekly') == (filter == 1))
              .toList()
            ..sort(
              (a, b) =>
                  '${_payload(b)['date']}'.compareTo('${_payload(a)['date']}'),
            );
      return RefreshIndicator(
        onRefresh: controller.sync,
        child: CustomScrollView(
          slivers: [
            MobileTitle(
              filter == 0 ? '日记' : '周报',
              actions: [
                CupertinoSlidingSegmentedControl<int>(
                  groupValue: filter,
                  children: const {0: Text('日记'), 1: Text('周报')},
                  onValueChanged: (v) => setState(() => filter = v ?? 0),
                ),
                IconButton(
                  tooltip: '新建日记',
                  onPressed: () => _openJournalEditor(
                    context,
                    controller,
                    weekly: filter == 1,
                  ),
                  icon: const Icon(Icons.edit_square),
                ),
              ],
            ),
            if (filter == 1)
              SliverToBoxAdapter(child: _Review(data['schedule']!, controller)),
            if (records.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: Text('还没有记录')),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                16,
                0,
                16,
                112 + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: SliverList.builder(
                itemCount: records.length,
                itemBuilder: (_, i) => _JournalCover(
                  controller: controller,
                  record: records[i],
                  onTap: () => _openJournalEditor(
                    context,
                    controller,
                    record: records[i],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Review extends StatefulWidget {
  const _Review(this.records, this.controller);
  final List<Map<String, dynamic>> records;
  final MobileSyncController controller;
  @override
  State<_Review> createState() => _ReviewState();
}

class _ReviewState extends State<_Review> {
  String? report;
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final now = DateTime.now(), today = dayStart(DateTime.now());
    final monday = today.subtract(Duration(days: today.weekday - 1));
    final week = [
      for (int d = 0; d < now.weekday; d++)
        ...occurrencesForDay(widget.records, monday.add(Duration(days: d))),
    ];
    final done = week.where((e) => e.isDone).length;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(14),
        boxShadow: c.paperShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '本周完成 $done / ${week.length} 项',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (_, box) => SizedBox(
              height: 119,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                reverse: true,
                itemExtent: box.maxWidth / 12,
                itemCount: 52,
                itemBuilder: (_, w) => Column(
                  children: [
                    for (var d = 0; d < 7; d++)
                      Builder(
                        builder: (_) {
                          final date = monday.subtract(
                            Duration(days: 7 * w - d),
                          );
                          final count = occurrencesForDay(
                            widget.records,
                            date,
                          ).where((e) => e.isDone).length;
                          return Tooltip(
                            message:
                                '${DateFormat('M月d日').format(date)} · 完成 $count 项',
                            child: Container(
                              width: 13,
                              height: 13,
                              margin: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                color: count == 0
                                    ? c.structure
                                    : const Color(0xff399887).withValues(
                                        alpha: (.18 + count * .19).clamp(
                                          .0,
                                          1.0,
                                        ),
                                      ),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (report != null) SelectableText(report!),
          TextButton.icon(
            icon: const Icon(Icons.auto_awesome_outlined),
            label: Text(busy ? '正在复盘…' : '生成本周洞察'),
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      final value = await widget.controller.askCoco(
                        '只提供200字以内本周行为复盘，分析高效时段并给下周建议，不创建操作。本周完成 $done/${week.length}，各项时间与状态 ${week.map((e) => "${e.start} ${e.isDone}").join('、')}',
                        sessionId: newAssistantConversationId(),
                        writing: true,
                      );
                      if (mounted) setState(() => report = value.reply);
                    } catch (e) {
                      if (context.mounted) _snack(context, '$e');
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
          ),
        ],
      ),
    );
  }
}

class _RecordsBuilder extends StatefulWidget {
  const _RecordsBuilder({
    required this.controller,
    required this.entities,
    required this.builder,
  });
  final MobileSyncController controller;
  final List<String> entities;
  final Widget Function(BuildContext, Map<String, List<Map<String, dynamic>>>)
  builder;

  @override
  State<_RecordsBuilder> createState() => _RecordsBuilderState();
}

class _RecordsBuilderState extends State<_RecordsBuilder> {
  late Future<Map<String, List<Map<String, dynamic>>>> future;

  @override
  void initState() {
    super.initState();
    future = load();
    widget.controller.addListener(refresh);
  }

  @override
  void didUpdateWidget(covariant _RecordsBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(refresh);
      widget.controller.addListener(refresh);
      future = load();
    }
  }

  void refresh() {
    if (!mounted) return;
    final updated = load();
    setState(() {
      future = updated;
    });
  }

  Future<Map<String, List<Map<String, dynamic>>>> load() async {
    final controller = widget.controller;
    return Map.fromEntries(
      await Future.wait(
        widget.entities.map(
          (entity) async => MapEntry(entity, await controller.records(entity)),
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.controller.removeListener(refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FutureBuilder<Map<String, List<Map<String, dynamic>>>>(
        future: future,
        builder: (context, snapshot) => snapshot.hasError
            ? Center(
                child: TextButton.icon(
                  onPressed: refresh,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('读取失败，点击重试'),
                ),
              )
            : snapshot.hasData
            ? widget.builder(context, snapshot.data!)
            : const Center(child: CircularProgressIndicator()),
      );
}

class _ScheduleTile extends StatelessWidget {
  const _ScheduleTile({
    required this.controller,
    this.record,
    this.occurrence,
    this.editable = false,
    this.showDate = false,
  }) : assert(record != null || occurrence != null);
  final MobileSyncController controller;
  final Map<String, dynamic>? record;
  final MobileScheduleOccurrence? occurrence;
  final bool editable;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final source = occurrence?.record ?? record!;
    final p = _payload(source);
    final done = occurrence?.isDone ?? p['isDone'] == true;
    final start =
        occurrence?.start ?? DateTime.tryParse('${p['start']}')?.toLocal();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: CalendarEventBlock(
        color: done
            ? Theme.of(context).colorScheme.outline
            : Theme.of(context).colorScheme.primary,
        child: ListTile(
          contentPadding: const EdgeInsets.fromLTRB(4, 4, 0, 4),
          onTap: editable
              ? () => _editSchedule(
                  context,
                  controller,
                  record: source,
                  isRecurringOccurrence: occurrence?.isRecurring == true,
                )
              : null,
          leading: SizedBox(
            width: 44,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    start == null ? '--:--' : DateFormat('HH:mm').format(start),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  if (showDate)
                    Text(
                      start == null ? '' : '${start.month}/${start.day}',
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          title: Text(
            p['title']?.toString() ?? '日程',
            style: TextStyle(
              decoration: done ? TextDecoration.lineThrough : null,
            ),
          ),
          subtitle: Text(
            '${p['durationMinutes'] ?? 60} 分钟${occurrence?.isRecurring == true ? ' · 重复' : ''}${(p['location'] ?? '').toString().isEmpty ? '' : ' · ${p['location']}'}',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ThingsCheckbox(
                value: done,

                onChanged: (_) => controller.upsert(
                  'schedule',
                  occurrence == null
                      ? {...p, 'isDone': !done}
                      : toggleOccurrencePayload(occurrence!),
                  syncId: source['syncId'].toString(),
                ),
              ),
              if (editable && occurrence?.isRecurring != true)
                PopupMenuButton<String>(
                  tooltip: '更多操作',
                  icon: const Icon(Icons.more_horiz_rounded, size: 20),
                  onSelected: (value) {
                    if (value == 'tomorrow') {
                      _moveScheduleToTomorrow(context, controller, source);
                    } else if (value == 'edit') {
                      _editSchedule(context, controller, record: source);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'tomorrow', child: Text('移到明天')),
                    PopupMenuItem(value: 'edit', child: Text('编辑详情')),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FitnessRecordTile extends StatelessWidget {
  const _FitnessRecordTile({
    required this.controller,
    required this.entity,
    required this.record,
    required this.onDelete,
  });
  final MobileSyncController controller;
  final String entity;
  final Map<String, dynamic> record;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final p = _payload(record);
    final title = switch (entity) {
      'workout' => p['title']?.toString() ?? '训练',
      'workoutPlan' => p['title']?.toString() ?? '训练计划',
      _ => (p['foods'] as List? ?? const []).join('、'),
    };
    final sub = switch (entity) {
      'workout' =>
        '${_dateLabel(p['startedAt'])} · ${p['durationMinutes']} 分钟 · 强度 ${p['perceivedExertion']}/10',
      'workoutPlan' =>
        '${p['goal'] ?? ''} · 每周 ${(p['weekdays'] as List? ?? const []).length} 天',
      _ =>
        '${_dateLabel(p['recordedAt'], withTime: true)} · ${p['calories'] ?? 0} kcal',
    };
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: .7,
          ),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(vertical: 4),
        leading: entity == 'diet' && '${p['imageAsset']}'.length == 64
            ? _AssetThumb(
                controller: controller,
                hash: p['imageAsset'].toString(),
              )
            : Icon(
                entity == 'diet'
                    ? Icons.restaurant_rounded
                    : Icons.fitness_center_rounded,
              ),
        title: Text(title.isEmpty ? '饮食记录' : title),
        subtitle: Text(sub),
        trailing: IconButton(
          onPressed: onDelete,
          icon: const Icon(Icons.delete_outline_rounded),
        ),
      ),
    );
  }
}

class _AssetThumb extends StatelessWidget {
  const _AssetThumb({required this.controller, required this.hash});

  final MobileSyncController controller;
  final String hash;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: SizedBox.square(
      dimension: 56,
      child: FutureBuilder<Uint8List?>(
        future: controller.asset(hash),
        builder: (context, snapshot) {
          final bytes = snapshot.data;
          if (bytes != null) {
            return Image.memory(
              bytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
            );
          }
          return ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Icon(
              controller.connection == MobileConnectionState.online
                  ? Icons.image_outlined
                  : Icons.cloud_off_rounded,
              size: 20,
            ),
          );
        },
      ),
    ),
  );
}

class _NutritionSummary extends StatelessWidget {
  const _NutritionSummary({required this.diet, required this.preferences});
  final List<Map<String, dynamic>> diet;
  final List<Map<String, dynamic>> preferences;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = diet.where((item) {
      final d = DateTime.tryParse('${_payload(item)['recordedAt']}')?.toLocal();
      return d != null &&
          d.year == now.year &&
          d.month == now.month &&
          d.day == now.day;
    });
    final calories = today.fold<int>(
      0,
      (sum, item) => sum + _int(_payload(item)['calories']),
    );
    final protein = today.fold<double>(
      0,
      (sum, item) => sum + _double(_payload(item)['proteinGrams']),
    );
    final p = preferences.isEmpty
        ? <String, dynamic>{}
        : _payload(preferences.first);
    final calorieTarget = _int(p['dailyCaloriesTarget'], 2000);
    final proteinTarget = _double(p['dailyProteinTarget'], 100);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        ),
        child: Column(
          children: [
            _Progress(
              label: '热量',
              value: '$calories / $calorieTarget kcal',
              progress: calorieTarget == 0 ? 0 : calories / calorieTarget,
            ),
            const SizedBox(height: 16),
            _Progress(
              label: '蛋白质',
              value:
                  '${protein.toStringAsFixed(0)} / ${proteinTarget.toStringAsFixed(0)} g',
              progress: proteinTarget == 0 ? 0 : protein / proteinTarget,
            ),
          ],
        ),
      ),
    );
  }
}

class _ConnectionButton extends StatelessWidget {
  const _ConnectionButton({required this.controller, required this.onTap});
  final MobileSyncController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final online = controller.connection == MobileConnectionState.online;
    final syncing = controller.connection == MobileConnectionState.syncing;
    final label = syncing
        ? '同步中'
        : !online
        ? '离线'
        : controller.pending > 0
        ? '待同步'
        : '已同步';
    final color = online && controller.pending == 0
        ? const Color(0xFF548476)
        : scheme.onSurfaceVariant;
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        minimumSize: const Size(0, 40),
      ),
      child: StatusTag(label, color),
    );
  }
}

class _SyncSheet extends StatelessWidget {
  const _SyncSheet({required this.controller});
  final MobileSyncController controller;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) {
      final online = controller.connection == MobileConnectionState.online;
      final last = DateTime.tryParse(controller.lastSyncAt ?? '')?.toLocal();
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  controller.cloud.enabled
                      ? '私人云同步'
                      : online
                      ? '已连接到 Coco'
                      : '离线使用中',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '上次成功：${last == null ? '尚未同步' : DateFormat('M月d日 HH:mm').format(last)}',
                ),
                const SizedBox(height: 6),
                Text(
                  '状态：${controller.syncPhase}'
                  '${controller.activeSyncItem == null ? '' : ' · ${controller.activeSyncItem}'}',
                ),
                if (controller.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    controller.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                FutureBuilder<List<MobilePendingItem>>(
                  future: controller.pendingDiagnostics(),
                  builder: (context, snapshot) {
                    final items = snapshot.data ?? const <MobilePendingItem>[];
                    if (items.isEmpty) return const Text('本机没有待上传的记录或照片');
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '待上传 · ${items.length} 项',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        for (final item in items.take(8))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              item.kind == 'asset'
                                  ? Icons.image_outlined
                                  : Icons.edit_note_rounded,
                            ),
                            title: Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(item.detail),
                          ),
                        if (items.length > 8)
                          Text('另有 ${items.length - 8} 项待上传'),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                if (controller.cloud.enabled)
                  CloudPanel(controller.cloud, canCreate: true)
                else if (controller.localOnly)
                  FilledButton.icon(
                    onPressed: () {
                      Navigator.of(context).popUntil((route) => route.isFirst);
                      controller.forgetDevice();
                    },
                    icon: const Icon(Icons.link),
                    label: const Text('连接电脑'),
                  )
                else ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: controller.sync,
                      icon: const Icon(Icons.sync_rounded),
                      label: const Text('检查并重试同步'),
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final token = await controller.shortcutToken;
                        if (token == null || !context.mounted) return;
                        final config =
                            '{"server":"${controller.baseUrl}",'
                            '"authorization":"Bearer $token"}';
                        await Clipboard.setData(ClipboardData(text: config));
                        if (context.mounted) {
                          _snack(context, '快捷指令配置已复制，请像密码一样保管');
                        }
                      },
                      icon: const Icon(Icons.ios_share_rounded),
                      label: const Text('复制 iOS 快捷指令配置'),
                    ),
                  ),
                  TextButton(
                    onPressed:
                        controller.connection == MobileConnectionState.syncing
                        ? null
                        : () {
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst);
                            controller.forgetDevice();
                          },
                    child: const Text('仅清除本机配对信息（不会撤销电脑授权）'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _PairingPage extends StatefulWidget {
  const _PairingPage({required this.controller});
  final MobileSyncController controller;

  @override
  State<_PairingPage> createState() => _PairingPageState();
}

class _PairingPageState extends State<_PairingPage> {
  final code = TextEditingController();
  late final address = TextEditingController(text: widget.controller.baseUrl);
  String? validation;

  @override
  void dispose() {
    code.dispose();
    address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final busy = controller.pairing;
    final error = validation ?? controller.error;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: SizedBox(
              width: 390,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: CocoMascot(mood: MascotMood.greeting, size: 104),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    kIsWeb ? '等待与电脑配对' : '欢迎使用 Coco',
                    style: Theme.of(context).textTheme.headlineSmall,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    kIsWeb
                        ? '请在 Windows Coco 的“设置 → 手机同步”中点击“配对新设备”，再用 iPhone 相机扫描二维码。'
                        : '直连电脑时粘贴配对链接。使用坚果云和手机 AI 可直接进入本机使用。',
                    style: TextStyle(height: 1.55),
                  ),
                  const SizedBox(height: 20),
                  if (!kIsWeb) ...[
                    TextField(
                      controller: address,
                      enabled: !busy,
                      autocorrect: false,
                      enableSuggestions: false,
                      keyboardType: TextInputType.url,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'HTTPS 地址或配对链接',
                        prefixIcon: Icon(Icons.link_rounded),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: code,
                    enabled: !busy,
                    autocorrect: false,
                    enableSuggestions: false,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 8,
                    decoration: const InputDecoration(
                      labelText: kIsWeb ? '主屏幕配对码' : '配对码（完整链接可免填）',
                      prefixIcon: Icon(Icons.key_outlined),
                      counterText: '',
                    ),
                    onSubmitted: (_) => _pairCode(),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: busy ? null : _pairCode,
                    child: Text(busy ? '正在连接…' : '连接电脑'),
                  ),
                  if (kIsWeb &&
                      (controller.pendingPairingSecret?.length ?? 0) > 8)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => controller.pair(
                              controller.pendingPairingSecret!,
                            ),
                      child: const Text('重新尝试配对'),
                    ),
                  if (!kIsWeb)
                    TextButton(
                      onPressed: busy ? null : controller.useLocalMode,
                      child: const Text('先在本机使用'),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pairCode() async {
    final controller = widget.controller;
    setState(() => validation = null);
    try {
      if (kIsWeb) {
        final value = code.text.trim().toUpperCase();
        if (value.length != 8) throw const FormatException('请输入 8 位配对码');
        await controller.pair(value);
        return;
      }
      final pair = MobilePairing.parse(address.text, code.text);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('确认同步地址'),
          content: Text('${pair.origin}\n\n请核对电脑显示的地址。连接后会自动上传本机待同步的记录和照片。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('连接并同步'),
            ),
          ],
        ),
      );
      if (confirmed == true && mounted) {
        await controller.pair(pair.secret, origin: pair.origin);
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => validation = e.message);
    }
  }
}

class _PageHeading extends StatelessWidget {
  const _PageHeading({
    required this.title,
    required this.subtitle,
    this.padding = const EdgeInsets.fromLTRB(20, 20, 20, 20),
  });

  final String title;
  final String subtitle;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 29,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -.8,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.caption});

  final String title;
  final String caption;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -.3,
        ),
      ),
      const Spacer(),
      Text(
        caption,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.3,
          color: Theme.of(context).colorScheme.outline,
        ),
      ),
    ],
  );
}

class _TextTabs extends StatelessWidget {
  const _TextTabs({
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: Semantics(
              selected: i == selected,
              child: TextButton(
                onPressed: () => onChanged(i),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                  backgroundColor: i == selected
                      ? Theme.of(context).colorScheme.surface
                      : Colors.transparent,
                  foregroundColor: i == selected
                      ? Theme.of(context).colorScheme.onSurface
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: Text(
                  labels[i],
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: i == selected
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _JournalCover extends StatelessWidget {
  const _JournalCover({
    required this.controller,
    required this.record,
    required this.onTap,
  });

  final MobileSyncController controller;
  final Map<String, dynamic> record;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = _payload(record);
    final images = (p['imageAssets'] as List? ?? const []);
    final c = Theme.of(context).colorScheme;
    final date = DateTime.tryParse('${p['date']}')?.toLocal();
    final mood =
        const {
          'happy': Color(0xffeda942),
          'sad': Color(0xff6295d2),
          'anxious': Color(0xffd67386),
          'fulfilled': Color(0xff8a73be),
          'tired': Color(0xff989da8),
        }[p['mood']] ??
        const Color(0xff52a390);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Touch(
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(14),
            boxShadow: c.paperShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      date == null ? '' : DateFormat('yyyy年M月d日').format(date),
                      style: TextStyle(color: c.onSurfaceVariant, fontSize: 12),
                    ),
                  ),
                  CircleAvatar(radius: 5, backgroundColor: mood),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p['title']?.toString() ?? '无标题',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          p['content']?.toString() ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            height: 1.55,
                            color: c.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (images.isNotEmpty) ...[
                    const SizedBox(width: 12),
                    _AssetThumb(
                      controller: controller,
                      hash: images.first.toString(),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        onTap,
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress({
    required this.label,
    required this.value,
    required this.progress,
  });
  final String label;
  final String value;
  final double progress;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SizedBox(
        width: double.infinity,
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(value),
          ],
        ),
      ),
      const SizedBox(height: 6),
      LinearProgressIndicator(
        value: progress.clamp(0, 1),
        minHeight: 7,
        borderRadius: BorderRadius.circular(8),
      ),
    ],
  );
}

TextSpan _replyText(String reply) {
  final lines = reply.split('\n');
  return TextSpan(
    style: const TextStyle(height: 1.58),
    children: [
      for (final (i, line) in lines.indexed) ...[
        if (i != 0) const TextSpan(text: '\n'),
        TextSpan(
          style: line.startsWith('#')
              ? const TextStyle(fontWeight: FontWeight.bold, fontSize: 17)
              : null,
          children: [
            for (final token in RegExp(r'\*\*[^*]+\*\*|[^*]+|\*').allMatches(
              line
                  .replaceFirst(RegExp(r'^#{1,6} +'), '')
                  .replaceFirst(RegExp(r'^[-*] +'), '• '),
            ))
              if (token[0]!.startsWith('**'))
                TextSpan(
                  text: token[0]!.substring(2, token[0]!.length - 2),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                )
              else
                TextSpan(text: token[0]),
          ],
        ),
      ],
    ],
  );
}

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({required this.user, required this.text});
  final bool user;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: user
        ? Align(
            alignment: Alignment.centerRight,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 300),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primaryContainer,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(17),
                  topRight: Radius.circular(5),
                  bottomLeft: Radius.circular(17),
                  bottomRight: Radius.circular(17),
                ),
              ),
              child: SelectableText(
                text,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                  height: 1.5,
                ),
              ),
            ),
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: CocoPortrait(size: 24),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: SelectableText.rich(_replyText(text)),
                ),
              ),
            ],
          ),
  );
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      children: [
        Icon(icon, size: 34, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 8),
        Text(
          text,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

class _FatalError extends StatelessWidget {
  const _FatalError({required this.error});
  final String error;
  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Coco Mobile 启动失败\n$error', textAlign: TextAlign.center),
        ),
      ),
    ),
  );
}

Future<void> _editSchedule(
  BuildContext context,
  MobileSyncController controller, {
  DateTime? initialDay,
  Map<String, dynamic>? record,
  bool isRecurringOccurrence = false,
}) async {
  if (isRecurringOccurrence) {
    final editSeries = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('编辑重复日程'),
        content: const Text('修改时间或内容会作用于整个重复系列；完成勾选只影响当前这一次。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('编辑整个系列'),
          ),
        ],
      ),
    );
    if (editSeries != true || !context.mounted) return;
  }
  final old = record == null ? <String, dynamic>{} : _payload(record);
  final title = TextEditingController(text: old['title']?.toString());
  final duration = TextEditingController(
    text: '${old['durationMinutes'] ?? 60}',
  );
  final location = TextEditingController(text: old['location']?.toString());
  final now = DateTime.now();
  final suggested = now.add(const Duration(hours: 1));
  var start =
      DateTime.tryParse('${old['start']}')?.toLocal() ??
      (initialDay == null || sameDay(initialDay, suggested)
          ? suggested
          : DateTime(
              initialDay.year,
              initialDay.month,
              initialDay.day,
              sameDay(initialDay, now) ? 23 : 9,
              sameDay(initialDay, now) ? 59 : 0,
            ));
  var repeat = old['repeat']?.toString() ?? 'once';
  var reminder = old['reminder']?.toString() ?? 'atTime';
  final action = await showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setLocal) => AlertDialog(
        title: Text(record == null ? '添加日程' : '编辑日程'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: title,
                autofocus: true,
                decoration: const InputDecoration(labelText: '标题'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: location,
                decoration: const InputDecoration(labelText: '地点（可选）'),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('时间'),
                subtitle: Text(DateFormat('yyyy/M/d HH:mm').format(start)),
                onTap: () async {
                  final date = await showDatePicker(
                    context: context,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100),
                    initialDate: start,
                  );
                  if (date == null || !context.mounted) return;
                  final time = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay.fromDateTime(start),
                  );
                  if (time != null) {
                    setLocal(
                      () => start = DateTime(
                        date.year,
                        date.month,
                        date.day,
                        time.hour,
                        time.minute,
                      ),
                    );
                  }
                },
              ),
              TextField(
                controller: duration,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: '时长（分钟）'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: repeat,
                decoration: const InputDecoration(labelText: '重复'),
                items: const [
                  DropdownMenuItem(value: 'once', child: Text('不重复')),
                  DropdownMenuItem(value: 'daily', child: Text('每天')),
                  DropdownMenuItem(value: 'weekly', child: Text('每周')),
                ],
                onChanged: (value) => setLocal(() => repeat = value ?? 'once'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: reminder,
                decoration: const InputDecoration(labelText: '提醒'),
                items: const [
                  DropdownMenuItem(value: 'none', child: Text('不提醒')),
                  DropdownMenuItem(value: 'atTime', child: Text('准点提醒')),
                  DropdownMenuItem(
                    value: 'oneHourBefore',
                    child: Text('提前一小时'),
                  ),
                  DropdownMenuItem(value: 'oneDayBefore', child: Text('提前一天')),
                ],
                onChanged: (value) =>
                    setLocal(() => reminder = value ?? 'atTime'),
              ),
            ],
          ),
        ),
        actions: [
          if (record != null)
            TextButton(
              onPressed: () async {
                final series =
                    isRecurringOccurrence ||
                    (old['repeat'] ?? 'once') != 'once';
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: Text(series ? '删除整个重复系列？' : '删除这条日程？'),
                    content: Text(
                      series
                          ? '「${old['title']}」的所有重复安排都会一起删除。'
                          : '「${old['title']}」将从日程中移除。',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialog, false),
                        child: const Text('取消'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(dialog).colorScheme.error,
                        ),
                        onPressed: () => Navigator.pop(dialog, true),
                        child: Text(series ? '删除整个系列' : '确认删除'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) {
                  Navigator.pop(context, 'delete');
                }
              },
              child: const Text('删除'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: title,
            builder: (context, value, _) => FilledButton(
              onPressed: value.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, 'save'),
              child: const Text('保存'),
            ),
          ),
        ],
      ),
    ),
  );
  if (action == 'delete' && record != null) {
    return controller.delete('schedule', record['syncId'].toString());
  }
  if (action != 'save' || title.text.trim().isEmpty) return;
  await controller.upsert('schedule', {
    ...old,
    'title': title.text.trim(),
    'location': location.text.trim(),
    'start': start.toUtc().toIso8601String(),
    'durationMinutes': _int(duration.text, 60).clamp(5, 1440),
    'category': old['category'] ?? 'custom',
    'repeat': repeat,
    'reminder': reminder,
    'isDone': old['isDone'] ?? false,
  }, syncId: record?['syncId']?.toString());
}

Future<void> _moveScheduleToTomorrow(
  BuildContext context,
  MobileSyncController controller,
  Map<String, dynamic> record,
) async {
  final original = _payload(record);
  final start = DateTime.tryParse('${original['start']}')?.toLocal();
  if (start == null) return;
  final tomorrow = DateTime.now().add(const Duration(days: 1));
  final moved = DateTime(
    tomorrow.year,
    tomorrow.month,
    tomorrow.day,
    start.hour,
    start.minute,
  );
  final syncId = record['syncId'].toString();
  await controller.upsert('schedule', {
    ...original,
    'start': moved.toUtc().toIso8601String(),
    'isDone': false,
  }, syncId: syncId);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: const Text('已移到明天'),
      action: SnackBarAction(
        label: '撤销',
        onPressed: () =>
            controller.upsert('schedule', original, syncId: syncId),
      ),
    ),
  );
}

Future<void> _addWorkout(
  BuildContext context,
  MobileSyncController controller,
) async {
  final title = TextEditingController();
  final duration = TextEditingController(text: '45');
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('记录训练'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: title,
            autofocus: true,
            decoration: const InputDecoration(labelText: '训练名称'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: duration,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '时长（分钟）'),
          ),
        ],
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
  if (saved != true || title.text.trim().isEmpty) return;
  await controller.upsert('workout', {
    'title': title.text.trim(),
    'startedAt': DateTime.now().toUtc().toIso8601String(),
    'type': 'other',
    'durationMinutes': _int(duration.text, 45),
    'perceivedExertion': 5,
    'caloriesBurned': 0,
  });
}

Future<void> _addPlan(
  BuildContext context,
  MobileSyncController controller,
) async {
  final title = TextEditingController();
  final goal = TextEditingController();
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('新建训练计划'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: title,
            decoration: const InputDecoration(labelText: '名称'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: goal,
            decoration: const InputDecoration(labelText: '目标'),
          ),
        ],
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
  if (saved != true || title.text.trim().isEmpty) return;
  await controller.upsert('workoutPlan', {
    'title': title.text.trim(),
    'goal': goal.text.trim(),
    'weekdays': [1, 3, 5],
    'durationMinutes': 45,
    'details': '',
    'active': true,
    'createdAt': DateTime.now().toUtc().toIso8601String(),
  });
}

Future<bool> _addDiet(
  BuildContext context,
  MobileSyncController controller, {
  Uint8List? sourceBytes,
  DateTime? recordedAt,
}) async {
  final picked = sourceBytes == null
      ? await FilePicker.platform.pickFiles(
          type: FileType.image,
          withData: true,
        )
      : null;
  if (!context.mounted) return false;
  if (sourceBytes == null && picked == null) return false;
  final bytes = sourceBytes ?? picked!.files.single.bytes;
  if (bytes == null) {
    _snack(context, '无法读取照片');
    return false;
  }
  if (bytes.length > 15 * 1024 * 1024) {
    _snack(context, '照片不能超过 15 MB');
    return false;
  }
  Map<String, dynamic> analysis = {};
  if (!controller.canUseAI && !kIsWeb) {
    _snack(context, '配置 Coco AI 后可识图，本次可手动填写');
  }
  if (controller.canUseAI) {
    try {
      analysis = await controller.analyzeFood(bytes);
    } catch (error) {
      if (context.mounted) _snack(context, '$error，可以手动填写');
    }
  }
  if (!context.mounted) return false;
  final foods = TextEditingController(
    text: (analysis['foods'] as List? ?? const []).join('、'),
  );
  final calories = TextEditingController(text: '${analysis['calories'] ?? 0}');
  final mealTime = recordedAt ?? DateTime.now();
  var mealType = switch (mealTime.hour) {
    < 11 => 'breakfast',
    < 15 => 'lunch',
    < 21 => 'dinner',
    _ => 'snack',
  };
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('确认饮食记录'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: mealType,
            decoration: const InputDecoration(labelText: '餐次'),
            items: const [
              DropdownMenuItem(value: 'breakfast', child: Text('早餐')),
              DropdownMenuItem(value: 'lunch', child: Text('午餐')),
              DropdownMenuItem(value: 'dinner', child: Text('晚餐')),
              DropdownMenuItem(value: 'snack', child: Text('加餐')),
            ],
            onChanged: (value) {
              if (value != null) mealType = value;
            },
          ),
          if (recordedAt != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('记录于 ${DateFormat('M月d日 HH:mm').format(mealTime)}'),
            ),
          TextField(
            controller: foods,
            decoration: const InputDecoration(labelText: '食物，用顿号分隔'),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: calories,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '热量（kcal）'),
          ),
          if (analysis['note'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${analysis['note']}',
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
        ],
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
  if (saved != true || foods.text.trim().isEmpty) return false;
  final hash = await controller.saveAsset(Uint8List.fromList(bytes));
  await controller.upsert('diet', {
    'recordedAt': mealTime.toUtc().toIso8601String(),
    'mealType': mealType,
    'foods': foods.text
        .split(RegExp(r'[、,，]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(),
    'calories': _int(calories.text),
    'proteinGrams': analysis['proteinGrams'] ?? 0,
    'carbsGrams': analysis['carbsGrams'] ?? 0,
    'fatGrams': analysis['fatGrams'] ?? 0,
    'note': analysis['note'],
    'aiAnalyzed': analysis.isNotEmpty,
    'imageAsset': hash,
  });
  return true;
}

Future<void> _openJournalEditor(
  BuildContext context,
  MobileSyncController controller, {
  Map<String, dynamic>? record,
  bool weekly = false,
}) async {
  final result = await Navigator.of(context).push<String>(
    CupertinoPageRoute(
      builder: (_) => MobileJournalEditorPage(
        onAssist: (value) async => (await controller.askCoco(
          value,
          writing: true,
          sessionId: newAssistantConversationId(),
        )).reply,
        record: record,
        draftKey:
            record?['syncId']?.toString() ??
            (weekly ? 'new-weekly' : 'new-daily'),
        onSave: (payload, syncId) => controller.upsert('journal', {
          ...payload,
          if (weekly) 'type': 'weekly',
        }, syncId: syncId),
        onDelete: (syncId) => controller.delete('journal', syncId),
        onSaveAsset: controller.saveAsset,
        onLoadAsset: controller.asset,
        onListCachedAssets: controller.cachedAssetHashes,
        onLoadDraft: controller.journalDraft,
        onSaveDraft: controller.saveJournalDraft,
        onClearDraft: controller.removeJournalDraft,
        onLoadVersions: controller.journalVersions,
        onAddVersion: controller.addJournalVersion,
      ),
    ),
  );
  if (!context.mounted) return;
  if (result == 'saved') {
    _snack(context, '日记已保存在手机，联网后自动同步');
  } else if (result == 'deleted') {
    _snack(context, '日记已删除，联网后自动同步');
  }
}

ThemeData _mobileTheme(ThemeData base) {
  final dark = base.brightness == Brightness.dark;
  final scheme = base.colorScheme;
  return base.copyWith(
    colorScheme: scheme.copyWith(
      surface: dark ? const Color(0xff1c1d24) : Colors.white,
    ),
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(44, 44),
        iconSize: 20,
      ),
    ),
    scaffoldBackgroundColor: scheme.plainCanvas,
    canvasColor: scheme.plainCanvas,
    appBarTheme: base.appBarTheme.copyWith(
      toolbarHeight: 48,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: scheme.plainCanvas,
      surfaceTintColor: Colors.transparent,
    ),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      backgroundColor: scheme.surface,
    ),
    dialogTheme: base.dialogTheme.copyWith(backgroundColor: scheme.surface),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? CocoColors.nightRaised : CocoColors.navy,
      contentTextStyle: const TextStyle(
        color: Colors.white,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
      actionTextColor: const Color(0xFFDCE8F5),
      closeIconColor: Colors.white,
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 88),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    splashFactory: NoSplash.splashFactory,
  );
}

void _showSyncSheet(BuildContext context, MobileSyncController controller) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _SyncSheet(controller: controller),
  );
}

Map<String, dynamic> _payload(Map<String, dynamic> record) =>
    record['payload'] is Map
    ? Map<String, dynamic>.from(record['payload'] as Map)
    : <String, dynamic>{};
int _int(Object? value, [int fallback = 0]) =>
    num.tryParse('$value')?.round() ?? fallback;
double _double(Object? value, [double fallback = 0]) =>
    num.tryParse('$value')?.toDouble() ?? fallback;
String _dateLabel(Object? value, {bool withTime = false}) {
  final date = DateTime.tryParse('$value')?.toLocal();
  if (date == null) return '时间未知';
  return DateFormat(withTime ? 'M/d HH:mm' : 'M/d').format(date);
}

void _snack(BuildContext context, String text) {
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(text),
        margin: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          MediaQuery.viewInsetsOf(context).bottom > 0 ? 12 : 88,
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
