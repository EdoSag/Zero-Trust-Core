import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_keyboard_pick/testing.dart';
import 'package:zt_keyboard_pick/zt_keyboard_pick.dart';

/// A note-like item: a title and its lines (ZT Notes' pick, in short).
class _Note {
  const _Note(this.title, this.lines);
  final String title;
  final List<String> lines;
}

const _notes = [
  _Note('Wi-Fi', ['Wi-Fi', 'Password: tulip-42', 'guest: daisy-7']),
  _Note('Gate', ['Gate code 4411']),
  _Note('Shopping', ['Shopping', 'Milk']),
];

List<ZtPickSection> _noteSections(String query) {
  final q = query.trim().toLowerCase();
  return [
    ZtPickSection(entries: [
      for (final note in _notes)
        if (q.isEmpty || note.lines.any((l) => l.toLowerCase().contains(q)))
          ZtPickEntry(
            title: note.title,
            subtitle: note.lines.skip(1).join(' '),
            choices: [
              if (note.lines.length > 1)
                ZtPickEntry.value(note.lines.join('\n'), label: 'Whole note'),
              for (final line in note.lines) ZtPickEntry.value(line),
            ],
          ),
    ]),
  ];
}

ZtPickPage _notesPage({bool oneChoiceAtOnce = true}) => ZtPickPage(
      title: 'Insert into ZT Keyboard',
      searchHint: 'Search notes',
      hint: 'Tap a note, then the line to type.',
      emptyText: (_) => 'No notes match.',
      oneChoiceAtOnce: oneChoiceAtOnce,
      sections: _noteSections,
    );

