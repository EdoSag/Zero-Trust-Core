import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

void main() {
  final java = File('android/src/main/java/bz/zerotrust/core/ZtIntents.java')
      .readAsStringSync();

  Map<String, String> javaNames() => {
        for (final m
            in RegExp(r'public static final String ([A-Z_]+) = "([^"]+)";')
                .allMatches(java))
          m[1]!: m[2]!,
      };

  test('Dart and Java list the same names', () {
    expect(javaNames(), ZtIntents.all);
  });

  test('the names are today\'s, unchanged', () {
    // Apps on people's phones send and expect exactly these.
    expect(ZtIntents.actionPickText, 'bz.zerotrust.action.PICK_TEXT');
    expect(ZtIntents.actionOpenItem, 'bz.zerotrust.action.OPEN_ITEM');
    expect(ZtIntents.actionTrackTime, 'bz.zerotrust.action.TRACK_TIME');
    expect(ZtIntents.actionRun, 'bz.zerotrust.action.RUN');
    expect(
        ZtIntents.actionReadMedicalId, 'bz.zerotrust.action.READ_MEDICAL_ID');
    expect(ZtIntents.categoryCard, 'bz.zerotrust.category.CARD');
    expect(
        ZtIntents.categoryOneTimeCode, 'bz.zerotrust.category.ONE_TIME_CODE');
    expect(ZtIntents.extraText, 'bz.zerotrust.extra.TEXT');
    expect(ZtIntents.extraCardPrefix, 'bz.zerotrust.extra.CARD_');
    expect(ZtIntents.metaActions, 'bz.zerotrust.actions');
    expect(ZtIntents.metaActionsProtocol, 'bz.zerotrust.actions.protocol');
    final values = ZtIntents.all.values.toList();
    expect(values.toSet(), hasLength(values.length), reason: 'no name twice');
  });

  test('the core\'s Android code spells no suite name of its own', () {
    // Every bz.zerotrust.action/category/extra name the core's Java code
    // writes out is in the list, so a copy can't drift from it. The alarm
    // extras and the invite-link marker stay inside one app.
    final listed = ZtIntents.all.values.toSet();
    final name =
        RegExp(r'"(bz\.zerotrust\.(?:action|category|extra)\.[A-Za-z_]+)"');
    final files = [
      for (final package in Directory('..').listSync().whereType<Directory>())
        if (Directory('${package.path}/android/src/main/java') case final java
            when java.existsSync())
          ...java
              .listSync(recursive: true, followLinks: false)
              .whereType<File>()
              .where((f) => f.path.endsWith('.java')),
    ];
    expect(files, isNotEmpty);
    for (final file in files) {
      if (file.path.endsWith('/ZtIntents.java')) continue;
      for (final m in name.allMatches(file.readAsStringSync())) {
        final found = m[1]!;
        if (found.startsWith('bz.zerotrust.extra.ALARM_') ||
            found == 'bz.zerotrust.extra.JOIN_LINK_TAKEN') {
          continue;
        }
        expect(listed, contains(found), reason: '${file.path}: $found');
      }
    }
  });
}
