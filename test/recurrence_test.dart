import 'package:flutter_test/flutter_test.dart';
import 'package:recordatorios/logic/recurrence.dart';

void main() {
  group('RepeatRule.nextAfter', () {
    test('sin repetición: devuelve la fecha solo si es futura', () {
      const rule = RepeatRule(Repeat.none);
      final start = DateTime(2026, 11, 21, 9);
      expect(rule.nextAfter(start, DateTime(2026, 11, 21, 8)), start);
      expect(rule.nextAfter(start, DateTime(2026, 11, 21, 10)), isNull);
    });

    test('diaria: siguiente día a la misma hora', () {
      const rule = RepeatRule(Repeat.daily);
      final start = DateTime(2026, 11, 1, 8, 30);
      expect(rule.nextAfter(start, DateTime(2026, 11, 21, 9)), DateTime(2026, 11, 22, 8, 30));
      expect(rule.nextAfter(start, DateTime(2026, 11, 21, 8)), DateTime(2026, 11, 21, 8, 30));
    });

    test('diaria: salta años sin iterar día por día', () {
      const rule = RepeatRule(Repeat.daily);
      expect(rule.nextAfter(DateTime(2000, 1, 1, 7), DateTime(2026, 11, 21, 12)), DateTime(2026, 11, 22, 7));
    });

    test('semanal sin días elegidos: mismo día de la semana', () {
      const rule = RepeatRule(Repeat.weekly);
      final start = DateTime(2026, 11, 16, 10); // lunes
      expect(rule.nextAfter(start, DateTime(2026, 11, 21)), DateTime(2026, 11, 23, 10));
    });

    test('semanal con lunes, miércoles y viernes', () {
      final mask = weekdayBit(DateTime.monday) | weekdayBit(DateTime.wednesday) | weekdayBit(DateTime.friday);
      final rule = RepeatRule(Repeat.weekly, weekdays: mask);
      final start = DateTime(2026, 11, 16, 7); // lunes
      final next = rule.upcoming(start, DateTime(2026, 11, 16, 8), 4);
      expect(next, [
        DateTime(2026, 11, 18, 7),
        DateTime(2026, 11, 20, 7),
        DateTime(2026, 11, 23, 7),
        DateTime(2026, 11, 25, 7),
      ]);
    });

    test('semanal: una fecha inicial futura que no es día elegido avanza al primer día válido', () {
      final rule = RepeatRule(Repeat.weekly, weekdays: weekdayBit(DateTime.friday));
      final start = DateTime(2026, 11, 23, 9); // lunes
      expect(rule.nextAfter(start, DateTime(2026, 11, 21)), DateTime(2026, 11, 27, 9));
    });

    test('mensual: el 31 se recorta al fin de mes y vuelve al 31', () {
      const rule = RepeatRule(Repeat.monthly);
      final start = DateTime(2026, 1, 31, 9);
      expect(rule.upcoming(start, DateTime(2026, 1, 31, 10), 3), [
        DateTime(2026, 2, 28, 9),
        DateTime(2026, 3, 31, 9),
        DateTime(2026, 4, 30, 9),
      ]);
    });

    test('anual: 29 de febrero cae en 28 en años no bisiestos', () {
      const rule = RepeatRule(Repeat.yearly);
      final start = DateTime(2028, 2, 29, 12);
      expect(rule.upcoming(start, DateTime(2028, 3, 1), 4), [
        DateTime(2029, 2, 28, 12),
        DateTime(2030, 2, 28, 12),
        DateTime(2031, 2, 28, 12),
        DateTime(2032, 2, 29, 12),
      ]);
    });
  });

  test('describeRepeat', () {
    expect(describeRepeat(const RepeatRule(Repeat.daily)), 'Cada día');
    final mask = weekdayBit(DateTime.monday) | weekdayBit(DateTime.friday);
    expect(describeRepeat(RepeatRule(Repeat.weekly, weekdays: mask)), 'Cada semana: L, V');
  });
}
