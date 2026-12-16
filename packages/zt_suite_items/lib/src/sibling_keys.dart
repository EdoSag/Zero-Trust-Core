import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

/// The keys of the sibling apps an app reads, by app id, for the unlocked
/// account. Derived from the account key at unlock ([deriveFrom], called
/// where the app unlocks its own vault) and zeroed when the vault locks.
///
/// ```dart
/// final contactsKeyProvider =
///     NotifierProvider<ZtSiblingKeys, Map<String, Uint8List>>(
///         () => ZtSiblingKeys({'contacts'}));
/// ```
///
/// A derive that finishes after the vault locked is dropped, so a slow
/// unlock never leaves keys behind a lock.
class ZtSiblingKeys extends Notifier<Map<String, Uint8List>> {
  ZtSiblingKeys(Set<String> appIds) : appIds = Set.unmodifiable(appIds);

  /// The apps whose keys are derived: each one's key label and
  /// `vault_items.app` value.
  final Set<String> appIds;

  int _generation = 0;

  // The same keys as [state], for zeroing on dispose (when [state] can't be
  // read).
  Map<String, Uint8List> _keys = const {};

  @override
  Map<String, Uint8List> build() {
    ref.listen(vaultControllerProvider, (_, VaultState next) {
      if (next is VaultLocked) clear();
    });
    ref.onDispose(() {
      _generation++;
      _zero(_keys);
      _keys = const {};
    });
    return _keys;
  }

  /// Derives each app's key from [dek]. Doesn't take ownership of [dek].
  Future<void> deriveFrom(Uint8List dek) async {
    final mine = ++_generation;
    final keys = <String, Uint8List>{
      for (final appId in appIds) appId: await KeyHierarchy.appKey(dek, appId),
    };
    if (mine != _generation) {
      _zero(keys);
      return;
    }
    _zero(_keys);
    state = _keys = Map.unmodifiable(keys);
  }

  /// Zeroes and drops every key (the vault locked or the account signed
  /// out).
  void clear() {
    _generation++;
    _zero(_keys);
    state = _keys = const {};
  }

  static void _zero(Map<String, Uint8List> keys) {
    for (final key in keys.values) {
      key.fillRange(0, key.length, 0);
    }
  }
}
