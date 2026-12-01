import 'dart:convert';

import 'package:cricket_scorer/cloud/club_sync.dart';
import 'package:cricket_scorer/cloud/presence.dart';
import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Records pushes instead of talking to Firestore, and lets a test play
/// back "the club" by feeding the writes in as snapshots.
class FakeClub implements CloudSink {
  FakeClub(String uid) : mirror = ClubMirror(uid);
  final ClubMirror mirror;
  final docs = <String, Map<String, Map<String, dynamic>>>{
    'players': {},
    'teams': {},
    'matches': {},
  };
  List<ClubWrite> last = [];
  bool owner = false;

  @override
  bool canDelete(String matchId) => mirror.canDelete(matchId, isOwner: owner);

  @override
  void push(AppState s) {
    last = mirror.diff(s);
    for (final w in last) {
      if (w.data == null) {
        docs[w.collection]!.remove(w.id);
      } else {
        // Through JSON, as Firestore would store it.
        docs[w.collection]![w.id] =
            jsonDecode(jsonEncode(w.data)) as Map<String, dynamic>;
      }
    }
  }

  List<ClubDoc> _list(String c) => [
    for (final e in docs[c]!.entries) (id: e.key, data: e.value),
  ];

  /// Delivers the club's current documents, like snapshot listeners.
  void snapshot(AppState s) {
    mirror
      ..onPlayers(s, _list('players'))
      ..onTeams(s, _list('teams'))
      ..onMatches(s, _list('matches'));
  }
}

Future<AppState> clubState(FakeClub club) async {
  SharedPreferences.setMockInitialValues({});
  final s = AppState();
  await s.load();
  await s.attachCloud(club);
  return s;
}

void seedTeams(AppState s) {
  for (final n in ['Ann', 'Bob', 'Cid', 'Dev', 'Eve', 'Fay']) {
    s.addPlayer(n);
  }
  String id(String n) => s.players.firstWhere((p) => p.name == n).id;
  s.saveTeam(name: 'Lions', playerIds: [id('Ann'), id('Bob'), id('Cid')]);
  s.saveTeam(name: 'Tigers', playerIds: [id('Dev'), id('Eve'), id('Fay')]);
}

CricketMatch startAndOpen(AppState s) {
  final m = s.startMatch(
    teamA: s.teams[0],
    teamB: s.teams[1],
    overs: 1,
    type: MatchType.singleInnings,
    battingFirstId: s.teams[0].id,
  );
  final inn = m.currentInnings!;
  inn
    ..setOpeners(inn.battingPlayerIds[0], inn.battingPlayerIds[1])
    ..setBowler(inn.bowlingPlayerIds[0]);
  s.commit();
  return m;
}

