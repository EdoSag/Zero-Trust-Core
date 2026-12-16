import '../recurrence.dart';
import 'ics_line.dart';
import 'ics_time.dart';

/// An iCalendar (.ics) file read: a calendar export (Google, Apple,
/// Outlook, Proton), a subscribed feed or an emailed invite. One reader for
/// ZT Calendar's import and subscriptions, ZT Mail's invites and ZT Clock's
/// holiday days; each maps [events] to its own model.
class IcsFile {
  const IcsFile({
    this.name,
    this.method,
    this.events = const [],
    this.zones = const {},
  });

  /// The calendar's own name (`X-WR-CALNAME`, which Google, Outlook and
  /// iCloud set), or null.
  final String? name;

  /// `REQUEST` for an invitation, `CANCEL`, `REPLY`, `PUBLISH`, in upper
  /// case; null for a plain calendar file.
  final String? method;

  /// Every complete VEVENT, in file order: series, changed occurrences
  /// ([IcsEvent.recurrenceId]) and cancelled ones ([IcsEvent.cancelled])
  /// alike.
  final List<IcsEvent> events;

  /// The time zones the file describes (VTIMEZONE), by TZID.
  final Map<String, IcsZone> zones;

  /// The events that aren't one changed occurrence of a series.
  Iterable<IcsEvent> get series => events.where((e) => e.recurrenceId == null);

  /// The changed occurrences of the series [uid].
  Iterable<IcsEvent> occurrencesOf(String uid) =>
      events.where((e) => e.recurrenceId != null && e.uid == uid);

  /// Reads [text]. Never throws: what can't be read is left out.
  ///
  /// - `X-WR-CALNAME` and `METHOD` count only outside any event.
  /// - An event's properties are its own lines, not those of a VALARM (or
  ///   any other part) inside it; alarms are read into [IcsEvent.alarms].
  /// - An event cut off by the end of the text (a truncated file) is left
  ///   out; one whose `END:VEVENT` is missing but whose calendar ends is
  ///   kept.
  /// - Where a property that should be there once is there twice, the first
  ///   counts.
  static IcsFile parse(String text) {
    final lines = icsLines(text);
    final zones = IcsZone.readAll(lines);
    final events = <IcsEvent>[];
    String? name;
    String? method;
    // Components we are inside, outermost first.
    final stack = <String>[];
    List<IcsLine>? own;
    List<IcsAlarm>? alarms;
    List<IcsLine>? alarm;

    void finishAlarm() {
      if (alarm case final a?) alarms?.add(IcsAlarm._(a));
      alarm = null;
    }

    void finishEvent() {
      finishAlarm();
      if (own case final o?) {
        events.add(IcsEvent._(o, alarms ?? const [], zones));
      }
      own = null;
      alarms = null;
    }

    for (final line in lines) {
      final value = line.value.trim().toUpperCase();
      if (line.name == 'BEGIN') {
        stack.add(value);
        if (value == 'VEVENT' && own == null) {
          own = [];
          alarms = [];
        } else if (value == 'VALARM' && own != null && alarm == null) {
          alarm = [];
        }
        continue;
      }
      if (line.name == 'END') {
        final i = stack.lastIndexOf(value);
        if (i < 0) continue; // An END with no BEGIN.
        // Ending a part also ends whatever is still open inside it.
        final closed = stack.sublist(i);
        stack.removeRange(i, stack.length);
        if (closed.contains('VALARM')) finishAlarm();
        if (closed.contains('VEVENT')) finishEvent();
        continue;
      }
      final top = stack.isEmpty ? null : stack.last;
      if (top == 'VEVENT') {
        own?.add(line);
      } else if (top == 'VALARM') {
        alarm?.add(line);
      } else if (top == null || top == 'VCALENDAR') {
        if (line.name == 'X-WR-CALNAME') {
          name ??= icsText(line.value).trim();
        } else if (line.name == 'METHOD') {
          method ??= line.value.trim().toUpperCase();
        }
      }
    }
    // An event still open here was cut off: left out.
    return IcsFile(name: name, method: method, events: events, zones: zones);
  }
}

/// One VEVENT of an [IcsFile].
class IcsEvent {
  IcsEvent._(this.lines, this.alarms, this.zones);

  /// The event's own content lines, in file order (not its alarms').
  final List<IcsLine> lines;

  /// Its VALARMs.
  final List<IcsAlarm> alarms;

  /// The file's time zones, which its times may refer to.
  final Map<String, IcsZone> zones;

  /// The first line named [name], or null.
  IcsLine? line(String name) {
    final n = name.toUpperCase();
    for (final l in lines) {
      if (l.name == n) return l;
    }
    return null;
  }

  /// Every line named [name].
  Iterable<IcsLine> all(String name) {
    final n = name.toUpperCase();
    return lines.where((l) => l.name == n);
  }

