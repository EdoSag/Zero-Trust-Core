import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'pick_request.dart';

/// The way between this app's pick screen and the Zero-Trust app that
/// asked (ZT Keyboard, ZT Browser, ZT Time). Use [instance].
///
/// The Android side checked who asks when the screen was created
/// (`ZtKeyboardPick.onCreate` in the app's MainActivity): only another app
/// signed with this app's key gets a [request]; anyone else was answered
/// "nothing" and the screen closed before the app showed anything.
abstract class ZtKeyboardPick {
  /// The one every app uses. Tests put a fake here
  /// (`FakeZtKeyboardPick` from `package:zt_keyboard_pick/testing.dart`).
  static ZtKeyboardPick instance = MethodChannelZtKeyboardPick();

  /// What the asking app wants, or null when this screen was opened any
  /// other way. The same request is given until [answer] closes the
  /// screen, so it survives a rebuild or the unlock screen in between.
  Future<ZtPickRequest?> request();

  /// Hands [answer] back and closes this screen; null answers "nothing".
  /// Only the screen the asker opened is answered, once.
  Future<void> answer(ZtPickAnswer? answer);
}

/// [ZtKeyboardPick] over the plugin's Android code.
class MethodChannelZtKeyboardPick extends ZtKeyboardPick {
  MethodChannelZtKeyboardPick({@visibleForTesting MethodChannel? channel})
      : _channel =
            channel ?? const MethodChannel('dev.sagron.zt_keyboard_pick');

  final MethodChannel _channel;

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<ZtPickRequest?> request() async {
    if (!_android) return null;
    try {
      return ZtPickRequest.fromChannel(
        await _channel.invokeMethod<Object?>('request'),
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> answer(ZtPickAnswer? answer) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<bool>(
        'answer',
        answer?.toChannel() ?? const <String, Object?>{'text': null},
      );
    } on PlatformException {
      // Nothing to answer.
    } on MissingPluginException {
      // Not running in the Android app.
    }
  }
}

bool _taking = false;

/// Takes a pick, once the app is unlocked: when this screen was opened for
/// one, pushes the page [page] builds for the request (usually a
/// `ZtPickPage` with the app's own items) and answers with what it pops,
/// or "nothing" when the user goes back. Returns whether there was a pick.
///
/// One at a time: a second call while a pick is open returns false at
/// once, so calling it again on a rebuild or after the unlock screen is
/// safe.
Future<bool> ztTakeKeyboardPick(
  BuildContext context,
  Widget Function(ZtPickRequest request) page, {
  ZtKeyboardPick? pick,
}) async {
  if (_taking) return false;
  _taking = true;
  try {
    final picks = pick ?? ZtKeyboardPick.instance;
    final request = await picks.request();
    if (request == null || !context.mounted) return false;
    final answer = await Navigator.of(context).push<ZtPickAnswer>(
      MaterialPageRoute(builder: (_) => page(request)),
    );
    await picks.answer(answer);
    return true;
  } finally {
    _taking = false;
  }
}
