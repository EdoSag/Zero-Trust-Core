import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_actions/testing.dart';
import 'package:zt_actions/zt_actions.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dev.sagron.zt_actions');
  final calls = <MethodCall>[];

  void reply(Object? Function(MethodCall call) answer) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return answer(call);
    });
  }

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('incoming decodes the call the screen was opened with', () async {
    reply((_) => const ZtActionCall(
          id: 'a',
          action: 'tasks.add',
          values: {'title': 'Milk'},
        ).encode());
    final call = await MethodChannelZtActions(channel: channel).incoming();
    expect(call?.action, 'tasks.add');
    expect(call?.values, {'title': 'Milk'});
  });

  test('incoming is null when the screen was opened any other way', () async {
    reply((_) => null);
    expect(await MethodChannelZtActions(channel: channel).incoming(), isNull);
  });

  test('answer sends the encoded result', () async {
    reply((_) => null);
    await MethodChannelZtActions(channel: channel).answer(
      const ZtActionResult(ZtActionStatus.done, message: 'Added'),
    );
    expect(calls.single.method, 'answer');
    expect(
      ZtActionResult.decode(calls.single.arguments as String).message,
      'Added',
    );
  });

  test('apps lists Zero-Trust apps with their actions', () async {
    reply((_) => [
          {
            'package': 'dev.sagron.zerotrusttasks',
            'actions': 'tasks.add, tasks.complete,',
            'protocol': 1,
          },
          {'package': 'com.example.other', 'actions': 'tasks.add'},
          'junk',
        ]);
    final apps = await MethodChannelZtActions(channel: channel).apps();
    expect(apps.single.appId, 'tasks');
    expect(apps.single.actions, {'tasks.add', 'tasks.complete'});
    expect(apps.single.protocol, 1);
  });

  test('run hands the call to the app by package name', () async {
    reply((_) => const ZtActionResult(ZtActionStatus.done).encode());
    final result = await MethodChannelZtActions(channel: channel).run(
      'notes',
      const ZtActionCall(id: 'b', action: 'notes.add', values: {'text': 'x'}),
    );
    expect(result.status, ZtActionStatus.done);
    final args = calls.single.arguments as Map<Object?, Object?>;
    expect(args['package'], 'dev.sagron.zerotrustnotes');
    expect(ZtActionCall.decode(args['call'] as String)?.id, 'b');
  });

  test('run without an answer is cancelled; a refusal has failed', () async {
    reply((_) => null);
    final actions = MethodChannelZtActions(channel: channel);
    const call = ZtActionCall(id: 'c', action: 'notes.add');
    expect((await actions.run('notes', call)).status, ZtActionStatus.cancelled);

    reply((_) => throw PlatformException(code: 'untrusted'));
    expect((await actions.run('notes', call)).status, ZtActionStatus.failed);
  });

  test('off Android nothing is asked', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    reply((_) => fail('should not be called'));
    final actions = MethodChannelZtActions(channel: channel);
    expect(await actions.incoming(), isNull);
    expect(await actions.apps(), isEmpty);
    expect(
      (await actions.run('notes', const ZtActionCall(id: 'd', action: 'x')))
          .status,
      ZtActionStatus.failed,
    );
  });

  test('the fake records answers and hand-overs', () async {
    final fake = FakeZtActions(
      call: const ZtActionCall(id: 'e', action: 'meds.logDose'),
      result: (app, call) => ZtActionResult(
        ZtActionStatus.rejected,
        message: 'No medicine called ${call.values['medicine']}',
      ),
    );
    expect((await fake.incoming())?.id, 'e');
    await fake.answer(const ZtActionResult(ZtActionStatus.cancelled));
    expect(await fake.incoming(), isNull);
    expect(fake.answers.single.status, ZtActionStatus.cancelled);

    final result = await fake.run(
      'meds',
      const ZtActionCall(
        id: 'f',
        action: 'meds.logDose',
        values: {'medicine': 'X'},
      ),
    );
    expect(result.message, 'No medicine called X');
    expect(fake.runs.single.$1, 'meds');
  });
}