/// Opens [page] from a button and returns what it popped ('unset' while
/// it is open).
Future<Object? Function()> _open(WidgetTester tester, Widget page) async {
  Object? picked = 'unset';
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                picked = await Navigator.of(context).push<ZtPickAnswer>(
                  MaterialPageRoute(builder: (_) => page),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => picked;
}

void main() {
  testWidgets('tapping an item and then a line hands that line back',
      (tester) async {
    final picked = await _open(tester, _notesPage());
    expect(find.text('Insert into ZT Keyboard'), findsOneWidget);
    expect(find.text('Tap a note, then the line to type.'), findsOneWidget);
    // The items are listed under the search field, on screen.
    final search = tester.getBottomLeft(find.byType(TextField)).dy;
    final wifi = tester.getTopLeft(find.text('Wi-Fi')).dy;
    final shopping = tester.getTopLeft(find.text('Shopping')).dy;
    final height = tester.getSize(find.byType(MaterialApp)).height;
    expect(wifi, greaterThan(search));
    expect(shopping, greaterThan(wifi));
    expect(shopping, lessThan(height));

    await tester.tap(find.text('Wi-Fi'));
    await tester.pumpAndSettle();
    for (final text in ['Whole note', 'Password: tulip-42', 'guest: daisy-7']) {
      expect(find.text(text), findsOneWidget);
      expect(tester.getBottomLeft(find.text(text)).dy, lessThan(height));
    }
    await tester.tap(find.text('Password: tulip-42'));
    await tester.pumpAndSettle();
    expect(picked(), const ZtPickAnswer('Password: tulip-42'));
    expect(find.text('Insert into ZT Keyboard'), findsNothing);
  });

  testWidgets('a whole-note choice; a search with no match says so',
      (tester) async {
    final picked = await _open(tester, _notesPage());
    await tester.enterText(find.byType(TextField), 'iban');
    await tester.pumpAndSettle();
    expect(find.text('No notes match.'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'TULIP');
    await tester.pumpAndSettle();
    expect(find.text('Gate'), findsNothing);
    await tester.tap(find.text('Wi-Fi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Whole note'));
    await tester.pumpAndSettle();
    expect(picked(),
        const ZtPickAnswer('Wi-Fi\nPassword: tulip-42\nguest: daisy-7'));
  });

  testWidgets('a single choice answers at once, or in a sheet when asked',
      (tester) async {
    var picked = await _open(tester, _notesPage());
    await tester.tap(find.text('Gate'));
    await tester.pumpAndSettle();
    expect(picked(), const ZtPickAnswer('Gate code 4411'));

    picked = await _open(tester, _notesPage(oneChoiceAtOnce: false));
    await tester.tap(find.text('Gate'));
    await tester.pumpAndSettle();
    expect(picked(), 'unset');
    await tester.tap(find.text('Gate code 4411'));
    await tester.pumpAndSettle();
    expect(picked(), const ZtPickAnswer('Gate code 4411'));
  });

  testWidgets('going back answers nothing', (tester) async {
    final picked = await _open(tester, _notesPage());
    await tester.tap(find.text('Wi-Fi'));
    await tester.pumpAndSettle();
    // Closing the sheet keeps the page open.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(picked(), 'unset');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(picked(), isNull);
  });

  group('an item the asker wants (ZT Time)', () {
    const task = ZtPickItem(id: 't1', title: 'Write report');
    ZtPickPage page({required bool wantsItem, ZtPickItem item = task}) =>
        ZtPickPage(
          title: 'Insert',
          wantsItem: wantsItem,
          sections: (_) => [
            ZtPickSection(entries: [
              ZtPickEntry(
                title: 'Write report',
                item: item,
                choices: [
                  ZtPickEntry.value('Write report', label: 'Title'),
                  ZtPickEntry.value('Friday', label: 'Due'),
                ],
              ),
            ]),
          ],
        );

    testWidgets('a tap answers at once with its title and the item',
        (tester) async {
      final picked = await _open(tester, page(wantsItem: true));
      await tester.tap(find.text('Write report'));
      await tester.pumpAndSettle();
      expect(picked(), const ZtPickAnswer('Write report', item: task));
    });

    testWidgets('without a title, a picked text still carries the item',
        (tester) async {
      const untitled = ZtPickItem(id: 't2', title: ' ');
      final picked = await _open(tester, page(wantsItem: true, item: untitled));
      await tester.tap(find.text('Write report'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Friday'));
      await tester.pumpAndSettle();
      expect(picked(), const ZtPickAnswer('Friday', item: untitled));
    });

    testWidgets('not wanted: the user picks what to type', (tester) async {
      final picked = await _open(tester, page(wantsItem: false));
      await tester.tap(find.text('Write report'));
      await tester.pumpAndSettle();
      expect(find.text('Due'), findsOneWidget);
      await tester.tap(find.text('Friday'));
      await tester.pumpAndSettle();
      // The item goes along; the Android side drops it, as not asked for.
      expect(picked(), const ZtPickAnswer('Friday', item: task));
    });
  });

  testWidgets('fixed rows, an own picker, and a section\'s empty text',
      (tester) async {
    // As ZT Calendar: today, another date, then the events.
    final picked = await _open(
      tester,
      ZtPickPage(
        title: 'Insert',
        searchHint: 'Search events',
        sections: (query) => [
          if (query.isEmpty)
            ZtPickSection(entries: [
              const ZtPickEntry(
                title: 'Today',
                subtitle: 'Tuesday, November 24, 2026',
                text: 'Tuesday, November 24, 2026',
              ),
              ZtPickEntry(
                title: 'Another date',
                onPick: (context) async => const ZtPickAnswer('Friday'),
              ),
            ]),
          ZtPickSection(
            entries: const [],
            emptyText: query.isEmpty ? 'No events soon.' : 'No events found.',
          ),
        ],
      ),
    );
    expect(find.text('No events soon.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'x');
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsNothing);
    expect(find.text('No events found.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Another date'));
    await tester.pumpAndSettle();
    expect(picked(), const ZtPickAnswer('Friday'));
  });

  testWidgets('an own picker that answers nothing leaves the page open',
      (tester) async {
    // As ZT Wallet when the fingerprint is not given.
    var asked = 0;
    final picked = await _open(
      tester,
      ZtPickPage(
        title: 'Pick a card',
        hint: 'Tap a card.',
        sections: (_) => [
          ZtPickSection(entries: [
            ZtPickEntry(
              key: const Key('pick-card'),
              title: 'Visa',
              onPick: (context) async {
                asked++;
                return null;
              },
            ),
          ]),
        ],
      ),
    );
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Tap a card.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('pick-card')));
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(picked(), 'unset');
    expect(find.text('Pick a card'), findsOneWidget);
  });

  testWidgets('choices read when tapped; what the row has when that fails',
      (tester) async {
    // As ZT Contacts reads a phone-only contact's details.
    var fail = false;
    final picked = await _open(
      tester,
      ZtPickPage(
        title: 'Insert',
        oneChoiceAtOnce: false,
        sections: (_) => [
          ZtPickSection(entries: [
            ZtPickEntry(
              title: 'Dana',
              choices: [ZtPickEntry.value('Dana', label: 'Name')],
              loadChoices: () async {
                if (fail) throw StateError('busy');
                return [
                  ZtPickEntry.value('Dana', label: 'Name'),
                  ZtPickEntry.value('+972 50 000 0000', label: 'Mobile'),
                ];
              },
            ),
          ]),
        ],
      ),
    );
    await tester.tap(find.text('Dana'));
    await tester.pumpAndSettle();
    expect(find.text('Mobile'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    fail = true;
    await tester.tap(find.text('Dana'));
    await tester.pumpAndSettle();
    expect(find.text('Mobile'), findsNothing);
    expect(find.text('Name'), findsOneWidget);
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    expect(picked(), const ZtPickAnswer('Dana'));
  });

  testWidgets('going back while a choice is read: the late answer is dropped',
      (tester) async {
    final details = Completer<List<ZtPickEntry>>();
    final prompt = Completer<ZtPickAnswer?>();
    final picked = await _open(
      tester,
      ZtPickPage(
        title: 'Insert',
        sections: (_) => [
          ZtPickSection(entries: [
            ZtPickEntry(title: 'Dana', loadChoices: () => details.future),
          ]),
        ],
      ),
    );
    await tester.tap(find.text('Dana'));
    await tester.pump();
    await tester.pageBack();
    await tester.pump();
    // Read while the page slides away: no sheet, and the screen under it
    // stays.
    details.complete([
      ZtPickEntry.value('Dana', label: 'Name'),
      ZtPickEntry.value('+972 50 000 0000', label: 'Mobile'),
    ]);
    await tester.pumpAndSettle();
    expect(picked(), isNull);
    expect(find.text('Mobile'), findsNothing);
    expect(find.text('open'), findsOneWidget);

    final again = await _open(
      tester,
      ZtPickPage(
        title: 'Insert',
        sections: (_) => [
          ZtPickSection(entries: [
            ZtPickEntry(title: 'Card', onPick: (_) => prompt.future),
          ]),
        ],
      ),
    );
    await tester.tap(find.text('Card'));
    await tester.pump();
    await tester.pageBack();
    await tester.pump();
    prompt.complete(const ZtPickAnswer('4111'));
    await tester.pumpAndSettle();
    expect(again(), isNull);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('sections with titles; a spinner while loading', (tester) async {
    // As ZT Meds: each person's medicines under their name, no search.
    Widget page({required bool loading}) => ZtPickPage(
          title: 'Insert',
          hint: 'Tap a medicine.',
          loading: loading,
          emptyText: (_) => 'No medicines.',
          sections: (_) => [
            const ZtPickSection(title: 'Noa', entries: [
              ZtPickEntry(
                title: 'Medicine list',
                text: 'Amoxicillin 5 ml, 3 times a day',
              ),
            ]),
            const ZtPickSection(title: 'Ari', entries: []),
          ],
        );
    await tester.pumpWidget(MaterialApp(home: page(loading: true)));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Noa'), findsNothing);
    await tester.pumpWidget(const SizedBox());

    final picked = await _open(tester, page(loading: false));
    expect(find.text('Noa'), findsOneWidget);
    // A section with nothing to offer and nothing to say is left out.
    expect(find.text('Ari'), findsNothing);
    expect(find.text('No medicines.'), findsNothing);
    await tester.tap(find.text('Medicine list'));
    await tester.pumpAndSettle();
    expect(picked(), const ZtPickAnswer('Amoxicillin 5 ml, 3 times a day'));
  });

  group('taking a pick', () {
    Future<BuildContext> app(WidgetTester tester) async {
      late BuildContext context;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          context = c;
          return const Scaffold(body: Text('home'));
        }),
      ));
      return context;
    }

    testWidgets('opened another way: nothing is shown or answered',
        (tester) async {
      final picks = FakeZtKeyboardPick();
      final context = await app(tester);
      expect(
          await ztTakeKeyboardPick(context, (_) => _notesPage(), pick: picks),
          isFalse);
      expect(picks.answers, isEmpty);
    });

    testWidgets('the picked text is the answer; going back answers nothing',
        (tester) async {
      final picks = FakeZtKeyboardPick(pending: const ZtPickRequest());
      final context = await app(tester);
      final taken =
          ztTakeKeyboardPick(context, (_) => _notesPage(), pick: picks);
      await tester.pumpAndSettle();
      // A second call while the pick is open does nothing.
      expect(
          await ztTakeKeyboardPick(context, (_) => _notesPage(), pick: picks),
          isFalse);
      await tester.tap(find.text('Gate'));
      await tester.pumpAndSettle();
      expect(await taken, isTrue);
      expect(picks.answers, [const ZtPickAnswer('Gate code 4411')]);

      picks.pending = const ZtPickRequest();
      final again =
          ztTakeKeyboardPick(context, (_) => _notesPage(), pick: picks);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(await again, isTrue);
      expect(picks.answers.last, isNull);
    });

    testWidgets('the page is built for the request', (tester) async {
      final picks =
          FakeZtKeyboardPick(pending: const ZtPickRequest(wantsItem: true));
      final context = await app(tester);
      ZtPickRequest? seen;
      final taken = ztTakeKeyboardPick(context, (request) {
        seen = request;
        return _notesPage();
      }, pick: picks);
      await tester.pumpAndSettle();
      expect(seen, const ZtPickRequest(wantsItem: true));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await taken;
    });
  });
}
