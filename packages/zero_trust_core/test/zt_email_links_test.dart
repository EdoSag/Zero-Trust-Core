import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'support/fake_backend.dart';

class _Source implements ZtLinkSource {
  _Source([this.initial]);

  final String? initial;
  final controller = StreamController<String>();

  @override
  Future<String?> initialLink() async => initial;

  @override
  Stream<String> get links => controller.stream;
}

const _reset = 'https://zerotrust.bz/auth/notes/#token_hash=abc&type=recovery';

void main() {
  late List<String> verified;
  late bool failVerify;

  Future<void> verify(String tokenHash) async {
    if (failVerify) throw Exception('offline');
    verified.add(tokenHash);
  }

  setUp(() async {
    await ZtEmailLinks.debugReset();
    verified = [];
    failVerify = false;
  });

  tearDown(ZtEmailLinks.debugReset);

  group('recoveryTokenOf', () {
    test('reads the code of a reset link', () {
      expect(ZtEmailLinks.recoveryTokenOf(Uri.parse(_reset)), 'abc');
    });

    test('ignores other links', () {
      for (final link in [
        'http://zerotrust.bz/auth/notes/#token_hash=abc&type=recovery',
        'https://zerotrust.bz.evil.example/auth/notes/#token_hash=abc&type=recovery',
        'https://zerotrust.bz/join/notes/#token_hash=abc&type=recovery',
        'https://zerotrust.bz/auth/notes/#token_hash=abc&type=signup',
        'https://zerotrust.bz/auth/notes/#token_hash=&type=recovery',
        'https://zerotrust.bz/auth/notes/#type=recovery',
        'otpauth://totp/Example?secret=ABC',
      ]) {
        expect(ZtEmailLinks.recoveryTokenOf(Uri.parse(link)), isNull,
            reason: link);
      }
    });
  });

  test('passwordResetFor names the app in the address', () {
    expect(ZtEmailLinks.passwordResetFor('notes'),
        'https://zerotrust.bz/auth/notes/');
  });

  test('a reset link that starts the app signs in for recovery once', () async {
    final source = _Source(_reset);
    await ZtEmailLinks.listen(source: source, verifyRecovery: verify);
    // The same link can also arrive on the stream.
    source.controller.add(_reset);
    await pumpEventQueue();

    expect(verified, ['abc']);
    expect(ZtEmailLinks.recoveryPending, isTrue);
  });

  test('a link that failed to sign in works when opened again', () async {
    final source = _Source();
    await ZtEmailLinks.listen(source: source, verifyRecovery: verify);
    failVerify = true;
    await ZtEmailLinks.handle(_reset);
    expect(ZtEmailLinks.recoveryPending, isFalse);

    failVerify = false;
    await ZtEmailLinks.handle(_reset);
    expect(verified, ['abc']);
    expect(ZtEmailLinks.recoveryPending, isTrue);
  });

  test('other links go to the handlers in order until one takes them',
      () async {
    final seen = <String>[];
    await ZtEmailLinks.listen(
      source: _Source(),
      verifyRecovery: verify,
      handlers: [
        (uri) {
          seen.add('first ${uri.path}');
          return uri.path.startsWith('/join/');
        },
        (uri) async {
          seen.add('second ${uri.path}');
          return true;
        },
      ],
    );

    await ZtEmailLinks.handle('https://zerotrust.bz/join/abc');
    await ZtEmailLinks.handle('https://zerotrust.bz/other');
    await ZtEmailLinks.handle(_reset);

    expect(seen, [
      'first /join/abc',
      'first /other',
      'second /other',
    ]);
    expect(verified, ['abc']);
  });

  test('a failing handler does not stop the next one', () async {
    var reached = false;
    await ZtEmailLinks.listen(
      source: _Source(),
      verifyRecovery: verify,
      handlers: [
        (_) => throw StateError('broken'),
        (_) => reached = true,
      ],
    );
    await ZtEmailLinks.handle('https://zerotrust.bz/join/abc');
    expect(reached, isTrue);
  });

  test('a link that is not an address, or badly encoded, is ignored', () async {
    await ZtEmailLinks.listen(source: _Source(), verifyRecovery: verify);
    await ZtEmailLinks.handle('http://[::1');
    await ZtEmailLinks.handle(
        'https://zerotrust.bz/auth/notes/#token_hash=%E0%A4%A&type=recovery');
    expect(verified, isEmpty);
  });

  test('does nothing on the web', () async {
    final source = _Source(_reset);
    await ZtEmailLinks.listen(
        source: source, verifyRecovery: verify, onWeb: true);
    expect(verified, isEmpty);
    expect(source.controller.hasListener, isFalse);
  });

  test('ztPasswordRecoveryProvider sees a link accepted before it was read',
      () async {
    await ZtEmailLinks.listen(source: _Source(_reset), verifyRecovery: verify);

    final container = ProviderContainer(overrides: [
      accountServiceProvider
          .overrideWithValue(AccountService(FakeBackend(), params: fast)),
    ]);
    addTearDown(container.dispose);

    expect(container.read(ztPasswordRecoveryProvider), isTrue);
    container.read(ztPasswordRecoveryProvider.notifier).done();
    expect(container.read(ztPasswordRecoveryProvider), isFalse);
    expect(ZtEmailLinks.recoveryPending, isFalse);
  });

  test('ztPasswordRecoveryProvider is false with no link', () {
    final container = ProviderContainer(overrides: [
      accountServiceProvider
          .overrideWithValue(AccountService(FakeBackend(), params: fast)),
    ]);
    addTearDown(container.dispose);
    expect(container.read(ztPasswordRecoveryProvider), isFalse);
  });
}
