import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import 'edit_reminder_screen.dart';
import 'lists_screen.dart';
import 'settings_screen.dart';
import 'today_screen.dart';

/// Estructura principal: barra inferior en el teléfono, barra lateral en pantallas anchas.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  AppLifecycleListener? _lifecycle;

  static const _titles = ['Hoy', 'Listas', 'Ajustes'];

  @override
  void initState() {
    super.initState();
    final app = context.read<AppController>();
    app.openReminder = (id) async {
      final r = await app.repo.reminderById(id);
      if (r != null && mounted) await openEditor(context, reminder: r);
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _askPermissionOnce();
      // Viene del widget de escritorio con un recordatorio para abrir.
      final pending = app.pendingReminderId;
      app.pendingReminderId = null;
      if (pending != null) app.openReminder?.call(pending);
    });
    _lifecycle = AppLifecycleListener(onResume: app.onResumed);
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  /// La primera vez pide permiso de notificaciones (Android 13+).
  Future<void> _askPermissionOnce() async {
    final app = context.read<AppController>();
    if (await app.repo.getSetting('askedPermission') != null) return;
    await app.repo.setSetting('askedPermission', '1');
    await app.notifications.requestPermission();
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 720;
    const pages = [TodayScreen(), ListsScreen(), SettingsScreen()];
    const destinations = [
      (Icons.today_outlined, Icons.today, 'Hoy'),
      (Icons.list_alt_outlined, Icons.list_alt, 'Listas'),
      (Icons.settings_outlined, Icons.settings, 'Ajustes'),
    ];
    final fab = _index == 2
        ? null
        : FloatingActionButton.extended(
            icon: const Icon(Icons.add),
            label: const Text('Nuevo'),
            onPressed: () => openEditor(context),
          );

    final body = IndexedStack(index: _index, children: pages);
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: (i) => setState(() => _index = i),
              leading: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: fab == null
                    ? const SizedBox(height: 56)
                    : FloatingActionButton(
                        tooltip: 'Nuevo recordatorio',
                        onPressed: () => openEditor(context),
                        child: const Icon(Icons.add),
                      ),
              ),
              destinations: [
                for (final d in destinations)
                  NavigationRailDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: Text(d.$3)),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(
              child: Scaffold(
                appBar: AppBar(title: Text(_titles[_index])),
                body: body,
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(_titles[_index])),
      body: body,
      floatingActionButton: fab,
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final d in destinations) NavigationDestination(icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
        ],
      ),
    );
  }
}
