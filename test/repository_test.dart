import 'package:flutter_test/flutter_test.dart';
import 'package:recordatorios/data/database.dart';
import 'package:recordatorios/data/repository.dart';
import 'package:recordatorios/logic/recurrence.dart';

import 'helpers.dart';

void main() {
  late AppDatabase db;
  late Repository repo;
  var now = DateTime(2026, 11, 21, 12);

  setUp(() {
    now = DateTime(2026, 11, 21, 12);
    db = memoryDb();
    repo = Repository(db, clock: () => now);
  });

  tearDown(() => db.close());

  test('crea listas iniciales una sola vez', () async {
    await repo.ensureDefaults();
    await repo.ensureDefaults();
    final lists = await repo.watchLists().first;
    expect(lists.map((l) => l.name), ['Personal', 'Trabajo']);
  });

  test('el id del dispositivo se conserva', () async {
    final a = await repo.deviceId();
    final b = await Repository(db).deviceId();
    expect(a, b);
  });

  test('crear, editar y marcar quién y cuándo cambió', () async {
    final id = await repo.createReminder(title: '  Pagar luz ', dueAt: DateTime(2026, 11, 25, 9));
    now = DateTime(2026, 11, 21, 13);
    await repo.updateReminder(id,
        title: 'Pagar la luz',
        notes: 'CFE',
        dueAt: DateTime(2026, 11, 26, 9),
        timeZone: 'America/Mexico_City',
        rule: const RepeatRule(Repeat.none),
        listId: null,
        priority: 1);
    final r = (await repo.reminderById(id))!;
    expect(r.title, 'Pagar la luz');
    expect(r.priority, 1);
    expect(r.updatedAt, DateTime(2026, 11, 21, 13));
    expect(r.updatedBy, await repo.deviceId());
  });

  test('completar uno que no se repite lo marca como hecho', () async {
    final id = await repo.createReminder(title: 'Llamar', dueAt: DateTime(2026, 11, 21, 15));
    await repo.complete(id);
    final r = (await repo.reminderById(id))!;
    expect(r.completed, isTrue);
    expect(r.completedAt, now);
  });

  test('completar uno diario vencido lo pasa a su próxima fecha futura', () async {
    final id = await repo.createReminder(
        title: 'Pastilla', dueAt: DateTime(2026, 11, 18, 8), rule: const RepeatRule(Repeat.daily));
    await repo.complete(id);
    final r = (await repo.reminderById(id))!;
    expect(r.completed, isFalse);
    expect(r.dueAt, DateTime(2026, 11, 22, 8));
  });

  test('sin fecha no puede repetirse', () async {
    final id = await repo.createReminder(title: 'Idea', rule: const RepeatRule(Repeat.daily));
    expect((await repo.reminderById(id))!.repeat, 'none');
  });

  test('borrar deja una marca y lo oculta', () async {
    final id = await repo.createReminder(title: 'Borrar');
    await repo.deleteReminder(id);
    expect((await repo.reminderById(id))!.deleted, isTrue);
    expect(await repo.watchReminders().first, isEmpty);
  });

  test('borrar una lista deja sus recordatorios sin lista', () async {
    final listId = await repo.createList('Casa', listColors[1]);
    final id = await repo.createReminder(title: 'Barrer', listId: listId);
    await repo.deleteList(listId);
    expect((await repo.reminderById(id))!.listId, isNull);
    expect(await repo.watchLists().first, isEmpty);
  });

  test('posponer guarda la hora del aviso extra', () async {
    final id = await repo.createReminder(title: 'Correo', dueAt: now);
    await repo.snooze(id, const Duration(minutes: 10));
    expect((await repo.reminderById(id))!.snoozedUntil, DateTime(2026, 11, 21, 12, 10));
  });

  test('exportar e importar: gana la versión más reciente', () async {
    final id = await repo.createReminder(title: 'Original', dueAt: DateTime(2026, 12, 1, 10));
    final backup = await repo.exportJson();

    // Otra base (otro dispositivo) recibe la copia.
    final other = memoryDb();
    final otherRepo = Repository(other, clock: () => DateTime(2026, 11, 21, 14));
    expect(await otherRepo.importJson(backup), greaterThan(0));
    final copied = (await otherRepo.reminderById(id))!;
    expect(copied.title, 'Original');
    expect(copied.dueAt, DateTime(2026, 12, 1, 10));

    // Se edita en el otro dispositivo (más reciente) y se importa la copia vieja: no la pisa.
    await otherRepo.updateReminder(id,
        title: 'Editado',
        notes: '',
        dueAt: DateTime(2026, 12, 1, 10),
        timeZone: '',
        rule: const RepeatRule(Repeat.none),
        listId: null,
        priority: 0);
    expect(await otherRepo.importJson(backup), 0);
    expect((await otherRepo.reminderById(id))!.title, 'Editado');
    await other.close();
  });

  test('importar algo que no es copia da un error claro', () async {
    expect(() => repo.importJson('{"hola": 1}'), throwsFormatException);
  });
}
