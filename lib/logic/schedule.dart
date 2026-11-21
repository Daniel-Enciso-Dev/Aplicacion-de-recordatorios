import '../data/database.dart';
import 'recurrence.dart';

/// Un aviso concreto que hay que programar en el sistema operativo.
class PlannedAlert {
  const PlannedAlert({
    required this.notificationId,
    required this.reminderId,
    required this.when,
    required this.title,
    required this.body,
  });

  final int notificationId;
  final String reminderId;
  final DateTime when;
  final String title;
  final String body;

  @override
  String toString() => 'PlannedAlert($reminderId @ $when)';
}

/// Ocurrencias que se programan por adelantado para cada recordatorio que se repite.
const occurrencesPerReminder = 5;

/// Máximo de avisos programados a la vez (Android admite unos 500 por app).
const maxPlannedAlerts = 200;

/// Calcula todos los avisos futuros a partir de los recordatorios.
/// Es una función pura para poder probarla sin el sistema de notificaciones.
List<PlannedAlert> planAlerts(Iterable<Reminder> reminders, DateTime now) {
  final alerts = <PlannedAlert>[];
  for (final r in reminders) {
    if (r.deleted || r.completed || r.dueAt == null) continue;
    final body = r.notes.isEmpty ? 'Recordatorio' : r.notes;
    final rule = RepeatRule(Repeat.fromCode(r.repeat), weekdays: r.weekdays);
    final times = rule.upcoming(r.dueAt!, now, occurrencesPerReminder);
    for (var i = 0; i < times.length; i++) {
      alerts.add(PlannedAlert(
        notificationId: notificationIdFor(r.id, i),
        reminderId: r.id,
        when: times[i],
        title: r.title,
        body: body,
      ));
    }
    final snooze = r.snoozedUntil;
    if (snooze != null && snooze.isAfter(now)) {
      alerts.add(PlannedAlert(
        notificationId: notificationIdFor(r.id, 99),
        reminderId: r.id,
        when: snooze,
        title: r.title,
        body: 'Pospuesto',
      ));
    }
  }
  alerts.sort((a, b) => a.when.compareTo(b.when));
  return alerts.length > maxPlannedAlerts ? alerts.sublist(0, maxPlannedAlerts) : alerts;
}

/// Id numérico estable (31 bits) para una ocurrencia de un recordatorio (FNV-1a).
int notificationIdFor(String reminderId, int index) {
  var hash = 0x811c9dc5;
  for (final unit in '$reminderId#$index'.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 0x7FFFFFFF;
}

/// Acciones que llegan desde una notificación.
enum AlertAction { open, complete, snooze }

/// Lo que se manda dentro de la notificación y vuelve al tocarla: "acción|id".
String encodeAlertPayload(AlertAction action, String reminderId) => '${action.name}|$reminderId';

/// Interpreta la respuesta de una notificación. En Android la acción llega en
/// [actionId] ("complete") y el id en [payload]; en Windows ambos traen "acción|id".
({AlertAction action, String reminderId})? decodeAlertResponse(String? actionId, String? payload) {
  ({AlertAction action, String reminderId})? parse(String? s) {
    if (s == null) return null;
    final parts = s.split('|');
    if (parts.length != 2 || parts[1].isEmpty) return null;
    final action = AlertAction.values.where((a) => a.name == parts[0]).firstOrNull;
    return action == null ? null : (action: action, reminderId: parts[1]);
  }

  if (actionId != null && actionId.isNotEmpty) {
    final full = parse(actionId);
    if (full != null) return full;
    final action = AlertAction.values.where((a) => a.name == actionId).firstOrNull;
    final fromPayload = parse(payload);
    if (action != null && fromPayload != null) {
      return (action: action, reminderId: fromPayload.reminderId);
    }
  }
  return parse(payload);
}
