import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import '../data/database.dart';
import '../logic/recurrence.dart';
import 'edit_reminder_screen.dart';
import 'format.dart';

/// Fila de un recordatorio: casilla para completar, título, fecha y lista.
class ReminderTile extends StatelessWidget {
  const ReminderTile({super.key, required this.reminder, required this.lists, this.onTap, this.dense = false});

  final Reminder reminder;
  final Map<String, ReminderList> lists;

  /// Si se da, reemplaza abrir el editor (el widget de escritorio abre la app).
  final VoidCallback? onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    final scheme = Theme.of(context).colorScheme;
    final now = app.repo.now();
    final r = reminder;
    final list = r.listId == null ? null : lists[r.listId];
    final overdue = !r.completed && r.dueAt != null && r.dueAt!.isBefore(now);
    final repeats = Repeat.fromCode(r.repeat) != Repeat.none;

    final details = <InlineSpan>[
      if (r.dueAt != null)
        TextSpan(
          text: formatDue(r.dueAt!, now),
          style: TextStyle(color: overdue ? scheme.error : null, fontWeight: overdue ? FontWeight.w600 : null),
        ),
      if (repeats) ...[
        const TextSpan(text: '  '),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Icon(Icons.repeat, size: 14, color: scheme.onSurfaceVariant),
        ),
      ],
      if (list != null) ...[
        TextSpan(text: r.dueAt != null || repeats ? '  ·  ' : ''),
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: Color(list.color), shape: BoxShape.circle),
          ),
        ),
        TextSpan(text: ' ${list.name}'),
      ],
    ];

    return ListTile(
      leading: Checkbox(
        value: r.completed,
        shape: const CircleBorder(),
        onChanged: (done) async {
          if (done ?? false) {
            await app.repo.complete(r.id);
            if (repeats && context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(const SnackBar(content: Text('Hecho. Pasó a su próxima fecha.')));
            }
          } else {
            await app.repo.uncomplete(r.id);
          }
        },
      ),
      title: Text(
        r.title,
        style: r.completed ? TextStyle(decoration: TextDecoration.lineThrough, color: scheme.onSurfaceVariant) : null,
      ),
      subtitle: details.isEmpty ? null : Text.rich(TextSpan(children: details)),
      trailing: r.priority > 0 ? Icon(Icons.priority_high, color: scheme.error) : null,
      dense: dense,
      onTap: onTap ?? () => openEditor(context, reminder: r),
    );
  }
}
