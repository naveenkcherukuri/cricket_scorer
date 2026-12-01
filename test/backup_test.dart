import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A phone with six players, two teams and one finished 1-over match.
Future<AppState> phoneWithHistory() async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await s.load();
  for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay']) {
    s.addPlayer(n);
  }
  String id(String n) => s.players.firstWhere((p) => p.name == n).id;
  s.saveTeam(name: 'Lions', playerIds: [id('Ann'), id('Bob'), id('Cid')]);
  s.saveTeam(name: 'Tigers', playerIds: [id('Dev'), id('Eve'), id('Fay')]);
  final m = s.startMatch(
    teamA: s.teams[0],
    teamB: s.teams[1],
    overs: 1,
    type: MatchType.singleInnings,
    battingFirstId: s.teams[0].id,
  );
  final inn = m.currentInnings!
    ..setOpeners(id('Ann'), id('Bob'))
    ..setBowler(id('Dev'));
  inn.record(runs: 4);
  inn.record(runs: 6);
  inn.record(runs: 1);
  inn.record(
    wicket: WicketType.bowled,
    outBatterId: inn.strikerId!,
    newBatterId: id('Cid'),
  );
  inn.record(runs: 0);
  inn.record(runs: 2);
  s.finishMatch();
  return s;
}

void main() {
  test('registry copy brings names and teams but no stats', () async {
    final host = await phoneWithHistory();
    SharedPreferences.setMockInitialValues({});
    final guest = AppState();
    await guest.load();
    guest.addPlayer('bob'); // already known, different case

    final r = guest.importRegistry(host.exportJson());
    expect(r.playersAdded, 5);
    expect(r.teamsAdded, 2);
    expect(guest.players.length, 6);
    expect(guest.players.where((p) => p.name.toLowerCase() == 'bob').length, 1);
    expect(guest.teams.map((t) => t.name), containsAll(['Lions', 'Tigers']));
    // Team members point at the guest's own player ids.
    for (final t in guest.teams) {
      for (final id in t.playerIds) {
        expect(guest.playerById(id), isNotNull);
      }
    }
    expect(guest.players.every((p) => p.stats.matches == 0), isTrue);

    // Doing it again changes nothing.
    expect(guest.importRegistry(host.exportJson()).isEmpty, isTrue);
  });

  test('backup restores everything onto a fresh phone', () async {
    final src = await phoneWithHistory();
    final json = src.exportJson();
    final ann = src.players.firstWhere((p) => p.name == 'Ann').stats;

    SharedPreferences.setMockInitialValues({});
    final dst = AppState();
    await dst.load();
    final r = dst.importBackup(json);
    expect(r.playersAdded, 6);
    expect(r.teamsAdded, 2);
    expect(r.matchesAdded, 1);
    expect(dst.history.length, 1);
    final ann2 = dst.players.firstWhere((p) => p.name == 'Ann').stats;
    expect(ann2.runs, ann.runs);
    expect(ann2.matches, 1);
    expect(dst.players.firstWhere((p) => p.name == 'Dev').stats.wickets, 1);
  });

  test(
    'backup merges into a phone with overlapping data without double counting',
    () async {
      final a = await phoneWithHistory();
      final json = a.exportJson();
      // Phone B has its own match with Ann already.
      final b = await phoneWithHistory();
      final annBefore = b.players.firstWhere((p) => p.name == 'Ann').stats.runs;

      final r = b.importBackup(json);
      expect(r.playersAdded, 0);
      expect(r.matchesAdded, 1);
      expect(b.history.length, 2);
      final annAfter = b.players.firstWhere((p) => p.name == 'Ann').stats;
      expect(annAfter.runs, annBefore * 2);
      expect(annAfter.matches, 2);
      // Importing the same backup again is a no-op.
      expect(b.importBackup(json).isEmpty, isTrue);
      expect(b.players.firstWhere((p) => p.name == 'Ann').stats.matches, 2);
    },
  );

  test('deleting a match removes its stats', () async {
    final s = await phoneWithHistory();
    expect(
      s.players.firstWhere((p) => p.name == 'Ann').stats.runs,
      greaterThan(0),
    );
    s.deleteHistory(s.history.first);
    expect(s.history, isEmpty);
    expect(s.players.every((p) => p.stats.matches == 0), isTrue);
  });

  test('rejects files that are not backups', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    expect(() => s.importBackup({'foo': 1}), throwsFormatException);
  });
}
