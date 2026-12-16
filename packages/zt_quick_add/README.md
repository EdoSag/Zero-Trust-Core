# zt_quick_add

Pure Dart, no Flutter. Reads a typed line ("Lunch with Dana tomorrow at 1",
"להתקשר לאמא מחר ב-18:00") into a title, a day, a time, a length, a repeat
and, for tasks, a priority and tags, in English and Hebrew. Everything is
read on the phone; nothing is sent anywhere. One copy for ZT Calendar's and
ZT Tasks' quick add, and the day, time and length readers ZT Assist uses on
what is said.

It depends on `packages/zt_recurrence` for the repeat (`RecurrenceRule`).

## A typed line: `parseQuickAdd`

```dart
final q = parseQuickAdd('Dentist tomorrow 9:30-10:15 at Smile Clinic',
    now: DateTime.now(), readTags: false);
q.title;    // 'Dentist'
q.start;    // tomorrow 09:30
q.end;      // tomorrow 10:15
q.location; // 'Smile Clinic'

final t = parseQuickAdd('take pills every day 8am !high #health',
    readPlace: false);
t.due;      // the next 08:00
t.rule;     // FREQ=DAILY
t.priority; // Priority.high
t.tags;     // ['health']
```

`QuickAdd` gives both views: an event's `start`, `end` and `allDay`, and a
task's `due` (null when nothing dates it). `hasDate`, `hasTime` and
`hasLength` say what the line itself named, `minutes` how long it said,
`repeatStartsToday` whether a weekly repeat begins today.

| App | Call |
| --- | --- |
| ZT Calendar | `parseQuickAdd(text, now: now, defaultMinutes: …, readTags: false)`; `minutes` is the old `lengthMinutes` |
| ZT Tasks | `parseQuickAdd(text, now: now, readPlace: false)`; `due`, `minutes`, `priority` (by name to `TaskPriority`), `rule` (`frequency`, `interval`, `byDay`) |

It is one reader made from ZT Calendar's `lib/util/quick_add.dart` and ZT
Tasks' `lib/core/services/quick_add_parser.dart`. Calendar brought ranges
("1-2pm", "from 3 to 5pm"), places, Hebrew month names and refusing days
that don't exist; Tasks brought "in 20 minutes", parts of the day, lengths
without "for" ("2h", "45 min", "שעה וחצי"), "every 2 weeks", repeats that
start today, priorities and tags. Where the two read a line differently,
the safer reading is kept (each is pinned in `test/shared_test.dart`):

| Line | Shared reading | Before |
| --- | --- | --- |
| `Lunch sun`, `שיעור שני` | text: a short weekday that is also a word needs on / next / this, a Hebrew weekday needs יום | Calendar read a day |
| `Lunch Tue` typed on a Tuesday | next Tuesday, as Tasks and Assist read it | Calendar read today |
| `report next friday` typed on a Tuesday | the Friday of next week (Tasks) | Calendar read this Friday |
| `Buy 1.5 kg`, `Meet 13.30` | text: one dot needs a closing dot, a year or two digits on each side ("25.12") | Calendar read 1 May, 13:30 |
| `Party Feb 30` | text | Tasks read 2 March |
| `Dinner tonight 9pm` | 21:00 | Tasks kept 20:00 and "9pm" in the title |
| `Run tomorrow morning at 7` | 07:00 | Calendar 19:00, Tasks 09:00 |
| `בשעה 6` | 18:00, as "at 6" | Calendar 06:00 |
| `Check in` | `Check in` | Calendar cut a last "in", "on", "at" |
| `tomorrow` alone | the title, no day | Calendar: no title, tomorrow |
| `call 1-2pm` (Tasks) | 13:00 for 60 minutes | Tasks 14:00, with "1" left in the title |

## What is said: `findDay`, `findTime`, `findLength`

ZT Assist's readers (`lib/actions/words.dart`), unchanged except that
`tidy` no longer writes a literal `$1` where it drops a space before a
comma or a full stop ("call , Dana" is "call, Dana"). Each finds one
fact in a sentence and where it was (`Found`), so `without` can leave the
rest as a title. They read speech the way ZT Assist always has, which
differs from a typed line on purpose: "at 7" is 07:00 (an alarm), "next
Monday" is the coming Monday, and spoken numbers ("at seven", "בשבע
וחצי", "half past 7") are understood.

## Tests

`test/calendar_test.dart`, `test/tasks_test.dart` and
`test/words_test.dart` are the apps' own tests, ported; `shared_test.dart`
pins the readings above.

```bash
dart pub get && dart test
```
