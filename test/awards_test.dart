import 'package:cricket_scorer/models/match.dart';
import 'package:cricket_scorer/models/player.dart';
import 'package:cricket_scorer/screens/history_screen.dart';
import 'package:cricket_scorer/screens/stats_screen.dart';
import 'package:cricket_scorer/services/awards.dart';
import 'package:cricket_scorer/services/records.dart';
import 'package:cricket_scorer/services/pdf_export.dart';
import 'package:cricket_scorer/services/scorecard_text.dart';
import 'package:cricket_scorer/widgets/day_card.dart';
import 'package:cricket_scorer/widgets/overall_card.dart';
import 'package:cricket_scorer/widgets/player_card.dart';
import 'package:cricket_scorer/widgets/share_list_card.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'retire_superover_test.dart' show playInnings;
import 'scoring_screen_test.dart' show phoneSize, seededState, wrap;

/// Lions (a0..a3) v Tigers (b0..b3), 1 over a side, played out with the
/// given runs per ball for each side.
CricketMatch game(String id, DateTime at, List<int> a, List<int> b) {
  final m = CricketMatch(
    id: id,
    createdAt: at,
    teamAId: 'A',
    teamBId: 'B',
    overs: 1,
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
  m.startNextInnings();
  playInnings(m, a);
  m.startNextInnings();
  playInnings(m, b);
  return m;
}

/// A valid PDF document.
void expectPdf(Uint8List bytes) {
  expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
  expect(latin1.decode(bytes.sublist(bytes.length - 6)).trim(), '%%EOF');
}

/// Page objects in a PDF.
int pages(Uint8List bytes) =>
    RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(bytes)).length;

