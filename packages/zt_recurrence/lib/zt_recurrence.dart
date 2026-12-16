/// Time for the Zero-Trust apps, in pure Dart:
///
/// - repeating-event rules: [RecurrenceRule] (the part of RFC 5545 `RRULE`
///   calendars use), with [Frequency] and [WeekdayNum];
/// - calendar files: [IcsFile] reads an iCalendar (.ics) file into
///   [IcsEvent]s, with [IcsTime], [IcsPerson], [IcsAlarm] and [IcsZone];
///   [icsLines], [icsText], [icsEscape], [icsParam] and [icsFold] are the
///   line layer for reading and writing;
/// - public holidays: [HolidayFeed.all] and [Holiday.parseAll].
///
/// ZT Calendar, Clock, Phone and Mail each carried their own copies of
/// these; this is the one they share.
library;

export 'src/holidays.dart';
export 'src/ics/ics_file.dart';
export 'src/ics/ics_line.dart';
export 'src/ics/ics_time.dart';
export 'src/recurrence.dart';
