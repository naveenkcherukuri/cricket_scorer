import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/services/app_state.dart';
import 'package:cricket_scorer/services/match_command.dart';
import 'package:flutter_test/flutter_test.dart';

import 'club_sync_test.dart' show FakeClub, clubState, seedTeams, startAndOpen;
import 'rematch_test.dart' show clubOfTwo;
import 'retire_superover_test.dart' show playInnings;

void main() {
  group('chase-a-target ties', () {
    // Lions chase 8 in one over.
    Future<AppState> chase(List<int> runs) async {
      final s = await clubOfTwo(type: MatchType.chaseTarget);
      playInnings(s.currentMatch!, runs);
      return s;
    }

    test('one short of the target is a tie', () async {
      final s = await chase([6, 1, 0, 0, 0, 0]); // 7, target 8
      final m = s.currentMatch!;
      expect(m.isComplete, isTrue);
      expect(m.result, 'Scores level: match tied');
      expect(m.winnerTeamId, isNull);
      expect(m.rematchBattingFirstId, isNull);
      expect(m.canStartSuperOver, isTrue);
      expect(m.superOverDefaultBattingId, m.teamAId, reason: 'chased last');
    });

    test('short by more, or reaching it, is not', () async {
      final short = (await chase([6, 0, 0, 0, 0, 0])).currentMatch!;
      expect(short.result, 'Lions fell short by 2 runs');
      expect(short.winnerTeamId, short.teamBId);
      expect(short.canStartSuperOver, isFalse);
      final won = (await chase([6, 2])).currentMatch!;
      expect(won.winnerTeamId, won.teamAId);
      expect(won.canStartSuperOver, isFalse);
    });

    test('a super over decides it; the scorer picks who bats', () async {
      final s = await chase([6, 1, 0, 0, 0, 0]);
      final m = s.currentMatch!;
      expect(
        MatchCommand.startSuperOver(battingFirstId: m.teamBId).apply(s),
        isNull,
      );
      final so = m.currentInnings!;
      expect(so.isSuperOver, isTrue);
      expect(so.battingTeamId, m.teamBId);
      expect(so.maxOvers, 1);
      expect(so.target, isNull);
      playInnings(m, [4, 0, 0, 0, 0, 0]);
      final chase2 = m.startNextInnings();
      expect(chase2.battingTeamId, m.teamAId);
      expect(chase2.target, 5);
      playInnings(m, [1, 0, 0, 0, 0, 0]);
      expect(m.result, 'Match tied (Tigers won the Super Over)');
      expect(m.winnerTeamId, m.teamBId);
      expect(m.rematchBattingFirstId, m.teamBId);
    });

    test('a tied super over offers another', () async {
      final s = await chase([6, 1, 0, 0, 0, 0]);
      final m = s.currentMatch!;
      m.startSuperOver();
      playInnings(m, [2, 0, 0, 0, 0, 0]);
      m.startNextInnings();
      playInnings(m, [2, 0, 0, 0, 0, 0]);
      expect(m.result, 'Match tied (Super Over tied)');
      expect(m.canStartSuperOver, isTrue);
      m.startSuperOver();
      expect(m.superOverRoundOf(m.currentInnings!), 2);
    });

    test('career stats leave the super over out', () async {
      final s = await chase([6, 1, 0, 0, 0, 0]);
      final m = s.currentMatch!;
      m.startSuperOver();
      playInnings(m, [6, 6, 0, 0, 0, 0]);
      m.startNextInnings();
      playInnings(m, [1, 0, 0, 0, 0, 0]);
      s.finishMatch();
      final runs = s.players.fold(0, (n, p) => n + p.stats.runs);
      expect(runs, 7);
    });
  });

  group('who may delete a club match', () {
    test('the scorer who started it; the match records them', () async {
      final club = FakeClub('me');
      final s = await clubState(club);
      seedTeams(s);
      final m = startAndOpen(s);
      expect(club.docs['matches']![m.id]!['createdBy'], 'me');
      expect(s.canDeleteMatch(m), isTrue);
    });

    test('taking a match over keeps who started it, and no delete', () async {
      final club = FakeClub('me');
      final s = await clubState(club);
      seedTeams(s);
      final m = startAndOpen(s);
      // Someone else's match that I then take over.
      club.docs['matches']![m.id] = {
        ...club.docs['matches']![m.id]!,
        'createdBy': 'ann',
      };
      club.snapshot(s);
      expect(s.canDeleteMatch(s.currentMatch!), isFalse);
      s.currentMatch!.currentInnings!.record(runs: 1);
      s.commit();
      expect(club.last.single.data!['createdBy'], 'ann');
      club.owner = true;
      expect(s.canDeleteMatch(s.currentMatch!), isTrue, reason: 'the owner');
    });

    test('older documents: whoever was scoring when first seen', () async {
      final club = FakeClub('me');
      final s = await clubState(club);
      seedTeams(s);
      final m = startAndOpen(s);
      final doc = Map<String, dynamic>.from(club.docs['matches']![m.id]!)
        ..remove('createdBy')
        ..['scorerUid'] = 'ann';
      club.docs['matches']!['old'] = {
        ...doc,
        'status': 'done',
        'match': {...(doc['match'] as Map), 'id': 'old'},
      };
      club.snapshot(s);
      final old = s.history.firstWhere((h) => h.id == 'old');
      expect(s.canDeleteMatch(old), isFalse);
    });

    test('on this phone\'s own data, always', () async {
      final s = await clubOfTwo();
      expect(s.canDeleteMatch(s.currentMatch!), isTrue);
    });
  });
}
