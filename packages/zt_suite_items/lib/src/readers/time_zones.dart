import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

/// The IANA zones repeating events are expanded in. From ZT Calendar's
/// `util/time_zones.dart`.
abstract final class SuiteZones {
  static bool _ready = false;

  /// The IANA zone [id] ("Europe/Berlin"), or null when unknown.
  static tz.Location? of(String? id) {
    if (id == null || id.isEmpty) return null;
    if (!_ready) {
      tzdata.initializeTimeZones();
      _ready = true;
    }
    try {
      return tz.getLocation(id);
    } on Object {
      return null;
    }
  }

  /// [t]'s wall-clock time in [zone], as a UTC DateTime with those fields
  /// (rule expansion works on wall-clock fields; UTC has no daylight-saving
  /// gaps of its own to shift them).
  static DateTime wallClockIn(tz.Location zone, DateTime t) {
    final z = tz.TZDateTime.from(t, zone);
    return DateTime.utc(z.year, z.month, z.day, z.hour, z.minute, z.second);
  }

  /// The instant of wall-clock [wall] (its fields, as from [wallClockIn]) in
  /// [zone], as a local DateTime.
  static DateTime instantFromWall(tz.Location zone, DateTime wall) {
    final z = tz.TZDateTime(zone, wall.year, wall.month, wall.day, wall.hour,
        wall.minute, wall.second);
    return DateTime.fromMillisecondsSinceEpoch(z.millisecondsSinceEpoch);
  }
}
