// Regression tests for the issues found in the October review.
import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:cricket_scorer/services/match_stats.dart';
import 'package:cricket_scorer/services/match_command.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

CricketMatch newMatch({int overs = 1, MatchType type = MatchType.twoInnings}) =>
    CricketMatch(
      id: 'm',
      createdAt: DateTime(2026, 1, 1),
      teamAId: 'A',
      teamBId: 'B',
      overs: overs,
      type: type,
      battingFirstId: 'A',
      teamNames: {'A': 'Lions', 'B': 'Tigers'},
      playerNames: {
        for (var i = 0; i < 3; i++) 'a$i': 'A$i',
        for (var i = 0; i < 3; i++) 'b$i': 'B$i',
      },
      teamPlayers: {
        'A': ['a0', 'a1', 'a2'],
        'B': ['b0', 'b1', 'b2'],
      },
    );

/// AppState holding [m] as the current match, on a fresh phone.
Future<AppState> stateWith(CricketMatch m) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await s.load();
  s.currentMatch = m;
  return s;
}

void main() {
  group('engine', () {
    test('innings ends when the last batter is out and only a retired '
        'batter who cannot return is left', () async {
      final m = newMatch(overs: 2);
      final inn = m.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      inn.retire(batterId: 'a0', newBatterId: 'a2');
      inn.record(wicket: WicketType.bowled, outBatterId: 'a2'); // a1 alone
      expect(inn.isSoloBatting, isTrue);
      inn.record(wicket: WicketType.bowled, outBatterId: 'a1'); // nobody in
      expect(inn.isAllOut, isTrue);
      expect(inn.isComplete, isTrue);
      expect(m.canStartNextInnings, isTrue);

      // The empty crease must not let the openers be chosen again.
      final s = await stateWith(m);
      expect(
        MatchCommand.startInnings(
          striker: 'a0',
          nonStriker: 'a2',
          bowler: 'b1',
        ).apply(s),
        'The innings has already started',
      );
      expect(inn.battingOrder, ['a0', 'a1', 'a2']);

      // Undo brings the last batter back.
      inn.undo();
      expect(inn.isComplete, isFalse);
      expect(inn.strikerId, 'a1');
    });

    test('super over can be cancelled after openers are picked', () {
      final m = newMatch();
      final first = m.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      for (var i = 0; i < 6; i++) {
        first.record(runs: 1);
      }
      final second = m.startNextInnings()
        ..setOpeners('b0', 'b1')
        ..setBowler('a0');
      for (var i = 0; i < 6; i++) {
        second.record(runs: 1);
      }
      expect(m.result, 'Match tied');
      m.startSuperOver().setOpeners('b0', 'b1');
      m.currentInnings!.setBowler('a0');
      expect(m.canCancelSuperOver, isTrue);
      m.cancelSuperOver();
      expect(m.result, 'Match tied');
      expect(m.currentInnings, same(second));
    });

    test('a wicket cannot bring in a dismissed batter or the partner', () {
      final m = newMatch(overs: 2);
      final inn = m.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: 'a0',
        newBatterId: 'a2',
      );
      expect(
        () => inn.record(
          wicket: WicketType.bowled,
          outBatterId: 'a2',
          newBatterId: 'a0', // already out
        ),
        throwsArgumentError,
      );
      expect(
        () => inn.record(
          wicket: WicketType.bowled,
          outBatterId: 'a2',
          newBatterId: 'a1', // the partner at the crease
        ),
        throwsArgumentError,
      );
      expect(inn.balls.length, 1, reason: 'refused balls are not recorded');
    });
  });

  group('commands', () {
    test(
      'malformed arguments are refused without changing the match',
      () async {
        final m = newMatch();
        m.startNextInnings();
        final s = await stateWith(m);
        const bad = MatchCommand(CommandType.startInnings, {
          's': 'a0',
          'n': 'a1',
        }); // no bowler
        expect(bad.apply(s), isNotNull);
        expect(m.currentInnings!.battingOrder, isEmpty);

        const wrongType = MatchCommand(CommandType.retire, {'o': 42});
        m.currentInnings!
          ..setOpeners('a0', 'a1')
          ..setBowler('b0');
        expect(wrongType.apply(s), isNotNull);
        expect(
          MatchCommand.setBowler('a0').apply(s),
          isNotNull,
          reason: 'not in the bowling side',
        );
      },
    );
  });

  group('stats', () {
    Future<AppState> playedState() async {
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await s.load();
      for (final n in ['X', 'A1', 'A2', 'B1', 'B2', 'B3']) {
        s.addPlayer(n);
      }
      return s;
    }

    String id(AppState s, String n) =>
        s.players.firstWhere((p) => p.name == n).id;

    void playOut(CricketMatch m, String striker, String non, String bowler) {
      final inn = m.currentInnings!
        ..setOpeners(striker, non)
        ..setBowler(bowler);
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 1);
      }
    }

    test(
      'finishing a match already in history does not count it twice',
      () async {
        final s = await playedState();
        s.saveTeam(
          name: 'L',
          playerIds: [id(s, 'X'), id(s, 'A1'), id(s, 'A2')],
        );
        s.saveTeam(
          name: 'T',
          playerIds: [id(s, 'B1'), id(s, 'B2'), id(s, 'B3')],
        );
        final m = s.startMatch(
          teamA: s.teams[0],
          teamB: s.teams[1],
          overs: 1,
          type: MatchType.singleInnings,
          battingFirstId: s.teams[0].id,
        );
        playOut(m, id(s, 'X'), id(s, 'A1'), id(s, 'B1'));
        // The same match arrives in a backup first, then is finished locally.
        s.importBackup({
          'app': 'cricket_scorer',
          'history': [m.toJson()],
        });
        s.currentMatch = m;
        s.finishMatch();
        expect(s.history.length, 1);
        expect(s.playerById(id(s, 'X'))!.stats.matches, 1);
        expect(s.currentMatch, isNull);
      },
    );

    test('a player listed in both squads plays one match', () async {
      final s = await playedState();
      s.saveTeam(name: 'L', playerIds: [id(s, 'X'), id(s, 'A1'), id(s, 'A2')]);
      s.saveTeam(name: 'T', playerIds: [id(s, 'X'), id(s, 'B1'), id(s, 'B2')]);
      final m = s.startMatch(
        teamA: s.teams[0],
        teamB: s.teams[1],
        overs: 1,
        type: MatchType.singleInnings,
        battingFirstId: s.teams[0].id,
      );
      playOut(m, id(s, 'A1'), id(s, 'A2'), id(s, 'B1'));
      s.finishMatch();
      expect(s.playerById(id(s, 'X'))!.stats.matches, 1);
    });

    test('over-end commentary shows figures at that over', () {
      final m = newMatch(overs: 3, type: MatchType.singleInnings);
      final inn = m.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 1);
      }
      inn.setBowler('b1');
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 0);
      }
      inn.setBowler('b0');
      for (var i = 0; i < 6; i++) {
        inn.record(runs: 4);
      }
      final ends = commentary(m, inn).where((c) => c.overEnd != null).toList();
      final over1 = ends.firstWhere((c) => c.overEnd!.number == 1);
      expect(over1.text, contains('B0 1.0-0-6-0'));
      final over3 = ends.firstWhere((c) => c.overEnd!.number == 3);
      expect(over3.text, contains('B0 2.0-0-30-0'));
    });

    test('a wicket on the sixth ball falls at 0.6', () {
      final m = newMatch(overs: 2, type: MatchType.singleInnings);
      final inn = m.startNextInnings()
        ..setOpeners('a0', 'a1')
        ..setBowler('b0');
      for (var i = 0; i < 5; i++) {
        inn.record(runs: 0);
      }
      inn.record(
        wicket: WicketType.bowled,
        outBatterId: 'a0',
        newBatterId: 'a2',
      );
      expect(InningsStats(m, inn).fallOfWickets.single.overs, '0.6');
    });
  });
}
