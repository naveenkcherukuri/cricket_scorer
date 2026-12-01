import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:cricket_scorer/services/match_command.dart';
import 'package:cricket_scorer/services/match_stats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'retire_superover_test.dart' show newMatch;

Innings started(CricketMatch m) {
  final inn = m.startNextInnings();
  inn.setOpeners('a0', 'a1');
  inn.setBowler('b0');
  return inn;
}

void main() {
  group('byes and leg byes', () {
    test('count as legal balls and extras, not batter or bowler runs', () {
      final m = newMatch(overs: 2);
      final inn = started(m);
      inn.record(runs: 2, extra: ExtraType.bye);
      inn.record(runs: 1, extra: ExtraType.legBye);

      expect(inn.totalRuns, 3);
      expect(inn.legalBalls, 2);
      expect(inn.byes, 2);
      expect(inn.legByes, 1);
      expect(inn.extras, 3);
      expect(inn.extrasText, 'Extras 3 (b 2, lb 1, wd 0, nb 0)');
      // The odd leg bye rotated strike.
      expect(inn.strikerId, 'a1');
      final a0 = inn.batterFigures['a0']!;
      expect(a0.runs, 0);
      expect(a0.balls, 2, reason: 'a bye is still a ball faced');
      expect(inn.bowlerFigures['b0']!.runs, 0);
      expect(inn.bowlerFigures['b0']!.balls, 2);
      expect(inn.balls[0].label, '2b');
      expect(inn.balls[1].label, '1lb');
    });

    test('a four byes is not a boundary for the batter', () {
      final m = newMatch(overs: 2);
      final inn = started(m);
      inn.record(runs: 4, extra: ExtraType.bye);
      expect(InningsStats(m, inn).fours, 0);
      expect(inn.batterFigures['a0']!.fours, 0);
    });

    test('a maiden survives byes', () {
      final m = newMatch(overs: 2);
      final inn = started(m);
      for (var i = 0; i < 5; i++) {
        inn.record();
      }
      inn.record(runs: 4, extra: ExtraType.legBye);
      expect(inn.bowlerFigures['b0']!.maidens, 1);
    });

    test('survive a save and reload', () {
      final m = newMatch(overs: 2);
      final inn = started(m);
      inn.record(runs: 3, extra: ExtraType.legBye);
      final back = CricketMatch.fromJson(m.toJson());
      expect(back.currentInnings!.balls.single.extra, ExtraType.legBye);
    });
  });

  group('this over strip', () {
    test('is empty once the next bowler is chosen', () {
      final m = newMatch(overs: 3);
      final inn = started(m);
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 1);
      }
      expect(inn.needsBowler, isTrue);
      expect(inn.currentOverBalls.length, 6, reason: 'last over shown');
      inn.setBowler('b1');
      expect(inn.currentOverBalls, isEmpty);
      inn.record(runs: 4);
      expect(inn.currentOverBalls.single.runs, 4);
    });
  });

  group('undo across innings', () {
    test('steps back: openers, then the innings, then the last ball', () {
      final m = newMatch(overs: 1);
      final first = started(m);
      for (var i = 0; i < 6; i++) {
        first.record(runs: 1);
      }
      expect(first.isComplete, isTrue);
      final second = m.startNextInnings();
      second
        ..setOpeners('b0', 'b1')
        ..setBowler('a0');

      expect(m.undoDescription, 'choice of openers');
      expect(m.undo(), isTrue);
      expect(second.hasStarted, isFalse);

      expect(m.undoDescription, 'start of this innings');
      expect(m.undo(), isTrue);
      expect(m.innings.length, 1);
      expect(m.canStartNextInnings, isTrue);

      expect(m.undo(), isTrue);
      expect(first.legalBalls, 5);
      expect(first.isComplete, isFalse);
    });

    test('nothing to undo before the first innings starts', () {
      final m = newMatch(overs: 1);
      m.startNextInnings();
      expect(m.undoDescription, isNull);
      expect(m.undo(), isFalse);
    });
  });

  group('engine validation', () {
    test('refuses impossible wickets and inputs', () {
      final m = newMatch(overs: 2);
      final inn = started(m);
      expect(() => inn.record(runs: -1), throwsArgumentError);
      expect(
        () => inn.record(
          extra: ExtraType.noBall,
          wicket: WicketType.bowled,
          outBatterId: 'a0',
          newBatterId: 'a2',
        ),
        throwsArgumentError,
      );
      expect(
        () => inn.record(
          wicket: WicketType.caught,
          outBatterId: 'a1', // the non-striker
          newBatterId: 'a2',
        ),
        throwsArgumentError,
      );
      expect(() => inn.record(newBatterId: 'a2'), throwsArgumentError);
      expect(inn.balls, isEmpty);
      // Stumped off a wide and run out off a leg bye are fine.
      inn.record(
        extra: ExtraType.wide,
        wicket: WicketType.stumped,
        outBatterId: 'a0',
        newBatterId: 'a2',
      );
      inn.record(
        runs: 1,
        extra: ExtraType.legBye,
        wicket: WicketType.runOut,
        outBatterId: 'a1',
        newBatterId: 'a3',
      );
      expect(inn.wickets, 2);
    });

    test('last over bowler cannot be brought back for the next over', () {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      final m = newMatch(overs: 3);
      s.currentMatch = m;
      final inn = started(m);
      for (var i = 0; i < 6; i++) {
        inn.record();
      }
      expect(MatchCommand.setBowler('b1').apply(s), isNull);
      expect(
        MatchCommand.setBowler('b0').apply(s),
        'They bowled the last over',
        reason: 'even via "change bowler" after a bowler was picked',
      );
    });

    test('a bad enum index from the wire is refused, not a crash', () {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      final m = newMatch(overs: 2);
      s.currentMatch = m;
      started(m);
      const cmd = MatchCommand(CommandType.record, {'r': 1, 'e': 99});
      expect(cmd.apply(s), 'Invalid command');
    });
  });

  group('stats', () {
    test('a wicket off a wide has the commentary ball position', () {
      final m = newMatch(overs: 2);
      final inn = started(m);
      for (var i = 0; i < 5; i++) {
        inn.record();
      }
      inn.record(
        extra: ExtraType.wide,
        wicket: WicketType.stumped,
        outBatterId: 'a0',
        newBatterId: 'a2',
      );
      expect(InningsStats(m, inn).fallOfWickets.single.overs, '0.6');
    });
  });

  group('persistence', () {
    test('a corrupt entry is skipped, the rest still loads', () async {
      SharedPreferences.setMockInitialValues({
        'players': '[{"id":"p1","name":"Ann"},{"broken":true}]',
        'teams': 'not json',
        'currentMatch': '{"id": 1}',
      });
      final s = AppState();
      await s.load();
      expect(s.loaded, isTrue);
      expect(s.players.single.name, 'Ann');
      expect(s.teams, isEmpty);
      expect(s.currentMatch, isNull);
      expect(s.loadError, isNotNull);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('teams.corrupt'), 'not json');
    });

    test('career stats are rebuilt from history on load', () async {
      SharedPreferences.setMockInitialValues({
        'players': '[{"id":"p1","name":"Ann","stats":{"runs":999}}]',
      });
      final s = AppState();
      await s.load();
      expect(s.players.single.stats.runs, 0);
    });

    test('a deleted player keeps their name from saved scorecards', () async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await s.load();
      final m = newMatch(overs: 1);
      s.currentMatch = m;
      expect(s.playerName('a0'), m.playerName('a0'));
    });
  });

  group('caught by (optional)', () {
    Innings ready() {
      final m = newMatch(overs: 2);
      return started(m);
    }

    test('scorecard and commentary name the catcher', () {
      final m = newMatch(overs: 2);
      final inn = started(m);
      inn.record(
        wicket: WicketType.caught,
        outBatterId: 'a0',
        newBatterId: 'a2',
        fielderId: 'b2',
      );
      final f = inn.batterFigures['a0']!;
      expect(dismissalText(m, f), 'c b2 b b0');
      expect(describeBall(inn.balls.last, m), 'WICKET! a0 c b2 b b0');
      // Survives a save and reload.
      final back = CricketMatch.fromJson(m.toJson());
      expect(back.currentInnings!.balls.last.fielderId, 'b2');
    });

    test('caught and bowled, and catcher not recorded', () {
      final m = newMatch();
      expect(m.howOut(WicketType.caught, 'b0', fielderId: 'b0'), 'c & b b0');
      expect(m.howOut(WicketType.caught, 'b0'), 'c b b0');
      expect(m.howOut(WicketType.lbw, 'b0'), 'lbw b b0');
    });

    test('only for catches, and only a fielder from the bowling side', () {
      final inn = ready();
      expect(
        () => inn.record(
          wicket: WicketType.bowled,
          outBatterId: 'a0',
          newBatterId: 'a2',
          fielderId: 'b1',
        ),
        throwsArgumentError,
      );
      expect(
        () => inn.record(
          wicket: WicketType.caught,
          outBatterId: 'a0',
          newBatterId: 'a2',
          fielderId: 'a3',
        ),
        throwsArgumentError,
      );
      expect(inn.balls, isEmpty);
    });
  });
}
