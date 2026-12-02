import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/match.dart';
import '../services/app_state.dart';
import '../services/awards.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets/day_card.dart';
import 'scorecard_screen.dart';

/// Match history, grouped by day: each day opens with its combined stats
/// and player of the day, then its matches. Paged by whole days so a day's
/// matches never split across pages.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  /// Days shown per page.
  static const daysPerPage = 5;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _scroll = ScrollController();
  var _page = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _goTo(int page) {
    setState(() => _page = page);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    if (state.history.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Match history')),
        body: const EmptyState(
          title: 'No completed matches yet',
          message: 'Finished matches and their scorecards appear here.',
        ),
      );
    }
    final days = groupByDay(state.history);
    const per = HistoryScreen.daysPerPage;
    final pages = (days.length + per - 1) ~/ per;
    // A deletion can empty the last page.
    final page = _page.clamp(0, pages - 1);
    final shown = days.skip(page * per).take(per).toList();

    final children = <Widget>[];
    var i = 0;
    for (final day in shown) {
      children.add(_DayHeader(day: day, key: ValueKey(day.day)));
      for (final m in day.matches) {
        children.add(
          Entrance(
            key: ValueKey(m.id),
            index: i++,
            child: _MatchCard(match: m),
          ),
        );
      }
    }
    if (pages > 1) {
      children.add(_Pager(page: page, pages: pages, onPage: _goTo));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Match history')),
      body: ListView(
        controller: _scroll,
        padding: EdgeInsets.fromLTRB(
          14,
          0,
          14,
          12 + MediaQuery.paddingOf(context).bottom,
        ),
        children: children,
      ),
    );
  }
}

/// The band that opens a day: date, match count, the day's totals and its
/// player of the day. Tap for the day's full leaderboard.
class _DayHeader extends StatelessWidget {
  final DaySummary day;
  const _DayHeader({required this.day, super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = day.matches.length;
    final potd = day.playerOfTheDay;
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            dayLabel(day.day),
            padding: const EdgeInsets.fromLTRB(2, 0, 2, 8),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$n match${n == 1 ? '' : 'es'}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                IconButton(
                  tooltip: 'Share day',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.share, size: 20),
                  onPressed: () => showShareDaySheet(context, day),
                ),
              ],
            ),
          ),
          Card(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            color: theme.colorScheme.surfaceContainerHigh,
            child: InkWell(
              onTap: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => DaySummarySheet(day: day),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        StatChip('RUNS', '${day.runs}'),
                        StatChip('WKTS', '${day.wickets}'),
                        StatChip('4s', '${day.fours}'),
                        StatChip('6s', '${day.sixes}'),
                      ],
                    ),
                    if (potd != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          PlayerBadge(potd.name, size: 34, highlight: true),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'PLAYER OF THE DAY',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: Palette.goldDeep,
                                    letterSpacing: 1,
                                  ),
                                ),
                                Text(
                                  potd.name,
                                  style: theme.textTheme.titleMedium,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  potd.summary,
                                  style: theme.textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A day's full picture: player of the day, best batting and bowling, and
/// everyone ranked by impact points.
class DaySummarySheet extends StatelessWidget {
  final DaySummary day;
  const DaySummarySheet({required this.day, super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bat = day.topScorer, bowl = day.topWicketTaker;
    final n = day.matches.length;
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .7,
      maxChildSize: .95,
      builder: (context, scroll) => ListView(
        controller: scroll,
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  dayLabel(day.day),
                  style: theme.textTheme.titleLarge,
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: () => showShareDaySheet(context, day),
                icon: const Icon(Icons.share, size: 18),
                label: const Text('Share'),
              ),
            ],
          ),
          Text(
            '$n match${n == 1 ? '' : 'es'} · ${day.runs} runs · '
            '${day.wickets} wickets · ${day.fours} fours · ${day.sixes} sixes',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          if (bat != null)
            _AwardRow(
              icon: Icons.sports_cricket,
              label: 'Most runs',
              name: bat.name,
              value: '${bat.runs} (${bat.balls})',
            ),
          if (bowl != null)
            _AwardRow(
              icon: Icons.sports_baseball,
              label: 'Most wickets',
              name: bowl.name,
              value: '${bowl.wickets}/${bowl.runsConceded}',
            ),
          const SectionHeader('Impact ranking'),
          for (final (i, p) in day.ranking.take(10).indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: PlayerBadge(p.name, size: 32, highlight: i == 0),
              title: Text(p.name, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                '${p.summary} · ${p.matches} mat',
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                '${p.pointsText} pts',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: i == 0 ? Palette.goldDeep : null,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Impact points: runs (+ boundary and strike-rate bonus), 20 per '
            'wicket (+ economy bonus), 8 per catch or run out, 10 per '
            'stumping. Super overs aren\'t counted.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _AwardRow extends StatelessWidget {
  final IconData icon;
  final String label, name, value;
  const _AwardRow({
    required this.icon,
    required this.label,
    required this.name,
    required this.value,
  });

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: Icon(icon, color: Palette.gold),
    title: Text(label),
    subtitle: Text(name),
    trailing: Text(value, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _MatchCard extends StatelessWidget {
  final CricketMatch match;
  const _MatchCard({required this.match});

  @override
  Widget build(BuildContext context) {
    final m = match;
    final state = context.read<AppState>();
    final theme = Theme.of(context);
    final winner = m.winnerTeamId;
    final potm = m.isComplete ? playerOfTheMatch(m) : null;
    final t = TimeOfDay.fromDateTime(m.createdAt.toLocal());
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ScorecardScreen(match: m, initialTab: 0),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${t.format(context)} · ${m.overs} ov'
                      '${m.superOverRounds > 0 ? ' · super over' : ''}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    for (final inn in m.mainInnings)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Row(
                          children: [
                            if (winner == inn.battingTeamId)
                              const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: Icon(
                                  Icons.emoji_events,
                                  size: 16,
                                  color: Palette.gold,
                                ),
                              ),
                            Expanded(
                              child: Text(
                                m.teamName(inn.battingTeamId),
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: winner == inn.battingTeamId
                                      ? Palette.gold
                                      : null,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${inn.totalRuns}/${inn.wickets}',
                              style: theme.textTheme.titleLarge,
                            ),
                            Text(
                              '  (${inn.oversText})',
                              style: theme.textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),
                    Text(
                      m.result ?? 'Unfinished',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                    if (potm != null) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.star, size: 16, color: Palette.gold),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Player of the match: ${potm.name} · ${potm.summary}',
                              style: theme.textTheme.bodySmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              // Club matches: the owner or whoever started it.
              if (!state.readOnly && state.canDeleteMatch(m))
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Delete this match?'),
                        content: const Text(
                          'The scorecard is removed from history and career stats are recalculated without it.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('Delete'),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) state.deleteHistory(m);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pager extends StatelessWidget {
  final int page, pages;
  final ValueChanged<int> onPage;
  const _Pager({required this.page, required this.pages, required this.onPage});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Row(
      children: [
        TextButton.icon(
          onPressed: page > 0 ? () => onPage(page - 1) : null,
          icon: const Icon(Icons.chevron_left),
          label: const Text('Newer'),
        ),
        Expanded(
          child: Text(
            'Page ${page + 1} of $pages',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
        TextButton.icon(
          onPressed: page < pages - 1 ? () => onPage(page + 1) : null,
          icon: const Icon(Icons.chevron_right),
          iconAlignment: IconAlignment.end,
          label: const Text('Older'),
        ),
      ],
    ),
  );
}
