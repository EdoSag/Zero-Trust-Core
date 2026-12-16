# zt_recurrence

Time for the Zero-Trust apps, in pure Dart (no Flutter): repeating-event
rules, one calendar-file (.ics) reader and the public holiday feeds. ZT
Calendar, Clock and Phone each carried a copy of the same `recurrence.dart`,
and Calendar, Mail and Clock each read .ics files their own way; this is the
one they share.

## Repeating events

- **The RRULE calendars use.** `FREQ` (daily, weekly, monthly, yearly),
  `INTERVAL`, `COUNT`, `UNTIL`, `BYDAY` (with `2TU`, `-1FR`), `BYMONTHDAY`,
  `BYMONTH`, `BYSETPOS` and `WKST`. Anything else (`FREQ=HOURLY`) reads as
  null, so the event shows once rather than wrongly.
- **Wall-clock times.** A 9:00 weekly meeting stays at 9:00 across a
  daylight-saving change. A start given as UTC fields stands for another
  zone's wall clock and the results stay in UTC fields too (zt_suite_items'
  `SuiteZones` turns them back into instants).
- **Quick for old series.** `between` starts a couple of periods before the
  range it is asked for instead of walking from the first occurrence, so a
  daily event from 1990 costs the same as a new one. Rules with `COUNT`
  still count from the start.

```dart
import 'package:zt_recurrence/zt_recurrence.dart';

final rule = RecurrenceRule.tryParse('FREQ=WEEKLY;BYDAY=MO,WE')!;
final starts = rule.between(
  firstStart,              // the series' first start
  weekStart, weekEnd,      // [from, to)
  exclude: exdates,        // EXDATE: left out, still counted for COUNT
);
rule.occurrences(firstStart).take(5); // every start, in order
rule.toString();                      // FREQ=WEEKLY;BYDAY=MO,WE
```

`zt_suite_items` re-exports this package, so code that imports it keeps
seeing `RecurrenceRule`, `Frequency` and `WeekdayNum`. An app without
zt_suite_items depends on it directly, pinned to the same commit as its
`zero_trust_core`:

```yaml
zt_recurrence:
  git: { url: https://github.com/EdoSag/Zero-Trust-Core.git, path: packages/zt_recurrence, ref: <sha> }
```

## Calendar files

`IcsFile.parse(text)` reads a calendar export, a subscribed feed or an
emailed invite into `IcsEvent`s; each app maps them to its own model. It
never throws: what it can't read is left out.

```dart
final file = IcsFile.parse(text);
file.name;    // X-WR-CALNAME
file.method;  // REQUEST, CANCEL, REPLY, PUBLISH or null
for (final e in file.series) {
  e.uid; e.summary; e.description; e.location;  // escapes read
  e.localStart; e.localEnd;   // as ZT Calendar keeps them (local DateTime)
  e.start!.instant(file.zones);  // UTC, or null for a zone nobody knows
  e.rule; e.localExdates;     // RecurrenceRule, EXDATEs
  e.reminders;                // minutes before the start
  e.organizer; e.attendees;   // IcsPerson: email, name, partstat
}
file.occurrencesOf(uid);      // changed occurrences (RECURRENCE-ID)
```

Where Calendar, Mail and Clock read a case differently, it takes the
strictest:

| Case | Handling |
| --- | --- |
| Line ends and folding | CRLF, LF or CR; a byte order mark is dropped; a space or tab continues a line and only that one character goes |
| Parameters | split on `;` outside quotes (`CN="Cohen; Noa"`), quotes around a value taken off (Mail) |
| Escapes | one pass, so `\\n` is a backslash and an `n`, not a line break; unknown escapes kept |
| Time zones | the time-zone database first, with Outlook's Windows names and Thunderbird's `/mozilla.org/` prefix (Calendar); then the file's own VTIMEZONE (Mail), each rule only from its DTSTART to its UNTIL; a zone neither knows keeps its name and wall-clock time, with no instant |
| All-day | `VALUE=DATE` or an 8-digit value; an end on or before the start makes it one day; DURATION in whole days; for a timed event, DURATION's days are calendar days in the start's zone and its hours exact (RFC 5545) |
| Times that don't exist | `20260230` or `T250000` read as no time instead of rolling over |
| RRULE, EXDATE | the rule read by `RecurrenceRule` (unsupported ones show once); every EXDATE line and comma-separated value, each with its own TZID |
| Alarms | a VALARM's lines are the alarm's, never the event's (Clock read an alarm's DESCRIPTION as the event's); `RELATED=END` counts back from the end |
| Broken files | an END with no BEGIN is ignored; an event cut off at the end of the text is left out; one whose calendar ends without `END:VEVENT` is kept |

`icsLines`, `icsText`, `icsEscape`, `icsParam` and `icsFold` (UTF-8 aware,
75 octets) are the line layer, for writing files and invite replies too.

## Public holidays

`HolidayFeed.all` is the list of Google's public holiday feeds that ZT
Calendar and ZT Clock offer (`name`, `feedId`, `url`, `uri`,
`HolidayFeed.byId`). `Holiday.parseAll(text)` reads one into days off, one
`Holiday` per day, as ZT Clock does; `toJson` keeps Clock's stored keys.
Downloading the feed stays with the app.

## Tests

```bash
dart pub get && dart test
```

`test/fixed_rules_test.dart` holds a fixed set of rules with the dates the
apps' own tests expect from them; `test/skip_ahead_test.dart` checks that
starting near the range finds exactly what walking from the first
occurrence finds. The calendar-file tests come from ZT Calendar
(`ics_calendar_test.dart`), ZT Mail (`ics_invite_test.dart`) and ZT Clock
(`holidays_test.dart`); `ics_lines_test.dart` covers broken input.