void main() {
  test('local changes are written once, and only what changed', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    s.addPlayer('Ann');
    expect(club.last.single.toString(), startsWith('set players/'));
    s.commit(); // nothing changed
    expect(club.last, isEmpty);
  });

  test('scoring a ball writes just the live match', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    final m = startAndOpen(s);
    expect(club.docs['matches']![m.id]!['status'], 'live');
    expect(club.docs['matches']![m.id]!['scorerUid'], 'me');

    m.currentInnings!.record(runs: 4);
    s.commit();
    expect(club.last.map((w) => '$w'), ['set matches/${m.id}']);
  });

  test('our own writes coming back do not replace the match in use', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    final m = startAndOpen(s);
    m.currentInnings!.record(runs: 1);
    s.commit();
    final player = s.players.first;
    club.snapshot(s);
    expect(identical(s.currentMatch, m), isTrue);
    expect(identical(s.players.first, player), isTrue);
    s.commit();
    expect(club.last, isEmpty, reason: 'no echo writes');
  });

  test('finishing files the match as done; abandoning deletes it', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    final m = startAndOpen(s);
    for (var i = 0; i < 6; i++) {
      m.currentInnings!.record();
    }
    s.commit();
    s.finishMatch();
    expect(club.docs['matches']![m.id]!['status'], 'done');
    expect(s.history.single.id, m.id);

    final m2 = startAndOpen(s);
    expect(club.docs['matches']!.containsKey(m2.id), isTrue);
    s.abandonMatch();
    expect(club.last.map((w) => '$w'), ['delete matches/${m2.id}']);
    expect(club.docs['matches']!.containsKey(m2.id), isFalse);
  });

  test('deleting a player or team deletes its document', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    s.deleteTeam(s.teams.first);
    expect(club.last.map((w) => '$w').toList(), hasLength(1));
    expect('${club.last.single}', startsWith('delete teams/'));
    s.deletePlayer(s.players.first);
    expect(club.last.any((w) => '$w'.startsWith('delete players/')), isTrue);
  });

  group('another member', () {
    test(
      'their live match is followed, not scored, until taken over',
      () async {
        final scorer = FakeClub('bob');
        final bobs = await clubState(scorer);
        seedTeams(bobs);
        final m = startAndOpen(bobs);
        m.currentInnings!.record(runs: 6);
        bobs.commit();

        // My phone sees the same club documents.
        final mine = FakeClub('me');
        mine.docs.addAll(scorer.docs);
        final s = await clubState(mine);
        mine.snapshot(s);
        expect(s.currentMatch, isNull);
        expect(s.liveMatches.single.currentInnings!.totalRuns, 6);
        expect(s.players, hasLength(6));

        // Taking over: the document's scorer becomes me.
        mine.docs['matches']![m.id]!['scorerUid'] = 'me';
        mine.snapshot(s);
        expect(s.currentMatch?.id, m.id);
        expect(s.liveMatches, isEmpty);
      },
    );

    test('their finished matches count in my stats', () async {
      final scorer = FakeClub('bob');
      final bobs = await clubState(scorer);
      seedTeams(bobs);
      final m = startAndOpen(bobs);
      m.currentInnings!.record(runs: 4);
      for (var i = 0; i < 5; i++) {
        m.currentInnings!.record();
      }
      bobs.commit();
      bobs.finishMatch();

      final mine = FakeClub('me');
      mine.docs.addAll(scorer.docs);
      final s = await clubState(mine);
      mine.snapshot(s);
      expect(s.history, hasLength(1));
      final ann = s.players.firstWhere((p) => p.name == 'Ann');
      expect(ann.stats.runs, 4);
      expect(ann.stats.matches, 1);
      s.commit();
      expect(
        mine.last,
        isEmpty,
        reason: 'other members\' data is not rewritten',
      );
    });
  });

  test('club mode leaves the phone\'s own saved data alone', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.addPlayer('Mine');
    await s.saved;
    final club = FakeClub('me');
    await s.attachCloud(club);
    s.addPlayer('Club player');
    await s.saved;
    await s.detachCloud();
    expect(s.players.map((p) => p.name), ['Mine']);
  });

  test('a club opened while loading wins over the late load', () async {
    SharedPreferences.setMockInitialValues({
      'players': jsonEncode([
        {'id': 'p1', 'name': 'Local'},
      ]),
    });
    final s = AppState();
    final loading = s.load();
    await s.attachCloud(FakeClub('me'));
    await loading;
    expect(s.players, isEmpty);
  });

  test('a late snapshot never winds back the match being scored', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    final m = startAndOpen(s);
    m.currentInnings!.record(runs: 1);
    s.commit();
    // Keep the club's copy from after ball 1...
    final stale = Map<String, dynamic>.from(club.docs['matches']![m.id]!);
    m.currentInnings!.record(runs: 4); // ...then score ball 2
    s.commit();
    // ...and deliver the ball-1 snapshot late.
    club.docs['matches']![m.id] = stale;
    club.snapshot(s);
    expect(identical(s.currentMatch, m), isTrue);
    expect(s.currentMatch!.currentInnings!.totalRuns, 5);
    // The next push re-sends the newest copy.
    s.commit();
    expect(club.last.map((w) => '$w'), ['set matches/${m.id}']);
    expect(
      (club.docs['matches']![m.id]!['match'] as Map)['innings'],
      isNotEmpty,
    );
  });

  test('names longer than the club allows are shortened', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    s.addPlayer('x' * 80);
    final name = club.docs['players']!.values.single['name'] as String;
    expect(name.length, 60);
    s.commit();
    expect(club.last, isEmpty, reason: 'no rewrite loop');
  });

  test('switching back never saves club data as the phone\'s own', () async {
    SharedPreferences.setMockInitialValues({});
    final s = AppState();
    await s.load();
    s.addPlayer('Mine');
    await s.saved;
    await s.attachCloud(FakeClub('me'));
    s.addPlayer('Club player');
    final back = s.detachCloud();
    s.commit(); // e.g. a tap while switching
    await back;
    await s.saved;
    final again = AppState();
    await again.load();
    expect(again.players.map((p) => p.name), ['Mine']);
  });

  test('each write of a match is the next version, never going back', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    final m = startAndOpen(s);
    int version() => club.docs['matches']![m.id]!['version'] as int;
    final v0 = version();
    m.currentInnings!.record(runs: 1);
    s.commit();
    expect(version(), v0 + 1);
    // A late snapshot carrying an older version doesn't wind it back.
    final stale = Map<String, dynamic>.from(club.docs['matches']![m.id]!)
      ..['version'] = v0;
    club.docs['matches']![m.id] = stale;
    club.snapshot(s);
    m.currentInnings!.record(runs: 2);
    s.commit();
    expect(version(), v0 + 2);
  });

  test(
    'copying the phone\'s data into a club merges without duplicates',
    () async {
      // The phone's own data: 6 players, 2 teams and a finished match.
      SharedPreferences.setMockInitialValues({});
      final s = AppState();
      await s.load();
      seedTeams(s);
      final m = startAndOpen(s);
      for (var i = 0; i < 6; i++) {
        m.currentInnings!.record(runs: 1);
      }
      s.commit();
      s.finishMatch();
      await s.saved;

      // A club that already has one of those players (Ann) by name.
      final club = FakeClub('me');
      await s.attachCloud(club);
      s.addPlayer('Ann');
      expect(club.docs['players'], hasLength(1));

      final first = s.importBackup(await s.localBackup());
      expect(club.docs['players'], hasLength(6), reason: 'Ann merged by name');
      expect(club.docs['teams'], hasLength(2));
      expect(club.docs['matches']!.values.single['status'], 'done');
      expect(first.matchesAdded, 1);
      expect(s.players.firstWhere((p) => p.name == 'Ann').stats.matches, 1);

      // Running it again adds nothing.
      final again = s.importBackup(await s.localBackup());
      expect(again.isEmpty, isTrue);
      expect(club.last, isEmpty);

      // The phone's own data is untouched.
      await s.detachCloud();
      expect(s.players, hasLength(6));
      expect(s.history, hasLength(1));
    },
  );

  test('grouped writes leave the live match until it is flushed', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    final m = startAndOpen(s);
    m.currentInnings!.record(runs: 2);
    final held = club.mirror.diff(s, includeLive: false);
    expect(held.where((w) => w.collection == 'matches'), isEmpty);
    // Still pending, so the next full diff writes it, with the next version.
    final v = club.docs['matches']![m.id]!['version'] as int;
    final now = club.mirror.diff(s);
    expect(now.map((w) => '$w'), ['set matches/${m.id}']);
    expect(now.single.data!['version'], v + 1);
  });

  group('presenceByMatch', () {
    final now = DateTime(2026, 10, 17, 12);
    ({String id, Map<String, dynamic> data}) doc(
      String uid,
      String match,
      String role, {
      String? name,
      DateTime? at,
    }) => (
      id: uid,
      data: {'matchId': match, 'role': role, 'name': name ?? uid, 'at': at},
    );

    test('splits scorers and watchers per match, sorted by name', () {
      final p = presenceByMatch([
        doc('a', 'm1', 'scoring'),
        doc('z', 'm1', 'viewing', name: 'Zed'),
        doc('b', 'm1', 'viewing', name: 'Bea'),
        doc('c', 'm2', 'viewing'),
      ], now);
      expect(p['m1']!.scorers.map((e) => e.uid), ['a']);
      expect(p['m1']!.viewers.map((e) => e.name), ['Bea', 'Zed']);
      expect(p['m2']!.viewerCount, 1);
      expect(p['m1']!.othersThan('a'), isTrue);
      expect(p['m2']!.othersThan('c'), isFalse);
    });

    test('stale heartbeats drop off; pending timestamps count as now', () {
      final p = presenceByMatch([
        doc(
          'old',
          'm1',
          'viewing',
          at: now.subtract(const Duration(minutes: 2)),
        ),
        doc(
          'new',
          'm1',
          'viewing',
          at: now.subtract(const Duration(seconds: 30)),
        ),
        doc('pending', 'm1', 'viewing'),
      ], now);
      expect(p['m1']!.viewers.map((e) => e.uid), ['new', 'pending']);
    });

    test('ignores idle docs and blank names', () {
      final p = presenceByMatch([
        (id: 'x', data: <String, dynamic>{'role': 'viewing'}),
        doc('y', 'm1', 'scoring', name: '  '),
      ], now);
      expect(p.keys, ['m1']);
      expect(p['m1']!.scorers.single.name, 'Someone');
    });
  });

  group('bad or hostile club data', () {
    test('one unreadable match does not stop the others', () async {
      final club = FakeClub('me');
      final s = await clubState(club);
      seedTeams(s);
      final m = startAndOpen(s);
      final good = club.docs['matches']![m.id]!;
      club.docs['matches']!['bad1'] = {
        'status': 'done',
        'version': 'x',
        'match': {'id': 'bad1'},
      };
      club.docs['matches']!['bad2'] = {
        ...good,
        'status': 'done',
        'match': {
          ...(good['match'] as Map),
          'id': 'bad2',
          'teamPlayers': {
            'x': [1, 2],
          },
        },
      };
      final otherJson = Map<String, dynamic>.from(good['match'] as Map)
        ..['id'] = 'ok';
      club.docs['matches']!['ok'] = {
        ...good,
        'status': 'done',
        'match': otherJson,
      };
      club.snapshot(s);
      expect(s.history.map((h) => h.id), ['ok']);
      expect(identical(s.currentMatch, m), isTrue);
    });

    test('a document posing as another match is ignored', () async {
      final club = FakeClub('me');
      final s = await clubState(club);
      seedTeams(s);
      final m = startAndOpen(s);
      final forged = Map<String, dynamic>.from(
        club.docs['matches']![m.id]!['match'] as Map,
      );
      club.docs['matches']!['x'] = {
        'status': 'done',
        'scorerUid': 'mallory',
        'version': 1,
        'match': forged, // its id is my live match's
      };
      club.snapshot(s);
      expect(s.history, isEmpty);
      s.commit();
      expect(club.docs['matches']![m.id]!['status'], 'live');
    });

    test('a refused write is retried with the right version', () async {
      final club = FakeClub('me');
      final s = await clubState(club);
      seedTeams(s);
      final m = startAndOpen(s);
      club.snapshot(s);
      final v = club.docs['matches']![m.id]!['version'] as int;
      m.currentInnings!.record(runs: 1);
      final refused = club.mirror.diff(s);
      expect(refused.single.data!['version'], v + 1);
      club.mirror.rollback([m.id]); // the server said no
      final retry = club.mirror.diff(s);
      expect(retry.map((w) => '$w'), ['set matches/${m.id}']);
      expect(retry.single.data!['version'], v + 1);
    });

    test('the same account scoring on two phones: the newer copy wins', () async {
      final club = FakeClub('me');
      final s = await clubState(club);
      seedTeams(s);
      final m = startAndOpen(s);
      club.snapshot(s);
      // The other phone wrote two more balls (versions this phone never sent).
      final theirs = CricketMatch.fromJson(m.toJson());
      theirs.currentInnings!
        ..record(runs: 4)
        ..record(runs: 6);
      final doc = club.docs['matches']![m.id]!;
      club.docs['matches']![m.id] = {
        ...doc,
        'version': (doc['version'] as int) + 2,
        'match': theirs.toJson(),
      };
      club.snapshot(s);
      expect(s.currentMatch!.currentInnings!.totalRuns, 10);
      // and writing carries on from their version, not over it
      s.currentMatch!.currentInnings!.record(runs: 1);
      s.commit();
      expect(club.last.single.data!['version'], (doc['version'] as int) + 3);
    });
  });

  group('presence cannot be faked', () {
    final now = DateTime(2026, 10, 17, 12);
    test('odd times and names are dropped or neutralised', () {
      final p = presenceByMatch([
        (id: 'a', data: {'matchId': 'm', 'role': 'viewing', 'at': 'forever'}),
        (
          id: 'b',
          data: {
            'matchId': 'm',
            'role': 'viewing',
            'at': now.add(const Duration(days: 365)),
          },
        ),
        (id: 'c', data: {'matchId': 'm', 'role': 'viewing', 'name': 42}),
      ], now);
      expect(p['m']!.viewers.map((e) => e.uid), ['c']);
      expect(p['m']!.viewers.single.name, 'Someone');
    });
  });
}
