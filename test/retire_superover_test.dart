import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/services/match_command.dart';
import 'package:flutter_test/flutter_test.dart';

Innings newInnings({int overs = 2, int batters = 4}) {
  final inn = Innings(
    battingTeamId: 'A',
    bowlingTeamId: 'B',
    battingPlayerIds: List.generate(batters, (i) => 'a$i'),
    bowlingPlayerIds: ['b0', 'b1', 'b2'],
    maxOvers: overs,
  );
  inn.setOpeners('a0', 'a1');
  inn.setBowler('b0');
  return inn;
}

CricketMatch newMatch({int overs = 1}) => CricketMatch(
  id: 'm1',
  createdAt: DateTime(2026, 10, 6),
  teamAId: 'A',
  teamBId: 'B',
  overs: overs,
  type: MatchType.twoInnings,
  battingFirstId: 'A',
  teamNames: {'A': 'Lions', 'B': 'Tigers'},
  playerNames: {
    for (final t in ['a', 'b'])
      for (var i = 0; i < 4; i++) '$t$i': '$t$i',
  },
  teamPlayers: {
    'A': ['a0', 'a1', 'a2', 'a3'],
    'B': ['b0', 'b1', 'b2', 'b3'],
  },
);

/// Plays out [m]'s current innings: openers, then [runs] per legal ball
/// until the innings completes (overs done or target reached).
void playInnings(CricketMatch m, List<int> runs) {
  final inn = m.currentInnings!;
  final bat = inn.battingPlayerIds;
  final bowl = inn.bowlingPlayerIds;
  inn.setOpeners(bat[0], bat[1]);
  inn.setBowler(bowl[0]);
  var over = 0;
  for (final r in runs) {
    if (inn.isComplete) break;
    if (inn.needsBowler) inn.setBowler(bowl[++over % bowl.length]);
    inn.record(runs: r);
  }
}

