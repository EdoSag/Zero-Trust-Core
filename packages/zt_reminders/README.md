# zt_reminders

Local reminders for the Zero-Trust apps, on flutter_local_notifications 23.
Nine apps carried their own copy of this: Calendar, Contacts, Fitness, Meds,
Notes, Quests, Tasks, Time and Wallet.

- **The phone's time zone, once.** `initialize` loads the time zone
  database and sets `tz.local` to the phone's zone (read with
  flutter_timezone, as ZT Tasks did). Repeating reminders keep their
  wall-clock time in it across a daylight saving change.
- **The app's channels**, from the ids, names and settings the app passes.
- **Permission**: notifications, and "Alarms & reminders" when the app asks
  for exact alarms.
- **A sync**: give it the reminders the app wants; it cancels what is no
  longer wanted, sets what is new or changed, and leaves the rest alone.
  One sync at a time, and a sign-out (`cancelAll`) stops a running sync
  before it sets anything more, as ZT Meds and Wallet did.
- **Taps**, the one that launched the app included, kept until the unlocked
  app takes them.

Nothing leaves the phone: no push service is involved.

## Use

```yaml
zt_reminders:
  git: { url: https://github.com/EdoSag/Zero-Trust-Core.git, path: packages/zt_reminders, ref: <sha> }
```

```dart
import 'package:zt_reminders/zt_reminders.dart';

// main(), before runApp: catches the tap that launched the app.
final reminders = ZtReminders.forThisPlatform();
reminders.initialize().ignore();

final channel = ZtReminderChannel(
  id: 'dose_reminders',                 // the app's own id, never a new one
  name: l.reminderChannel,              // the app's language
  description: l.reminderChannelHint,
  importance: Importance.high,
  priority: Priority.high,
  category: AndroidNotificationCategory.reminder,
  visibility: NotificationVisibility.private,
);
await reminders.createChannels([channel]);
await reminders.requestPermission(exactAlarms: true);

await reminders.sync([
  ZtReminder.at(
    id: ztReminderId(key),              // the app's own id
    at: dose.at,                        // an instant
    title: title, body: body, payload: target.encode(),
    channel: channel, exact: true,
    actions: [ZtReminderAction('given', l.markGiven, opensApp: true)],
  ),
  ZtReminder.repeating(
    id: 1010,
    repeat: const ZtRepeat.daily(22, 0), // or ZtRepeat.weekly(DateTime.monday, 7, 0)
    title: l.bedtimeSoon, channel: sleepChannel,
  ),
]);

for (final tap in reminders.takeTaps()) { /* tap.payload, tap.action */ }
reminders.tapped.listen((_) { /* takeTaps() again */ });
// Or, handled as they come: reminders.taps.listen(...)

await reminders.cancelAll();            // sign-out
```

- **One-time** reminders are instants, handed over in UTC, so the phone's
  zone setting can't move them. A time already past is not set.
- **Repeating** ones come every day, or one day of the week, at a
  wall-clock time in the phone's zone. When the clocks skip that time on
  the next day (spring forward), they start the day after, so the phone
  keeps repeating the time asked for.
- **Exact** alarms only where the reminder asks for one and the phone allows
  it; otherwise a few minutes late rather than failing.
- **What counts as changed**: title, body, payload, time, repeat, channel,
  buttons, silence, exact alarms allowed or taken away, or the phone's zone
  for a repeat. The sync keeps that on the phone with
  the payload, so a reminder whose time moved is set again even when its id
  and text didn't change. A tap's payload comes back as the app set it.
- `keep:` on `sync` leaves pending reminders the app sets itself alone (a
  snoozed reminder, Fitness' hourly ones).
- `show` posts a notification at once (a new booking, a task assigned).
- `handleTap` sees every tap first; return true for one the app dealt with
  (Snooze), so it isn't kept.

In tests, and on web and desktop, `ZtMemoryNotifications` keeps everything
in memory: `scheduled`, `channels`, `permissionAsks`, and `tap(...)` to
press one.

## Move an app

The ids are the app's own and must stay exactly as they are. A changed
notification id leaves the old reminder set and shows both; a changed
channel id makes a new channel and loses the person's settings for the old
one (sound, importance, turned off).

1. Keep building ids as before: the same keys through `ztReminderId` (the
   same FNV-1a as Meds, Calendar, Notes and Contacts), or the same fixed
   numbers (Fitness 1001 to 1012, Quests 100 to 114, Time 2). ZT Tasks'
   `task.id.hashCode` stays `task.id.hashCode`.
2. Pass the same channel ids, names, descriptions and importance.
3. Pass the same payload text. Payloads set before the move still read
   right (`ztReminderPayload` returns them as they are).
4. Build the wanted list where the app built it and call `sync` with all
   of it, instead of the wrapper's own sync, schedule or cancel loop.
   The first sync after the update sets each reminder again under the same
   id, once (the phone now also keeps its time), so nothing doubles.
5. Delete the app's wrapper and its `initializeTimeZones` calls: loading
   the database again resets `tz.local` to UTC. The time zone is set by
   `initialize`.
6. A background button handler (`onBackgroundResponse`, a top-level
   `@pragma('vm:entry-point')` function) reads the payload through
   `ztReminderPayload(response.payload)`.
7. A notification the app still schedules itself (Calendar's snooze,
   Fitness' hourly ones with `periodicallyShow`) goes in `keep:`, or the
   sync cancels it.

Not here, because only one app needs it: Fitness' `periodicallyShow`
(hourly and weekly from now), iOS notification categories (Tasks), and
Time's native running notification.
