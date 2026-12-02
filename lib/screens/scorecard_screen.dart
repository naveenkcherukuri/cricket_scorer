import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/match.dart';
import '../services/app_state.dart';
import '../services/awards.dart';
import '../services/match_stats.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../widgets/charts.dart';
import '../widgets/scorecard_card.dart';
import 'presence_widgets.dart';
import 'scoring_screen.dart';

/// Match centre: Summary, Scorecard, Commentary and Stats for a live or a
/// saved match. While [match] is the match being scored, the screen follows
/// it (including a guest phone receiving a fresh copy from the host).
class ScorecardScreen extends StatelessWidget {
  final CricketMatch match;

  /// 0 Summary, 1 Scorecard, 2 Commentary, 3 Stats.
  final int initialTab;
  const ScorecardScreen({super.key, required this.match, this.initialTab = 1});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final current = state.currentMatch;
    // Follow the latest copy: the match being scored here, or a club
    // member's live match updating from the cloud.
    final followed = current != null && current.id == match.id
        ? current
        : state.liveMatches.where((x) => x.id == match.id).firstOrNull ??
              // A followed match that has just finished.
              state.history.where((x) => x.id == match.id).firstOrNull;
    final m = followed ?? match;
    final live =
        !m.isComplete && followed != null && !state.history.contains(m);
    final text = Theme.of(context).textTheme;

    final screen = DefaultTabController(
      length: 4,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${m.teamName(m.teamAId)} vs ${m.teamName(m.teamBId)}',
                style: text.titleMedium?.copyWith(color: Colors.white),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                live ? 'Live · match centre' : 'Match centre',
                style: text.bodySmall?.copyWith(color: Colors.white70),
                maxLines: 1,
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Share scorecard',
              icon: const Icon(Icons.share),
              onPressed: () => showShareScorecardSheet(context, m),
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Summary'),
              Tab(text: 'Scorecard'),
              Tab(text: 'Commentary'),
              Tab(text: 'Stats'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _SummaryTab(match: m, live: live),
            _ScorecardTab(match: m),
            _CommentaryTab(match: m),
            _StatsTab(match: m),
          ],
        ),
      ),
    );
    // Following a live match counts as watching it (for the club badge).
    return PresenceClaim(
      matchId: m.id,
      scoring: false,
      active: live,
      child: screen,
    );
  }
}

// ------------------------------------------------------------------ summary

class _SummaryTab extends StatelessWidget {
  final CricketMatch match;
  final bool live;
  const _SummaryTab({required this.match, required this.live});

