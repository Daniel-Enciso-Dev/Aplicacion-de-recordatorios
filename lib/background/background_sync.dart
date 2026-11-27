import 'package:flutter/foundation.dart';
import 'package:workmanager/workmanager.dart';

import '../data/database.dart';
import '../data/repository.dart';
import '../services/notification_service.dart';
import '../sync/google_auth.dart';
import '../sync/sync_service.dart';

/// Sincronización periódica en Android aunque la app esté cerrada: trae lo
/// que se hizo en otros dispositivos y reprograma los avisos del teléfono.
class BackgroundSync {
  static const _uniqueName = 'recordatorios-sync';
  static const _taskName = 'sincronizar';

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Registra la tarea (Android la corre cada ~30 minutos cuando hay internet).
  static Future<void> register() async {
    if (!supported) return;
    await Workmanager().initialize(callbackDispatcher);
    await Workmanager().registerPeriodicTask(
      _uniqueName,
      _taskName,
      frequency: const Duration(minutes: 30),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
    );
  }

  static Future<void> cancel() async {
    if (!supported) return;
    await Workmanager().cancelByUniqueName(_uniqueName);
  }
}

@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, input) async {
    final db = AppDatabase();
    try {
      final repo = Repository(db);
      final auth = AndroidGoogleAuth();
      await auth.restoreInBackground();
      if (auth.email == null) return true; // Sin sesión: nada que hacer.

      final notifications = NotificationService(repo);
      await notifications.init(); // También deja lista la zona horaria para Calendar.
      final changes = await SyncService(repo, auth, timeZone: () => notifications.timeZone).syncOnce();
      if (changes > 0) await notifications.rescheduleAll();
      return true;
    } on SignInFailure {
      return true; // Hay que volver a entrar desde la app; reintentar no ayuda.
    } catch (e) {
      if (SyncService.isExpiredSession(e)) return true;
      return false; // Error de red u otro: Android lo reintenta más tarde.
    } finally {
      await db.close();
    }
  });
}
