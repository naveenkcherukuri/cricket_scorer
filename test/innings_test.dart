import 'package:cricket_scorer/models/match.dart';
import 'package:flutter_test/flutter_test.dart';

Innings newInnings({int overs = 2, int? target, int batters = 4}) {
  final inn = Innings(
    battingTeamId: 'A',
    bowlingTeamId: 'B',
    battingPlayerIds: List.generate(batters, (i) => 'a$i'),
    bowlingPlayerIds: ['b0', 'b1', 'b2'],
    maxOvers: overs,
    target: target,
  );
  inn.setOpeners('a0', 'a1');
  inn.setBowler('b0');
  return inn;
}

void main() {
  group('strike rotation', () {
    test('odd runs swap striker, even runs keep it', () {
      final inn = newInnings();
      inn.record(runs: 1);
      expect(inn.strikerId, 'a1');
      inn.record(runs: 2);
      expect(inn.strikerId, 'a1');
      inn.record(runs: 3);
      expect(inn.strikerId, 'a0');
      expect(inn.totalRuns, 6);
    });

    test('end of over swaps ends and clears bowler', () {
      final inn = newInnings();
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 0);
      }
      expect(inn.legalBalls, 6);
      expect(inn.oversText, '1.0');
      expect(inn.strikerId, 'a1');
      expect(inn.bowlerId, isNull);
      expect(inn.needsBowler, isTrue);
      expect(inn.previousOverBowlerId, 'b0');
      expect(inn.canScore, isFalse);
      inn.setBowler('b1');
      expect(inn.canScore, isTrue);
    });

    test('a single off the last ball swaps twice (net no swap)', () {
      final inn = newInnings();
      for (var i = 0; i < 5; i++) {
        inn.record(runs: 0);
      }
      inn.record(runs: 1);
      // Run swap puts a1 on strike; over-end swap returns a0.
      expect(inn.strikerId, 'a0');
    });
  });

  group('extras', () {
    test('wide adds a run, no ball faced, bowler charged', () {
      final inn = newInnings();
      inn.record(extra: ExtraType.wide, runs: 0);
      inn.record(extra: ExtraType.wide, runs: 2);
      expect(inn.totalRuns, 4);
      expect(inn.wides, 4);
      expect(inn.legalBalls, 0);
      expect(inn.batterFigures['a0']!.balls, 0);
      expect(inn.bowlerFigures['b0']!.runs, 4);
      expect(inn.bowlerFigures['b0']!.balls, 0);
    });

    test('no ball: penalty to extras, bat runs to batter, ball faced', () {
      final inn = newInnings();
      inn.record(extra: ExtraType.noBall, runs: 4);
      expect(inn.totalRuns, 5);
      expect(inn.noBalls, 1);
      expect(inn.legalBalls, 0);
      final f = inn.batterFigures['a0']!;
      expect(f.runs, 4);
      expect(f.balls, 1);
      expect(f.fours, 1);
      expect(inn.bowlerFigures['b0']!.runs, 5);
    });

    test('declared single adds a run without crossing', () {
      final inn = newInnings();
      inn.record(runs: 1, declared: true);
      expect(inn.totalRuns, 1);
      expect(inn.legalBalls, 1);
      expect(inn.strikerId, 'a0');
      expect(inn.batterFigures['a0']!.runs, 1);
      expect(inn.batterFigures['a0']!.balls, 1);
      expect(inn.balls.last.label, '1D');
    });
  });

  group('wickets', () {
    test('bowled brings the new batter in at striker end', () {
      final inn = newInnings();
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: 'a0',
        newBatterId: 'a2',
      );
      expect(inn.wickets, 1);
      expect(inn.strikerId, 'a2');
      expect(inn.nonStrikerId, 'a1');
      expect(inn.battingOrder, ['a0', 'a1', 'a2']);
      expect(inn.yetToBat, ['a3']);
      final f = inn.batterFigures['a0']!;
      expect(f.isOut, isTrue);
      expect(f.dismissedByBowlerId, 'b0');
      expect(inn.bowlerFigures['b0']!.wickets, 1);
    });

    test('non-striker run out after one run, replaced at their end', () {
      final inn = newInnings();
      // a0 hits 1 -> batters cross, a1 now striker, a0 non-striker.
      // a1 (the original non-striker) is run out; not a bowler wicket.
      inn.record(
        runs: 1,
        wicket: WicketType.runOut,
        outBatterId: 'a1',
        newBatterId: 'a2',
      );
      expect(inn.totalRuns, 1);
      expect(inn.strikerId, 'a2');
      expect(inn.nonStrikerId, 'a0');
      expect(inn.batterFigures['a0']!.runs, 1);
      expect(inn.bowlerFigures['b0']!.wickets, 0);
    });

    test('run out off a wide is not a legal ball but still a wicket', () {
      final inn = newInnings();
      inn.record(
        extra: ExtraType.wide,
        wicket: WicketType.runOut,
        outBatterId: 'a0',
        newBatterId: 'a2',
      );
      expect(inn.legalBalls, 0);
      expect(inn.wickets, 1);
      expect(inn.totalRuns, 1);
    });

    test('last batter bats alone; all out only when every batter is out', () {
      final inn = newInnings(batters: 3);
      expect(inn.maxWickets, 3);
      inn.record(
        wicket: WicketType.caught,
        outBatterId: 'a0',
        newBatterId: 'a2',
      );
      expect(inn.yetToBat, isEmpty);
      // Nobody left to come in: a1 carries on alone.
      inn.record(wicket: WicketType.lbw, outBatterId: 'a2');
      expect(inn.isAllOut, isFalse);
      expect(inn.isComplete, isFalse);
      expect(inn.isSoloBatting, isTrue);
      expect(inn.strikerId, 'a1');
      expect(inn.nonStrikerId, isNull);
      expect(inn.atCrease, ['a1']);

      // Odd runs and over-end no longer swap anything.
      inn.record(runs: 1);
      expect(inn.strikerId, 'a1');
      for (var i = 0; i < 3; i++) {
        inn.record(runs: 0);
      }
      expect(inn.legalBalls, 6);
      expect(inn.strikerId, 'a1');
      expect(inn.needsBowler, isTrue);
      inn.setBowler('b1');

      inn.record(wicket: WicketType.bowled, outBatterId: 'a1');
      expect(inn.wickets, 3);
      expect(inn.isAllOut, isTrue);
      expect(inn.isComplete, isTrue);
      expect(() => inn.record(runs: 1), throwsStateError);
    });

    test('undo restores the partner after solo batting began', () {
      final inn = newInnings(batters: 3);
      inn.record(
        wicket: WicketType.caught,
        outBatterId: 'a0',
        newBatterId: 'a2',
      );
      inn.record(wicket: WicketType.lbw, outBatterId: 'a2');
      expect(inn.isSoloBatting, isTrue);
      inn.undo();
      expect(inn.strikerId, 'a2');
      expect(inn.nonStrikerId, 'a1');
      expect(inn.wickets, 1);
    });
  });

  group('innings end', () {
    test('overs complete', () {
      final inn = newInnings(overs: 1);
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 1);
      }
      expect(inn.oversComplete, isTrue);
      expect(inn.isComplete, isTrue);
      expect(
        inn.bowlerId,
        'b0',
        reason: 'no new bowler needed when innings is over',
      );
    });

    test('target reached ends the innings immediately', () {
      final inn = newInnings(target: 5);
      inn.record(runs: 4);
      expect(inn.isComplete, isFalse);
      expect(inn.runsRequired, 1);
      inn.record(runs: 2);
      expect(inn.targetReached, isTrue);
      expect(inn.isComplete, isTrue);
    });
  });

  group('undo', () {
    test('undo restores crease, bowler, batting order and totals', () {
      final inn = newInnings();
      for (var i = 0; i < 5; i++) {
        inn.record(runs: 1);
      }
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: inn.strikerId!,
        newBatterId: 'a2',
      );
      expect(inn.legalBalls, 6);
      expect(inn.bowlerId, isNull);
      final beforeStriker = inn.strikerId;
      expect(beforeStriker, isNotNull);

      expect(inn.undo(), isTrue);
      expect(inn.legalBalls, 5);
      expect(inn.wickets, 0);
      expect(inn.bowlerId, 'b0');
      expect(inn.battingOrder, ['a0', 'a1']);
      expect(inn.totalRuns, 5);
      expect(inn.strikerId, 'a1');
      expect(inn.nonStrikerId, 'a0');
    });

    test('undo on empty innings is a no-op', () {
      final inn = newInnings();
      expect(inn.undo(), isFalse);
    });

    test('closed innings can be reopened by undo', () {
      final inn = newInnings();
      inn.record(runs: 1);
      inn.closed = true;
      expect(inn.isComplete, isTrue);
      inn.undo();
      expect(inn.isComplete, isFalse);
    });
  });

  group('partnership and leaders', () {
    test('partnership resets after a wicket', () {
      final inn = newInnings();
      inn.record(runs: 4);
      inn.record(extra: ExtraType.wide);
      inn.record(runs: 1);
      expect(inn.partnershipRuns, 6);
      expect(inn.partnershipBalls, 2);
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: inn.strikerId!,
        newBatterId: 'a2',
      );
      expect(inn.partnershipRuns, 0);
      expect(inn.partnershipBalls, 0);
      inn.record(runs: 2);
      expect(inn.partnershipRuns, 2);
      expect(inn.partnershipBalls, 1);
    });

    test('top scorer and top bowler', () {
      final inn = newInnings();
      expect(inn.topScorer, isNull);
      expect(inn.topBowler, isNull);
      inn.record(runs: 6); // a0
      inn.record(runs: 1); // a0, strike to a1
      inn.record(runs: 4); // a1
      expect(inn.topScorer!.playerId, 'a0');
      expect(inn.topBowler!.playerId, 'b0');
      expect(inn.topBowler!.wickets, 0);
    });
  });

  group('bowling figures', () {
    test('maiden over counted, economy computed', () {
      final inn = newInnings(overs: 2);
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 0);
      }
      inn.setBowler('b1');
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 1);
      }
      expect(inn.bowlerFigures['b0']!.maidens, 1);
      expect(inn.bowlerFigures['b0']!.overs, '1.0');
      expect(inn.bowlerFigures['b1']!.maidens, 0);
      expect(inn.bowlerFigures['b1']!.economy, 6.0);
    });
  });

  group('match', () {
    CricketMatch newMatch(MatchType type, {int? chase}) => CricketMatch(
      id: 'm',
      createdAt: DateTime(2026, 1, 1),
      teamAId: 'A',
      teamBId: 'B',
      overs: 1,
      type: type,
      chaseTarget: chase,
      battingFirstId: 'A',
      teamNames: {'A': 'Alphas', 'B': 'Bravos'},
      playerNames: {
        for (var i = 0; i < 3; i++) 'a$i': 'A$i',
        for (var i = 0; i < 3; i++) 'b$i': 'B$i',
      },
      teamPlayers: {
        'A': ['a0', 'a1', 'a2'],
        'B': ['b0', 'b1', 'b2'],
      },
    );

    test('two innings: second innings chases first total + 1', () {
      final m = newMatch(MatchType.twoInnings);
      final first = m.startNextInnings();
      first.setOpeners('a0', 'a1');
      first.setBowler('b0');
      for (var i = 0; i < 6; i++) {
        first.record(runs: 2);
      }
      expect(first.totalRuns, 12);
      expect(m.isComplete, isFalse);
      expect(m.canStartNextInnings, isTrue);
      final second = m.startNextInnings();
      expect(second.battingTeamId, 'B');
      expect(second.target, 13);
      second.setOpeners('b0', 'b1');
      second.setBowler('a0');
      second.record(runs: 6);
      second.record(runs: 6);
      second.record(runs: 1);
      expect(m.isComplete, isTrue);
      expect(m.result, 'Bravos won by 3 wickets (3 balls left)');
    });

    test('two innings: defending side wins by runs; tie detected', () {
      final m = newMatch(MatchType.twoInnings);
      final first = m.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      for (var i = 0; i < 6; i++) {
        first.record(runs: 1);
      }
      final second = m.startNextInnings()
        ..setOpeners('b0', 'b1')
        ..setBowler('a0');
      for (var i = 0; i < 5; i++) {
        second.record(runs: 0);
      }
      second.record(runs: 4);
      expect(m.result, 'Alphas won by 2 runs');

      final tie = newMatch(MatchType.twoInnings);
      final t1 = tie.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      for (var i = 0; i < 6; i++) {
        t1.record(runs: 1);
      }
      final t2 = tie.startNextInnings()
        ..setOpeners('b0', 'b1')
        ..setBowler('a0');
      for (var i = 0; i < 6; i++) {
        t2.record(runs: 1);
      }
      expect(tie.result, 'Match tied');
    });

    test('chase target mode is a single innings with a fixed target', () {
      final m = newMatch(MatchType.chaseTarget, chase: 10);
      final inn = m.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      expect(inn.target, 10);
      expect(m.inningsPlanned, 1);
      inn.record(runs: 6);
      inn.record(runs: 4);
      expect(m.isComplete, isTrue);
      expect(m.canStartNextInnings, isFalse);
      expect(m.result, contains('reached the target'));
    });

    test('json round trip preserves state', () {
      final m = newMatch(MatchType.twoInnings);
      final inn = m.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      inn.record(runs: 1);
      inn.record(extra: ExtraType.noBall, runs: 2);
      inn.record(
        wicket: WicketType.runOut,
        outBatterId: 'a0',
        newBatterId: 'a2',
        runs: 1,
      );
      final copy = CricketMatch.fromJson(m.toJson());
      final c = copy.innings.first;
      expect(c.totalRuns, inn.totalRuns);
      expect(c.strikerId, inn.strikerId);
      expect(c.nonStrikerId, inn.nonStrikerId);
      expect(c.battingOrder, inn.battingOrder);
      expect(c.balls.last.wicket, WicketType.runOut);
      expect(copy.teamName('A'), 'Alphas');
    });
  });
}
