import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../data/repository.dart';
import 'calendar_sync.dart';
import 'drive_store.dart';
import 'google_auth.dart';

/// Sincroniza con Google Drive: cada dispositivo sube su archivo
/// `device-<id>.json` y fusiona los de los demás (gana el cambio más reciente
/// de cada recordatorio).
class SyncService extends ChangeNotifier {
  SyncService(
    this.repo,
    this.auth, {
    RemoteStore Function(http.Client client)? storeFactory,
    CalendarTarget Function(http.Client client)? calendarFactory,
    String Function()? timeZone,
  }) : _storeFactory = storeFactory ?? DriveStore.new,
       _calendarFactory = calendarFactory ?? GoogleCalendarTarget.new,
       _timeZone = timeZone ?? (() => 'UTC');

  final Repository repo;
  final GoogleAuth auth;
  final RemoteStore Function(http.Client client) _storeFactory;
  final CalendarTarget Function(http.Client client) _calendarFactory;
  final String Function() _timeZone;

  /// Último problema al copiar a Google Calendar (no frena la sincronización con Drive).
  String? calendarError;
  bool get hasCalendar => auth.hasCalendar;

  bool syncing = false;
  bool signingIn = false;
  DateTime? lastSync;
  String? lastError;

  Timer? _debounce;
  Timer? _periodic;
  bool _dirtyWhileSyncing = false;

  bool get configured => auth.configured;
  bool get signedIn => auth.email != null;
  String? get email => auth.email;

  Future<void> start() async {
    final last = await repo.getSetting('lastSync');
    lastSync = last == null ? null : DateTime.tryParse(last);
    try {
      await auth.restore();
    } catch (_) {
      // Sin sesión: el usuario puede volver a entrar desde Ajustes.
    }
    _periodic = Timer.periodic(const Duration(minutes: 15), (_) => syncNow());
    notifyListeners();
    if (signedIn) unawaited(syncNow());
  }

  int _signInAttempt = 0;

  Future<void> signIn() async {
    final attempt = ++_signInAttempt;
    signingIn = true;
    lastError = null;
    notifyListeners();
    String? error;
    try {
      await auth.signIn();
    } on SignInFailure catch (e) {
      error = e.message;
    } catch (e) {
      error = 'No se pudo iniciar sesión: $e';
    }
    // Si el usuario canceló o empezó otro intento, este ya no manda.
    if (attempt != _signInAttempt && !signedIn) return;
    signingIn = false;
    lastError = signedIn ? null : error;
    notifyListeners();
    if (signedIn) await syncNow();
  }

  /// Deja de esperar al navegador (por ejemplo, si Google bloqueó el acceso).
  void cancelSignIn() {
    if (!signingIn) return;
    _signInAttempt++;
    signingIn = false;
    notifyListeners();
  }

  Future<void> signOut() async {
    await auth.signOut();
    lastError = null;
    notifyListeners();
  }

  /// Programa una sincronización unos segundos después de un cambio local.
  void scheduleSoon() {
    if (!signedIn) return;
    if (syncing) {
      _dirtyWhileSyncing = true;
      return;
    }
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 5), syncNow);
  }

  Future<void> syncNow() async {
    if (!signedIn || syncing) return;
    syncing = true;
    _dirtyWhileSyncing = false;
    notifyListeners();
    try {
      await syncOnce();
      lastError = null;
    } on SignInFailure catch (e) {
      lastError = e.message;
    } catch (e) {
      if (isExpiredSession(e)) {
        lastError = GoogleAuth.signInAgainMessage;
        await auth.signOut();
      } else {
        lastError = 'No se pudo sincronizar. Se reintentará más tarde. ($e)';
      }
    } finally {
      syncing = false;
      notifyListeners();
    }
    // Lo que se cambió mientras se sincronizaba se sube en la siguiente vuelta.
    if (_dirtyWhileSyncing) scheduleSoon();
  }

  /// Sincroniza una vez sin tocar el estado de la pantalla. La usa también la
  /// tarea en segundo plano de Android. Devuelve cuántos cambios llegaron.
  Future<int> syncOnce() async {
    final store = _storeFactory(await auth.authorizedClient());
    final changes = await runSync(store);
    lastSync = repo.now();
    await repo.setSetting('lastSync', lastSync!.toIso8601String());
    await _pushCalendar(store);
    return changes;
  }

  /// Copia los recordatorios a Google Calendar si hay permiso.
  Future<void> _pushCalendar(RemoteStore store) async {
    if (!auth.hasCalendar) return;
    try {
      final target = _calendarFactory(await auth.authorizedClient(calendar: true));
      await CalendarSync(repo, timeZone: _timeZone()).push(target, shared: store);
      calendarError = null;
    } on SignInFailure catch (e) {
      calendarError = e.message;
    } on CalendarMissing {
      calendarError = null; // Se vuelve a crear en la siguiente vuelta.
      scheduleSoon();
    } catch (e) {
      calendarError = 'No se pudo copiar a Google Calendar. Se reintentará más tarde. ($e)';
    }
  }

  /// Pide el permiso de Calendar y copia todo enseguida.
  Future<void> connectCalendar() async {
    signingIn = true;
    calendarError = null;
    notifyListeners();
    try {
      await auth.connectCalendar();
    } on SignInFailure catch (e) {
      calendarError = e.message;
    } catch (e) {
      calendarError = 'No se pudo conectar Google Calendar: $e';
    } finally {
      signingIn = false;
      notifyListeners();
    }
    if (auth.hasCalendar) {
      await syncNow();
    } else if (calendarError == null && signedIn) {
      calendarError = 'Google no dio el permiso de Calendar. Pulsa Conectar otra vez y, en la página de Google, '
          'marca la casilla de Google Calendar antes de Continuar.';
      notifyListeners();
    }
  }

  /// True si Google ya no acepta la sesión guardada (token revocado o vencido).
  static bool isExpiredSession(Object error) {
    final text = error.toString();
    return text.contains('invalid_grant') || text.contains('invalid_token');
  }

  /// Un ciclo de sincronización: baja y fusiona lo de los demás, y sube lo
  /// propio. Devuelve cuántos cambios de otros dispositivos se aplicaron.
  @visibleForTesting
  Future<int> runSync(RemoteStore store) async {
    var changes = 0;
    final myName = 'device-${await repo.deviceId()}.json';
    final files = await store.list();

    for (final f in files.where((f) => f.name.startsWith('device-') && f.name != myName)) {
      final seenKey = 'seen:${f.id}';
      final seen = await repo.getSetting(seenKey);
      if (seen != null && !f.modifiedTime.isAfter(DateTime.parse(seen))) continue;
      try {
        changes += await repo.importJson(await store.download(f.id));
      } on FormatException {
        // Un archivo dañado no debe frenar al resto.
      }
      await repo.setSetting(seenKey, f.modifiedTime.toIso8601String());
    }
    await repo.dedupeListsByName();

    final content = await repo.exportJson(includeTimestamp: false);
    final hash = sha256.convert(utf8.encode(content)).toString();
    final mine = files.where((f) => f.name == myName).firstOrNull;
    if (mine == null || hash != await repo.getSetting('uploadedHash')) {
      await store.upload(myName, content, existingId: mine?.id);
      await repo.setSetting('uploadedHash', hash);
    }
    return changes;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _periodic?.cancel();
    super.dispose();
  }
}
