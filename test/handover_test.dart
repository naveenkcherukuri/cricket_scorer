import 'package:cricket_scorer/screens/scorecard_screen.dart';
import 'package:cricket_scorer/screens/scoring_screen.dart';
import 'package:cricket_scorer/services/match_command.dart';
import 'package:cricket_scorer/services/score_controller.dart';
import 'package:flutter_test/flutter_test.dart';

import 'club_sync_test.dart' show FakeClub, clubState, seedTeams, startAndOpen;
import 'scoring_screen_test.dart' show phoneSize, wrap;

void main() {
  test('a scorer change is reported, with who from and to', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    final m = startAndOpen(s);
    club.snapshot(s);
    final seen = <String>[];
    club.mirror.onScorerChanged = (id, from, to) => seen.add('$id:$from>$to');
    club.docs['matches']![m.id] = {
      ...club.docs['matches']![m.id]!,
      'scorerUid': 'ravi',
    };
    club.snapshot(s);
    expect(seen, ['${m.id}:me>ravi']);
    // Handed over: no longer this phone's match; followed as a live one.
    expect(s.currentMatch, isNull);
    expect(s.liveMatches.single.id, m.id);
    expect(club.mirror.createdByOf(m.id), 'me');
  });

  test('a club viewer scores only the match handed to them', () async {
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    final m = startAndOpen(s);
    s.readOnly = true; // a club viewer...
    final ctl = ScoreController(s);
    expect(ctl.isScorer, isTrue, reason: '...who was handed this match');
    expect(ctl.dispatch(MatchCommand.record(runs: 4)), isTrue);
    expect(m.currentInnings!.totalRuns, 4);
    s.abandonMatch();
    expect(ctl.isScorer, isFalse);
    expect(ctl.dispatch(MatchCommand.record(runs: 1)), isFalse);
  });

  testWidgets('the old scorer\'s screen moves on to the match centre', (
    tester,
  ) async {
    phoneSize(tester);
    final club = FakeClub('me');
    final s = await clubState(club);
    seedTeams(s);
    final m = startAndOpen(s);
    club.snapshot(s);
    await tester.pumpWidget(wrap(s, const ScoringScreen()));
    await tester.pumpAndSettle();
    club.docs['matches']![m.id] = {
      ...club.docs['matches']![m.id]!,
      'scorerUid': 'ravi',
    };
    club.snapshot(s);
    await tester.pumpAndSettle();
    expect(find.byType(ScorecardScreen), findsOneWidget);
    expect(find.byType(ScoringScreen), findsNothing);
  });
}
