// The public holiday calendars ZT Calendar and ZT Clock offer, and Clock's
// reading of one into days off. Both apps had the same list.

import 'ics/ics_file.dart';
import 'ics/ics_line.dart';

/// A public holiday calendar: one of Google Calendar's public holiday
/// feeds, downloaded like any web file, with no Google account and nothing
/// about the user sent.
class HolidayFeed {
  const HolidayFeed(this.name, this.feedId);

  /// English name; ZT Calendar translates it for display.
  final String name;

  /// Google's id for the feed (`en.jewish`), which apps store as the
  /// chosen calendar.
  final String feedId;

  /// The feed's address.
  String get url => 'https://calendar.google.com/calendar/ical/'
      '${Uri.encodeComponent('$feedId#holiday@group.v.calendar.google.com')}'
      '/public/basic.ics';

  /// [url] as a Uri.
  Uri get uri => Uri.parse(url);

  /// The feed with [feedId] [id], or null.
  static HolidayFeed? byId(String? id) {
    for (final f in all) {
      if (f.feedId == id) return f;
    }
    return null;
  }

  /// Every feed the apps offer, in the order they show them.
  static const all = [
    HolidayFeed('Israel (Jewish holidays)', 'en.jewish'),
    HolidayFeed('Israel (Jewish holidays, Hebrew)', 'iw.jewish'),
    HolidayFeed('United States', 'en.usa'),
    HolidayFeed('United Kingdom', 'en.uk'),
    HolidayFeed('Canada', 'en.canadian'),
    HolidayFeed('Australia', 'en.australian'),
    HolidayFeed('Ireland', 'en.irish'),
    HolidayFeed('Germany', 'en.german'),
    HolidayFeed('France', 'en.french'),
    HolidayFeed('Italy', 'en.italian'),
    HolidayFeed('Spain', 'en.spain'),
    HolidayFeed('Netherlands', 'en.dutch'),
    HolidayFeed('Portugal', 'en.portuguese'),
    HolidayFeed('Poland', 'en.polish'),
    HolidayFeed('Sweden', 'en.swedish'),
    HolidayFeed('Russia', 'en.russian'),
    HolidayFeed('India', 'en.indian'),
    HolidayFeed('Japan', 'en.japanese'),
    HolidayFeed('China', 'en.china'),
    HolidayFeed('Brazil', 'en.brazilian'),
    HolidayFeed('Mexico', 'en.mexican'),
    HolidayFeed('South Africa', 'en.sa'),
    HolidayFeed('Christian holidays', 'en.christian'),
    HolidayFeed('Islamic holidays', 'en.islamic'),
  ];

  @override
  bool operator ==(Object other) =>
      other is HolidayFeed && other.feedId == feedId && other.name == name;

  @override
  int get hashCode => Object.hash(name, feedId);
}

/// One day of a holiday; a holiday over several days is one per day. From
/// ZT Clock, which keeps these (as [toJson]) to skip alarms on days off.
class Holiday {
  const Holiday(this.day, this.name, {this.public = false});

  /// yyyy-MM-dd ([dayOf]).
  final String day;

  /// The holiday's name; two on one day are joined with ", ".
  final String name;

  /// The feed marks it a public holiday (a day off), not an observance.
  final bool public;

  /// The same keys ZT Clock stores.
  Map<String, Object?> toJson() => {'d': day, 'n': name, 'p': public};

  static Holiday? fromJson(Object? j) {
    if (j is! Map) return null;
    final d = j['d'];
    if (d is! String) return null;
    final n = j['n'];
    return Holiday(d, n is String ? n : '', public: j['p'] == true);
  }

  /// [d]'s date as yyyy-MM-dd.
  static String dayOf(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  /// The all-day events of the .ics file [text], one [Holiday] per day,
  /// sorted by day. Timed and cancelled events are left out (a holiday is a
  /// whole day), as is anything past an event's first 14 days. A day is
  /// public when any event on it has a description starting "Public
  /// holiday", as Google's feeds write.
  static List<Holiday> parseAll(String text) {
    final out = <String, Holiday>{};
    for (final e in IcsFile.parse(text).events) {
      final start = e.start;
      if (start == null || !start.isDate || e.cancelled) continue;
      final first = e.localStart!;
      final end = e.localEnd!;
      final name = _oneLine(e.line('SUMMARY')?.value);
      final public = _oneLine(
        e.line('DESCRIPTION')?.value,
      ).toLowerCase().startsWith('public holiday');
      for (var d = first;
          d.isBefore(end) && d.difference(first).inDays < 14;
          d = DateTime(d.year, d.month, d.day + 1)) {
        final key = dayOf(d);
        final old = out[key];
        out[key] = Holiday(
          key,
          old == null ? name : '${old.name}, $name',
          public: public || (old?.public ?? false),
        );
      }
    }
    return out.values.toList()..sort((a, b) => a.day.compareTo(b.day));
  }

  /// A TEXT value on one line: escapes read, line breaks as spaces.
  static String _oneLine(String? value) =>
      icsText(value ?? '').replaceAll('\n', ' ').trim();

  @override
  bool operator ==(Object other) =>
      other is Holiday &&
      other.day == day &&
      other.name == name &&
      other.public == public;

  @override
  int get hashCode => Object.hash(day, name, public);

  @override
  String toString() => '$day $name${public ? ' (public)' : ''}';
}
