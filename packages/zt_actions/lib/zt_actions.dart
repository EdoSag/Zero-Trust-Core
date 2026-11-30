/// Lets ZT Assist hand an action, such as "add a task to Shopping" or "log
/// a dose", to the Zero-Trust app that owns the data, and lets the app
/// answer.
///
/// The app checks the details again, shows its own filled preview and saves
/// only after the user's tap; ZT Assist never writes another app's data.
/// [ZtActionCatalog] is the shared list of actions.
///
/// In an app:
///
/// ```dart
/// final call = await ZtActions.instance.incoming();
/// if (call != null) {
///   final spec = ZtActionCatalog.byId(call.action);
///   final check = spec?.check(call.values);
///   if (spec == null || call.protocol > ZtActionContract.protocol) {
///     await ZtActions.instance.answer(
///       const ZtActionResult(ZtActionStatus.needsUpdate),
///     );
///   } else {
///     // Show the filled preview with check!.values; on Save, save and
///     // answer ZtActionStatus.done.
///   }
/// }
/// ```
///
/// Tests use `FakeZtActions` from `package:zt_actions/testing.dart`.
library;

export 'src/action.dart';
export 'src/catalog.dart';
export 'src/zt_actions.dart';
