import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/zt_language.dart';
import '../../vault/vault_controller.dart';
import '../auth/zt_sign_in_handoff_ui.dart';
import '../theme/zt_theme.dart';

/// The frame every Zero-Trust app draws itself in: the suite's theme
/// (accent, dynamic colour, dark mode), the language picked in Settings,
/// the sign-in hand-off between the suite's apps, and auto-lock's touch
/// listener.
///
/// It replaces the `ZtThemeBuilder` → `MaterialApp` block each app's
/// `main.dart` carries:
///
/// ```dart
/// ZtAppFrame(
///   title: 'ZT Files',
///   localizationsDelegates: const [AppL10n.delegate],
///   home: const AppGate(),
/// )
/// ```
///
/// An app with no account (ZT Weather, ZT Doctor) turns [signInHandoff]
/// and [autoLock] off.
class ZtAppFrame extends ConsumerWidget {
  const ZtAppFrame({
    super.key,
    required this.title,
    required this.home,
    this.localizationsDelegates = const [],
    this.signInHandoff = true,
    this.autoLock = true,
    this.builder,
    this.navigatorKey,
    this.debugShowCheckedModeBanner = true,
  });

  /// The label in the phone's task switcher, such as `ZT Files`. The store
  /// name stays "Zero-Trust Files".
  final String title;

  /// The first screen, usually the app's account gate.
  final Widget home;

  /// The app's own strings. They go in front of the suite's
  /// ([ZtLanguages.delegates]), which the frame always adds.
  final List<LocalizationsDelegate<Object>> localizationsDelegates;

  /// Wraps [home] in [ZtSignInHandoffScope], so a sign-in in another of
  /// the suite's apps on this phone is offered here. Off for an app with no
  /// account.
  final bool signInHandoff;

  /// Counts any touch, on any screen, as activity for auto-lock. Off for an
  /// app with no vault.
  final bool autoLock;

  /// Wraps every route, inside the auto-lock listener, for an app that
  /// keeps something in step above its screens (strings for a native
  /// screen, a home screen widget's text).
  final TransitionBuilder? builder;

  /// For an app that pushes a screen from outside the widget tree (ZT
  /// Camera's private vault on resume).
  final GlobalKey<NavigatorState>? navigatorKey;

  /// Flutter's "debug" ribbon in debug builds. Release builds never show
  /// it.
  final bool debugShowCheckedModeBanner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ZtThemeBuilder(
      builder: (context, theme, darkTheme, mode) => MaterialApp(
        title: title,
        navigatorKey: navigatorKey,
        debugShowCheckedModeBanner: debugShowCheckedModeBanner,
        theme: theme,
        darkTheme: darkTheme,
        themeMode: mode,
        // English (default) or Hebrew, from Settings → Appearance → Language.
        locale: ref.watch(ztLanguageProvider),
        supportedLocales: ZtLanguages.supported,
        localizationsDelegates: [
          ...localizationsDelegates,
          ...ZtLanguages.delegates,
        ],
        home: signInHandoff ? ZtSignInHandoffScope(child: home) : home,
        builder: autoLock || builder != null
            ? (context, child) {
                final inner = builder?.call(context, child) ?? child!;
                if (!autoLock) return inner;
                // Any touch on any screen counts as activity for auto-lock,
                // also on a part of the screen that nothing draws on.
                return Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: (_) =>
                      ref.read(vaultControllerProvider.notifier).touch(),
                  child: inner,
                );
              }
            : null,
      ),
    );
  }
}
