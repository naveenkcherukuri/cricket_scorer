import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/screens/scoring_screen.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:cricket_scorer/services/match_command.dart';
import 'package:cricket_scorer/services/match_stats.dart';
import 'package:cricket_scorer/services/records.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'common_player_test.dart' show withJoe, id;
import 'scoring_screen_test.dart' show phoneSize, wrap;

/// Lions batting, Dev bowling, 1 over a side, openers Ann & Bob.
Future<(AppState, Innings)> started({int overs = 1}) async {
  final s = await withJoe();
  final m = s.currentMatch!;
  final inn = Innings(
    battingTeamId: m.teamAId,
    bowlingTeamId: m.teamBId,
    battingPlayerIds: m.teamPlayers[m.teamAId]!,
    bowlingPlayerIds: m.teamPlayers[m.teamBId]!,
    maxOvers: overs,
  );
  m.innings
    ..clear()
    ..add(inn);
  inn
    ..setOpeners(id(s, 'Ann'), id(s, 'Bob'))
    ..setBowler(id(s, 'Dev'));
  return (s, inn);
}

void main() {
  group('fielders for run outs and stumpings', () {
    test('named in the dismissal', () async {
      final (s, inn) = await started();
      final m = s.currentMatch!;
      inn.record(
        wicket: WicketType.runOut,
        outBatterId: id(s, 'Ann'),
        newBatterId: id(s, 'Cid'),
        fielderId: id(s, 'Eve'),
      );
      inn.record(
        extra: ExtraType.wide,
        wicket: WicketType.stumped,
        outBatterId: id(s, 'Cid'),
        newBatterId: id(s, 'Joe'),
        fielderId: id(s, 'Fay'),
      );
      final f = inn.batterFigures;
      expect(dismissalText(m, f[id(s, 'Ann')]!), 'run out (Eve)');
      expect(dismissalText(m, f[id(s, 'Cid')]!), 'st Fay b Dev');
    });

    test('only for those dismissals, and never a batter', () async {
      final (s, inn) = await started();
      expect(
        () => inn.record(
          wicket: WicketType.bowled,
          outBatterId: id(s, 'Ann'),
          fielderId: id(s, 'Eve'),
        ),
        throwsArgumentError,
      );
    });

    test('count in career stats and records', () async {
      final (s, inn) = await started();
      final m = s.currentMatch!;
      inn
        ..record(
          wicket: WicketType.caught,
          outBatterId: id(s, 'Ann'),
          newBatterId: id(s, 'Cid'),
          fielderId: id(s, 'Dev'), // caught and bowled
        )
        ..record(
          wicket: WicketType.runOut,
          outBatterId: id(s, 'Bob'),
          newBatterId: id(s, 'Joe'),
          fielderId: id(s, 'Eve'),
        )
        ..record(
          wicket: WicketType.stumped,
          outBatterId: id(s, 'Cid'),
          fielderId: id(s, 'Eve'),
        );
      expect(m.innings.length, 1);
      // Finish: Lions all but out; end the innings and play a quick chase.
      inn.closed = true;
      final b = m.startNextInnings()
        ..setOpeners(id(s, 'Dev'), id(s, 'Eve'))
        ..setBowler(id(s, 'Ann'));
      b.record(runs: 6);
      expect(m.isComplete, isTrue);
      s.finishMatch();
      final dev = s.playerById(id(s, 'Dev'))!.stats;
      final eve = s.playerById(id(s, 'Eve'))!.stats;
      expect(dev.catches, 1);
      expect(eve.runOuts, 1);
      expect(eve.stumpings, 1);
      final board = Records(s.history).mostDismissalsAsFielder();
      expect(board.first.playerId, id(s, 'Eve'));
      expect(board.first.detail, '1 ro · 1 st');
    });
  });

  group('shared overs', () {
    test('the summary names both bowlers and is nobody\'s maiden', () async {
      final (s, inn) = await started(overs: 2);
      final m = s.currentMatch!;
      for (var i = 0; i < 3; i++) {
        inn.record();
      }
      MatchCommand.setBowler(id(s, 'Eve')).apply(s);
      for (var i = 0; i < 3; i++) {
        inn.record();
      }
      final over = InningsStats(m, inn).overs.first;
      expect(over.bowlersText(m), 'Dev & Eve');
      expect(over.isMaiden, isFalse);
      final end = commentary(m, inn).firstWhere((c) => c.overEnd != null);
      expect(end.text, contains('Dev 0.3-0-0-0'));
      expect(end.text, contains('Eve 0.3-0-0-0'));
    });
  });

  group('undoing a bowler change', () {
    test('undo takes back just the change', () async {
      final (s, inn) = await started();
      final m = s.currentMatch!;
      inn.record(runs: 1);
      MatchCommand.setBowler(id(s, 'Eve')).apply(s);
      expect(m.undoDescription, 'bowler change (back to Dev)');
      expect(m.undo(), isTrue);
      expect(inn.bowlerId, id(s, 'Dev'));
      expect(inn.balls.length, 1);
      expect(m.undoDescription, startsWith('last ball'));
    });

    test('two changes in a row undo back to the first bowler', () async {
      final (s, inn) = await started();
      inn.record(runs: 1);
      MatchCommand.setBowler(id(s, 'Eve')).apply(s);
      MatchCommand.setBowler(id(s, 'Fay')).apply(s);
      s.currentMatch!.undo();
      expect(inn.bowlerId, id(s, 'Dev'));
    });

    test('after a ball, undo takes back the ball, not the change', () async {
      final (s, inn) = await started();
      inn.record(runs: 1);
      MatchCommand.setBowler(id(s, 'Eve')).apply(s);
      inn.record(runs: 2);
      expect(inn.canUndoBowlerChange, isFalse);
      s.currentMatch!.undo();
      expect(inn.bowlerId, id(s, 'Eve'));
      expect(inn.balls.length, 1);
    });

    test('works before the first ball too (wrong opening bowler)', () async {
      final (s, inn) = await started();
      MatchCommand.setBowler(id(s, 'Eve')).apply(s);
      s.currentMatch!.undo();
      expect(inn.bowlerId, id(s, 'Dev'));
      expect(inn.hasStarted, isTrue, reason: 'openers stay');
    });

    test('survives a save and reload', () async {
      final (s, inn) = await started();
      inn.record(runs: 1);
      MatchCommand.setBowler(id(s, 'Eve'), injured: true).apply(s);
      final back = CricketMatch.fromJson(s.currentMatch!.toJson());
      final i2 = back.currentInnings!;
      expect(i2.canUndoBowlerChange, isTrue);
      expect(i2.barredBowlerIds, {id(s, 'Dev')});
      back.undo();
      expect(i2.bowlerId, id(s, 'Dev'));
      expect(i2.barredBowlerIds, isEmpty);
    });
  });

  group('injured bowlers', () {
    test('barred for the rest of the innings', () async {
      final (s, inn) = await started(overs: 4);
      inn.record(runs: 1);
      MatchCommand.setBowler(id(s, 'Eve'), injured: true).apply(s);
      for (var i = 0; i < 5; i++) {
        inn.record();
      }
      MatchCommand.setBowler(id(s, 'Fay')).apply(s);
      for (var i = 0; i < 6; i++) {
        inn.record();
      }
      // Over 3: Dev sat out over 2 but is hurt, so still can't bowl.
      expect(inn.bowlerBarredReason(id(s, 'Dev')), 'Retired hurt');
      expect(MatchCommand.setBowler(id(s, 'Dev')).apply(s), 'Retired hurt');
      expect(inn.eligibleBowlers, contains(id(s, 'Eve')));
    });

    test('not barred when simply replaced', () async {
      final (s, inn) = await started(overs: 3);
      inn.record(runs: 1);
      MatchCommand.setBowler(id(s, 'Eve')).apply(s);
      expect(inn.barredBowlerIds, isEmpty);
    });

    test('the bar gives way if nobody else could bowl', () {
      final inn =
          Innings(
              battingTeamId: 'A',
              bowlingTeamId: 'B',
              battingPlayerIds: ['a0', 'a1', 'a2'],
              bowlingPlayerIds: ['b0', 'b1'],
              maxOvers: 3,
            )
            ..setOpeners('a0', 'a1')
            ..setBowler('b0')
            ..record();
      inn.setBowler('b1', barCurrent: true);
      for (var i = 0; i < 5; i++) {
        inn.record();
      }
      // Both bowled the last over and b0 is hurt: the last-over rule gives
      // way first, so b1 carries on rather than the injured b0.
      expect(inn.eligibleBowlers, ['b1']);
      // Only when even that leaves nobody may the injured bowler come back.
      inn.barredBowlerIds.add('b1');
      expect(inn.eligibleBowlers, ['b0', 'b1']);
    });

    testWidgets('the retire sheet has an injured switch', (tester) async {
      phoneSize(tester);
      final (s, inn) = await started();
      inn.record(runs: 1);
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retire bowler'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('bowler-injured')));
      await tester.pump();
      await tester.tap(find.byKey(ValueKey('change-bowler-${id(s, 'Eve')}')));
      await tester.pumpAndSettle();
      expect(inn.bowlerId, id(s, 'Eve'));
      expect(inn.barredBowlerIds, {id(s, 'Dev')});
      expect(
        find.text('Eve finishes the over for Dev (Dev retired hurt)'),
        findsOneWidget,
      );
    });
  });

  testWidgets('wicket sheet: run out by a fielder', (tester) async {
    phoneSize(tester);
    final (s, inn) = await started();
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wicket').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run out'));
    await tester.pumpAndSettle();
    // Steps open one after another: who, runs, then the fielder.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Ann (striker)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ro-runs-0')));
    await tester.pumpAndSettle();
    expect(find.text('Run out by'), findsOneWidget);
    final eve = find.byKey(ValueKey('fielder-${id(s, 'Eve')}'));
    await tester.ensureVisible(eve);
    await tester.tap(eve);
    await tester.pump();
    await tester.pumpAndSettle();
    final cid = find.byKey(ValueKey('new-${id(s, 'Cid')}'));
    await tester.ensureVisible(cid);
    await tester.tap(cid);
    await tester.pump();
    await tester.ensureVisible(find.text('Confirm'));
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(inn.balls.single.fielderId, id(s, 'Eve'));
    expect(inn.balls.single.wicket, WicketType.runOut);
  });
}
