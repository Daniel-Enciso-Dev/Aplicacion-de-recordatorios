import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import '../services/desktop_widget.dart';
import 'today_screen.dart';

/// Widget de escritorio de Windows: ventanita sin marco en la esquina con los
/// pendientes de hoy. Se mueve arrastrando la barra de arriba.
class DesktopWidgetScreen extends StatelessWidget {
  const DesktopWidgetScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(border: Border.all(color: scheme.outlineVariant)),
        child: Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => DesktopWidget.startDragging(),
              child: Container(
                color: scheme.primaryContainer,
                padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                child: Row(
                  children: [
                    Icon(Icons.today, size: 20, color: scheme.onPrimaryContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Recordatorios',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w700, color: scheme.onPrimaryContainer),
                      ),
                    ),
                    _HeaderButton(
                      tooltip: app.widgetOnTop ? 'Dejar de mostrar encima' : 'Mostrar siempre encima',
                      icon: app.widgetOnTop ? Icons.push_pin : Icons.push_pin_outlined,
                      onPressed: () => app.setWidgetOnTop(!app.widgetOnTop),
                    ),
                    _HeaderButton(tooltip: 'Sincronizar', icon: Icons.sync, onPressed: app.sync.syncNow),
                    _HeaderButton(tooltip: 'Abrir la app', icon: Icons.open_in_full, onPressed: app.openFullApp),
                    _HeaderButton(tooltip: 'Cerrar widget', icon: Icons.close, onPressed: DesktopWidget.hide),
                  ],
                ),
              ),
            ),
            Expanded(
              child: TodayScreen(compact: true, onOpen: (r) => app.openFullApp(reminderId: r.id)),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.tooltip, required this.icon, required this.onPressed});

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    visualDensity: VisualDensity.compact,
    iconSize: 18,
    color: Theme.of(context).colorScheme.onPrimaryContainer,
    icon: Icon(icon),
    onPressed: onPressed,
  );
}
