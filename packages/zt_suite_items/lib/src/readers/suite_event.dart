import 'package:flutter/foundation.dart';
import 'package:timezone/timezone.dart' as tz;

import 'json_fields.dart';
import 'recurrence.dart';
import 'time_zones.dart';

/// A ZT Calendar event or repeating series, read from its JSON (ZT
/// Calendar's `CalendarEvent.toJson`). Events are items of kind `event`;
/// older ones have no kind. Calendars and other records have a kind of
/// their own and aren't read.
///
/// [start] and [end] are local times; for an all-day event they are local
/// midnights and [end] is the day after the last day.
@immutable
class SuiteEvent {
  const SuiteEvent({
    required this.id,
    required this.title,
    required this.start,
    required this.end,
    this.allDay = false,
    this.calendarId = defaultCalendarId,
    this.description = '',
    this.location = '',
    this.rrule,
    this.exceptions = const {},
    this.seriesId,
    this.originalStart,
    this.timeZone,
    this.conferenceUrl,
    this.reminders = const [],
    this.noteIds = const [],
    this.contactIds = const [],
    this.taskIds = const [],
    this.guestEmails = const [],
    this.outOfOffice = false,
  });

  static const defaultCalendarId = 'default';

  final String id;
  final String title;
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final String calendarId;
  final String description;
  final String location;

  /// RFC 5545 RRULE text without `RRULE:`, or null.
  final String? rrule;

  /// Starts removed from (or moved out of) the series.
  final Set<DateTime> exceptions;

  /// For a changed occurrence: its series, and the start it had there.
  final String? seriesId;
  final DateTime? originalStart;

  /// The IANA zone a repeating event keeps its wall-clock time in, or null
  /// for the phone's own zone.
  final String? timeZone;
  final String? conferenceUrl;

  /// Minutes before the start (for all-day events, before 9:00 that day).
  final List<int> reminders;
  final List<String> noteIds;
  final List<String> contactIds;
  final List<String> taskIds;
  final List<String> guestEmails;
  final bool outOfOffice;

  Duration get duration => end.difference(start);
  RecurrenceRule? get recurrence =>
      seriesId == null ? RecurrenceRule.tryParse(rrule) : null;
  bool get repeats => recurrence != null;

  /// [title], or [untitled] in the reader's language when it's empty.
  String displayTitle(String untitled) => title.isEmpty ? untitled : title;

  /// Starts of this event's occurrences in `[from, to)`, leaving out
  /// [exceptions] and [moved]. A repeating timed event with a [timeZone]
  /// is expanded on that zone's wall clock, as ZT Calendar shows it (ZT
  /// Phone used to expand it on the phone's clock, an hour off across a
  /// daylight-saving change in another zone).
  List<DateTime> occurrenceStarts(
    DateTime from,
    DateTime to, {
    Set<DateTime> moved = const {},
    int limit = 2000,
  }) {
    final rule = recurrence;
    if (rule == null) {
      return !start.isBefore(from) && start.isBefore(to) ? [start] : [];
    }
    final skip = {...exceptions, ...moved};
    final zone = allDay ? null : SuiteZones.of(timeZone);
    if (zone == null) {
      return rule.between(start, from, to, exclude: skip, limit: limit);
    }
    // Expand on the zone's wall clock, UNTIL included, then turn each
    // start back into an instant. The slack around the window and the
    // left-out starts mustn't use up [limit], so it applies afterwards.
    final until = _untilWallIn(zone);
    final wallRule = until == null ? rule : rule.copyWith(until: until);
    const slack = Duration(days: 2);
    return [
      for (final w in wallRule.between(
        SuiteZones.wallClockIn(zone, start),
        SuiteZones.wallClockIn(zone, from).subtract(slack),
        SuiteZones.wallClockIn(zone, to).add(slack),
        limit: limit + skip.length + 32,
      ))
        if (SuiteZones.instantFromWall(zone, w) case final t
            when !t.isBefore(from) && t.isBefore(to) && !skip.contains(t))
          t,
    ].take(limit).toList();
  }

  /// The rule's UNTIL as wall-clock fields in [zone] (UTC fields, like
  /// [SuiteZones.wallClockIn]): a `...Z` stamp is an instant and is
  /// converted; a floating time or a date is already that zone's wall
  /// clock. Null without UNTIL.
  DateTime? _untilWallIn(tz.Location zone) {
    final text = rrule;
    if (text == null) return null;
    final m = RegExp(r'(?:^|;)UNTIL=([0-9TZ]+)', caseSensitive: false)
        .firstMatch(
            text.replaceFirst(RegExp('^RRULE:', caseSensitive: false), ''));
    if (m == null) return null;
    final raw = m.group(1)!.toUpperCase();
    final local = RecurrenceRule.parseUntil(raw);
    if (local == null) return null;
    if (raw.endsWith('Z')) return SuiteZones.wallClockIn(zone, local);
    return DateTime.utc(local.year, local.month, local.day, local.hour,
        local.minute, local.second);
  }

