// Zero-Trust release checks. `dart run zt_release_checks` copies this file
// into the app's test folder, runs it with the app's own dependencies, and
// deletes it again. Don't commit the copy; change the template in
// Zero-Trust-Core/packages/zt_release_checks/templates instead.
//
// Every value below was made by core 0.11 (quests: core 0.12, 2026-11-17;
// camera, family and home: core 0.12, 2026-11-18; clock: core 0.12,
// 2026-11-19; same derivation and format)
// and checked independently with Python (hashlib, hmac, cryptography). The
// mail and keyboard values (2026-11-21), the authenticator values
// (2026-11-22), the assist values (2026-11-26), the privacy values
// (2026-11-27), the messages values (2026-11-29) and the wallet values
// (2026-12-01) went the other way round:
// made with
// Python, after the same script reproduced the values of the apps before
// them, and checked by core 0.13 here. The files values (2026-12-16) were
// made by core 1.3.0, which reproduced the wallet values in the same run,
// and checked independently with Python (cryptography: the item opens with
// the app key and its signature verifies). If one
// fails, a dependency bump or a
// code change has changed how keys are made or data is sealed, and existing
// accounts or synced data would no longer open. Never update the expected
// values to make a check pass.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

const appId = '{{APP_ID}}';

const _email = 'vector@zero-trust.test';
const _password = 'correct horse battery staple';
const _fast = KdfParams(iterations: 1000);

/// Every app in the suite; an account made in any of them must open in all.
const _suite = [
  'notes',
  'tasks',
  'fitness',
  'contacts',
  'calendar',
  'phone',
  'browser',
  'time',
  'meds',
  'quests',
  'camera',
  'family',
  'home',
  'clock',
  'mail',
  'keyboard',
  'authenticator',
  'assist',
  'privacy',
  'messages',
  'wallet',
  'files',
];

