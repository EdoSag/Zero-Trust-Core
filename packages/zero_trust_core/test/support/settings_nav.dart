import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Group names on the settings home (English).
const accountCard = 'One account for every Zero-Trust app';
const securityGroup = 'Security and privacy';
const appearanceGroup = 'Appearance and language';
const backupGroup = 'Backup, import and export';
const aboutGroup = 'About and help';
const otherAppsGroup = 'Other Zero-Trust apps';

/// Opens a group from the settings home by the text on its row (its name,
/// or for the account card the line under the email), and waits for the
/// page. Pumps fixed steps rather than settling, so it also works while a
/// spinner is on screen.
Future<void> openSettingsGroup(WidgetTester tester, String text) async {
  final row = find.text(text);
  await tester.scrollUntilVisible(row, 200,
      scrollable: find.byType(Scrollable).first);
  await tester.tap(row);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 100));
}

/// Back from a group's page to the settings home.
Future<void> closeSettingsGroup(WidgetTester tester) async {
  await tester.pageBack();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 100));
}
