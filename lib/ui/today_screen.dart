import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import '../data/database.dart';
import 'format.dart';
import 'reminder_tile.dart';

/// Pantalla "Hoy": recordatorios vencidos, de hoy y de mañana.
class TodayScreen extends StatelessWidget {
  const TodayScreen({super.key, this.compact = false, this.onOpen});

  /// Versión chica para el widget de escritorio de Windows.
  final bool compact;

  /// Si se da, tocar un recordatorio llama a esto en vez de abrir el editor.
  final void Function(Reminder reminder)? onOpen;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    return StreamBuilder<List<ReminderList>>(
      stream: app.repo.watchLists(),
      builder: (context, listsSnap) {
        final lists = {for (final l in listsSnap.data ?? const <ReminderList>[]) l.id: l};
        return StreamBuilder<List<Reminder>>(
          stream: app.repo.watchReminders(),
          builder: (context, snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final now = app.repo.now();
            final today = dayOf(now);
            final tomorrow = today.add(const Duration(days: 1));
            final overdue = <Reminder>[], forToday = <Reminder>[], forTomorrow = <Reminder>[];
            for (final r in snap.data!) {
              if (r.completed || r.dueAt == null) continue;
              final day = dayOf(r.dueAt!);
              if (r.dueAt!.isBefore(now) && day.isBefore(today)) {
                overdue.add(r);
              } else if (day == today) {
                forToday.add(r);
              } else if (day == tomorrow) {
                forTomorrow.add(r);
              }
            }
            if (overdue.isEmpty && forToday.isEmpty && forTomorrow.isEmpty) {
              return _EmptyState(compact: compact);
            }
            return ListView(
              padding: EdgeInsets.only(bottom: compact ? 8 : 88),
              children: [
                ..._section(context, 'Vencidos', overdue, lists, error: true),
                ..._section(context, 'Hoy', forToday, lists),
                ..._section(context, 'Mañana', forTomorrow, lists),
              ],
            );
          },
        );
      },
    );
  }

  List<Widget> _section(
    BuildContext context,
    String title,
    List<Reminder> items,
    Map<String, ReminderList> lists, {
    bool error = false,
  }) {
    if (items.isEmpty) return const [];
    final scheme = Theme.of(context).colorScheme;
    return [
      Padding(
        padding: EdgeInsets.fromLTRB(16, compact ? 12 : 20, 16, 4),
        child: Text(
          '$title (${items.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(color: error ? scheme.error : scheme.primary),
        ),
      ),
      for (final r in items)
        ReminderTile(
          key: ValueKey(r.id),
          reminder: r,
          lists: lists,
          dense: compact,
          onTap: onOpen == null ? null : () => onOpen!(r),
        ),
    ];
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle_outline, size: compact ? 48 : 64, color: scheme.primary),
            const SizedBox(height: 12),
            Text(
              'Nada pendiente para hoy ni mañana',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (!compact) ...[
              const SizedBox(height: 4),
              Text('Toca "Nuevo" para crear un recordatorio.', style: TextStyle(color: scheme.onSurfaceVariant)),
            ],
          ],
        ),
      ),
    );
  }
}
