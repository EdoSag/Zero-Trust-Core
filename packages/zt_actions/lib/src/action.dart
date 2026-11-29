import 'dart:convert';

/// How ZT Assist carries out an action.
enum ZtActionRoute {
  /// A standard Android request (set an alarm, dial a number). The app that
  /// answers it needs no code from this package.
  android,

  /// Handed to the app that owns the data with `ZtActions.run`. The app
  /// shows its own filled preview and saves after the user's tap.
  handOver,

  /// A question ZT Assist answers itself from its read-only copy of the
  /// app's data, once the user has allowed it for that app. Nothing is
  /// changed.
  read,
}

/// What kind of value a field holds, and so how it is checked.
enum ZtFieldType {
  /// Plain text, trimmed, at most [ZtActionField.maxTextLength] letters.
  text,

  /// A day, `YYYY-MM-DD`.
  date,

  /// A time of day, `HH:MM` on a 24-hour clock.
  time,

  /// A length in whole minutes, 1 to 10,080 (one week).
  minutes,

  /// A length in whole seconds, 1 to 86,400 (one day).
  seconds,

  /// A number such as a weight. Finite.
  number,

  /// True or false.
  yesNo,

  /// A person's name as the user said it. The app that owns the contacts
  /// finds the person; ZT Assist never guesses a number from it.
  contact,

  /// A phone number: digits, with an optional leading `+`, 3 to 20 digits.
  phoneNumber,

  /// A Zero-Trust app's id, such as `notes`.
  app,
}

/// One detail of an action, such as a task's title.
class ZtActionField {
  const ZtActionField(this.name, this.type, {this.required = false});

  /// The longest text a field takes. A title or a line of a note; a longer
  /// one is a sign the model went wrong.
  static const int maxTextLength = 2000;

  final String name;
  final ZtFieldType type;
  final bool required;
}

/// Words in the two languages of the suite.
class ZtActionWords {
  const ZtActionWords(this.en, this.he);

  final String en;
  final String he;

  /// The words for [languageCode]; anything but Hebrew gets English.
  String of(String languageCode) => languageCode == 'he' ? he : en;
}

/// An action ZT Assist knows, and the contract for its details.
class ZtActionSpec {
  const ZtActionSpec({
    required this.id,
    required this.appId,
    required this.route,
    required this.label,
    required this.hint,
    this.fields = const [],
    this.whileLocked = false,
  });

  /// `<app>.<verb>`, such as `tasks.add`. Never renamed: older apps know
  /// actions by this id.
  final String id;

  /// The Zero-Trust app that owns the data or answers the request.
  final String appId;
  final ZtActionRoute route;

  /// What the action card calls it, such as "Add task".
  final ZtActionWords label;

  /// One English line that tells the model when to pick it.
  final String hint;
  final List<ZtActionField> fields;

  /// Whether ZT Assist may carry it out while the phone is locked: only
  /// actions that show and change no personal data, like a timer.
  final bool whileLocked;

  /// The app's Android package.
  String get androidPackage => ztActionPackage(appId);

  ZtActionField? field(String name) {
    for (final field in fields) {
      if (field.name == name) return field;
    }
    return null;
  }

  /// Checks [values] against [fields]. Unknown names are dropped, text is
  /// trimmed and numbers are made whole where the field asks for it, so an
  /// app works with what [ZtActionCheck.values] holds and nothing else.
  ZtActionCheck check(Map<String, Object?> values) {
    final kept = <String, Object>{};
    final problems = <String>[];
    for (final field in fields) {
      final raw = values[field.name];
      final value = _clean(field.type, raw);
      if (value == null) {
        if (raw != null && !(raw is String && raw.trim().isEmpty)) {
          problems.add('${field.name}: not a ${field.type.name}');
        } else if (field.required) {
          problems.add('${field.name}: missing');
        }
        continue;
      }
      kept[field.name] = value;
    }
    return ZtActionCheck(kept, problems);
  }
}

/// The outcome of [ZtActionSpec.check].
class ZtActionCheck {
  const ZtActionCheck(this.values, this.problems);

  /// The checked details, ready to use.
  final Map<String, Object> values;

  /// Why a detail was left out, in English, for a log. Empty when all is
  /// well.
  final List<String> problems;

  bool get ok => problems.isEmpty;
}

/// `dev.sagron.zerotrust<app>`: every Zero-Trust app is named this way.
String ztActionPackage(String appId) => 'dev.sagron.zerotrust$appId';

final RegExp _date = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');
final RegExp _time = RegExp(r'^(\d{1,2}):(\d{2})$');
final RegExp _phone = RegExp(r'^\+?\d{3,20}$');
final RegExp _appId = RegExp(r'^[a-z]{2,20}$');

