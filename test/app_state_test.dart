import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('player names must be unique, case-insensitive', () async {
    final s = AppState();
    await s.load();
    expect(s.addPlayer('Rahul'), isNull);
    expect(s.addPlayer(' rahul '), contains('already exists'));
    expect(s.addPlayer(''), isNotNull);
    expect(s.players.length, 1);
  });

  test('team size enforced', () async {
    final s = AppState();
    await s.load();
    for (var i = 0; i < 13; i++) {
      s.addPlayer('P$i');
    }
    final ids = s.players.map((p) => p.id).toList();
    expect(
      s.saveTeam(name: 'Tiny', playerIds: ids.take(2).toList()),
      isNotNull,
    );
    expect(s.saveTeam(name: 'Huge', playerIds: ids), isNotNull);
    expect(s.saveTeam(name: 'Ok', playerIds: ids.take(3).toList()), isNull);
    expect(
      s.saveTeam(name: 'ok', playerIds: ids.take(5).toList()),
      contains('already exists'),
    );
    expect(s.teams.length, 1);
  });

  test('finishing a match applies career stats once and persists', () async {
    final s = AppState();
    await s.load();
    for (final n in ['A1', 'A2', 'A3', 'B1', 'B2', 'B3']) {
      s.addPlayer(n);
    }
    String id(String n) => s.players.firstWhere((p) => p.name == n).id;
    s.saveTeam(name: 'A', playerIds: [id('A1'), id('A2'), id('A3')]);
    s.saveTeam(name: 'B', playerIds: [id('B1'), id('B2'), id('B3')]);
    final m = s.startMatch(
      teamA: s.teams[0],
      teamB: s.teams[1],
      overs: 1,
      type: MatchType.singleInnings,
      battingFirstId: s.teams[0].id,
    );
    final inn = m.currentInnings!;
    inn.setOpeners(id('A1'), id('A2'));
    inn.setBowler(id('B1'));
    inn.record(runs: 4);
    inn.record(runs: 6);
    inn.record(
      wicket: WicketType.bowled,
      outBatterId: id('A1'),
      newBatterId: id('A3'),
    );
    inn.record(runs: 1);
    inn.record(runs: 0);
    inn.record(runs: 2);
    expect(m.isComplete, isTrue);

    s.finishMatch();
    expect(s.currentMatch, isNull);
    expect(s.history.length, 1);

    final a1 = s.playerById(id('A1'))!.stats;
    expect(a1.matches, 1);
    expect(a1.innings, 1);
    expect(a1.runs, 10);
    expect(a1.balls, 3);
    expect(a1.fours, 1);
    expect(a1.sixes, 1);
    expect(a1.highest, 10);
    expect(a1.notOuts, 0);
    expect(a1.battingAverage, 10);

    final a2 = s.playerById(id('A2'))!.stats;
    expect(a2.notOuts, 1);
    expect(a2.battingAverage, isNull);

    final b1 = s.playerById(id('B1'))!.stats;
    expect(b1.matches, 1);
    expect(b1.ballsBowled, 6);
    expect(b1.runsConceded, 13);
    expect(b1.wickets, 1);
    expect(b1.bestBowling, '1/13');
    expect(s.playerById(id('B2'))!.stats.matches, 1);

    // Reload from storage: everything survives.
    await s.saved;
    final s2 = AppState();
    await s2.load();
    expect(s2.players.length, 6);
    expect(s2.teams.length, 2);
    expect(s2.history.length, 1);
    expect(s2.playerById(id('A1'))!.stats.runs, 10);
  });
}
