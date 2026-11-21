import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app_controller.dart';
import '../data/database.dart';
import '../logic/recurrence.dart';
import 'format.dart';

/// Abre el editor: pantalla completa en el teléfono, ventana flotante en pantallas anchas.
Future<void> openEditor(BuildContext context, {Reminder? reminder, String? listId}) {
  final wide = MediaQuery.sizeOf(context).width >= 720;
  final screen = EditReminderScreen(reminder: reminder, initialListId: listId);
  if (wide) {
    return showDialog<void>(
      context: context,
      builder: (_) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720), child: screen),
      ),
    );
  }
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
}

class EditReminderScreen extends StatefulWidget {
  const EditReminderScreen({super.key, this.reminder, this.initialListId});

  final Reminder? reminder;
  final String? initialListId;

  @override
  State<EditReminderScreen> createState() => _EditReminderScreenState();
}

class _EditReminderScreenState extends State<EditReminderScreen> {
  late final TextEditingController _title;
  late final TextEditingController _notes;
  late bool _hasDate;
  late DateTime _due;
  late Repeat _repeat;
  late int _weekdays;
  String? _listId;
  late bool _highPriority;
  bool _saving = false;

  bool get _isNew => widget.reminder == null;

  @override
  void initState() {
    super.initState();
    final r = widget.reminder;
    _title = TextEditingController(text: r?.title ?? '');
    _notes = TextEditingController(text: r?.notes ?? '');
    final now = context.read<AppController>().repo.now();
    _hasDate = r == null || r.dueAt != null;
    _due = r?.dueAt ?? DateTime(now.year, now.month, now.day, now.hour + 1);
    _repeat = Repeat.fromCode(r?.repeat ?? 'none');
    _weekdays = r?.weekdays ?? 0;
    _listId = r?.listId ?? widget.initialListId;
    _highPriority = (r?.priority ?? 0) > 0;
  }

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _due,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _due = DateTime(picked.year, picked.month, picked.day, _due.hour, _due.minute));
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_due));
    if (picked != null) {
      setState(() => _due = DateTime(_due.year, _due.month, _due.day, picked.hour, picked.minute));
    }
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Escribe un título.')));
      return;
    }
    setState(() => _saving = true);
    final app = context.read<AppController>();
    final rule = RepeatRule(_hasDate ? _repeat : Repeat.none, weekdays: _repeat == Repeat.weekly ? _weekdays : 0);
    final due = _hasDate ? _due : null;
    if (_isNew) {
      await app.repo.createReminder(
        title: title,
        notes: _notes.text,
        dueAt: due,
        timeZone: app.timeZone,
        rule: rule,
        listId: _listId,
        priority: _highPriority ? 1 : 0,
      );
    } else {
      await app.repo.updateReminder(
        widget.reminder!.id,
        title: title,
        notes: _notes.text,
        dueAt: due,
        timeZone: app.timeZone,
        rule: rule,
        listId: _listId,
        priority: _highPriority ? 1 : 0,
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('¿Borrar recordatorio?'),
        content: Text('"${widget.reminder!.title}" se borrará.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Borrar')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await context.read<AppController>().repo.deleteReminder(widget.reminder!.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? 'Nuevo recordatorio' : 'Editar recordatorio'),
        actions: [
          if (!_isNew)
            IconButton(tooltip: 'Borrar', icon: const Icon(Icons.delete_outline), onPressed: _saving ? null : _delete),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(onPressed: _saving ? null : _save, child: const Text('Guardar')),
          ),
        ],
      ),
      body: StreamBuilder<List<ReminderList>>(
        stream: app.repo.watchLists(),
        builder: (context, snapshot) {
          final lists = snapshot.data ?? const <ReminderList>[];
          final validList = lists.any((l) => l.id == _listId) ? _listId : null;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _title,
                autofocus: _isNew,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Título', border: OutlineInputBorder()),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                minLines: 2,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Notas', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Fecha y hora'),
                subtitle: Text(_hasDate ? 'Te aviso a esa hora' : 'Sin aviso'),
                value: _hasDate,
                onChanged: (v) => setState(() => _hasDate = v),
              ),
              if (_hasDate) ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today, size: 18),
                        label: Text(formatDateLong(_due), overflow: TextOverflow.ellipsis),
                        onPressed: _pickDate,
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.schedule, size: 18),
                      label: Text(formatTime(_due)),
                      onPressed: _pickTime,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<Repeat>(
                  initialValue: _repeat,
                  decoration: const InputDecoration(labelText: 'Repetir', border: OutlineInputBorder()),
                  items: [for (final r in Repeat.values) DropdownMenuItem(value: r, child: Text(r.label))],
                  onChanged: (v) => setState(() => _repeat = v ?? Repeat.none),
                ),
                if (_repeat == Repeat.weekly) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (var i = 0; i < 7; i++)
                        FilterChip(
                          label: Text(weekdayShortNames[i]),
                          selected: _weekdays & (1 << i) != 0 || (_weekdays == 0 && _due.weekday - 1 == i),
                          onSelected: (on) => setState(() {
                            var mask = _weekdays == 0 ? weekdayBit(_due.weekday) : _weekdays;
                            mask = on ? mask | (1 << i) : mask & ~(1 << i);
                            _weekdays = mask;
                          }),
                        ),
                    ],
                  ),
                ],
              ],
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                key: ValueKey('list-$validList-${lists.length}'),
                initialValue: validList,
                decoration: const InputDecoration(labelText: 'Lista', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Sin lista')),
                  for (final l in lists)
                    DropdownMenuItem<String?>(
                      value: l.id,
                      child: Row(children: [
                        Icon(Icons.circle, size: 12, color: Color(l.color)),
                        const SizedBox(width: 8),
                        Text(l.name),
                      ]),
                    ),
                ],
                onChanged: (v) => setState(() => _listId = v),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Prioridad alta'),
                value: _highPriority,
                onChanged: (v) => setState(() => _highPriority = v),
              ),
            ],
          );
        },
      ),
    );
  }
}
