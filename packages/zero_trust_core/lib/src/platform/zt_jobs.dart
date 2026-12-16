import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'zt_notification.dart';

/// The connection a job waits for.
enum ZtJobNetwork { none, connected, unmetered }

/// How long a job that asked to be tried again waits: the same delay each
/// time, or twice as long each time.
enum ZtJobBackoff { linear, exponential }

/// When a job with the same name is already waiting.
enum ZtExistingJob {
  /// Leave it as it is, so opening the app doesn't push a periodic check
  /// back (ZT Mail, Privacy).
  keep,

  /// Put this one in its place (ZT Mail's outbox, whenever it changes).
  replace,
}

/// What [ZtJobs.schedule] did.
enum ZtJobResult {
  scheduled,

  /// One with the name was waiting and [ZtExistingJob.keep] kept it.
  kept,

  /// No background jobs here (not Android).
  unavailable,
}

/// What must hold for a job to run.
@immutable
class ZtJobConstraints {
  const ZtJobConstraints({
    this.network = ZtJobNetwork.none,
    this.batteryNotLow = false,
    this.charging = false,
    this.idle = false,
  });

  final ZtJobNetwork network;

  /// Android 8 and later; ignored before.
  final bool batteryNotLow;
  final bool charging;

  /// The phone is idle (screen off a while). Android then allows no
  /// [ZtJob.backoff].
  final bool idle;
}

/// A background job, by the app's own [name]: Android runs the app's Dart
/// [entrypoint] (a top-level function in lib/main.dart marked
/// `@pragma('vm:entry-point')`) once or about every so often, when the
/// [constraints] hold, also while the app is closed or locked. The
/// entrypoint reads its run with [ZtBackground.run] and ends with
/// [ZtBackground.finish].
@immutable
class ZtJob {
  /// Runs about every [every] (15 minutes at the least). With [flex] (5
  /// minutes at the least), in the last [flex] of each period.
  const ZtJob.periodic({
    required this.name,
    required this.entrypoint,
    required Duration this.every,
    this.flex,
    this.constraints = const ZtJobConstraints(),
    this.backoff = ZtJobBackoff.exponential,
    this.backoffDelay = const Duration(seconds: 30),
    this.timeout = const Duration(minutes: 5),
    this.existing = ZtExistingJob.keep,
    this.payload = '',
  }) : delay = Duration.zero;

  /// Runs once, [delay] from now at the earliest.
  const ZtJob.once({
    required this.name,
    required this.entrypoint,
    this.delay = Duration.zero,
    this.constraints = const ZtJobConstraints(),
    this.backoff = ZtJobBackoff.exponential,
    this.backoffDelay = const Duration(seconds: 30),
    this.timeout = const Duration(minutes: 5),
    this.existing = ZtExistingJob.replace,
    this.payload = '',
  })  : every = null,
        flex = null;

  /// 1 to 100 letters, digits, `_`, `.` or `-`.
  final String name;
  final String entrypoint;

  /// Null for a job that runs once.
  final Duration? every;
  final Duration? flex;
  final Duration delay;
  final ZtJobConstraints constraints;

  /// When the entrypoint asks to be tried again (`finish(retry: true)`) or
  /// Android stopped it: [backoffDelay] (10 seconds to 5 hours), then
  /// [backoff].
  final ZtJobBackoff backoff;
  final Duration backoffDelay;

  /// A run is ended after this (1 second to 9 minutes) if it hasn't
  /// finished.
  final Duration timeout;
  final ZtExistingJob existing;

  /// Up to [ztMaxPayload] characters the run gets back.
  final String payload;

  bool get periodic => every != null;

  static final _name = RegExp(r'^[A-Za-z0-9_.-]{1,100}$');

  /// Throws [ArgumentError] where the Android side would refuse it.
  void check() {
    if (!_name.hasMatch(name)) {
      throw ArgumentError.value(name, 'name', '1 to 100 of A-Z a-z 0-9 _ . -');
    }
    ztCheckEntrypoint(entrypoint);
    final every = this.every;
    if (every != null) {
      if (every < const Duration(minutes: 15)) {
        throw ArgumentError.value(every, 'every', 'at least 15 minutes');
      }
      final flex = this.flex;
      if (flex != null && (flex < const Duration(minutes: 5) || flex > every)) {
        throw ArgumentError.value(flex, 'flex', '5 minutes up to every');
      }
    }
    if (delay.isNegative) {
      throw ArgumentError.value(delay, 'delay', 'is negative');
    }
    if (backoffDelay < const Duration(seconds: 10) ||
        backoffDelay > const Duration(hours: 5)) {
      throw ArgumentError.value(
          backoffDelay, 'backoffDelay', '10 seconds to 5 hours');
    }
    ztCheckTimeout(timeout);
    if (payload.length > ztMaxPayload) {
      throw ArgumentError.value(
          payload.length, 'payload', 'at most $ztMaxPayload characters');
    }
  }