/// App key and signing public key for DEK = 00 01 .. 1f.
const _appKeys = {
  'notes': (
    '9f7d31ba23b1c1d8124b22f4dc7b87d83aa5b31ef2b716b2755a53f641a43926',
    'eb439239cef948b010d5a2d5153cf835c99363a8493ed127f2f9a1a13ba3d8cc',
  ),
  'tasks': (
    '72447d98b94e4b9ae5f244ec49fe2d0c32b87885e304885ee78ebf7734f933de',
    'f2af4b5166647320976992504cae86d23f58bd2e001201f8730e49b6cafc4fb8',
  ),
  'fitness': (
    '24b54d980b25e1d04e9dc1925daaac00efc463654ec0a65a3d12571b237dd4f9',
    '6650b012b083a24440bd5b423951926fb4e4199130fb063948718c6cd44c1960',
  ),
  'contacts': (
    '74bc60bd1b9c1075d45f169c415b528464ef4c3e2beb06b0680cfc6ba661a9eb',
    '27a184e6a1e2b473bdb12537d1084675f3f79d1638710640c69e7f1e22bc014a',
  ),
  'calendar': (
    '69176a9fa3b673d4250d44a67864f523fdf9ded152019f3556afc4a8d11d138b',
    'e30aaab3c7910fa8d60e29685ac01de03bf81d261044d509a3a18780ede5291c',
  ),
  'phone': (
    '93e69f549e39bb841aa1f8f74a8f59042cec4e120dc8c664520b774a86709535',
    'ebdb80fe404a37f2b9a9c08fc21d446705e2d4733e97f264497a03514d042a83',
  ),
  'browser': (
    '771af478ab6840bfa393abf3784f998eae2d140d4ad8b4b8526c4ff7f4270ea4',
    '16fc2a4fcea82ee957cf832c620e53d70d0f363f8b82473be6492c673f62efda',
  ),
  'time': (
    '3069d1f6572d582be734870060933de62b8afb1292fcf7e501425d60e8ab5aeb',
    '9afd1f41e95877294fb6fb6de35695fad9468b26a70a0a7efd10be3f5d292fc7',
  ),
  'meds': (
    'a00141d9453fe804b4ba4a367bc77fa0231a29370b62ecd86e5e40e512bb5af0',
    '8fbd62513195046dc1dddb9de787e99bfd9a8571583691f3001d8eaf7a1c760d',
  ),
  'quests': (
    '9ed970de77a69e92927baf9a604b6fc67d85411e99abdf931ec2500394b961cd',
    '21719f46041e16e090d3a748753d8ddccf67823a9fbea97fcebcc112d59657d2',
  ),
  'camera': (
    'd10e3e14af615b59b28551a46c5799134174b70146dc9f83410550202feda1d9',
    'c121183235bf2ac575a1525531c3171514f688872159b6fdad11e8e67de03694',
  ),
  'family': (
    '9a6de6986ccfe3bc241c817d616e48148354c4e4dab6c2eede9481198cc67093',
    '0885fd69a497a570902ea253872063b34fffc9b94668050448e7976b50ce350c',
  ),
  'home': (
    'c501fc20f206d61e358fa2c4018d36b958b993cc49b620e05e46e6dd34f411cb',
    '0628b2ba5adc88527d14a63b0fe07e052d819ada97e6b29f023adb4d861b7054',
  ),
  'clock': (
    'eaf4668842679514d4b5cacdee5b61aea54d700154d6197a9e6f4724484e0ac5',
    '8c1f42fb0a5100bb4c3e6cd1dcdd1149200bf4b55b385cdb67697c8a7d2b7c3a',
  ),
  'mail': (
    '1e0fbbce06191e5247e7334d2774d30a81163075feee9202537d162bb257b5b7',
    'db3a97a8ca1e046e8a6a62c6368ffb688e19a6616cff0ce682f5d4ba5005cad6',
  ),
  'keyboard': (
    '043b12fa5e754c4f5bf677fe8d068791c5bf3026c098507455227401fad10df6',
    '0c158289d4730f09500588a2ee167d5a9c46d35546a4ab12bc52421033b736f7',
  ),
  'authenticator': (
    '035ad4c357190048d593f3a90d0dafd1695f657241e410e6b4432f9c726229d5',
    'c72fdf1a8fc3b9e424a744479b9f5565ad3802b7e6ea8546de765dd633acbcbe',
  ),
  'assist': (
    'ff408404a156129b4be15f253a6b0693ad9a345c82edc19876cb738e7abecffe',
    '6fb8c9d71e8e854c1e07483108d18c38ba6c602857fccff153ed670a1b1e7d7a',
  ),
  'privacy': (
    '933967b41afa2ae7b8c299a40becd995a80d61cb03cece835dd4eaa31f389312',
    '9ceb137fa5ee94695b594dcf84403cdc5cb7c6bc78ed92a4a717a6f4d90bfd8b',
  ),
  'messages': (
    '99ea7985b182edc4aca8b2a7a5810090676e13b1ca527ecb881727c34523fbc9',
    'f9d2400e27fad2bc521bdb2e953fe678fd0757ce25a51d023fd5afe544a24586',
  ),
  'wallet': (
    '720100f8ad6d5134cc837777c1c4640020afc9f109de274a67a716ef17bf015f',
    '8a01c0b7ae3017e51da01b4fd307f8b76b3a4d391d9db8cffa7b64ff864ef9e4',
  ),
  'files': (
    'cdc516dc2000c9f7bd54be6fa98f1e3f7370b29640339c309178c6e5608725bf',
    '232c8c997286ae852c5066d723e840f1e6f1e52e12f575ba2d36f0c7da5ff5d6',
  ),
};

