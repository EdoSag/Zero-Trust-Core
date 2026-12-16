import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

bool _databaseLoaded = false;

/// The phone's IANA zone id ("Asia/Jerusalem"), as ZT Tasks reads it.
Future<String> ztDeviceTimeZone() async =>
    (await FlutterTimezone.getLocalTimezone()).identifier;

/// Loads the time zone database (once) and makes `tz.local` the phone's
/// own zone, so a repeating reminder keeps its wall-clock time across a
/// daylight saving change. Call once at startup; [ZtReminders.initialize]
/// does.
///
/// [deviceZone] reads the phone's zone id ([ztDeviceTimeZone] when null).
/// When it fails or names a zone the database lacks, `tz.local` stays as it
/// was (UTC unless set before) and that is returned: one-time reminders
/// are instants and don't depend on it.
Future<tz.Location> ztSetUpLocalTimeZone({
  Future<String> Function()? deviceZone,
}) async {
  if (!_databaseLoaded) {
    tzdata.initializeTimeZones();
    _databaseLoaded = true;
  }
  try {
    final id = await (deviceZone ?? ztDeviceTimeZone)();
    tz.setLocalLocation(tz.getLocation(id));
  } on Object {
    // No plugin here (a test, desktop) or an unknown id: keep what we have.
  }
  return tz.local;
}
