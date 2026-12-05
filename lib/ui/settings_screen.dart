import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import '../ui/format.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool? _notificationsOn;
  bool? _exactOn;

  bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isWindows => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    if (!_isAndroid) return;
    final n = context.read<AppController>().notifications;
    final on = await n.notificationsEnabled();
    final exact = await n.exactAlarmsAllowed();
    if (!mounted) return;
    setState(() {
      _notificationsOn = on;
      _exactOn = exact;
    });
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copyBackup() async {
    final json = await context.read<AppController>().repo.exportJson();
    await Clipboard.setData(ClipboardData(text: json));
    _say('Copia de seguridad copiada al portapapeles. Pégala en una nota o archivo.');
  }

  Future<void> _pasteBackup() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    if (text.trim().isEmpty) {
      _say('El portapapeles está vacío.');
      return;
    }
    try {
      if (!mounted) return;
      final changed = await context.read<AppController>().repo.importJson(text);
      _say(changed == 0 ? 'No había nada nuevo en la copia.' : 'Copia importada: $changed cambios.');
    } on FormatException catch (e) {
      _say(e.message);
    } catch (_) {
      _say('No se pudo leer la copia de seguridad.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final scheme = Theme.of(context).colorScheme;
    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Text(text, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: scheme.primary)),
    );

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        header('Cuenta y sincronización'),
        const AccountSection(),
        header('Avisos'),
        ListTile(
          leading: const Icon(Icons.snooze),
          title: const Text('Posponer'),
          trailing: DropdownButton<int>(
            value: app.snoozeMinutes,
            underline: const SizedBox.shrink(),
            items: const [
              DropdownMenuItem(value: 5, child: Text('5 minutos')),
              DropdownMenuItem(value: 10, child: Text('10 minutos')),
              DropdownMenuItem(value: 15, child: Text('15 minutos')),
              DropdownMenuItem(value: 30, child: Text('30 minutos')),
              DropdownMenuItem(value: 60, child: Text('1 hora')),
            ],
            onChanged: (v) => app.setSnoozeMinutes(v ?? 10),
          ),
        ),
        if (_isAndroid) ...[
          ListTile(
            leading: Icon(_notificationsOn == true ? Icons.notifications_active : Icons.notifications_off_outlined),
            title: const Text('Permiso de notificaciones'),
            subtitle: Text(_notificationsOn == true ? 'Permitido' : 'Sin permiso: no verás los avisos'),
            trailing: _notificationsOn == true
                ? null
                : FilledButton.tonal(
                    onPressed: () async {
                      await app.notifications.requestPermission();
                      await _refreshPermissions();
                    },
                    child: const Text('Permitir'),
                  ),
          ),
          ListTile(
            leading: const Icon(Icons.alarm),
            title: const Text('Alarmas exactas'),
            subtitle: Text(
              _exactOn == true
                  ? 'Permitido: los avisos suenan a la hora justa'
                  : 'Sin permiso: Android puede retrasar los avisos unos minutos',
            ),
            trailing: _exactOn == true
                ? null
                : FilledButton.tonal(
                    onPressed: () async {
                      await app.notifications.requestExactAlarms();
                      await _refreshPermissions();
                    },
                    child: const Text('Permitir'),
                  ),
          ),
        ],
        if (_isWindows)
          SwitchListTile(
            secondary: const Icon(Icons.power_settings_new),
            title: const Text('Iniciar con Windows'),
            subtitle: const Text(
              'Al cerrar la ventana, la app sigue en la bandeja del sistema (junto al reloj) '
              'para sincronizar. Para cerrarla del todo: clic derecho en su ícono > Salir.',
            ),
            value: app.startWithWindows,
            onChanged: app.setStartWithWindows,
          ),
        if (_isWindows) ...[
          SwitchListTile(
            secondary: const Icon(Icons.widgets_outlined),
            title: const Text('Al iniciar, mostrar solo el widget'),
            subtitle: const Text(
              'En vez de la ventana completa se abre una ventanita en la esquina superior derecha '
              'con los pendientes de hoy. Se mueve arrastrando su barra de arriba.',
            ),
            value: app.widgetOnStart,
            onChanged: app.startWithWindows ? app.setWidgetOnStart : null,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.push_pin_outlined),
            title: const Text('Widget siempre encima'),
            subtitle: const Text('El widget se queda visible sobre las demás ventanas.'),
            value: app.widgetOnTop,
            onChanged: app.setWidgetOnTop,
          ),
          ListTile(
            leading: const Icon(Icons.picture_in_picture_alt_outlined),
            title: const Text('Widget de escritorio'),
            subtitle: const Text('También desde el ícono de la bandeja: clic derecho > Mostrar widget.'),
            trailing: FilledButton.tonal(onPressed: app.showDesktopWidget, child: const Text('Mostrar')),
          ),
        ],
        header('Apariencia'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('Sistema'), icon: Icon(Icons.brightness_auto)),
              ButtonSegment(value: ThemeMode.light, label: Text('Claro'), icon: Icon(Icons.light_mode)),
              ButtonSegment(value: ThemeMode.dark, label: Text('Oscuro'), icon: Icon(Icons.dark_mode)),
            ],
            selected: {app.themeMode},
            onSelectionChanged: (s) => app.setThemeMode(s.first),
          ),
        ),
        header('Copia de seguridad'),
        ListTile(
          leading: const Icon(Icons.copy_all_outlined),
          title: const Text('Copiar copia de seguridad'),
          subtitle: const Text('Copia todos tus recordatorios en formato JSON'),
          onTap: _copyBackup,
        ),
        ListTile(
          leading: const Icon(Icons.content_paste_go_outlined),
          title: const Text('Importar desde el portapapeles'),
          subtitle: const Text('Fusiona una copia: gana la versión más reciente de cada recordatorio'),
          onTap: _pasteBackup,
        ),
      ],
    );
  }
}