  @override
  Widget build(BuildContext context) {
    final m = match;
    final theme = Theme.of(context);
    final status = liveStatus(m);
    final d = m.createdAt;
    final date =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    return ListView(
      padding: EdgeInsets.fromLTRB(
        12,
        12,
        12,
        12 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (live) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: PresenceBadge(matchId: m.id),
            ),
          ),
          // Ask to score / take back; "open" once it's yours.
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ScoringHandoverControls(
              match: m,
              onOpenScoring: () => Navigator.pushReplacement(
                context,
                MaterialPageRoute(builder: (_) => const ScoringScreen()),
              ),
            ),
          ),
        ],
        if (status != null)
          Entrance(
            child: HeroPanel(
              child: Row(
                children: [
                  if (m.result != null)
                    const Icon(
                      Icons.emoji_events,
                      color: Palette.gold,
                      size: 30,
                    )
                  else
                    const LiveDot(),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (m.result != null)
                          GoldFoilText(
                            status,
                            style: theme.textTheme.titleLarge,
                            onDark: true,
                          )
                        else
                          Text(
                            status,
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: Colors.white,
                            ),
                          ),
                        if (live && m.result == null)
                          Text(
                            'Live',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (m.isComplete)
          if (playerOfTheMatch(m) case final potm?)
            Card(
              child: ListTile(
                leading: PlayerBadge(potm.name, size: 40, highlight: true),
                title: Text(
                  'PLAYER OF THE MATCH',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Palette.goldDeep,
                    letterSpacing: 1,
                  ),
                ),
                subtitle: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '${potm.name}\n',
                        style: theme.textTheme.titleMedium,
                      ),
                      TextSpan(text: potm.summary),
                    ],
                  ),
                ),
                trailing: Text(
                  '${potm.pointsText} pts',
                  style: theme.textTheme.labelMedium,
                ),
              ),
            ),
        for (final inn in m.innings) _InningsScoreTile(match: m, innings: inn),
        for (final inn in m.mainInnings.where((i) => i.balls.isNotEmpty))
          _TopPerformers(match: m, innings: inn),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Match info', style: theme.textTheme.titleSmall),
                const Divider(),
                _kv('Date', date),
                _kv('Format', m.type.label),
                _kv('Overs', '${m.overs} per side'),
                if (m.chaseTarget != null) _kv('Target', '${m.chaseTarget}'),
                if (m.tossText != null) _kv('Toss', m.tossText!),
                if (m.commonPlayerId != null)
                  _kv(
                    'Both sides',
                    m.playerName(m.commonPlayerId!),
                    valueCommon: true,
                  ),
                _kv('Batted first', m.teamName(m.battingFirstId)),
                if (m.superOverRounds > 0)
                  _kv('Super overs', '${m.superOverRounds}'),
                for (final id in [m.teamAId, m.teamBId])
                  _kv(
                    m.teamName(id),
                    (m.teamPlayers[id] ?? const [])
                        .map(m.playerName)
                        .join(', '),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

Widget _kv(
  String k,
  String v, {
  bool common = false,
  bool valueCommon = false,
}) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 3),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 110,
        child: PlayerNameText(
          k,
          common: common,
          badgeSize: 8,
          style: const TextStyle(color: Colors.grey),
        ),
      ),
      Expanded(
        child: valueCommon
            ? Align(
                alignment: Alignment.centerLeft,
                child: PlayerNameText(v, common: true),
              )
            : Text(v),
      ),
    ],
  ),
);

