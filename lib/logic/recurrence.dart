/// Cálculo de repeticiones en hora local ("hora de reloj"): un recordatorio
/// diario a las 8:00 sigue siendo a las 8:00 aunque cambie el horario de verano.
enum Repeat {
  none('none', 'No se repite'),
  daily('daily', 'Cada día'),
  weekly('weekly', 'Cada semana'),
  monthly('monthly', 'Cada mes'),
  yearly('yearly', 'Cada año');

  const Repeat(this.code, this.label);
  final String code;
  final String label;

  static Repeat fromCode(String code) =>
      Repeat.values.firstWhere((r) => r.code == code, orElse: () => Repeat.none);
}

/// Nombres cortos de los días; índice 0 = lunes (igual que el bit 0 de la máscara).
const weekdayShortNames = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

int weekdayBit(int dartWeekday) => 1 << (dartWeekday - 1);

/// Regla de repetición de un recordatorio.
class RepeatRule {
  const RepeatRule(this.repeat, {this.weekdays = 0});

  final Repeat repeat;

  /// Máscara de días para [Repeat.weekly]; 0 = el mismo día de la semana que la fecha inicial.
  final int weekdays;

  bool get repeats => repeat != Repeat.none;

  /// La primera ocurrencia estrictamente posterior a [after], partiendo de [start].
  /// Devuelve null si la regla no se repite y [start] no es posterior a [after].
  DateTime? nextAfter(DateTime start, DateTime after) {
    if (start.isAfter(after)) {
      // Para semanal con días elegidos, la fecha inicial puede no ser uno de ellos.
      if (repeat == Repeat.weekly && !_weekdayMatches(start, start)) {
        return _nextStep(start, start);
      }
      return start;
    }
    if (!repeats) return null;
    var current = start;
    // Salta en bloque para no iterar miles de veces sobre fechas muy viejas.
    if (repeat == Repeat.daily) {
      final days = after.difference(start).inDays - 1;
      if (days > 0) current = _addDays(start, days);
    }
    var guard = 0;
    while (!current.isAfter(after)) {
      current = _nextStep(current, start);
      if (++guard > 100000) return null;
    }
    return current;
  }

  /// Las próximas [count] ocurrencias posteriores a [after].
  List<DateTime> upcoming(DateTime start, DateTime after, int count) {
    final result = <DateTime>[];
    var cursor = after;
    while (result.length < count) {
      final next = nextAfter(start, cursor);
      if (next == null) break;
      result.add(next);
      if (!repeats) break;
      cursor = next;
    }
    return result;
  }

  bool _weekdayMatches(DateTime date, DateTime start) {
    final mask = weekdays == 0 ? weekdayBit(start.weekday) : weekdays;
    return mask & weekdayBit(date.weekday) != 0;
  }

  DateTime _nextStep(DateTime current, DateTime start) {
    switch (repeat) {
      case Repeat.none:
        return current;
      case Repeat.daily:
        return _addDays(current, 1);
      case Repeat.weekly:
        var d = _addDays(current, 1);
        while (!_weekdayMatches(d, start)) {
          d = _addDays(d, 1);
        }
        return d;
      case Repeat.monthly:
        return _addMonths(start, _monthsBetween(start, current) + 1);
      case Repeat.yearly:
        return _addMonths(start, _monthsBetween(start, current) + 12);
    }
  }
}

DateTime _addDays(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days, d.hour, d.minute);

int _monthsBetween(DateTime a, DateTime b) =>
    (b.year - a.year) * 12 + (b.month - a.month);

/// Suma meses conservando el día original y recortándolo al final del mes
/// (31 de enero + 1 mes = 28 o 29 de febrero; + 2 meses = 31 de marzo).
DateTime _addMonths(DateTime start, int months) {
  final monthIndex = start.month - 1 + months;
  final year = start.year + (monthIndex ~/ 12);
  final month = monthIndex % 12 + 1;
  final lastDay = DateTime(year, month + 1, 0).day;
  final day = start.day > lastDay ? lastDay : start.day;
  return DateTime(year, month, day, start.hour, start.minute);
}

/// Texto corto para mostrar la regla, p. ej. "Cada semana: L, X, V".
String describeRepeat(RepeatRule rule) {
  if (rule.repeat != Repeat.weekly || rule.weekdays == 0) return rule.repeat.label;
  final days = [
    for (var i = 0; i < 7; i++)
      if (rule.weekdays & (1 << i) != 0) weekdayShortNames[i],
  ];
  return '${rule.repeat.label}: ${days.join(', ')}';
}
