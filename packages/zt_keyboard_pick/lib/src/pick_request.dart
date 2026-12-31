import 'package:flutter/foundation.dart';
import 'package:zero_trust_core/zero_trust_core.dart' show ZtIntents;

/// What the asking Zero-Trust app wants, as the Android side read it when
/// the screen was created. Only another app signed with this app's key gets
/// this far.
@immutable
class ZtPickRequest {
  const ZtPickRequest({
    this.wantsItem = false,
    this.categories = const {},
    this.requestedCardField,
    this.forPackage,
    this.forDomain,
    this.forAppLabel,
  });

  /// From the channel; null when it holds no request.
  static ZtPickRequest? fromChannel(Object? raw) {
    if (raw is! Map) return null;
    String? text(String key) {
      final value = raw[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    final categories = raw['categories'];
    final cardField = raw['cardField'];
    return ZtPickRequest(
      wantsItem: raw['wantsItem'] == true,
      categories: {
        if (categories is List)
          for (final c in categories)
            if (c == ZtIntents.categoryCard ||
                c == ZtIntents.categoryOneTimeCode)
              c as String,
      },
      requestedCardField: cardField is String ? cardField : null,
      forPackage: text('forPackage'),
      forDomain: text('forDomain'),
      forAppLabel: text('forAppLabel'),
    );
  }

  /// The asker (ZT Time) wants the item itself, not only a text: a tap on
  /// an item answers at once, with its [ZtPickItem].
  final bool wantsItem;

  /// [ZtIntents.categoryCard] and [ZtIntents.categoryOneTimeCode], when set.
  final Set<String> categories;

  /// The card detail named in the request, as sent; see [cardField].
  final String? requestedCardField;

  /// The app a one-time code will be typed into (its package name).
  final String? forPackage;

  /// The site a one-time code will be typed into, when the asker knows it.
  final String? forDomain;

  /// [forPackage]'s name as the launcher shows it, when it can be read.
  final String? forAppLabel;

  /// ZT Wallet's card chip and ZT Browser's "Fill card".
  bool get forCard => categories.contains(ZtIntents.categoryCard);

  /// ZT Keyboard's code chip and ZT Browser's code button.
  bool get forCode => categories.contains(ZtIntents.categoryOneTimeCode);

  /// The card details a request may name; `all` is "Fill card".
  static const cardFields = {
    'number',
    'expiry',
    'expiryMonth',
    'expiryYear',
    'cvv',
    'name',
    'all',
  };

  /// For a card request, the detail asked for (one of [cardFields]): the
  /// card number when none or an unknown one was named. Null for any
  /// other request.
  String? get cardField {
    if (!forCard) return null;
    final asked = requestedCardField;
    return asked != null && cardFields.contains(asked) ? asked : 'number';
  }

  /// ZT Browser's "Fill card": every detail at once.
  bool get fillAll => cardField == 'all';

  @override
  bool operator ==(Object other) =>
      other is ZtPickRequest &&
      other.wantsItem == wantsItem &&
      setEquals(other.categories, categories) &&
      other.requestedCardField == requestedCardField &&
      other.forPackage == forPackage &&
      other.forDomain == forDomain &&
      other.forAppLabel == forAppLabel;

  @override
  int get hashCode => Object.hash(
        wantsItem,
        Object.hashAllUnordered(categories),
        requestedCardField,
        forPackage,
        forDomain,
        forAppLabel,
      );
}

/// The item a text came from (a task, an event), for an asker that wants
/// it ([ZtPickRequest.wantsItem]): ZT Time links its entry back to it.
@immutable
class ZtPickItem {
  const ZtPickItem({required this.id, this.title, this.start, this.end});

  final String id;
  final String? title;

  /// An event's times; null for an all-day event or a task.
  final DateTime? start;
  final DateTime? end;

  @override
  bool operator ==(Object other) =>
      other is ZtPickItem &&
      other.id == id &&
      other.title == title &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(id, title, start, end);
}

/// What goes back to the asking app: the one text the user tapped, and
/// what the request asked for besides. The Android side sends [item] only
/// when the request wanted it and [card] only for a card request.
@immutable
class ZtPickAnswer {
  const ZtPickAnswer(
    this.text, {
    this.item,
    this.card = const {},
    this.validUntil,
  });

  final String text;
  final ZtPickItem? item;

  /// "Fill card": the card's details by [cardKeys]. Empty ones are left out.
  final Map<String, String> card;

  /// When a one-time code stops working; null for a counter-based code.
  final DateTime? validUntil;

  /// The card details "Fill card" hands over.
  static const cardKeys = {
    'NUMBER',
    'EXPIRY_MONTH',
    'EXPIRY_YEAR',
    'NAME',
    'CVV',
  };

  /// The same answer with [item], unless it already names one.
  ZtPickAnswer withItem(ZtPickItem? item) => this.item != null || item == null
      ? this
      : ZtPickAnswer(text, item: item, card: card, validUntil: validUntil);

  /// As the Android side reads it.
  Map<String, Object?> toChannel() => {
        'text': text,
        if (item case final item?) ...{
          'itemId': item.id,
          if (item.title case final title?) 'title': title,
          if (item.start case final start?)
            'startMs': start.millisecondsSinceEpoch,
          if (item.end case final end?) 'endMs': end.millisecondsSinceEpoch,
        },
        if (card.isNotEmpty)
          'card': {
            for (final MapEntry(:key, :value) in card.entries)
              if (cardKeys.contains(key) && value.isNotEmpty) key: value,
          },
        if (validUntil case final until?)
          'validUntil': until.millisecondsSinceEpoch,
      };

  @override
  bool operator ==(Object other) =>
      other is ZtPickAnswer &&
      other.text == text &&
      other.item == item &&
      mapEquals(other.card, card) &&
      other.validUntil == validUntil;

  @override
  int get hashCode => Object.hash(
      text,
      item,
      Object.hashAllUnordered(card.entries.map((e) => (e.key, e.value))),
      validUntil);

  @override
  String toString() => 'ZtPickAnswer(${text.length} characters'
      '${item == null ? '' : ', item ${item!.id}'})';
}
