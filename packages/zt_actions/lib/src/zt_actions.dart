import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'action.dart';

/// The way between ZT Assist and the apps that take actions. Use
/// [instance].
///
/// In an app that takes actions: call [incoming] once the user has
/// unlocked. When it gives a call, show the app's own filled preview, save
/// on the user's tap, then [answer]. The screen closes and the user is back
/// in ZT Assist.
///
/// In ZT Assist: [apps] says who takes what, [run] hands a call over.
abstract class ZtActions {
  /// The one every app uses. Tests put a fake here.
  static ZtActions instance = MethodChannelZtActions();

  /// ZT Assist's Android package: the only app whose calls are taken.
  static const String assistPackage = 'dev.sagron.zerotrustassist';

  /// The call ZT Assist handed to this screen, or null when the screen was
  /// opened any other way. Only calls from ZT Assist, signed with the same
  /// key as this app, ever arrive; anything else claiming to be one closes
  /// the screen before the app sees it.
  ///
  /// The same call is given until [answer] closes the screen, so it
  /// survives a rebuild or the unlock screen in between.
  Future<ZtActionCall?> incoming();

  /// Sends [result] back to ZT Assist and closes this screen.
  Future<void> answer(ZtActionResult result);

  /// The Zero-Trust apps on this phone that take actions, signed with the
  /// same key as this app.
  Future<List<ZtActionApp>> apps();

  /// Hands [call] to the app with [appId] and waits for its answer, which
  /// comes once the user has saved or closed the app's preview. One at a
  /// time.
  Future<ZtActionResult> run(String appId, ZtActionCall call);
}

/// [ZtActions] over the plugin's Android code.
class MethodChannelZtActions extends ZtActions {
  MethodChannelZtActions({@visibleForTesting MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('dev.sagron.zt_actions');

  final MethodChannel _channel;

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<ZtActionCall?> incoming() async {
    if (!_android) return null;
    try {
      return ZtActionCall.decode(
        await _channel.invokeMethod<String>('incoming'),
      );
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> answer(ZtActionResult result) async {
    if (!_android) return;
    await _channel.invokeMethod<void>('answer', result.encode());
  }

  @override
  Future<List<ZtActionApp>> apps() async {
    if (!_android) return const [];
    try {
      final found = await _channel.invokeListMethod<Object?>('apps') ?? [];
      return [
        for (final entry in found.whereType<Map<Object?, Object?>>())
          if (_app(entry) case final app?) app,
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  static ZtActionApp? _app(Map<Object?, Object?> entry) {
    final package = entry['package'];
    final actions = entry['actions'];
    if (package is! String || !package.startsWith(_prefix)) return null;
    return ZtActionApp(
      appId: package.substring(_prefix.length),
      actions: {
        if (actions is String)
          for (final id in actions.split(','))
            if (id.trim().isNotEmpty) id.trim(),
      },
      protocol: entry['protocol'] as int? ?? 1,
    );
  }

  static final String _prefix = ztActionPackage('');

  @override
  Future<ZtActionResult> run(String appId, ZtActionCall call) async {
    if (!_android) return const ZtActionResult(ZtActionStatus.failed);
    try {
      final answer = await _channel.invokeMethod<String>('run', {
        'package': ztActionPackage(appId),
        'call': call.encode(),
      });
      return ZtActionResult.decode(answer);
    } on PlatformException {
      // Not installed, signed by someone else, or another hand-over is
      // still open.
      return const ZtActionResult(ZtActionStatus.failed);
    } on MissingPluginException {
      return const ZtActionResult(ZtActionStatus.failed);
    }
  }
}