  Map<String, Object?> toMap() => {
        'name': name,
        'entrypoint': entrypoint,
        'periodic': periodic,
        'intervalMs': every?.inMilliseconds ?? 0,
        'flexMs': flex?.inMilliseconds ?? 0,
        'delayMs': delay.inMilliseconds,
        'network': constraints.network.name,
        'batteryNotLow': constraints.batteryNotLow,
        'charging': constraints.charging,
        'idle': constraints.idle,
        'backoff': backoff.name,
        'backoffMs': backoffDelay.inMilliseconds,
        'timeoutMs': timeout.inMilliseconds,
        'existing': existing.name,
        'payload': payload,
      };
}

/// A job that is waiting, from [ZtJobs.list].
@immutable
class ZtScheduledJob {
  const ZtScheduledJob({
    required this.name,
    required this.entrypoint,
    this.every,
    this.survivesRestart = false,
  });

  factory ZtScheduledJob.fromMap(Map<Object?, Object?> m) {
    final interval = (m['intervalMs'] as num?)?.toInt() ?? 0;
    return ZtScheduledJob(
      name: m['name'] as String? ?? '',
      entrypoint: m['entrypoint'] as String? ?? '',
      every: m['periodic'] == true && interval > 0
          ? Duration(milliseconds: interval)
          : null,
      survivesRestart: m['survivesRestart'] == true,
    );
  }

  final String name;
  final String entrypoint;

  /// Null for a job that runs once.
  final Duration? every;

  /// Kept over a restart: the app declares `RECEIVE_BOOT_COMPLETED`.
  /// Otherwise the app schedules it again when it opens.
  final bool survivesRestart;
}

/// Background jobs on Android: what ZT Mail (new-mail check, outbox) and ZT
/// Privacy (daily check) each built on WorkManager, in one place, on
/// Android's own JobScheduler. Nothing runs in an app that schedules none.
///
/// ```dart
/// await ZtJobs.instance.schedule(const ZtJob.periodic(
///   name: 'new_mail_check', entrypoint: 'newMailCheck',
///   every: Duration(minutes: 15),
///   constraints: ZtJobConstraints(network: ZtJobNetwork.connected),
///   backoff: ZtJobBackoff.linear, backoffDelay: Duration(minutes: 15),
/// ));
/// ```
///
/// A job survives a restart only when the app declares
/// `RECEIVE_BOOT_COMPLETED` in its own manifest; otherwise schedule it
/// again when the app opens ([ZtExistingJob.keep] does no harm then).
class ZtJobs {
  ZtJobs._();

  static final ZtJobs instance = ZtJobs._();

  static const _channel = MethodChannel('bz.zerotrust.core/jobs');

  /// Schedules [job]. Throws [ArgumentError] for a job the Android side
  /// would refuse, and [PlatformException] when Android refuses it.
  Future<ZtJobResult> schedule(ZtJob job) async {
    job.check();
    if (kIsWeb) return ZtJobResult.unavailable;
    try {
      final answer =
          await _channel.invokeMethod<String>('schedule', job.toMap());
      return answer == 'kept' ? ZtJobResult.kept : ZtJobResult.scheduled;
    } on MissingPluginException {
      return ZtJobResult.unavailable;
    }
  }

  /// Cancels the job [name] (a run in progress is stopped). Whether one was
  /// waiting.
  Future<bool> cancel(String name) async {
    if (kIsWeb || name.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('cancel', {'name': name}) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Cancels every job of the app (signing out). How many were waiting.
  Future<int> cancelAll() async {
    if (kIsWeb) return 0;
    try {
      return await _channel.invokeMethod<int>('cancelAll') ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  /// The jobs waiting.
  Future<List<ZtScheduledJob>> list() async {
    if (kIsWeb) return const [];
    try {
      final list = await _channel.invokeListMethod<Object?>('list') ?? const [];
      return [
        for (final m in list)
          if (m is Map) ZtScheduledJob.fromMap(m),
      ];
    } on MissingPluginException {
      return const [];
    }
  }
}
