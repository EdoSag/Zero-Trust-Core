import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zt_reminders/src/reminder.dart' show ztMarkPayload;
import 'package:zt_reminders/zt_reminders.dart';

/// The id function as ZT Meds, Calendar, Notes and Contacts carry it
/// (`MedsReminder.idFor`, `ScheduledReminder.idFor`, ...), copied as is.
int appsIdFor(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

void main() {
  group('ztReminderId', () {
    test('gives the ids the apps already set', () {
      const keys = [
        '',
        'note-1',
        'dose|s1|t1|2026-01-12|08:00|2026-01-12T06:00:00.000Z',
        'c1|birthday|2026-5-3|0',
        'snooze|e1|2026-01-01T09:00:00.000Z',
        'שלום',
      ];
      for (final k in keys) {
        expect(ztReminderId(k), appsIdFor(k), reason: k);
      }
      // Fixed values, so a change to either copy shows.
      expect(ztReminderId('note-1'), 1796098195);
      expect(
        ztReminderId('dose|s1|t1|2026-01-12|08:00|2026-01-12T06:00:00.000Z'),
        1212019707,
      );
      expect(ztReminderId('c1|birthday|2026-5-3|0'), 218185542);
    });

    test('same key, same id; always 31 bits', () {
      // Contacts: "same reminder, same id".
      for (var i = 0; i < 500; i++) {
        final key = 'event-$i|${DateTime.utc(2026, 1, 1, i % 24)}';
        final id = ztReminderId(key);
        expect(id, ztReminderId(key));
        expect(id, inInclusiveRange(0, 0x7fffffff));
      }
    });
  });

  group('payloads', () {
    test('come back as the app set them', () {
      for (final p in [
        'note-1|2026-01-12T06:00:00.000Z',
        jsonEncode({'s': 'space', 't': 'treatment', 'd': '2026-01-12'}),
        'item-1|1767225600000',
        '{"e":"e1","t":"Lunch | with Dana"}',
      ]) {
        expect(ztReminderPayload(ztMarkPayload(p, 'at=1;ch=x')), p);
      }
      expect(ztReminderPayload(ztMarkPayload(null, 'at=1;ch=x')), isNull);
      expect(ztReminderPayload(ztMarkPayload('', 'at=1;ch=x')), isNull);
    });

    test('set before the app moved are read as they are', () {
      // Calendar, Notes, Wallet and Contacts payloads already on phones.
      for (final p in [
        'e1|2026-01-01T09:00:00.000Z',
        '{"c":"c1","t":"1767225600000"}',
        'item-1|1767225600000',
      ]) {
        expect(ztReminderPayload(p), p);
      }
      expect(ztReminderPayload(null), isNull);
      expect(ztReminderPayload(''), isNull);
    });

    test('a tap reads the payload without the mark', () {
      final tap = ZtReminderTap.fromResponse(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          id: 7,
          actionId: 'given',
          payload: ztMarkPayload('dose-1', 'at=1;ch=dose_reminders'),
        ),
      );
      expect(tap.id, 7);
      expect(tap.payload, 'dose-1');
      expect(tap.action, 'given');
      expect(tap.response.payload, 'dose-1');
      expect(tap.response.actionId, 'given');
      // A tap on the reminder itself has no action, not an empty one.
      final plain = ZtReminderTap.fromResponse(
        const NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotification,
          actionId: '',
          payload: 'note-1|2026-01-12T06:00:00.000Z',
        ),
      );
      expect(plain.action, isNull);
      expect(plain.payload, 'note-1|2026-01-12T06:00:00.000Z');
    });
  });
}
