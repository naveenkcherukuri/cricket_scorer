import 'package:flutter/material.dart';

import '../models/match.dart';
import '../models/player.dart';
import '../services/awards.dart';
import '../services/pdf_export.dart';
import '../services/records.dart';
import '../theme.dart';
import '../ui/arena.dart';
import '../ui/kit.dart';
import 'scorecard_card.dart';

/// Everything the overall stats share shows, worked out once from the
/// players and saved matches.
class OverallStats {
  final List<Player> players;
  final List<CricketMatch> history;
  final Records records;

  /// Resolves a player id to the name shown everywhere else.
  final String Function(String id) nameOf;

  OverallStats(this.players, this.history, this.nameOf)
    : records = Records(history);

  int get matches => history.length;
  late final int runs = _sum((i) => i.totalRuns);
  late final int wickets = _sum((i) => i.wickets);
  late final int fours = _sum(
    (i) => i.balls.where((b) => !b.retired && b.isFour).length,
  );
  late final int sixes = _sum(
    (i) => i.balls.where((b) => !b.retired && b.isSix).length,
  );
  int _sum(int Function(Innings) f) =>
      history.fold(0, (s, m) => s + m.mainInnings.fold(0, (t, i) => t + f(i)));

  /// First and last match days, oldest first; null with no history.
  (DateTime, DateTime)? get span {
    if (history.isEmpty) return null;
    final days = history.map(dayOf).toList()..sort();
    return (days.first, days.last);
  }

  /// "12 matches · 3 Oct – 28 Nov 2026".
  String get subtitle {
    final s = span;
    final n = '$matches match${matches == 1 ? '' : 'es'}';
    if (s == null) return n;
    return s.$1 == s.$2
        ? '$n · ${fullDate(s.$1)}'
        : '$n · ${fullDate(s.$1)} – ${fullDate(s.$2)}';
  }

  late final List<LeaderEntry> mostRuns = records.mostRuns();
  late final List<LeaderEntry> mostWickets = records.mostWickets();
  late final List<LeaderEntry> highestScores = records.highestScores();
  late final List<LeaderEntry> bestBowling = records.bestBowling();
  late final List<LeaderEntry> fielding = records.mostDismissalsAsFielder();
  late final List<LeaderEntry> mostSixes = records.mostSixes();
  late final List<TeamRecord> teams = records.teamRecords();
  late final List<PlayerResult> results = records.playerResults();

  /// Player of the match awards per player, most first.
  late final List<(String name, int count)> potmLeaders = () {
    final count = <String, int>{};
    for (final m in history) {
      if (!m.isComplete) continue;
      final p = playerOfTheMatch(m);
      if (p != null) count[p.playerId] = (count[p.playerId] ?? 0) + 1;
    }
    final l = [for (final e in count.entries) (nameOf(e.key), e.value)]
      ..sort((a, b) {
        final c = b.$2.compareTo(a.$2);
        return c != 0 ? c : a.$1.toLowerCase().compareTo(b.$1.toLowerCase());
      });
    return l;
  }();

  /// Players who have batted, most runs first.
  List<Player> get batters =>
      players.where((p) => p.stats.innings > 0).toList()
        ..sort((a, b) => b.stats.runs.compareTo(a.stats.runs));

  /// Players who have bowled, most wickets first (then economy).
  List<Player> get bowlers =>
      players.where((p) => p.stats.ballsBowled > 0).toList()..sort((a, b) {
        final w = b.stats.wickets.compareTo(a.stats.wickets);
        return w != 0 ? w : a.stats.economy.compareTo(b.stats.economy);
      });
}

/// Preview of the overall stats image with "Share image" and "Share as PDF"
/// (the full stats report).
Future<void> showShareOverallSheet(BuildContext context, OverallStats o) =>
    showShareCardSheet(
      context,
      heading: 'Share overall stats',
      card: OverallCard(stats: o),
      fileName: 'overall_stats',
      subject: 'Overall stats · ${o.subtitle}',
      pdf: () => overallPdf(o),
    );

/// The overall picture as a red/black/gold card, 360 logical pixels wide:
/// totals, then the top three of the main leaderboards and the best team.
class OverallCard extends StatelessWidget {
  final OverallStats stats;
  const OverallCard({super.key, required this.stats});

  @override
  Widget build(BuildContext context) {
    final o = stats;
    return Theme(
      data: buildTheme(Brightness.dark),
      child: Builder(
        builder: (context) {
          final text = Theme.of(context).textTheme;
          const white = Colors.white;
          final muted = Colors.white.withValues(alpha: .7);

          Widget label(String s) => Text(
            s,
            style: text.labelSmall?.copyWith(
              color: Palette.gold,
              letterSpacing: 1.2,
            ),
          );

          // A leaderboard's top three: name left, value right.
          Widget board(String title, List<(String, String)> rows) => Expanded(
            child: HeroPanel(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  label(title),
                  const SizedBox(height: 4),
                  if (rows.isEmpty)
                    Text('—', style: text.bodySmall?.copyWith(color: muted)),
                  for (final (i, (name, value)) in rows.take(3).indexed)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              style: text.bodySmall?.copyWith(
                                color: i == 0 ? Palette.goldLight : white,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Text(
                            value,
                            style: text.titleSmall?.copyWith(
                              fontFamily: kDisplayFont,
                              fontSize: 17,
                              letterSpacing: .5,
                              color: i == 0 ? Palette.gold : white,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );

          List<(String, String)> rows(List<LeaderEntry> l) => [
            for (final e in l) (o.nameOf(e.playerId), e.value),
          ];

          final team = o.teams.isEmpty ? null : o.teams.first;
          return SizedBox(
            width: 360,
            child: ArenaBackground(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const SlashMark(height: 16),
                        const SizedBox(width: 8),
                        Text(
                          'OVERALL STATS',
                          style: text.labelLarge?.copyWith(
                            color: Palette.gold,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      o.subtitle,
                      style: text.bodySmall?.copyWith(color: muted),
                    ),
                    const SizedBox(height: 10),
                    HeroPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          for (final (k, v) in [
                            ('MATCHES', o.matches),
                            ('RUNS', o.runs),
                            ('WKTS', o.wickets),
                            ('6s', o.sixes),
                          ])
                            Expanded(
                              child: Column(
                                children: [
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      '$v',
                                      style: text.headlineMedium?.copyWith(
                                        color: white,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    k,
                                    style: text.labelSmall?.copyWith(
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          board('MOST RUNS', rows(o.mostRuns)),
                          const SizedBox(width: 8),
                          board('MOST WICKETS', rows(o.mostWickets)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          board('HIGHEST SCORE', rows(o.highestScores)),
                          const SizedBox(width: 8),
                          board('BEST BOWLING', rows(o.bestBowling)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          board('PLAYER OF THE MATCH', [
                            for (final (n, c) in o.potmLeaders) (n, '$c'),
                          ]),
                          const SizedBox(width: 8),
                          board('TOP TEAMS', [
                            for (final t in o.teams)
                              (t.name, '${t.winPercent.toStringAsFixed(0)}%'),
                          ]),
                        ],
                      ),
                    ),
                    if (team != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        '${team.name}: ${team.won} won of ${team.played}',
                        style: text.bodySmall?.copyWith(color: muted),
                      ),
                    ],
                    const SizedBox(height: 14),
                    const CardFooter(),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
