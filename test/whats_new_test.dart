import 'dart:io';

import 'package:cricket_scorer/screens/help_sheet.dart';
import 'package:cricket_scorer/screens/whats_new_sheet.dart';
import 'package:cricket_scorer/services/release_notes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'scoring_screen_test.dart' show phoneSize, seededState, wrap;

void installed(String version) => PackageInfo.setMockInitialValues(
  appName: 'Cricket Scorer',
  packageName: 'com.naveen.cricscorer',
  version: version,
  buildNumber: '1',
  buildSignature: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('versions compare numerically, ignoring build numbers', () {
    expect(compareVersions('1.10.0', '1.9.2'), greaterThan(0));
    expect(compareVersions('1.3.1+7', '1.3.1'), 0);
    expect(compareVersions('1.3', '1.3.0'), 0);
    expect(compareVersions('1.2.2', '1.3.0'), lessThan(0));
  });

  test('every release in pubspec.yaml has notes', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final version = RegExp(
      r'^version:\s*([0-9.]+)',
      multiLine: true,
    ).firstMatch(pubspec)!.group(1)!;
    final notes = parseReleaseNotes(
      File('assets/release_notes.json').readAsStringSync(),
    );
    expect(
      notes.map((n) => n.version),
      contains(version),
      reason: 'add a $version entry to assets/release_notes.json',
    );
    expect(notes.first.version, version, reason: 'newest entry is current');
    for (final n in notes) {
      expect(n.items, isNotEmpty, reason: '${n.version} has no items');
    }
  });

  group('shown once after an update', () {
    test('a phone updating from 1.2.x sees 1.3.0 and 1.3.1, once', () async {
      SharedPreferences.setMockInitialValues({});
      installed('1.3.1');
      final first = await ReleaseNotes.unseen(hasData: true);
      expect(first.map((n) => n.version), ['1.3.1', '1.3.0']);
      expect(await ReleaseNotes.unseen(hasData: true), isEmpty);
    });

    test('only the versions since the one last seen', () async {
      SharedPreferences.setMockInitialValues({'ui.whatsNewSeen': '1.3.0'});
      installed('1.3.1');
      final notes = await ReleaseNotes.unseen(hasData: true);
      expect(notes.map((n) => n.version), ['1.3.1']);
    });

    test('a fresh install shows nothing', () async {
      SharedPreferences.setMockInitialValues({});
      installed('1.3.1');
      expect(await ReleaseNotes.unseen(hasData: false), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('ui.whatsNewSeen'), '1.3.1');
    });
  });

  testWidgets('the update sheet pops up over the home screen', (tester) async {
    phoneSize(tester);
    final s = await seededState();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('ui.whatsNewSeen', '1.3.0');
    installed('1.3.1');
    await tester.pumpWidget(
      wrap(s, const WhatsNewGate(child: Scaffold(body: Text('HOME')))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Updated to 1.3.1'), findsOneWidget);
    expect(find.text('Version 1.3.0'), findsNothing, reason: 'seen already');
    await tester.scrollUntilVisible(
      find.text('Got it'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Updated to 1.3.1'), findsNothing);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('the help sheet opens every release', (tester) async {
    phoneSize(tester);
    final s = await seededState();
    await tester.pumpWidget(
      wrap(
        s,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showHelpSheet(context),
              child: const Text('help'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('help'));
    await tester.pumpAndSettle();
    await tester.tap(find.text("What's new"));
    await tester.pumpAndSettle();
    expect(find.text('Version 1.3.1'), findsOneWidget);
    expect(find.text('LATEST'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Version 1.3.0'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Version 1.3.0'), findsOneWidget);
  });
}
