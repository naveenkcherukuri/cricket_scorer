import 'package:cricket_scorer/screens/scoring_screen.dart';
import 'package:cricket_scorer/services/scoring_prefs.dart';
import 'package:cricket_scorer/services/screen_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'scoring_screen_test.dart' show phoneSize, seededState, wrap;

void main() {
  final calls = <bool>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('cricscorer/screen'), (
          c,
        ) async {
          if (c.method == 'setScoring') {
            calls.add((c.arguments as Map)['on'] as bool);
          }
          return null;
        });
  });

  tearDown(ScoringPrefs.instance.reset);

  testWidgets('scoring mode is on while the scoring screen is open', (
    tester,
  ) async {
    phoneSize(tester);
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    expect(calls, [true]);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    expect(calls, [true, false]);
  });

  testWidgets('switched off in Settings: never turned on', (tester) async {
    ScoringPrefs.instance.scoreOverLock = false;
    phoneSize(tester);
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  });

  testWidgets('locked: scoring still works, but back is blocked', (
    tester,
  ) async {
    phoneSize(tester);
    final s = await seededState();
    await tester.pumpWidget(
      wrap(
        s,
        Builder(
          builder: (c) => Center(
            child: TextButton(
              onPressed: () => Navigator.push(
                c,
                MaterialPageRoute(builder: (_) => const ScoringScreen()),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    ScreenMode.instance.debugSetLocked(true);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Locked'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    // System back does nothing while locked.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ScoringScreen), findsOneWidget);
    // Scoring works.
    await tester.tap(find.widgetWithText(FilledButton, '4'));
    await tester.pumpAndSettle();
    expect(s.currentMatch!.currentInnings!.totalRuns, 4);
    // Unlocked: back works again.
    ScreenMode.instance.debugSetLocked(false);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ScoringScreen), findsNothing);
  });

  testWidgets('locked: no scorecard or help (they lead out of scoring)', (
    tester,
  ) async {
    phoneSize(tester);
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Scorecard'), findsOneWidget);
    ScreenMode.instance.debugSetLocked(true);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Scorecard'), findsNothing);
    expect(find.byTooltip('Help'), findsNothing);
    ScreenMode.instance.debugSetLocked(false);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Scorecard'), findsOneWidget);
  });

  testWidgets('a club viewer following along does not get scoring mode', (
    tester,
  ) async {
    phoneSize(tester);
    final s = await seededState();
    s.readOnly = true; // a viewer, on their own data: nothing to score
    s.currentMatch = s.currentMatch; // still shown, read-only
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);
  });
}
