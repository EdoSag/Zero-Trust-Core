import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// Screenshot protection (audit 2026-12, M4): the Dart side of the guard
/// the Android plugin applies.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('bz.zerotrust.core/screen_guard');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  var allowed = false;

  void fakeAndroid() {
    calls.clear();
    allowed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'state':
          return {'on': !allowed, 'default': true};
        case 'setAllowScreenshots':
          allowed = (call.arguments as Map)['allow'] as bool;
          return !allowed;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  test('reads and changes the guard on Android', () async {
    fakeAndroid();
    expect(await ZtScreenGuard.isOn(), isTrue);
    await ZtScreenGuard.allowScreenshots(true);
    expect(calls.last.arguments, {'allow': true});
    expect(await ZtScreenGuard.isOn(), isFalse);
    await ZtScreenGuard.allowScreenshots(false);
    expect(await ZtScreenGuard.isOn(), isTrue);
  });

  test('there is no guard off Android, and nothing is called', () async {
    fakeAndroid();
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      expect(await ZtScreenGuard.isOn(), isNull);
      await ZtScreenGuard.allowScreenshots(true);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(calls, isEmpty);
  });

  test('an app built without the plugin has no guard', () async {
    expect(await ZtScreenGuard.isOn(), isNull);
  });
}
