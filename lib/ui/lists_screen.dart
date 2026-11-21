import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import '../data/database.dart';
import '../data/repository.dart';
import 'edit_reminder_screen.dart';
import 'reminder_tile.dart';

const _all = '__all__';
const _none = '__none__';

/// Pantalla "Listas". En pantallas anchas (Windows) muestra las listas y los
/// recordatorios lado a lado; en el teléfono, una lista lleva a la otra.
class ListsScreen extends StatefulWidget {
  const ListsScreen({super.key});

  @override
  State<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends State<ListsScreen> {
  String _selected = _all;

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    return StreamBuilder<List<ReminderList>>(
      stream: app.repo.watchLists(),
      builder: (context, listsSnap) {
        final lists = listsSnap.data ?? const <ReminderList>[];
        return StreamBuilder<List<Reminder>>(
          stream: app.repo.watchReminders(),
          builder: (context, snap) {
            final reminders = snap.data ?? const <Reminder>[];
            final wide = MediaQuery.sizeOf(context).width >= 720;
            final selected = _selected == _all || _selected == _none || lists.any((l) => l.id == _selected)
                ? _selected
                : _all;
            final panel = _ListsPanel(
              lists: lists,
              reminders: reminders,
              selected: wide ? selected : null,
              onSelect: (key) {
                if (wide) {
                  setState(() => _selected = key);
                } else {
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text(_titleFor(key, lists))),
                      body: ListDetail(selection: key),
                      floatingActionButton: _NewButton(listId: _listIdFor(key)),
                    ),
                  ));
                }
              },
            );
            if (!wide) return panel;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 300, child: panel),
                const VerticalDivider(width: 1),
                Expanded(child: ListDetail(key: ValueKey(selected), selection: selected)),
              ],
            );
          },
        );
      },
    );
  }
}

String _titleFor(String key, List<ReminderList> lists) {
  if (key == _all) return 'Todos';
  if (key == _none) return 'Sin lista';
  return lists.where((l) => l.id == key).firstOrNull?.name ?? 'Lista';
}

String? _listIdFor(String key) => key == _all || key == _none ? null : key;

class _NewButton extends StatelessWidget {
  const _NewButton({this.listId});

  final String? listId;

  @override
  Widget build(BuildContext context) => FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: const Text('Nuevo'),
        onPressed: () => openEditor(context, listId: listId),
      );
}

class _ListsPanel extends StatelessWidget {
  const _ListsPanel({
    required this.lists,
    required this.reminders,
    required this.selected,
    required this.onSelect,
  });

  final List<ReminderList> lists;
  final List<Reminder> reminders;
  final String? selected;
  final ValueChanged<String> onSelect;

  int _pending(bool Function(Reminder r) test) => reminders.where((r) => !r.completed && test(r)).length;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.only(bottom: 88),
      children: [
        ListTile(
          leading: const Icon(Icons.inbox_outlined),
          title: const Text('Todos'),
          trailing: Text('${_pending((_) => true)}'),
          selected: selected == _all,
          onTap: () => onSelect(_all),
        ),
        ListTile(
          leading: const Icon(Icons.label_off_outlined),
          title: const Text('Sin lista'),
          trailing: Text('${_pending((r) => r.listId == null)}'),
          selected: selected == _none,
          onTap: () => onSelect(_none),
        ),
        const Divider(),
        for (final l in lists)
          ListTile(
            leading: Icon(Icons.circle, color: Color(l.color)),
            title: Text(l.name),
            selected: selected == l.id,
            onTap: () => onSelect(l.id),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('${_pending((r) => r.listId == l.id)}'),
                PopupMenuButton<String>(
                  tooltip: 'Opciones de la lista',
                  onSelected: (action) async {
                    final repo = context.read<AppController>().repo;
                    if (action == 'edit') {
                      await showListDialog(context, list: l);
                    } else if (action == 'delete') {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (context) => AlertDialog(
                          title: Text('¿Borrar la lista "${l.name}"?'),
                          content: const Text('Sus recordatorios no se borran: pasan a "Sin lista".'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
                            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Borrar')),
                          ],
                        ),
                      );
                      if (ok == true) await repo.deleteList(l.id);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Renombrar o cambiar color')),
                    PopupMenuItem(value: 'delete', child: Text('Borrar lista')),
                  ],
                ),
              ],
            ),
          ),
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('Nueva lista'),
          onTap: () => showListDialog(context),
        ),
      ],
    );
  }
}

/// Diálogo para crear o editar una lista (nombre y color).
Future<void> showListDialog(BuildContext context, {ReminderList? list}) async {
  final repo = context.read<AppController>().repo;
  final name = TextEditingController(text: list?.name ?? '');
  var color = list?.color ?? listColors.first;
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(list == null ? 'Nueva lista' : 'Editar lista'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Nombre'),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in listColors)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(() => color = c),
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: Color(c),
                      child: c == color ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                    ),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
        ],
      ),
    ),
  );
  final text = name.text.trim();
  name.dispose();
  if (saved != true || text.isEmpty) return;
  if (list == null) {
    await repo.createList(text, color);
  } else {
    await repo.updateList(list.id, name: text, color: color);
  }
}

/// Recordatorios de una lista, con búsqueda y la opción de ver los completados.
class ListDetail extends StatefulWidget {
  const ListDetail({super.key, required this.selection});

  final String selection;

  @override
  State<ListDetail> createState() => _ListDetailState();
}

class _ListDetailState extends State<ListDetail> {
  String _query = '';
  bool _showCompleted = false;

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
            final q = _query.toLowerCase();
            final items = (snap.data ?? const <Reminder>[]).where((r) {
              if (widget.selection == _none && r.listId != null) return false;
              if (widget.selection != _all && widget.selection != _none && r.listId != widget.selection) {
                return false;
              }
              if (!_showCompleted && r.completed) return false;
              if (q.isNotEmpty && !r.title.toLowerCase().contains(q) && !r.notes.toLowerCase().contains(q)) {
                return false;
              }
              return true;
            }).toList();
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Buscar',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
                SwitchListTile(
                  title: const Text('Mostrar completados'),
                  value: _showCompleted,
                  onChanged: (v) => setState(() => _showCompleted = v),
                ),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            q.isEmpty ? 'No hay recordatorios aquí.' : 'Sin resultados para "$_query".',
                            style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                        )
                      : ListView(
                          padding: const EdgeInsets.only(bottom: 88),
                          children: [
                            for (final r in items) ReminderTile(key: ValueKey(r.id), reminder: r, lists: lists),
                          ],
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