/// One synced item per app, sealed and signed by core 0.11 (item
/// `release-check`, 2026-11-14 09:00 UTC): blob, signature.
const _syncedItems = {
  'notes': (
    'XHhz20ENU85Hs+cPRxlk2elVmC/ENYn83pnCo5RNseo2w1Nbl2tbPN6lcVrA2K9rO8Ve60zDNjqv/7HOxgcPIo5g',
    'tzykeNWKecJCa1FtpVaQRyLxtgbgbRMCdsZ+dkAplsDluvwcGZbcuwipys+NOg7KxbQdZoME6KguSbgU/jmaBw==',
  ),
  'tasks': (
    'AeHA48NPXzje2HAmlzHJboZROldhyyOz7GxkcEU620fJYxAJgvd8/LeSclT4s3V6eFhaWXo0DSsPXhHobrn1RQw3',
    'oYsUbdG4iqlUTRBjlnprtcTQ4rerDXTwHhDHuj/bUpc2zyL0Dt7fFCC1T1jCzMmHpzprzQbDjH0HrOQIG1fIBw==',
  ),
  'fitness': (
    '6UR2Ua/qq6cBhk6Uvfqa0pctuhzCU6DSQvE+vvQDbyA4f8iWoF/ZTb6ikGZLJb7pc0A8EM9w/V7c9wb7SZgzuQOS',
    'DdiR6pOY4jzdgZbnyn9IJBsUvWvyghvjforDl7G9xLX0TaopDnD1Q5C5TL+HTH3uy25d5aVSRtZPT+ZJz2SSDQ==',
  ),
  'contacts': (
    '9DBy96wFJipLSvwaUWdBygMnFNOkhX/24aY19sSkmjuI+jpzllwBbIIe9/pcVKmdH/A1qHpBUt695Fdbb28Fuwdb',
    'V3ofSW8khQthL2mcvmKtw/Gf/RdwUhFsanOTs6IrbFvJJCEKYRxFhNoHGaolGQDTdEj2dyYgfSF9tjB0MnXpDA==',
  ),
  'calendar': (
    'cZf4ZzEaVayytT2ERFijXnY7VgnXXlUNjAoT959TI8Fr7PLFbv/ebw+gIx3QmN3+uAUtLn+nSJuAS48WN2WcJq/d',
    '6iGhurabepN0FGpT+9wQoOOVlycmh+emII4sLegIG9fa+QJhi1LN1RbVPo2oWOhyw6rVIJI3nWhPS3xenr3JDQ==',
  ),
  'phone': (
    'FGX3pTstpAvLfOg98FHBia7pEP/J+3rUcc6grt0I/CvYQXU1QJQdiMarOYGD7J8DR5mUtdSUwlC6QoW/UNp115FC',
    '1fbwicfN2MRh52yMkO5Tf8Bstxf4n9axe6OHE7oUDoIGqkFxdioMoN6TrnJHf3aA0a4UrIeKciHsebO46Qb3Ag==',
  ),
  'browser': (
    'uGYT/DjSkl9xCEH0BsWGCIQbTl+pYDdmyQeMlKStZ12Cy8ZcpjIW+z6J0W2RRWGd2qSFBOzSCiEemfFOu0jhRf7T',
    'IC7L5VnTiodBT3zZUBWMp/EAWlzi+9O4QFCK6Zs6IsJzcQi9q5JeL1TiBZXLzUBO5OJsHQdcIzgOP8K1q88SDw==',
  ),
  'time': (
    'F/31rxxBeu4bFKYF8/+hkoredCwU7NAvMcjSPyXJGSvqdB3cVUoN6x3ln28Ayz7V+FJr9gdR4CPuzO8pRD/z0BIs',
    'c9uiBFJP5wB2lvBCrfdvCM+agj7KP53tmKHfTebNFQJBBS9IZpfoRc/JH94Ei33L/ipZhcj7y9d+DmftudFxAQ==',
  ),
  'meds': (
    'qQZez4BiAYDG3ZlT0qCdm2Rdz3IhDVqIyac/QIJbWrPVoYMb8JJrk+WAakPCBmdKYl6/QFpSX/F2/61PhYkHaqp1',
    'OoJmH2sGk4vB/UrhZzr8c867vuJ+gylHUc7+RWjv1PkLNbCH2TwAGYI5J/vhMStSY7X/htddokLXX2Lqb//aDw==',
  ),
  'quests': (
    'sACWQ6ewkcvvLKhOAip/sZDgfIKmxZnsp+zEyyN5hnKGqo3l+TfSZz9iE3B3svhP4V6JQWJr1Esq/OYysrJUI7r3',
    'dF9jztwJ0JBfyxq2UAgaAoCH6PL0IitSvI4Pw6j4VfDPDQ1zesree+RXotIhmkWOafuYedf68PgZhwSB4XWIAA==',
  ),
  'camera': (
    '89tJGwEAkLScgCOhBmz4+ZmZGqSAxo4J8p3j95raRIAIRsxc9Dl0zo0pVJZuVi6AYGcl0xDQCwvJnDcSiIFqKm9b',
    'Id95LFLVWRsyEvwfiIHeXH6qhk8gs3SQudmAJUc5xGIDAy9y84U2syS0GscKdkbnVxG60ntx0cf3CiPO9IpZDA==',
  ),
  'family': (
    'nI81wf5Ay1GuYl/9mqWhu7AyQhwn2m0Tgf5eiKTlsLtcMV0W5s1Cj0VQmlFRWomnOTStqL1XnQZCdP/aGrDjJMyZ',
    'pMCjcr06rrrB8TkVyinH24qD+XXSpfIptZO2dZm1iVnxMbPwvT1z+PQN6PexkQTiIA9Z0nbHYt25sxwwzXD+Cw==',
  ),
  'home': (
    'w/JuzVkPOHNkFr5Tn/92zT7asJ7oqGf8/Lqes468gbr5tc5jHe/5E7fRRU3S18ETZvx5teMnFqJt8Gk7TuJzF+eo',
    'B/v8Y8aSLK2xLSlw7NRV9Vei3SbHHYSutBPQobyvNLeWcvSeIAjLuhrmFGQn0+WmOmY788LQlRe5H2SNXog8DA==',
  ),
  'clock': (
    'AYEi9Lu369+nKzZqu+N4d+RDvE7TjS5AIJUgjXzTw4KO8iU5fwaHpqc0Sm5kqxowauzp+1DMBagw02gImPgULKYo',
    '8jpGWMz8LRPItaqIYwCdntevhGVxCsCNcR7l6NVf0OYk2EWe80MpjDpUkf3RYd8lcgT4Q/j2M1aXUueQPjBpCg==',
  ),
  'mail': (
    'M8DQWWZF6iPCX5nknyFC0yzZJEs4QXGiJTQz3yyNCagLT3ExLyLdvuX1/UmyJENeP20BIUgTi6r6+VFCxwTDA2ny',
    'FHh5gS50RTBipzX9BrfAdXXIjO9kzhkpDrQEpCyl97kfEr5XkiruE3AhLozuYfOwr3fbZhPjlbKiO0OYyhFSCA==',
  ),
  'keyboard': (
    'PYavkN81i9LpaMtaFgBW3Wk7JNXvCYSmNIxNt8zhCRhE9oY98jGeK3EHvEb1APrEiTArYs6KfXmRBHnajFuk9Jlb',
    'oTKv3Z0wjq76joOck8jPLjktdgky6vazld0Ml0tbBaC+Eb6Kb/iY078vjfactvMrjO0c+IJ3s3MdwdxozXqgCw==',
  ),
  'authenticator': (
    'nv+fD4sVSNj+3KaKpLbCAAidpRHSUh9J5dwrFWLOmP4VY6MF6WPbWt8VRlXsw8wD12dXsOaWCZ1G409SmKyT8RyX',
    '9eSFZVpAymcmlo7+rqK+ql60keJ2zBywqHGh78sl4xvhlMgt8blmV5IRRHdJ49XcW48eyuobhdU4Bd5l+YJRBQ==',
  ),
  'assist': (
    'EvgkhQQHm0U5KrWiPW7VlO26DPt4PuCiEr19diJBJgZ5tdGNNUT06pCMYmh6eja3it6/WY1cCYXtjTKWIrauRd9I',
    '33O1do2xyn6g7B6wQYgJpIqICcVdce/2M8Ulrry2xUpi2gXo2mcoT5bZq4Uml14TR1PN6QbaSwXQuGjXnEmVAg==',
  ),
  'privacy': (
    'D4CbG8giO8tWmgGuiK0CYNt+KH7B3IDJww2XMTtEaVbeItnlarKnt5FlSVWxrPI/bLFn2PHaTvJmEYXJ6Uckzrl4',
    'izU0RoCmoD8odzz1fGWK1LEy996MIIIAZ+4vThFSeb8Aspd+dHt+HvGUIo3TjNWOYRZgh76Km41+F6YxGb9oAQ==',
  ),
  'messages': (
    'yA+V2j54LLpcb2gx7vrkqiY5FfHmEhvSGbe633dyIW0WGyiCpf3en/7y0j9bFiiXD8+jR+ES9YsJ9Lb4ITZWjbj1',
    'wTAu/Bf9sLwV3OkpshLXI1Zu/9rjAPV8Fv6Q8NDtxi0Ga0YVCKodBGXNeG7CwXATHvmYL634FNXlxk84G7BFAA==',
  ),
  'wallet': (
    '5PE1oYMJSS8UK74Fq5flICBXsOoFixzlxTXPjs4o23UiSM4q0GdEV7yIpLJlb3/9QM5KdRwekBBqUGhhTR2MFsRk',
    'Mq9JaoBErNqhnr+SDAQX88w3OPGPNxZYhPdse253dO2Zm/z1HFiDBWnrM5zWug54++2YnlEXoaHRP8N7AJ/uDg==',
  ),
  'files': (
    'TY9LOPpfBKid/7QjpX237m8G83ViUoroX9cvIPIw0D9+XqCqhbRg2xLZKfC6iyj0Or7Gt1JU5NjSKOyOyV670lJJ',
    'Olubg6MUBUTtgxkHP1jBbMJbk5VyAyWW+qK0snHO7z6jKr1KQx6GuUcyUfH91BFY5XAFa0lZ3hgVHRd/prthAA==',
  ),
};