  /// The end of the occurrence starting at [s]. All-day occurrences keep
  /// their length in days, so a daylight-saving change inside one doesn't
  /// move its end off midnight.
  DateTime endFor(DateTime s) {
    if (!allDay) return s.add(duration);
    return DateTime(s.year, s.month, s.day + _days);
  }

  /// An all-day event's length in calendar days.
  int get _days => (duration.inHours / 24).round();

  static DateTime? _parseTime(Object? v) {
    if (v is! String) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(v);
    if (m != null) {
      return DateTime(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    }
    return DateTime.tryParse(v)?.toLocal();
  }

  static SuiteEvent? fromItem(String id, Map<String, Object?>? json) {
    if (json == null) return null;
    final kind = json['kind'];
    if (kind != null && kind != 'event') return null;
    final start = _parseTime(json['start']);
    if (start == null) return null;
    final allDay = json['allDay'] == true;
    var end = _parseTime(json['end']);
    if (end == null || end.isBefore(start)) {
      end = allDay
          ? DateTime(start.year, start.month, start.day + 1)
          : start.add(const Duration(hours: 1));
    }
    final calendar = str(json['calendarId']);
    final rule = str(json['rrule']);
    final zone = str(json['tz']);
    final series = str(json['seriesId']);
    final conference = str(json['conference']);
    return SuiteEvent(
      id: id,
      title: str(json['title']),
      start: start,
      end: end,
      allDay: allDay,
      calendarId: calendar.isEmpty ? defaultCalendarId : calendar,
      description: str(json['description']),
      location: str(json['location']),
      rrule: rule.isEmpty ? null : rule,
      exceptions: {
        for (final s in strs(json['exdates']))
          if (_parseTime(s) case final DateTime d) d,
      },
      seriesId: series.isEmpty ? null : series,
      originalStart: _parseTime(json['originalStart']),
      timeZone: zone.isEmpty ? null : zone,
      conferenceUrl: conference.isEmpty ? null : conference,
      reminders: [
        if (json['reminders'] case final List list)
          for (final r in list)
            if (r is num) r.toInt(),
      ],
      noteIds: strs(json['noteIds']),
      contactIds: strs(json['contactIds']),
      taskIds: strs(json['taskIds']),
      guestEmails: strs(json['guestEmails']),
      outOfOffice: json['ooo'] == true,
    );
  }
}

/// One occurrence of a [SuiteEvent], in local time.
@immutable
class SuiteOccurrence {
  const SuiteOccurrence(this.event, this.start, this.end);

  final SuiteEvent event;
  final DateTime start;
  final DateTime end;

  @override
  bool operator ==(Object other) =>
      other is SuiteOccurrence &&
      other.event.id == event.id &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(event.id, start, end);
}

abstract final class SuiteEvents {
  /// Every occurrence of [events] that overlaps `[from, to)`, by start. A
  /// changed occurrence (its own event with `seriesId`) replaces the
  /// series' own at its original start, even when the series doesn't list
  /// that start in its exceptions.
  static List<SuiteOccurrence> between(
    Iterable<SuiteEvent> events,
    DateTime from,
    DateTime to, {
    int limit = 2000,
  }) {
    final moved = <String, Set<DateTime>>{};
    for (final e in events) {
      if ((e.seriesId, e.originalStart)
          case (final String s, final DateTime o)) {
        (moved[s] ??= {}).add(o);
      }
    }
    final out = <SuiteOccurrence>[];
    for (final e in events) {
      if (!e.repeats) {
        if (e.end.isAfter(from) && e.start.isBefore(to)) {
          out.add(SuiteOccurrence(e, e.start, e.end));
        }
        continue;
      }
      // Look back far enough for an occurrence that started earlier and is
      // still going: in whole days for all-day events, whose length in
      // hours changes with daylight saving.
      final back = e.allDay
          ? DateTime(from.year, from.month, from.day - e._days)
          : from.subtract(e.duration);
      for (final s in e.occurrenceStarts(
        back,
        to,
        moved: moved[e.id] ?? const {},
        limit: limit,
      )) {
        final end = e.endFor(s);
        if (end.isAfter(from) || s == from) out.add(SuiteOccurrence(e, s, end));
      }
    }
    out.sort((a, b) => a.start.compareTo(b.start));
    return out;
  }
}
