import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'data/database.dart';
import 'data/repository.dart';
import 'logic/schedule.dart';
import 'background/background_sync.dart';
import 'services/desktop_widget.dart';
import 'services/notification_service.dart';
import 'services/windows_startup.dart';
import 'sync/sync_service.dart';

/// Estado global de la app: datos, ajustes y avisos.
class AppController extends ChangeNotifier {
  AppController(this.repo, this.notifications, this.sync, {this.widgetMode = false});

  final Repository repo;
  final NotificationService notifications;
  final SyncService sync;
  final navigatorKey = GlobalKey<NavigatorState>();

  ThemeMode themeMode = ThemeMode.system;
  int snoozeMinutes = 10;
  bool startWithWindows = true;

  /// Windows: la ventana está como widget de escritorio (pequeña, en la esquina).
  bool widgetMode;

  /// Windows: al iniciar sesión se abre solo el widget en vez de la ventana.
  bool widgetOnStart = false;

  /// Windows: el widget se queda encima de las demás ventanas.
  bool widgetOnTop = false;

  /// Recordatorio que hay que abrir cuando la ventana completa esté lista.
  String? pendingReminderId;

  StreamSubscription<List<Reminder>>? _sub;
  StreamSubscription<List<ReminderList>>? _listsSub;
  Timer? _debounce;

  /// Se usa al abrir un recordatorio desde una notificación.
  void Function(String reminderId)? openReminder;

  String get timeZone => notifications.timeZone;

  Future<void> start() async {
    await repo.deviceId();
    await repo.ensureDefaults();
    themeMode = switch (await repo.getSetting('themeMode')) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    snoozeMinutes = int.tryParse(await repo.getSetting('snoozeMinutes') ?? '') ?? 10;

    notifications.onAction = _onAlertAction;
    await notifications.init();
    // Reprograma los avisos cada vez que cambian los recordatorios
    // y avisa a la sincronización para subir los cambios.
    _sub = repo.watchReminders().listen((_) {
      _scheduleSoon();
      sync.scheduleSoon();
    });
    _listsSub = repo.watchLists().listen((_) => sync.scheduleSoon());
    await sync.start();
    await _startBackgroundWork();
    notifyListeners();
  }

  /// Android: tarea periódica que sincroniza con la app cerrada.
  /// Windows: arrancar con el sistema, oculta en la bandeja.
  Future<void> _startBackgroundWork() async {
    try {
      if (BackgroundSync.supported) await BackgroundSync.register();
      if (WindowsStartup.supported) {
        startWithWindows = await repo.getSetting('startWithWindows') != '0';
        widgetOnStart = await repo.getSetting('widgetOnStart') == '1';
        widgetOnTop = await repo.getSetting('widgetOnTop') == '1';
        DesktopWidget.onModeChanged((widget) {
          widgetMode = widget;
          notifyListeners();
        });
        await DesktopWidget.setAlwaysOnTop(widgetOnTop);
        // Se vuelve a escribir siempre por si la app cambió de carpeta.
        if (startWithWindows) await WindowsStartup.setEnabled(true, widget: widgetOnStart);
      }
    } catch (_) {
      // Si falla, la app sigue funcionando; solo sincroniza mientras está abierta.
    }
  }

  Future<void> setStartWithWindows(bool enabled) async {
    startWithWindows = enabled;
    notifyListeners();
    await repo.setSetting('startWithWindows', enabled ? '1' : '0');
    await WindowsStartup.setEnabled(enabled, widget: widgetOnStart);
  }

  Future<void> setWidgetOnStart(bool enabled) async {
    widgetOnStart = enabled;
    notifyListeners();
    await repo.setSetting('widgetOnStart', enabled ? '1' : '0');
    if (startWithWindows) await WindowsStartup.setEnabled(true, widget: enabled);
  }

  Future<void> setWidgetOnTop(bool enabled) async {
    widgetOnTop = enabled;
    notifyListeners();
    await repo.setSetting('widgetOnTop', enabled ? '1' : '0');
    await DesktopWidget.setAlwaysOnTop(enabled);
  }

  Future<void> showDesktopWidget() async {
    widgetMode = true;
    notifyListeners();
    await DesktopWidget.show();
  }

  /// Del widget a la ventana completa; si [reminderId] viene, lo abre ahí.
  Future<void> openFullApp({String? reminderId}) async {
    pendingReminderId = reminderId;
    widgetMode = false;
    notifyListeners();
    await DesktopWidget.openApp();
  }

  void _scheduleSoon() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 600), () => notifications.rescheduleAll());
  }

  Future<void> _onAlertAction(AlertAction action, String reminderId) async {
    switch (action) {
      case AlertAction.complete:
        await repo.complete(reminderId);
        _toast('Recordatorio completado');
      case AlertAction.snooze:
        await repo.snooze(reminderId, Duration(minutes: snoozeMinutes));
        _toast('Pospuesto $snoozeMinutes minutos');
      case AlertAction.open:
        if (widgetMode) {
          await openFullApp(reminderId: reminderId);
        } else {
          openReminder?.call(reminderId);
        }
    }
  }

  void _toast(String text) {
    final context = navigatorKey.currentContext;
    if (context == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    await repo.setSetting('themeMode', switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      _ => 'system',
    });
  }

  Future<void> setSnoozeMinutes(int minutes) async {
    snoozeMinutes = minutes;
    notifyListeners();
    await repo.setSetting('snoozeMinutes', '$minutes');
  }

  /// Al volver a la app se sincroniza para traer lo hecho en otros dispositivos.
  void onResumed() => sync.syncNow();

  @override
  void dispose() {
    sync.dispose();
    _sub?.cancel();
    _listsSub?.cancel();
    _debounce?.cancel();
    super.dispose();
  }
}
