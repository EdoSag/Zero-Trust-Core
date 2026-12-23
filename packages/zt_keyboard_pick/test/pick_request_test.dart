import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart' show ZtIntents;
import 'package:zt_keyboard_pick/zt_keyboard_pick.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the request', () {
    test('nothing on the channel: no request', () {
      expect(ZtPickRequest.fromChannel(null), isNull);
      expect(ZtPickRequest.fromChannel('pick'), isNull);
    });

    test('the keyboard\'s insert key: a text, nothing more', () {
      final request = ZtPickRequest.fromChannel({
        'wantsItem': false,
        'categories': <String>[],
      })!;
      expect(request.wantsItem, isFalse);
      expect(request.forCard, isFalse);
      expect(request.forCode, isFalse);
      expect(request.cardField, isNull);
    });

    test('ZT Time wants the item too', () {
      expect(ZtPickRequest.fromChannel({'wantsItem': true})!.wantsItem, isTrue);
    });

    test('a card request: the detail asked for, the number when unknown', () {
      // As ZT Wallet's TextPick.request read it.
      ZtPickRequest card(Object? field) => ZtPickRequest.fromChannel({
            'categories': [ZtIntents.categoryCard],
            'cardField': field,
          })!;
      expect(card('cvv').cardField, 'cvv');
      expect(card('expiryMonth').cardField, 'expiryMonth');
      expect(card('all').fillAll, isTrue);
      expect(card(null).cardField, 'number');
      expect(card('pin').cardField, 'number');
      expect(card('cvv').fillAll, isFalse);
      // A card field without the card category is no card request.
      expect(
          ZtPickRequest.fromChannel({'cardField': 'cvv'})!.cardField, isNull);
    });

    test('a code request: the app and site it is for, trimmed', () {
      // As ZT Authenticator's CodePick.request read it.
      final request = ZtPickRequest.fromChannel({
        'categories': [ZtIntents.categoryOneTimeCode, 'something.else'],
        'forPackage': ' com.example.bank ',
        'forDomain': 'bank.example',
        'forAppLabel': 'Bank',
      })!;
      expect(request.forCode, isTrue);
      expect(request.categories, {ZtIntents.categoryOneTimeCode});
      expect(request.forPackage, 'com.example.bank');
      expect(request.forDomain, 'bank.example');
      expect(request.forAppLabel, 'Bank');
      expect(
          ZtPickRequest.fromChannel({'forPackage': '  '})!.forPackage, isNull);
    });
  });

  group('the answer', () {
    test('a text alone', () {
      expect(const ZtPickAnswer('hello').toChannel(), {'text': 'hello'});
    });

    test('an event, with its id, title and times', () {
      final start = DateTime.utc(2026, 11, 24, 10);
      final end = DateTime.utc(2026, 11, 24, 11);
      expect(
        ZtPickAnswer(
          'Dentist',
          item: ZtPickItem(id: 'e1', title: 'Dentist', start: start, end: end),
        ).toChannel(),
        {
          'text': 'Dentist',
          'itemId': 'e1',
          'title': 'Dentist',
          'startMs': start.millisecondsSinceEpoch,
          'endMs': end.millisecondsSinceEpoch,
        },
      );
      expect(
        const ZtPickAnswer('Milk', item: ZtPickItem(id: 't1')).toChannel(),
        {'text': 'Milk', 'itemId': 't1'},
      );
    });

    test('"Fill card": only the known details, none empty', () {
      expect(
        const ZtPickAnswer('4111', card: {
          'NUMBER': '4111',
          'CVV': '',
          'NAME': 'Dana',
          'PIN': '1234',
        }).toChannel(),
        {
          'text': '4111',
          'card': {'NUMBER': '4111', 'NAME': 'Dana'},
        },
      );
    });

    test('a one-time code, with when it stops working', () {
      final until = DateTime.utc(2026, 12, 1, 9, 0, 30);
      expect(ZtPickAnswer('123456', validUntil: until).toChannel(), {
        'text': '123456',
        'validUntil': until.millisecondsSinceEpoch,
      });
    });

    test('an item is added only where none is named', () {
      const item = ZtPickItem(id: 'a');
      const other = ZtPickItem(id: 'b');
      expect(const ZtPickAnswer('x').withItem(item).item, item);
      expect(const ZtPickAnswer('x', item: other).withItem(item).item, other);
      expect(const ZtPickAnswer('x').withItem(null).item, isNull);
    });

    test('its text never shows in logs', () {
      expect(
          const ZtPickAnswer('tulip-42').toString(), isNot(contains('tulip')));
    });
  });

  group('the channel', () {
    const channel = MethodChannel('dev.sagron.zt_keyboard_pick');
    final calls = <MethodCall>[];
    Object? request;

    setUp(() {
      calls.clear();
      request = null;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return call.method == 'request' ? request : true;
      });
    });

    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('reads the request and sends the picked text back', () async {
      final picks = MethodChannelZtKeyboardPick();
      expect(await picks.request(), isNull);
      request = {'wantsItem': true, 'categories': <Object?>[]};
      expect(await picks.request(), const ZtPickRequest(wantsItem: true));
      await picks.answer(const ZtPickAnswer('hello'));
      expect(calls.map((c) => c.method), ['request', 'request', 'answer']);
      expect(calls.last.arguments, {'text': 'hello'});
    });

    test('nothing picked answers with no text', () async {
      await MethodChannelZtKeyboardPick().answer(null);
      expect(calls.single.method, 'answer');
      expect(calls.single.arguments, {'text': null});
    });

    test('an older app with no plugin: no request, no error', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      final picks = MethodChannelZtKeyboardPick();
      expect(await picks.request(), isNull);
      await picks.answer(const ZtPickAnswer('x'));
    });
  });

  group('the Android side', () {
    String java(String name) =>
        File('android/src/main/java/dev/sagron/zt_keyboard_pick/$name.java')
            .readAsStringSync();

    test('checks the caller with the core\'s one check, when created', () {
      final pick = java('ZtKeyboardPick');
      expect(pick, contains('ZtSameSigner.trustedCaller(activity)'));
      expect(pick, isNot(contains('checkSignatures')));
      expect(
          java('ZtKeyboardPickPlugin'), isNot(contains('getCallingPackage')));
    });

    test('uses the suite\'s names, not copies of them', () {
      final pick = java('ZtKeyboardPick');
      expect(pick, isNot(contains('"bz.zerotrust.')));
      for (final name in [
        'ACTION_PICK_TEXT',
        'CATEGORY_CARD',
        'CATEGORY_ONE_TIME_CODE',
        'EXTRA_TEXT',
        'EXTRA_WANT_ITEM',
        'EXTRA_ITEM_ID',
        'EXTRA_TITLE',
        'EXTRA_START_MS',
        'EXTRA_END_MS',
        'EXTRA_CARD_FIELD',
        'EXTRA_CARD_PREFIX',
        'EXTRA_FOR_PACKAGE',
        'EXTRA_FOR_DOMAIN',
        'EXTRA_VALID_UNTIL',
      ]) {
        expect(pick, contains('ZtIntents.$name'), reason: name);
      }
    });

    test('the card details are the same on both sides', () {
      final pick = java('ZtKeyboardPick');
      for (final key in ZtPickAnswer.cardKeys) {
        expect(pick, contains('"$key"'), reason: key);
      }
    });

    test('the channel names match', () {
      expect(java('ZtKeyboardPickPlugin'),
          contains('CHANNEL = "dev.sagron.zt_keyboard_pick"'));
    });
  });
}
