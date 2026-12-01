import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/screens/scorecard_screen.dart';
import 'package:cricket_scorer/screens/scoring_screen.dart';
import 'package:cricket_scorer/screens/stats_screen.dart';
import 'package:cricket_scorer/services/match_stats.dart';
import 'package:cricket_scorer/services/records.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'retire_superover_test.dart' show newMatch, playInnings;
import 'scoring_screen_test.dart' show seededState, phoneSize, wrap;

void main() {
  group('innings stats', () {
    test('fall of wickets, partnerships, overs and commentary', () {
      final m = newMatch(overs: 2);
      final inn = m.startNextInnings();
      inn.setOpeners('a0', 'a1');
      inn.setBowler('b0');
      inn.record(runs: 4); // 0.1 a0 4
      inn.record(runs: 1); // 0.2 a0 1 -> a1 on strike
      inn.record(runs: 0); // 0.3 dot
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: 'a1',
        newBatterId: 'a2',
      );
      inn.record(runs: 6); // 0.5 a2
      inn.retire(batterId: 'a0', newBatterId: 'a3');
      inn.record(runs: 0); // 0.6 -> over ends

      final s = InningsStats(m, inn);
      expect(s.fours, 1);
      expect(s.sixes, 1);
      expect(s.dots, 3, reason: 'a wicket off a legal ball is a dot ball');
      expect(s.fallOfWickets.single.score, 5);
      expect(s.fallOfWickets.single.overs, '0.4');
      expect(s.partnerships.map((p) => p.runs), [5, 6, 0]);
      expect(s.partnerships[0].endedBy, 'wicket');
      expect(s.partnerships[1].endedBy, 'retired');
      expect(s.partnerships[2].endedBy, isNull);
      expect(s.overs.single.runs, 11);
      expect(s.overs.single.complete, isTrue);
      expect(s.worm, [11]);

      final c = commentary(m, inn);
      expect(c.first.overEnd, isNotNull); // newest first: the over summary
      expect(c.first.text, startsWith('End of over 1: 11 runs, 1 wkt'));
      expect(c.any((i) => i.text == 'a0 retired hurt, a3 comes in'), isTrue);
      expect(c.last.position, '0.1');
    });
  });

  group('records', () {
    test('leaderboards, milestones and team results skip super overs', () {
      final m = newMatch();
      m.startNextInnings();
      playInnings(m, [6, 6, 6, 6, 6, 6]); // A 36
      m.startNextInnings();
      playInnings(m, [6, 6, 6, 6, 6, 6]); // B 36, tie
      m.startSuperOver();
      playInnings(m, [6, 6, 6, 6, 6, 6]); // B super over 36 — not a record
      m.startNextInnings();
      playInnings(m, [0, 0, 0, 0, 0, 0]);
      final r = Records([m]);

      // Even runs keep the opener on strike: 36 each in the main innings.
      // The super over's 36 for b0 must not be added (72).
      expect(r.mostRuns().first.value, '36');
      final teams = r.teamRecords();
      expect(teams.firstWhere((t) => t.name == 'Tigers').won, 1);
      expect(teams.firstWhere((t) => t.name == 'Lions').lost, 1);
      expect(r.highestScores().first.detail, startsWith('vs '));
      final line = r.playerLines('b0').single;
      expect(line.outcome, 'won');
      expect(line.runs, 36);
    });
  });

  group('screens', () {
    testWidgets('match centre shows all four tabs for a live match', (
      tester,
    ) async {
      phoneSize(tester);
      final s = await seededState();
      final m = s.currentMatch!;
      m.currentInnings!.record(runs: 4);
      s.commit();
      await tester.pumpWidget(wrap(s, ScorecardScreen(match: m)));
      await tester.pumpAndSettle();
      expect(find.text('Live · match centre'), findsOneWidget);
      for (final t in ['Summary', 'Scorecard', 'Commentary', 'Stats']) {
        expect(find.text(t), findsOneWidget);
      }
      await tester.ensureVisible(find.text('Commentary'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Commentary'));
      await tester.pumpAndSettle();
      expect(find.text('FOUR by Ann'), findsOneWidget);
      await tester.ensureVisible(find.text('Stats'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stats'));
      await tester.pumpAndSettle();
      expect(find.text('Fours'), findsOneWidget);
      expect(find.textContaining('Runs per over'), findsOneWidget);
    });

    testWidgets('retire hurt from the scoring menu', (tester) async {
      phoneSize(tester);
      final s = await seededState();
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retire batter (hurt)'));
      await tester.pumpAndSettle();
      expect(find.text('Retired hurt'), findsOneWidget);
      // Nobody is picked to come in until the scorer chooses.
      final retire = find.byKey(const ValueKey('retire-confirm'));
      expect(tester.widget<FilledButton>(retire).onPressed, isNull);
      // Step 1: who retires (the striker, Ann); step 2 opens: who comes in.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Ann (striker)'));
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(retire).onPressed, isNull);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Cid'));
      await tester.pumpAndSettle();
      await tester.tap(retire);
      await tester.pumpAndSettle();
      final inn = s.currentMatch!.currentInnings!;
      expect(inn.retiredBatters.length, 1);
      expect(inn.wickets, 0);
      expect(inn.atCrease.length, 2); // Cid came in
    });

    testWidgets('a tie offers a super over', (tester) async {
      phoneSize(tester);
      final s = await seededState();
      final m = s.currentMatch!;
      final first = m.currentInnings!;
      first.record(runs: 1);
      first.closed = true;
      m.startNextInnings()
        ..setOpeners(m.teamPlayers[m.teamBId]![0], m.teamPlayers[m.teamBId]![1])
        ..setBowler(m.teamPlayers[m.teamAId]![0])
        ..record(runs: 1);
      m.currentInnings!.closed = true;
      s.commit();
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Match tied'), findsWidgets);
      await tester.tap(find.text('Play super over'));
      await tester.pumpAndSettle();
      // Who bats first: the usual side (batted second) is listed first.
      await tester.tap(find.byKey(ValueKey('bat-first-${m.teamBId}')));
      await tester.pumpAndSettle();
      expect(m.currentInnings!.battingTeamId, m.teamBId);
      expect(find.text('Start super over'), findsOneWidget);
      expect(find.text('Cancel super over'), findsOneWidget);
      expect(m.superOverRounds, 1);
    });

    testWidgets('stats screen has records and teams tabs', (tester) async {
      phoneSize(tester);
      final s = await seededState();
      await tester.pumpWidget(wrap(s, const StatsScreen()));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Records'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Records'));
      await tester.pumpAndSettle();
      expect(
        find.text('Records appear once matches are saved'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Teams'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Teams'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Team results appear'), findsOneWidget);
    });
  });
}
