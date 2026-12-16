// ZT Calendar's quick add tests (test/quick_add_test.dart, and the app's
// own readings in test/quick_add_assist_test.dart), read the way ZT
// Calendar reads a line: places yes, tags no.
import 'package:test/test.dart';
import 'package:zt_quick_add/zt_quick_add.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

QuickAdd _read(String s, DateTime now, {int defaultMinutes = 60}) =>
    parseQuickAdd(s, now: now, defaultMinutes: defaultMinutes, readTags: false);

void main() {
  group('quick_add_test', () {
    // Tuesday 10 November 2026, 10:00.
    final now = DateTime(2026, 11, 10, 10);
    QuickAdd p(String s) => _read(s, now);

    test('weekday and time', () {
      final q = p('Lunch with Dana Fri 1pm');
      expect(q.title, 'Lunch with Dana');
      expect(q.start, DateTime(2026, 11, 13, 13));
      expect(q.end, DateTime(2026, 11, 13, 14));
      expect(q.allDay, isFalse);
    });

    test('tomorrow with a range and a place', () {
      final q = p('Dentist tomorrow 9:30-10:15 at Smile Clinic');
      expect(q.title, 'Dentist');
      expect(q.start, DateTime(2026, 11, 11, 9, 30));
      expect(q.end, DateTime(2026, 11, 11, 10, 15));
      expect(q.location, 'Smile Clinic');
    });

    test('1-2pm takes pm for both', () {
      final q = p('Call Mom 1-2pm');
      expect(q.start, DateTime(2026, 11, 10, 13));
      expect(q.end, DateTime(2026, 11, 10, 14));
    });

    test('a time already past today means tomorrow', () {
      expect(p('Gym 7am').start, DateTime(2026, 11, 11, 7));
    });

    test('month day and duration', () {
      final q = p('Team offsite Dec 3 at 9am for 3 hours');
      expect(q.title, 'Team offsite');
      expect(q.start, DateTime(2026, 12, 3, 9));
      expect(q.end, DateTime(2026, 12, 3, 12));
    });

    test('no time is all day', () {
      final q = p('Mike\'s birthday 3/12');
      expect(q.allDay, isTrue);
      expect(q.start, DateTime(2026, 12, 3));
      expect(q.title, 'Mike\'s birthday');
    });

    test('repeats', () {
      final q = p('Standup every Monday 9:30am');
      expect(q.rule!.frequency, Frequency.weekly);
      expect(q.start, DateTime(2026, 11, 16, 9, 30));
      expect(q.title, 'Standup');
    });

    test('Hebrew', () {
      final q = p('ארוחת צהריים עם דנה מחר בשעה 13:00');
      expect(q.title, 'ארוחת צהריים עם דנה');
      expect(q.start, DateTime(2026, 11, 11, 13));
      final w = p('פגישה ביום חמישי ב-10:00');
      expect(w.title, 'פגישה');
      expect(w.start, DateTime(2026, 11, 12, 10));
      final r = p('יוגה כל יום שני 18:00');
      expect(r.rule!.frequency, Frequency.weekly);
      expect(r.title, 'יוגה');
    });

    test('bare "at 5" is the afternoon', () {
      expect(p('Pick up kids at 5').start, DateTime(2026, 11, 10, 17));
      expect(p('Pick up kids at 5').title, 'Pick up kids');
    });

    test('dates are not read as time ranges', () {
      final q = p('Flight 2026-12-03');
      expect(q.allDay, isTrue);
      expect(q.start, DateTime(2026, 12, 3));
      expect(q.title, 'Flight');
      final d = p('Party 25.12');
      expect(d.start, DateTime(2026, 12, 25));
      expect(d.title, 'Party');
    });
  });

  group('quick_add_assist_test: the app\'s own reading', () {
    // A Thursday afternoon.
    final now = DateTime(2026, 11, 26, 14, 30);
    QuickAdd p(String s, {int defaultMinutes = 60}) =>
        _read(s, now, defaultMinutes: defaultMinutes);

    test('a range with only the end\'s minutes', () {
      final q = p('Workshop tomorrow 9-11:30');
      expect(q.start, DateTime(2026, 11, 27, 9));
      expect(q.end, DateTime(2026, 11, 27, 11, 30));
    });

    test('a length in words next to a time it can\'t read', () {
      final own = p('Workshop tomorrow at half past four for 2 hours');
      expect(own.hasTime, isFalse);
      expect(own.minutes, 120);
      expect(own.start, DateTime(2026, 11, 27));
    });

    test('the default length', () {
      final q = p('Standup tomorrow 10:00', defaultMinutes: 30);
      expect(q.end, DateTime(2026, 11, 27, 10, 30));
      expect(q.hasLength, isFalse);
      final day = p('Standup tomorrow', defaultMinutes: 30);
      expect(day.hasDate, isTrue);
      expect(day.allDay, isTrue);
    });

    test('nothing read: an all-day line today', () {
      final q = p('Buy flowers');
      expect(q.title, 'Buy flowers');
      expect(q.start, DateTime(2026, 11, 26));
      expect(q.end, DateTime(2026, 11, 27));
      expect(q.allDay, isTrue);
      expect(q.hasDate, isFalse);
    });

    test('a repeat and a place', () {
      final q = p('Yoga every monday 7pm at Studio One');
      expect(q.title, 'Yoga');
      expect(q.rule?.frequency, Frequency.weekly);
      expect(q.location, 'Studio One');
      expect(q.start, DateTime(2026, 11, 30, 19));
    });

    test('whether a length was given', () {
      expect(p('Call 1-2pm').hasLength, isTrue);
      expect(p('Call 1pm for 30 min').hasLength, isTrue);
      expect(p('Call 1pm').hasLength, isFalse);
      expect(p('Call tomorrow').hasLength, isFalse);
    });

    test('tags and priorities stay in the title', () {
      final q = p('Party #42 tomorrow !important');
      expect(q.title, 'Party #42 !important');
      expect(q.tags, isEmpty);
      expect(q.priority, isNull);
    });
  });
}
