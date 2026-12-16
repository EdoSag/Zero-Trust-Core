import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/zt_app_config.dart';
import '../config/zt_preferences.dart';
import '../core_providers.dart';
import '../vault/vault_controller.dart';

/// How a Zero-Trust app is protected on this phone, as it last told the
/// other ZT apps: how soon it locks, fingerprint unlock, whether
/// screenshots are allowed. Nothing about the person's data.
///
/// Each app publishes it on Android when it unlocks, locks or a lock
/// setting changes; ZT Privacy reads it with [ZtAppStatusChannel.read]. An
/// app answers only apps signed with the same key.
@immutable
class ZtAppStatus {
  const ZtAppStatus({
    this.autoLock,
    this.stayUnlocked = false,
    this.biometric = false,
    this.local = false,
    this.screenshotsAllowed,
    this.version,
    this.publishedAt,
  });

  /// How soon the app locks after it leaves the screen; [Duration.zero] at
  /// once, null when the person chose that it never locks on its own.
  final Duration? autoLock;

  /// "Never, even after closing the app": opening it needs no unlock.
  final bool stayUnlocked;

  /// Fingerprint or face unlock is on.
  final bool biometric;

  /// The app is used without an account (data on this phone only).
  final bool local;

  /// Screenshots, recordings and the recent-apps preview may show the
  /// app. Null when the app did not say.
  final bool? screenshotsAllowed;

  /// The app's version, "1.2.0".
  final String? version;

  /// When the app last told. Null when it never has (installed, updated,
  /// not opened since).
  final DateTime? publishedAt;

  /// The app tells nothing yet: it has the hook but was not opened since.
  bool get published => publishedAt != null;

  /// What is kept for the hook, as text.
  Map<String, String> toValues() => {
        'auto_lock': autoLock == null ? 'never' : '${autoLock!.inSeconds}',
        'stay_unlocked': '$stayUnlocked',
        'biometric': '$biometric',
        'local': '$local',
        if (version != null) 'version': version!,
        if (publishedAt != null)
          'published_at': publishedAt!.toUtc().toIso8601String(),
      };