const six = [6, 6, 6, 6, 6, 6];
const dots = [0, 0, 0, 0, 0, 0];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('impact points', () {
    test('batting, bowling and fielding parts add up', () {
      final m = game('m', DateTime(2026, 11, 28), dots, dots);
      final l = PlayerMatchLine(m, 'a0', 'A')
        ..batted = true
        ..runs = 52
        ..balls = 40
        ..fours = 5
        ..sixes = 2;
      // 52 + 5 + 2*2 + 16 (fifty) + (52-40)/2
      expect(impactPoints(l), 83);

      final bowler = PlayerMatchLine(m, 'b0', 'B')
        ..bowled = true
        ..wickets = 3
        ..runsConceded = 10
        ..ballsBowled = 12
        ..catches = 1;
      // 3*20 + 8 (three-for) + (12-10) + 8 (catch)
      expect(impactPoints(bowler), 78);
    });
  });

  group('player of the match', () {
    test('goes to the biggest impact', () {
      final m = game('m', DateTime(2026, 11, 28), six, dots);
      expect(m.isComplete, isTrue);
      final p = playerOfTheMatch(m)!;
      // 36 runs + 12 (sixes) + 8 (thirty) + 15 (SR) + 6 (six dots bowled).
      expect(p.playerId, 'a0');
      expect(p.points, 77);
      expect(p.summary, '36* (6) · 0/0');
      expect(scorecardText(m), contains('Player of the match: a0'));
    });

    test('wins count for the winning side only (the points tie-break)', () {
      final m = game('m', DateTime(2026, 11, 28), [1, 1, 1, 1, 1, 1], dots);
      final byId = {
        for (final p in rankPerformances([m])) p.playerId: p,
      };
      expect(byId['a0']!.wins, 1, reason: 'Lions won');
      expect(byId['b0']!.wins, 0);
    });
  });

  group('days', () {
    test('matches group by calendar day, newest first', () {
      final history = [
        game('m3', DateTime(2026, 11, 30, 9), dots, dots),
        game('m2', DateTime(2026, 11, 28, 15), six, dots),
        game('m1', DateTime(2026, 11, 28, 10), six, dots),
      ];
      final days = groupByDay(history);
      expect(days.map((d) => d.day), [
        DateTime(2026, 11, 30),
        DateTime(2026, 11, 28),
      ]);
      final sat = days[1];
      expect(sat.matches.map((m) => m.id), ['m2', 'm1']);
      expect(sat.runs, 72);
      expect(sat.sixes, 12);
      expect(sat.wickets, 0);
      // a0 hit 36 in each: player of the day, over both matches.
      final potd = sat.playerOfTheDay!;
      expect(potd.playerId, 'a0');
      expect(potd.matches, 2);
      expect(potd.runs, 72);
      expect(sat.topScorer!.playerId, 'a0');
    });

    test('day labels', () {
      final now = DateTime(2026, 12, 2, 18);
      expect(dayLabel(DateTime(2026, 12, 2), now: now), 'Today');
      expect(dayLabel(DateTime(2026, 12, 1), now: now), 'Yesterday');
      expect(dayLabel(DateTime(2026, 11, 28), now: now), 'Sat, 28 Nov 2026');
      // Across a month boundary.
      expect(
        dayLabel(DateTime(2026, 11, 30), now: DateTime(2026, 12, 1)),
        'Yesterday',
      );
    });
  });

  testWidgets('history shows days with player of the day, paged by day', (
    tester,
  ) async {
    phoneSize(tester);
    final s = await seededState();
    // Seven days, one match each, plus a second match on the newest day.
    s.history
      ..clear()
      ..add(game('x', DateTime(2026, 10, 7, 18), dots, dots));
    for (var d = 7; d >= 1; d--) {
      s.history.add(game('d$d', DateTime(2026, 10, d, 10), six, dots));
    }
    await tester.pumpWidget(wrap(s, const HistoryScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Wed, 7 Oct 2026'), findsOneWidget);
    expect(find.text('2 matches'), findsOneWidget);
    expect(find.text('PLAYER OF THE DAY'), findsWidgets);
    expect(find.textContaining('Player of the match: a0'), findsWidgets);

    await tester.scrollUntilVisible(find.text('Page 1 of 2'), 300);
    expect(find.text('Thu, 1 Oct 2026'), findsNothing, reason: 'next page');
    await tester.tap(find.text('Older'));
    await tester.pumpAndSettle();
    expect(find.text('Fri, 2 Oct 2026'), findsOneWidget, reason: 'top again');
    expect(find.text('Wed, 7 Oct 2026'), findsNothing);
    await tester.scrollUntilVisible(find.text('Page 2 of 2'), 300);
    expect(find.text('Thu, 1 Oct 2026'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pumpAndSettle();

    // The day sheet ranks everyone.
    await tester.tap(find.text('PLAYER OF THE DAY').first);
    await tester.pumpAndSettle();
    expect(find.text('Impact ranking'), findsOneWidget);
    expect(find.text('Most runs'), findsOneWidget);
    expect(find.byType(DaySummarySheet), findsOneWidget);
    expect(find.byType(ListTile), findsWidgets);
  });

  test('day PDF', () async {
    final day = groupByDay([
      game('m2', DateTime(2026, 11, 28, 15), six, dots),
      game('m1', DateTime(2026, 11, 28, 10), dots, dots),
    ]).single;
    expectPdf(await dayPdf(day));
  });

  testWidgets('a day can be shared as an image card', (tester) async {
    phoneSize(tester);
    final s = await seededState();
    s.history
      ..clear()
      ..addAll([
        for (var i = 0; i < 8; i++)
          game('m$i', DateTime(2026, 11, 28, 18 - i), six, dots),
      ]);
    await tester.pumpWidget(wrap(s, const HistoryScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Share day'));
    await tester.pumpAndSettle();
    expect(find.text('Share match day'), findsOneWidget);
    expect(find.byType(DayCard), findsOneWidget);
    expect(find.text('MATCH DAY'), findsOneWidget);
    expect(find.text('Sat, 28 Nov 2026'), findsWidgets);
    expect(find.text('+ 2 more'), findsOneWidget, reason: '6 of 8 listed');
    expect(find.text('Share image'), findsOneWidget);
    expect(find.text('Share as PDF'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'no overflow');
  });

  group('player results', () {
    // Lions win twice, Tigers once; one tie.
    List<CricketMatch> history() => [
      game('m4', DateTime(2026, 11, 4), dots, dots), // tie
      game('m3', DateTime(2026, 11, 3), dots, six), // Tigers
      game('m2', DateTime(2026, 11, 2), six, dots), // Lions
      game('m1', DateTime(2026, 11, 1), six, dots), // Lions
    ];

    test('count wins, losses and ties per player', () {
      final r = {
        for (final x in Records(history()).playerResults()) x.playerId: x,
      };
      expect(r['a0']!.played, 4);
      expect((r['a0']!.won, r['a0']!.lost, r['a0']!.tied), (2, 1, 1));
      expect((r['b0']!.won, r['b0']!.lost, r['b0']!.tied), (1, 2, 1));
      expect(r['a0']!.winPercent, 50);
      expect(
        Records(history()).playerResults().first.playerId,
        startsWith('a'),
      );
    });

    testWidgets('a sortable tab after teams, and shareable', (tester) async {
      phoneSize(tester);
      final s = await seededState();
      s.history
        ..clear()
        ..addAll(history());
      await tester.pumpWidget(wrap(s, const StatsScreen()));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Player W/L'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Player W/L'));
      await tester.pumpAndSettle();

      // Four matches each: below the 10-match minimum, so hidden at first.
      expect(find.textContaining('Nobody has played 10'), findsOneWidget);
      expect(find.byTooltip('Share'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('result-min')));
      await tester.pumpAndSettle();

      String topName() {
        final card = find.byWidgetPredicate(
          (w) =>
              w is Card &&
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('result-'),
        );
        final key = tester.widget<Card>(card.first).key! as ValueKey<String>;
        return key.value.substring('result-'.length);
      }

      expect(topName(), startsWith('a'), reason: 'most wins: a Lion');
      await tester.tap(find.byKey(const ValueKey('result-sort-losses')));
      await tester.pumpAndSettle();
      expect(topName(), startsWith('b'), reason: 'most losses: a Tiger');

      await tester.tap(find.byTooltip('Share'));
      await tester.pumpAndSettle();
      expect(find.byType(ShareListCard), findsOneWidget);
      expect(find.text('Player results · Most losses'), findsOneWidget);
      expect(find.text('Share image'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  test('stats PDF runs to more pages for long tables', () async {
    final short = await listPdf(
      title: 'Batting · Runs',
      rows: const [
        ShareRow('Ann', '120', detail: '4 mat'),
        ShareRow('Bob', '80'),
      ],
    );
    expectPdf(short);
    final long = await listPdf(
      title: 'Batting · Runs',
      rows: [for (var i = 0; i < 120; i++) ShareRow('P$i', '${200 - i}')],
    );
    expectPdf(long);
    expect(pages(long), greaterThan(pages(short)));
  });

  group('player profile share', () {
    final history = [
      game('m2', DateTime(2026, 11, 2), six, dots),
      game('m1', DateTime(2026, 11, 1), six, dots),
    ];
    final ann = Player(id: 'a0', name: 'Ann');

    test('counts awards and results', () {
      final p = PlayerProfile.of(ann, history);
      expect(p.potm, 2);
      expect((p.results!.won, p.results!.lost), (2, 0));
      expect(p.form, ['36*', '36*']);
      expect(p.lines.length, 2);
      expect(p.potmMatchIds, {'m1', 'm2'});
    });

    test('player PDF', () async {
      expectPdf(await playerPdf(PlayerProfile.of(ann, history)));
    });

    test('scorecard PDF', () async {
      expectPdf(await scorecardPdf(history.first));
    });

    testWidgets('the profile has a share button', (tester) async {
      phoneSize(tester);
      final s = await seededState();
      s.history
        ..clear()
        ..addAll(history);
      await tester.pumpWidget(wrap(s, PlayerDetailScreen(player: ann)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Share player'));
      await tester.pumpAndSettle();
      expect(find.text('Share player'), findsOneWidget);
      expect(find.byType(PlayerCard), findsOneWidget);
      expect(find.text('PLAYER PROFILE'), findsOneWidget);
      expect(find.text('2× player of the match'), findsOneWidget);
      expect(find.text('Share image'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'no overflow');
    });
  });

  group('overall stats share', () {
    List<CricketMatch> history() => [
      game('m3', DateTime(2026, 11, 3), dots, six), // Tigers
      game('m2', DateTime(2026, 11, 2), six, dots), // Lions
      game('m1', DateTime(2026, 11, 1), six, dots), // Lions
    ];

    test('totals, span and player of the match leaders', () async {
      final o = OverallStats(const [], history(), (id) => id.toUpperCase());
      expect(o.matches, 3);
      expect(o.runs, 78, reason: 'Tigers chased 1 with a first-ball six');
      expect(o.sixes, 13);
      expect(o.subtitle, '3 matches · Sun, 1 Nov 2026 – Tue, 3 Nov 2026');
      expect(o.potmLeaders.first, ('A0', 2));
      expect(o.teams.first.name, 'Lions');
      expectPdf(await overallPdf(o));
    });

    testWidgets('the stats app bar shares everything', (tester) async {
      phoneSize(tester);
      final s = await seededState();
      s.history
        ..clear()
        ..addAll(history());
      await tester.pumpWidget(wrap(s, const StatsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Share overall stats'));
      await tester.pumpAndSettle();
      expect(find.text('Share overall stats'), findsOneWidget);
      expect(find.byType(OverallCard), findsOneWidget);
      expect(find.text('OVERALL STATS'), findsOneWidget);
      expect(find.text('Share as PDF'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'no overflow');
    });

    testWidgets('no overall share before any match is saved', (tester) async {
      phoneSize(tester);
      final s = await seededState();
      s.history.clear();
      await tester.pumpWidget(wrap(s, const StatsScreen()));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Share overall stats'), findsNothing);
    });
  });
}