  String _text(String name) => icsText(line(name)?.value ?? '').trim();

  /// The UID, or null when there is none.
  String? get uid {
    final v = line('UID')?.value.trim();
    return v == null || v.isEmpty ? null : v;
  }

  String get summary => _text('SUMMARY');
  String get description => _text('DESCRIPTION');
  String get location => _text('LOCATION');

  /// DTSTART, or null when it is missing or not a valid time.
  IcsTime? get start => _time('DTSTART');

  /// DTEND, else DUE, as written (see [localEnd] for the end to show).
  IcsTime? get end => _time('DTEND') ?? _time('DUE');

  /// DURATION.
  Duration? get duration => icsDuration(line('DURATION')?.value ?? '');

  /// The start is a date, not a time.
  bool get allDay => start?.isDate ?? false;

  IcsTime? _time(String name) => switch (line(name)) {
        final l? => IcsTime.of(l),
        null => null,
      };

  /// The RRULE as written, or null.
  String? get rrule {
    final v = line('RRULE')?.value.trim();
    return v == null || v.isEmpty ? null : v;
  }

  /// The RRULE read, or null when there is none or it isn't one
  /// [RecurrenceRule] supports (the event then shows once).
  RecurrenceRule? get rule => RecurrenceRule.tryParse(rrule);

  /// Every EXDATE, from every EXDATE line and every comma-separated value
  /// on it, each with its own line's TZID or VALUE.
  List<IcsTime> get exdates => [
        for (final l in all('EXDATE'))
          for (final v in l.value.split(','))
            if (IcsTime.parse(v, params: l.params) case final t?) t,
      ];

  /// RECURRENCE-ID: the original start of the occurrence this event
  /// changes, or null for a series or a single event.
  IcsTime? get recurrenceId => _time('RECURRENCE-ID');

  /// STATUS in upper case (`CONFIRMED`, `TENTATIVE`, `CANCELLED`), or null.
  String? get status => line('STATUS')?.value.trim().toUpperCase();

  bool get cancelled => status == 'CANCELLED';

  /// SEQUENCE, 0 when missing.
  int get sequence => int.tryParse(line('SEQUENCE')?.value.trim() ?? '') ?? 0;

  IcsPerson? get organizer => switch (line('ORGANIZER')) {
        final l? => IcsPerson.of(l),
        null => null,
      };

  List<IcsPerson> get attendees =>
      [for (final l in all('ATTENDEE')) IcsPerson.of(l)];

  /// The video call the event names itself (`X-GOOGLE-CONFERENCE`, then
  /// `CONFERENCE`), or null. [findMeetingLink] finds one in the text.
  String? get conference {
    for (final name in ['X-GOOGLE-CONFERENCE', 'CONFERENCE']) {
      final v = line(name)?.value.trim();
      if (v != null && v.isNotEmpty) return v;
    }
    return null;
  }

  /// The start as ZT Calendar keeps it (see [IcsTime.toLocal]), or null.
  DateTime? get localStart => start?.toLocal(zones);

  /// The end as ZT Calendar keeps it: DTEND (or DUE) when it is after the
  /// start; else the start plus DURATION (for an all-day event, whole days,
  /// rounded up; for a timed one, its days as calendar days in the start's
  /// zone, then its hours exactly); else the next day for an all-day event and the start
  /// itself for a timed one. An all-day event always lasts at least a day.
  DateTime? get localEnd {
    final s = localStart;
    if (s == null) return null;
    final isDay = allDay;
    final e = end?.toLocal(zones);
    DateTime out;
    if (e != null && e.isAfter(s)) {
      out = e;
    } else if (duration case final d? when !d.isNegative) {
      if (isDay) {
        out = DateTime(s.year, s.month, s.day + (d.inSeconds / 86400).ceil());
      } else {
        // Days and weeks are calendar days in the start's zone, so a day
        // across a clock change still ends at the same wall-clock time;
        // hours, minutes and seconds are exact.
        final parts = _durationParts(line('DURATION')!.value)!;
        final t = start!;
        final w = t.wall;
        final dayEnd = IcsTime(
          DateTime.utc(
              w.year, w.month, w.day + parts.days, w.hour, w.minute, w.second),
          isUtc: t.isUtc,
          tzid: t.tzid,
        ).toLocal(zones);
        out = dayEnd.add(parts.time);
      }
    } else {
      out = isDay ? DateTime(s.year, s.month, s.day + 1) : s;
    }
    if (isDay && !out.isAfter(s)) out = DateTime(s.year, s.month, s.day + 1);
    return out;
  }

  /// The EXDATEs as ZT Calendar keeps them (local DateTimes).
  Set<DateTime> get localExdates => {for (final t in exdates) t.toLocal(zones)};

