import 'package:flutter/material.dart';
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
    // Only the apps with no GitHub release yet are held back.
    expect(ZtSuite.apps.where((a) => !a.available), [
      ZtSuite.mail,
      ZtSuite.authenticator,
      ZtSuite.wallet,
      ZtSuite.files,
      ZtSuite.weather,
    ]);
  });

  test('ZT Files is listed but not offered yet', () {
    expect(ZtSuite.byId('files'), same(ZtSuite.files));
    expect(ZtSuite.byPackage('dev.sagron.zerotrustfiles'), same(ZtSuite.files));
    expect(ZtSuite.files.available, isFalse);
    expect(ZtSuite.files.hasAccount, isTrue);
    // Its vault is part of a full backup.
    expect(ZtBackup.apps, contains('files'));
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

  test('ZT Assist is listed and offered', () {
    expect(ZtSuite.byId('assist'), same(ZtSuite.assist));
    expect(
        ZtSuite.byPackage('dev.sagron.zerotrustassist'), same(ZtSuite.assist));
    expect(ZtSuite.assist.available, isTrue);
    // Its chats are part of a full backup.
    expect(ZtBackup.apps, contains('assist'));
  });

  test('ZT Privacy is listed and offered', () {
    expect(ZtSuite.byId('privacy'), same(ZtSuite.privacy));
    expect(ZtSuite.byPackage('dev.sagron.zerotrustprivacy'),
        same(ZtSuite.privacy));
    expect(ZtSuite.privacy.available, isTrue);
    // What the user ticked or accepted on each phone is part of a full
    // backup. The list of installed apps is never stored, so it is not.
    expect(ZtBackup.apps, contains('privacy'));
  });

  test('ZT Messages is listed and offered', () {
    expect(ZtSuite.byId('messages'), same(ZtSuite.messages));
    expect(ZtSuite.byPackage('dev.sagron.zerotrustmessages'),
        same(ZtSuite.messages));
    expect(ZtSuite.messages.available, isTrue);
    // It sits next to ZT Phone, the app it pairs with.
    final ids = ZtSuite.apps.map((a) => a.appId).toList();
    expect(ids.indexOf('messages'), ids.indexOf('phone') + 1);
    // Chats and the opt-in text backup are part of a full backup.
    expect(ZtBackup.apps, contains('messages'));
  });

  test('ZT Doctor is listed, offered, and has no account', () {
    expect(ZtSuite.byId('doctor'), same(ZtSuite.doctor));
    expect(
        ZtSuite.byPackage('dev.sagron.zerotrustdoctor'), same(ZtSuite.doctor));
    expect(ZtSuite.doctor.available, isTrue);
    expect(ZtSuite.doctor.hasAccount, isFalse);
    expect(ZtSuite.apps.where((a) => !a.hasAccount), contains(ZtSuite.doctor));
    // It keeps nothing in the account, so a backup never names it.
    expect(ZtBackup.apps, isNot(contains('doctor')));
  });

  test('ZT Weather is listed, not offered yet, and has no account', () {
    expect(ZtSuite.byId('weather'), same(ZtSuite.weather));
    expect(ZtSuite.byPackage('dev.sagron.zerotrustweather'),
        same(ZtSuite.weather));
    expect(ZtSuite.weather.available, isFalse);
    expect(ZtSuite.weather.hasAccount, isFalse);
    // Doctor and Weather are the only apps without an account.
    expect(ZtSuite.apps.where((a) => !a.hasAccount),
        [ZtSuite.doctor, ZtSuite.weather]);
    // Its places stay on the phone, so a backup never names it.
    expect(ZtBackup.apps, isNot(contains('weather')));
  });

  test('ZT Mail is listed but not offered yet', () {
    expect(ZtSuite.byId('mail'), same(ZtSuite.mail));
    expect(ZtSuite.byPackage('dev.sagron.zerotrustmail'), same(ZtSuite.mail));
    expect(ZtSuite.mail.available, isFalse);
    expect(ZtSuite.mail.hasAccount, isTrue);
    // It sits right after ZT Messages.
    final ids = ZtSuite.apps.map((a) => a.appId).toList();
    expect(ids.indexOf('mail'), ids.indexOf('messages') + 1);
    // Its data was already part of a full backup.
    expect(ZtBackup.apps, contains('mail'));
  });

  test('other apps link to the website until they are on Google Play', () {
    for (final app in ZtSuite.apps) {
      expect(app.onPlay, isFalse, reason: app.appId);
      for (final channel in ZtInstallChannel.values) {
        expect(app.storeUrl(channel).toString(),
            'https://zerotrust.bz/install/#${app.appId}');
      }
    }
    const listed = ZtSuiteApp(
      appId: 'notes',
      name: 'Notes',
      tagline: '',
      icon: Icons.notes,
      accent: Color(0xFFF59E0B),
      androidPackage: 'dev.sagron.zerotrustnotes',
      onPlay: true,
    );
    expect(listed.storeUrl(ZtInstallChannel.play), listed.playStoreUrl);
    // A direct APK still points to the website, where its updates are.
    expect(listed.storeUrl(ZtInstallChannel.direct), listed.installUrl);
  });
}