String _hex(List<int> b) =>
    b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

Uint8List _bytes(String hex) => Uint8List.fromList([
      for (var i = 0; i < hex.length; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);

final _dek = Uint8List.fromList(List.generate(32, (i) => i));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the app id is one of the suite', () {
    expect(_suite, contains(appId),
        reason: 'Add "$appId" with vectors made by core and checked '
            'independently, in Zero-Trust-Core/packages/zt_release_checks.');
  });

  group('keys: existing accounts still open', () {
    test('email salt, sign-in secret and key-encryption key', () async {
      final salt = await Kdf.saltForEmail(_email);
      expect(_hex(salt), '8c3fde42923154af6c393a6cb24a0dcf');
      final c = await KeyHierarchy.deriveCredentials(
          password: _password, salt: salt, params: _fast);
      expect(c.authSecret, 'XGbet9CZv8NsekltgyS0HcJNhbe-gPYY8bpGEVKiz-8');
      expect(_hex(c.kek),
          '7d3116d1fd66aad7248df427e9e3fabba3bb406db31ea3a9bec3c482c120e7ae');
    });

    test('pre-core data key (what the old apps derived)', () async {
      final key = await Kdf.deriveMasterKey(
          password: _password,
          salt: await Kdf.saltForEmail(_email),
          params: _fast);
      expect(_hex(key),
          '1f4c21241f2bb0d361388f85ecf857fff78d3ba48a253f2f2b30be7a5db8af7a');
    });

    test('keys stored by core 0.7 open with the password and recovery key',
        () async {
      final stored = WrappedKeys(
        kdfSalt: _bytes('8c3fde42923154af6c393a6cb24a0dcf'),
        kdfParams: _fast,
        wrappedDek: _bytes('1af8dabce1b340f66124b0b1fccfea00109889e2f343488a'
            '55acad86db89b3a2c72b88bc6ffe89d5e7cec149c5fe8423ca04149fd0331bf9'
            'ddbdd3c8'),
        recoveryWrappedDek: _bytes('4beb5ffd2710ad9431627d9683172b0995195375'
            '8d46475a5f1d0abbb62e61bcb04bbd9d41f8fa296a1b7abfbd47e6ba8498f8d4'
            'ca87bc85ba9c2f99'),
      );
      const dek =
          '27c06da71e64c52c1d4e7a4fa5ee077c8c41db4b82061a3e15ccbbd08ffd6f98';
      expect(
          _hex(await KeyHierarchy.unlockWithPassword(
              password: _password, stored: stored)),
          dek);
      final recovery = await RecoveryKey.parse(
          'ZT-CGMG-PJFF-2K2H-10HG-09S9-Y832-CBBQ-90DZ-7MTH-7JVQ-R6AP-NZC3-3KQG-CJ');
      expect(
          _hex(await KeyHierarchy.unlockWithRecoveryKey(
              recoveryKey: recovery, stored: stored)),
          dek);
    });

    test("this app's data key and signing key", () async {
      final expected = _appKeys[appId]!;
      final key = await KeyHierarchy.appKey(_dek, appId);
      expect(_hex(key), expected.$1);
      expect(_hex((await KeyHierarchy.signingKeys(key)).publicKeyBytes),
          expected.$2);
    });
  });

  group('sync: data written before still opens', () {
    // Through the app's real sync engine, against an in-memory server.
    Future<ItemSyncEngine> device(String app, _MemoryServer server,
        {String id = 'this-phone'}) async {
      final key = await KeyHierarchy.appKey(_dek, app);
      return ItemSyncEngine(
        appId: app,
        appKey: key,
        deviceId: id,
        store: InMemoryItemStore(),
        backend: server,
        signingKeys: await KeyHierarchy.signingKeys(key),
      );
    }

    _MemoryServer serverWithGolden(String app) {
      final (blob, signature) = _syncedItems[app]!;
      return _MemoryServer()
        ..rows['release-check'] = RemoteItem(
          itemId: 'release-check',
          updatedAt: DateTime.utc(2026, 11, 14, 9),
          syncedAt: DateTime.utc(2026, 11, 14, 9),
          deviceId: 'golden',
          dataBlob: base64.decode(blob),
          signature: base64.decode(signature),
        );
    }

    test('an item synced by core 0.11 opens in this app', () async {
      final phone = await device(appId, serverWithGolden(appId));
      await phone.sync();
      expect((await phone.store.get('release-check'))?.json,
          {'title': 'Written by core 0.11', 'n': 1});
    });

    test('a new item reaches another device and stays sealed', () async {
      final server = _MemoryServer();
      final phone = await device(appId, server);
      await phone.save('check-2', {'text': 'Shalom, release'});
      await phone.sync();
      final row = server.rows['check-2']!;
      expect(utf8.decode(row.dataBlob!, allowMalformed: true),
          isNot(contains('Shalom')));

      final laptop = await device(appId, server, id: 'laptop');
      await laptop.sync();
      expect((await laptop.store.get('check-2'))?.json,
          {'text': 'Shalom, release'});
    });

    test("another app's key can't open or forge this app's data", () async {
      for (final other in _suite.where((a) => a != appId)) {
        final intruder = await device(other, serverWithGolden(appId));
        try {
          await intruder.sync();
        } catch (_) {
          // Refusing the whole pull is fine too.
        }
        expect((await intruder.store.get('release-check'))?.json, isNull,
            reason: other);
      }
    });
  });

  group('account: one sign-in for every app', () {
    test('an account made in any app opens here with the same key', () async {
      for (final maker in _suite) {
        final backend = _MemoryBackend();
        final created = await AccountService(backend, params: _fast)
            .signUp(email: _email, password: _password);
        await backend.signOut();
        final here = await AccountService(backend, params: _fast)
            .signIn(email: _email, password: _password);
        expect(here.dek, created.dek, reason: 'made in $maker');
        expect(here.newRecoveryKey, isNull, reason: 'made in $maker');
      }
    });

    for (final (name, encode) in [
      ('URL-safe, as Tasks and Contacts wrote it', ZtBase64.encode),
      ('standard base64, as Notes wrote it', base64.encode),
    ]) {
      test(
          'a pre-core account ($name), upgraded at its first core sign-in, '
          'signs in here and keeps its old data key', () async {
        // Since Z21 the raw-password upgrade is retired (checked live on
        // 2026-11-22: every pre-core account was already upgraded). What
        // must keep working is the upgraded account: old key = data key.
        final legacySalt = Kdf.newSalt();
        final keys = await KeyHierarchy.migrateLegacyAccount(
          password: _password,
          legacySalt: encode(legacySalt),
          salt: await Kdf.saltForEmail(_email),
          legacyParams: _fast,
          params: _fast,
        );
        final oldKey = await Kdf.deriveMasterKey(
            password: _password, salt: legacySalt, params: _fast);
        expect(keys.dek, oldKey);
        final backend = _MemoryBackend()
          ..authPasswords[_email] = keys.authSecret
          ..profiles[_email] = ProfileRecord(
            legacySalt: encode(legacySalt),
            authUpgraded: true,
            keys: StoredKeys(
              kdfSalt: keys.stored.kdfSalt,
              kdfParams: keys.stored.kdfParams.toJson(),
              wrappedDek: keys.stored.wrappedDek,
              recoveryWrappedDek: keys.stored.recoveryWrappedDek,
              legacyDek: true,
            ),
          );

        for (var i = 0; i < 2; i++) {
          final here = await AccountService(backend, params: _fast)
              .signIn(email: _email, password: _password);
          expect(here.dek, oldKey);
          expect(here.legacyDek, isTrue);
          expect(here.newRecoveryKey, isNull);
          await backend.signOut();
        }
        expect(backend.passwordsSeenByServer, isNot(contains(_password)),
            reason: 'the server never sees the real password');
      });
    }

    test('a never-upgraded pre-core account is refused, raw password unsent',
        () async {
      final backend = _MemoryBackend()
        ..authPasswords[_email] = _password
        ..profiles[_email] =
            ProfileRecord(legacySalt: ZtBase64.encode(Kdf.newSalt()));
      await expectLater(
          AccountService(backend, params: _fast)
              .signIn(email: _email, password: _password),
          throwsA(isA<InvalidCredentials>()));
      expect(backend.passwordsSeenByServer, isNot(contains(_password)));
    });

    test('a wrong password never reaches the server', () async {
      final backend = _MemoryBackend();
      await AccountService(backend, params: _fast)
          .signUp(email: _email, password: _password);
      await backend.signOut();
      backend.passwordsSeenByServer.clear();
      await expectLater(
          AccountService(backend, params: _fast)
              .signIn(email: _email, password: 'wrong horse battery'),
          throwsA(anything));
      expect(backend.passwordsSeenByServer, isNot(contains(_password)));
      expect(backend.passwordsSeenByServer,
          isNot(contains('wrong horse battery')));
    });
  });
}

