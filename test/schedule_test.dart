import 'package:flutter_test/flutter_test.dart';
import 'package:recordatorios/data/database.dart';
import 'package:recordatorios/logic/schedule.dart';

Reminder reminder(String id, {DateTime? due, String repeat = 'none', bool completed = false, DateTime? snoozed}) =>
    Reminder(
      id: id,
      title: 'R $id',
      notes: '',
      dueAt: due,
      timeZone: 'America/Mexico_City',
      repeat: repeat,
      weekdays: 0,
      listId: null,
      priority: 0,
      completed: completed,
      completedAt: null,
      snoozedUntil: snoozed,
      updatedAt: DateTime(2026),
      updatedBy: 'test',
      deleted: false,
    );

void main() {
  final now = DateTime(2026, 11, 21, 12);

  test('programa solo recordatorios futuros, pendientes y con fecha', () {
    final alerts = planAlerts([
      reminder('a', due: DateTime(2026, 11, 21, 15)),
      reminder('b', due: DateTime(2026, 11, 21, 9)), // ya pasó
      reminder('c'), // sin fecha
      reminder('d', due: DateTime(2026, 11, 22), completed: true),
    ], now);
    expect(alerts.map((a) => a.reminderId), ['a']);
  });

  test('los que se repiten programan varias ocurrencias, en orden', () {
    final alerts = planAlerts([reminder('x', due: DateTime(2026, 11, 1, 8), repeat: 'daily')], now);
    expect(alerts.length, occurrencesPerReminder);
    expect(alerts.first.when, DateTime(2026, 11, 22, 8));
    expect(alerts.map((a) => a.notificationId).toSet().length, occurrencesPerReminder);
  });

  test('un recordatorio pospuesto agrega un aviso extra', () {
    final alerts = planAlerts([reminder('s', due: DateTime(2026, 11, 21, 11), snoozed: DateTime(2026, 11, 21, 12, 10))], now);
    expect(alerts.single.when, DateTime(2026, 11, 21, 12, 10));
    expect(alerts.single.body, 'Pospuesto');
  });

  test('nunca pasa del máximo de avisos', () {
    final many = [for (var i = 0; i < 100; i++) reminder('$i', due: DateTime(2026, 11, 1, 8), repeat: 'daily')];
    expect(planAlerts(many, now).length, maxPlannedAlerts);
  });

  test('ids de notificación estables y positivos', () {
    expect(notificationIdFor('abc', 0), notificationIdFor('abc', 0));
    expect(notificationIdFor('abc', 0), isNot(notificationIdFor('abc', 1)));
    expect(notificationIdFor('abc', 0), greaterThanOrEqualTo(0));
  });

  group('respuesta de notificación', () {
    test('Android: acción en actionId e id en payload', () {
      final r = decodeAlertResponse('complete', encodeAlertPayload(AlertAction.open, 'id-1'));
      expect(r?.action, AlertAction.complete);
      expect(r?.reminderId, 'id-1');
    });

    test('Windows: actionId trae acción e id', () {
      final payload = encodeAlertPayload(AlertAction.snooze, 'id-2');
      final r = decodeAlertResponse(payload, payload);
      expect(r?.action, AlertAction.snooze);
      expect(r?.reminderId, 'id-2');
    });

    test('tocar la notificación abre el recordatorio', () {
      final r = decodeAlertResponse(null, 'open|id-3');
      expect(r?.action, AlertAction.open);
      expect(r?.reminderId, 'id-3');
    });

    test('basura no rompe nada', () {
      expect(decodeAlertResponse('x', 'y'), isNull);
      expect(decodeAlertResponse(null, null), isNull);
    });
  });
}
