import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../logic/recurrence.dart';
import 'database.dart';

const _uuid = Uuid();

/// Colores disponibles para las listas.
const listColors = <int>[
  0xFF1E88E5, // azul
  0xFF43A047, // verde
  0xFFE53935, // rojo
  0xFFFB8C00, // naranja
  0xFF8E24AA, // morado
  0xFF00897B, // verde azulado
  0xFF6D4C41, // café
  0xFF546E7A, // gris
];

/// Punto único de acceso a los datos. Toda escritura marca `updatedAt` y
/// `updatedBy` para que la sincronización sepa qué versión es la más reciente.
class Repository {
  Repository(this.db, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() _clock;
  String? _deviceId;

  DateTime now() => _clock();

  // ---------- Ajustes ----------

  Future<String?> getSetting(String key) async {
    final row = await (db.select(db.settings)..where((s) => s.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) =>
      db.into(db.settings).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  /// Id único de este dispositivo; se crea la primera vez.
  Future<String> deviceId() async {
    if (_deviceId != null) return _deviceId!;
    var id = await getSetting('deviceId');
    if (id == null) {
      id = _uuid.v4();
      await setSetting('deviceId', id);
    }
    return _deviceId = id;
  }

  /// Crea las listas iniciales la primera vez que se abre la app.
  Future<void> ensureDefaults() async {
    if (await getSetting('seeded') != null) return;
    await createList('Personal', listColors[0]);
    await createList('Trabajo', listColors[3]);
    await setSetting('seeded', '1');
  }

  // ---------- Listas ----------

  Stream<List<ReminderList>> watchLists() => (db.select(db.reminderLists)
        ..where((l) => l.deleted.equals(false))
        ..orderBy([(l) => OrderingTerm(expression: l.name)]))
      .watch();

  Future<String> createList(String name, int color) async {
    final id = _uuid.v4();
    await db.into(db.reminderLists).insert(ReminderListsCompanion.insert(
          id: id,
          name: name.trim(),
          color: color,
          updatedAt: now(),
          updatedBy: await deviceId(),
        ));
    return id;
  }

  Future<void> updateList(String id, {String? name, int? color}) async {
    await (db.update(db.reminderLists)..where((l) => l.id.equals(id))).write(
      ReminderListsCompanion(
        name: name == null ? const Value.absent() : Value(name.trim()),
        color: color == null ? const Value.absent() : Value(color),
        updatedAt: Value(now()),
        updatedBy: Value(await deviceId()),
      ),
    );
  }

  /// Borra la lista; sus recordatorios pasan a "Sin lista".
  Future<void> deleteList(String id) async {
    final device = await deviceId();
    await db.transaction(() async {
      await (db.update(db.reminderLists)..where((l) => l.id.equals(id))).write(
        ReminderListsCompanion(deleted: const Value(true), updatedAt: Value(now()), updatedBy: Value(device)),
      );
      await (db.update(db.reminders)..where((r) => r.listId.equals(id))).write(
        RemindersCompanion(listId: const Value(null), updatedAt: Value(now()), updatedBy: Value(device)),
      );
    });
  }

  // ---------- Recordatorios ----------

  /// Todos los recordatorios no borrados, ordenados por fecha (los sin fecha al final).
  Stream<List<Reminder>> watchReminders() => (db.select(db.reminders)
        ..where((r) => r.deleted.equals(false))
        ..orderBy([
          (r) => OrderingTerm(expression: r.dueAt, nulls: NullsOrder.last),
          (r) => OrderingTerm(expression: r.title),
        ]))
      .watch();

  Future<List<Reminder>> activeReminders() =>
      (db.select(db.reminders)..where((r) => r.deleted.equals(false) & r.completed.equals(false))).get();

  Future<Reminder?> reminderById(String id) =>
      (db.select(db.reminders)..where((r) => r.id.equals(id))).getSingleOrNull();

  Future<String> createReminder({
    required String title,
    String notes = '',
    DateTime? dueAt,
    String timeZone = '',
    RepeatRule rule = const RepeatRule(Repeat.none),
    String? listId,
    int priority = 0,
  }) async {
    final id = _uuid.v4();
    await db.into(db.reminders).insert(RemindersCompanion.insert(
          id: id,
          title: title.trim(),
          notes: Value(notes.trim()),
          dueAt: Value(dueAt),
          timeZone: Value(timeZone),
          repeat: Value(dueAt == null ? Repeat.none.code : rule.repeat.code),
          weekdays: Value(rule.weekdays),
          listId: Value(listId),
          priority: Value(priority),
          updatedAt: now(),
          updatedBy: await deviceId(),
        ));
    return id;
  }

  Future<void> updateReminder(
    String id, {
    required String title,
    required String notes,
    required DateTime? dueAt,
    required String timeZone,
    required RepeatRule rule,
    required String? listId,
    required int priority,
  }) async {
    await (db.update(db.reminders)..where((r) => r.id.equals(id))).write(RemindersCompanion(
      title: Value(title.trim()),
      notes: Value(notes.trim()),
      dueAt: Value(dueAt),
      timeZone: Value(timeZone),
      repeat: Value(dueAt == null ? Repeat.none.code : rule.repeat.code),
      weekdays: Value(rule.weekdays),
      listId: Value(listId),
      priority: Value(priority),
      snoozedUntil: const Value(null),
      updatedAt: Value(now()),
      updatedBy: Value(await deviceId()),
    ));
  }

  /// Completa un recordatorio. Si se repite, en lugar de completarse pasa a
  /// su próxima fecha posterior a ahora.
  Future<void> complete(String id) async {
    final r = await reminderById(id);
    if (r == null) return;
    final rule = RepeatRule(Repeat.fromCode(r.repeat), weekdays: r.weekdays);
    final current = now();
    if (rule.repeats && r.dueAt != null) {
      final base = r.dueAt!.isAfter(current) ? r.dueAt! : current;
      final next = rule.nextAfter(r.dueAt!, base);
      await (db.update(db.reminders)..where((x) => x.id.equals(id))).write(RemindersCompanion(
        dueAt: Value(next),
        snoozedUntil: const Value(null),
        updatedAt: Value(current),
        updatedBy: Value(await deviceId()),
      ));
      return;
    }
    await (db.update(db.reminders)..where((x) => x.id.equals(id))).write(RemindersCompanion(
      completed: const Value(true),
      completedAt: Value(current),
      snoozedUntil: const Value(null),
      updatedAt: Value(current),
      updatedBy: Value(await deviceId()),
    ));
  }

  Future<void> uncomplete(String id) async {
    await (db.update(db.reminders)..where((x) => x.id.equals(id))).write(RemindersCompanion(
      completed: const Value(false),
      completedAt: const Value(null),
      updatedAt: Value(now()),
      updatedBy: Value(await deviceId()),
    ));
  }

  Future<void> snooze(String id, Duration duration) async {
    await (db.update(db.reminders)..where((x) => x.id.equals(id))).write(RemindersCompanion(
      snoozedUntil: Value(now().add(duration)),
      updatedAt: Value(now()),
      updatedBy: Value(await deviceId()),
    ));
  }

  /// Borrado con marca: el registro queda para que la sincronización lo propague.
  Future<void> deleteReminder(String id) async {
    await (db.update(db.reminders)..where((x) => x.id.equals(id))).write(RemindersCompanion(
      deleted: const Value(true),
      snoozedUntil: const Value(null),
      updatedAt: Value(now()),
      updatedBy: Value(await deviceId()),
    ));
  }

  // ---------- Copia de seguridad (JSON) ----------

  Future<String> exportJson() async {
    final lists = await db.select(db.reminderLists).get();
    final reminders = await db.select(db.reminders).get();
    return const JsonEncoder.withIndent('  ').convert({
      'format': 'recordatorios-backup',
      'version': 1,
      'exportedAt': now().toUtc().toIso8601String(),
      'lists': [for (final l in lists) l.toJson(serializer: _isoSerializer)],
      'reminders': [for (final r in reminders) r.toJson(serializer: _isoSerializer)],
    });
  }

  /// Importa una copia. Para cada id se queda la versión con `updatedAt` más
  /// reciente (la misma regla que usará la sincronización con Drive).
  /// Devuelve cuántos registros cambiaron.
  Future<int> importJson(String source) async {
    final data = jsonDecode(source);
    if (data is! Map || data['format'] != 'recordatorios-backup') {
      throw const FormatException('No es una copia de seguridad de Recordatorios.');
    }
    var changed = 0;
    await db.transaction(() async {
      for (final raw in (data['lists'] as List? ?? const [])) {
        final incoming = ReminderList.fromJson(Map<String, dynamic>.from(raw as Map), serializer: _isoSerializer);
        final existing = await (db.select(db.reminderLists)..where((l) => l.id.equals(incoming.id))).getSingleOrNull();
        if (existing == null || incoming.updatedAt.isAfter(existing.updatedAt)) {
          await db.into(db.reminderLists).insertOnConflictUpdate(incoming);
          changed++;
        }
      }
      for (final raw in (data['reminders'] as List? ?? const [])) {
        final incoming = Reminder.fromJson(Map<String, dynamic>.from(raw as Map), serializer: _isoSerializer);
        final existing = await reminderById(incoming.id);
        if (existing == null || incoming.updatedAt.isAfter(existing.updatedAt)) {
          await db.into(db.reminders).insertOnConflictUpdate(incoming);
          changed++;
        }
      }
    });
    return changed;
  }
}

/// Fechas en ISO 8601 UTC dentro del JSON (legible y sin ambigüedad de zona).
const _isoSerializer = _IsoDateSerializer();

class _IsoDateSerializer extends ValueSerializer {
  const _IsoDateSerializer();

  static const _default = ValueSerializer.defaults();

  @override
  T fromJson<T>(dynamic json) {
    if (json is String && (_isType<T, DateTime>() || _isType<T, DateTime?>())) {
      return DateTime.parse(json).toLocal() as T;
    }
    return _default.fromJson<T>(json);
  }

  @override
  dynamic toJson<T>(T value) {
    if (value is DateTime) return value.toUtc().toIso8601String();
    return _default.toJson<T>(value);
  }

  static bool _isType<A, B>() => A == B;
}
