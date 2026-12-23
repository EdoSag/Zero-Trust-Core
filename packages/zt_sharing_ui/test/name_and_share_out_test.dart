import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_sharing_ui/zt_sharing_ui.dart';

/// An app's own wording for two of the sharing strings, as ZT Calendar
/// keeps "Admin" where the default says "Owner".
class _CalendarWords extends ZtSharingStrings {
  _CalendarWords(super.base) : super.from();

  @override
  String get owner => isHebrew ? 'מנהל' : 'Admin';
}

Widget _app(Widget home,
        {Locale locale = const Locale('en'),
        ZtSharingStrings Function(BuildContext, ZtSharingStrings)? words}) =>
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('he')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ZtTheme.light(),
      builder: words == null
          ? null
          : (context, child) =>
              ZtSharingStringsScope(strings: words, child: child!),
      home: home,
    );

/// A button that runs [action] with a context under the app.
class _Open extends StatelessWidget {
  const _Open(this.action);
  final Future<void> Function(BuildContext context) action;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: TextButton(
              onPressed: () => action(context), child: const Text('open')),
        ),
      );
}

void main() {
  group('name dialog', () {
    // From ZT Gallery's "new shared album: name it" and ZT Contacts' book
    // name: the app's own keys, words and limit; trimmed; never empty.
    testWidgets('names a shared thing in the app\'s words, trimmed',
        (tester) async {
      String? got = 'unset';
      await tester.pumpWidget(_app(_Open((context) async {
        got = await ztAskName(context,
            title: 'Album name',
            hint: 'Summer trip',
            action: 'Create',
            maxLength: 80,
            fieldKey: const Key('albumName'),
            actionKey: const Key('albumNameDone'));
      })));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Album name'), findsOneWidget);
      expect(find.text('Create'), findsOneWidget);
      expect(
          tester
              .widget<TextField>(find.byKey(const Key('albumName')))
              .maxLength,
          80);

      // Empty: Create does nothing, the dialog stays.
      await tester.enterText(find.byKey(const Key('albumName')), '   ');
      await tester.tap(find.byKey(const Key('albumNameDone')));
      await tester.pumpAndSettle();
      expect(find.text('Album name'), findsOneWidget);
      expect(got, 'unset');

      await tester.enterText(find.byKey(const Key('albumName')), '  Beach ');
      await tester.tap(find.byKey(const Key('albumNameDone')));
      await tester.pumpAndSettle();
      expect(got, 'Beach');
    });

    testWidgets('pre-filled to rename; Cancel gives null', (tester) async {
      String? got = 'unset';
      await tester.pumpWidget(_app(_Open((context) async {
        got = await ztAskName(context,
            title: 'Rename', label: 'Book name', initial: 'Family');
      })));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Family'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(got, isNull);
    });

    // From ZT Time's team dialog: an explaining line above the field.
    testWidgets('Hebrew: explain line, default Continue, right to left',
        (tester) async {
      String? got;
      await tester.pumpWidget(_app(_Open((context) async {
        got = await ztAskName(context,
            title: 'צוות חדש',
            explain: 'כל מי שבצוות רואה את שעות העבודה',
            label: 'שם הצוות');
      }), locale: const Locale('he')));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(ZtSharingStrings.he.continueLabel), findsOneWidget);
      expect(find.text('כל מי שבצוות רואה את שעות העבודה'), findsOneWidget);
      expect(
          Directionality.of(tester.element(find.byKey(const Key('zt-name')))),
          TextDirection.rtl);
      await tester.enterText(find.byKey(const Key('zt-name')), 'מחסן');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(got, 'מחסן');
    });
  });

  group('the app\'s own wording', () {
    testWidgets('a scope changes only what the app overrides', (tester) async {
      late ZtSharingStrings seen;
      await tester.pumpWidget(_app(Builder(builder: (context) {
        seen = ZtSharingStrings.of(context);
        return const SizedBox();
      }), words: (context, base) => _CalendarWords(base)));
      expect(seen.owner, 'Admin');
      expect(seen.member, 'Member');
      expect(seen.join, 'Join');

      await tester.pumpWidget(_app(Builder(builder: (context) {
        seen = ZtSharingStrings.of(context);
        return const SizedBox();
      }),
          locale: const Locale('he'),
          words: (context, base) => _CalendarWords(base)));
      expect(seen.isHebrew, isTrue);
      expect(seen.owner, 'מנהל');
      expect(seen.join, ZtSharingStrings.he.join);
    });

    testWidgets('dialogs see the scope too', (tester) async {
      await tester.pumpWidget(_app(
          _Open((context) => ztAskName(context, title: 'x')),
          words: (context, base) => _CalendarWords(base)));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final dialog = tester.element(find.byType(AlertDialog));
      expect(ZtSharingStrings.of(dialog).owner, 'Admin');
    });
  });

  group('share out', () {
    List<ZtPickOption<String>> people(List<String> names) => [
          for (final n in names)
            ZtPickOption(
                value: n.toLowerCase(),
                title: n,
                key: ValueKey('person-${n.toLowerCase()}')),
        ];

    /// ZT Meds' Medical ID page: one person, picked, then handed over.
    Widget medicalId(List<String> names, String? suggested,
            void Function(String? card) answer) =>
        _app(_Open((context) async {
          answer(await Navigator.of(context).push<String>(MaterialPageRoute(
            builder: (_) =>
                _PickOnePage(people: people(names), suggested: suggested),
          )));
        }));

    // From ZT Meds' share_medical_id_test.
    testWidgets('the suggested person is picked; Share hands over that one',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      String? answer = 'unset';
      await tester
          .pumpWidget(medicalId(['Noa', 'Dana'], 'dana', (v) => answer = v));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Whose Medical ID?'), findsOneWidget);
      expect(
          tester
              .widget<RadioGroup<String>>(find.byType(RadioGroup<String>))
              .groupValue,
          'dana');
      // The button is on the screen, under the people, full width.
      final button = tester.getRect(find.byKey(const Key('zt-share-out')));
      expect(button.top, greaterThan(tester.getRect(find.text('Dana')).bottom));
      expect(button.bottom, lessThan(900));
      expect(button.width, greaterThan(300));
      await tester.tap(find.byKey(const Key('zt-share-out')));
      await tester.pumpAndSettle();
      expect(answer, 'card:dana');
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'with several people and none suggested, nothing is shared until '
        'one is picked; going back shares nothing', (tester) async {
      String? answer = 'unset';
      await tester
          .pumpWidget(medicalId(['Noa', 'Omer'], null, (v) => answer = v));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('zt-share-out'));
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      await tester.tap(find.text('Omer'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(answer, isNull);
    });

    testWidgets('nobody to share: the empty text and no button',
        (tester) async {
      await tester.pumpWidget(_app(ZtShareOutPage(
        title: 'Share',
        actionLabel: 'Share',
        empty: 'Add a person first',
        onShare: (_) async {},
      )));
      expect(find.text('Add a person first'), findsOneWidget);
      expect(find.byKey(const Key('zt-share-out')), findsNothing);
    });

    /// ZT Fitness' report: metrics as chips, a plain-text warning.
    testWidgets(
        'a report: refused with nothing picked, one press at a time, '
        'the error shown', (tester) async {
      var selected = <String>{'steps'};
      var runs = 0;
      var fail = false;
      final gate = Completer<void>();
      await tester.pumpWidget(_app(StatefulBuilder(
        builder: (context, setState) => ZtShareOutPage(
          title: 'Share a report',
          notice: 'The report is a plain file, not encrypted.',
          actionLabel: 'Generate and share',
          busyLabel: 'Generating…',
          check: () => selected.isEmpty ? 'Select at least one metric' : null,
          errorText: (e) => 'Failed: $e',
          onShare: (_) async {
            runs++;
            if (fail) throw StateError('disk full');
            await gate.future;
          },
          children: [
            ZtPickMany<String>(
              heading: 'Metrics to include',
              options: const [
                ZtPickOption(value: 'steps', title: 'Steps'),
                ZtPickOption(value: 'sleep', title: 'Sleep'),
              ],
              selected: selected,
              onChanged: (v) => setState(() => selected = v),
            ),
          ],
        ),
      )));
      expect(find.byKey(const Key('zt-share-out-notice')), findsOneWidget);

      await tester.tap(find.text('Steps'));
      await tester.pumpAndSettle();
      expect(selected, isEmpty);
      await tester.tap(find.byKey(const Key('zt-share-out')));
      await tester.pumpAndSettle();
      expect(find.text('Select at least one metric'), findsOneWidget);
      expect(runs, 0);

      await tester.tap(find.text('Sleep'));
      await tester.pumpAndSettle();
      expect(
          tester
              .widget<FilterChip>(find.ancestor(
                  of: find.text('Sleep'), matching: find.byType(FilterChip)))
              .selected,
          isTrue);
      expect(selected, {'sleep'});
      await tester.tap(find.byKey(const Key('zt-share-out')));
      await tester.pump();
      expect(runs, 1);
      expect(find.text('Generating…'), findsOneWidget);
      // Busy: the button is off, a second press runs nothing.
      expect(
          tester
              .widget<FilledButton>(find.byKey(const Key('zt-share-out')))
              .onPressed,
          isNull);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Generate and share'), findsOneWidget);

      fail = true;
      await tester.tap(find.byKey(const Key('zt-share-out')));
      await tester.pumpAndSettle();
      expect(runs, 2);
      expect(find.text('Failed: Bad state: disk full'), findsOneWidget);
    });
  });
}

/// ZT Meds' page in short: whose card, then Share pops with it.
class _PickOnePage extends StatefulWidget {
  const _PickOnePage({required this.people, required this.suggested});
  final List<ZtPickOption<String>> people;
  final String? suggested;

  @override
  State<_PickOnePage> createState() => _PickOnePageState();
}

class _PickOnePageState extends State<_PickOnePage> {
  late String? _picked = widget.suggested;

  @override
  Widget build(BuildContext context) => ZtShareOutPage(
        title: 'Share with ZT Phone',
        intro: 'ZT Phone can show one Medical ID on the lock screen.',
        actionLabel: 'Share with ZT Phone',
        actionIcon: Icons.phone_locked_outlined,
        onShare: _picked == null
            ? null
            : (context) async => Navigator.of(context).pop('card:$_picked'),
        children: [
          ZtPickOne<String>(
            heading: 'Whose Medical ID?',
            options: widget.people,
            value: _picked,
            onChanged: (v) => setState(() => _picked = v),
          ),
        ],
      );
}
