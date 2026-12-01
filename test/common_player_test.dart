import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/models/team.dart';
import 'package:cricket_scorer/screens/match_setup_screen.dart';
import 'package:cricket_scorer/screens/scoring_screen.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:cricket_scorer/services/match_command.dart';
import 'package:cricket_scorer/services/records.dart';
import 'package:cricket_scorer/services/scorecard_text.dart';
import 'package:cricket_scorer/services/match_stats.dart';
import 'package:cricket_scorer/services/score_controller.dart';
import 'package:cricket_scorer/ui/kit.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'scoring_screen_test.dart' show phoneSize, wrap;

/// Lions (Ann, Bob, Cid, Joe) v Tigers (Dev, Eve, Fay, Joe): Joe plays for
/// both sides. 1 over a side.
Future<AppState> withJoe() async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await s.load();
  for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay', 'Joe']) {
    s.addPlayer(n);
  }
  final joe = id(s, 'Joe');
  s.saveTeam(
    name: 'Lions',
    playerIds: [id(s, 'Ann'), id(s, 'Bob'), id(s, 'Cid'), joe],
  );
  s.saveTeam(
    name: 'Tigers',
    playerIds: [id(s, 'Dev'), id(s, 'Eve'), id(s, 'Fay'), joe],
  );
  s.startMatch(
    teamA: s.teams[0],
    teamB: s.teams[1],
    overs: 1,
    type: MatchType.twoInnings,
    battingFirstId: s.teams[0].id,
  );
  return s;
}

String id(AppState s, String name) =>
    s.players.firstWhere((p) => p.name == name).id;

