import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:googleapis/calendar/v3.dart' as gcal;
import 'package:http/http.dart' as http;

import '../data/database.dart';
import '../data/repository.dart';
import '../logic/recurrence.dart';
import 'drive_store.dart';

/// Nombre del calendario que crea la app en Google Calendar.
const calendarName = 'Recordatorios';

/// Lo que se manda a Google Calendar por cada recordatorio.
class CalendarEvent {
  const CalendarEvent({
    required this.title,
    required this.notes,
    required this.start,
    required this.timeZone,
    this.rrule,
  });

  final String title;
  final String notes;
  final DateTime start;
  final String timeZone;
  final String? rrule;

  static const length = Duration(minutes: 30);

  /// Huella para saber si cambió algo desde la última vez que se mandó.
  String get fingerprint => sha1
      .convert(utf8.encode(jsonEncode([title, notes, start.toUtc().toIso8601String(), timeZone, rrule])))
      .toString();
}

/// Acceso mínimo a Google Calendar. Es una interfaz para probar sin internet.
abstract class CalendarTarget {
  Future<String> createCalendar(String name, String timeZone);

  /// Crea o reemplaza el evento con ese id.
  Future<void> putEvent(String calendarId, String eventId, CalendarEvent event);

  /// Borra el evento; si ya no existe no pasa nada.
  Future<void> deleteEvent(String calendarId, String eventId);
}

/// El id del evento sale del id del recordatorio, así todos los dispositivos
/// escriben el mismo evento y nunca se duplica. Google pide letras a-v y
/// dígitos; un UUID sin guiones ya cumple, y cualquier otro id se convierte.
String eventIdFor(String reminderId) {
  final compact = reminderId.toLowerCase().replaceAll('-', '');
  if (RegExp(r'^[0-9a-v]{5,1024}$').hasMatch(compact)) return compact;
  return 'r${sha1.convert(utf8.encode(reminderId))}';
}

const _byDay = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

/// Regla de repetición en formato de calendario (RFC 5545).
String? rruleFor(Reminder r) {
  final rule = RepeatRule(Repeat.fromCode(r.repeat), weekdays: r.weekdays);
  switch (rule.repeat) {
    case Repeat.none:
      return null;
    case Repeat.daily:
      return 'RRULE:FREQ=DAILY';
    case Repeat.weekly:
      final mask = rule.weekdays == 0 ? weekdayBit(r.dueAt!.weekday) : rule.weekdays;
      final days = [
        for (var i = 0; i < 7; i++)
          if (mask & (1 << i) != 0) _byDay[i],
      ];
      return 'RRULE:FREQ=WEEKLY;BYDAY=${days.join(',')}';
    case Repeat.monthly:
      // Un día 29-31 cae en el último día de los meses más cortos, como en la app.
      final day = r.dueAt!.day;
      return day > 28 ? 'RRULE:FREQ=MONTHLY;BYMONTHDAY=$day,-1;BYSETPOS=1' : 'RRULE:FREQ=MONTHLY';
    case Repeat.yearly:
      return 'RRULE:FREQ=YEARLY';
  }
}

/// Evento que le toca al recordatorio, o null si no debe estar en el calendario
/// (borrado, completado o sin fecha).
CalendarEvent? eventFor(Reminder r, String fallbackTimeZone) {
  final due = r.dueAt;
  if (r.deleted || r.completed || due == null) return null;
  return CalendarEvent(
    title: r.title,
    notes: r.notes,
    start: due,
    timeZone: r.timeZone.isEmpty ? fallbackTimeZone : r.timeZone,
    rrule: rruleFor(r),
  );
}

/// Copia los recordatorios al calendario "Recordatorios". Solo manda lo que
/// cambió desde la última vez en este dispositivo.
class CalendarSync {
  CalendarSync(this.repo, {required this.timeZone});

  final Repository repo;
  final String timeZone;

  static const _calendarKey = 'calendarId';
  static const _sentKey = 'calendarSent';

