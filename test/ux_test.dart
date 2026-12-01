import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/screens/home_screen.dart';
import 'package:cricket_scorer/screens/match_setup_screen.dart';
import 'package:cricket_scorer/screens/scorecard_screen.dart';
import 'package:cricket_scorer/screens/scoring_screen.dart';
import 'package:cricket_scorer/services/scorecard_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'retire_superover_test.dart' show newMatch;
import 'scoring_screen_test.dart' show seededState, wrap;

/// A small phone (320×620 dp) with large system text: layout overflows
/// throw in widget tests, so rendering here guards the safe-area and
/// small-screen fixes.
void smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(640, 1240);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  group('text scorecard', () {
    test('has the result, both innings, dismissals and bowling', () {
      final m = newMatch(overs: 1);
      final inn = m.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      inn.record(runs: 4);
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: 'a0',
        newBatterId: 'a2',
      );
      inn.record(runs: 2, extra: ExtraType.legBye);
      final text = scorecardText(m);
      expect(text, startsWith('🏏 Lions vs Tigers · 6 Oct 2026'));
      expect(text, contains('Lions: 6/1 (0.3 ov)'));
      expect(text, contains('a0 4 (2) · b b0'));
      expect(text, contains('a2 0* (1) · not out'));
      expect(text, contains('Extras 2 (lb 2, wd 0, nb 0)'));
      expect(text, contains('FoW: 4-1 (a0, 0.2)'));
      expect(text, contains('b0 0.3-0-4-1'));
    });
  });

  group('spoken ball labels', () {
    Ball b({
      int runs = 0,
      ExtraType extra = ExtraType.none,
      WicketType? wicket,
    }) => Ball(
      strikerId: 's',
      nonStrikerId: 'n',
      bowlerId: 'b',
      runs: runs,
      extra: extra,
      wicket: wicket,
      outBatterId: wicket == null ? null : 's',
    );

    test('read naturally', () {
      expect(b().spokenLabel, 'dot ball');
      expect(b(runs: 1).spokenLabel, '1 run');
      expect(b(runs: 4).spokenLabel, 'four');
      expect(b(extra: ExtraType.wide, runs: 2).spokenLabel, 'wide plus 2 runs');
      expect(b(extra: ExtraType.legBye, runs: 1).spokenLabel, '1 leg bye');
      expect(b(wicket: WicketType.bowled).spokenLabel, 'wicket');
      expect(
        b(runs: 1, wicket: WicketType.runOut).spokenLabel,
        '1 run, wicket',
      );
    });
  });

  group('small phone, large text: no overflow', () {
    testWidgets('home', (tester) async {
      smallPhone(tester);
      final s = await seededState();
      await tester.pumpWidget(wrap(s, const HomeScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Resume scoring'), findsOneWidget);
    });

    testWidgets('scoring pad and bowler picker', (tester) async {
      smallPhone(tester);
      final s = await seededState();
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Wicket'), findsOneWidget);
      for (var i = 0; i < 6; i++) {
        await tester.tap(find.widgetWithText(FilledButton, '0'));
        await tester.pumpAndSettle();
      }
      expect(find.text('Next bowler'), findsOneWidget);
    });

    testWidgets('match setup', (tester) async {
      smallPhone(tester);
      final s = await seededState();
      await tester.pumpWidget(wrap(s, const MatchSetupScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Start match'), findsOneWidget);
    });

    testWidgets('match centre tabs', (tester) async {
      smallPhone(tester);
      final s = await seededState();
      final m = s.currentMatch!;
      m.currentInnings!.record(runs: 4);
      await tester.pumpWidget(wrap(s, ScorecardScreen(match: m)));
      await tester.pumpAndSettle();
      for (final tab in ['Summary', 'Commentary', 'Stats']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
      }
      expect(find.byTooltip('Share scorecard'), findsOneWidget);
    });
  });

  testWidgets('tips live behind the help icon, not on the screen', (
    tester,
  ) async {
    final s = await seededState();
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Help & tips'), findsNothing);
    await tester.tap(find.byTooltip('Help'));
    await tester.pumpAndSettle();
    expect(find.text('Help & tips'), findsOneWidget);
    // Opened on the scoring topic while a match is being scored.
    expect(
      find.textContaining('Tap the non-striker to change strike'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.text('Clubs and live scores'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Clubs and live scores')),
      alignment: .2,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clubs and live scores'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('how many are watching'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.textContaining('how many are watching'), findsOneWidget);
  });

  testWidgets('home has a help button too', (tester) async {
    final s = await seededState();
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(s, const HomeScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Help'));
    await tester.pumpAndSettle();
    expect(find.text('Getting started'), findsOneWidget);
  });
}