void main() {
  group('match model', () {
    test('the shared player is in both line-ups of every innings', () async {
      final s = await withJoe();
      final m = s.currentMatch!;
      final joe = id(s, 'Joe');
      expect(m.commonPlayerId, joe);
      final inn = m.currentInnings!;
      expect(inn.battingPlayerIds, contains(joe));
      expect(inn.bowlingPlayerIds, contains(joe));
      expect(inn.maxWickets, 4);
      expect(m.scorecardName(joe), 'Joe ↔');
      expect(m.scorecardName(id(s, 'Ann')), 'Ann');
    });

    test('cannot open the batting and bowl at once', () async {
      final s = await withJoe();
      final joe = id(s, 'Joe');
      expect(
        MatchCommand.startInnings(
          striker: joe,
          nonStriker: id(s, 'Ann'),
          bowler: joe,
        ).apply(s),
        isNotNull,
      );
    });

    test('cannot bowl or catch while at the crease', () async {
      final s = await withJoe();
      final inn = s.currentMatch!.currentInnings!;
      final joe = id(s, 'Joe');
      inn
        ..setOpeners(joe, id(s, 'Ann'))
        ..setBowler(id(s, 'Dev'));
      expect(inn.canBowl(joe), isFalse);
      expect(inn.fielders, isNot(contains(joe)));
      expect(() => inn.setBowler(joe), throwsArgumentError);
      expect(
        () => inn.record(
          wicket: WicketType.caught,
          outBatterId: joe,
          fielderId: joe,
          newBatterId: id(s, 'Bob'),
        ),
        throwsArgumentError,
      );
      // Out, then free to bowl in the same innings.
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: joe,
        newBatterId: id(s, 'Bob'),
      );
      expect(inn.canBowl(joe), isTrue);
    });

    test('bowling, then coming in to bat: someone finishes the over', () async {
      final s = await withJoe();
      final inn = s.currentMatch!.currentInnings!;
      final joe = id(s, 'Joe');
      inn
        ..setOpeners(id(s, 'Ann'), id(s, 'Bob'))
        ..setBowler(joe);
      inn.record(runs: 1);
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: inn.strikerId,
        newBatterId: joe,
      );
      expect(inn.atCrease, contains(joe));
      expect(inn.bowlerId, isNull);
      expect(inn.needsBowlerMidOver, isTrue);
      expect(inn.canBowl(joe), isFalse);
      expect(MatchCommand.setBowler(id(s, 'Dev')).apply(s), isNull);
      inn.record(runs: 2);
      expect(inn.balls.last.bowlerId, id(s, 'Dev'));
      // Undo puts Joe back as the bowler.
      inn
        ..undo()
        ..undo();
      expect(inn.bowlerId, joe);
      expect(inn.atCrease, isNot(contains(joe)));
    });

    test('retiring in favour of the bowler also frees the over', () async {
      final s = await withJoe();
      final inn = s.currentMatch!.currentInnings!;
      final joe = id(s, 'Joe');
      inn
        ..setOpeners(id(s, 'Ann'), id(s, 'Bob'))
        ..setBowler(joe)
        ..record(runs: 1);
      inn.retire(batterId: id(s, 'Ann'), newBatterId: joe);
      expect(inn.needsBowlerMidOver, isTrue);
    });
  });

  group('setup', () {
    test('one shared player is fine; two are refused', () async {
      final s = await withJoe();
      expect(
        s.commonPlayersProblem(s.teams[0].playerIds, s.teams[1].playerIds),
        isNull,
      );
      final two = [...s.teams[1].playerIds, id(s, 'Ann')];
      expect(
        s.commonPlayersProblem(s.teams[0].playerIds, two),
        contains('Only one player'),
      );
      expect(
        () => s.startMatch(
          teamA: s.teams[0],
          teamB: Team(id: 'x', name: 'X', playerIds: two),
          overs: 1,
          type: MatchType.twoInnings,
          battingFirstId: s.teams[0].id,
        ),
        throwsArgumentError,
      );
    });

    testWidgets('quick sides: tap again to play for both sides', (
      tester,
    ) async {
      phoneSize(tester);
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await s.load();
      for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay', 'Joe']) {
        s.addPlayer(n);
      }
      await tester.pumpWidget(wrap(s, const MatchSetupScreen()));
      await tester.pumpAndSettle();
      for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay', 'Joe']) {
        await tester.tap(find.widgetWithText(FilterChip, n));
        await tester.pump();
      }
      // Joe went to side A (7th pick). Move to B, then both.
      final joe = id(s, 'Joe');
      Finder chip(IconData icon) =>
          find.byKey(ValueKey('side-chip-$joe-${icon.codePoint}'));
      // Clear of the pinned bottom bar.
      Future<void> show(Finder f) async {
        await Scrollable.ensureVisible(tester.element(f), alignment: .3);
        await tester.pump();
      }

      await show(chip(Icons.arrow_forward));
      await tester.tap(chip(Icons.arrow_forward));
      await tester.pump();
      expect(chip(Icons.arrow_forward), findsNothing);
      await show(chip(Icons.arrow_back));
      await tester.tap(chip(Icons.arrow_back));
      await tester.pump();
      expect(chip(Icons.arrow_forward), findsOneWidget);
      expect(chip(Icons.arrow_back), findsOneWidget);
      expect(
        find.byType(CommonBadge),
        findsNWidgets(3),
      ); // both chips + the note
    });
  });

  group('stats', () {
    Future<AppState> played() async {
      final s = await withJoe();
      final m = s.currentMatch!;
      final joe = id(s, 'Joe');
      // Lions: Joe opens and scores 6, then all singles.
      final a = m.currentInnings!
        ..setOpeners(joe, id(s, 'Ann'))
        ..setBowler(id(s, 'Dev'));
      a.record(runs: 6);
      for (var i = 0; i < 5; i++) {
        a.record(runs: 0);
      }
      // Tigers: Joe bats again (4) and Joe... can't bowl to himself, so Ann.
      final b = m.startNextInnings()
        ..setOpeners(joe, id(s, 'Dev'))
        ..setBowler(id(s, 'Ann'));
      b.record(runs: 4);
      for (var i = 0; i < 5; i++) {
        b.record(runs: 0);
      }
      s.commit();
      s.finishMatch();
      return s;
    }

    test('both innings count, as one match', () async {
      final s = await played();
      final joe = s.playerById(id(s, 'Joe'))!.stats;
      expect(joe.matches, 1);
      expect(joe.innings, 2);
      expect(joe.runs, 10);
    });

    test('records keep one line per side: two innings, one match', () async {
      final s = await played();
      final r = Records(s.history);
      final lines = r.playerLines(id(s, 'Joe'));
      expect(lines.length, 2);
      expect(lines.map((l) => l.runs).toSet(), {6, 4});
      expect(lines.every((l) => l.outcome == null), isTrue);
      expect(lines.map((l) => l.title).toSet(), {
        'for Lions vs Tigers',
        'for Tigers vs Lions',
      });
      expect(r.recentScores(id(s, 'Joe')).length, 2);
      expect(r.mostRuns().first.detail, '1 mat');
      expect(r.playerLines(id(s, 'Ann')).single.outcome, 'won');
    });

    test('two innings never add up to one fifty', () async {
      final s = await withJoe();
      final m = s.currentMatch!;
      final joe = id(s, 'Joe');
      // Pretend scores: 30 for Lions and 25 for Tigers.
      final a = m.currentInnings!
        ..setOpeners(joe, id(s, 'Ann'))
        ..setBowler(id(s, 'Dev'));
      for (final r in [6, 6, 6, 6, 6, 0]) {
        a.record(runs: r);
      }
      final b = m.startNextInnings()
        ..setOpeners(joe, id(s, 'Dev'))
        ..setBowler(id(s, 'Ann'));
      for (final r in [6, 6, 6, 6, 1]) {
        b.record(runs: r);
      }
      s.finishMatch();
      final r = Records(s.history);
      expect(r.fifties(joe), 0);
      expect(s.playerById(joe)!.stats.innings, 2);
      expect(s.playerById(joe)!.stats.highest, 30);
    });

    test('scorecards mark the player', () async {
      final s = await played();
      final text = scorecardText(s.history.single);
      expect(text, contains('Joe ↔ 6'));
      expect(text, contains('↔ Joe played for both sides'));
    });
  });

  test('a rematch keeps the shared player', () async {
    final s = await withJoe();
    final m = s.currentMatch!;
    final a = m.currentInnings!
      ..setOpeners(id(s, 'Ann'), id(s, 'Bob'))
      ..setBowler(id(s, 'Dev'));
    for (var i = 0; i < 6; i++) {
      a.record(runs: 1);
    }
    final b = m.startNextInnings()
      ..setOpeners(id(s, 'Dev'), id(s, 'Eve'))
      ..setBowler(id(s, 'Ann'));
    b.record(runs: 6);
    b.record(runs: 1);
    expect(m.isComplete, isTrue);
    expect(s.startRematch(m, battingFirstId: m.rematchBattingFirstId!), isNull);
    expect(s.currentMatch!.commonPlayerId, id(s, 'Joe'));
  });

  testWidgets('the scoring screen shows the badge', (tester) async {
    phoneSize(tester);
    final s = await withJoe();
    final inn = s.currentMatch!.currentInnings!
      ..setOpeners(id(s, 'Joe'), id(s, 'Ann'))
      ..setBowler(id(s, 'Dev'));
    expect(inn.hasStarted, isTrue);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    expect(find.byType(CommonBadge), findsOneWidget);
  });

  group('retiring a bowler mid-over', () {
    Future<(AppState, Innings)> threeBalls() async {
      final s = await withJoe();
      final inn = s.currentMatch!.currentInnings!
        ..setOpeners(id(s, 'Ann'), id(s, 'Bob'))
        ..setBowler(id(s, 'Dev'));
      for (var i = 0; i < 3; i++) {
        inn.record(runs: 1);
      }
      return (s, inn);
    }

    test('anyone can finish the over; the first keeps their balls', () async {
      final (s, inn) = await threeBalls();
      expect(inn.overInProgress, isTrue);
      expect(MatchCommand.setBowler(id(s, 'Eve')).apply(s), isNull);
      for (var i = 0; i < 3; i++) {
        inn.record(runs: 0);
      }
      final f = inn.bowlerFigures;
      expect(f[id(s, 'Dev')]!.balls, 3);
      expect(f[id(s, 'Eve')]!.balls, 3);
      expect(f[id(s, 'Eve')]!.maidens, 0, reason: 'a shared over');
    });

    test('neither may bowl the next over (Law 17.8)', () async {
      final s = await withJoe();
      final m = s.currentMatch!;
      // 2 overs this time, so there is a next over.
      final inn = Innings(
        battingTeamId: m.teamAId,
        bowlingTeamId: m.teamBId,
        battingPlayerIds: m.teamPlayers[m.teamAId]!,
        bowlingPlayerIds: m.teamPlayers[m.teamBId]!,
        maxOvers: 2,
      );
      m.innings
        ..clear()
        ..add(inn);
      inn
        ..setOpeners(id(s, 'Ann'), id(s, 'Bob'))
        ..setBowler(id(s, 'Dev'));
      for (var i = 0; i < 3; i++) {
        inn.record(runs: 1);
      }
      MatchCommand.setBowler(id(s, 'Eve')).apply(s);
      for (var i = 0; i < 3; i++) {
        inn.record(runs: 1);
      }
      expect(inn.needsBowler, isTrue);
      expect(inn.previousOverBowlerIds, {id(s, 'Dev'), id(s, 'Eve')});
      expect(
        MatchCommand.setBowler(id(s, 'Dev')).apply(s),
        'They bowled in the last over',
      );
      expect(
        MatchCommand.setBowler(id(s, 'Eve')).apply(s),
        'They bowled in the last over',
      );
      expect(inn.eligibleBowlers, containsAll([id(s, 'Fay'), id(s, 'Joe')]));
    });

    test('the rule gives way when nobody else could bowl', () {
      final inn =
          Innings(
              battingTeamId: 'A',
              bowlingTeamId: 'B',
              battingPlayerIds: ['a0', 'a1', 'a2'],
              bowlingPlayerIds: ['b0', 'b1'],
              maxOvers: 3,
            )
            ..setOpeners('a0', 'a1')
            ..setBowler('b0');
      for (var i = 0; i < 3; i++) {
        inn.record(runs: 1);
      }
      inn.setBowler('b1');
      for (var i = 0; i < 3; i++) {
        inn.record(runs: 1);
      }
      expect(inn.eligibleBowlers, ['b0', 'b1']);
    });

    test('the scorer is told when the bowler goes in to bat', () async {
      final s = await withJoe();
      final inn = s.currentMatch!.currentInnings!
        ..setOpeners(id(s, 'Ann'), id(s, 'Bob'))
        ..setBowler(id(s, 'Joe'))
        ..record(runs: 1);
      final ctl = ScoreController(s);
      expect(
        ctl.dispatch(
          MatchCommand.record(
            wicket: WicketType.bowled,
            outBatterId: inn.strikerId,
            newBatterId: id(s, 'Joe'),
          ),
        ),
        isTrue,
      );
      expect(ctl.noticeCount, 1);
      expect(ctl.lastNotice, contains('Joe stopped bowling to bat'));
    });

    test('commentary notes the change', () async {
      final (s, inn) = await threeBalls();
      MatchCommand.setBowler(id(s, 'Eve')).apply(s);
      inn.record(runs: 2);
      final notes = commentary(s.currentMatch!, inn).where((c) => c.note);
      expect(notes.single.text, 'Eve comes on to finish the over for Dev');
    });

    testWidgets('More › Retire bowler', (tester) async {
      phoneSize(tester);
      final (s, _) = await threeBalls();
      await tester.pumpWidget(wrap(s, const ScoringScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Retire bowler'));
      await tester.pumpAndSettle();
      expect(find.text('Retire or change bowler'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('change-bowler-${id(s, 'Eve')}')));
      await tester.pumpAndSettle();
      expect(s.currentMatch!.currentInnings!.bowlerId, id(s, 'Eve'));
      final ctl = Provider.of<ScoreController>(
        tester.element(find.byType(ScoringScreen)),
        listen: false,
      );
      expect(ctl.lastNotice, 'Eve finishes the over for Dev');
      expect(find.text('Eve finishes the over for Dev'), findsOneWidget);
    });
  });

  testWidgets('the bowler is never sent in to bat without asking', (
    tester,
  ) async {
    phoneSize(tester);
    final s = await withJoe();
    final inn = s.currentMatch!.currentInnings!
      ..setOpeners(id(s, 'Ann'), id(s, 'Bob'))
      ..setBowler(id(s, 'Joe'))
      ..record(
        wicket: WicketType.bowled,
        outBatterId: id(s, 'Ann'),
        newBatterId: id(s, 'Cid'),
      );
    expect(inn.availableBatters, [id(s, 'Joe')]);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Wicket'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('how-bowled')));
    await tester.pumpAndSettle();
    expect(find.text('Joe (bowling now)'), findsOneWidget);
    expect(
      tester
          .widget<ButtonStyleButton>(
            find.byKey(const ValueKey('wicket-confirm')),
          )
          .onPressed,
      isNull,
      reason: 'the scorer has to pick Joe themselves',
    );
  });
}
