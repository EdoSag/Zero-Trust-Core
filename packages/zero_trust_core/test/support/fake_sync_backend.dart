import 'package:zero_trust_core/testing.dart' as testing;

/// The public [testing.FakeSyncBackend] on the server clock the core's
/// tests were written against.
class FakeSyncBackend extends testing.FakeSyncBackend {
  FakeSyncBackend() {
    serverNow = () => DateTime.utc(2026, 10, 11, 12);
  }
}
