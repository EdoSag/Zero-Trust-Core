// Ported from ZT Clock's test/holidays_test.dart (the .ics part), with the
// feed list ZT Calendar and ZT Clock both carried.
import 'package:test/test.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

void main() {
  test('an .ics file gives one holiday per day, all-day events only', () {
    const ics = 'BEGIN:VCALENDAR\r\n'
        'BEGIN:VEVENT\r\n'
        'DTSTART;VALUE=DATE:20270101\r\n'
        'DTEND;VALUE=DATE:20270103\r\n'
        'SUMMARY:New Year\\, long\r\n'
        '  weekend\r\n'
        'DESCRIPTION:Public holiday\r\n'
        'END:VEVENT\r\n'
        'BEGIN:VEVENT\r\n'
        'DTSTART;VALUE=DATE:20270101\r\n'
        'SUMMARY:Another\r\n'
        'END:VEVENT\r\n'
        'BEGIN:VEVENT\r\n'
        'DTSTART:20270105T080000Z\r\n'
        'SUMMARY:Timed\r\n'
        'END:VEVENT\r\n'
        'END:VCALENDAR\r\n';
    final days = Holiday.parseAll(ics);
    expect([for (final h in days) h.day], ['2027-01-01', '2027-01-02']);
    expect(days.first.name, 'New Year, long weekend, Another');
    expect(days.first.public, isTrue);
    expect(days.last.name, 'New Year, long weekend');
  });

  test('a feed like Google\'s: public days, observances, no meetings', () {
    const ics = 'BEGIN:VCALENDAR\n'
        'BEGIN:VEVENT\n'
        'DTSTART;VALUE=DATE:20270911\n'
        'DTEND;VALUE=DATE:20270913\n'
        'SUMMARY:Rosh Hashana\n'
        'DESCRIPTION:Public holiday\n'
        'END:VEVENT\n'
        'BEGIN:VEVENT\n'
        'DTSTART;VALUE=DATE:20270123\n'
        'DTEND;VALUE=DATE:20270124\n'
        'SUMMARY:Tu BiShvat\n'
        'DESCRIPTION:Observance\\nTo hide observances\\, go to settings\n'
        'END:VEVENT\n'
        'BEGIN:VEVENT\n'
        'DTSTART:20270115T090000Z\n'
        'DTEND:20270115T100000Z\n'
        'SUMMARY:A meeting\n'
        'END:VEVENT\n'
        'END:VCALENDAR\n';
    expect(Holiday.parseAll(ics), [
      const Holiday('2027-01-23', 'Tu BiShvat'),
      const Holiday('2027-09-11', 'Rosh Hashana', public: true),
      const Holiday('2027-09-12', 'Rosh Hashana', public: true),
    ]);
  });

  test(
      'an alarm\'s description doesn\'t make a day public; '
      'cancelled days and long ranges', () {
    const ics = 'BEGIN:VCALENDAR\r\n'
        'BEGIN:VEVENT\r\n'
        'DTSTART;VALUE=DATE:20270301\r\n'
        'SUMMARY:Purim\r\n'
        'DESCRIPTION:Observance\r\n'
        'BEGIN:VALARM\r\n'
        'DESCRIPTION:Public holiday tomorrow\r\n'
        'TRIGGER:-P1D\r\n'
        'END:VALARM\r\n'
        'END:VEVENT\r\n'
        'BEGIN:VEVENT\r\n'
        'DTSTART;VALUE=DATE:20270310\r\n'
        'STATUS:CANCELLED\r\n'
        'SUMMARY:Gone\r\n'
        'END:VEVENT\r\n'
        'BEGIN:VEVENT\r\n'
        'DTSTART;VALUE=DATE:20270401\r\n'
        'DTEND;VALUE=DATE:20270601\r\n'
        'SUMMARY:Long\r\n'
        'END:VEVENT\r\n'
        'END:VCALENDAR\r\n';
    final days = Holiday.parseAll(ics);
    expect(days.first, const Holiday('2027-03-01', 'Purim'));
    expect(days.where((h) => h.name == 'Gone'), isEmpty);
    // At most the first 14 days of one event.
    expect(days.where((h) => h.name == 'Long'), hasLength(14));
  });

  test('stored days read back with the keys ZT Clock uses', () {
    const h = Holiday('2027-01-01', 'New Year', public: true);
    expect(h.toJson(), {'d': '2027-01-01', 'n': 'New Year', 'p': true});
    expect(Holiday.fromJson(h.toJson()), h);
    expect(
        Holiday.fromJson({'d': '2027-01-02'}), const Holiday('2027-01-02', ''));
    expect(Holiday.fromJson({'n': 'no day'}), isNull);
    expect(Holiday.fromJson('nope'), isNull);
    expect(Holiday.dayOf(DateTime(2027, 3, 5, 18)), '2027-03-05');
  });

  test('the feed list both apps offered', () {
    expect(HolidayFeed.all, hasLength(24));
    expect(HolidayFeed.all.first.name, 'Israel (Jewish holidays)');
    expect(
      {for (final f in HolidayFeed.all) f.feedId},
      hasLength(24),
      reason: 'ids are unique',
    );
    final jewish = HolidayFeed.byId('en.jewish')!;
    // The exact address both apps built.
    expect(
      jewish.url,
      'https://calendar.google.com/calendar/ical/'
      'en.jewish%23holiday%40group.v.calendar.google.com/public/basic.ics',
    );
    expect(jewish.uri.toString(), jewish.url);
    expect(HolidayFeed.byId('xx.none'), isNull);
    expect(HolidayFeed.byId(null), isNull);
  });
}
