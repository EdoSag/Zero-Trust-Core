import 'package:flutter_test/flutter_test.dart';
import 'package:zt_actions/zt_actions.dart';

void main() {
  group('check', () {
    test('keeps good values, cleaned, and drops unknown names', () {
      final check = ZtActionCatalog.addEvent.check({
        'title': '  Dentist ',
        'date': '2026-12-03',
        'time': '9:05',
        'minutes': 30.0,
        'place': 'Haifa',
        'colour': 'red',
      });
      expect(check.ok, isTrue);
      expect(check.values, {
        'title': 'Dentist',
        'date': '2026-12-03',
        'time': '09:05',
        'minutes': 30,
        'place': 'Haifa',
      });
    });

    test('reports a missing required field', () {
      final check = ZtActionCatalog.addTask.check({'date': '2026-12-03'});
      expect(check.ok, isFalse);
      expect(check.problems, ['title: missing']);
    });

    test('a blank text counts as missing, not as wrong', () {
      final check = ZtActionCatalog.addTask.check({'title': '   '});
      expect(check.problems, ['title: missing']);
    });

    test('refuses days that do not exist and times past midnight', () {
      final check = ZtActionCatalog.addEvent.check({
        'title': 'x',
        'date': '2026-02-30',
        'time': '24:00',
      });
      expect(check.problems, ['date: not a date', 'time: not a time']);
      expect(check.values, {'title': 'x'});
    });

    test('lengths must be whole and in range', () {
      expect(
        ZtActionCatalog.setTimer.check({'seconds': 90.5}).problems,
        ['seconds: not a seconds'],
      );
      expect(
        ZtActionCatalog.setTimer.check({'seconds': 0}).ok,
        isFalse,
      );
      expect(ZtActionCatalog.setTimer.check({'seconds': '600'}).values, {
        'seconds': 600,
      });
      expect(
        ZtActionCatalog.addEvent.check({
          'title': 'x',
          'date': '2026-12-01',
          'minutes': 7 * 24 * 60 + 1,
        }).ok,
        isFalse,
      );
    });

    test('phone numbers lose spaces and dashes; letters are refused', () {
      expect(
        ZtActionCatalog.call.check({'number': '+972 (50) 123-4567'}).values,
        {'number': '+972501234567'},
      );
      expect(ZtActionCatalog.call.check({'number': '050-CALL-ME'}).ok, isFalse);
    });

    test('yes or no takes booleans and their words only', () {
      expect(
        ZtActionCatalog.switchDevice
            .check({'device': 'Lamp', 'on': 'false'}).values,
        {'device': 'Lamp', 'on': false},
      );
      expect(
        ZtActionCatalog.switchDevice.check({'device': 'Lamp', 'on': 'yes'}).ok,
        isFalse,
      );
    });

    test('an over-long text is refused', () {
      expect(
        ZtActionCatalog.addNote.check({'text': 'a' * 2001}).ok,
        isFalse,
      );
    });

    test('app ids are lower case letters', () {
      expect(ZtActionCatalog.openApp.check({'app': 'Notes'}).values, {
        'app': 'notes',
      });
      expect(ZtActionCatalog.openApp.check({'app': '../x'}).ok, isFalse);
    });
  });

  group('catalog', () {
    test('ids are unique and start with their app', () {
      final ids = ZtActionCatalog.all.map((spec) => spec.id).toList();
      expect(ids.toSet().length, ids.length);
      for (final spec in ZtActionCatalog.all) {
        if (spec.id.startsWith('suite.')) continue;
        expect(spec.id, startsWith('${spec.appId}.'));
      }
    });

    test('only actions that show nothing personal work while locked', () {
      final locked = ZtActionCatalog.all
          .where((spec) => spec.whileLocked)
          .map((spec) => spec.id)
          .toSet();
      expect(locked, {
        'clock.setAlarm',
        'clock.setTimer',
        'clock.stopAlarm',
        'clock.snoozeAlarm',
      });
    });

    test('nothing deletes', () {
      for (final spec in ZtActionCatalog.all) {
        expect(spec.id.toLowerCase(), isNot(contains('delete')));
        expect(spec.id.toLowerCase(), isNot(contains('remove')));
      }
    });

    test('every action has words in both languages', () {
      for (final spec in ZtActionCatalog.all) {
        expect(spec.label.en, isNotEmpty);
        expect(spec.label.he, isNotEmpty);
        expect(spec.label.of('he'), spec.label.he);
        expect(spec.label.of('fr'), spec.label.en);
      }
    });

    test('byId finds known actions only', () {
      expect(ZtActionCatalog.byId('tasks.add'), same(ZtActionCatalog.addTask));
      expect(ZtActionCatalog.byId('tasks.delete'), isNull);
    });

    test('package names follow the suite pattern', () {
      expect(
        ZtActionCatalog.addTask.androidPackage,
        'dev.sagron.zerotrusttasks',
      );
    });
  });

  group('messages', () {
    test('a call goes through and back unchanged', () {
      const call = ZtActionCall(
        id: 'a1',
        action: 'notes.append',
        values: {'note': 'Shopping', 'text': 'חלב'},
      );
      final back = ZtActionCall.decode(call.encode())!;
      expect(back.id, 'a1');
      expect(back.action, 'notes.append');
      expect(back.values, {'note': 'Shopping', 'text': 'חלב'});
      expect(back.protocol, ZtActionContract.protocol);
    });

    test('anything that is not a call decodes to null', () {
      expect(ZtActionCall.decode(null), isNull);
      expect(ZtActionCall.decode('not json'), isNull);
      expect(ZtActionCall.decode('[1]'), isNull);
      expect(ZtActionCall.decode('{"v":1,"id":"a"}'), isNull);
      expect(
        ZtActionCall.decode('{"v":1,"id":"a","action":"x","values":[]}'),
        isNull,
      );
      expect(
        ZtActionCall.decode('{"v":1,"id":"${'a' * 50000}","action":"x"}'),
        isNull,
      );
    });

    test('a result goes through and back; anything odd is cancelled', () {
      const result = ZtActionResult(
        ZtActionStatus.done,
        message: 'Added to Shopping',
        itemId: 'n7',
      );
      final back = ZtActionResult.decode(result.encode());
      expect(back.status, ZtActionStatus.done);
      expect(back.message, 'Added to Shopping');
      expect(back.itemId, 'n7');

      expect(ZtActionResult.decode(null).status, ZtActionStatus.cancelled);
      expect(ZtActionResult.decode('{').status, ZtActionStatus.cancelled);
      expect(
        ZtActionResult.decode('{"status":"exploded"}').status,
        ZtActionStatus.cancelled,
      );
    });
  });
}
