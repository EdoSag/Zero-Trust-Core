/// A stand-in for the way between ZT Assist and the apps, for tests.
///
/// ```dart
/// final actions = FakeZtActions(call: ZtActionCall(id: 'a', action: 'tasks.add',
///     values: {'title': 'Milk'}));
/// ZtActions.instance = actions;
/// ```
library;

import 'zt_actions.dart';

/// Answers from a script, with no phone and no other app.
class FakeZtActions extends ZtActions {
  FakeZtActions({
    this.call,
    this.installed = const [],
    ZtActionResult Function(String appId, ZtActionCall call)? result,
  }) : result = result ?? _done;

  static ZtActionResult _done(String appId, ZtActionCall call) =>
      const ZtActionResult(ZtActionStatus.done);

  /// What [incoming] gives.
  ZtActionCall? call;

  /// What [apps] gives.
  List<ZtActionApp> installed;

  /// How an app answers [run].
  ZtActionResult Function(String appId, ZtActionCall call) result;

  /// Every answer given with [answer], in order.
  final List<ZtActionResult> answers = [];

  /// Every hand-over, in order, as (app id, call).
  final List<(String, ZtActionCall)> runs = [];

  @override
  Future<ZtActionCall?> incoming() async => call;

  @override
  Future<void> answer(ZtActionResult result) async {
    answers.add(result);
    call = null;
  }

  @override
  Future<List<ZtActionApp>> apps() async => installed;

  @override
  Future<ZtActionResult> run(String appId, ZtActionCall call) async {
    runs.add((appId, call));
    return result(appId, call);
  }
}
