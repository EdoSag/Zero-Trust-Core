// ZT Tasks' quick add tests (test/quick_add_parser_test.dart, the quick add
// group of test/planner_fields_test.dart, and the app's own readings in
// test/quick_add_assist_test.dart), read the way ZT Tasks reads a line:
// tags and priorities yes, places no.
import 'package:test/test.dart';
import 'package:zt_quick_add/zt_quick_add.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

QuickAdd _read(String s, DateTime now) =>
    parseQuickAdd(s, now: now, readPlace: false);

void main() {
  group('quick_add_parser_test', () {
    // A Tuesday, 10:30.
    final now = DateTime(2026, 11, 10, 10, 30);
    QuickAdd p(String s) => _read(s, now);

    void expectDue(String input, String title, DateTime due,
        {bool time = false}) {
      final r = p(input);
      expect(r.title, title, reason: input);
      expect(r.due, due, reason: input);
      expect(r.hasTime, time, reason: input);
    }

    test('plain text stays a title', () {
      for (final s in [
        'Buy milk',
        'buy 1.5 kg flour',
        'sun cream',
        'morning run',
        'read chapter 12',
        'call 054 1234567',
        'May I ask Dana',
        'לקנות חלב',
        'שיעור שני בפסנתר',
      ]) {
        final r = p(s);
        expect(r.title, s, reason: s);
        expect(r.due, isNull, reason: s);
      }
    });

    test('English days and times', () {
      expectDue('call mum tomorrow 6pm', 'call mum', DateTime(2026, 11, 11, 18),
          time: true);
      expectDue(
          'Call mum tomorrow at 6', 'Call mum', DateTime(2026, 11, 11, 18),
          time: true);
      expectDue('pay rent today', 'pay rent', DateTime(2026, 11, 10));
      expectDue('movie tonight', 'movie', DateTime(2026, 11, 10, 20),
          time: true);
      expectDue(
          'dentist friday 9:30am', 'dentist', DateTime(2026, 11, 13, 9, 30),
          time: true);
      expectDue('report next friday', 'report', DateTime(2026, 11, 20));
      expectDue('gym on tue', 'gym', DateTime(2026, 11, 17));
      expectDue('gym on sun', 'gym', DateTime(2026, 11, 15));
      expectDue('standup at 9:15', 'standup', DateTime(2026, 11, 11, 9, 15),
          time: true);
      expectDue('lunch at noon', 'lunch', DateTime(2026, 11, 10, 12),
          time: true);
      expectDue('walk tomorrow morning', 'walk', DateTime(2026, 11, 11, 9),
          time: true);
      expectDue(
          'day after tomorrow: passport', 'passport', DateTime(2026, 11, 12));
      expectDue('plan trip next week', 'plan trip', DateTime(2026, 11, 17));
      expectDue('renew next month', 'renew', DateTime(2026, 12, 10));
    });

    test('relative amounts', () {
      expectDue('check oven in 20 minutes', 'check oven',
          DateTime(2026, 11, 10, 10, 50),
          time: true);
      expectDue(
          'call back in an hour', 'call back', DateTime(2026, 11, 10, 11, 30),
          time: true);
      expectDue(
          'water plants in 3 days', 'water plants', DateTime(2026, 11, 13));
      expectDue('review in 2 weeks', 'review', DateTime(2026, 11, 24));
    });

    test('written and numeric dates, day first', () {
      expectDue('party dec 24', 'party', DateTime(2026, 12, 24));
      expectDue('party 24 dec 2027', 'party', DateTime(2027, 12, 24));
      expectDue('taxes on the 3rd of march', 'taxes', DateTime(2027, 3, 3));
      expectDue('taxes 12/5', 'taxes', DateTime(2027, 5, 12));
      expectDue('taxes 12.5.2027', 'taxes', DateTime(2027, 5, 12));
      expectDue('taxes 12.5. 14:00', 'taxes', DateTime(2027, 5, 12, 14),
          time: true);
      expectDue('visa 2027-01-31', 'visa', DateTime(2027, 1, 31));
      expectDue('us style 5/25', 'us style', DateTime(2027, 5, 25));
    });

    test('repeats, priority and tags', () {
      var r = p('take pills every day 8am !high #health');
      expect(r.title, 'take pills');
      expect(r.rule!.frequency, Frequency.daily);
      expect(r.due, DateTime(2026, 11, 11, 8));
      expect(r.priority, Priority.high);
      expect(r.tags, ['health']);

      r = p('bins every 2 weeks');
      expect(r.rule!.interval, 2);
      expect(r.rule!.frequency, Frequency.weekly);
      expect(r.due, DateTime(2026, 11, 10));

      r = p('team sync every monday 10:00');
      expect(r.title, 'team sync');
      expect(r.rule!.byDay, [const WeekdayNum(1)]);
      expect(r.due, DateTime(2026, 11, 16, 10));
    });

    test('Hebrew', () {
      expectDue(
          'להתקשר לאמא מחר ב-18:00', 'להתקשר לאמא', DateTime(2026, 11, 11, 18),
          time: true);
      expectDue(
          'להתקשר לאמא מחר בשעה 6', 'להתקשר לאמא', DateTime(2026, 11, 11, 18),
          time: true);
      expectDue('לשלם חשבון היום', 'לשלם חשבון', DateTime(2026, 11, 10));
      expectDue('סרט הערב', 'סרט', DateTime(2026, 11, 10, 20), time: true);
      expectDue('רופא שיניים ביום חמישי בבוקר', 'רופא שיניים',
          DateTime(2026, 11, 12, 9),
          time: true);
      expectDue('ארוחה בשבת', 'ארוחה', DateTime(2026, 11, 14));
      expectDue('להשקות בעוד 3 ימים', 'להשקות', DateTime(2026, 11, 13));
      expectDue('לחזור בעוד שעתיים', 'לחזור', DateTime(2026, 11, 10, 12, 30),
          time: true);
      expectDue('דוח מחרתיים', 'דוח', DateTime(2026, 11, 12));
      expectDue('לתכנן טיול בשבוע הבא', 'לתכנן טיול', DateTime(2026, 11, 17));
      expectDue('מס הכנסה ב-12/5', 'מס הכנסה', DateTime(2027, 5, 12));
      final r = p('לקחת כדורים כל יום ב-8:00 !דחוף');
      expect(r.title, 'לקחת כדורים');
      expect(r.rule!.frequency, Frequency.daily);
      expect(r.due, DateTime(2026, 11, 11, 8));
      expect(r.priority, Priority.critical);
    });

    test('a time that has passed today means tomorrow', () {
      expectDue('standup 9am', 'standup', DateTime(2026, 11, 11, 9),
          time: true);
      expectDue('standup 3pm', 'standup', DateTime(2026, 11, 10, 15),
          time: true);
    });

    test('only a date typed: it is the title', () {
      final r = p('tomorrow');
      expect(r.title, 'tomorrow');
      expect(r.due, isNull);
    });

    test(
        'review cases: titles ending in a preposition, long day names, '
        'repeats today', () {
      for (final plain in [
        'Check in',
        'Log in',
        'Turn monitoring on',
        'Stand by',
      ]) {
        expect(p(plain).title, plain);
        expect(p(plain).due, isNull);
      }
      expect(p('Check in tomorrow').title, 'Check in');
      final by = p('Send report by friday');
      expect(by.title, 'Send report');
      expect(by.due, DateTime(2026, 11, 13));

      final after = p('Call mum day after tomorrow morning');
      expect(after.title, 'Call mum');
      expect(after.due, DateTime(2026, 11, 12, 9));

      final passed = p('team sync every tuesday 10:00');
      expect(passed.title, 'team sync');
      expect(passed.due, DateTime(2026, 11, 17, 10));
      final later = p('team sync every tuesday 14:00');
      expect(later.due, DateTime(2026, 11, 10, 14));
      expect(p('team sync every tuesday').due, DateTime(2026, 11, 10));
    });
  });

  group('planner_fields_test: how long a task takes', () {
    final now = DateTime(2026, 11, 16, 9); // a Monday
    QuickAdd p(String s) => _read(s, now);

    test('the example from the plan', () {
      final q = p('Write report 2h by Friday !high');
      expect(q.title, 'Write report');
      expect(q.minutes, 120);
      expect(q.due, DateTime(2026, 11, 20));
      expect(q.priority, Priority.high);
    });

    test('English lengths', () {
      int? m(String s) => p(s).minutes;
      expect(m('Read contract 1.5h'), 90);
      expect(m('Read contract 1,5h'), 90);
      expect(m('Read contract 1h30'), 90);
      expect(m('Read contract 1h 30m'), 90);
      expect(m('Read contract 1 hour and 15 minutes'), 75);
      expect(m('Call the bank 15 min'), 15);
      expect(m('Call the bank 45m'), 45);
      expect(m('Gym for 2 hours'), 120);
      expect(p('Gym for 2 hours').title, 'Gym');
    });

    test('Hebrew lengths', () {
      int? m(String s) => p(s).minutes;
      expect(m('לכתוב דוח שעתיים'), 120);
      expect(m('לכתוב דוח שעה וחצי'), 90);
      expect(m('להתקשר לבנק חצי שעה'), 30);
      expect(m('להתקשר לבנק רבע שעה'), 15);
      expect(m('לכתוב דוח 3 שעות'), 180);
      expect(m('להתקשר 20 דקות'), 20);
      expect(p('לכתוב דוח שעתיים מחר').title, 'לכתוב דוח');
    });

    test('a due time is not a length', () {
      final inTwo = p('Call mum in 2 hours');
      expect(inTwo.minutes, isNull);
      expect(inTwo.due, DateTime(2026, 11, 16, 11));
      final he = p('להתקשר לאמא בעוד שעתיים');
      expect(he.minutes, isNull);
      expect(he.due, DateTime(2026, 11, 16, 11));
      expect(p('Call mum 6pm').minutes, isNull);
      expect(p('Call mum 18:30').minutes, isNull);
    });

    test('other numbers stay in the title', () {
      expect(p('Buy 1.5 kg flour').minutes, isNull);
      expect(p('Buy 1.5 kg flour').title, 'Buy 1.5 kg flour');
      expect(p('Read 3 books').minutes, isNull);
      expect(p('Run 2m').minutes, isNull); // too short to plan
      expect(p('Call 2').title, 'Call 2');
    });

    test('a length alone keeps the text as the title', () {
      expect(p('2h').title, '2h');
    });
  });

  group('quick_add_assist_test: the app\'s own reading', () {
    // A Thursday afternoon.
    final now = DateTime(2026, 11, 26, 14, 30);
    QuickAdd p(String s) => _read(s, now);

    test('a repeat on today whose time has passed starts a week on', () {
      final own = p('Call mum every thursday at 9 in the evening');
      expect(own.repeatStartsToday, isTrue);
      expect(own.due, DateTime(2026, 12, 3, 9));
      expect(own.rule?.frequency, Frequency.weekly);
    });

    test('"in 30 hours" counts the day', () {
      final own = p('Send the report in 30 hours');
      expect(own.due, DateTime(2026, 11, 27, 20, 30));
      expect(own.hasTime, isTrue);
      expect(own.hasDate, isFalse);
      expect(own.title, 'Send the report');
    });

    test('whether a day was named', () {
      expect(p('Call mum tomorrow').hasDate, isTrue);
      expect(p('Call mum at 6pm').hasDate, isFalse);
      expect(p('Call mum in 2 hours').hasDate, isFalse);
      expect(p('Call mum').hasDate, isFalse);
    });

    test('places stay in the title', () {
      final q = p('Meet Dana at Cafe Noir tomorrow');
      expect(q.title, 'Meet Dana at Cafe Noir');
      expect(q.location, isNull);
    });
  });
}
