import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

/// Listas para agrupar recordatorios (Personal, Trabajo...).
@DataClassName('ReminderList')
class ReminderLists extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// Color ARGB, por ejemplo 0xFF2196F3.
  IntColumn get color => integer()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get updatedBy => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Un recordatorio. Los campos `updatedAt`, `updatedBy` y `deleted` existen
/// para la sincronización con Google Drive (etapas 2 y 3): cada cambio guarda
/// cuándo y en qué dispositivo se hizo, y un borrado es solo una marca.
class Reminders extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get notes => text().withDefault(const Constant(''))();

  /// Fecha y hora del aviso; null si el recordatorio no tiene hora.
  DateTimeColumn get dueAt => dateTime().nullable()();

  /// Zona horaria IANA en la que se creó la hora (p. ej. America/Mexico_City).
  TextColumn get timeZone => text().withDefault(const Constant(''))();

  /// none, daily, weekly, monthly o yearly.
  TextColumn get repeat => text().withDefault(const Constant('none'))();

  /// Días de la semana para `weekly`: bit 0 = lunes ... bit 6 = domingo.
  IntColumn get weekdays => integer().withDefault(const Constant(0))();
  TextColumn get listId => text().nullable()();

  /// 0 = normal, 1 = alta.
  IntColumn get priority => integer().withDefault(const Constant(0))();
  BoolColumn get completed => boolean().withDefault(const Constant(false))();
  DateTimeColumn get completedAt => dateTime().nullable()();

  /// Aviso extra cuando el usuario pospone desde la notificación.
  DateTimeColumn get snoozedUntil => dateTime().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  TextColumn get updatedBy => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Ajustes locales de este dispositivo (id del dispositivo, tema...).
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [ReminderLists, Reminders, Settings])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(
        executor ??
            driftDatabase(
              name: 'recordatorios',
              // La sincronización en segundo plano de Android abre la misma base.
              native: const DriftNativeOptions(shareAcrossIsolates: true),
            ),
      );

  @override
  int get schemaVersion => 1;
}
