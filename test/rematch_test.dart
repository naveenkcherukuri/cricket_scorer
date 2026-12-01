import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/models/team.dart';
import 'package:cricket_scorer/screens/scoring_screen.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:cricket_scorer/services/match_command.dart';
import 'package:cricket_scorer/services/score_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'retire_superover_test.dart' show newMatch, playInnings;
import 'scoring_screen_test.dart' show phoneSize, wrap;

/// Lions v Tigers, saved teams, 1 over a side, nothing played yet.
Future<AppState> clubOfTwo({MatchType type = MatchType.twoInnings}) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await s.load();
  for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay']) {
    s.addPlayer(n);
  }
  String id(String n) => s.players.firstWhere((p) => p.name == n).id;
  s.saveTeam(name: 'Lions', playerIds: [id('Ann'), id('Bob'), id('Cid')]);
  s.saveTeam(name: 'Tigers', playerIds: [id('Dev'), id('Eve'), id('Fay')]);
  s.startMatch(
    teamA: s.teams[0],
    teamB: s.teams[1],
    overs: 1,
    type: type,
    battingFirstId: s.teams[0].id,
    chaseTarget: type == MatchType.chaseTarget ? 8 : null,
    tossWinnerId: s.teams[0].id,
    tossChoseBat: true,
  );
  return s;
}

/// Plays both innings: Lions score [a] per ball, Tigers [b].
void playOut(AppState s, List<int> a, [List<int>? b]) {
  final m = s.currentMatch!;
  playInnings(m, a);
  if (b != null) {
    m.startNextInnings();
    playInnings(m, b);
  }
  s.commit();
}