class _InningsScoreTile extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  const _InningsScoreTile({required this.match, required this.innings});

  @override
  Widget build(BuildContext context) {
    final inn = innings;
    final text = Theme.of(context).textTheme;
    return Card(
      child: ListTile(
        title: Text(inningsTitle(match, inn)),
        subtitle: Text(
          '${inn.oversText}/${inn.maxOvers} ov · RR ${inn.runRate.toStringAsFixed(2)}'
          '${inn.target != null ? ' · target ${inn.target}' : ''}',
        ),
        trailing: Text(
          '${inn.totalRuns}/${inn.wickets}',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}

class _TopPerformers extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  const _TopPerformers({required this.match, required this.innings});

  @override
  Widget build(BuildContext context) {
    final m = match;
    final theme = Theme.of(context);
    final bat = innings.batterFigures.values.where((f) => f.balls > 0).toList()
      ..sort((a, b) => b.runs.compareTo(a.runs));
    final bowl = innings.bowlerFigures.values.toList()
      ..sort((a, b) {
        final w = b.wickets.compareTo(a.wickets);
        return w != 0 ? w : a.runs.compareTo(b.runs);
      });
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Top performers · ${m.teamName(innings.battingTeamId)} innings',
              style: theme.textTheme.titleSmall,
            ),
            const Divider(),
            for (final f in bat.take(2))
              _kv(
                m.playerName(f.playerId),
                common: m.isCommon(f.playerId),
                '${f.runs}${f.isOut ? '' : '*'} (${f.balls}) · ${f.fours}x4 ${f.sixes}x6',
              ),
            for (final f in bowl.take(2))
              _kv(
                m.playerName(f.playerId),
                common: m.isCommon(f.playerId),
                '${f.wickets}/${f.runs} (${f.overs} ov) · econ ${f.economy.toStringAsFixed(1)}',
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- scorecard

class _ScorecardTab extends StatelessWidget {
  final CricketMatch match;
  const _ScorecardTab({required this.match});

  @override
  Widget build(BuildContext context) {
    final m = match;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        12,
        12,
        12,
        12 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (m.result != null)
          Card(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                m.result!,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
        for (final inn in m.innings) _InningsCard(match: m, innings: inn),
      ],
    );
  }
}

class _InningsCard extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  const _InningsCard({required this.match, required this.innings});

  @override
  Widget build(BuildContext context) {
    final inn = innings;
    final m = match;
    final batters = inn.batterFigures;
    final bowlers = inn.bowlerFigures;
    final stats = InningsStats(m, inn);
    final theme = Theme.of(context);
    final head = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final small = theme.textTheme.bodySmall;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${inningsTitle(m, inn)} — ${inn.totalRuns}/${inn.wickets} (${inn.oversText} ov)',
              style: theme.textTheme.titleMedium,
            ),
            if (inn.target != null) Text('Target ${inn.target}', style: small),
            const Divider(),
            _tableRow(['Batter', 'R', 'B', '4s', '6s', 'SR'], style: head),
            for (final id in inn.battingOrder)
              _batterRow(m, id, batters[id] ?? BatterFigures(id)),
            if (inn.yetToBat.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Did not bat: ${inn.yetToBat.map(m.playerName).join(', ')}',
                  style: small,
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(inn.extrasText, style: small),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Total ${inn.totalRuns}/${inn.wickets} (${inn.oversText} ov, RR ${inn.runRate.toStringAsFixed(2)})',
                style: small?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (stats.fallOfWickets.isNotEmpty) ...[
              const Divider(),
              Text('Fall of wickets', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(
                stats.fallOfWickets
                    .map(
                      (w) =>
                          '${w.score}-${w.number} (${m.playerName(w.batterId)}, ${w.overs})',
                    )
                    .join(', '),
                style: small,
              ),
            ],
            const Divider(),
            _tableRow(['Bowler', 'O', 'M', 'R', 'W', 'Econ'], style: head),
            for (final f in bowlers.values)
              _tableRow(first: _nameCell(m, f.playerId), [
                m.playerName(f.playerId),
                f.overs,
                '${f.maidens}',
                '${f.runs}',
                '${f.wickets}',
                f.economy.toStringAsFixed(1),
              ]),
            if (stats.partnerships.isNotEmpty) ...[
              const Divider(),
              Text('Partnerships', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              for (final p in stats.partnerships) _partnershipRow(context, p),
            ],
          ],
        ),
      ),
    );
  }

  Widget _partnershipRow(BuildContext context, Partnership p) {
    final m = match;
    final names = p.batterB == null
        ? m.playerName(p.batterA)
        : '${m.playerName(p.batterA)} ${p.runsA} & ${m.playerName(p.batterB!)} ${p.runsB}';
    final end = switch (p.endedBy) {
      null => ' · unbroken',
      'retired' => ' · ended by retirement',
      _ => '',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$names$end',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Text(
            '${p.runs} (${p.balls})',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  Widget _batterRow(CricketMatch m, String id, BatterFigures f) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PlayerNameText(
                  m.playerName(id),
                  common: m.isCommon(id),
                  style: TextStyle(
                    fontWeight: f.isOut ? null : FontWeight.w600,
                  ),
                ),
                Text(
                  dismissalText(m, f),
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
          Expanded(
            child: Text(
              '${f.runs}',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(child: Text('${f.balls}', textAlign: TextAlign.center)),
          Expanded(child: Text('${f.fours}', textAlign: TextAlign.center)),
          Expanded(child: Text('${f.sixes}', textAlign: TextAlign.center)),
          Expanded(
            child: Text(
              f.strikeRate.toStringAsFixed(0),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

Widget _tableRow(List<String> cells, {TextStyle? style, Widget? first}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(
          flex: 4,
          child:
              first ??
              Text(cells[0], style: style, overflow: TextOverflow.ellipsis),
        ),
        for (final c in cells.skip(1)) Expanded(child: _fitCell(c, style)),
      ],
    ),
  );
}

/// A player's name in a table, with the "↔ BOTH" pill if they play for
/// both sides.
Widget _nameCell(CricketMatch m, String id) => Align(
  alignment: Alignment.centerLeft,
  child: PlayerNameText(m.playerName(id), common: m.isCommon(id), badgeSize: 8),
);

/// A numeric table cell that shrinks instead of wrapping on narrow phones.
Widget _fitCell(String c, TextStyle? style) => FittedBox(
  fit: BoxFit.scaleDown,
  child: Text(c, style: style, maxLines: 1, textAlign: TextAlign.center),
);

// --------------------------------------------------------------- commentary

/// Innings picker shared by Commentary and Stats: defaults to the latest.
class _InningsPicker extends StatelessWidget {
  final CricketMatch match;
  final int selected;
  final ValueChanged<int> onChanged;
  const _InningsPicker({
    required this.match,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (match.innings.length < 2) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Row(
        children: [
          for (var i = 0; i < match.innings.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(inningsTitle(match, match.innings[i])),
                selected: selected == i,
                onSelected: (_) => onChanged(i),
              ),
            ),
        ],
      ),
    );
  }
}

class _CommentaryTab extends StatefulWidget {
  final CricketMatch match;
  const _CommentaryTab({required this.match});

  @override
  State<_CommentaryTab> createState() => _CommentaryTabState();
}

class _CommentaryTabState extends State<_CommentaryTab> {
  int? _pick;

  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    if (m.innings.isEmpty) {
      return const Center(child: Text('No balls bowled yet'));
    }
    final idx = (_pick ?? m.innings.length - 1).clamp(0, m.innings.length - 1);
    final inn = m.innings[idx];
    final items = commentary(m, inn);
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        _InningsPicker(
          match: m,
          selected: idx,
          onChanged: (i) => setState(() => _pick = i),
        ),
        Expanded(
          child: items.isEmpty
              ? const Center(child: Text('No balls bowled yet'))
              : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                    0,
                    8,
                    0,
                    8 + MediaQuery.paddingOf(context).bottom,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final it = items[i];
                    if (it.overEnd != null) {
                      return Container(
                        margin: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          it.text,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      );
                    }
                    if (it.note) {
                      return ListTile(
                        dense: true,
                        leading: const Icon(Icons.swap_horiz, size: 20),
                        title: Text(
                          it.text,
                          style: const TextStyle(fontStyle: FontStyle.italic),
                        ),
                      );
                    }
                    final b = it.ball!;
                    return ListTile(
                      dense: true,
                      leading: SizedBox(
                        width: 34,
                        child: Text(
                          it.position,
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                      ),
                      title: Text(it.text),
                      trailing: _BallBadge(ball: b),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _BallBadge extends StatelessWidget {
  final Ball ball;
  const _BallBadge({required this.ball});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg) = ball.wicket != null
        ? (scheme.error, scheme.onError)
        : ball.retired
        ? (scheme.secondary, scheme.onSecondary)
        : (ball.isFour || ball.isSix)
        ? (scheme.tertiary, scheme.onTertiary)
        : (scheme.surfaceContainerHighest, scheme.onSurface);
    return Semantics(
      label: ball.spokenLabel,
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 32),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          ball.label,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: fg,
            fontWeight: FontWeight.bold,
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- stats

class _StatsTab extends StatefulWidget {
  final CricketMatch match;
  const _StatsTab({required this.match});

  @override
  State<_StatsTab> createState() => _StatsTabState();
}

class _StatsTabState extends State<_StatsTab> {
  int? _pick;
  int? _over;
  int? _wormOver;

  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    if (m.innings.isEmpty || m.innings.every((i) => i.balls.isEmpty)) {
      return const Center(child: Text('Stats appear once play starts'));
    }
    final idx = (_pick ?? m.innings.length - 1).clamp(0, m.innings.length - 1);
    final inn = m.innings[idx];
    final s = InningsStats(m, inn);
    final theme = Theme.of(context);
    final main = m.mainInnings.map((i) => InningsStats(m, i)).toList();
    final selOver = _over != null && _over! < s.overs.length
        ? s.overs[_over!]
        : null;

    return ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      children: [
        _InningsPicker(
          match: m,
          selected: idx,
          onChanged: (i) => setState(() {
            _pick = i;
            _over = null;
          }),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _StatTile('Run rate', inn.runRate.toStringAsFixed(2)),
                  _StatTile('Fours', '${s.fours}'),
                  _StatTile('Sixes', '${s.sixes}'),
                  _StatTile(
                    'Dot balls',
                    '${s.dots} (${s.dotPercent.toStringAsFixed(0)}%)',
                  ),
                  _StatTile(
                    'Boundary runs',
                    '${s.boundaryRuns} (${s.boundaryPercent.toStringAsFixed(0)}%)',
                  ),
                  _StatTile('Extras', '${inn.extras}'),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Runs per over · ${inningsTitle(m, inn)}',
                style: theme.textTheme.titleSmall,
              ),
              Text(
                'Tap a bar for the over. ● marks a wicket.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              ManhattanChart(
                overs: [
                  for (final o in s.overs)
                    ManhattanOver(o.number, o.runs, o.wickets),
                ],
                selected: _over,
                onSelect: (i) => setState(() => _over = i),
              ),
              if (selOver != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Over ${selOver.number} · ${selOver.bowlersText(m)} · '
                    '${selOver.runs} run${selOver.runs == 1 ? '' : 's'}'
                    '${selOver.wickets > 0 ? ' · ${selOver.wickets} wkt' : ''}'
                    ' · ${selOver.balls.map((b) => b.label).join(' ')}',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Over-by-over table'),
                children: [
                  _tableRow(['Over', 'Runs', 'Wkts', 'Score']),
                  for (final o in s.overs)
                    _tableRow([
                      '${o.number} · ${o.bowlersText(m)}',
                      '${o.runs}',
                      '${o.wickets}',
                      '${o.scoreAfter}/${o.wicketsAfter}',
                    ]),
                ],
              ),
              if (main.length == 2 &&
                  main.every((x) => x.overs.isNotEmpty)) ...[
                const SizedBox(height: 16),
                Text('Run worm', style: theme.textTheme.titleSmall),
                Text(
                  'Cumulative runs by over. Tap to compare at an over.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                WormChart(
                  series: [
                    for (final x in main)
                      WormSeries(m.teamName(x.innings.battingTeamId), x.worm),
                  ],
                  selected: _wormOver,
                  onSelect: (i) => setState(() => _wormOver = i),
                ),
                if (_wormOver != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'After over ${_wormOver! + 1}: ${[for (final x in main) '${m.teamName(x.innings.battingTeamId)} '
                            '${_wormOver! < x.overs.length ? '${x.overs[_wormOver!].scoreAfter}/${x.overs[_wormOver!].wicketsAfter}' : '—'}'].join(' · ')}',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
              ],
              const SizedBox(height: 16),
              Text('Partnerships', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              _PartnershipBars(match: m, stats: s),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label, value;
  const _StatTile(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: 104,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Partnership sizes as thin horizontal bars, labelled in text ink.
class _PartnershipBars extends StatelessWidget {
  final CricketMatch match;
  final InningsStats stats;
  const _PartnershipBars({required this.match, required this.stats});

  @override
  Widget build(BuildContext context) {
    final ps = stats.partnerships;
    if (ps.isEmpty) return const Text('—');
    final maxRuns = ps.fold<int>(1, (m, p) => p.runs > m ? p.runs : m);
    final color = seriesColors(context)[0];
    final theme = Theme.of(context);
    return Column(
      children: [
        for (var i = 0; i < ps.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${_ordinalWicket(1 + ps.take(i).where((p) => p.endedBy == 'wicket').length, ps[i])} · ${match.playerName(ps[i].batterA)}'
                        '${ps[i].batterB == null ? '' : ' & ${match.playerName(ps[i].batterB!)}'}',
                        style: theme.textTheme.bodySmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${ps[i].runs} (${ps[i].balls})',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                LayoutBuilder(
                  builder: (context, c) => Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: ps[i].runs == 0
                          ? 2
                          : c.maxWidth * ps[i].runs / maxRuns,
                      height: 6,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: const BorderRadius.horizontal(
                          right: Radius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _ordinalWicket(int n, Partnership p) {
    final suffix = (n % 100 >= 11 && n % 100 <= 13)
        ? 'th'
        : switch (n % 10) {
            1 => 'st',
            2 => 'nd',
            3 => 'rd',
            _ => 'th',
          };
    // A retirement ends a partnership but not a wicket: the wicket number
    // carries on into the next stand.
    return '$n$suffix wkt${p.endedBy == 'retired' ? ' (retired)' : ''}';
  }
}
