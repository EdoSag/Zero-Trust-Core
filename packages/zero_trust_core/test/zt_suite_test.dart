import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

void main() {
  test('every app once, with its own id and package', () {
    final ids = ZtSuite.apps.map((a) => a.appId).toList();
    expect(ids.toSet().length, ids.length);
    expect(ids, containsAll(['calendar', 'meds', 'keyboard', 'authenticator']));
    for (final app in ZtSuite.apps) {
      expect(app.androidPackage, 'dev.sagron.zerotrust${app.appId}');
      expect(ZtSuite.byId(app.appId), same(app));
    }
  });

  test('ZT Authenticator is listed but not offered yet', () {
    expect(ZtSuite.authenticator.androidPackage,
        'dev.sagron.zerotrustauthenticator');
    expect(ZtSuite.authenticator.available, isFalse);
    expect(ZtSuite.apps.where((a) => !a.available), [
      ZtSuite.messages,
      ZtSuite.authenticator,
      ZtSuite.wallet,
      ZtSuite.assist,
      ZtSuite.privacy,
      ZtSuite.doctor
    ]);
  });

  test('ZT Wallet is listed but not offered yet', () {
    expect(ZtSuite.byId('wallet'), same(ZtSuite.wallet));
    expect(
        ZtSuite.byPackage('dev.sagron.zerotrustwallet'), same(ZtSuite.wallet));
    expect(ZtSuite.wallet.available, isFalse);
    expect(ZtSuite.wallet.hasAccount, isTrue);
    // Its cards and documents are part of a full backup.
    expect(ZtBackup.apps, contains('wallet'));
  });

  test('ZT Assist is listed but not offered yet', () {
    expect(ZtSuite.byId('assist'), same(ZtSuite.assist));
    expect(
        ZtSuite.byPackage('dev.sagron.zerotrustassist'), same(ZtSuite.assist));
    expect(ZtSuite.assist.available, isFalse);
    // Its chats are part of a full backup.
    expect(ZtBackup.apps, contains('assist'));
  });

  test('ZT Privacy is listed but not offered yet', () {
    expect(ZtSuite.byId('privacy'), same(ZtSuite.privacy));
    expect(ZtSuite.byPackage('dev.sagron.zerotrustprivacy'),
        same(ZtSuite.privacy));
    expect(ZtSuite.privacy.available, isFalse);
    // What the user ticked or accepted on each phone is part of a full
    // backup. The list of installed apps is never stored, so it is not.
    expect(ZtBackup.apps, contains('privacy'));
  });

  test('ZT Messages is listed but not offered yet', () {
    expect(ZtSuite.byId('messages'), same(ZtSuite.messages));
    expect(ZtSuite.byPackage('dev.sagron.zerotrustmessages'),
        same(ZtSuite.messages));
    expect(ZtSuite.messages.available, isFalse);
    // It sits next to ZT Phone, the app it pairs with.
    final ids = ZtSuite.apps.map((a) => a.appId).toList();
    expect(ids.indexOf('messages'), ids.indexOf('phone') + 1);
    // Chats and the opt-in text backup are part of a full backup.
    expect(ZtBackup.apps, contains('messages'));
  });

  test('ZT Doctor is listed, not offered yet, and has no account', () {
    expect(ZtSuite.byId('doctor'), same(ZtSuite.doctor));
    expect(
        ZtSuite.byPackage('dev.sagron.zerotrustdoctor'), same(ZtSuite.doctor));
    expect(ZtSuite.doctor.available, isFalse);
    expect(ZtSuite.doctor.hasAccount, isFalse);
    // It is the only app without an account.
    expect(ZtSuite.apps.where((a) => !a.hasAccount), [ZtSuite.doctor]);
    // It keeps nothing in the account, so a backup never names it.
    expect(ZtBackup.apps, isNot(contains('doctor')));
  });
}
