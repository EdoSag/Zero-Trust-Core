import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('bz.zerotrust.core/join_links');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('takes the waiting links', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'takePending');
      calls++;
      return calls == 1 ? ['https://zerotrust.bz/join/family#zt1.x'] : [];
    });
    expect(await ZtJoinLinks.instance.take(),
        ['https://zerotrust.bz/join/family#zt1.x']);
    expect(await ZtJoinLinks.instance.take(), isEmpty);
  });

  test('takes nothing without the Android side', () async {
    expect(await ZtJoinLinks.instance.take(), isEmpty);
  });

  test('tells listeners when a link arrives', () async {
    final arrived = ZtJoinLinks.instance.arrived.first;
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('linksArrived')),
      (_) {},
    );
    await arrived.timeout(const Duration(seconds: 5));
  });

  test('knows an invite link', () {
    bool join(String s) => ZtJoinLinks.isJoinLink(Uri.parse(s));
    expect(join('https://zerotrust.bz/join/fitness#zt1.fitness.abc'), isTrue);
    expect(join('https://zerotrust.bz/join'), isTrue);
    expect(join('http://zerotrust.bz/join/fitness'), isFalse);
    expect(join('https://zerotrust.bz/joined'), isFalse);
    expect(join('https://evil.example/join/fitness'), isFalse);
    expect(join('https://zerotrust.bz/auth/notes/#token_hash=x'), isFalse);
  });
}