void main() {
  group('super over: choosing who bats first', () {
    CricketMatch tied() {
      final m = newMatch()..startNextInnings();
      playInnings(m, [1, 1, 1, 1, 1, 1]);
      m.startNextInnings();
      playInnings(m, [1, 1, 1, 1, 1, 1]);
      return m;
    }

    test('defaults to the side that batted second', () {
      final m = tied();
      expect(m.superOverDefaultBattingId, 'B');
      expect(m.startSuperOver().battingTeamId, 'B');
    });

    test('either side can be chosen; the other side chases', () {
      final m = tied();
      final so = m.startSuperOver(battingFirstId: 'A');
      expect(so.battingTeamId, 'A');
      playInnings(m, [1, 0, 0, 0, 0, 0]);
      final chase = m.startNextInnings();
      expect(chase.battingTeamId, 'B');
      expect(chase.target, 2);
    });

    test('a tied super over offers another, choosable again', () {
      final m = tied();
      m.startSuperOver(battingFirstId: 'A');
      playInnings(m, [1, 0, 0, 0, 0, 0]);
      m.startNextInnings();
      playInnings(m, [1, 0, 0, 0, 0, 0]);
      expect(m.canStartSuperOver, isTrue);
      expect(m.superOverDefaultBattingId, 'B');
      final so2 = m.startSuperOver(battingFirstId: 'A');
      expect(so2.battingTeamId, 'A');
      expect(m.superOverRounds, 2);
    });

    test('an unknown team is refused and changes nothing', () {
      final m = tied();
      expect(() => m.startSuperOver(battingFirstId: 'X'), throwsArgumentError);
      expect(m.superOverRounds, 0);
      expect(m.innings.length, 2);
    });

    test('the command checks the team too', () async {
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [1, 1, 1, 1, 1, 1]);
      final m = s.currentMatch!;
      expect(
        MatchCommand.startSuperOver(battingFirstId: 'X').apply(s),
        'That team is not in this match',
      );
      expect(
        MatchCommand.startSuperOver(battingFirstId: m.teamAId).apply(s),
        isNull,
      );
      expect(m.currentInnings!.battingTeamId, m.teamAId);
    });

    test('no super over without a tie, in any format', () async {
      final s = await clubOfTwo(type: MatchType.chaseTarget);
      playOut(s, [1, 1, 1, 1, 1, 1]);
      expect(s.currentMatch!.canStartSuperOver, isFalse);
      expect(s.currentMatch!.superOverDefaultBattingId, isNull);
    });
  });

  group('rematch', () {
    test('winner bats first: two innings', () async {
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]); // Tigers win
      final old = s.currentMatch!;
      expect(old.rematchBattingFirstId, old.teamBId);
    });

    test('winner bats first: a chase, either way', () async {
      final s = await clubOfTwo(type: MatchType.chaseTarget);
      playOut(s, [6, 1, 1]); // Lions chase 8 and get there
      expect(s.currentMatch!.rematchBattingFirstId, s.teams[0].id);

      final t = await clubOfTwo(type: MatchType.chaseTarget);
      playOut(t, [1, 1, 1, 1, 1, 1]); // Lions fall short
      expect(t.currentMatch!.rematchBattingFirstId, t.teams[1].id);
    });

    test('no winner to pick: a tie or a single innings', () async {
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [1, 1, 1, 1, 1, 1]);
      expect(s.currentMatch!.rematchBattingFirstId, isNull);
      final t = await clubOfTwo(type: MatchType.singleInnings);
      playOut(t, [1, 1, 1, 1, 1, 1]);
      expect(t.currentMatch!.rematchBattingFirstId, isNull);
      expect(t.currentMatch!.isComplete, isTrue);
    });

    test('saves the match once and starts the same set-up', () async {
      final s = await clubOfTwo(type: MatchType.chaseTarget);
      playOut(s, [6, 1, 1]);
      final old = s.currentMatch!;
      final ctl = ScoreController(s);
      expect(
        ctl.dispatch(MatchCommand.rematch(battingFirstId: old.teamBId)),
        isTrue,
      );
      expect(s.history.single.id, old.id);
      expect(s.history.single.statsApplied, isTrue);
      final next = s.currentMatch!;
      expect(next.id, isNot(old.id));
      expect(next.teamAId, old.teamAId);
      expect(next.teamBId, old.teamBId);
      expect(next.overs, 1);
      expect(next.type, MatchType.chaseTarget);
      expect(next.chaseTarget, 8);
      expect(next.currentInnings!.battingTeamId, old.teamBId);
      expect(next.currentInnings!.target, 8);
      expect(next.tossText, isNull, reason: 'no toss for a rematch');
      expect(next.innings.single.hasStarted, isFalse);
    });

    test('saved teams play with their current squads', () async {
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]);
      s.addPlayer('Gus');
      final gus = s.players.firstWhere((p) => p.name == 'Gus').id;
      final lions = s.teams[0];
      s.saveTeam(
        existing: lions,
        name: 'Lions',
        playerIds: [...lions.playerIds, gus],
      );
      expect(s.startRematch(s.currentMatch!, battingFirstId: lions.id), isNull);
      expect(s.currentMatch!.teamPlayers[lions.id], contains(gus));
      expect(s.currentMatch!.playerName(gus), 'Gus');
    });

    test('refused, saving nothing, when a side is now too small', () async {
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]);
      final m = s.currentMatch!;
      final lions = s.teams[0];
      // As if a club-mate's edit arrived; saveTeam itself would refuse it.
      lions.playerIds = lions.playerIds.take(2).toList();
      final err = s.startRematch(m, battingFirstId: lions.id);
      expect(err, contains('fewer than'));
      expect(identical(s.currentMatch, m), isTrue);
      expect(s.history, isEmpty);
    });

    test('refused when two players are now in both teams', () async {
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]);
      final lions = s.teams[0];
      lions.playerIds = [...lions.playerIds, ...s.teams[1].playerIds.take(2)];
      expect(
        s.startRematch(s.currentMatch!, battingFirstId: lions.id),
        contains('both teams'),
      );
      expect(s.history, isEmpty);
    });

    test('one-off sides keep their squad', () async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await s.load();
      for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay']) {
        s.addPlayer(n);
      }
      final ids = s.players.map((p) => p.id).toList();
      s.startMatch(
        teamA: Team(id: 'qa', name: 'Reds', playerIds: ids.sublist(0, 3)),
        teamB: Team(id: 'qb', name: 'Blues', playerIds: ids.sublist(3)),
        overs: 1,
        type: MatchType.twoInnings,
        battingFirstId: 'qa',
      );
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]);
      expect(s.startRematch(s.currentMatch!, battingFirstId: 'qb'), isNull);
      final next = s.currentMatch!;
      expect(next.teamName('qa'), 'Reds');
      expect(next.teamPlayers['qb'], ids.sublist(3));
      expect(s.teams, isEmpty, reason: 'one-off sides stay unsaved');
    });

    test('refused for an unfinished match or a stranger team', () async {
      final s = await clubOfTwo();
      final m = s.currentMatch!;
      expect(
        MatchCommand.rematch(battingFirstId: m.teamAId).apply(s),
        'The match is not over yet',
      );
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]);
      expect(
        MatchCommand.rematch(battingFirstId: 'X').apply(s),
        'That team is not in this match',
      );
      expect(s.history, isEmpty);
    });

    test('viewers cannot start one', () async {
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]);
      s.readOnly = true;
      final ctl = ScoreController(s);
      final m = s.currentMatch!;
      expect(
        ctl.dispatch(MatchCommand.rematch(battingFirstId: m.teamBId)),
        isFalse,
      );
      expect(identical(s.currentMatch, m), isTrue);
    });
  });

  group('match over screen', () {
    Future<void> openSheet(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('rematch')),
        200,
      );
      await tester.tap(find.byKey(const ValueKey('rematch')));
      await tester.pumpAndSettle();
    }

    testWidgets('Save & play again: last overs and the winner preselected', (
      tester,
    ) async {
      phoneSize(tester);
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]); // Tigers win
      final old = s.currentMatch!;
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      await openSheet(tester);
      // 1 over isn't a preset, so it is in the "Other" box.
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('rematch-custom-overs')))
            .controller!
            .text,
        '1',
      );
      await tester.tap(find.byKey(const ValueKey('rematch-start')));
      await tester.pumpAndSettle();
      expect(s.history.single.id, old.id);
      final next = s.currentMatch!;
      expect(next.overs, 1);
      expect(next.currentInnings!.battingTeamId, old.teamBId);
      expect(find.text('Start innings'), findsOneWidget);
    });

    testWidgets('overs and batting side can be changed in the sheet', (
      tester,
    ) async {
      phoneSize(tester);
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]);
      final old = s.currentMatch!;
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      await openSheet(tester);
      await tester.tap(find.byKey(const ValueKey('rematch-overs-8')));
      await tester.tap(find.byKey(ValueKey('rematch-bat-${old.teamAId}')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('rematch-start')));
      await tester.pumpAndSettle();
      expect(s.currentMatch!.overs, 8);
      expect(s.currentMatch!.currentInnings!.battingTeamId, old.teamAId);
      expect(s.currentMatch!.currentInnings!.maxOvers, 8);
    });

    testWidgets('dismissing the sheet saves nothing', (tester) async {
      phoneSize(tester);
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [6, 1]);
      final old = s.currentMatch!;
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      await openSheet(tester);
      await tester.tapAt(const Offset(10, 10)); // the barrier
      await tester.pumpAndSettle();
      expect(identical(s.currentMatch, old), isTrue);
      expect(s.history, isEmpty);
    });

    testWidgets('a tie: confirm, then pick who bats (none preselected)', (
      tester,
    ) async {
      phoneSize(tester);
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [1, 1, 1, 1, 1, 1]);
      final m = s.currentMatch!;
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      await openSheet(tester);
      await tester.tap(find.text('Save as tie'));
      await tester.pumpAndSettle();
      final start = find.byKey(const ValueKey('rematch-start'));
      expect(
        tester.widget<ButtonStyleButton>(start).onPressed,
        isNull,
        reason: 'no side chosen yet',
      );
      await tester.tap(find.byKey(ValueKey('rematch-bat-${m.teamBId}')));
      await tester.pump();
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(s.history.single.result, 'Match tied');
      expect(s.currentMatch!.currentInnings!.battingTeamId, m.teamBId);
    });

    testWidgets('super over lets the scorer pick who bats', (tester) async {
      phoneSize(tester);
      final s = await clubOfTwo();
      playOut(s, [1, 1, 1, 1, 1, 1], [1, 1, 1, 1, 1, 1]);
      final m = s.currentMatch!;
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Play super over'), 200);
      await tester.tap(find.text('Play super over'));
      await tester.pumpAndSettle();
      expect(find.text('Usual'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('bat-first-${m.teamAId}')));
      await tester.pumpAndSettle();
      expect(m.currentInnings!.isSuperOver, isTrue);
      expect(m.currentInnings!.battingTeamId, m.teamAId);
    });
  });

  group('rematch options', () {
    test('new overs and target are checked', () async {
      final s = await clubOfTwo(type: MatchType.chaseTarget);
      playOut(s, [6, 1, 1]);
      final m = s.currentMatch!;
      expect(
        s.startRematch(m, battingFirstId: m.teamAId, overs: 0),
        contains('between 1 and 50'),
      );
      expect(
        s.startRematch(m, battingFirstId: m.teamAId, overs: 1, chaseTarget: 99),
        contains('target'),
      );
      expect(s.history, isEmpty);
      expect(
        s.startRematch(m, battingFirstId: m.teamAId, overs: 5, chaseTarget: 40),
        isNull,
      );
      expect(s.currentMatch!.overs, 5);
      expect(s.currentMatch!.currentInnings!.target, 40);
    });
  });
}
