import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Invite links the app was opened with (`https://zerotrust.bz/join/...`,
/// such as a ZT Family circle or a ZT Fitness challenge).
///
/// On Android the core keeps them until the unlocked app takes them, so a
/// link opened while signed out or locked still works after unlocking. The
/// app still declares the links that open it, with the App Links intent
/// filter in its AndroidManifest.xml. Replaces the `zt_<app>/links` channel
/// and `IncomingLinks` that ZT Family, Fitness, Meds and Tasks each carry.
///
/// ```dart
/// final links = ZtJoinLinks.instance;
/// links.arrived.listen((_) => openWaitingInvites());
/// // Once unlocked, and on each `arrived`:
/// for (final link in await links.take()) { ... }
/// ```
class ZtJoinLinks {
  ZtJoinLinks._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'linksArrived') _arrived.add(null);
    });
  }

  static final ZtJoinLinks instance = ZtJoinLinks._();

  static const _channel = MethodChannel('bz.zerotrust.core/join_links');
  final _arrived = StreamController<void>.broadcast();

  /// Fires when a link arrives while the app runs; [take] it then.
  Stream<void> get arrived => _arrived.stream;

  /// The links waiting, oldest first. Each is returned once. Empty where
  /// the core keeps none (everything but Android).
  Future<List<String>> take() async {
    if (kIsWeb) return const [];
    try {
      final list = await _channel.invokeListMethod<String>('takePending');
      return list ?? const [];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Whether [link] is an invite link the core keeps: https, zerotrust.bz,
  /// under /join. The same check as the Android side.
  static bool isJoinLink(Uri link) =>
      link.scheme == 'https' &&
      link.host == 'zerotrust.bz' &&
      (link.path == '/join' || link.path.startsWith('/join/'));
}
