import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const jobsChannel = MethodChannel('bz.zerotrust.core/jobs');
  const bgChannel = MethodChannel('bz.zerotrust.core/background');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final jobs = ZtJobs.instance;

  tearDown(() {
    messenger.setMockMethodCallHandler(jobsChannel, null);
    messenger.setMockMethodCallHandler(bgChannel, null);
  });

  List<MethodCall> mock(MethodChannel channel,
      [Object? Function(MethodCall call)? answer]) {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return answer?.call(call);
    });
    return calls;
  }

  group('schedule', () {
    test("ZT Mail's new-mail check: every 15 minutes, with a connection",
        () async {
      final calls = mock(jobsChannel, (_) => 'scheduled');
      final result = await jobs.schedule(const ZtJob.periodic(
        name: 'zt_mail_new_mail_check',
        entrypoint: 'newMailCheck',
        every: Duration(minutes: 15),
        constraints: ZtJobConstraints(network: ZtJobNetwork.connected),
        backoff: ZtJobBackoff.linear,
        backoffDelay: Duration(minutes: 15),
      ));
      expect(result, ZtJobResult.scheduled);
      expect(calls.single.method, 'schedule');
      expect(calls.single.arguments, {
        'name': 'zt_mail_new_mail_check',
        'entrypoint': 'newMailCheck',
        'periodic': true,
        'intervalMs': 15 * 60 * 1000,
        'flexMs': 0,
        'delayMs': 0,
        'network': 'connected',
        'batteryNotLow': false,
        'charging': false,
        'idle': false,
        'backoff': 'linear',
        'backoffMs': 15 * 60 * 1000,
        'timeoutMs': 5 * 60 * 1000,
        // Opening the app doesn't push the next check back.
        'existing': 'keep',
        'payload': '',
      });
    });

    test("ZT Privacy's daily check: battery not low, nine minutes", () async {
      final calls = mock(jobsChannel, (_) => 'kept');
      final result = await jobs.schedule(const ZtJob.periodic(
        name: 'zt_privacy_daily_check',
        entrypoint: 'dailyCheck',
        every: Duration(days: 1),
        constraints: ZtJobConstraints(batteryNotLow: true),
        backoff: ZtJobBackoff.linear,
        backoffDelay: Duration(hours: 1),
        timeout: Duration(minutes: 9),
      ));
      expect(result, ZtJobResult.kept);
      final args = calls.single.arguments as Map;
      expect(args['intervalMs'], const Duration(days: 1).inMilliseconds);
      expect(args['batteryNotLow'], isTrue);
      expect(args['network'], 'none');
      expect(args['timeoutMs'], const Duration(minutes: 9).inMilliseconds);
    });

    test("ZT Mail's outbox: once, later, in place of the last", () async {
      final calls = mock(jobsChannel, (_) => 'scheduled');
      await jobs.schedule(const ZtJob.once(
        name: 'zt_mail_outbox',
        entrypoint: 'outboxSend',
        delay: Duration(minutes: 2),
        constraints: ZtJobConstraints(network: ZtJobNetwork.connected),
        backoff: ZtJobBackoff.linear,
        backoffDelay: Duration(minutes: 1),
        payload: 'acc-1',
      ));
      final args = calls.single.arguments as Map;
      expect(args['periodic'], isFalse);
      expect(args['intervalMs'], 0);
      expect(args['delayMs'], 2 * 60 * 1000);
      expect(args['existing'], 'replace');
      expect(args['payload'], 'acc-1');
    });

    test('unavailable without the Android side', () async {
      expect(
        await jobs.schedule(const ZtJob.once(name: 'x', entrypoint: 'run')),
        ZtJobResult.unavailable,
      );
    });
  });

  group('argument checks', () {
    late List<MethodCall> calls;
    setUp(() => calls = mock(jobsChannel, (_) => 'scheduled'));

    Future<void> refused(ZtJob job) async {
      await expectLater(jobs.schedule(job), throwsArgumentError);
      expect(calls, isEmpty, reason: 'nothing reaches Android');
    }

    test('the name and the entrypoint', () async {
      await refused(const ZtJob.once(name: '', entrypoint: 'run'));
      await refused(const ZtJob.once(name: 'a b', entrypoint: 'run'));
      // The core's own alarm runs are named alarm:<id>.
      await refused(const ZtJob.once(name: 'alarm:1', entrypoint: 'run'));
      await refused(ZtJob.once(name: 'n' * 101, entrypoint: 'run'));
      await refused(const ZtJob.once(name: 'n', entrypoint: 'main.run'));
      await refused(const ZtJob.once(name: 'n', entrypoint: ''));
    });

    test('how often', () async {
      await refused(const ZtJob.periodic(
          name: 'n', entrypoint: 'run', every: Duration(minutes: 14)));
      await refused(const ZtJob.periodic(
          name: 'n',
          entrypoint: 'run',
          every: Duration(hours: 1),
          flex: Duration(minutes: 4)));
      await refused(const ZtJob.periodic(
          name: 'n',
          entrypoint: 'run',
          every: Duration(hours: 1),
          flex: Duration(hours: 2)));
      await refused(const ZtJob.once(
          name: 'n', entrypoint: 'run', delay: Duration(seconds: -1)));
    });

    test('back-off, timeout and payload', () async {
      await refused(const ZtJob.once(
          name: 'n', entrypoint: 'run', backoffDelay: Duration(seconds: 9)));
      await refused(const ZtJob.once(
          name: 'n',
          entrypoint: 'run',
          backoffDelay: Duration(hours: 5, seconds: 1)));
      await refused(const ZtJob.once(
          name: 'n', entrypoint: 'run', timeout: Duration.zero));
      await refused(const ZtJob.once(
          name: 'n', entrypoint: 'run', timeout: Duration(minutes: 10)));
      await refused(ZtJob.once(
          name: 'n', entrypoint: 'run', payload: 'p' * (ztMaxPayload + 1)));
    });

    test('the edges are fine', () async {
      await jobs.schedule(const ZtJob.periodic(
        name: 'a-Z_0.9',
        entrypoint: r'_run$1',
        every: Duration(minutes: 15),
        flex: Duration(minutes: 5),
        backoffDelay: Duration(seconds: 10),
        timeout: ztMaxBackgroundRun,
      ));
      expect(calls, hasLength(1));
    });
  });

  test('list, cancel and cancel all', () async {
    final calls = mock(jobsChannel, (call) {
      switch (call.method) {
        case 'list':
          return [
            {
              'name': 'zt_mail_new_mail_check',
              'entrypoint': 'newMailCheck',
              'periodic': true,
              'intervalMs': 15 * 60 * 1000,
              'survivesRestart': true,
            },
            {
              'name': 'zt_mail_outbox',
              'entrypoint': 'outboxSend',
              'periodic': false,
              'intervalMs': 0,
              'survivesRestart': false,
            },
          ];
        case 'cancel':
          return true;
        case 'cancelAll':
          return 2;
      }
      return null;
    });
    final list = await jobs.list();
    expect(list.first.name, 'zt_mail_new_mail_check');
    expect(list.first.every, const Duration(minutes: 15));
    expect(list.first.survivesRestart, isTrue);
    expect(list.last.every, isNull);
    expect(list.last.entrypoint, 'outboxSend');
    expect(await jobs.cancel('zt_mail_outbox'), isTrue);
    expect(await jobs.cancelAll(), 2);
    expect(calls[1].arguments, {'name': 'zt_mail_outbox'});
    expect(await jobs.cancel(''), isFalse);
    expect(calls, hasLength(3));
  });

  group('the background run', () {
    final bg = ZtBackground.instance;

    test('what the run is', () async {
      mock(
          bgChannel,
          (call) => {
                'kind': 'alarm',
                'name': 'cb_1',
                'payload': 'cb_1',
                'at': 1000,
                'firedAt': 61000,
              });
      final run = await bg.run();
      expect(run!.kind, ZtBackgroundKind.alarm);
      expect(run.name, 'cb_1');
      expect(run.payload, 'cb_1');
      expect(run.firedAt.difference(run.at), const Duration(minutes: 1));
    });

    test('a notification with the app ids, then finish', () async {
      final calls = mock(bgChannel, (call) => true);
      expect(await bg.notificationsAllowed(), isTrue);
      expect(
        await bg.notify(const ZtNotification(
          channelId: 'new_mail',
          channelName: 'New mail',
          id: 5100,
          title: '2 new messages',
          text: 'Inbox',
          smallIcon: 'ic_notification',
        )),
        isTrue,
      );
      await bg.finish(retry: true);
      expect(calls.map((c) => c.method),
          ['notificationsAllowed', 'notify', 'finish']);
      final n = calls[1].arguments as Map;
      expect(n['channelId'], 'new_mail');
      expect(n['id'], 5100);
      expect(n['smallIcon'], 'ic_notification');
      expect(n['importance'], 'default');
      expect(calls[2].arguments, {'retry': true});
    });

    test('a bad notification never reaches Android', () async {
      final calls = mock(bgChannel, (call) => true);
      await expectLater(
        bg.notify(const ZtNotification(
            channelId: '', channelName: 'n', id: 1, title: 't')),
        throwsArgumentError,
      );
      expect(calls, isEmpty);
    });

    test('outside a background run', () async {
      expect(await bg.run(), isNull);
      expect(await bg.notificationsAllowed(), isFalse);
      await bg.finish();
    });
  });
}
