import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/player.dart';
import '../services/app_state.dart';
import '../services/records.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets/overall_card.dart';
import '../widgets/player_card.dart';
import '../widgets/share_list_card.dart';
import 'scorecard_screen.dart';

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final records = Records(state.history);
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Stats'),
          actions: [
            if (state.history.isNotEmpty)
              IconButton(
                tooltip: 'Share overall stats',
                icon: const Icon(Icons.share),
                onPressed: () => showShareOverallSheet(
                  context,
                  OverallStats(state.players, state.history, state.playerName),
                ),
              ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Batting'),
              Tab(text: 'Bowling'),
              Tab(text: 'Records'),
              Tab(text: 'Teams'),
              Tab(text: 'Player W/L'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _Leaderboard(players: state.players, batting: true),
            _Leaderboard(players: state.players, batting: false),
            _RecordsTab(state: state, records: records),
            _TeamsTab(records: records),
            _PlayerResultsTab(state: state, records: records),
          ],
        ),
      ),
    );
  }
}

void _openPlayer(BuildContext context, Player p) => Navigator.push(
  context,
  MaterialPageRoute(builder: (_) => PlayerDetailScreen(player: p)),
);

EdgeInsets _listPadding(BuildContext context) =>
    EdgeInsets.fromLTRB(12, 10, 12, 16 + MediaQuery.paddingOf(context).bottom);

// ------------------------------------------------------------ leaderboard

/// What a leaderboard is ranked by: label, the big number, and the sort.
class _Sort {
  final String label;
  final String short;

  /// The number shown big; null sorts last (e.g. no average yet).
  final num? Function(PlayerStats s) value;
  final String Function(PlayerStats s) shown;

  /// Lower is better (economy).
  final bool ascending;
  const _Sort(
    this.label,
    this.short,
    this.value,
    this.shown, {
    this.ascending = false,
  });
}

final _battingSorts = [
  _Sort('Runs', 'RUNS', (s) => s.runs, (s) => '${s.runs}'),
  _Sort(
    'Average',
    'AVG',
    (s) => s.battingAverage,
    (s) => s.battingAverage?.toStringAsFixed(1) ?? '-',
  ),
  _Sort(
    'Strike rate',
    'SR',
    (s) => s.balls == 0 ? null : s.strikeRate,
    (s) => s.balls == 0 ? '-' : s.strikeRate.toStringAsFixed(0),
  ),
  _Sort('Highest', 'HS', (s) => s.highest, (s) => '${s.highest}'),
];

final _bowlingSorts = [
  _Sort('Wickets', 'WKTS', (s) => s.wickets, (s) => '${s.wickets}'),
  _Sort(
    'Economy',
    'ECON',
    (s) => s.ballsBowled == 0 ? null : s.economy,
    (s) => s.ballsBowled == 0 ? '-' : s.economy.toStringAsFixed(1),
    ascending: true,
  ),
  _Sort(
    'Average',
    'AVG',
    (s) => s.bowlingAverage,
    (s) => s.bowlingAverage?.toStringAsFixed(1) ?? '-',
    ascending: true,
  ),
  _Sort(
    'Best',
    'BEST',
    // Most wickets, then fewest runs.
    (s) => s.bestRuns < 0 ? null : s.bestWickets * 1000 - s.bestRuns,
    (s) => s.bestBowling,
  ),
];

/// The numbers beside the ranked one on a player's leaderboard line.
List<String> _details(PlayerStats s, bool batting, _Sort sort) => batting
    ? [
        '${s.matches} mat',
        '${s.innings} inn',
        if (sort.short != 'RUNS') '${s.runs} runs',
        if (sort.short != 'HS') 'HS ${s.highest}',
        if (sort.short != 'AVG')
          'Avg ${s.battingAverage?.toStringAsFixed(1) ?? '-'}',
        if (sort.short != 'SR')
          'SR ${s.balls == 0 ? '-' : s.strikeRate.toStringAsFixed(0)}',
      ]
    : [
        '${s.oversBowled} ov',
        if (sort.short != 'WKTS') '${s.wickets} wkts',
        if (sort.short != 'BEST') 'Best ${s.bestBowling}',
        if (sort.short != 'ECON') 'Econ ${s.economy.toStringAsFixed(1)}',
        if (sort.short != 'AVG')
          'Avg ${s.bowlingAverage?.toStringAsFixed(1) ?? '-'}',
      ];

