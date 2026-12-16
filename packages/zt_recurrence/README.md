# zt_recurrence

Repeating-event rules for the Zero-Trust apps, in pure Dart (no Flutter).
ZT Calendar, Clock and Phone each carried a copy of the same
`recurrence.dart`; this is the one they share.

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

## Use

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

## Tests

```bash
dart pub get && dart test
```

`test/fixed_rules_test.dart` holds a fixed set of rules with the dates the
apps' own tests expect from them; `test/skip_ahead_test.dart` checks that
starting near the range finds exactly what walking from the first
occurrence finds.
