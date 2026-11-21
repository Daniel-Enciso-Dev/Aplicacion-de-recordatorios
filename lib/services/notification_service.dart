import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/repository.dart';
import '../logic/schedule.dart';

/// Programa los avisos en el sistema operativo (Android y Windows) y recibe
/// las acciones Completar y Posponer.
class NotificationService {
  NotificationService(this.repo);

  final Repository repo;
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  String timeZone = 'UTC';

  /// Se llama cuando el usuario toca una notificación o uno de sus botones.
  void Function(AlertAction action, String reminderId)? onAction;

  static const _channelId = 'recordatorios';
  static const _windowsGuid = '6f1d2a5e-8c3b-4f7a-9e21-3b5d7c9a1f42';

  bool get _supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.windows);

  /// Inicializa zonas horarias y el plugin. Si la app se abrió desde una
  /// notificación, procesa esa acción.
  Future<void> init() async {
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
      timeZone = info.identifier;
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }
    if (!_supported) return;

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        windows: WindowsInitializationSettings(
          appName: 'Recordatorios',
          appUserModelId: 'DanielEnciso.Recordatorios',
          guid: _windowsGuid,
        ),
      ),
      onDidReceiveNotificationResponse: _handleResponse,
    );
    _ready = true;

    final launch = await _plugin.getNotificationAppLaunchDetails();
    final response = launch?.notificationResponse;
    if ((launch?.didNotificationLaunchApp ?? false) && response != null) {
      _handleResponse(response);
    }
  }

  void _handleResponse(NotificationResponse response) {
    final decoded = decodeAlertResponse(response.actionId, response.payload);
    if (decoded != null) onAction?.call(decoded.action, decoded.reminderId);
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  /// Pide permiso de notificaciones (Android 13+).
  Future<bool> requestPermission() async {
    if (!_ready) return false;
    return await _android?.requestNotificationsPermission() ?? true;
  }

  /// Pide permiso de alarmas exactas (Android 12+) para que suenen a la hora justa.
  Future<bool> requestExactAlarms() async {
    if (!_ready) return false;
    return await _android?.requestExactAlarmsPermission() ?? true;
  }

  Future<bool> notificationsEnabled() async {
    if (!_ready) return false;
    return await _android?.areNotificationsEnabled() ?? true;
  }

  Future<bool> exactAlarmsAllowed() async {
    if (!_ready) return false;
    return await _android?.canScheduleExactNotifications() ?? true;
  }

  /// Borra los avisos programados antes y programa los que tocan ahora.
  Future<void> rescheduleAll() async {
    if (!_ready) return;
    final now = repo.now();
    final alerts = planAlerts(await repo.activeReminders(), now);

    // Cancela solo los avisos anteriores que aún no sonaban, para no quitar
    // de la bandeja los que ya se mostraron.
    final previous = await repo.getSetting('plannedAlerts');
    if (previous != null) {
      for (final entry in (jsonDecode(previous) as List)) {
        final when = DateTime.parse(entry['when'] as String);
        if (when.isAfter(now)) await _plugin.cancel(id: entry['id'] as int);
      }
    }

    final exact = await exactAlarmsAllowed();
    for (final a in alerts) {
      await _plugin.zonedSchedule(
        id: a.notificationId,
        title: a.title,
        body: a.body,
        scheduledDate: tz.TZDateTime.from(a.when, tz.local),
        payload: encodeAlertPayload(AlertAction.open, a.reminderId),
        androidScheduleMode:
            exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: NotificationDetails(
          android: const AndroidNotificationDetails(
            _channelId,
            'Recordatorios',
            channelDescription: 'Avisos de tus recordatorios',
            importance: Importance.high,
            priority: Priority.high,
            category: AndroidNotificationCategory.reminder,
            actions: [
              AndroidNotificationAction('complete', 'Completar', showsUserInterface: true),
              AndroidNotificationAction('snooze', 'Posponer', showsUserInterface: true),
            ],
          ),
          windows: WindowsNotificationDetails(
            actions: [
              WindowsAction(content: 'Completar', arguments: encodeAlertPayload(AlertAction.complete, a.reminderId)),
              WindowsAction(content: 'Posponer', arguments: encodeAlertPayload(AlertAction.snooze, a.reminderId)),
            ],
          ),
        ),
      );
    }

    await repo.setSetting(
      'plannedAlerts',
      jsonEncode([
        for (final a in alerts) {'id': a.notificationId, 'when': a.when.toIso8601String()},
      ]),
    );
  }
}
