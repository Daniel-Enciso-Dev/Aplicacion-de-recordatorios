import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:recordatorios/data/database.dart';
import 'package:recordatorios/data/repository.dart';
import 'package:http/http.dart' as http;
import 'package:recordatorios/services/notification_service.dart';
import 'package:recordatorios/sync/drive_store.dart';
import 'package:recordatorios/sync/google_auth.dart';

AppDatabase memoryDb() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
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

/// Cuenta de Google falsa.
class FakeAuth implements GoogleAuth {
  FakeAuth({this.signedInAs});
  String? signedInAs;

  @override
  bool get configured => true;
  @override
  String? get email => signedInAs;
  @override
  Future<void> restore() async {}
  @override
  Future<void> signIn() async => signedInAs = 'daniel@example.com';
  @override
  Future<void> signOut() async => signedInAs = null;
  bool calendar = false;
  @override
  bool get hasCalendar => signedInAs != null && calendar;
  @override
  Future<void> connectCalendar() async => calendar = true;
  @override
  Future<http.Client> authorizedClient({bool calendar = false}) async => http.Client();
}

/// Carpeta de Drive en memoria compartida entre "dispositivos".
class MemoryStore implements RemoteStore {
  final files = <String, ({String name, String content, DateTime modified})>{};
  var _clock = DateTime.utc(2026, 11, 27);
  var _ids = 0;
  int uploads = 0;

  @override
  Future<List<RemoteFile>> list() async => [
    for (final e in files.entries) RemoteFile(id: e.key, name: e.value.name, modifiedTime: e.value.modified),
  ];

  @override
  Future<String> download(String id) async => files[id]!.content;

  @override
  Future<void> upload(String name, String content, {String? existingId}) async {
    uploads++;
    _clock = _clock.add(const Duration(seconds: 1));
    files[existingId ?? 'file${_ids++}'] = (name: name, content: content, modified: _clock);
  }

  @override
  Future<String?> readNamed(String name) async =>
      files.values.where((f) => f.name == name).map((f) => f.content).firstOrNull;

  @override
  Future<void> writeNamed(String name, String content) async {
    final id = files.entries.where((e) => e.value.name == name).map((e) => e.key).firstOrNull;
    await upload(name, content, existingId: id);
  }
}
