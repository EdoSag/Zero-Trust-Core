import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('bz.zerotrust.core/alarms');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final alarms = ZtAlarms.instance;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// Answers every call with [answer] and records it.
  List<MethodCall> mock([Object? Function(MethodCall call)? answer]) {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return answer?.call(call);
    });
    return calls;
  }

  const reminder = ZtNotification(
    channelId: 'call_backs',
    channelName: 'Call back reminders',
    id: 5123,
    title: 'Call Dana back',
    importance: ZtNotificationImportance.high,
    category: ZtNotificationCategory.reminder,
    publicTitle: 'Call back reminder',
    openAction: 'dev.sagron.zerotrustphone.SHOW_RECENTS',
    buttons: [
      ZtNotificationButton(
        label: 'Call back',
        receiver: 'dev.sagron.zerotrustphone.CallBackReceiver',
        action: 'dev.sagron.zerotrustphone.CALL_BACK',
      ),
    ],
  );
  final at = DateTime.utc(2027, 1, 2, 9, 30);

  group('schedule', () {
    test('sends the alarm and what it does', () async {
      final calls = mock((_) => true);
      final set = await alarms.schedule(ZtAlarm(
        id: 'cb_1',
        at: at,
        payload: 'cb_1',
        action: const ZtAlarmAction.notify(reminder),
      ));
      expect(set, isTrue);
      expect(calls.single.method, 'schedule');
      final args = calls.single.arguments as Map;
      expect(args['id'], 'cb_1');
      expect(args['at'], at.millisecondsSinceEpoch);
      expect(args['timing'], 'exact');
      expect(args['beforeUnlock'], isFalse);
      expect(args['payload'], 'cb_1');
      final fire = args['fire'] as Map;
      expect(fire['type'], 'notification');
      // The app's own channel and notification ids, unchanged.
      expect(fire['channelId'], 'call_backs');
      expect(fire['channelName'], 'Call back reminders');
      expect(fire['id'], 5123);
      expect(fire['title'], 'Call Dana back');
      expect(fire['importance'], 'high');
      expect(fire['category'], 'reminder');
      expect(fire['publicTitle'], 'Call back reminder');
      expect(fire['openAction'], 'dev.sagron.zerotrustphone.SHOW_RECENTS');
      expect(fire['fullScreen'], isFalse);
      expect(fire['activity'], '');
      expect(fire['buttons'], [
        {
          'label': 'Call back',
          'receiver': 'dev.sagron.zerotrustphone.CallBackReceiver',
          'action': 'dev.sagron.zerotrustphone.CALL_BACK',
        },
      ]);
    });

    test('a broadcast to a receiver of the app, with its own action', () async {
      final calls = mock((_) => true);
      await alarms.schedule(ZtAlarm(
        id: 'msg-42',
        at: at,
        action: const ZtAlarmAction.broadcast(
          receiver: 'dev.sagron.zerotrustmessages.ScheduledSendReceiver',
          action: 'dev.sagron.zerotrustmessages.SCHEDULED_DUE',
        ),
      ));
      expect((calls.single.arguments as Map)['fire'], {
        'type': 'broadcast',
        'receiver': 'dev.sagron.zerotrustmessages.ScheduledSendReceiver',
        'action': 'dev.sagron.zerotrustmessages.SCHEDULED_DUE',
      });
    });

    test('an alarm clock that rings before the first unlock', () async {
      final calls = mock((_) => true);
      await alarms.schedule(ZtAlarm(
        id: 'wake',
        at: at,
        timing: ZtAlarmTiming.alarmClock,
        beforeUnlock: true,
        action: const ZtAlarmAction.broadcast(
          receiver: 'dev.sagron.zerotrustclock.engine.AlarmReceiver',
          action: 'dev.sagron.zerotrustclock.action.FIRE',
        ),
      ));
      final args = calls.single.arguments as Map;
      expect(args['timing'], 'alarmClock');
      expect(args['beforeUnlock'], isTrue);
    });

    test('Dart in the background', () async {
      final calls = mock((_) => true);
      await alarms.schedule(ZtAlarm(
        id: 'due',
        at: at,
        timing: ZtAlarmTiming.inexact,
        action: const ZtAlarmAction.runDart('outboxSend'),
      ));
      expect((calls.single.arguments as Map)['fire'], {
        'type': 'dart',
        'entrypoint': 'outboxSend',
        'timeoutMs': 5 * 60 * 1000,
      });
      expect((calls.single.arguments as Map)['timing'], 'inexact');
    });

    test('false without the Android side', () async {
      expect(
        await alarms.schedule(ZtAlarm(
          id: 'a',
          at: at,
          action: const ZtAlarmAction.notify(reminder),
        )),
        isFalse,
      );
    });

    test('a refusal by Android reaches the app', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'unsupported', message: 'Android 6+');
      });
      await expectLater(
        alarms.schedule(ZtAlarm(
          id: 'a',
          at: at,
          action: const ZtAlarmAction.notify(reminder),
        )),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('argument checks', () {
    final calls = <MethodCall>[];
    setUp(() {
      calls.clear();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return true;
      });
    });

    Future<void> refused(ZtAlarm alarm) async {
      await expectLater(alarms.schedule(alarm), throwsArgumentError);
      expect(calls, isEmpty, reason: 'nothing reaches Android');
    }

    ZtAlarm notifying(ZtNotification n) =>
        ZtAlarm(id: 'a', at: at, action: ZtAlarmAction.notify(n));

    test('the id', () async {
      await refused(ZtAlarm(
          id: '', at: at, action: const ZtAlarmAction.notify(reminder)));
      await refused(ZtAlarm(
          id: 'x' * 201, at: at, action: const ZtAlarmAction.notify(reminder)));
      expect(
        await alarms.schedule(ZtAlarm(
            id: 'x' * 200,
            at: at,
            action: const ZtAlarmAction.notify(reminder))),
        isTrue,
      );
    });

    test('the payload', () async {
      await refused(ZtAlarm(
        id: 'a',
        at: at,
        payload: 'p' * (ztMaxPayload + 1),
        action: const ZtAlarmAction.notify(reminder),
      ));
    });

    test('the notification', () async {
      await refused(notifying(const ZtNotification(
          channelId: '', channelName: 'n', id: 1, title: 't')));
      await refused(notifying(const ZtNotification(
          channelId: 'c', channelName: '', id: 1, title: 't')));
      await refused(notifying(const ZtNotification(
          channelId: 'c', channelName: 'n', id: 1, title: '')));
      await refused(notifying(const ZtNotification(
          channelId: 'c', channelName: 'n', id: 0x80000000, title: 't')));
      await refused(notifying(const ZtNotification(
          channelId: 'c',
          channelName: 'n',
          id: 1,
          title: 't',
          activity: 'MainActivity')));
      const button = ZtNotificationButton(
          label: 'Go', receiver: 'a.b.Receiver', action: 'a.b.GO');
      await refused(notifying(const ZtNotification(
          channelId: 'c',
          channelName: 'n',
          id: 1,
          title: 't',
          buttons: [button, button, button, button])));
      await refused(notifying(const ZtNotification(
          channelId: 'c',
          channelName: 'n',
          id: 1,
          title: 't',
          buttons: [
            ZtNotificationButton(
                label: 'Go', receiver: '.Receiver', action: 'a.b.GO'),
          ])));
      await refused(notifying(const ZtNotification(
          channelId: 'c',
          channelName: 'n',
          id: 1,
          title: 't',
          buttons: [
            ZtNotificationButton(label: 'Go', receiver: 'a.b.R', action: ''),
          ])));
    });

    test('the broadcast', () async {
      await refused(ZtAlarm(
          id: 'a',
          at: at,
          action: const ZtAlarmAction.broadcast(
              receiver: 'Receiver', action: 'a.b.GO')));
      await refused(ZtAlarm(
          id: 'a',
          at: at,
          action:
              const ZtAlarmAction.broadcast(receiver: 'a.b.R', action: '')));
    });

    test('the Dart run', () async {
      await refused(ZtAlarm(
          id: 'a', at: at, action: const ZtAlarmAction.runDart('not a name')));
      await refused(ZtAlarm(
          id: 'a',
          at: at,
          action: const ZtAlarmAction.runDart('check',
              timeout: Duration(milliseconds: 999))));
      await refused(ZtAlarm(
          id: 'a',
          at: at,
          action: const ZtAlarmAction.runDart('check',
              timeout: Duration(minutes: 9, seconds: 1))));
      // Dart can't run before the first unlock.
      await refused(ZtAlarm(
          id: 'a',
          at: at,
          beforeUnlock: true,
          action: const ZtAlarmAction.runDart('check')));
    });
  });

  group('the stored list', () {
    test('comes back soonest first', () async {
      mock((call) => [
            {
              'id': 'later',
              'at': at.add(const Duration(hours: 2)).millisecondsSinceEpoch,
              'timing': 'alarmClock',
              'fire': 'broadcast',
              'payload': '',
              'beforeUnlock': true,
            },
            {
              'id': 'sooner',
              'at': at.millisecondsSinceEpoch,
              'timing': 'exact',
              'fire': 'notification',
              'payload': 'cb_1',
              'beforeUnlock': false,
            },
          ]);
      final list = await alarms.list();
      expect(list.map((a) => a.id), ['sooner', 'later']);
      expect(list.first.at, at.toLocal());
      expect(list.first.payload, 'cb_1');
      expect(list.first.fire, 'notification');
      expect(list.first.timing, ZtAlarmTiming.exact);
      expect(list.last.timing, ZtAlarmTiming.alarmClock);
      expect(list.last.beforeUnlock, isTrue);
    });

    test('is empty without the Android side', () async {
      expect(await alarms.list(), isEmpty);
    });

    test('cancel one, cancel all', () async {
      final calls = mock((call) => call.method == 'cancelAll' ? 3 : true);
      expect(await alarms.cancel('cb_1'), isTrue);
      expect(await alarms.cancelAll(), 3);
      expect(calls.first.arguments, {'id': 'cb_1'});
      expect(calls.map((c) => c.method), ['cancel', 'cancelAll']);
      // An empty id is never set, so there is nothing to ask.
      expect(await alarms.cancel(''), isFalse);
      expect(calls, hasLength(2));
    });
  });

  group('exact alarms', () {
    test('the state, asking once', () async {
      final calls = mock((call) => switch (call.method) {
            'exactState' => {'canBeExact': false, 'asked': true, 'sdk': 34},
            'openExactSettings' => true,
            _ => null,
          });
      final state = await alarms.exactState();
      expect(state!.canBeExact, isFalse);
      expect(state.asked, isTrue);
      expect(await alarms.openExactSettings(), isTrue);
      await alarms.markExactAsked();
      expect(calls.map((c) => c.method),
          ['exactState', 'openExactSettings', 'markExactAsked']);
    });

    test('unknown without the Android side', () async {
      expect(await alarms.exactState(), isNull);
      expect(await alarms.openExactSettings(), isFalse);
    });
  });

  group('restart receiver', () {
    test('named, and stopped', () async {
      final calls = mock();
      await alarms.setRestartReceiver(
        'dev.sagron.zerotrustclock.engine.BootReceiver',
        action: 'dev.sagron.zerotrustclock.action.RESTARTED',
        beforeUnlock: true,
      );
      await alarms.setRestartReceiver(null);
      expect(calls.first.arguments, {
        'receiver': 'dev.sagron.zerotrustclock.engine.BootReceiver',
        'action': 'dev.sagron.zerotrustclock.action.RESTARTED',
        'beforeUnlock': true,
      });
      expect(calls.last.arguments,
          {'receiver': null, 'action': null, 'beforeUnlock': false});
    });

    test('needs a full class name and an action', () async {
      final calls = mock();
      await expectLater(
          alarms.setRestartReceiver('BootReceiver', action: 'a.b.C'),
          throwsArgumentError);
      await expectLater(
          alarms.setRestartReceiver('a.b.BootReceiver'), throwsArgumentError);
      expect(calls, isEmpty);
    });
  });

  group('events', () {
    Future<void> send(String method, [Object? args]) =>
        messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, args)),
          (_) {},
        );

    test('an alarm fired', () async {
      final fired = alarms.fired.first;
      await send('fired', {
        'id': 'cb_1',
        'payload': 'cb_1',
        'at': at.millisecondsSinceEpoch,
        'firedAt': at.add(const Duration(minutes: 3)).millisecondsSinceEpoch,
        'fire': 'notification',
      });
      final event = await fired.timeout(const Duration(seconds: 5));
      expect(event.id, 'cb_1');
      expect(event.payload, 'cb_1');
      expect(event.firedAt.difference(event.at), const Duration(minutes: 3));
      expect(event.fire, 'notification');
    });

    test('a notification opened the app', () async {
      final opened = alarms.opened.first;
      await send('opened');
      await opened.timeout(const Duration(seconds: 5));
      mock((call) => [
            {'id': 'cb_1', 'payload': 'cb_1'},
            {'payload': 'no id'},
          ]);
      final taps = await alarms.takeOpened();
      expect(taps, hasLength(1));
      expect(taps.single.id, 'cb_1');
      expect(taps.single.payload, 'cb_1');
    });
  });

  test('String.hashCode of Java, for notification ids worked out in Kotlin',
      () {
    expect(ZtAlarms.javaHashCode(''), 0);
    expect(ZtAlarms.javaHashCode('a'), 97);
    expect(ZtAlarms.javaHashCode('hello'), 99162322);
    expect(ZtAlarms.javaHashCode('cb_0123456789abcdef'), -926333304);
    expect(ZtAlarms.javaHashCode('polygenelubricants'), -2147483648);
    expect(ZtAlarms.javaHashCode('שלום'), 46563067);
    expect(ZtAlarms.javaHashCode('😀'), 1772899);
    // ZT Phone's call back notification id.
    expect(
        5000 + (ZtAlarms.javaHashCode('cb_0123456789abcdef') & 0xffff), 23056);
  });

  group('the Android manifest', () {
    final manifest =
        File('android/src/main/AndroidManifest.xml').readAsStringSync();

    String element(String name) {
      final start = manifest.indexOf('android:name="bz.zerotrust.core.$name"');
      expect(start, isNot(-1), reason: '$name is declared');
      final open = manifest.lastIndexOf('<', start);
      final close =
          manifest.indexOf(RegExp(r'</receiver>|</service>|/>'), start);
      return manifest.substring(open, close);
    }

    test('adds no permission to the apps', () {
      // Every app that depends on the core gets these merged. An app that
      // sets alarms or jobs declares its own permissions.
      expect(manifest, isNot(contains('<uses-permission')));
    });

    test('wakes no app that never set an alarm', () {
      expect(element('ZtAlarmRestartReceiver'),
          contains('android:enabled="false"'));
      expect(element('ZtAlarmLockedBootReceiver'),
          contains('android:enabled="false"'));
      for (final name in [
        'ZtAlarmReceiver',
        'ZtAlarmRestartReceiver',
        'ZtAlarmLockedBootReceiver',
        'ZtJobService',
      ]) {
        expect(element(name), contains('android:exported="false"'),
            reason: name);
      }
      expect(element('ZtJobService'),
          contains('android:permission="android.permission.BIND_JOB_SERVICE"'));
    });

    test('the Java side reads the same channels and names', () {
      String java(String name) =>
          File('android/src/main/java/bz/zerotrust/core/$name.java')
              .readAsStringSync();
      expect(java('ZtAlarms'), contains('"bz.zerotrust.core/alarms"'));
      expect(java('ZtJobs'), contains('"bz.zerotrust.core/jobs"'));
      expect(java('ZtBackgroundEngine'),
          contains('"bz.zerotrust.core/background"'));
      expect(java('ZtAlarms'), contains('MAX_ID = ${ZtAlarms.maxIdLength};'));
      expect(java('ZtAlarms'), contains('MAX_PAYLOAD = $ztMaxPayload;'));
    });
  });
}