  /// Devuelve cuántos eventos se crearon, cambiaron o borraron.
  ///
  /// El id del calendario se guarda en Drive ([shared], archivo
  /// `calendar.json`) para que todos los dispositivos usen el mismo: con el
  /// permiso limitado de la app no se pueden listar los calendarios.
  Future<int> push(CalendarTarget target, {RemoteStore? shared}) async {
    final calendarId = await _calendar(target, shared);
    final sent = Map<String, String>.from(jsonDecode(await repo.getSetting(_sentKey) ?? '{}') as Map);
    var changes = 0;
    try {
      for (final r in await repo.allReminders()) {
        final event = eventFor(r, timeZone);
        final eventId = eventIdFor(r.id);
        if (event == null) {
          if (!sent.containsKey(r.id)) continue;
          await target.deleteEvent(calendarId, eventId);
          sent.remove(r.id);
          changes++;
        } else if (sent[r.id] != event.fingerprint) {
          await target.putEvent(calendarId, eventId, event);
          sent[r.id] = event.fingerprint;
          changes++;
        }
      }
    } on CalendarMissing {
      // Se olvida todo y se vuelve a crear el calendario en la siguiente vuelta.
      sent.clear();
      await repo.setSetting(_calendarKey, '');
      await shared?.writeNamed(_sharedFile, '{}');
      rethrow;
    } finally {
      // Se guarda lo avanzado aunque falle a la mitad.
      await repo.setSetting(_sentKey, jsonEncode(sent));
    }
    return changes;
  }

  static const _sharedFile = 'calendar.json';

  Future<String> _calendar(CalendarTarget target, RemoteStore? shared) async {
    final saved = await repo.getSetting(_calendarKey);
    if (saved != null && saved.isNotEmpty) return saved;
    String? id;
    final raw = await shared?.readNamed(_sharedFile);
    if (raw != null) {
      try {
        id = (jsonDecode(raw) as Map)['calendarId'] as String?;
      } on FormatException {
        id = null;
      }
    }
    if (id == null || id.isEmpty) {
      id = await target.createCalendar(calendarName, timeZone);
      await shared?.writeNamed(_sharedFile, jsonEncode({'calendarId': id}));
    }
    await repo.setSetting(_calendarKey, id);
    return id;
  }
}

/// El calendario guardado ya no existe (por ejemplo, se borró en Google).
class CalendarMissing implements Exception {}

/// Implementación real sobre la API de Google Calendar.
class GoogleCalendarTarget implements CalendarTarget {
  GoogleCalendarTarget(http.Client client) : _api = gcal.CalendarApi(client);

  final gcal.CalendarApi _api;

  @override
  Future<String> createCalendar(String name, String timeZone) async {
    final c = await _api.calendars.insert(gcal.Calendar(summary: name, timeZone: timeZone));
    return c.id!;
  }

  gcal.Event _event(String eventId, CalendarEvent e) => gcal.Event(
    id: eventId,
    status: 'confirmed',
    summary: e.title,
    description: e.notes.isEmpty ? null : e.notes,
    start: gcal.EventDateTime(dateTime: e.start.toUtc(), timeZone: e.timeZone),
    end: gcal.EventDateTime(dateTime: e.start.add(CalendarEvent.length).toUtc(), timeZone: e.timeZone),
    recurrence: e.rrule == null ? null : [e.rrule!],
    // Los avisos los da la app; así Calendar no suena dos veces.
    reminders: gcal.EventReminders(useDefault: false, overrides: []),
    transparency: 'transparent',
  );

  @override
  Future<void> putEvent(String calendarId, String eventId, CalendarEvent event) async {
    try {
      await _api.events.update(_event(eventId, event), calendarId, eventId);
    } on gcal.DetailedApiRequestError catch (e) {
      if (e.status != 404) rethrow;
      try {
        await _api.events.insert(_event(eventId, event), calendarId);
      } on gcal.DetailedApiRequestError catch (e) {
        if (e.status == 404) throw CalendarMissing();
        rethrow;
      }
    }
  }

  @override
  Future<void> deleteEvent(String calendarId, String eventId) async {
    try {
      await _api.events.delete(calendarId, eventId);
    } on gcal.DetailedApiRequestError catch (e) {
      if (e.status != 404 && e.status != 410) rethrow;
    }
  }
}
