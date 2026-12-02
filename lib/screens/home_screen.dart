import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../cloud/cloud_service.dart';
import '../models/match.dart';
import '../theme.dart';
import '../ui/kit.dart';
import '../services/match_command.dart';
import '../services/app_state.dart';
import 'club_screen.dart';
import 'history_screen.dart';
import 'match_setup_screen.dart';
import 'players_screen.dart';
import 'scorecard_screen.dart';
import 'scoring_screen.dart';
import 'help_sheet.dart';
import 'presence_widgets.dart';
import 'settings_sheet.dart';
import 'stats_screen.dart';
import 'backup_screen.dart';
import 'teams_screen.dart';
import '../widgets/toss.dart';
import '../services/score_controller.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final sync = context.watch<ScoreController>();
    final cloud = context.watch<CloudService>();
    if (!state.loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final current = state.currentMatch;
    final dark = Theme.of(context).brightness == Brightness.dark;
    var n = 0; // entrance order
    Widget enter(Widget w) => Entrance(index: n++, child: w);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        // Club viewers follow and browse; they don't start matches.
        floatingActionButton: state.readOnly
            ? null
            : FloatingActionButton.extended(
                onPressed: () => _newMatch(context, state, sync),
                icon: const Icon(Icons.sports_cricket),
                label: const Text('New match'),
              ),
        body: ListView(
          // Below the status bar; clear of the FAB and the navigation bar.
          padding: EdgeInsets.fromLTRB(
            16,
            MediaQuery.paddingOf(context).top + 10,
            16,
            96 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            enter(_HomeHeader(cloud: cloud)),
            const SizedBox(height: 14),
            if (cloud.enabled) ...[
              enter(_ClubBar(cloud: cloud)),
              const SizedBox(height: 8),
            ],
            for (final m in state.liveMatches)
              enter(
                _FollowCard(match: m, cloud: cloud, canScore: !state.readOnly),
              ),
            if (state.loadError != null) ...[
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: ListTile(
                  leading: const Icon(Icons.warning_amber_rounded),
                  title: Text(state.loadError!),
                  subtitle: const Text(
                    'Everything readable was loaded. A copy of the unreadable data was kept.',
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (current != null)
              enter(_LiveMatchCard(match: current))
            else
              enter(_IdleCard(state: state)),
            const SectionHeader('Quick actions'),
            GridView(
              // No safe-area padding of its own: the list already has it.
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              // A fixed height (scaled with the text size) rather than an
              // aspect ratio, which overflowed on narrow phones.
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
                // Padding + icon are fixed; the two text lines grow with text size.
                mainAxisExtent: 84 + MediaQuery.textScalerOf(context).scale(44),
              ),
              children: [
                _Tile(
                  icon: Icons.person,
                  label: 'Players',
                  subtitle: '${state.players.length} registered',
                  onTap: () => _push(context, const PlayersScreen()),
                ),
                _Tile(
                  icon: Icons.groups,
                  label: 'Teams',
                  subtitle:
                      '${state.teams.length} team${state.teams.length == 1 ? '' : 's'}',
                  onTap: () => _push(context, const TeamsScreen()),
                ),
                _Tile(
                  icon: Icons.bar_chart,
                  label: 'Player stats',
                  subtitle: 'Batting & bowling',
                  onTap: () => _push(context, const StatsScreen()),
                ),
                _Tile(
                  icon: Icons.history,
                  label: 'Match history',
                  subtitle: '${state.history.length} played',
                  onTap: () => _push(context, const HistoryScreen()),
                ),
                _Tile(
                  icon: Icons.toll,
                  label: 'Toss a coin',
                  subtitle: 'Call heads or tails',
                  onTap: () => showTossSheet(context),
                ),
                _Tile(
                  icon: Icons.save_alt,
                  label: 'Backup',
                  subtitle: 'Export or import data',
                  onTap: () => _push(context, const BackupScreen()),
                ),
              ].indexed.map((e) => Entrance(index: n + e.$1, child: e.$2)).toList(),
            ),
          ],
        ),
      ),
    );
  }

  static void _push(BuildContext context, Widget screen) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

  Future<void> _newMatch(
    BuildContext context,
    AppState state,
    ScoreController sync,
  ) async {
    final current = state.currentMatch;
    // A match taken over from someone else can't be thrown away here: only
    // the club owner or whoever started it may do that.
    final canDiscard = current == null || state.canDeleteMatch(current);
    if (current != null && !current.isComplete && !canDiscard) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Finish this match first'),
          content: const Text(
            'You took this match over from another scorer, so only they or '
            'the club owner can abandon it. Finish and save it, then start a '
            'new one.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    if (current != null && current.isComplete) {
      // Finished but not saved yet: offer to save it rather than lose it.
      final choice = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Save the finished match?'),
          content: Text(
            '${current.result ?? 'The last match is over'}. It has not been saved to history yet.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            if (canDiscard)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'discard'),
                child: const Text('Discard'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      if (choice == null || !context.mounted) return;
      if (choice == 'save' && !sync.dispatch(MatchCommand.finish())) return;
    } else if (current != null) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Abandon current match?'),
          content: const Text(
            'Starting a new match discards the one in progress; its stats will not be recorded. Nothing changes until you tap Start match.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep playing'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      // Not abandoned here: backing out of setup keeps the match. Starting
      // the new one replaces it.
    }
    if (!context.mounted) return;
    _push(context, const MatchSetupScreen());
  }
}

class _LiveMatchCard extends StatelessWidget {
  final CricketMatch match;
  const _LiveMatchCard({required this.match});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final inn = match.currentInnings;
    final over = match.isComplete;
    const white = Colors.white;
    final muted = Colors.white.withValues(alpha: .75);
    void resume() => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ScoringScreen()),
    );

    return Pressable(
      onTap: resume,
      scale: .98,
      child: Hero(
        tag: 'score-${match.id}',
        child: Material(
          type: MaterialType.transparency,
          child: HeroPanel(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (over)
                      const Icon(Icons.emoji_events, color: Palette.gold)
                    else
                      const LiveDot(size: 8),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        over
                            ? 'Match over · not saved yet'
                            : 'Match in progress',
                        style: text.labelLarge?.copyWith(color: muted),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${match.teamName(match.teamAId)} vs ${match.teamName(match.teamBId)}',
                  style: text.titleLarge?.copyWith(color: white),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (over && match.result != null) ...[
                  const SizedBox(height: 6),
                  GoldFoilText(
                    match.result!,
                    style: text.titleMedium,
                    onDark: true,
                  ),
                ],
                const SizedBox(height: 4),
                if (inn == null || !inn.hasStarted)
                  Text(
                    'Waiting for the openers',
                    style: text.bodyMedium?.copyWith(color: muted),
                  )
                else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '${inn.totalRuns}/${inn.wickets}',
                        style: text.displaySmall?.copyWith(color: white),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            '${match.teamName(inn.battingTeamId)} · ${inn.oversText}/${inn.maxOvers} ov',
                            style: text.bodyMedium?.copyWith(color: muted),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (inn.target != null && inn.runsRequired! > 0)
                    Text(
                      'Need ${inn.runsRequired} from ${inn.ballsRemaining} balls',
                      style: text.titleSmall?.copyWith(color: white),
                    ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Palette.gold,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: resume,
                      icon: Icon(over ? Icons.save : Icons.play_arrow),
                      label: Text(over ? 'Review & save' : 'Resume scoring'),
                    ),
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: white),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ScorecardScreen(match: match),
                        ),
                      ),
                      child: const Text('Scorecard'),
                    ),
                    if (context.read<AppState>().canDiscardStale(match))
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: muted),
                        onPressed: () => _discard(context),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: const Text('Discard'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// "1h 20m" or "3 days".
  static String _ago(Duration d) {
    if (d.inDays >= 1) return '${d.inDays} day${d.inDays == 1 ? '' : 's'}';
    final m = d.inMinutes % 60;
    return '${d.inHours}h${m == 0 ? '' : ' ${m}m'}';
  }

  Future<void> _discard(BuildContext context) async {
    final state = context.read<AppState>();
    final ago = _ago(DateTime.now().difference(match.createdAt));
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard this match?'),
        content: Text(
          '${match.teamName(match.teamAId)} vs '
          '${match.teamName(match.teamBId)} started $ago ago and is not '
          'finished. It will not be saved to history and no stats will be '
          'recorded. This can\'t be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    // Still the same match: it may have been finished or replaced meanwhile.
    if (ok == true && state.currentMatch?.id == match.id) {
      state.abandonMatch();
    }
  }
}

/// Wordmark ("CRICKET" + gold "SCORER") with settings and club buttons.
class _HomeHeader extends StatelessWidget {
  final CloudService cloud;
  const _HomeHeader({required this.cloud});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Semantics(
                header: true,
                label: 'Cricket Scorer',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SlashMark(height: 16),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        children: [
                          Text('CRICKET ', style: text.headlineLarge),
                          GoldFoilText('SCORER', style: text.headlineLarge),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Help',
              icon: const Icon(Icons.help_outline),
              onPressed: () => showHelpSheet(context),
            ),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.tune),
              onPressed: () => showSettingsSheet(context),
            ),
            if (cloud.enabled)
              IconButton(
                tooltip: 'Club',
                icon: Icon(
                  cloud.activeClub != null
                      ? Icons.groups_2
                      : Icons.account_circle_outlined,
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ClubScreen()),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _IdleCard extends StatelessWidget {
  final AppState state;
  const _IdleCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final last = state.history.isEmpty ? null : state.history.first;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.sports_cricket, size: 32),
        title: const Text('No match in progress'),
        subtitle: Text(
          last == null
              ? 'Tap New match to get going.'
              : 'Last: ${last.teamName(last.teamAId)} vs ${last.teamName(last.teamBId)}'
                    '${last.result == null ? '' : ' — ${last.result}'}',
        ),
        titleTextStyle: text.titleMedium,
        onTap: last == null
            ? null
            : () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => ScorecardScreen(match: last)),
              ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  final VoidCallback onTap;
  const _Tile({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Pressable(
      onTap: onTap,
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Icon on a small red chamfered badge.
              Container(
                width: 40,
                height: 40,
                decoration: ShapeDecoration(
                  shape: chamfer(9),
                  gradient: Palette.redGlow,
                ),
                child: Icon(icon, size: 22, color: Colors.white),
              ),
              const Spacer(),
              Text(
                label,
                style: text.titleMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                subtitle,
                style: text.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClubBar extends StatelessWidget {
  final CloudService cloud;
  const _ClubBar({required this.cloud});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final club = cloud.activeClub;
    final String title;
    String subtitle;
    if (!cloud.signedIn) {
      title = 'On this phone';
      subtitle = 'Sign in to share players and matches with your club';
    } else if (club == null) {
      title = 'On this phone';
      subtitle = cloud.clubs.isEmpty
          ? 'Create or join a club to score together'
          : 'Tap to open one of your clubs';
    } else {
      title = club.name.isEmpty ? 'Club' : club.name;
      subtitle = switch (cloud.myRole) {
        ClubRole.owner => 'You own this club',
        ClubRole.scorer => 'You can score',
        ClubRole.viewer => 'Viewer · you can follow matches and see stats',
        null => 'Connecting…',
      };
      final sync = cloud.syncLabel;
      if (sync != null) subtitle = '$subtitle\n$sync';
      final asking = cloud.isOwner ? cloud.joinRequests.length : 0;
      if (asking > 0) {
        subtitle = '$subtitle\n$asking asking to join · tap to approve';
      }
    }
    if (cloud.pendingClubs.isNotEmpty) {
      subtitle =
          '$subtitle\nWaiting for ${cloud.pendingClubs.map((c) => c.name).join(', ')} to approve you';
    }
    return Column(
      children: [
        Card(
          color: club != null ? scheme.secondaryContainer : null,
          child: ListTile(
            leading: Icon(
              club != null ? Icons.groups_2 : Icons.phone_android,
              color: club != null ? scheme.onSecondaryContainer : null,
            ),
            title: Text(title),
            subtitle: Text(subtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ClubScreen()),
            ),
          ),
        ),
        if (cloud.info != null)
          Card(
            color: scheme.tertiaryContainer,
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.info_outline),
              title: Text(cloud.info!),
              trailing: IconButton(
                tooltip: 'Dismiss',
                icon: const Icon(Icons.close),
                onPressed: cloud.clearInfo,
              ),
            ),
          ),
        if (cloud.error != null)
          Card(
            color: scheme.errorContainer,
            child: ListTile(
              dense: true,
              leading: Icon(
                Icons.error_outline,
                color: scheme.onErrorContainer,
              ),
              title: Text(
                cloud.error!,
                style: TextStyle(color: scheme.onErrorContainer),
              ),
              trailing: IconButton(
                tooltip: 'Dismiss',
                icon: const Icon(Icons.close),
                onPressed: cloud.clearError,
              ),
            ),
          ),
      ],
    );
  }
}

/// A club member's match being scored on another phone: follow it live,
/// ask to score it, or take it back (whoever started it, the club owner).
class _FollowCard extends StatelessWidget {
  final CricketMatch match;
  final CloudService cloud;
  final bool canScore;
  const _FollowCard({
    required this.match,
    required this.cloud,
    required this.canScore,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final inn = match.currentInnings;
    final score = inn == null || !inn.hasStarted
        ? 'Not started'
        : '${match.teamName(inn.battingTeamId)} ${inn.totalRuns}/${inn.wickets} (${inn.oversText} ov)';
    void follow() => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ScorecardScreen(match: match, initialTab: 0),
      ),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: follow,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.circle, size: 10, color: scheme.error),
                  const SizedBox(width: 6),
                  Text('LIVE', style: text.labelMedium),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${match.teamName(match.teamAId)} vs ${match.teamName(match.teamBId)}',
                      style: text.titleSmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(score, style: text.bodyLarge),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: follow,
                    icon: const Icon(Icons.visibility),
                    label: const Text('Follow'),
                  ),
                ],
              ),
              // Ask to score / take back (one scorer at a time).
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: ScoringHandoverControls(match: match),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
