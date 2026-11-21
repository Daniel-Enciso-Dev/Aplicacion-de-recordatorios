import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:recordatorios/data/database.dart';
import 'package:recordatorios/data/repository.dart';
import 'package:recordatorios/services/notification_service.dart';

AppDatabase memoryDb() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return     AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
}

/// Servicio de avisos que no toca el sistema operativo; cuenta reprogramaciones.
class FakeNotificationService extends NotificationService {
  FakeNotificationService(super.repo);

  int reschedules = 0;

  @override
  Future<void> init() async => timeZone = 'America/Mexico_City';

  @override
  Future<void> rescheduleAll() async => reschedules++;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<bool> notificationsEnabled() async => true;

  @override
  Future<bool> exactAlarmsAllowed() async => true;
}

Repository repoAt(AppDatabase db, DateTime now) => Repository(db, clock: () => now);