/// Supabase Auth and the `profiles` table, in memory.
class _MemoryBackend implements AccountBackend {
  final Map<String, String> authPasswords = {};
  final Map<String, ProfileRecord> profiles = {};
  final List<String> passwordsSeenByServer = [];
  String? _user;

  @override
  String? get currentUserId => _user;
  @override
  String? get currentEmail => _user;

  @override
  Future<void> signIn(String email, String authPassword) async {
    passwordsSeenByServer.add(authPassword);
    if (authPasswords[email] != authPassword) throw const InvalidCredentials();
    _user = email;
  }

  @override
  Future<bool> needsLegacySignIn(String email) async {
    final p = profiles[email];
    return p != null &&
        p.legacySalt != null &&
        !p.authUpgraded &&
        (p.keys == null || p.keys!.legacyDek);
  }

  @override
  Future<void> markAuthUpgraded() async {
    final p = profiles[_user!]!;
    profiles[_user!] = ProfileRecord(
        legacySalt: p.legacySalt, keys: p.keys, authUpgraded: true);
  }

  @override
  Future<bool> signUp(String email, String authPassword,
      {String? redirectTo}) async {
    passwordsSeenByServer.add(authPassword);
    authPasswords[email] = authPassword;
    _user = email;
    return true;
  }

  @override
  Future<void> resendConfirmation(String email, {String? redirectTo}) async {}