Object? _clean(ZtFieldType type, Object? raw) {
  if (raw == null) return null;
  switch (type) {
    case ZtFieldType.text:
    case ZtFieldType.contact:
      if (raw is! String) return null;
      final text = raw.trim();
      if (text.isEmpty || text.length > ZtActionField.maxTextLength) {
        return null;
      }
      return text;
    case ZtFieldType.date:
      if (raw is! String) return null;
      final match = _date.firstMatch(raw.trim());
      if (match == null) return null;
      final year = int.parse(match[1]!);
      final month = int.parse(match[2]!);
      final day = int.parse(match[3]!);
      final date = DateTime.utc(year, month, day);
      // 2026-02-30 would quietly become March 2nd.
      if (date.month != month || date.day != day) return null;
      return match[0];
    case ZtFieldType.time:
      if (raw is! String) return null;
      final match = _time.firstMatch(raw.trim());
      if (match == null) return null;
      final hour = int.parse(match[1]!);
      final minute = int.parse(match[2]!);
      if (hour > 23 || minute > 59) return null;
      return '${hour.toString().padLeft(2, '0')}:${match[2]}';
    case ZtFieldType.minutes:
      return _whole(raw, 1, 7 * 24 * 60);
    case ZtFieldType.seconds:
      return _whole(raw, 1, 24 * 60 * 60);
    case ZtFieldType.number:
      final number = raw is num ? raw : num.tryParse('$raw'.trim());
      if (number == null || !number.isFinite) return null;
      return number;
    case ZtFieldType.yesNo:
      if (raw is bool) return raw;
      if (raw == 'true') return true;
      if (raw == 'false') return false;
      return null;
    case ZtFieldType.phoneNumber:
      if (raw is! String) return null;
      final number = raw.replaceAll(RegExp(r'[\s\-().]'), '');
      return _phone.hasMatch(number) ? number : null;
    case ZtFieldType.app:
      if (raw is! String) return null;
      final id = raw.trim().toLowerCase();
      return _appId.hasMatch(id) ? id : null;
  }
}

int? _whole(Object raw, int min, int max) {
  final number = raw is num ? raw : num.tryParse('$raw'.trim());
  if (number == null || !number.isFinite) return null;
  final whole = number.round();
  if (whole != number || whole < min || whole > max) return null;
  return whole;
}

/// One action ZT Assist hands to an app.
class ZtActionCall {
  const ZtActionCall({
    required this.id,
    required this.action,
    this.values = const {},
    this.protocol = ZtActionContract.protocol,
  });

  /// ZT Assist's name for this hand-over, so an answer can be matched.
  final String id;

  /// A [ZtActionSpec.id].
  final String action;

  /// The details, already checked by ZT Assist. The app checks them again
  /// with [ZtActionSpec.check] before it shows them.
  final Map<String, Object?> values;

  /// The contract version ZT Assist spoke.
  final int protocol;

  String encode() => jsonEncode({
        'v': protocol,
        'id': id,
        'action': action,
        'values': values,
      });

  /// Null when [text] is not a call.
  static ZtActionCall? decode(String? text) {
    if (text == null || text.length > ZtActionContract.maxMessageLength) {
      return null;
    }
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, Object?>) return null;
      final version = json['v'];
      final id = json['id'];
      final action = json['action'];
      final values = json['values'];
      if (version is! int || id is! String || action is! String) return null;
      if (values != null && values is! Map<String, Object?>) return null;
      return ZtActionCall(
        id: id,
        action: action,
        values: values == null ? const {} : values as Map<String, Object?>,
        protocol: version,
      );
    } on FormatException {
      return null;
    }
  }
}

/// How a hand-over ended.
enum ZtActionStatus {
  /// The app saved it.
  done,

  /// The user closed the preview, or the app was left without an answer.
  cancelled,

  /// The app does not know this action or this contract version: the user
  /// updates the app.
  needsUpdate,

  /// The details did not pass the app's checks, or the thing named (a
  /// list, a medicine) was not found. [ZtActionResult.message] says what.
  rejected,

  /// The app could not be reached, or something else went wrong.
  failed,
}

/// An app's answer to a [ZtActionCall].
class ZtActionResult {
  const ZtActionResult(this.status, {this.message, this.itemId});

  final ZtActionStatus status;

  /// A short line for the user, in the app's language, such as
  /// "Added to Shopping".
  final String? message;

  /// The id of what was saved, so a later version can offer Undo.
  final String? itemId;

  String encode() => jsonEncode({
        'status': status.name,
        if (message != null) 'message': message,
        if (itemId != null) 'itemId': itemId,
      });

  /// A missing or unreadable answer counts as [ZtActionStatus.cancelled].
  static ZtActionResult decode(String? text) {
    if (text == null || text.length > ZtActionContract.maxMessageLength) {
      return const ZtActionResult(ZtActionStatus.cancelled);
    }
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, Object?>) {
        return const ZtActionResult(ZtActionStatus.cancelled);
      }
      final status = ZtActionStatus.values
          .where((value) => value.name == json['status'])
          .firstOrNull;
      final message = json['message'];
      final itemId = json['itemId'];
      return ZtActionResult(
        status ?? ZtActionStatus.cancelled,
        message: message is String ? message : null,
        itemId: itemId is String ? itemId : null,
      );
    } on FormatException {
      return const ZtActionResult(ZtActionStatus.cancelled);
    }
  }
}

/// A Zero-Trust app on this phone that takes actions.
class ZtActionApp {
  const ZtActionApp({
    required this.appId,
    required this.actions,
    required this.protocol,
  });

  final String appId;

  /// The [ZtActionSpec.id]s it says it takes.
  final Set<String> actions;

  /// The newest contract version it speaks.
  final int protocol;
}

/// Constants shared with the plugin's Android code and every app.
abstract final class ZtActionContract {
  /// Raised when a call or an answer changes shape. An app that speaks an
  /// older one answers [ZtActionStatus.needsUpdate].
  static const int protocol = 1;

  /// The Android request an app answers to take actions.
  static const String intentAction = 'bz.zerotrust.action.RUN';

  /// The longest call or answer, in UTF-16 units. A few titles and lines
  /// of text; far below what Android lets one request carry.
  static const int maxMessageLength = 50000;
}