/// Batting or bowling: one card per player, ranked by the chosen stat.
class _Leaderboard extends StatefulWidget {
  final List<Player> players;
  final bool batting;
  const _Leaderboard({required this.players, required this.batting});

  @override
  State<_Leaderboard> createState() => _LeaderboardState();
}

class _LeaderboardState extends State<_Leaderboard> {
  int _sort = 0;

  @override
  Widget build(BuildContext context) {
    final sorts = widget.batting ? _battingSorts : _bowlingSorts;
    final sort = sorts[_sort];
    bool played(Player p) =>
        widget.batting ? p.stats.innings > 0 : p.stats.ballsBowled > 0;
    final ranked = widget.players.where(played).toList()
      ..sort((a, b) {
        final x = sort.value(a.stats), y = sort.value(b.stats);
        if (x == null || y == null) {
          if (x == null && y == null) return a.name.compareTo(b.name);
          return x == null ? 1 : -1;
        }
        final c = sort.ascending ? x.compareTo(y) : y.compareTo(x);
        return c != 0 ? c : a.name.compareTo(b.name);
      });
    final rest = widget.players.where((p) => !played(p)).toList();
    if (widget.players.isEmpty) {
      return const EmptyState(
        title: 'No players yet',
        message: 'Add players, then their stats build up as matches are saved.',
      );
    }
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: _listPadding(context),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // All four always visible (wrapping on narrow phones).
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (i, s) in sorts.indexed)
                    ChoiceChip(
                      key: ValueKey('sort-${s.label}'),
                      label: Text(s.label),
                      selected: i == _sort,
                      onSelected: (_) => setState(() => _sort = i),
                    ),
                ],
              ),
            ),
            if (ranked.isNotEmpty)
              _ShareButton(
                onPressed: () => showShareListSheet(
                  context,
                  title:
                      '${widget.batting ? 'Batting' : 'Bowling'} · '
                      '${sort.label}',
                  rows: [
                    for (final p in ranked)
                      ShareRow(
                        p.name,
                        sort.shown(p.stats),
                        detail: _details(
                          p.stats,
                          widget.batting,
                          sort,
                        ).join(' · '),
                      ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (ranked.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              widget.batting
                  ? 'Nobody has batted in a saved match yet.'
                  : 'Nobody has bowled in a saved match yet.',
              textAlign: TextAlign.center,
              style: text.bodyMedium,
            ),
          ),
        for (final (i, p) in ranked.indexed)
          Entrance(
            index: i,
            child: _PlayerCard(
              rank: i + 1,
              player: p,
              batting: widget.batting,
              sort: sort,
            ),
          ),
        if (rest.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(top: 6),
            clipBehavior: Clip.antiAlias,
            child: Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                title: Text(
                  widget.batting
                      ? 'Not batted yet (${rest.length})'
                      : 'Not bowled yet (${rest.length})',
                  style: text.titleSmall,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final p in rest)
                        ActionChip(
                          label: Text(p.name),
                          onPressed: () => _openPlayer(context, p),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Rank, badge, name, the other numbers in one line, and the ranked
/// number big on the right. The top three get medal colours.
class _PlayerCard extends StatelessWidget {
  final int rank;
  final Player player;
  final bool batting;
  final _Sort sort;
  const _PlayerCard({
    required this.rank,
    required this.player,
    required this.batting,
    required this.sort,
  });

  static const _medals = [Palette.gold, Color(0xFFC0C4CC), Color(0xFFCD7F32)];

  @override
  Widget build(BuildContext context) {
    final s = player.stats;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final medal = rank <= 3 ? _medals[rank - 1] : null;
    final details = _details(s, batting, sort);
    return Card(
      key: ValueKey('player-card-${player.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      shape: medal == null
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: medal.withValues(alpha: .7)),
            ),
      child: InkWell(
        onTap: () => _openPlayer(context, player),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
          child: Row(
            children: [
              SizedBox(
                width: 26,
                child: Text(
                  '$rank',
                  textAlign: TextAlign.center,
                  style: text.titleMedium?.copyWith(
                    fontFamily: kDisplayFont,
                    color: medal ?? scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              PlayerBadge(player.name, size: 40, highlight: rank == 1),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      player.name,
                      style: text.titleMedium,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      details.join(' · '),
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    sort.shown(s),
                    style: text.headlineMedium?.copyWith(
                      color: medal == Palette.gold ? Palette.gold : null,
                    ),
                  ),
                  Text(
                    sort.short,
                    style: text.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- records

class _RecordsTab extends StatelessWidget {
  final AppState state;
  final Records records;
  const _RecordsTab({required this.state, required this.records});

  @override
  Widget build(BuildContext context) {
    if (state.history.isEmpty) {
      return const Center(child: Text('Records appear once matches are saved'));
    }
    final r = records;
    final boards = [
      _Board('Most runs', r.mostRuns(), state),
      _Board('Most wickets', r.mostWickets(), state),
      _Board('Highest scores', r.highestScores(), state),
      _Board('Best bowling figures', r.bestBowling(), state),
      _Board('Most fielding dismissals', r.mostDismissalsAsFielder(), state),
      _Board('Most sixes', r.mostSixes(), state),
      _Board('Most fours', r.mostFours(), state),
      _Board(
        'Best strike rate',
        r.bestStrikeRate(),
        state,
        note: 'Minimum 30 balls faced',
      ),
      _Board(
        'Best economy',
        r.bestEconomy(),
        state,
        note: 'Minimum 4 overs bowled',
      ),
    ];
    return ListView(
      padding: _listPadding(context),
      children: [
        for (final (i, b) in boards.indexed) Entrance(index: i, child: b),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'Super overs are not included in records.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// One record: the leader large, the next few in compact rows, and the
/// rest behind "Show all".
class _Board extends StatefulWidget {
  final String title;
  final List<LeaderEntry> entries;
  final AppState state;
  final String? note;
  const _Board(this.title, this.entries, this.state, {this.note});

  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> {
  bool _all = false;

  void _open(LeaderEntry e) {
    final m = e.match;
    if (m != null) {
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ScorecardScreen(match: m)),
      );
      return;
    }
    final p = widget.state.playerById(e.playerId);
    if (p != null) _openPlayer(context, p);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final entries = widget.entries;
    final shown = entries.take(_all ? entries.length : 4).toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(widget.title, style: text.titleMedium)),
                if (entries.isNotEmpty)
                  _ShareButton(
                    onPressed: () => showShareListSheet(
                      context,
                      title: widget.title,
                      note: widget.note,
                      rows: [
                        for (final e in entries)
                          ShareRow(
                            widget.state.playerName(e.playerId),
                            e.value,
                            detail: e.detail,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
            if (widget.note != null)
              Text(
                widget.note!,
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            const SizedBox(height: 8),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('—'),
              ),
            for (final (i, e) in shown.indexed)
              if (i == 0)
                InkWell(
                  onTap: () => _open(e),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        PlayerBadge(
                          widget.state.playerName(e.playerId),
                          size: 44,
                          highlight: true,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.state.playerName(e.playerId),
                                style: text.titleMedium,
                                overflow: TextOverflow.ellipsis,
                              ),
                              if (e.detail != null && e.detail!.isNotEmpty)
                                Text(
                                  e.detail!,
                                  style: text.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          e.value,
                          style: text.headlineMedium?.copyWith(
                            color: Palette.gold,
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              else
                InkWell(
                  onTap: () => _open(e),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 28,
                          child: Text(
                            '${i + 1}',
                            style: text.labelLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            e.detail == null || e.detail!.isEmpty
                                ? widget.state.playerName(e.playerId)
                                : '${widget.state.playerName(e.playerId)} · ${e.detail}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(e.value, style: text.titleSmall),
                      ],
                    ),
                  ),
                ),
            if (entries.length > 4)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setState(() => _all = !_all),
                  child: Text(_all ? 'Show less' : 'Show all'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ teams

class _TeamsTab extends StatelessWidget {
  final Records records;
  const _TeamsTab({required this.records});

  @override
  Widget build(BuildContext context) {
    final teams = records.teamRecords();
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    if (teams.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Team results appear once two-innings matches are saved.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView(
      padding: _listPadding(context),
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: _ShareButton(
            label: 'Share',
            onPressed: () => showShareListSheet(
              context,
              title: 'Team results',
              note: 'Two-innings matches only.',
              rows: [
                for (final t in teams)
                  ShareRow(
                    t.name,
                    '${t.winPercent.toStringAsFixed(0)}%',
                    detail:
                        '${t.played} played · ${t.won} W · '
                        '${t.lost} L · ${t.tied} T',
                  ),
              ],
            ),
          ),
        ),
        for (final (i, t) in teams.indexed)
          Entrance(
            index: i,
            child: Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            t.name,
                            style: text.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(
                          '${t.winPercent.toStringAsFixed(0)}%',
                          style: text.headlineMedium?.copyWith(
                            color: i == 0 ? Palette.gold : null,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '${t.played} played',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    // Won / tied / lost as one bar.
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: SizedBox(
                        height: 8,
                        child: Row(
                          children: [
                            if (t.won > 0)
                              Expanded(
                                flex: t.won,
                                child: Container(color: Palette.gold),
                              ),
                            if (t.tied > 0)
                              Expanded(
                                flex: t.tied,
                                child: Container(color: scheme.outline),
                              ),
                            if (t.lost > 0)
                              Expanded(
                                flex: t.lost,
                                child: Container(color: Palette.red),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        StatChip('WON', '${t.won}'),
                        StatChip('LOST', '${t.lost}'),
                        StatChip('TIED', '${t.tied}'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'Two-innings matches only. Teams are grouped by name, so quick sides with the same name count together. A tie decided by a super over counts as a win/loss.',
            style: text.bodySmall,
          ),
        ),
      ],
    );
  }
}

/// Share icon (or labelled button) for a stats board.
class _ShareButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String? label;
  const _ShareButton({required this.onPressed, this.label});

  @override
  Widget build(BuildContext context) => label == null
      ? IconButton(
          tooltip: 'Share',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.share, size: 20),
          onPressed: onPressed,
        )
      : TextButton.icon(
          onPressed: onPressed,
          icon: const Icon(Icons.share, size: 18),
          label: Text(label!),
        );
}

// ----------------------------------------------------------- player results

/// How the player results table is ranked.
enum _ResultSort {
  wins('Most wins', 'WON'),
  losses('Most losses', 'LOST'),
  winPercent('Win %', 'WIN %'),
  played('Played', 'PLAYED');

  final String label, short;
  const _ResultSort(this.label, this.short);

  String shown(PlayerResult r) => switch (this) {
    wins => '${r.won}',
    losses => '${r.lost}',
    winPercent => '${r.winPercent.toStringAsFixed(0)}%',
    played => '${r.played}',
  };

  int compare(PlayerResult a, PlayerResult b) {
    int by(num Function(PlayerResult) f) => f(b).compareTo(f(a));
    var c = switch (this) {
      wins => by((r) => r.won),
      losses => by((r) => r.lost),
      winPercent => by((r) => r.winPercent),
      played => by((r) => r.played),
    };
    // Then more matches (a 100% from one game ranks below one from ten),
    // then name.
    if (c == 0) c = by((r) => r.played);
    return c != 0 ? c : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }
}

/// Players by the results of the matches they played in: most wins, most
/// losses, win rate or matches played.
class _PlayerResultsTab extends StatefulWidget {
  final AppState state;
  final Records records;
  const _PlayerResultsTab({required this.state, required this.records});

  @override
  State<_PlayerResultsTab> createState() => _PlayerResultsTabState();
}

class _PlayerResultsTabState extends State<_PlayerResultsTab> {
  /// Only players with at least this many results when [_minOnly].
  static const minMatches = 10;

  var _sort = _ResultSort.wins;
  var _minOnly = true;

  @override
  Widget build(BuildContext context) {
    final all = widget.records.playerResults();
    final results =
        (_minOnly ? all.where((r) => r.played >= minMatches).toList() : all)
          ..sort(_sort.compare);
    final hidden = all.length - results.length;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    if (all.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Player results appear once two-innings matches are saved.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    String detail(PlayerResult r) =>
        '${r.played} played · ${r.won} W · ${r.lost} L'
        '${r.tied > 0 ? ' · ${r.tied} T' : ''}'
        '${_sort == _ResultSort.winPercent ? '' : ' · ${r.winPercent.toStringAsFixed(0)}% won'}';
    return ListView(
      padding: _listPadding(context),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in _ResultSort.values)
                    ChoiceChip(
                      key: ValueKey('result-sort-${s.name}'),
                      label: Text(s.label),
                      selected: s == _sort,
                      onSelected: (_) => setState(() => _sort = s),
                    ),
                  FilterChip(
                    key: const ValueKey('result-min'),
                    label: const Text('Min $minMatches matches'),
                    selected: _minOnly,
                    onSelected: (v) => setState(() => _minOnly = v),
                  ),
                ],
              ),
            ),
            if (results.isNotEmpty)
              _ShareButton(
                onPressed: () => showShareListSheet(
                  context,
                  title: 'Player results · ${_sort.label}',
                  note: _minOnly
                      ? 'Two-innings matches only · minimum $minMatches matches.'
                      : 'Two-innings matches only.',
                  rows: [
                    for (final r in results)
                      ShareRow(r.name, _sort.shown(r), detail: detail(r)),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (results.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Nobody has played $minMatches two-innings matches yet. '
              'Turn off "Min $minMatches matches" to see everyone.',
              textAlign: TextAlign.center,
              style: text.bodyMedium,
            ),
          ),
        if (hidden > 0 && results.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              '$hidden player${hidden == 1 ? '' : 's'} with fewer than '
              '$minMatches matches hidden.',
              style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        for (final (i, r) in results.indexed)
          Entrance(
            index: i,
            child: Card(
              key: ValueKey('result-${r.playerId}'),
              margin: const EdgeInsets.only(bottom: 8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  final p = widget.state.playerById(r.playerId);
                  if (p != null) _openPlayer(context, p);
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28,
                        child: Text(
                          '${i + 1}',
                          style: text.labelLarge?.copyWith(
                            color: i == 0
                                ? Palette.gold
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      PlayerBadge(r.name, size: 36, highlight: i == 0),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.name,
                              style: text.titleMedium,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              detail(r),
                              style: text.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            _sort.shown(r),
                            style: text.headlineSmall?.copyWith(
                              color: i == 0 ? Palette.gold : null,
                            ),
                          ),
                          Text(_sort.short, style: text.labelSmall),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            'Two-innings matches only, as for teams. A match where a player '
            'played for both sides counts for neither.',
            style: text.bodySmall,
          ),
        ),
      ],
    );
  }
}

// ----------------------------------------------------------- player detail

class PlayerDetailScreen extends StatelessWidget {
  final Player player;
  const PlayerDetailScreen({super.key, required this.player});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final records = Records(state.history);
    final s = player.stats;
    final id = player.id;
    final form = records.recentScores(id);
    final log = records.playerLines(id);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    const white = Colors.white;
    return Scaffold(
      appBar: AppBar(
        title: Text(player.name),
        actions: [
          IconButton(
            tooltip: 'Share player',
            icon: const Icon(Icons.share),
            onPressed: () =>
                showSharePlayerSheet(context, player, state.history),
          ),
        ],
      ),
      body: ListView(
        padding: _listPadding(context),
        children: [
          HeroPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    PlayerBadge(player.name, size: 56, highlight: true),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            player.name,
                            style: text.headlineSmall?.copyWith(color: white),
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '${s.matches} match${s.matches == 1 ? '' : 'es'} · '
                            '${s.innings} innings',
                            style: text.bodyMedium?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _HeroNumber('RUNS', '${s.runs}'),
                    _HeroNumber('WICKETS', '${s.wickets}'),
                    _HeroNumber('CATCHES', '${s.catches}'),
                  ],
                ),
              ],
            ),
          ),
          if (form.isNotEmpty) ...[
            const SectionHeader('Recent form'),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (i, f) in form.indexed)
                  Chip(
                    label: Text(f),
                    visualDensity: VisualDensity.compact,
                    side: i == 0 ? const BorderSide(color: Palette.gold) : null,
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Latest first · * not out',
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
          const SectionHeader('Batting'),
          _TileGrid({
            'Innings': '${s.innings}',
            'Runs': '${s.runs}',
            'Highest': '${s.highest}',
            'Average': s.battingAverage?.toStringAsFixed(2) ?? '-',
            'Strike rate': s.strikeRate.toStringAsFixed(1),
            'Balls faced': '${s.balls}',
            'Not outs': '${s.notOuts}',
            '4s / 6s': '${s.fours} / ${s.sixes}',
            '50s / 100s': '${records.fifties(id)} / ${records.hundreds(id)}',
          }),
          const SectionHeader('Bowling'),
          _TileGrid({
            'Wickets': '${s.wickets}',
            'Overs': s.oversBowled,
            'Best': s.bestBowling,
            'Economy': s.economy.toStringAsFixed(2),
            'Average': s.bowlingAverage?.toStringAsFixed(2) ?? '-',
            'Runs conceded': '${s.runsConceded}',
            '3W / 5W':
                '${records.threeWickets(id)} / ${records.fiveWickets(id)}',
          }),
          const SectionHeader('Fielding'),
          _TileGrid({
            'Catches': '${s.catches}',
            'Run outs': '${s.runOuts}',
            'Stumpings': '${s.stumpings}',
          }),
          if (log.isNotEmpty) ...[
            const SectionHeader('Match log'),
            for (final l in log)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          ScorecardScreen(match: l.match, initialTab: 0),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                l.title,
                                style: text.titleSmall,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (l.forBothSides) ...[
                              const SizedBox(width: 6),
                              const CommonBadge(size: 9),
                            ],
                            const Spacer(),
                            if (l.outcome != null)
                              Text(
                                l.outcome!.toUpperCase(),
                                style: text.labelMedium?.copyWith(
                                  color: l.outcome == 'won'
                                      ? Palette.gold
                                      : scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                        Text(
                          _date(l.match.createdAt),
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            StatChip('BAT', l.battingText),
                            StatChip('BOWL', l.bowlingText),
                            if (l.catches + l.runOuts + l.stumpings > 0)
                              StatChip(
                                'FIELD',
                                '${l.catches + l.runOuts + l.stumpings}',
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class _HeroNumber extends StatelessWidget {
  final String label;
  final String value;
  const _HeroNumber(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: text.displaySmall?.copyWith(color: Palette.goldLight),
            ),
          ),
          Text(label, style: text.labelSmall?.copyWith(color: Colors.white70)),
        ],
      ),
    );
  }
}

/// Labelled numbers as tiles, two to a row (three on wide screens).
class _TileGrid extends StatelessWidget {
  final Map<String, String> tiles;
  const _TileGrid(this.tiles);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, c) {
        final perRow = c.maxWidth >= 520 ? 3 : 2;
        const gap = 8.0;
        final w = (c.maxWidth - gap * (perRow - 1)) / perRow;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final e in tiles.entries)
              Container(
                width: w,
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                decoration: ShapeDecoration(
                  shape: chamfer(10),
                  color: scheme.surfaceContainerHigh,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.key,
                      style: text.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(e.value, style: text.headlineSmall),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