/// Cuenta de Google y estado de la sincronización con Drive.
class AccountSection extends StatelessWidget {
  const AccountSection({super.key});

  @override
  Widget build(BuildContext context) {
    final sync = context.read<AppController>().sync;
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: sync,
      builder: (context, _) {
        final error = sync.lastError == null
            ? null
            : Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(sync.lastError!, style: TextStyle(color: scheme.error)),
              );
        if (!sync.configured) {
          return const ListTile(
            enabled: false,
            leading: Icon(Icons.cloud_off_outlined),
            title: Text('Sincronización no disponible'),
            subtitle: Text(
              'Esta versión se compiló sin los datos de Google. '
              'Los recordatorios se guardan solo en este dispositivo.',
            ),
          );
        }
        if (!sync.signedIn) {
          return Column(
            children: [
              ListTile(
                leading: const Icon(Icons.cloud_outlined),
                title: const Text('Sincronizar con Google Drive'),
                subtitle: Text(
                  sync.signingIn
                      ? 'Termina de entrar en la ventana de Google que se abrió.'
                      : 'Tus recordatorios se guardan en una carpeta oculta de tu Drive '
                            'y aparecen en todos tus dispositivos.',
                ),
                trailing: sync.signingIn
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                          const SizedBox(width: 8),
                          TextButton(onPressed: sync.cancelSignIn, child: const Text('Cancelar')),
                        ],
                      )
                    : FilledButton(onPressed: sync.signIn, child: const Text('Iniciar sesión')),
              ),
              ?error,
            ],
          );
        }
        final last = sync.lastSync;
        final status = sync.syncing
            ? 'Sincronizando...'
            : last == null
            ? 'Todavía no se sincroniza'
            : 'Última sincronización: ${formatDue(last, DateTime.now())}';
        return Column(
          children: [
            ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(sync.email ?? 'Cuenta de Google'),
              subtitle: Text(status),
              trailing: PopupMenuButton<String>(
                tooltip: 'Opciones de la cuenta',
                onSelected: (v) async {
                  if (v == 'out') await sync.signOut();
                },
                itemBuilder: (_) => const [PopupMenuItem(value: 'out', child: Text('Cerrar sesión'))],
              ),
            ),
            ListTile(
              leading: const Icon(Icons.sync),
              title: const Text('Sincronizar ahora'),
              subtitle: const Text('También se sincroniza sola cada rato, aunque la app esté cerrada.'),
              enabled: !sync.syncing,
              onTap: sync.syncNow,
            ),
            if (sync.hasCalendar)
              const ListTile(
                leading: Icon(Icons.event_available_outlined),
                title: Text('Google Calendar conectado'),
                subtitle: Text(
                  'Tus recordatorios con fecha aparecen en el calendario "Recordatorios". '
                  'Los completados se quitan.',
                ),
              )
            else
              ListTile(
                leading: const Icon(Icons.event_outlined),
                title: const Text('Ver en Google Calendar'),
                subtitle: const Text('Crea el calendario "Recordatorios" con un evento por recordatorio.'),
                trailing: sync.signingIn
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : FilledButton.tonal(onPressed: sync.connectCalendar, child: const Text('Conectar')),
              ),
            if (sync.calendarError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(sync.calendarError!, style: TextStyle(color: scheme.error)),
              ),
            ?error,
          ],
        );
      },
    );
  }
}
