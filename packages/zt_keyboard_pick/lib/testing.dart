/// A stand-in for the way to the asking app, for tests.
///
/// ```dart
/// final picks = FakeZtKeyboardPick(pending: const ZtPickRequest());
/// ZtKeyboardPick.instance = picks;
/// ```
library;

import 'src/pick_request.dart';
import 'src/zt_keyboard_pick.dart';

/// Answers from a script, with no phone and no other app.
class FakeZtKeyboardPick extends ZtKeyboardPick {
  FakeZtKeyboardPick({this.pending});

  /// What [request] gives; cleared by [answer], as the screen closes.
  ZtPickRequest? pending;

  /// Every answer given with [answer], in order (null: nothing).
  final List<ZtPickAnswer?> answers = [];

  @override
  Future<ZtPickRequest?> request() async => pending;

  @override
  Future<void> answer(ZtPickAnswer? answer) async {
    if (pending == null) return;
    answers.add(answer);
    pending = null;
  }
}