  @override
  Future<void> signOutOtherDevices() async {}

  @override
  Future<void> updateAuthPassword(String authPassword) async {
    passwordsSeenByServer.add(authPassword);
    authPasswords[_user!] = authPassword;
  }

  @override
  Future<void> signOut() async => _user = null;

  @override
  Future<void> sendPasswordReset(String email, {String? redirectTo}) async {}

  @override
  Future<ProfileRecord?> fetchProfile() async => profiles[_user];

  @override
  Future<void> writeKeys(StoredKeys keys) async {
    profiles[_user!] = ProfileRecord(
      legacySalt: profiles[_user]?.legacySalt,
      keys: keys,
      authUpgraded: profiles[_user]?.authUpgraded ?? false,
    );
  }

  @override
  Future<void> deleteAccount() async {
    authPasswords.remove(_user);
    profiles.remove(_user);
    _user = null;
  }
}

/// The `vault_items` table, in memory.
class _MemoryServer implements SyncBackend {
  final Map<String, RemoteItem> rows = {};

  @override
  Future<List<RemoteItem>> pull(String app, {DateTime? since}) async => [
        for (final r in rows.values)
          if (since == null || (r.syncedAt ?? r.updatedAt).isAfter(since)) r,
      ];

  @override
  Future<List<RemoteItem>> fetch(String app, Set<String> itemIds) async => [
        for (final id in itemIds)
          if (rows[id] != null) rows[id]!
      ];

  @override
  Future<Set<String>> pushAll(String app, List<RemoteItem> items) async {
    for (final r in items) {
      rows[r.itemId] = RemoteItem(
        itemId: r.itemId,
        updatedAt: r.updatedAt,
        syncedAt: DateTime.now().toUtc(),
        deviceId: r.deviceId,
        dataBlob: r.dataBlob,
        signature: r.signature,
        deleted: r.deleted,
      );
    }
    return {for (final r in items) r.itemId};
  }

  @override
  Future<void> Function() subscribe(
          String app, void Function(RemoteItem) onChange) =>
      () async {};
}
