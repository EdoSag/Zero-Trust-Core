import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'ics_line.dart';

/// A DATE or DATE-TIME value of an iCalendar file (DTSTART, DTEND,
/// EXDATE, RECURRENCE-ID), as written. [instant] and [toLocal] say when it
/// is.
class IcsTime {
  const IcsTime(this.wall,
      {this.isDate = false, this.isUtc = false, this.tzid});

  /// The written date and time as the fields of a UTC DateTime (midnight
  /// for a date). Not an instant unless [isUtc].
  final DateTime wall;

  /// A DATE (an all-day value), not a DATE-TIME.
  final bool isDate;

  /// Written with `Z`: [wall] is the instant.
  final bool isUtc;

  /// The `TZID` parameter as written, for a DATE-TIME without `Z`.
  final String? tzid;

  /// A DATE-TIME with neither `Z` nor `TZID`: the same wall-clock time
  /// wherever it is read.
  bool get isFloating => !isDate && !isUtc && tzid == null;

  /// The value of [line], or null when it isn't a valid date or date-time.
  static IcsTime? of(IcsLine line) => parse(line.value, params: line.params);

  /// Reads `20261224` (a date), `20261210T100000Z` (UTC) or
  /// `20261210T100000` (with [params]' `TZID`, or floating). Seconds may be
  /// left out. `VALUE=DATE` makes it a date even when a time follows (some
  /// exporters write one). A day or time that doesn't exist (`20260230`,
  /// `T250000`) is null rather than rolled over into the next month.
  static IcsTime? parse(String value, {Map<String, String> params = const {}}) {
    final v = value.trim().toUpperCase();
    final isDateValue = params['VALUE']?.toUpperCase() == 'DATE';
    if (isDateValue || RegExp(r'^\d{8}$').hasMatch(v)) {
      final m = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(v);
      if (m == null) return null;
      final d = _valid(_g(m, 1), _g(m, 2), _g(m, 3));
      return d == null ? null : IcsTime(d, isDate: true);
    }
    final m = RegExp(
      r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})?(Z)?$',
    ).firstMatch(v);
    if (m == null) return null;
    final d = _valid(
      _g(m, 1),
      _g(m, 2),
      _g(m, 3),
      _g(m, 4),
      _g(m, 5),
      // A leap second (60) reads as the second before.
      _g(m, 6).clamp(0, 59),
    );
    if (d == null) return null;
    if (m.group(7) != null) return IcsTime(d, isUtc: true);
    final id = params['TZID']?.trim();
    return IcsTime(d, tzid: id == null || id.isEmpty ? null : id);
  }

  static int _g(RegExpMatch m, int i) => int.parse(m.group(i) ?? '0');

  static DateTime? _valid(int y, int mo, int d,
      [int h = 0, int mi = 0, int s = 0]) {
    final t = DateTime.utc(y, mo, d, h, mi, s);
    if (t.year != y || t.month != mo || t.day != d || t.hour != h) return null;
    if (t.minute != mi || t.second != s) return null;
    return t;
  }

  /// [tzid] as a zone the time-zone database knows (`Europe/Berlin`), or
  /// null for a date, UTC, a floating time or a zone it doesn't know.
  String? get zone => isDate || isUtc ? null : ianaZone(tzid);

  /// The instant this is, as a UTC DateTime: [wall] for UTC; in [tzid]'s
  /// zone when the time-zone database knows it ([ianaZone]), else by the
  /// file's own VTIMEZONE in [zones]; a floating time on the phone's clock.
  /// Null for a date, and for a TZID that neither describes.
  DateTime? instant([Map<String, IcsZone> zones = const {}]) {
    if (isDate) return null;
    if (isUtc) return wall;
    final id = tzid;
    if (id == null) {
      return DateTime(wall.year, wall.month, wall.day, wall.hour, wall.minute,
              wall.second)
          .toUtc();
    }
    final location = _location(ianaZone(id));
    if (location != null) {
      final t = tz.TZDateTime(location, wall.year, wall.month, wall.day,
          wall.hour, wall.minute, wall.second);
      return DateTime.fromMillisecondsSinceEpoch(t.millisecondsSinceEpoch,
          isUtc: true);
    }
    final offset = zones[id]?.offsetAt(wall);
    return offset == null ? null : wall.subtract(offset);
  }

  /// As ZT Calendar keeps it: a date at local midnight, a time as a local
  /// DateTime, and a time in a zone neither the database nor the file
  /// describes read on the phone's clock, like a floating one.
  DateTime toLocal([Map<String, IcsZone> zones = const {}]) {
    if (isDate) return DateTime(wall.year, wall.month, wall.day);
    return instant(zones)?.toLocal() ??
        DateTime(wall.year, wall.month, wall.day, wall.hour, wall.minute,
            wall.second);
  }

  /// [tzid] as a time-zone database name: as written, without a
  /// `/mozilla.org/20050126_1/` style prefix or a leading `/`, or one of the
  /// Windows zone names Outlook writes. Null when the database doesn't
  /// know it.
  static String? ianaZone(String? tzid) {
    if (tzid == null) return null;
    final id = tzid.trim();
    if (id.isEmpty) return null;
    final candidates = [
      id,
      if (RegExp(r'^/[^/]+/[^/]+/').firstMatch(id) case final m?)
        id.substring(m.end),
      if (id.startsWith('/')) id.substring(1),
    ];
    for (final c in candidates) {
      final name = _windowsZones[c] ?? c;
      if (_location(name) != null) return name;
    }
    return null;
  }

  static bool _ready = false;

  static tz.Location? _location(String? name) {
    if (name == null || name.isEmpty) return null;
    if (!_ready) {
      tzdata.initializeTimeZones();
      _ready = true;
    }
    try {
      return tz.getLocation(name);
    } on Object {
      return null;
    }
  }

  /// From ZT Calendar: the Windows names Outlook and Exchange write.
  static const _windowsZones = {
    'UTC': 'UTC',
    'GMT Standard Time': 'Europe/London',
    'W. Europe Standard Time': 'Europe/Berlin',
    'Central Europe Standard Time': 'Europe/Budapest',
    'Romance Standard Time': 'Europe/Paris',
    'Central European Standard Time': 'Europe/Warsaw',
    'E. Europe Standard Time': 'Europe/Chisinau',
    'FLE Standard Time': 'Europe/Kiev',
    'GTB Standard Time': 'Europe/Bucharest',
    'Israel Standard Time': 'Asia/Jerusalem',
    'Russian Standard Time': 'Europe/Moscow',
    'Eastern Standard Time': 'America/New_York',
    'Central Standard Time': 'America/Chicago',
    'Mountain Standard Time': 'America/Denver',
    'Pacific Standard Time': 'America/Los_Angeles',
    'India Standard Time': 'Asia/Kolkata',
    'China Standard Time': 'Asia/Shanghai',
    'Tokyo Standard Time': 'Asia/Tokyo',
    'AUS Eastern Standard Time': 'Australia/Sydney',
  };

  @override
  bool operator ==(Object other) =>
      other is IcsTime &&
      other.wall == wall &&
      other.isDate == isDate &&
      other.isUtc == isUtc &&
      other.tzid == tzid;

  @override
  int get hashCode => Object.hash(wall, isDate, isUtc, tzid);

  @override
  String toString() {
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${wall.year.toString().padLeft(4, '0')}'
        '${two(wall.month)}${two(wall.day)}';
    if (isDate) return date;
    final time = '${two(wall.hour)}${two(wall.minute)}${two(wall.second)}';
    return '${tzid == null ? '' : 'TZID=$tzid:'}${date}T$time${isUtc ? 'Z' : ''}';
  }
}

