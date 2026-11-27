import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:recordatorios/data/database.dart';
import 'package:recordatorios/data/repository.dart';
import 'package:recordatorios/logic/recurrence.dart';
import 'package:recordatorios/sync/sync_service.dart';

import 'helpers.dart';

/// Un "dispositivo": su propia base de datos, reloj y servicio de sincronización.
class Device {
  Device(this.store) {
    db = memoryDb();
    repo = Repository(db, clock: () => now);
    sync = SyncService(repo, FakeAuth(signedInAs: 'daniel@example.com'), storeFactory: (_) => store);
  }

  final MemoryStore store;
  late final AppDatabase db;
  late final Repository repo;
  late final SyncService sync;
  DateTime now = DateTime(2026, 11, 27, 12);

  Future<int> run() => sync.runSync(store);
  Future<List<Reminder>> reminders() => repo.watchReminders().first;
}

void main() {
  late MemoryStore store;
  late Device phone, pc;

  setUp(() async {
    store = MemoryStore();
    phone = Device(store);
    pc = Device(store);
    await phone.repo.ensureDefaults();
    await pc.repo.ensureDefaults();
  });

  tearDown(() async {
    await phone.db.close();
    await pc.db.close();
  });

  test('lo creado en el teléfono aparece en la PC', () async {
    await phone.repo.createReminder(title: 'Pagar renta', dueAt: DateTime(2026, 12, 1, 9));
    await phone.run();
    await pc.run();
    expect((await pc.reminders()).map((r) => r.title), ['Pagar renta']);
    expect(store.files.length, 2);
  });

  test('cada dispositivo escribe solo su propio archivo', () async {
    await phone.run();
    await pc.run();
    await phone.run();
    final names = store.files.values.map((f) => f.name).toSet();
    expect(names, {'device-${await phone.repo.deviceId()}.json', 'device-${await pc.repo.deviceId()}.json'});
  });

  test('si nada cambió no vuelve a subir', () async {
    await phone.run();
    final before = store.uploads;
    await phone.run();
    expect(store.uploads, before);
  });

  test('una edición más reciente gana en ambos lados', () async {
    final id = await phone.repo.createReminder(title: 'Llamar al dentista');
    await phone.run();
    await pc.run();

    pc.now = DateTime(2026, 11, 27, 13);
    await pc.repo.updateReminder(
      id,
      title: 'Llamar al dentista mañana',
      notes: '',
      dueAt: null,
      timeZone: '',
      rule: const RepeatRule(Repeat.none),
      listId: null,
      priority: 0,
    );
    await pc.run();
    await phone.run();
    expect((await phone.reminders()).single.title, 'Llamar al dentista mañana');
  });

  test('un borrado no resucita', () async {
    final id = await phone.repo.createReminder(title: 'Borrar esto');
    await phone.run();
    await pc.run();
    pc.now = DateTime(2026, 11, 27, 13);
    await pc.repo.deleteReminder(id);
    await pc.run();
    await phone.run();
    expect(await phone.reminders(), isEmpty);
    await phone.run();
    await pc.run();
    expect(await pc.reminders(), isEmpty);
  });

  test('las listas iniciales no se duplican', () async {
    await phone.run();
    await pc.run();
    await phone.run();
    final names = (await pc.repo.watchLists().first).map((l) => l.name).toList();
    expect(names, ['Personal', 'Trabajo']);
  });

  test('listas con el mismo nombre creadas antes de sincronizar se unen', () async {
    final a = await phone.repo.createList('Casa', listColors[1]);
    final b = await pc.repo.createList('Casa', listColors[2]);
    await pc.repo.createReminder(title: 'Barrer', listId: b);
    await phone.run();
    await pc.run();
    await phone.run();
    final keep = a.compareTo(b) < 0 ? a : b;
    for (final d in [phone, pc]) {
      final casas = (await d.repo.watchLists().first).where((l) => l.name == 'Casa').toList();
      expect(casas.single.id, keep);
    }
    expect((await phone.reminders()).single.listId, keep);
  });

  test('sin sesión no sincroniza', () async {
    final offline = SyncService(phone.repo, FakeAuth(), storeFactory: (_) => store);
    await offline.syncNow();
    expect(store.files, isEmpty);
    expect(offline.lastSync, isNull);
  });

  test('un empate en la misma hora termina igual en los dos dispositivos', () async {
    final id = await phone.repo.createReminder(title: 'Original');
    await phone.run();
    await pc.run();
    phone.now = pc.now = DateTime(2026, 11, 27, 14);
    for (final (d, title) in [(phone, 'Del teléfono'), (pc, 'De la PC')]) {
      await d.repo.updateReminder(
        id,
        title: title,
        notes: '',
        dueAt: null,
        timeZone: '',
        rule: const RepeatRule(Repeat.none),
        listId: null,
        priority: 0,
      );
    }
    await phone.run();
    await pc.run();
    await phone.run();
    expect((await phone.reminders()).single.title, (await pc.reminders()).single.title);
  });

  test('se puede cancelar un inicio de sesión que nunca termina', () async {
    final sync = SyncService(phone.repo, _HangingAuth(), storeFactory: (_) => store);
    unawaited(sync.signIn());
    await Future<void>.delayed(Duration.zero);
    expect(sync.signingIn, isTrue);
    sync.cancelSignIn();
    expect(sync.signingIn, isFalse);
    expect(sync.lastError, isNull);
  });

  test('runSync cuenta los cambios que llegan de otros dispositivos', () async {
    await pc.repo.createReminder(title: 'Pagar luz');
    await pc.run();
    expect(await phone.run(), greaterThan(0));
    expect(await phone.run(), 0); // Ya no hay nada nuevo.
  });

  test('reconoce cuando Google cerró la sesión', () {
    expect(SyncService.isExpiredSession(Exception('400 {"error": "invalid_grant"}')), isTrue);
    expect(SyncService.isExpiredSession(Exception('SocketException: sin red')), isFalse);
  });
}

class _HangingAuth extends FakeAuth {
  @override
  Future<void> signIn() => Completer<void>().future; // Google nunca responde.
}