void main() {
  group('retired hurt', () {
    test('is not a wicket or a ball, and the new batter takes their end', () {
      final inn = newInnings();
      inn.record(runs: 2); // a0 on strike
      inn.retire(batterId: 'a0', newBatterId: 'a2');
      expect(inn.wickets, 0);
      expect(inn.legalBalls, 1);
      expect(inn.totalRuns, 2);
      expect(inn.strikerId, 'a2');
      expect(inn.nonStrikerId, 'a1');
      final f = inn.batterFigures;
      expect(f['a0']!.retiredHurt, isTrue);
      expect(f['a0']!.isOut, isFalse);
      expect(f['a0']!.balls, 1);
      expect(f['a2']!.balls, 0);
      expect(inn.bowlerFigures['b0']!.balls, 1);
      expect(inn.retiredBatters, ['a0']);
      expect(inn.availableBatters, ['a3', 'a0']);
    });

    test('ends the partnership', () {
      final inn = newInnings();
      inn.record(runs: 4);
      inn.retire(batterId: 'a1', newBatterId: 'a2');
      expect(inn.partnershipRuns, 0);
      inn.record(runs: 1);
      expect(inn.partnershipRuns, 1);
    });

    test('is allowed between overs, and undo restores the empty bowler', () {
      final inn = newInnings();
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 0);
      }
      expect(inn.needsBowler, isTrue);
      inn.retire(batterId: inn.strikerId!, newBatterId: 'a2');
      expect(inn.needsBowler, isTrue);
      expect(inn.undo(), isTrue);
      expect(inn.bowlerId, isNull);
      expect(inn.battingOrder, ['a0', 'a1']);
    });

    test('a retired batter can come back at a wicket, in their old slot', () {
      final inn = newInnings(batters: 3);
      inn.retire(batterId: 'a0', newBatterId: 'a2');
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: 'a2',
        newBatterId: 'a0',
      );
      expect(inn.atCrease, containsAll(['a0', 'a1']));
      expect(inn.battingOrder, ['a0', 'a1', 'a2']);
      expect(inn.retiredBatters, isEmpty);
      expect(inn.batterFigures['a0']!.retiredHurt, isFalse);
      // Undoing the return must not drop a0 from the batting order.
      inn.undo();
      expect(inn.battingOrder, ['a0', 'a1', 'a2']);
      expect(inn.retiredBatters, ['a0']);
    });

    test('with nobody to come in, the partner bats alone', () {
      final inn = newInnings(batters: 2);
      inn.retire(batterId: 'a0');
      expect(inn.isSoloBatting, isTrue);
      expect(inn.strikerId, 'a1');
      expect(
        () => inn.retire(batterId: 'a1'),
        throwsArgumentError,
        reason: 'the last batter cannot leave the crease empty',
      );
    });

    test('survives JSON and is labelled RH', () {
      final inn = newInnings();
      inn.retire(batterId: 'a0', newBatterId: 'a2');
      final back = Innings.fromJson(inn.toJson());
      expect(back.balls.single.retired, isTrue);
      expect(back.balls.single.label, 'RH');
      expect(back.batterFigures['a0']!.retiredHurt, isTrue);
    });
  });

  group('super over', () {
    CricketMatch tiedMatch() {
      final m = newMatch();
      m.startNextInnings();
      playInnings(m, [1, 1, 1, 1, 1, 1]);
      m.startNextInnings();
      playInnings(m, [1, 1, 1, 1, 1, 1]);
      return m;
    }

    test('is offered only for a tie', () {
      final m = tiedMatch();
      expect(m.isComplete, isTrue);
      expect(m.result, 'Match tied');
      expect(m.canStartSuperOver, isTrue);

      final won = newMatch();
      won.startNextInnings();
      playInnings(won, [1, 1, 1, 1, 1, 1]);
      won.startNextInnings();
      playInnings(won, [6, 1]);
      expect(won.canStartSuperOver, isFalse);
    });

    test('second side bats first, one over, two wickets', () {
      final m = tiedMatch();
      final so = m.startSuperOver();
      expect(m.isComplete, isFalse);
      expect(so.isSuperOver, isTrue);
      expect(so.battingTeamId, 'B'); // B batted second in the match
      expect(so.maxOvers, 1);
      expect(so.maxWickets, 2);
      expect(so.target, isNull);
      expect(m.superOverRoundOf(so), 1);
    });

    test('decides the match and stays out of the main result maths', () {
      final m = tiedMatch();
      m.startSuperOver();
      playInnings(m, [6, 4, 0, 0, 0, 0]); // B: 10
      final chase = m.startNextInnings();
      expect(chase.battingTeamId, 'A');
      expect(chase.target, 11);
      playInnings(m, [1, 1, 1, 1, 1, 1]); // A: 6
      expect(m.isComplete, isTrue);
      expect(m.winnerTeamId, 'B');
      expect(m.result, 'Match tied (Tigers won the Super Over)');
      expect(m.mainInnings.length, 2);
    });

    test('ends after two wickets', () {
      final m = tiedMatch();
      final so = m.startSuperOver();
      so.setOpeners('b0', 'b1');
      so.setBowler('a0');
      so.record(
        wicket: WicketType.bowled,
        outBatterId: 'b0',
        newBatterId: 'b2',
      );
      expect(so.isComplete, isFalse);
      so.record(wicket: WicketType.bowled, outBatterId: 'b2');
      expect(so.isComplete, isTrue);
    });

    test('a tied super over allows another, and it is numbered', () {
      final m = tiedMatch();
      m.startSuperOver();
      playInnings(m, [1, 1, 1, 1, 1, 1]);
      m.startNextInnings();
      playInnings(m, [1, 1, 1, 1, 1, 1]);
      expect(m.result, 'Match tied (Super Over tied)');
      expect(m.canStartSuperOver, isTrue);
      final so2 = m.startSuperOver();
      expect(so2.battingTeamId, 'A'); // A batted last in super over 1
      expect(m.superOverRoundOf(so2), 2);
      playInnings(m, [4, 0, 0, 0, 0, 0]);
      m.startNextInnings();
      playInnings(m, [0, 0, 0, 0, 0, 0]);
      expect(m.result, 'Match tied (Lions won the 2nd Super Over)');
    });

    test('can be cancelled before the first ball', () {
      final m = tiedMatch();
      m.startSuperOver();
      expect(m.canCancelSuperOver, isTrue);
      m.cancelSuperOver();
      expect(m.superOverRounds, 0);
      expect(m.innings.length, 2);
      expect(m.result, 'Match tied');
    });

    test('round-trips through JSON and commands', () {
      final m = tiedMatch();
      expect(MatchCommand.startSuperOver().type, CommandType.startSuperOver);
      m.startSuperOver();
      final back = CricketMatch.fromJson(m.toJson());
      expect(back.superOverRounds, 1);
      expect(back.innings.last.isSuperOver, isTrue);
      expect(back.innings.last.maxWickets, 2);
    });
  });
}