  /// Reminders, in whole minutes before the start, sorted, each once: the
  /// alarms set relative to the start (or to the end, counted back from
  /// it) that go off at or before the start. Alarms at a fixed time and
  /// alarms after the start are left out.
  List<int> get reminders {
    final s = localStart;
    final e = localEnd;
    final out = <int>{};
    for (final a in alarms) {
      final offset = a.offset;
      if (offset == null) continue;
      var before = -offset;
      if (a.fromEnd) {
        if (s == null || e == null) continue;
        before -= e.difference(s);
      }
      if (!before.isNegative) out.add(before.inMinutes);
    }
    return out.toList()..sort();
  }
}

/// One person in an event: its ORGANIZER or an ATTENDEE.
class IcsPerson {
  const IcsPerson(
    this.value, {
    this.name = '',
    this.partstat,
    this.role,
    this.rsvp = false,
  });

  /// Reads an ORGANIZER or ATTENDEE line.
  factory IcsPerson.of(IcsLine line) => IcsPerson(
        line.value.trim(),
        name: line.params['CN']?.trim() ?? '',
        partstat: line.params['PARTSTAT']?.trim().toUpperCase(),
        role: line.params['ROLE']?.trim().toUpperCase(),
        rsvp: line.params['RSVP']?.trim().toUpperCase() == 'TRUE',
      );

  /// The value as written (`mailto:dana@example.com`).
  final String value;

  /// `CN`, or empty.
  final String name;

  /// `NEEDS-ACTION`, `ACCEPTED`, `TENTATIVE`, `DECLINED` (upper case), or
  /// null.
  final String? partstat;

  /// `REQ-PARTICIPANT`, `CHAIR` and so on, or null.
  final String? role;
  final bool rsvp;

  /// The address of a `mailto:` value, or null for any other value.
  String? get email {
    if (!value.toLowerCase().startsWith('mailto:')) return null;
    final e = value.substring(7).trim();
    return e.isEmpty ? null : e;
  }

  /// [name], else the address, else the value.
  String get label => name.isNotEmpty ? name : (email ?? value);
}

/// One VALARM of an event.
class IcsAlarm {
  IcsAlarm._(this.lines);

  final List<IcsLine> lines;

  IcsLine? get _trigger {
    for (final l in lines) {
      if (l.name == 'TRIGGER') return l;
    }
    return null;
  }

  /// `DISPLAY`, `AUDIO`, `EMAIL`, or null.
  String? get action {
    for (final l in lines) {
      if (l.name == 'ACTION') return l.value.trim().toUpperCase();
    }
    return null;
  }

  /// A relative trigger (`-PT10M`), or null for an absolute one.
  Duration? get offset {
    final t = _trigger;
    if (t == null || t.params['VALUE']?.toUpperCase() == 'DATE-TIME') {
      return null;
    }
    return icsDuration(t.value);
  }

  /// The relative trigger counts from the end (`RELATED=END`).
  bool get fromEnd => _trigger?.params['RELATED']?.toUpperCase() == 'END';

  /// An absolute trigger (`VALUE=DATE-TIME`), or null.
  IcsTime? get at {
    final t = _trigger;
    if (t == null || t.params['VALUE']?.toUpperCase() != 'DATE-TIME') {
      return null;
    }
    return IcsTime.of(t);
  }
}

/// A DURATION value (`PT1H`, `-P1DT30M`, `P2W`), or null when it isn't one.
Duration? icsDuration(String value) {
  final parts = _durationParts(value);
  if (parts == null) return null;
  final d = Duration(days: parts.days) + parts.time;
  return parts.negative ? -d : d;
}

/// [icsDuration]'s weeks and days (nominal: a calendar day, 23 or 25 hours
/// across a clock change) apart from its hours, minutes and seconds
/// (exact), as RFC 5545 counts them.
({bool negative, int days, Duration time})? _durationParts(String value) {
  final m = RegExp(
    r'^([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?$',
  ).firstMatch(value.trim().toUpperCase());
  // At least one number: a bare `P` or `PT` is not a duration.
  if (m == null || ![2, 3, 4, 5, 6].any((i) => m.group(i) != null)) {
    return null;
  }
  int n(int i) => int.tryParse(m.group(i) ?? '') ?? 0;
  return (
    negative: m.group(1) == '-',
    days: n(2) * 7 + n(3),
    time: Duration(hours: n(4), minutes: n(5), seconds: n(6)),
  );
}

/// The first video-call link in [text] (Google Meet, Zoom, Teams, Jitsi,
/// Webex, Whereby), or null. From ZT Calendar.
String? findMeetingLink(String text) {
  final m = RegExp(
    r'https://(?:meet\.google\.com|[\w.-]*zoom\.us|teams\.microsoft\.com|teams\.live\.com|meet\.jit\.si|[\w.-]*webex\.com|whereby\.com)/[^\s<>"]*',
    caseSensitive: false,
  ).firstMatch(text);
  return m?.group(0);
}
