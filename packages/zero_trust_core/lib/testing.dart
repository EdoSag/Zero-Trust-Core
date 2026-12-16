/// Fakes for an app's own tests: the account server
/// ([FakeAccountBackend], [FakeAccountBackendWithEvents]) and the
/// `vault_items` table ([FakeSyncBackend]), in memory. The same ones the
/// core's tests use. Import only from `test/`:
///
/// ```dart
/// import 'package:zero_trust_core/testing.dart';
///
/// final container = ProviderContainer(overrides: [
///   accountServiceProvider.overrideWithValue(
///       AccountService(FakeAccountBackend(), params: fastKdf)),
///   ztSyncBackendProvider.overrideWithValue(FakeSyncBackend()),
/// ]);
/// ```
library;

export 'src/testing/fake_account_backend.dart';
export 'src/testing/fake_sync_backend.dart';
