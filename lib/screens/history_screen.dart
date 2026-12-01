import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/app_state.dart';
import '../theme.dart';
import '../ui/kit.dart';
import 'scorecard_screen.dart';

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    return Scaffold(
      appBar: AppBar(title: const Text('Match history')),
      body: state.history.isEmpty
          ? const EmptyState(
              title: 'No completed matches yet',
              message: 'Finished matches and their scorecards appear here.',
            )
          : ListView.builder(
              padding: EdgeInsets.fromLTRB(
                14,
                10,
                14,
                12 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: state.history.length,
              itemBuilder: (context, i) {
                final m = state.history[i];
                final d = m.createdAt;
                final date =
                    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
                final theme = Theme.of(context);
                final winner = m.winnerTeamId;
                return Entrance(
                  index: i,
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              ScorecardScreen(match: m, initialTab: 0),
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
                                    '$date · ${m.overs} ov'
                                    '${m.superOverRounds > 0 ? ' · super over' : ''}',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  for (final inn in m.mainInnings)
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 1,
                                      ),
                                      child: Row(
                                        children: [
                                          if (winner == inn.battingTeamId)
                                            const Padding(
                                              padding: EdgeInsets.only(
                                                right: 6,
                                              ),
                                              child: Icon(
                                                Icons.emoji_events,
                                                size: 16,
                                                color: Palette.gold,
                                              ),
                                            ),
                                          Expanded(
                                            child: Text(
                                              m.teamName(inn.battingTeamId),
                                              style: theme.textTheme.titleMedium
                                                  ?.copyWith(
                                                    color:
                                                        winner ==
                                                            inn.battingTeamId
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
                                          onPressed: () =>
                                              Navigator.pop(ctx, false),
                                          child: const Text('Cancel'),
                                        ),
                                        FilledButton(
                                          onPressed: () =>
                                              Navigator.pop(ctx, true),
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
                  ),
                );
              },
            ),
    );
  }
}
