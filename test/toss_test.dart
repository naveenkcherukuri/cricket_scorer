import 'dart:math';

import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/screens/home_screen.dart';
import 'package:cricket_scorer/screens/match_setup_screen.dart';
import 'package:cricket_scorer/services/scorecard_text.dart';
import 'package:cricket_scorer/widgets/toss.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'retire_superover_test.dart' show newMatch;
import 'scoring_screen_test.dart' show seededState, wrap, phoneSize;
import 'ux_test.dart' show smallPhone;

/// Scrolls [f] into view (lists and sheets are taller now) and taps it.
Future<void> tapVisible(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
}

/// The face [Random(seed)] will land on, so expectations follow the seed.
CoinFace faceFor(int seed) =>
    Random(seed).nextBool() ? CoinFace.heads : CoinFace.tails;

void main() {
  group('match toss record', () {
    test('is saved with the match and shown in the text scorecard', () {
      final m0 = newMatch();
      final m = CricketMatch.fromJson({
        ...m0.toJson(),
        'tossWinner': 'B',
        'tossBat': false,
      });
      expect(m.tossText, 'Tigers won the toss and chose to bowl');
      expect(CricketMatch.fromJson(m.toJson()).tossText, m.tossText);
      expect(scorecardText(m), contains('Tigers won the toss'));
      expect(m0.tossText, isNull, reason: 'older matches have no toss');
    });
  });

  testWidgets('home: call the toss and see who won', (tester) async {
    phoneSize(tester);
    tossRandom = Random(7);
    final face = faceFor(7);
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const HomeScreen()));
    await tester.pumpAndSettle();

    await tapVisible(tester, find.text('Toss a coin'));
    await tester.pumpAndSettle();
    expect(find.text('Call it in the air'), findsOneWidget);

    await tapVisible(tester, find.text('Call Heads'));
    await tester.pumpAndSettle();
    expect(find.text('${face.label}!'), findsOneWidget);
    expect(
      find.text(
        face == CoinFace.heads
            ? 'Called Heads — the caller wins the toss'
            : 'Called Heads — the caller loses the toss',
      ),
      findsOneWidget,
    );
    expect(find.text('Flip again'), findsOneWidget);
  });

  testWidgets('setup: the toss sets who bats first and is recorded', (
    tester,
  ) async {
    phoneSize(tester);
    tossRandom = Random(1);
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const MatchSetupScreen()));
    await tester.pumpAndSettle();

    final toss = find.widgetWithText(TextButton, 'Toss');
    await tester.scrollUntilVisible(
      toss,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, toss);
    await tester.pumpAndSettle();

    final use = find.widgetWithText(FilledButton, 'Use this toss');
    expect(tester.widget<FilledButton>(use).onPressed, isNull);
    await tapVisible(tester, find.text('Flip coin'));
    await tester.pumpAndSettle();
    expect(find.text('${faceFor(1).label}!'), findsOneWidget);

    // Team B wins and bowls: Team A bats first.
    await tapVisible(tester, find.text('Team B').last);
    await tapVisible(tester, find.text('Bowl'));
    await tester.pumpAndSettle();
    await tapVisible(tester, use);
    await tester.pumpAndSettle();

    final result = find.text('Team B won the toss and chose to bowl');
    await tester.scrollUntilVisible(
      result,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(result, findsOneWidget);
    final batting = tester.widget<SegmentedButton<bool>>(
      find.byType(SegmentedButton<bool>).last,
    );
    expect(batting.selected, {true}, reason: 'Team A bats first');

    // Changing the batting side by hand drops the toss record.
    await tapVisible(tester, find.text('Team B').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('won the toss'), findsNothing);
  });

  testWidgets('toss sheet fits a small phone with large text', (tester) async {
    smallPhone(tester);
    tossRandom = Random(3);
    final s = await seededState();
    await tester.pumpWidget(wrap(s, const HomeScreen()));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Toss a coin'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Just flip'));
    await tester.pumpAndSettle();
    expect(find.text('Flip again'), findsOneWidget);
  });
}
