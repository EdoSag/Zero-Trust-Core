import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'zt_notification.dart';

/// What started a background run.
enum ZtBackgroundKind { job, alarm }

/// One background run, from [ZtBackground.run].
@immutable
class ZtBackgroundRun {
  const ZtBackgroundRun({
    required this.kind,
    required this.name,
    required this.at,
    required this.firedAt,
    this.payload = '',
  });

  factory ZtBackgroundRun.fromMap(Map<Object?, Object?> m) {
    DateTime time(Object? v) =>
        DateTime.fromMillisecondsSinceEpoch((v as num?)?.toInt() ?? 0);
    return ZtBackgroundRun(
      kind:
          m['kind'] == 'alarm' ? ZtBackgroundKind.alarm : ZtBackgroundKind.job,
      name: m['name'] as String? ?? '',
      at: time(m['at']),
      firedAt: time(m['firedAt']),
      payload: m['payload'] as String? ?? '',
    );
  }

  final ZtBackgroundKind kind;

  /// The job's name, or the alarm's id.
  final String name;

  /// For an alarm: when it was set for, and when it fired. For a job: when
  /// it started (both).
  final DateTime at;
  final DateTime firedAt;
  final String payload;
}

/// The Dart side of a background run ([ZtJobs], [ZtAlarmAction.runDart]):
/// the app's entrypoint runs in an engine of its own, with no screen.
///
/// ```dart
/// @pragma('vm:entry-point')
/// Future<void> newMailCheck() async {
///   WidgetsFlutterBinding.ensureInitialized();
///   DartPluginRegistrant.ensureInitialized();
///   final bg = ZtBackground.instance;
///   var retry = false;
///   try {
///     final run = await bg.run();
///     ...
///     await bg.notify(ZtNotification(channelId: 'new_mail', ...));
///   } on Object {
///     retry = true;
///   } finally {
///     await bg.finish(retry: retry);
///   }
/// }
/// ```
///
/// Replaces the `zt_mail/notify` and `zt_privacy/daily` channels of ZT Mail
/// and Privacy. An app whose background code needs Android channels of its
/// own sets them up with `ZtBackgroundEngine.setSetup` in its Application.
class ZtBackground {
  ZtBackground._();

  static final ZtBackground instance = ZtBackground._();

  static const _channel = MethodChannel('bz.zerotrust.core/background');

  /// What this run is. Null outside a background run.
  Future<ZtBackgroundRun?> run() async {
    if (kIsWeb) return null;
    try {
      final m = await _channel.invokeMapMethod<Object?, Object?>('run');
      return m == null ? null : ZtBackgroundRun.fromMap(m);
    } on MissingPluginException {
      return null;
    }
  }

  /// Posts [notification]. False when the app may not post (Android 13's
  /// permission, or switched off) or outside a background run.
  Future<bool> notify(ZtNotification notification) async {
    notification.check();
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>(
              'notify', notification.toMap()) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Whether the app may post notifications.
  Future<bool> notificationsAllowed() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('notificationsAllowed') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Ends the run (its engine is closed). With [retry] Android runs it
  /// again after the job's back-off. Call it once, last.
  Future<void> finish({bool retry = false}) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('finish', {'retry': retry});
    } on MissingPluginException {
      // Not a background run.
    }
  }
}
