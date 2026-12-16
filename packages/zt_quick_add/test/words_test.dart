// ZT Assist's day, time and length readers, with ZT Assist's own tests
// (test/action_rules_test.dart): what is said, read one fact at a time.
import 'package:test/test.dart';
import 'package:zt_quick_add/zt_quick_add.dart';

void main() {
  // A Sunday.
  final now = DateTime(2026, 11, 29, 10);

  group('days', () {
    String? day(String text) => findDay(text, now)?.value;
    test('in English', () {
      expect(day('today'), '2026-11-29');
      expect(day('tonight'), '2026-11-29');
      expect(day('tomorrow morning'), '2026-11-30');
      expect(day('the day after tomorrow'), '2026-12-01');
      expect(day('on Sunday'), '2026-12-06');
      expect(day('next Monday'), '2026-11-30');
      expect(day('in 3 days'), '2026-12-02');
      expect(day('nothing here'), isNull);
    });
    test('in Hebrew', () {
      expect(day('היום'), '2026-11-29');
      expect(day('מחר בבוקר'), '2026-11-30');
      expect(day('מחרתיים'), '2026-12-01');
      expect(day('ביום שלישי'), '2026-12-01');
      expect(day('ביום ג׳'), '2026-12-01');
      expect(day('בשבת'), '2026-12-05');
      expect(day('בעוד 10 ימים'), '2026-12-09');
      expect(day('מחרוזת'), isNull);
    });
  });

  group('times', () {
    String? time(String text) => findTime(text)?.value;
    test('in English', () {
      expect(time('at 9'), '09:00');
      expect(time('at 9 in the evening'), '21:00');
      expect(time('9:30'), '09:30');
      expect(time('at 7pm'), '19:00');
      expect(time('12am'), '00:00');
      expect(time('noon'), '12:00');
      expect(time('half past 7'), '07:30');
      expect(time('quarter to 8'), '07:45');
      expect(time('at seven'), '07:00');
      expect(time('3 apples'), isNull);
      expect(time('25:00'), isNull);
    });
    test('in Hebrew', () {
      expect(time('ב-9'), '09:00');
      expect(time('בשבע וחצי'), '07:30');
      expect(time('בשמונה בערב'), '20:00');
      expect(time('בארבע אחר הצהריים'), '16:00');
      expect(time('ב-21:15'), '21:15');
      expect(time('ברבע לשמונה'), '07:45');
      expect(time('בשתים עשרה'), '12:00');
      expect(time('בצהריים'), '12:00');
      expect(time('בית'), isNull);
    });
    test('a Hebrew evening after a colon time', () {
      expect(findTime('תעיר אותי ב-7:30 בערב')?.value, '19:30');
    });
  });

  group('lengths', () {
    int? length(String text) => findLength(text)?.value;
    test('in English', () {
      expect(length('10 minutes'), 600);
      expect(length('an hour and a half'), 5400);
      expect(length('1h 30m'), 5400);
      expect(length('90 seconds'), 90);
      expect(length('half an hour'), 1800);
      expect(length('two hours'), 7200);
    });
    test('in Hebrew', () {
      expect(length('5 דקות'), 300);
      expect(length('שעה וחצי'), 5400);
      expect(length('חצי שעה'), 1800);
      expect(length('רבע שעה'), 900);
      expect(length('שעתיים'), 7200);
      expect(length('דקה'), 60);
      expect(length('ל-20 דקות'), 1200);
      expect(length('שעה ו-15 דקות'), 4500);
      expect(length('דקלה'), isNull);
    });
    test('in Hebrew words', () {
      expect(length('לחמש דקות'), 300);
      expect(length('שלוש שעות'), 10800);
      expect(length('עשרים דקות'), 1200);
      expect(length('חמש עשרה דקות'), 900);
      expect(length('ארבעים וחמש דקות'), 2700);
      expect(length('שלושים שניות'), 30);
    });
  });

  group('the rest of the sentence', () {
    test('a day inside a time is cut once', () {
      const text = 'call Dana at 9 tonight';
      final time = findTime(text)!;
      final day = findDay(text, now)!;
      expect(time.value, '21:00');
      expect(day.value, '2026-11-29');
      expect(without(text, [time, day]), 'call Dana');
      expect(overlaps(time, day), isTrue);
    });

    test('tidy, isoDay, clock and mostlyHebrew', () {
      // ZT Assist's copy left a literal `$1` here.
      expect(tidy('  call ,  Dana -'), 'call, Dana');
      expect(tidy('Water the plants .'), 'Water the plants.');
      expect(isoDay(DateTime(2026, 1, 5)), '2026-01-05');
      expect(clock(7, 5), '07:05');
      expect(mostlyHebrew('להתקשר לדנה at 5'), isTrue);
      expect(mostlyHebrew('call דנה'), isFalse);
    });
  });
}
