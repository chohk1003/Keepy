import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import '../state/app_state.dart';

/// 알림 시간이 같은 미완료 할 일을 알림 하나에 묶는다.
Map<DateTime, List<String>> planTaskReminders(AppState state, DateTime now) {
  final plan = <DateTime, List<String>>{};
  if (!state.notify) return plan;
  final time = state.notifyTime;
  for (final task in state.tasks) {
    final due = task.due;
    if (due == null || task.done) continue;
    for (final days in state.remindDays) {
      final at = DateTime(
        due.year,
        due.month,
        due.day - days,
        time.hour,
        time.minute,
      );
      if (at.isAfter(now)) (plan[at] ??= []).add(task.title);
    }
  }
  return plan;
}

class TaskReminders with WidgetsBindingObserver {
  TaskReminders._(this._state) : _enabled = _state.notify {
    _state.addListener(_stateChanged);
    WidgetsBinding.instance.addObserver(this);
    _queueUpdate();
  }

  static TaskReminders? start(AppState state) {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS)) {
      return null;
    }
    return TaskReminders._(state);
  }

  static const _payloadPrefix = 'keepy-reminder:';
  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'keepy_due_reminders',
      '할 일 마감 알림',
      importance: Importance.high,
      priority: Priority.high,
      visibility: NotificationVisibility.private,
    ),
    iOS: DarwinNotificationDetails(),
  );

  final AppState _state;
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _enabled;
  bool _initialized = false;
  bool _askedNotifications = false;
  bool _askExactAlarm = false;
  bool _updating = false;
  bool _dirty = false;
  bool _disposed = false;

  void dispose() {
    _disposed = true;
    _state.removeListener(_stateChanged);
    WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _queueUpdate();
  }

  void _stateChanged() {
    if (_state.notify && !_enabled) {
      _askedNotifications = false;
      _askExactAlarm = defaultTargetPlatform == TargetPlatform.android;
    } else if (!_state.notify) {
      _askExactAlarm = false;
    }
    _enabled = _state.notify;
    _queueUpdate();
  }

  void _queueUpdate() {
    _dirty = true;
    if (!_updating) unawaited(_update());
  }

  Future<void> _update() async {
    _updating = true;
    try {
      while (_dirty && !_disposed) {
        _dirty = false;
        await _reconcile();
      }
    } catch (error) {
      debugPrint('[reminders] 알림 예약 실패: $error');
    } finally {
      _updating = false;
    }
  }

  Future<void> _reconcile() async {
    if (!_initialized) {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_keepy_reminder'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      _initialized = true;
    }

    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    final hasUpcoming = planTaskReminders(_state, DateTime.now()).isNotEmpty;
    final foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (hasUpcoming && foreground && !_askedNotifications) {
      _askedNotifications = true;
      if (android != null &&
          (await android.areNotificationsEnabled()) != true) {
        await android.requestNotificationsPermission();
      } else if (ios != null &&
          (await ios.checkPermissions())?.isEnabled != true) {
        await ios.requestPermissions(alert: true, sound: true);
      }
    }

    if (hasUpcoming && foreground && _askExactAlarm && android != null) {
      _askExactAlarm = false;
      if ((await android.areNotificationsEnabled()) == true &&
          (await android.canScheduleExactNotifications()) != true) {
        await android.requestExactAlarmsPermission();
      }
    }

    final exact = await android?.canScheduleExactNotifications() ?? false;
    final mode = exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    if (_disposed) return;
    final pending = {
      for (final reminder in await _plugin.pendingNotificationRequests())
        if (reminder.payload?.startsWith(_payloadPrefix) == true)
          reminder.id: reminder,
    };
    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    // OS가 지연한 오늘 알림은 기한이 지나도 기존 예약이 유효하면 남겨 둔다.
    final plan = planTaskReminders(
      _state,
      startOfDay.subtract(const Duration(microseconds: 1)),
    );
    final dates = plan.keys.toList()..sort();
    final desired = Map.fromEntries(
      dates
          .map((at) => MapEntry(at.year * 10000 + at.month * 100 + at.day, at))
          .where(
            (entry) =>
                entry.value.isAfter(now) || pending.containsKey(entry.key),
          )
          .take(ios == null ? 450 : 64),
    );
    for (final id in pending.keys) {
      if (!desired.containsKey(id)) await _plugin.cancel(id: id);
    }
    for (final MapEntry(key: id, value: at) in desired.entries) {
      final titles = plan[at]!..sort();
      final body = titles.length <= 3
          ? titles.join(' · ')
          : '${titles.take(3).join(' · ')} 외 ${titles.length - 3}개';
      final timePrefix = '$_payloadPrefix${at.millisecondsSinceEpoch}:';
      final payload = '$timePrefix${mode.name}';
      final previous = pending[id];
      if (!at.isAfter(DateTime.now())) {
        if (previous != null &&
            (previous.payload?.startsWith(timePrefix) != true ||
                previous.body != body)) {
          await _plugin.cancel(id: id);
        }
        continue;
      }
      if (previous?.payload == payload && previous?.body == body) continue;
      await _plugin.zonedSchedule(
        id: id,
        title: '할 일 마감 알림',
        body: body,
        // DateTime으로 기기의 현지 시각에서 먼저 계산하고 그 시점을 전달한다.
        scheduledDate: tz.TZDateTime.from(at, tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: mode,
        payload: payload,
      );
    }
  }
}