/// One time zone a file describes itself (VTIMEZONE): its fixed offset, or
/// the yearly rules that switch between standard and summer time. From ZT
/// Mail, which reads invites from calendars whose zone names the database
/// may not know ("Customized Time Zone").
class IcsZone {
  IcsZone(this.id);

  /// The TZID the file's times refer to it by.
  final String id;

  /// Yearly switches: to [offset] on the [week]th [weekday] (from the end
  /// when negative) of [month], at [hour] wall-clock time, from the
  /// observance's DTSTART ([start]) up to its RRULE `UNTIL` ([until], the
  /// last switch included). [from] is TZOFFSETFROM, the offset before.
  final rules = <({
    Duration offset,
    Duration? from,
    int month,
    int week,
    int weekday,
    int hour,
    DateTime? start,
    DateTime? until,
  })>[];

  /// One-off switches: observances with a DTSTART and no yearly rule, to
  /// [offset] at wall-clock time [at].
  final changes = <({Duration offset, Duration? from, DateTime at})>[];

  /// The offset of an observance with no yearly rule and no readable
  /// DTSTART, and the offset before the first switch when there is one.
  Duration? fixed;

  /// The offset from UTC at wall-clock time [wall] (UTC fields) in this
  /// zone: the one the last switch at or before [wall] set. A rule that
  /// ended (`UNTIL`) or had not begun yet (DTSTART) switches nothing.
  Duration? offsetAt(DateTime wall) {
    if (rules.isEmpty && changes.isEmpty) return fixed;
    DateTime? best;
    Duration? offset;
    void consider(DateTime at, Duration to) {
      if (!at.isAfter(wall) && (best == null || at.isAfter(best!))) {
        best = at;
        offset = to;
      }
    }

    DateTime day(DateTime t) => DateTime.utc(t.year, t.month, t.day);
    for (final r in rules) {
      final until = r.until;
      final start = r.start;
      // The last year this rule can have switched in by [wall].
      final last =
          until != null && until.year < wall.year ? until.year : wall.year;
      for (final year in [last - 1, last]) {
        final at = _nthWeekday(year, r.month, r.week, r.weekday, r.hour);
        // UNTIL is often in UTC while [at] is wall-clock, so compare whole
        // days: the switch on UNTIL's day is the rule's last.
        if (until != null && day(at).isAfter(day(until))) continue;
        if (start != null && day(at).isBefore(day(start))) continue;
        consider(at, r.offset);
      }
    }
    for (final c in changes) {
      consider(c.at, c.offset);
    }
    if (offset != null) return offset;
    // Before the first switch: the offset it switched from.
    final firsts = [
      for (final r in rules)
        if (r.start != null) (at: r.start!, from: r.from ?? r.offset),
      for (final c in changes) (at: c.at, from: c.from ?? c.offset),
    ]..sort((a, b) => a.at.compareTo(b.at));
    return fixed ??
        (firsts.isNotEmpty ? firsts.first.from : null) ??
        (rules.isNotEmpty ? rules.first.offset : null);
  }

