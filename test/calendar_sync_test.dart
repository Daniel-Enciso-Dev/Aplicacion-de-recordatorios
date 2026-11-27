import 'package:flutter_test/flutter_test.dart';
import 'package:recordatorios/data/database.dart';
import 'package:recordatorios/data/repository.dart';
import 'package:recordatorios/logic/recurrence.dart';
import 'package:recordatorios/sync/calendar_sync.dart';
import 'package:recordatorios/sync/sync_service.dart';

import 'helpers.dart';

/// Google Calendar en memoria.
class FakeCalendar implements CalendarTarget {
  final calendars = <String, String>{}; // id -> nombre
  final events = <String, CalendarEvent>{}; // eventId -> evento
  int puts = 0;
  bool missing = false;

  @override
  Future<String> createCalendar(String name, String timeZone) async {
    final id = 'cal${calendars.length + 1}';
    calendars[id] = name;
    return id;
  }

  @override
  Future<void> putEvent(String calendarId, String eventId, CalendarEvent event) async {
    if (missing) throw CalendarMissing();
    puts++;
    events[eventId] = event;
  }

  @override
  Future<void> deleteEvent(String calendarId, String eventId) async => events.remove(eventId);
}

void main() {
  late AppDatabase db;
  late Repository repo;
  late FakeCalendar cal;
  late CalendarSync sync;
  final now = DateTime(2026, 11, 27, 12);

  setUp(() {
    db = memoryDb();
    repo = Repository(db, clock: () => now);
    cal = FakeCalendar();
    sync = CalendarSync(repo, timeZone: 'America/Mexico_City');
  });

  tearDown(() => db.close());

  test('crea el calendario una vez y un evento por recordatorio con fecha', () async {
    final id = await repo.createReminder(title: 'Pagar luz', dueAt: DateTime(2026, 11, 28, 9));
    await repo.createReminder(title: 'Sin fecha');
    expect(await sync.push(cal), 1);
    expect(cal.calendars.values, ['Recordatorios']);
    final event = cal.events[eventIdFor(id)]!;
    expect(event.title, 'Pagar luz');
    expect(event.timeZone, 'America/Mexico_City');
    expect(event.rrule, isNull);

    expect(await sync.push(cal), 0, reason: 'sin cambios no se manda nada');
    expect(cal.calendars.length, 1);
  });

  test('usa el calendario que ya creó otro dispositivo (guardado en Drive)', () async {
    final drive = MemoryStore();
    final otherDb = memoryDb();
    addTearDown(otherDb.close);
    final other = CalendarSync(Repository(otherDb, clock: () => now), timeZone: 'America/Mexico_City');
    await other.push(cal, shared: drive);
    expect(cal.calendars.length, 1);

    await repo.createReminder(title: 'A', dueAt: DateTime(2026, 11, 28, 9));
    await sync.push(cal, shared: drive);
    expect(cal.calendars.length, 1, reason: 'no crea otro calendario');
    expect(cal.events.length, 1);
  });

  test('completar o borrar quita el evento; editar lo actualiza', () async {
    final a = await repo.createReminder(title: 'A', dueAt: DateTime(2026, 11, 28, 9));
    final b = await repo.createReminder(title: 'B', dueAt: DateTime(2026, 11, 28, 10));
    await sync.push(cal);
    expect(cal.events.length, 2);

    await repo.complete(a);
    await repo.deleteReminder(b);
    expect(await sync.push(cal), 2);
    expect(cal.events, isEmpty);

    final c = await repo.createReminder(title: 'C', dueAt: DateTime(2026, 11, 29, 9));
    await sync.push(cal);
    await repo.updateReminder(
      c,
      title: 'C cambiado',
      notes: '',
      dueAt: DateTime(2026, 11, 29, 9),
      timeZone: '',
      rule: const RepeatRule(Repeat.none),
      listId: null,
      priority: 0,
    );
    await sync.push(cal);
    expect(cal.events[eventIdFor(c)]!.title, 'C cambiado');
  });

  test('si el calendario se borró en Google, se vuelve a crear', () async {
    await repo.createReminder(title: 'A', dueAt: DateTime(2026, 11, 28, 9));
    await sync.push(cal);
    cal.missing = true;
    await repo.createReminder(title: 'B', dueAt: DateTime(2026, 11, 28, 9));
    final drive = MemoryStore();
    await expectLater(sync.push(cal, shared: drive), throwsA(isA<CalendarMissing>()));
    cal
      ..missing = false
      ..calendars.clear()
      ..events.clear();
    expect(await sync.push(cal, shared: drive), 2, reason: 'se manda todo otra vez');
    expect(cal.calendars.length, 1);
  });

  test('reglas de repetición', () async {
    Future<String?> rule(RepeatRule r, DateTime due) async {
      final id = await repo.createReminder(title: 'x', dueAt: due, rule: r);
      return rruleFor((await repo.reminderById(id))!);
    }

    expect(await rule(const RepeatRule(Repeat.daily), DateTime(2026, 12, 1, 8)), 'RRULE:FREQ=DAILY');
    expect(
      await rule(const RepeatRule(Repeat.weekly, weekdays: 1 | 4), DateTime(2026, 12, 1, 8)),
      'RRULE:FREQ=WEEKLY;BYDAY=MO,WE',
    );
    // 1 de diciembre de 2026 es martes.
    expect(await rule(const RepeatRule(Repeat.weekly), DateTime(2026, 12, 1, 8)), 'RRULE:FREQ=WEEKLY;BYDAY=TU');
    expect(await rule(const RepeatRule(Repeat.monthly), DateTime(2026, 12, 15, 8)), 'RRULE:FREQ=MONTHLY');
    expect(
      await rule(const RepeatRule(Repeat.monthly), DateTime(2026, 12, 31, 8)),
      'RRULE:FREQ=MONTHLY;BYMONTHDAY=31,-1;BYSETPOS=1',
    );
    expect(await rule(const RepeatRule(Repeat.yearly), DateTime(2026, 12, 1, 8)), 'RRULE:FREQ=YEARLY');
  });

  test('ids de evento válidos para Google', () {
    final valid = RegExp(r'^[0-9a-v]{5,1024}$');
    expect(eventIdFor('3f2a9c1e-0b7d-4e6a-9f21-aa00bb11cc22'), '3f2a9c1e0b7d4e6a9f21aa00bb11cc22');
    expect(valid.hasMatch(eventIdFor('default-personal')), isTrue);
    expect(valid.hasMatch(eventIdFor('XYZ')), isTrue);
  });

  test('la sincronización copia a Calendar solo con permiso', () async {
    final auth = FakeAuth(signedInAs: 'daniel@example.com');
    final service = SyncService(repo, auth, storeFactory: (_) => MemoryStore(), calendarFactory: (_) => cal);
    await repo.createReminder(title: 'A', dueAt: DateTime(2026, 11, 28, 9));
    await service.syncOnce();
    expect(cal.events, isEmpty);

    await service.connectCalendar();
    expect(cal.events.length, 1);
    expect(service.calendarError, isNull);
  });

  test('avisa si Google no dio el permiso de Calendar', () async {
    final auth = _NoCalendarAuth(signedInAs: 'daniel@example.com');
    final service = SyncService(repo, auth, storeFactory: (_) => MemoryStore(), calendarFactory: (_) => cal);
    await service.connectCalendar();
    expect(service.calendarError, contains('marca la casilla'));
  });
}

class _NoCalendarAuth extends FakeAuth {
  _NoCalendarAuth({super.signedInAs});
  @override
  Future<void> connectCalendar() async {} // El usuario no marcó la casilla.
}
