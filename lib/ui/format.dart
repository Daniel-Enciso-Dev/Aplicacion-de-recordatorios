import 'package:intl/intl.dart';

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// "Hoy, 8:30", "Mañana, 9:00", "Ayer, 18:00", "vie 27 nov, 10:00" o "27 nov 2027".
String formatDue(DateTime due, DateTime now) {
  final time = DateFormat.Hm('es').format(due);
  final diff = dayOf(due).difference(dayOf(now)).inDays;
  if (diff == 0) return 'Hoy, $time';
  if (diff == 1) return 'Mañana, $time';
  if (diff == -1) return 'Ayer, $time';
  if (due.year == now.year) return '${DateFormat('EEE d MMM', 'es').format(due)}, $time';
  return '${DateFormat('d MMM y', 'es').format(due)}, $time';
}

String formatDateLong(DateTime d) => DateFormat("EEEE d 'de' MMMM 'de' y", 'es').format(d);

String formatTime(DateTime d) => DateFormat.Hm('es').format(d);