  static DateTime _nthWeekday(
    int year,
    int month,
    int week,
    int weekday,
    int hour,
  ) {
    if (week > 0) {
      final first = DateTime.utc(year, month);
      final shift = (weekday - first.weekday + 7) % 7;
      return DateTime.utc(year, month, 1 + shift + 7 * (week - 1), hour);
    }
    final last = DateTime.utc(year, month + 1, 0);
    final shift = (last.weekday - weekday + 7) % 7;
    return DateTime.utc(year, month, last.day - shift - 7 * (-week - 1), hour);
  }

  /// Every VTIMEZONE in [lines], by TZID.
  static Map<String, IcsZone> readAll(List<IcsLine> lines) {
    final zones = <String, IcsZone>{};
    IcsZone? zone;
    var inZone = false;
    var inPart = false;
    Duration? to;
    Duration? from;
    String? rrule;
    String? start;
    for (final l in lines) {
      final value = l.value.trim().toUpperCase();
      if (l.name == 'BEGIN' && value == 'VTIMEZONE') {
        zone = null;
        inZone = true;
        inPart = false;
      } else if (l.name == 'END' && value == 'VTIMEZONE') {
        zone = null;
        inZone = false;
        inPart = false;
      } else if (!inZone) {
        continue;
      } else if (l.name == 'BEGIN' &&
          (value == 'STANDARD' || value == 'DAYLIGHT')) {
        inPart = true;
        to = null;
        from = null;
        rrule = null;
        start = null;
      } else if (l.name == 'END' &&
          (value == 'STANDARD' || value == 'DAYLIGHT')) {
        inPart = false;
        final z = zone;
        final offset = to;
        if (z == null || offset == null) continue;
        final parts = {
          for (final p in (rrule ?? '').toUpperCase().split(';'))
            if (p.indexOf('=') case final eq when eq > 0)
              p.substring(0, eq).trim(): p.substring(eq + 1).trim(),
        };
        final month = int.tryParse(parts['BYMONTH'] ?? '');
        final byDay =
            RegExp(r'^([+-]?\d)?([A-Z]{2})$').firstMatch(parts['BYDAY'] ?? '');
        final weekday = _days[byDay?.group(2)];
        final s = start ?? '';
        final hour =
            int.tryParse(s.length >= 11 ? s.substring(9, 11) : '') ?? 2;
        final startAt = IcsTime.parse(s)?.wall;
        if (month != null && month >= 1 && month <= 12 && weekday != null) {
          final week = int.tryParse(byDay?.group(1) ?? '1') ?? 1;
          z.rules.add((
            offset: offset,
            from: from,
            month: month,
            week: week == 0 ? 1 : week,
            weekday: weekday,
            hour: hour,
            start: startAt,
            until: IcsTime.parse(parts['UNTIL'] ?? '')?.wall,
          ));
        } else if (rrule == null && startAt != null) {
          z.changes.add((offset: offset, from: from, at: startAt));
        } else {
          z.fixed ??= offset;
        }
      } else if (zone == null && !inPart && l.name == 'TZID') {
        final id = l.value.trim();
        if (id.isNotEmpty) zone = zones[id] = IcsZone(id);
      } else if (inPart && l.name == 'TZOFFSETTO') {
        to = _offset(l.value);
      } else if (inPart && l.name == 'TZOFFSETFROM') {
        from = _offset(l.value);
      } else if (inPart && l.name == 'RRULE') {
        rrule = l.value;
      } else if (inPart && l.name == 'DTSTART') {
        start = l.value.trim();
      }
    }
    return zones;
  }

  static const _days = {
    'MO': 1,
    'TU': 2,
    'WE': 3,
    'TH': 4,
    'FR': 5,
    'SA': 6,
    'SU': 7,
  };

  static Duration? _offset(String s) {
    final m = RegExp(r'^([+-])(\d{2})(\d{2})').firstMatch(s.trim());
    if (m == null) return null;
    final d = Duration(
      hours: int.parse(m.group(2)!),
      minutes: int.parse(m.group(3)!),
    );
    return m.group(1) == '-' ? -d : d;
  }
}
