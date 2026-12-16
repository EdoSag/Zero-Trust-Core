import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_suite_items/zt_suite_items.dart';

void main() {
  group('SuiteTask', () {
    Map<String, Object?> task([Map<String, Object?> more = const {}]) => {
          'title': 'Pay rent',
          'priority': 'high',
          'dueDate': DateTime(2026, 12, 20, 18, 30).toIso8601String(),
          'isCompleted': false,
          'isArchived': false,
          'deletedAt': null,
          'subTasks': [
            {'title': 'Find the letter', 'isCompleted': true},
            {'title': ''},
          ],
          '_v': 1,
          ...more,
        };

    test('reads a task', () {
      final t = SuiteTask.fromItem('t1', task())!;
      expect(t.title, 'Pay rent');
      expect(t.priority, 'high');
      expect(t.due, DateTime(2026, 12, 20, 18, 30));
      expect(t.hasTime, isTrue);
      expect(t.dueDay, '2026-12-20');
      expect(t.listId, SuiteTaskList.defaultId);
      expect(t.subTasks, ['Find the letter']);
      expect(t.isLive, isTrue);
    });

    test('an archived task is not live', () {
      expect(SuiteTask.fromItem('t1', task({'isArchived': true}))!.isLive,
          isFalse);
      expect(
        SuiteTask.fromItem('t1', task({'deletedAt': '2026-12-01T10:00:00Z'}))!
            .isLive,
        isFalse,
      );
    });

    test('a due day at midnight or 23:59 has no time', () {
      for (final h in [(0, 0), (23, 59)]) {
        final t = SuiteTask.fromItem(
          't1',
          task({
            'dueDate': DateTime(2026, 12, 20, h.$1, h.$2).toIso8601String(),
          }),
        )!;
        expect(t.hasTime, isFalse);
      }
    });

    test('lists and other kinds are not tasks', () {
      expect(SuiteTask.fromItem('l', {'kind': 'task_list', 'name': 'Work'}),
          isNull);
      expect(SuiteTask.fromItem('x', null), isNull);
      expect(
        SuiteTaskList.fromItem('l', {'kind': 'task_list', 'name': 'Work'})!
            .name,
        'Work',
      );
    });

    test('the untitled fallback is the caller\'s', () {
      final t = SuiteTask.fromItem('t1', task({'title': '  '}))!;
      expect(t.displayTitle('Ohne Titel'), 'Ohne Titel');
    });

    test('new and completed JSON keep ZT Tasks\' shape', () {
      final now = DateTime(2026, 12, 16, 9);
      final json = SuiteTask.newJson(
        title: 'Call Dana',
        due: DateTime(2026, 12, 18, 15, 45),
        now: now,
      );
      expect(json['_v'], 1);
      expect(json['dueDate'], DateTime(2026, 12, 18).toIso8601String());
      final read = SuiteTask.fromItem('n', json)!;
      expect(read.title, 'Call Dana');
      expect(read.hasTime, isFalse);

      final done = SuiteTask.completedJson(json, true, now);
      expect(done['isCompleted'], true);
      expect(done['completedAt'], now.toIso8601String());
      expect(done['title'], 'Call Dana');
      expect(SuiteTask.completedJson(done, false, now)['completedAt'], isNull);
    });
  });

  group('SuiteNote', () {
    final at = DateTime(2026, 12, 16);

    test('reads a note and its flags', () {
      final n = SuiteNote.fromItem(
        'n1',
        {
          'title': '',
          'body': 'Groceries\nmilk',
          'tagIds': ['t'],
          'checklist': [
            {'text': 'eggs', 'done': false},
          ],
          'createdAt': '2026-12-01T10:00:00Z',
        },
        at,
      )!;
      expect(n.displayTitle('Untitled'), 'Groceries');
      expect(n.text, 'Groceries\nmilk\neggs');
      expect(n.isLive, isTrue);
      expect(n.updatedAt, at);
    });

    test('locked, archived and trashed notes are not live', () {
      for (final flag in [
        {'locked': true},
        {'archived': true},
        {'trashedAt': '2026-12-01T10:00:00Z'},
      ]) {
        expect(SuiteNote.fromItem('n', {'body': 'x', ...flag}, at)!.isLive,
            isFalse);
      }
    });

    test('an empty note takes the caller\'s fallback', () {
      expect(
        SuiteNote.fromItem('n', {'body': ''}, at)!.displayTitle('Sin título'),
        'Sin título',
      );
    });

    test('notebooks are not notes, and a new note has no version mark', () {
      expect(SuiteNote.fromItem('b', {'kind': 'notebook'}, at), isNull);
      final json = SuiteNote.newJson(title: 'T', body: 'B', now: at);
      expect(json.containsKey('_v'), isFalse);
      expect(SuiteNote.fromItem('n', json, at)!.title, 'T');
    });
  });

  group('SuiteContact', () {
    test('names a contact the same way everywhere', () {
      SuiteContact? c(Map<String, Object?> j) =>
          SuiteContact.fromItem('c', {'kind': 'contact', ...j});
      expect(c({'displayName': 'Dana L', 'firstName': 'Dana'})!.name, 'Dana L');
      expect(c({'firstName': 'Dana', 'lastName': 'Levi'})!.name, 'Dana Levi');
      expect(c({'company': 'Acme'})!.name, 'Acme');
      expect(
        c({
          'emails': ['dana@example.com'],
          'phones': ['+972 50 000 0000'],
        })!
            .name,
        'dana@example.com',
      );
      expect(
        c({
          'phones': ['+972 50 000 0000'],
        })!
            .name,
        '+972 50 000 0000',
      );
      expect(c({}), isNull);
    });

    test('trashed contacts and other kinds are skipped', () {
      expect(
        SuiteContact.fromItem(
            'c', {'kind': 'contact_trash', 'displayName': 'A'}),
        isNull,
      );
      expect(
        SuiteContact.fromItem('c', {
          'kind': 'contact',
          'displayName': 'A',
          'deletedAt': '2026-12-01T10:00:00Z',
        }),
        isNull,
      );
    });

    test('reads birthdays with and without a year', () {
      final c = SuiteContact.fromItem('c', {
        'kind': 'contact',
        'displayName': 'A',
        'birthdays': ['1990-04-12', '--07-03', '1604-01-02', 'soon'],
      })!;
      expect(c.birthdays, [(4, 12, 1990), (7, 3, null), (1, 2, null)]);
    });
  });

  group('SuiteEvent', () {
    test('reads timed and all-day events, and fills a missing end', () {
      final timed = SuiteEvent.fromItem('e', {
        'kind': 'event',
        'title': 'Standup',
        'start': DateTime.utc(2026, 12, 16, 8).toIso8601String(),
        'allDay': false,
      })!;
      expect(timed.start, DateTime.utc(2026, 12, 16, 8).toLocal());
      expect(timed.duration, const Duration(hours: 1));

      final day = SuiteEvent.fromItem('d', {
        'title': 'Holiday',
        'start': '2026-12-24',
        'end': '2026-12-26',
        'allDay': true,
      })!;
      expect(day.start, DateTime(2026, 12, 24));
      expect(day.end, DateTime(2026, 12, 26));
      expect(
          SuiteEvent.fromItem('c', {'kind': 'calendar', 'start': '2026-12-24'}),
          isNull);
    });

    test('expands a series without its exceptions or moved occurrences', () {
      final first = DateTime(2026, 12, 1, 9);
      final series = SuiteEvent(
        id: 's',
        title: 'Gym',
        start: first,
        end: first.add(const Duration(hours: 1)),
        rrule: 'FREQ=DAILY;COUNT=5',
        exceptions: {DateTime(2026, 12, 2, 9)},
      );
      final moved = SuiteEvent(
        id: 'm',
        title: 'Gym',
        start: DateTime(2026, 12, 3, 18),
        end: DateTime(2026, 12, 3, 19),
        seriesId: 's',
        originalStart: DateTime(2026, 12, 3, 9),
      );
      final got = SuiteEvents.between(
        [series, moved],
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 10),
      );
      expect([
        for (final o in got) o.start
      ], [
        DateTime(2026, 12, 1, 9),
        DateTime(2026, 12, 3, 18),
        DateTime(2026, 12, 4, 9),
        DateTime(2026, 12, 5, 9),
      ]);
    });

    test('a series in another zone keeps that zone\'s wall clock', () {
      // 9:00 in New York every Monday from Feb 23, 2026. New York moves its
      // clocks on Mar 8, Europe on Mar 29: between the two the meeting is
      // an hour earlier everywhere else, which only expanding in New York's
      // own zone gets right.
      final start = DateTime.utc(2026, 2, 23, 14); // 9:00 EST
      final e = SuiteEvent.fromItem('ny', {
        'kind': 'event',
        'title': 'Sync',
        'start': start.toIso8601String(),
        'end': start.add(const Duration(minutes: 30)).toIso8601String(),
        'rrule': 'FREQ=WEEKLY;COUNT=4',
        'tz': 'America/New_York',
      })!;
      final got = SuiteEvents.between(
        [e],
        DateTime.utc(2026, 2, 1),
        DateTime.utc(2026, 4, 1),
      );
      expect([
        for (final o in got) o.start.toUtc()
      ], [
        DateTime.utc(2026, 2, 23, 14),
        DateTime.utc(2026, 3, 2, 14),
        DateTime.utc(2026, 3, 9, 13), // 9:00 EDT
        DateTime.utc(2026, 3, 16, 13),
      ]);
      expect(got.first.end.difference(got.first.start),
          const Duration(minutes: 30));
    });

    test('UNTIL counts on the event zone\'s clock', () {
      // 9:00 New York daily; the series ends at 10:00 UTC on Dec 3, before
      // that day's 9:00 (14:00 UTC).
      final start = DateTime.utc(2026, 12, 1, 14);
      final e = SuiteEvent.fromItem('ny', {
        'kind': 'event',
        'title': 'Sync',
        'start': start.toIso8601String(),
        'end': start.add(const Duration(minutes: 30)).toIso8601String(),
        'rrule': 'FREQ=DAILY;UNTIL=20261203T100000Z',
        'tz': 'America/New_York',
      })!;
      final got = e.occurrenceStarts(
        DateTime.utc(2026, 11, 30),
        DateTime.utc(2026, 12, 10),
      );
      expect([
        for (final t in got) t.toUtc()
      ], [
        DateTime.utc(2026, 12, 1, 14),
        DateTime.utc(2026, 12, 2, 14),
      ]);
    });

    test('the limit counts only the occurrences returned', () {
      final start = DateTime.utc(2026, 1, 5, 14);
      final e = SuiteEvent.fromItem('ny', {
        'kind': 'event',
        'title': 'Sync',
        'start': start.toIso8601String(),
        'rrule': 'FREQ=DAILY',
        'exdates': [DateTime.utc(2026, 6, 10, 13).toIso8601String()],
        'tz': 'America/New_York',
      })!;
      final got = e.occurrenceStarts(
        DateTime.utc(2026, 6, 10),
        DateTime.utc(2026, 6, 20),
        limit: 1,
      );
      expect([for (final t in got) t.toUtc()], [DateTime.utc(2026, 6, 11, 13)]);
    });

    test('an all-day occurrence already under way is found', () {
      final e = SuiteEvent(
        id: 'a',
        title: 'Away',
        start: DateTime(2026, 3, 29),
        end: DateTime(2026, 3, 30),
        allDay: true,
        rrule: 'FREQ=DAILY;COUNT=3',
      );
      final got = SuiteEvents.between(
        [e],
        DateTime(2026, 3, 30, 23, 30),
        DateTime(2026, 3, 31),
      );
      expect([for (final o in got) o.start], [DateTime(2026, 3, 30)]);
    });

    test('an all-day series keeps its length in days', () {
      final e = SuiteEvent(
        id: 'a',
        title: 'Trip',
        start: DateTime(2026, 3, 27),
        end: DateTime(2026, 3, 29),
        allDay: true,
        rrule: 'FREQ=YEARLY;COUNT=2',
      );
      final got = SuiteEvents.between(
        [e],
        DateTime(2026, 1, 1),
        DateTime(2028, 1, 1),
      );
      expect(got.length, 2);
      for (final o in got) {
        expect(o.end, DateTime(o.start.year, o.start.month, o.start.day + 2));
      }
    });
  });

  group('CameraMedia', () {
    test('round-trips through its collection', () {
      final file = ZtAttachmentRef.fromJson({
        'id': 'f1',
        'key': 'a2V5',
        'size': 10,
        'mime': 'image/jpeg',
        'name': 'p.jpg',
      });
      final m = CameraMedia(
        id: 'p1',
        type: 'photo',
        mime: 'image/jpeg',
        takenAt: DateTime.fromMillisecondsSinceEpoch(1765000000000),
        size: 10,
        file: file,
        albums: const ['al'],
      );
      final back = CameraMedia.fromJson('p1', m.toJson(), DateTime(2026));
      expect(back.id, 'p1');
      expect(back.takenAt, m.takenAt);
      expect(back.albums, ['al']);
      expect(back.files.single.toJson(), file.toJson());
      expect(cameraMediaCollection.kind, 'camera_media');
      expect(cameraAlbumCollection.kind, 'camera_album');
    });
  });
}