  /// Reads what another app's hook answered. Unknown or broken values are
  /// left out, never guessed.
  factory ZtAppStatus.fromValues(Map<String, String> values) {
    bool flag(String key) => values[key] == 'true';
    final lock = values['auto_lock'];
    final seconds = lock == null ? null : int.tryParse(lock);
    final allowed = values['screenshots_allowed'];
    return ZtAppStatus(
      autoLock: seconds == null ? null : Duration(seconds: seconds),
      stayUnlocked: flag('stay_unlocked'),
      biometric: flag('biometric'),
      local: flag('local'),
      screenshotsAllowed: allowed == null ? null : allowed == 'true',
      version: values['version'],
      publishedAt: DateTime.tryParse(values['published_at'] ?? ''),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ZtAppStatus &&
      other.autoLock == autoLock &&
      other.stayUnlocked == stayUnlocked &&
      other.biometric == biometric &&
      other.local == local &&
      other.screenshotsAllowed == screenshotsAllowed &&
      other.version == version &&
      other.publishedAt == publishedAt;

  @override
  int get hashCode => Object.hash(autoLock, stayUnlocked, biometric, local,
      screenshotsAllowed, version, publishedAt);
}

/// What asking another app gave.
enum ZtAppStatusState {
  /// It answered: see [ZtAppStatusAnswer.status].
  ok,

  /// It isn't installed.
  missing,

  /// It is installed but too old to answer: an update adds the hook.
  noHook,

  /// It is signed with another key (a test build), so it won't answer.
  otherSigner,

  /// It has the hook but gave nothing.
  noAnswer,

  /// Not on Android: there is no such hook.
  unsupported,
}

@immutable
class ZtAppStatusAnswer {
  const ZtAppStatusAnswer(this.state, [this.status]);

  final ZtAppStatusState state;
  final ZtAppStatus? status;
}

/// Publishes this app's [ZtAppStatus] and reads another app's.
class ZtAppStatusChannel {
  const ZtAppStatusChannel();

  static const _channel = MethodChannel('bz.zerotrust.core/status');

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> publish(ZtAppStatus status) async {
    if (!supported) return;
    try {
      await _channel
          .invokeMethod<void>('publish', {'values': status.toValues()});
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  Future<ZtAppStatusAnswer> read(String package) async {
    if (!supported) {
      return const ZtAppStatusAnswer(ZtAppStatusState.unsupported);
    }
    final Map<Object?, Object?>? answer;
    try {
      answer = await _channel
          .invokeMapMethod<Object?, Object?>('read', {'package': package});
    } on MissingPluginException {
      return const ZtAppStatusAnswer(ZtAppStatusState.unsupported);
    } on PlatformException {
      return const ZtAppStatusAnswer(ZtAppStatusState.noAnswer);
    }
    return answerFrom(answer);
  }

  /// What the Android side sent back, read without trusting its shape.
  @visibleForTesting
  static ZtAppStatusAnswer answerFrom(Map<Object?, Object?>? answer) {
    switch (answer?['state']) {
      case 'ok':
        final raw = answer?['values'];
        final values = <String, String>{
          if (raw is Map)
            for (final e in raw.entries)
              if (e.key is String && e.value is String)
                e.key as String: e.value as String,
        };
        return ZtAppStatusAnswer(
            ZtAppStatusState.ok, ZtAppStatus.fromValues(values));
      case 'missing':
        return const ZtAppStatusAnswer(ZtAppStatusState.missing);
      case 'no_hook':
        return const ZtAppStatusAnswer(ZtAppStatusState.noHook);
      case 'other_signer':
        return const ZtAppStatusAnswer(ZtAppStatusState.otherSigner);
      default:
        return const ZtAppStatusAnswer(ZtAppStatusState.noAnswer);
    }
  }
}

/// Tests override it with a fake.
final ztAppStatusChannelProvider =
    Provider<ZtAppStatusChannel>((ref) => const ZtAppStatusChannel());

/// This app's status now, from its settings. Each part that can't be read
/// is left at its safest-sounding default only where the app itself would
/// behave that way.
Future<ZtAppStatus> ztCurrentStatus(Ref ref, {DateTime? now}) async {
  // The mode the vault last opened in, also while it is locked again.
  final local = ref.read(vaultControllerProvider.notifier).localMode ?? false;
  var biometric = false;
  if (!local) {
    try {
      biometric = await ref.read(accountServiceProvider).biometricsEnabled();
    } on Object {
      biometric = false;
    }
  }
  return ZtAppStatus(
    autoLock: ref.read(ztAutoLockProvider),
    stayUnlocked: !local && ref.read(ztStayUnlockedProvider),
    biometric: biometric,
    local: local,
    version: await _version(),
    publishedAt: (now ?? DateTime.now()).toUtc(),
  );
}

/// Tells the other ZT apps how this app is protected now.
class ZtStatusPublisher {
  ZtStatusPublisher(this._ref);

  final Ref _ref;

  /// Never fails; does nothing off Android.
  Future<void> publish() async {
    if (!ZtAppStatusChannel.supported) return;
    try {
      final status = await ztCurrentStatus(_ref);
      if (!_ref.mounted) return;
      await _ref.read(ztAppStatusChannelProvider).publish(status);
    } on Object {
      return;
    }
  }
}

/// The vault publishes on unlock, lock and a lock setting change; a
/// settings screen that turns fingerprint unlock on or off calls it too.
final ztStatusPublisherProvider =
    Provider<ZtStatusPublisher>(ZtStatusPublisher.new);

Future<String?> _version() async {
  try {
    return (await PackageInfo.fromPlatform()).version;
  } on Object {
    return null;
  }
}

/// What a ZT app tells the account server it is when it signs in, so the
/// ZT account page in ZT Privacy can name it in the list of sign-ins: the
/// launcher name, version and system ("ZT Notes/1.2.0 (android)"), nothing
/// about the phone itself.
String ztSignInName(ZtAppConfig config, String? version,
    {TargetPlatform? platform}) {
  final name = config.displayName.trim().startsWith('Zero-Trust ')
      ? 'ZT ${config.displayName.trim().substring('Zero-Trust '.length)}'
      : config.displayName.trim();
  final system = kIsWeb ? 'web' : (platform ?? defaultTargetPlatform).name;
  return '$name/${version ?? '0'} ($system)';
}

/// Puts [ztSignInName] on the app's account server requests, unless the
/// app already named itself. Safe before or without Supabase.
Future<void> ztNameSignIns(ZtAppConfig config) async {
  final SupabaseClient client;
  try {
    client = Supabase.instance.client;
  } on Object {
    return;
  }
  final current = client.auth.headers['User-Agent'];
  if (current != null && current.startsWith('ZT ')) return;
  final name = ztSignInName(config, await _version());
  for (final headers in [
    client.auth.headers,
    client.rest.headers,
    client.functions.headers,
    client.storage.headers,
  ]) {
    try {
      headers['User-Agent'] = name;
    } on UnsupportedError {
      continue;
    }
  }
}
