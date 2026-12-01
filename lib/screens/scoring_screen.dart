import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../cloud/cloud_service.dart';
import '../models/match.dart';
import '../services/app_state.dart';
import '../services/match_stats.dart';
import '../services/match_command.dart';
import '../services/score_controller.dart';
import '../services/scoring_prefs.dart';
import '../services/screen_mode.dart';
import 'help_sheet.dart';
import 'presence_widgets.dart';
import 'rematch_sheet.dart';
import 'scorecard_screen.dart';
import '../theme.dart';
import '../ui/celebrations.dart';
import '../ui/kit.dart';
import '../widgets/scorecard_card.dart';
import '../ui/feedback.dart';
import '../ui/guided_steps.dart';

class ScoringScreen extends StatelessWidget {
  const ScoringScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final sync = context.watch<ScoreController>();
    final cloud = context.watch<CloudService>();
    final match = state.currentMatch;
    // Scoring was just handed over (or taken back): follow it instead.
    final gone = sync.lastMatchId;
    final following = match == null && gone != null
        ? state.liveMatches.where((m) => m.id == gone).firstOrNull
        : null;
    if (following != null) return _FollowAfterHandover(match: following);
    if (match != null) sync.lastMatchId = match.id;
    if (match == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Scoring')),
        body: Center(child: Text('No match in progress')),
      );
    }
    final inn = match.currentInnings;
    if (inn == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Scoring')),
        body: const Center(child: Text('Match not started')),
      );
    }
    final live = !match.isComplete && !inn.isComplete && inn.hasStarted;
    final text = Theme.of(context).textTheme;

    final Widget body;
    final String phase;
    if (match.isComplete) {
      phase = 'over';
      body = _MatchOverPanel(match: match);
    } else if (inn.isComplete && match.canStartNextInnings) {
      phase = 'break';
      body = _InningsBreakPanel(match: match);
    } else if (!inn.hasStarted) {
      phase = 'openers';
      body = _OpenersPanel(match: match, innings: inn);
    } else {
      phase = 'live';
      body = _LiveScoring(match: match, innings: inn);
    }

    // Scoring mode: over the lock screen and screen kept on, so the phone
    // can be locked and handed over. While locked, only scoring works.
    return _ScoringMode(
      enabled: sync.isScorer,
      builder: (context, locked) => PopScope(
        canPop: !locked,
        child: Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${match.teamName(match.teamAId)} vs ${match.teamName(match.teamBId)}',
                  style: text.titleMedium?.copyWith(color: Colors.white),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  inn.isSuperOver
                      ? 'Super Over ${match.superOverRoundOf(inn)} · '
                            '${match.teamName(inn.battingTeamId)} batting'
                      : 'Innings ${match.innings.length} of ${match.inningsPlanned - 2 * match.superOverRounds} · ${match.overs} ov',
                  style: text.bodySmall?.copyWith(color: Colors.white70),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
            automaticallyImplyLeading: !locked,
            actions: [
              if (locked)
                const Tooltip(
                  message: 'Phone locked: scoring only. Unlock for the rest.',
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(Icons.lock_outline, semanticLabel: 'Locked'),
                  ),
                ),
              // Club sync state: synced, syncing, or offline.
              if (cloud.activeClub != null)
                Tooltip(
                  message: cloud.syncLabel ?? '',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Icon(
                      !cloud.online
                          ? Icons.cloud_off
                          : cloud.pendingWrites
                          ? Icons.cloud_upload_outlined
                          : Icons.cloud_done_outlined,
                      color: !cloud.online ? Palette.gold : Colors.white,
                      semanticLabel: cloud.syncLabel,
                    ),
                  ),
                ),
              // Locked: scoring only. The scorecard (with its share and
              // who-scores buttons) and help wait until the phone is unlocked.
              if (!locked)
                IconButton(
                  tooltip: 'Help',
                  icon: const Icon(Icons.help_outline),
                  onPressed: () => showHelpSheet(
                    context,
                    open: match.isComplete
                        ? HelpTopic.finish
                        : HelpTopic.scoring,
                  ),
                ),
              if (!locked)
                IconButton(
                  tooltip: 'Scorecard',
                  icon: const Icon(Icons.list_alt),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ScorecardScreen(match: match),
                    ),
                  ),
                ),
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) {
                  switch (v) {
                    case 'end':
                      _confirmEndInnings(context, sync);
                    case 'retire':
                      _retireBatter(context, sync, match, inn);
                    case 'retire-bowler':
                      _changeBowler(context, sync, match, inn);
                  }
                },
                itemBuilder: (_) => [
                  if (live && sync.isScorer && inn.bowlerId != null)
                    PopupMenuItem(
                      value: 'retire-bowler',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.sports_baseball_outlined),
                        title: Text(
                          inn.overInProgress
                              ? 'Retire bowler'
                              : 'Change bowler',
                        ),
                      ),
                    ),
                  if (live && sync.isScorer)
                    const PopupMenuItem(
                      value: 'retire',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.personal_injury_outlined),
                        title: Text('Retire batter (hurt)'),
                      ),
                    ),
                  if (live && sync.isScorer)
                    const PopupMenuItem(
                      value: 'end',
                      child: ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.flag_outlined),
                        title: Text('End innings early'),
                      ),
                    ),
                ],
              ),
            ],
          ),
          // Moving between openers, live scoring, the innings break and the
          // result cross-fades with a slight rise instead of snapping.
          // Tell the club this match is open here (scoring, or watching for a
          // viewer), for the "who's on" badge and real-time writes.
          body: PresenceClaim(
            matchId: match.id,
            scoring: sync.isScorer,
            child: _Toaster(
              child: AnimatedSwitcher(
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 380),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0, .03),
                      end: Offset.zero,
                    ).animate(anim),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey('$phase-${match.innings.length}'),
                  child: body,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows short notices (refused actions from any panel, "Undid …") at the
/// top of the scoring screen, where they never cover the scoring pad.
class _Toaster extends StatefulWidget {
  final Widget child;
  const _Toaster({required this.child});

  static void show(BuildContext context, String msg, {bool error = false}) =>
      context.findAncestorStateOfType<_ToasterState>()?._show(msg, error);

  @override
  State<_Toaster> createState() => _ToasterState();
}

class _ToasterState extends State<_Toaster> {
  late final ScoreController _sync = context.read<ScoreController>();
  // Read in initState: a lazy `late` initialiser would first run inside
  // _onSync, after the count had already moved, and swallow that message.
  late int _seen;
  late int _seenNotice;
  String? _msg;
  bool _error = false;
  int _serial = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _seen = _sync.errorCount;
    _seenNotice = _sync.noticeCount;
    _sync.addListener(_onSync);
  }

  @override
  void dispose() {
    _sync.removeListener(_onSync);
    _timer?.cancel();
    super.dispose();
  }

  void _onSync() {
    if (_sync.noticeCount != _seenNotice) {
      _seenNotice = _sync.noticeCount;
      final n = _sync.lastNotice;
      if (n != null) _show(n, false);
    }
    if (_sync.errorCount == _seen) return;
    _seen = _sync.errorCount;
    final msg = _sync.lastError;
    if (msg != null) _show(msg, true);
  }

  void _show(String msg, bool error) {
    if (!mounted) return;
    _timer?.cancel();
    setState(() {
      _msg = msg;
      _error = error;
      _serial++;
    });
    _timer = Timer(Duration(seconds: error ? 4 : 2), () {
      if (mounted) setState(() => _msg = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final msg = _msg;
    return Stack(
      children: [
        widget.child,
        Positioned(
          top: 8,
          left: 16,
          right: 16,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: msg == null
                ? const SizedBox.shrink()
                : Material(
                    key: ValueKey(_serial),
                    elevation: 4,
                    borderRadius: BorderRadius.circular(12),
                    color: _error ? scheme.error : scheme.inverseSurface,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _msg = null),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _error
                                  ? Icons.error_outline
                                  : _msg!.startsWith('Undid')
                                  ? Icons.undo
                                  : Icons.info_outline,
                              size: 18,
                              color: _error
                                  ? scheme.onError
                                  : scheme.onInverseSurface,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                msg,
                                style: TextStyle(
                                  color: _error
                                      ? scheme.onError
                                      : scheme.onInverseSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

/// Short phones (or large text): the live view tightens up so the score,
/// batters and bowler still fit above the scoring pad.
bool _compact(BuildContext context) =>
    MediaQuery.sizeOf(context).height /
        MediaQuery.textScalerOf(context).scale(1) <
    760;

/// Narrow phones (or large text): headers drop secondary labels.
bool _narrow(BuildContext context) =>
    MediaQuery.sizeOf(context).width /
        MediaQuery.textScalerOf(context).scale(1) <
    330;

/// Bottom padding that keeps the end of a scrolling panel clear of the
/// gesture bar / navigation buttons on edge-to-edge phones.
double _bottomInset(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom;

/// Takes back the last action, asking first when it removes a wicket or a
/// retirement, then says what was undone.
Future<void> _undo(
  BuildContext context,
  ScoreController sync,
  CricketMatch match,
) async {
  final what = match.undoDescription;
  if (what == null) return;
  final inn = match.currentInnings;
  final last = inn == null || inn.balls.isEmpty ? null : inn.balls.last;
  if (last != null && last.endsPartnership) {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Undo?'),
        content: Text('This takes back the $what.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Undo'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
  }
  Fx.light();
  if (!sync.dispatch(MatchCommand.undo()) || !context.mounted) return;
  _Toaster.show(context, 'Undid $what');
}

Future<void> _confirmEndInnings(
  BuildContext context,
  ScoreController sync,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('End innings now?'),
      content: const Text(
        'Use this for a declaration or when play cannot continue. You can reopen it afterwards.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('End innings'),
        ),
      ],
    ),
  );
  if (ok == true) sync.dispatch(MatchCommand.setClosed(true));
}

Future<void> _retireBatter(
  BuildContext context,
  ScoreController sync,
  CricketMatch match,
  Innings inn,
) async {
  final result = await showModalBottomSheet<_RetireResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _RetireSheet(match: match, innings: inn),
  );
  if (result == null) return;
  Fx.medium();
  sync.dispatch(
    MatchCommand.retire(
      batterId: result.batterId,
      newBatterId: result.newBatterId,
    ),
  );
}

class _RetireResult {
  final String batterId;
  final String? newBatterId;
  const _RetireResult(this.batterId, this.newBatterId);
}

/// Retired hurt: not a wicket. The batter can come back later, at the fall
/// of a wicket or another retirement.
class _RetireSheet extends StatefulWidget {
  final CricketMatch match;
  final Innings innings;
  const _RetireSheet({required this.match, required this.innings});

  @override
  State<_RetireSheet> createState() => _RetireSheetState();
}

class _RetireSheetState extends State<_RetireSheet> {
  /// Who is retiring; null until picked.
  String? _out;

  /// Who comes in; only meaningful once [_chosen] (null = nobody).
  String? _in;
  bool _chosen = false;

  @override
  Widget build(BuildContext context) {
    final inn = widget.innings;
    final m = widget.match;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final out = _out;
    final candidates = inn.availableBatters.where((id) => id != out).toList();
    final partner = out == null
        ? null
        : inn.atCrease.where((id) => id != out).firstOrNull;
    final canGoAlone = partner != null;
    final blocked = out != null && candidates.isEmpty && !canGoAlone;
    // Only one option: nothing to choose.
    if (out != null && !_chosen && candidates.isEmpty && canGoAlone) {
      _chosen = true;
    }
    if (out != null && !inn.atCrease.contains(out)) {
      // The innings moved on underneath the sheet (e.g. on another phone).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.maybePop(context);
      });
      return const SizedBox.shrink();
    }
    final steps = [
      GuidedStep(
        id: 'retiring',
        title: 'Who is retiring',
        summary: out == null ? null : m.playerName(out),
        builder: (_) => Wrap(
          spacing: 8,
          children: [
            for (final id in inn.atCrease)
              ChoiceChip(
                avatar: _bothAvatar(m, id),
                key: ValueKey('retiring-$id'),
                label: Text(
                  '${m.playerName(id)}${id == inn.strikerId ? ' (striker)' : ''}',
                ),
                selected: out == id,
                onSelected: (_) => setState(() {
                  _out = id;
                  _in = null;
                  _chosen = false;
                }),
              ),
          ],
        ),
      ),
      if (out != null && !blocked)
        GuidedStep(
          id: 'coming-in',
          title: 'Coming in',
          summary: !_chosen
              ? null
              : _in == null
              ? 'Nobody'
              : m.playerName(_in!),
          builder: (_) => Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final id in candidates)
                ChoiceChip(
                  avatar: _bothAvatar(m, id),
                  key: ValueKey('coming-in-$id'),
                  label: Text(
                    '${m.playerName(id)}${inn.retiredBatters.contains(id) ? ' (returning)' : ''}',
                  ),
                  selected: _chosen && _in == id,
                  onSelected: (_) => setState(() {
                    _in = id;
                    _chosen = true;
                  }),
                ),
              if (canGoAlone)
                ChoiceChip(
                  label: Text('Nobody — ${m.playerName(partner)} bats alone'),
                  selected: _chosen && _in == null,
                  onSelected: (_) => setState(() {
                    _in = null;
                    _chosen = true;
                  }),
                ),
            ],
          ),
        ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + _bottomInset(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.personal_injury_outlined, color: scheme.secondary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Retired hurt',
                  style: text.titleLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Not a wicket and no ball is bowled. The batter is not out and can come back in later.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(child: GuidedSteps(steps: steps)),
          ),
          if (blocked)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Nobody can take their place. Use End innings instead.',
                style: TextStyle(color: scheme.error),
              ),
            ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey('retire-confirm'),
                onPressed: out == null || blocked || !_chosen
                    ? null
                    : () => Navigator.pop(context, _RetireResult(out, _in)),
                icon: const Icon(Icons.check),
                label: const Text('Retire'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _initial(String name) => name.isEmpty ? '?' : name[0].toUpperCase();

/// Shown instead of the scoring pad for a club viewer (e.g. a scorer who was
/// made a viewer mid-match).
class _ViewOnlyBar extends StatelessWidget {
  final ScoreController sync;
  const _ViewOnlyBar({required this.sync});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      // Sits on the dock's own background.
      color: Colors.transparent,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Icon(Icons.visibility, color: scheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('View only', style: text.titleSmall),
                  Text(
                    'You are a viewer in this club. The owner can make you a scorer.',
                    style: text.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- openers

class _OpenersPanel extends StatefulWidget {
  final CricketMatch match;
  final Innings innings;
  const _OpenersPanel({required this.match, required this.innings});

  @override
  State<_OpenersPanel> createState() => _OpenersPanelState();
}

class _OpenersPanelState extends State<_OpenersPanel> {
  String? _striker, _nonStriker, _bowler;

  @override
  Widget build(BuildContext context) {
    final m = widget.match;
    final inn = widget.innings;
    final sync = context.watch<ScoreController>();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final ready = _striker != null && _nonStriker != null && _bowler != null;
    final chosen = [_striker, _nonStriker, _bowler].nonNulls.length;

    if (!sync.isScorer) {
      return Column(
        children: [
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.hourglass_top, size: 56, color: scheme.primary),
                    const SizedBox(height: 12),
                    Text(
                      '${inn.isSuperOver ? 'Super Over ${m.superOverRoundOf(inn)}' : 'Innings ${m.innings.length}'} · ${m.teamName(inn.battingTeamId)} batting',
                      style: text.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Waiting for the scorer to choose the openers',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
          _ViewOnlyBar(sync: sync),
        ],
      );
    }

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Entrance(
                child: HeroPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        inn.isSuperOver
                            ? 'Super Over ${m.superOverRoundOf(inn)} · one over, two wickets'
                            : 'Innings ${m.innings.length}',
                        style: text.labelLarge?.copyWith(color: Colors.white70),
                      ),
                      Text(
                        '${m.teamName(inn.battingTeamId)} batting',
                        style: text.headlineMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        inn.target != null
                            ? 'Target ${inn.target} in ${inn.maxOvers} over${inn.maxOvers == 1 ? '' : 's'}'
                            : '${inn.maxOvers} over${inn.maxOvers == 1 ? '' : 's'}',
                        style: inn.target != null
                            ? text.titleMedium?.copyWith(color: Palette.gold)
                            : text.bodyMedium?.copyWith(color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              GuidedSteps(
                steps: [
                  _pickStep(
                    id: 'striker',
                    title: 'Striker',
                    // A player on both sides can't open and bowl at once.
                    ids: [
                      for (final id in inn.battingPlayerIds)
                        if (id != _bowler && id != _nonStriker) id,
                    ],
                    selected: _striker,
                    nameOf: m.playerName,
                    isCommon: m.isCommon,
                    onPick: (v) => setState(() => _striker = v),
                  ),
                  _pickStep(
                    id: 'non-striker',
                    title: 'Non-striker',
                    ids: [
                      for (final id in inn.battingPlayerIds)
                        if (id != _bowler && id != _striker) id,
                    ],
                    selected: _nonStriker,
                    nameOf: m.playerName,
                    isCommon: m.isCommon,
                    onPick: (v) => setState(() => _nonStriker = v),
                  ),
                  _pickStep(
                    id: 'bowler',
                    title: 'Opening bowler',
                    ids: [
                      for (final id in inn.bowlingPlayerIds)
                        if (id != _striker && id != _nonStriker) id,
                    ],
                    selected: _bowler,
                    nameOf: m.playerName,
                    isCommon: m.isCommon,
                    onPick: (v) => setState(() => _bowler = v),
                  ),
                ],
              ),
            ],
          ),
        ),
        // Pinned so it is always reachable, however long the squads are.
        Container(
          color: scheme.surfaceContainerHigh,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  ready
                      ? 'Ready to start'
                      : '$chosen of 3 chosen · pick ${[if (_striker == null) 'striker', if (_nonStriker == null) 'non-striker', if (_bowler == null) 'bowler'].join(', ')}',
                  textAlign: TextAlign.center,
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: ready
                      ? () => sync.dispatch(
                          MatchCommand.startInnings(
                            striker: _striker!,
                            nonStriker: _nonStriker!,
                            bowler: _bowler!,
                          ),
                        )
                      : null,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(
                    inn.isSuperOver ? 'Start super over' : 'Start innings',
                  ),
                ),
                if (m.canCancelSuperOver)
                  TextButton.icon(
                    onPressed: () =>
                        sync.dispatch(MatchCommand.cancelSuperOver()),
                    icon: const Icon(Icons.close),
                    label: const Text('Cancel super over'),
                  )
                else if (m.innings.length > 1)
                  TextButton.icon(
                    onPressed: () => _undo(context, sync, m),
                    icon: const Icon(Icons.undo),
                    label: const Text('Back to the innings break'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A guided step that picks one player from [ids].
GuidedStep _pickStep({
  required String id,
  required String title,
  required List<String> ids,
  required String? selected,
  required String Function(String) nameOf,
  required ValueChanged<String> onPick,
  bool Function(String)? isCommon,
}) => GuidedStep(
  id: id,
  title: title,
  summary: selected == null
      ? null
      : '${nameOf(selected)}${isCommon?.call(selected) == true ? ' ↔ both' : ''}',
  builder: (_) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final p in ids)
        ChoiceChip(
          key: ValueKey('$id-$p'),
          avatar: isCommon?.call(p) == true
              ? const CommonBadge(size: 11, compact: true)
              : null,
          label: Text(nameOf(p)),
          selected: p == selected,
          onSelected: (_) => onPick(p),
        ),
    ],
  ),
);

// ---------------------------------------------------------------- live

class _LiveScoring extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  const _LiveScoring({required this.match, required this.innings});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<ScoreController>();
    return Celebrations(
      innings: innings,
      match: match,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: _compact(context)
                  ? const EdgeInsets.fromLTRB(10, 6, 10, 4)
                  : const EdgeInsets.fromLTRB(14, 12, 14, 8),
              children: [
                if (context.watch<AppState>().inCloud) ...[
                  HandoverRequestsBanner(matchId: match.id),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: PresenceBadge(matchId: match.id),
                    ),
                  ),
                ],
                Hero(
                  tag: 'score-${match.id}',
                  child: _ScoreHeader(match: match, innings: innings),
                ),
                SizedBox(height: _compact(context) ? 6 : 12),
                _BattersCard(match: match, innings: innings, sync: sync),
                _BowlerCard(match: match, innings: innings),
              ],
            ),
          ),
          // Pinned controls. On a tiny screen with huge text they may not
          // fit with the score above, so they scroll rather than overflow.
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.72,
            ),
            child: SingleChildScrollView(
              child: _Dock(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _OverStrip(innings: innings),
                    if (sync.isScorer &&
                        context.watch<AppState>().scoringBlockedReason != null)
                      _OfflineBanner(
                        reason: context.read<AppState>().scoringBlockedReason!,
                      ),
                    if (!sync.isScorer)
                      _ViewOnlyBar(sync: sync)
                    else
                      // Paused (greyed, no taps) while scoring must wait.
                      // The pad and the bowler picker swap with a slide and
                      // the dock resizes smoothly between them.
                      IgnorePointer(
                        ignoring:
                            context.watch<AppState>().scoringBlockedReason !=
                            null,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 200),
                          opacity:
                              context.watch<AppState>().scoringBlockedReason !=
                                  null
                              ? .35
                              : 1,
                          child: _SmoothSwap(
                            swapKey: innings.needsBowler ? 'picker' : 'pad',
                            child: innings.needsBowler
                                ? _BowlerPicker(
                                    match: match,
                                    innings: innings,
                                    sync: sync,
                                  )
                                : _ScoringPad(
                                    match: match,
                                    innings: innings,
                                    sync: sync,
                                  ),
                          ),
                        ),
                      ),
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

/// Resizes smoothly when its child's size changes. With reduced motion it
/// is left out entirely (a zero-length AnimatedSize trips a layout assert).
class _SmoothSize extends StatelessWidget {
  final Widget child;
  const _SmoothSize({required this.child});

  @override
  Widget build(BuildContext context) => reduceMotion(context)
      ? child
      : AnimatedSize(
          duration: const Duration(milliseconds: 270),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: child,
        );
}

/// Swaps [child] (identified by [swapKey]) with a short fade and slide,
/// resizing smoothly, so controls never jump.
class _SmoothSwap extends StatelessWidget {
  final String swapKey;
  final Widget child;
  final Offset from;
  const _SmoothSwap({
    required this.swapKey,
    required this.child,
    this.from = const Offset(0, .12),
  });

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    return _SmoothSize(
      child: AnimatedSwitcher(
        duration: reduce ? Duration.zero : const Duration(milliseconds: 260),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, ?current],
        ),
        transitionBuilder: (c, a) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(begin: from, end: Offset.zero).animate(a),
            child: c,
          ),
        ),
        child: KeyedSubtree(key: ValueKey(swapKey), child: child),
      ),
    );
  }
}

/// Why the pad is paused (offline with other scorers in the club).
class _OfflineBanner extends StatelessWidget {
  final String reason;
  const _OfflineBanner({required this.reason});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: ShapeDecoration(shape: chamfer(10), color: Palette.redDeep),
        child: Row(
          children: [
            const Icon(Icons.cloud_off, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                reason,
                style: text.bodySmall?.copyWith(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The dark "dugout" panel the pinned controls sit on, with a gold edge.
class _Dock extends StatelessWidget {
  final Widget child;
  const _Dock({required this.child});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF111114) : const Color(0xFFFFFFFF),
        border: Border(
          top: BorderSide(color: Palette.gold.withValues(alpha: .45)),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x55000000),
            blurRadius: 18,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Colour-coded balls of the current over, pinned above the scoring pad so
/// it stays visible on small screens.
class _OverStrip extends StatelessWidget {
  final Innings innings;
  const _OverStrip({required this.innings});

  @override
  Widget build(BuildContext context) {
    final inn = innings;
    final text = Theme.of(context).textTheme;
    final over = inn.currentOverBalls;
    final endOfOver = inn.needsBowler && !inn.needsBowlerMidOver;
    final overNo = inn.legalBalls ~/ 6 + (endOfOver ? 0 : 1);
    final firstIndex = inn.balls.length - over.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            endOfOver ? 'Last over' : 'Over $overNo',
            style: text.titleMedium?.copyWith(color: Palette.gold),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: over.isEmpty
                ? Text('No balls bowled yet', style: text.bodySmall)
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (i, b) in over.indexed)
                        _BallChip(
                          key: ValueKey('ball-${firstIndex + i}'),
                          ball: b,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _ScoreHeader extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  const _ScoreHeader({required this.match, required this.innings});

  @override
  Widget build(BuildContext context) {
    final inn = innings;
    final text = Theme.of(context).textTheme;
    final compact = _compact(context);
    final totalBalls = inn.maxOvers * 6;
    // The over strip already shows the last ball when space is tight.
    final last = inn.balls.isEmpty || compact ? null : inn.balls.last;
    const white = Colors.white;
    final muted = Colors.white.withValues(alpha: .72);

    return Material(
      type: MaterialType.transparency,
      child: HeroPanel(
        padding: compact
            ? const EdgeInsets.fromLTRB(16, 10, 16, 12)
            : const EdgeInsets.fromLTRB(18, 14, 18, 16),
        // Grows and shrinks smoothly as lines come and go.
        child: _SmoothSize(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (!inn.isComplete) ...[
                    const RepaintBoundary(child: LiveDot(size: 8)),
                    const SizedBox(width: 4),
                  ],
                  Expanded(
                    child: Text(
                      match.teamName(inn.battingTeamId),
                      style: text.titleMedium?.copyWith(color: white),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _StatPill('CRR ${inn.runRate.toStringAsFixed(2)}'),
                ],
              ),
              SizedBox(height: compact ? 0 : 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Semantics(
                      label:
                          '${match.teamName(inn.battingTeamId)} ${inn.totalRuns} for ${inn.wickets}, '
                          '${inn.oversText} of ${inn.maxOvers} overs',
                      excludeSemantics: true,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: RollingNumber(
                          '${inn.totalRuns}/${inn.wickets}',
                          key: const Key('score'),
                          style:
                              (compact ? text.displayMedium : text.displayLarge)
                                  ?.copyWith(color: white, height: 1),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  _OverRing(innings: inn, size: compact ? 64 : 78),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${inn.oversText} / ${inn.maxOvers} ov',
                      style: text.labelLarge?.copyWith(color: muted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _GradientBar(
                value: totalBalls == 0 ? 0 : inn.legalBalls / totalBalls,
                colors: const [Colors.white70, Colors.white],
              ),
              if (inn.target != null) ...[
                const SizedBox(height: 10),
                Builder(
                  builder: (_) {
                    final need = inn.runsRequired!;
                    final balls = inn.ballsRemaining;
                    final rrr = balls == 0 ? 0.0 : need * 6 / balls;
                    return Row(
                      children: [
                        Expanded(
                          child: Text(
                            need > 0
                                ? 'Need $need from $balls ball${balls == 1 ? '' : 's'}'
                                : 'Target reached',
                            style: text.titleSmall?.copyWith(color: white),
                          ),
                        ),
                        _StatPill('RRR ${rrr.toStringAsFixed(2)}', gold: true),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 6),
                _GradientBar(
                  value: (inn.totalRuns / inn.target!).clamp(0.0, 1.0),
                  colors: const [Palette.redBright, Palette.gold],
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      inn.extrasText,
                      style: text.bodySmall?.copyWith(color: muted),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Partnership ${inn.partnershipRuns} (${inn.partnershipBalls})',
                      style: text.bodySmall?.copyWith(color: muted),
                      textAlign: TextAlign.end,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              if (last != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(Icons.history, size: 14, color: muted),
                      const SizedBox(width: 4),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          layoutBuilder: (c, p) => Stack(
                            alignment: Alignment.centerLeft,
                            children: [...p, ?c],
                          ),
                          child: Text(
                            'Last ball: ${describeBall(last, match)}',
                            key: ValueKey(inn.balls.length),
                            style: text.bodySmall?.copyWith(
                              color: white,
                              fontStyle: FontStyle.italic,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small translucent chip on the scoreboard ("CRR 7.50").
class _StatPill extends StatelessWidget {
  final String label;
  final bool gold;
  const _StatPill(this.label, {this.gold = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: ShapeDecoration(
        shape: chamfer(6),
        color: gold ? Palette.gold : Colors.white.withValues(alpha: .14),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: gold ? Colors.black : Colors.white),
      ),
    );
  }
}

/// A slim progress bar with a gradient fill that animates to [value].
class _GradientBar extends StatelessWidget {
  final double value;
  final List<Color> colors;
  const _GradientBar({required this.value, required this.colors});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: Container(
        height: 6,
        color: Colors.white.withValues(alpha: .14),
        alignment: Alignment.centerLeft,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0.0, 1.0)),
          duration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 500),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => FractionallySizedBox(
            widthFactor: v,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: colors),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Six segments for the balls of the current over, filling as they're
/// bowled, with the over number in the middle.
class _OverRing extends StatelessWidget {
  final Innings innings;
  final double size;
  const _OverRing({required this.innings, required this.size});

  @override
  Widget build(BuildContext context) {
    final legal = innings.legalBalls;
    final inOver = innings.needsBowler && !innings.needsBowlerMidOver
        ? 6
        : (legal % 6 == 0 && innings.isComplete && legal > 0 ? 6 : legal % 6);
    final text = Theme.of(context).textTheme;
    return Semantics(
      label: '$inOver of 6 balls in this over',
      excludeSemantics: true,
      child: RepaintBoundary(
        child: SizedBox(
          width: size,
          height: size,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: inOver.toDouble()),
            duration: reduceMotion(context)
                ? Duration.zero
                : const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => CustomPaint(
              painter: _OverRingPainter(v),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      innings.oversText,
                      style: text.titleLarge?.copyWith(
                        color: Colors.white,
                        fontSize: size * 0.3,
                      ),
                    ),
                    Text(
                      'OVERS',
                      style: text.labelSmall?.copyWith(
                        color: Colors.white70,
                        fontSize: size * 0.11,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OverRingPainter extends CustomPainter {
  final double filled;
  _OverRingPainter(this.filled);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(4);
    const gap = 0.12;
    const seg = (2 * math.pi) / 6;
    for (var i = 0; i < 6; i++) {
      final f = (filled - i).clamp(0.0, 1.0);
      final start = -math.pi / 2 + i * seg + gap / 2;
      final sweep = seg - gap;
      canvas.drawArc(
        rect,
        start,
        sweep,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: .16),
      );
      if (f > 0) {
        canvas.drawArc(
          rect,
          start,
          sweep * f,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..strokeCap = StrokeCap.round
            ..color = Palette.gold,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_OverRingPainter old) => old.filled != filled;
}

class _BattersCard extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  final ScoreController sync;
  const _BattersCard({
    required this.match,
    required this.innings,
    required this.sync,
  });

  @override
  Widget build(BuildContext context) {
    final inn = innings;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final batters = inn.batterFigures;
    final canSwap = sync.isScorer && inn.nonStrikerId != null;
    final compact = _compact(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(2, compact ? 0 : 4, 0, 4),
          child: Row(
            children: [
              const SlashMark(height: 14),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Batting',
                  style: text.titleMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _narrow(context)
                    ? const SizedBox.shrink()
                    : Text(
                        inn.isSoloBatting
                            ? 'Last batter standing'
                            : canSwap
                            ? 'Tap a batter to change strike'
                            : '',
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodySmall,
                      ),
              ),
            ],
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, id) in inn.atCrease.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                // A new batter slides into the slot; the same batter just
                // updates in place.
                child: _SmoothSwap(
                  swapKey: 'slot$i-$id',
                  from: const Offset(0, .25),
                  child: _BatterTile(
                    key: ValueKey('batter-$id'),
                    name: match.playerName(id),
                    common: match.isCommon(id),
                    figures: batters[id],
                    striker: id == inn.strikerId,
                    compact: compact,
                    onTap: (id == inn.strikerId || !canSwap)
                        ? null
                        : () => sync.dispatch(MatchCommand.swapStrike()),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (scheme.brightness == Brightness.dark) const SizedBox(height: 2),
      ],
    );
  }
}

/// One batter at the crease: name, runs (balls), 4s/6s and strike rate.
/// The striker glows red with a bat; tapping the other one swaps strike.
class _BatterTile extends StatelessWidget {
  final String name;
  final BatterFigures? figures;
  final bool striker;
  final bool compact;
  final bool common;
  final VoidCallback? onTap;
  const _BatterTile({
    super.key,
    required this.name,
    this.common = false,
    required this.figures,
    required this.striker,
    required this.compact,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final f = figures;
    final fifty = (f?.runs ?? 0) >= 50;
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: reduceMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        curve: Curves.easeOutCubic,
        padding: EdgeInsets.fromLTRB(
          12,
          compact ? 8 : 12,
          10,
          compact ? 8 : 12,
        ),
        decoration: ShapeDecoration(
          shape: chamfer(
            12,
            BorderSide(
              color: striker
                  ? Palette.redBright
                  : (dark ? const Color(0xFF2C292B) : const Color(0xFFE6DEDA)),
              width: striker ? 1.5 : 1,
            ),
          ),
          gradient: striker
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: dark
                      ? const [Color(0xFF3A0A12), Color(0xFF17171B)]
                      : const [Color(0xFFFFE3E3), Colors.white],
                )
              : null,
          color: striker
              ? null
              : (dark ? const Color(0xFF151518) : Colors.white),
          shadows: striker
              ? [
                  BoxShadow(
                    color: Palette.red.withValues(alpha: dark ? .35 : .2),
                    blurRadius: 16,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Flexible(
                  child: Text(
                    name,
                    key: striker ? const Key('striker-name') : null,
                    style: text.titleSmall,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (common) ...[
                  const SizedBox(width: 4),
                  const CommonBadge(size: 9),
                ],
                if (striker) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.sports_cricket, size: 15, color: scheme.primary),
                ],
              ],
            ),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${f?.runs ?? 0}',
                    style: text.headlineMedium?.copyWith(
                      color: fifty ? Palette.gold : null,
                    ),
                  ),
                  TextSpan(text: '  (${f?.balls ?? 0})', style: text.bodySmall),
                ],
              ),
            ),
            Text(
              '${f?.fours ?? 0}×4 · ${f?.sixes ?? 0}×6 · SR ${(f?.strikeRate ?? 0).toStringAsFixed(0)}',
              style: text.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _BowlerCard extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  const _BowlerCard({required this.match, required this.innings});

  @override
  Widget build(BuildContext context) {
    final inn = innings;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final f = inn.bowlerId == null ? null : inn.bowlerFigures[inn.bowlerId!];
    final over = inn.currentOverBalls;
    final overRuns = over.fold(0, (s, b) => s + b.totalRuns);
    final overWkts = over.where((b) => b.wicket != null).length;
    final overNo = inn.legalBalls ~/ 6;
    final sync = context.watch<ScoreController>();
    final compact = _compact(context);

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Card(
        margin: EdgeInsets.zero,
        child: _SmoothSwap(
          swapKey: 'bowler-${inn.bowlerId}',
          from: const Offset(.08, 0),
          child: inn.bowlerId != null
              ? ListTile(
                  visualDensity: compact
                      ? const VisualDensity(vertical: -3)
                      : null,
                  onTap: sync.isScorer
                      ? () => _changeBowler(context, sync, match, inn)
                      : null,
                  leading: Icon(
                    Icons.sports_baseball,
                    color: Palette.gold,
                    size: compact ? 22 : 28,
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          match.playerName(inn.bowlerId!),
                          style: text.titleSmall,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (match.isCommon(inn.bowlerId!)) ...[
                        const SizedBox(width: 4),
                        const CommonBadge(size: 9),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    '${f?.overs ?? '0.0'} ov · ${f?.maidens ?? 0} mdn · econ ${(f?.economy ?? 0).toStringAsFixed(1)}',
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${f?.wickets ?? 0}-${f?.runs ?? 0}',
                        style: text.headlineSmall?.copyWith(
                          color: (f?.wickets ?? 0) >= 3 ? Palette.gold : null,
                        ),
                      ),
                      if (sync.isScorer) ...[
                        const SizedBox(width: 6),
                        Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      ],
                    ],
                  ),
                )
              : inn.needsBowlerMidOver
              ? ListTile(
                  leading: const Icon(Icons.swap_horiz, color: Palette.gold),
                  title: Text('Bowler needed', style: text.titleSmall),
                  subtitle: const Text(
                    'The bowler went in to bat · choose who finishes the over below',
                  ),
                )
              : ListTile(
                  leading: const Icon(Icons.hourglass_top, color: Palette.gold),
                  title: Text('Over $overNo complete', style: text.titleSmall),
                  subtitle: Text(
                    '$overRuns run${overRuns == 1 ? '' : 's'}, $overWkts wicket${overWkts == 1 ? '' : 's'} · choose the next bowler below',
                  ),
                ),
        ),
      ),
    );
  }
}

class _BallChip extends StatelessWidget {
  final Ball ball;
  const _BallChip({super.key, required this.ball});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    Gradient? gradient;
    Color? bg;
    Color fg;
    BorderSide side = BorderSide.none;
    if (ball.wicket != null) {
      gradient = Palette.redGlow;
      fg = Colors.white;
    } else if (ball.isFour || ball.isSix) {
      gradient = Palette.goldFill;
      fg = Colors.black;
    } else if (!ball.isLegal || ball.extra.isBye) {
      bg = Colors.transparent;
      fg = Palette.gold;
      side = const BorderSide(color: Palette.gold);
    } else {
      bg = dark ? const Color(0xFF2A2A30) : const Color(0xFFEDE7E4);
      fg = scheme.onSurface;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion(context) ? 1 : 0.4, end: 1),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutBack,
      builder: (_, v, child) => Transform.scale(scale: v, child: child),
      child: Semantics(
        label: ball.spokenLabel,
        excludeSemantics: true,
        child: Container(
          // Sized to its label (an alignment here would stretch it).
          constraints: const BoxConstraints(minWidth: 34, minHeight: 30),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: ShapeDecoration(
            shape: chamfer(7, side),
            gradient: gradient,
            color: bg,
          ),
          child: Text(
            ball.label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: kDisplayFont,
              fontSize: 18,
              letterSpacing: .5,
              color: fg,
            ),
          ),
        ),
      ),
    );
  }
}

class _BowlerPicker extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  final ScoreController sync;
  const _BowlerPicker({
    required this.match,
    required this.innings,
    required this.sync,
  });

  @override
  Widget build(BuildContext context) {
    final figures = innings.bowlerFigures;
    final note = _lastOverNote(match, innings);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Container(
      // Sits on the dock's own background.
      color: Colors.transparent,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.sports_baseball, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    innings.needsBowlerMidOver
                        ? 'Who finishes the over?'
                        : 'Next bowler',
                    style: text.titleMedium,
                  ),
                ),
                // A wrong last ball can be fixed before choosing a bowler.
                TextButton.icon(
                  onPressed: () => _undo(context, sync, match),
                  icon: const Icon(Icons.undo, size: 18),
                  label: Text(_narrow(context) ? 'Undo' : 'Undo last ball'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.35,
              ),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final id in innings.bowlingPlayerIds.where(
                      innings.canBowl,
                    ))
                      Builder(
                        builder: (_) {
                          final f = figures[id];
                          final name = match.playerName(id);
                          return ActionChip(
                            avatar:
                                _bothAvatar(match, id) ??
                                CircleAvatar(
                                  backgroundColor: scheme.primaryContainer,
                                  child: Text(
                                    _initial(name),
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                            label: Text(
                              f == null
                                  ? name
                                  : '$name (${f.overs}-${f.runs}-${f.wickets})',
                            ),
                            onPressed: innings.bowlerBarredReason(id) != null
                                ? null
                                : () {
                                    Fx.select();
                                    sync.dispatch(MatchCommand.setBowler(id));
                                  },
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
            if (note != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  note,
                  style: text.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Why some bowlers are greyed out: "Ann bowled the last over", "Ann and
/// Dev bowled in the last over", "Kim retired hurt", and a word when a rule
/// had to give way because nobody else could bowl.
String? _lastOverNote(CricketMatch m, Innings inn) {
  final eligible = inn.eligibleBowlers;
  final parts = <String>[];
  final prev = inn.previousOverBowlerIds.where(inn.canBowl).toList();
  if (prev.isNotEmpty) {
    final names = prev.map(m.playerName).join(' and ');
    parts.add(
      prev.any(eligible.contains)
          ? '$names bowled in the last over, but nobody else can bowl, so '
                'they may'
          : prev.length == 1
          ? '$names bowled the last over'
          : '$names bowled in the last over',
    );
  }
  final hurt = inn.barredBowlerIds.where(inn.bowlingPlayerIds.contains);
  if (hurt.isNotEmpty) {
    final names = hurt.map(m.playerName).join(' and ');
    parts.add(
      hurt.any(eligible.contains)
          ? '$names retired hurt, but nobody else can bowl'
          : '$names retired hurt and can\'t bowl again',
    );
  }
  return parts.isEmpty ? null : parts.join('. ');
}

/// Replaces the bowler: mid-over, a retirement (injury, or a player on
/// both sides going in to bat), whose over someone else finishes; before a
/// ball of the over, simply a change of mind.
Future<void> _changeBowler(
  BuildContext context,
  ScoreController sync,
  CricketMatch match,
  Innings inn,
) async {
  final current = inn.bowlerId;
  if (current == null) return;
  final midOver = inn.overInProgress;
  final name = match.playerName(current);
  final note = _lastOverNote(match, inn);
  var injured = false;
  final id = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) {
        final text = Theme.of(ctx).textTheme;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + _bottomInset(ctx)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                midOver ? 'Retire or change bowler' : 'Change bowler',
                style: text.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                midOver
                    ? '$name can\'t finish the over (injured, or going in to '
                          'bat)? Pick who bowls the rest. $name keeps the '
                          'balls already bowled, and neither of them can bowl '
                          'the next over.'
                    : 'Picked the wrong bowler? Choose again.',
                style: text.bodyMedium,
              ),
              if (midOver)
                SwitchListTile(
                  key: const ValueKey('bowler-injured'),
                  contentPadding: EdgeInsets.zero,
                  value: injured,
                  onChanged: (v) => setSheet(() => injured = v),
                  title: Text('$name is injured'),
                  subtitle: const Text('Can\'t bowl again this innings'),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in inn.bowlingPlayerIds.where(inn.canBowl))
                    ChoiceChip(
                      avatar: _bothAvatar(match, p),
                      key: ValueKey('change-bowler-$p'),
                      label: Text(match.playerName(p)),
                      selected: p == current,
                      onSelected:
                          p == current || inn.bowlerBarredReason(p) != null
                          ? null
                          : (_) => Navigator.pop(ctx, p),
                    ),
                ],
              ),
              if (note != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(note, style: text.bodySmall),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Changed by mistake? Undo puts it back.',
                  style: text.bodySmall,
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
  if (id == null || !context.mounted) return;
  Fx.select();
  final ok = sync.dispatch(
    MatchCommand.setBowler(id, injured: midOver && injured),
  );
  if (ok && midOver) {
    sync.notice(
      '${match.playerName(id)} finishes the over for $name'
      '${injured ? ' ($name retired hurt)' : ''}',
    );
  }
}

// ---------------------------------------------------------------- pad

/// Swallows an accidental double tap on the pad, which would otherwise
/// record two balls.
DateTime _lastPadTap = DateTime(0);

/// How close two pad taps must be to count as one (zero in widget tests,
/// whose taps come milliseconds apart in real time).
@visibleForTesting
Duration padDebounce = const Duration(milliseconds: 300);

bool _debounced() {
  final now = DateTime.now();
  if (now.difference(_lastPadTap) < padDebounce) return true;
  _lastPadTap = now;
  return false;
}

class _ScoringPad extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  final ScoreController sync;
  const _ScoringPad({
    required this.match,
    required this.innings,
    required this.sync,
  });

  void _score(int runs, {bool declared = false}) {
    if (_debounced()) return;
    if (runs == 4 || runs == 6) {
      Fx.medium();
    } else {
      Fx.light();
    }
    sync.dispatch(MatchCommand.record(runs: runs, declared: declared));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    // Runs black, boundaries gold, Wicket red.
    final runFill = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: dark
          ? const [Color(0xFF34343B), Color(0xFF1C1C21)]
          : const [Color(0xFF2E2E33), Color(0xFF151518)],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                for (final r in [0, 1, 2, 3, 4, 6])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: PressScale(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            minimumSize: const Size(0, 58),
                            shape: chamferOutlined(10),
                            backgroundColor: Colors.transparent,
                            foregroundColor: (r == 4 || r == 6)
                                ? Colors.black
                                : Colors.white,
                            textStyle: const TextStyle(
                              fontFamily: kDisplayFont,
                              fontSize: 34,
                              letterSpacing: 1,
                            ),
                            backgroundBuilder: (_, _, child) => DecoratedBox(
                              decoration: ShapeDecoration(
                                shape: chamfer(10),
                                gradient: (r == 4 || r == 6)
                                    ? Palette.goldFill
                                    : runFill,
                              ),
                              child: child,
                            ),
                          ),
                          onPressed: () => _score(r),
                          child: Text('$r'),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Row(
              children: [
                _pad(
                  context,
                  '1 D',
                  () => _score(1, declared: true),
                  sub: 'no cross',
                  tooltip: 'Declared single: 1 run, batters do not cross',
                ),
                _pad(
                  context,
                  'Wide',
                  () => _wide(context),
                  onLongPress: () => _extras(context, ExtraType.wide),
                  sub:
                      (context.watch<ScoringPrefs?>() ?? ScoringPrefs.instance)
                          .askWideRuns
                      ? null
                      : 'hold: runs',
                  color: scheme.secondaryContainer,
                  fg: scheme.onSecondaryContainer,
                  outline: true,
                ),
                _pad(
                  context,
                  'No ball',
                  () => _extras(context, ExtraType.noBall),
                  color: scheme.secondaryContainer,
                  fg: scheme.onSecondaryContainer,
                  outline: true,
                ),
                _pad(
                  context,
                  'Byes',
                  () => _byes(context),
                  sub: 'B / LB',
                  color: scheme.secondaryContainer,
                  fg: scheme.onSecondaryContainer,
                  outline: true,
                ),
              ],
            ),
            Row(
              children: [
                _pad(
                  context,
                  'Wicket',
                  () => _wicket(context),
                  flex: 2,
                  icon: Icons.sports_cricket,
                  gradient: Palette.redGlow,
                  fg: Colors.white,
                  big: true,
                ),
                _pad(
                  context,
                  'Undo',
                  match.undoDescription == null
                      ? null
                      : () => _undo(context, sync, match),
                  icon: Icons.undo,
                ),
                // Strike changes by tapping the other batter, so this slot
                // retires a batter (hurt, or out of time at a set score).
                _pad(
                  context,
                  'Retire',
                  () => _retireBatter(context, sync, match, innings),
                  icon: Icons.personal_injury_outlined,
                  tooltip: 'Retire a batter (not out)',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _pad(
    BuildContext context,
    String label,
    VoidCallback? onTap, {
    VoidCallback? onLongPress,
    int flex = 1,
    IconData? icon,
    String? sub,
    String? tooltip,
    Color? color,
    Color? fg,
    Gradient? gradient,
    bool outline = false,
    bool big = false,
  }) {
    final style = FilledButton.styleFrom(
      backgroundColor: gradient != null ? Colors.transparent : color,
      foregroundColor: fg,
      minimumSize: const Size(0, 52),
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
      shape: chamferOutlined(10),
      side: outline
          ? BorderSide(color: Palette.gold.withValues(alpha: .5))
          : null,
      textStyle: big
          ? const TextStyle(
              fontFamily: kDisplayFont,
              fontSize: 26,
              letterSpacing: 2,
            )
          : null,
      backgroundBuilder: gradient == null
          ? null
          : (_, states, child) => DecoratedBox(
              decoration: ShapeDecoration(
                shape: chamfer(10),
                gradient: gradient,
              ),
              child: child,
            ),
    );
    // Scale labels down rather than wrapping them on narrow phones or with
    // large system text.
    Widget content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, maxLines: 1),
        if (sub != null)
          Text(
            sub,
            maxLines: 1,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w400),
          ),
      ],
    );
    if (icon != null) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [Icon(icon, size: 18), const SizedBox(width: 6), content],
      );
    }
    Widget button = FilledButton.tonal(
      style: style,
      onPressed: onTap,
      onLongPress: onTap == null ? null : onLongPress,
      child: FittedBox(fit: BoxFit.scaleDown, child: content),
    );
    button = PressScale(child: button);
    if (tooltip != null) button = Tooltip(message: tooltip, child: button);
    return Expanded(
      flex: flex,
      child: Padding(padding: const EdgeInsets.all(3), child: button),
    );
  }

  /// A wide: just its 1 run, unless Settings asks for more each time
  /// (long-press always asks).
  void _wide(BuildContext context) {
    if (ScoringPrefs.instance.askWideRuns) {
      _extras(context, ExtraType.wide);
      return;
    }
    if (_debounced()) return;
    Fx.light();
    sync.dispatch(MatchCommand.record(extra: ExtraType.wide));
  }

  Future<void> _extras(BuildContext context, ExtraType type) async {
    final isWide = type == ExtraType.wide;
    final options = isWide ? [0, 1, 2, 3, 4] : [0, 1, 2, 3, 4, 6];
    final runs = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) {
        final text = Theme.of(ctx).textTheme;
        return SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + _bottomInset(ctx)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(isWide ? 'Wide' : 'No ball', style: text.titleLarge),
              const SizedBox(height: 4),
              Text(
                isWide
                    ? 'One run is added automatically. How many more did the batters run?'
                    : 'One run is added automatically. How many runs came off the bat?',
                style: text.bodyMedium,
              ),
              const SizedBox(height: 16),
              _RunButtons(
                options: options,
                onPick: (r) => Navigator.pop(ctx, r),
              ),
            ],
          ),
        );
      },
    );
    if (runs == null) return;
    Fx.light();
    sync.dispatch(MatchCommand.record(runs: runs, extra: type));
  }

  Future<void> _byes(BuildContext context) async {
    final result = await showModalBottomSheet<(ExtraType, int)>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const _ByesSheet(),
    );
    if (result == null) return;
    Fx.light();
    sync.dispatch(MatchCommand.record(runs: result.$2, extra: result.$1));
  }

  Future<void> _wicket(BuildContext context) async {
    final result = await showModalBottomSheet<_WicketResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _WicketSheet(match: match, innings: innings),
    );
    if (result == null) return;
    Fx.heavy();
    sync.dispatch(
      MatchCommand.record(
        runs: result.runs,
        extra: result.extra,
        wicket: result.type,
        outBatterId: result.outBatterId,
        newBatterId: result.newBatterId,
        fielderId: result.fielderId,
      ),
    );
  }
}

/// A row of big run buttons for the extras sheets.
class _RunButtons extends StatelessWidget {
  final List<int> options;
  final ValueChanged<int> onPick;
  const _RunButtons({required this.options, required this.onPick});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final r in options)
          SizedBox(
            width: 60,
            height: 56,
            child: FilledButton.tonal(
              onPressed: () => onPick(r),
              child: Text('$r', style: const TextStyle(fontSize: 18)),
            ),
          ),
      ],
    );
  }
}

/// Byes / leg byes: a legal ball whose runs go to extras, not to the batter
/// or the bowler.
class _ByesSheet extends StatefulWidget {
  const _ByesSheet();

  @override
  State<_ByesSheet> createState() => _ByesSheetState();
}

class _ByesSheetState extends State<_ByesSheet> {
  ExtraType _type = ExtraType.bye;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + _bottomInset(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Byes', style: text.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Runs that did not come off the bat. They count as extras, not for the batter or against the bowler.',
            style: text.bodyMedium,
          ),
          const SizedBox(height: 12),
          SegmentedButton<ExtraType>(
            segments: const [
              ButtonSegment(
                value: ExtraType.bye,
                label: Text('Bye'),
                tooltip: 'Missed by batter and keeper',
              ),
              ButtonSegment(
                value: ExtraType.legBye,
                label: Text('Leg bye'),
                tooltip: 'Off the batter\'s body',
              ),
            ],
            selected: {_type},
            onSelectionChanged: (v) => setState(() => _type = v.first),
          ),
          const SizedBox(height: 16),
          Text('How many runs?', style: text.labelLarge),
          const SizedBox(height: 8),
          _RunButtons(
            options: const [1, 2, 3, 4, 5],
            onPick: (r) => Navigator.pop(context, (_type, r)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- wicket

class _WicketResult {
  final WicketType type;
  final int runs;
  final ExtraType extra;
  final String outBatterId;
  final String? newBatterId;
  final String? fielderId;
  _WicketResult(
    this.type,
    this.runs,
    this.extra,
    this.outBatterId,
    this.newBatterId,
    this.fielderId,
  );
}

class _WicketSheet extends StatefulWidget {
  final CricketMatch match;
  final Innings innings;
  const _WicketSheet({required this.match, required this.innings});

  @override
  State<_WicketSheet> createState() => _WicketSheetState();
}

class _WicketSheetState extends State<_WicketSheet> {
  /// How out; null until picked (no default, so a tap is never wasted on
  /// undoing a guess).
  WicketType? _type;
  ExtraType _extra = ExtraType.none;

  /// Run out only: who was out, and runs completed first.
  String? _runOutBatter;
  int? _runs;

  /// The new batter; only meaningful once [_newChosen] (null = nobody).
  String? _newBatter;
  bool _newChosen = false;

  /// The fielder (catcher, run-out fielder or keeper); optional.
  String? _catcher;

  bool get _lastWicket =>
      widget.innings.wickets + 1 >= widget.innings.maxWickets;

  void _pickType(WicketType t) {
    setState(() {
      // A fielder picked for another kind of dismissal no longer applies.
      if (t != _type) _catcher = null;
      _type = t;
      if (t != WicketType.runOut) {
        _runOutBatter = null;
        _runs = null;
      }
      if (!Innings.wicketAllowedOn(t, _extra)) _extra = ExtraType.none;
    });
  }

  Widget _chips(List<Widget> chips) =>
      Wrap(spacing: 8, runSpacing: 4, children: chips);

  static String _deliveryLabel(ExtraType e, bool runOut) => switch (e) {
    ExtraType.none => runOut ? 'Off the bat' : 'Legal ball',
    ExtraType.wide => 'Wide',
    ExtraType.noBall => 'No ball',
    ExtraType.bye => 'Byes',
    ExtraType.legBye => 'Leg byes',
  };

  @override
  Widget build(BuildContext context) {
    final inn = widget.innings;
    final m = widget.match;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final remaining = inn.availableBatters;
    final type = _type;
    final isRunOut = type == WicketType.runOut;
    final out = isRunOut ? _runOutBatter : inn.strikerId;
    // Only retired batters left: they may be unable to return, so the
    // partner may also bat on alone.
    final partner = inn.atCrease.where((id) => id != out).firstOrNull;
    final allowAlone = inn.yetToBat.isEmpty && remaining.isNotEmpty;
    final deliveries = type == null
        ? const <ExtraType>[]
        : [
            for (final e in const [
              ExtraType.none,
              ExtraType.wide,
              ExtraType.noBall,
              ExtraType.bye,
              ExtraType.legBye,
            ])
              if (Innings.wicketAllowedOn(type, e)) e,
          ];
    final needNew = !_lastWicket && remaining.isNotEmpty;
    if (needNew &&
        !_newChosen &&
        remaining.length == 1 &&
        !allowAlone &&
        remaining.single != inn.bowlerId) {
      // Only one batter can come in: nothing to choose (unless it's the
      // bowler, on both sides: then the scorer should see that).
      _newBatter = remaining.single;
      _newChosen = true;
    }
    if (inn.strikerId == null || (out != null && !inn.atCrease.contains(out))) {
      // The innings moved on underneath the sheet (e.g. on another phone).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.maybePop(context);
      });
      return const SizedBox.shrink();
    }

    final steps = <GuidedStep>[
      GuidedStep(
        id: 'how',
        title: 'How out',
        summary: type?.label,
        builder: (_) => _chips([
          for (final t in WicketType.values)
            ChoiceChip(
              key: ValueKey('how-${t.name}'),
              label: Text(t.label),
              selected: type == t,
              onSelected: (_) => _pickType(t),
            ),
        ]),
      ),
      if (isRunOut) ...[
        GuidedStep(
          id: 'who',
          title: 'Who was run out',
          summary: _runOutBatter == null ? null : m.playerName(_runOutBatter!),
          builder: (_) => _chips([
            for (final id in inn.atCrease)
              ChoiceChip(
                avatar: _bothAvatar(m, id),
                label: Text(
                  '${m.playerName(id)}${id == inn.strikerId ? ' (striker)' : ''}',
                ),
                selected: _runOutBatter == id,
                onSelected: (_) => setState(() => _runOutBatter = id),
              ),
          ]),
        ),
        GuidedStep(
          id: 'runs',
          title: 'Runs completed',
          summary: _runs == null ? null : '$_runs run${_runs == 1 ? '' : 's'}',
          builder: (_) => _chips([
            for (final r in [0, 1, 2, 3, 4, 5])
              ChoiceChip(
                key: ValueKey('ro-runs-$r'),
                label: Text('$r'),
                selected: _runs == r,
                onSelected: (_) => setState(() => _runs = r),
              ),
          ]),
        ),
      ],
      if (deliveries.length > 1)
        GuidedStep(
          id: 'delivery',
          title: isRunOut ? 'Runs were' : 'Delivery',
          // Usually a legal ball: answered already, tap to change.
          summary: _deliveryLabel(_extra, isRunOut),
          builder: (_) => _chips([
            for (final e in deliveries)
              ChoiceChip(
                label: Text(_deliveryLabel(e, isRunOut)),
                selected: _extra == e,
                onSelected: (_) => setState(() => _extra = e),
              ),
          ]),
        ),
      if (type != null && Ball.takesFielder(type))
        GuidedStep(
          // Per kind of dismissal, so a skipped catcher doesn't count as a
          // skipped run-out fielder.
          id: 'fielder-${type.name}',
          title: switch (type) {
            WicketType.runOut => 'Run out by',
            WicketType.stumped => 'Stumped by (keeper)',
            _ => 'Caught by',
          },
          optional: true,
          skippedSummary: 'Not recorded',
          summary: _catcher == null
              ? null
              : '${m.playerName(_catcher!)}${m.isCommon(_catcher!) ? ' ↔ both' : ''}',
          builder: (_) => _chips([
            for (final id in inn.fielders)
              // The bowler can't also be keeping wicket.
              if (type != WicketType.stumped || id != inn.bowlerId)
                ChoiceChip(
                  avatar: _bothAvatar(m, id),
                  key: ValueKey('fielder-$id'),
                  label: Text(
                    id == inn.bowlerId
                        ? '${m.playerName(id)} (bowler)'
                        : m.playerName(id),
                    overflow: TextOverflow.ellipsis,
                  ),
                  selected: _catcher == id,
                  onSelected: (on) => setState(() => _catcher = on ? id : null),
                ),
          ]),
        ),
      if (needNew)
        GuidedStep(
          id: 'new',
          title: 'New batter',
          summary: !_newChosen
              ? null
              : _newBatter == null
              ? 'Nobody'
              : '${m.playerName(_newBatter!)}${m.isCommon(_newBatter!) ? ' ↔ both' : ''}',
          builder: (_) => _chips([
            for (final id in remaining)
              ChoiceChip(
                avatar: _bothAvatar(m, id),
                key: ValueKey('new-$id'),
                label: Text(
                  '${m.playerName(id)}${inn.retiredBatters.contains(id) ? ' (retired, returning)' : ''}${id == inn.bowlerId ? ' (bowling now)' : ''}',
                ),
                selected: _newChosen && _newBatter == id,
                onSelected: (_) => setState(() {
                  _newBatter = id;
                  _newChosen = true;
                }),
              ),
            if (allowAlone)
              ChoiceChip(
                label: Text(
                  partner == null
                      ? 'Nobody — the innings ends'
                      : 'Nobody — ${m.playerName(partner)} bats alone',
                ),
                selected: _newChosen && _newBatter == null,
                onSelected: (_) => setState(() {
                  _newBatter = null;
                  _newChosen = true;
                }),
              ),
          ]),
        ),
    ];
    final ready = type != null && out != null && GuidedSteps.complete(steps);

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + _bottomInset(context)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.sports_cricket, color: scheme.error),
              const SizedBox(width: 8),
              Text('Wicket', style: text.titleLarge),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${m.playerName(inn.strikerId ?? '')} on strike',
                  style: text.bodySmall,
                  textAlign: TextAlign.end,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Flexible(
            child: SingleChildScrollView(child: GuidedSteps(steps: steps)),
          ),
          if (!needNew && type != null && out != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Icon(
                    _lastWicket
                        ? Icons.warning_amber_rounded
                        : Icons.info_outline,
                    size: 18,
                    color: _lastWicket ? scheme.error : scheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _lastWicket
                          ? 'Last wicket — innings will end.'
                          : partner == null
                          ? 'The innings will end.'
                          : '${m.playerName(partner)} will bat alone.',
                      style: TextStyle(
                        color: _lastWicket ? scheme.error : scheme.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                key: const ValueKey('wicket-confirm'),
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: !ready
                    ? null
                    : () => Navigator.pop(
                        context,
                        _WicketResult(
                          type,
                          _runs ?? 0,
                          _extra,
                          out,
                          needNew ? _newBatter : null,
                          Ball.takesFielder(type) ? _catcher : null,
                        ),
                      ),
                icon: const Icon(Icons.check),
                label: const Text('Confirm'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- breaks

class _InningsSummaryCard extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  const _InningsSummaryCard({required this.match, required this.innings});

  @override
  Widget build(BuildContext context) {
    final inn = innings;
    final text = Theme.of(context).textTheme;
    final top = inn.topScorer;
    final bowl = inn.topBowler;
    final bits = <String>[
      '${inn.oversText} ov',
      if (top != null)
        '${match.playerName(top.playerId)} ${top.runs} (${top.balls})',
      if (bowl != null && bowl.wickets > 0)
        '${match.playerName(bowl.playerId)} ${bowl.wickets}-${bowl.runs}',
    ];
    return Card(
      child: ListTile(
        title: Text(inningsTitle(match, inn), style: text.titleMedium),
        subtitle: Text(bits.join(' · ')),
        trailing: Text(
          '${inn.totalRuns}/${inn.wickets}',
          style: text.headlineMedium,
        ),
      ),
    );
  }
}

/// A gold trophy that pops in with a glow when the match ends.
class _Trophy extends StatelessWidget {
  const _Trophy();

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 700),
      curve: Curves.elasticOut,
      builder: (_, v, child) =>
          Transform.scale(scale: .4 + .6 * v, child: child),
      child: Center(
        child: Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: [
                Palette.gold.withValues(alpha: .45),
                Palette.gold.withValues(alpha: 0),
              ],
            ),
          ),
          child: ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) => Palette.goldFill.createShader(r),
            child: const Icon(Icons.emoji_events, size: 84),
          ),
        ),
      ),
    );
  }
}

/// Reopens a manually closed innings, or undoes the last delivery of one
/// that ended naturally.
Widget _undoOrReopen(
  BuildContext context,
  CricketMatch match,
  Innings inn,
  ScoreController sync,
) {
  final manual = inn.closed;
  return TextButton.icon(
    icon: Icon(manual ? Icons.lock_open : Icons.undo),
    label: Text(manual ? 'Reopen innings' : 'Undo last ball'),
    onPressed: !sync.isScorer
        ? null
        : manual
        ? () => sync.dispatch(MatchCommand.setClosed(false))
        : () => _undo(context, sync, match),
  );
}

class _InningsBreakPanel extends StatelessWidget {
  final CricketMatch match;
  const _InningsBreakPanel({required this.match});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<ScoreController>();
    final inn = match.innings.last;
    final next = match.otherTeam(inn.battingTeamId);
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              24,
              24,
              24,
              24 + (sync.isScorer ? _bottomInset(context) : 0),
            ),
            children: [
              const Entrance(child: Center(child: SlashMark(height: 30))),
              const SizedBox(height: 12),
              Entrance(
                index: 1,
                child: Text(
                  'Innings over',
                  textAlign: TextAlign.center,
                  style: text.displaySmall,
                ),
              ),
              const SizedBox(height: 16),
              Entrance(
                index: 2,
                child: _InningsSummaryCard(match: match, innings: inn),
              ),
              const SizedBox(height: 8),
              Entrance(
                index: 3,
                child: HeroPanel(
                  child: Row(
                    children: [
                      const Icon(Icons.flag, color: Palette.gold, size: 30),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${match.teamName(next)} need ${inn.totalRuns + 1} to win',
                              style: text.titleLarge?.copyWith(
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              inn.isSuperOver
                                  ? 'in the super over (1 over, 2 wickets)'
                                  : 'in ${match.overs} overs',
                              style: text.bodyMedium?.copyWith(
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
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: sync.isScorer
                    ? () => sync.dispatch(MatchCommand.startNextInnings())
                    : null,
                icon: const Icon(Icons.play_arrow),
                label: Text(
                  inn.isSuperOver
                      ? 'Start super over chase'
                      : 'Start 2nd innings',
                ),
              ),
              const SizedBox(height: 8),
              _undoOrReopen(context, match, inn, sync),
            ],
          ),
        ),
        if (!sync.isScorer) _ViewOnlyBar(sync: sync),
      ],
    );
  }
}

class _MatchOverPanel extends StatelessWidget {
  final CricketMatch match;
  const _MatchOverPanel({required this.match});

  @override
  Widget build(BuildContext context) {
    final sync = context.watch<ScoreController>();
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              24,
              24,
              24,
              24 + (sync.isScorer ? _bottomInset(context) : 0),
            ),
            children: [
              const _Trophy(),
              const SizedBox(height: 8),
              Entrance(
                index: 1,
                child: Text(
                  'Match over',
                  textAlign: TextAlign.center,
                  style: text.displaySmall,
                ),
              ),
              const SizedBox(height: 10),
              Entrance(
                index: 2,
                child: HeroPanel(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                  child: GoldFoilText(
                    match.result ?? '',
                    onDark: true,
                    textAlign: TextAlign.center,
                    style: text.headlineSmall,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              for (final (i, inn) in match.innings.indexed)
                Entrance(
                  index: 3 + i,
                  child: _InningsSummaryCard(match: match, innings: inn),
                ),
              const SizedBox(height: 24),
              if (match.canStartSuperOver) ...[
                FilledButton.tonalIcon(
                  onPressed: sync.isScorer
                      ? () async {
                          final bt = await _pickBattingSide(
                            context,
                            match,
                            title: match.superOverRounds == 0
                                ? 'Super over: who bats first?'
                                : 'Super over ${match.superOverRounds + 1}: who bats first?',
                            usual: match.superOverDefaultBattingId,
                          );
                          if (bt == null || !context.mounted) return;
                          if (!identical(
                                context.read<AppState>().currentMatch,
                                match,
                              ) ||
                              !match.canStartSuperOver) {
                            return;
                          }
                          sync.dispatch(
                            MatchCommand.startSuperOver(battingFirstId: bt),
                          );
                        }
                      : null,
                  icon: const Icon(Icons.bolt),
                  label: Text(
                    match.superOverRounds == 0
                        ? 'Play super over'
                        : 'Play another super over',
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6, bottom: 12),
                  child: Text(
                    'One over and two wickets each. You choose who bats first. '
                    'Super over figures do not count in career stats.',
                    textAlign: TextAlign.center,
                    style: text.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              FilledButton.icon(
                key: const ValueKey('save-match'),
                onPressed: !sync.isScorer
                    ? null
                    : () async {
                        final m = match;
                        if (!await _confirmTie(context, m)) return;
                        if (!context.mounted) return;
                        // Only leave if the save went through.
                        if (!sync.dispatch(MatchCommand.finish())) return;
                        if (!context.mounted) return;
                        Navigator.pushAndRemoveUntil(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ScorecardScreen(match: m),
                          ),
                          (route) => route.isFirst,
                        );
                      },
                icon: const Icon(Icons.save),
                label: const Text('Save match & update stats'),
              ),
              const SizedBox(height: 8),
              // A club viewer handed this match can't start the next one.
              if (!context.read<AppState>().readOnly)
                _RematchButton(match: match, sync: sync),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                // Sharing opens other apps: not from the lock screen.
                onPressed: ScreenMode.instance.locked
                    ? null
                    : () => showShareScorecardSheet(context, match),
                icon: const Icon(Icons.share),
                label: const Text('Share scorecard'),
              ),
              const SizedBox(height: 8),
              _undoOrReopen(context, match, match.innings.last, sync),
            ],
          ),
        ),
        if (!sync.isScorer) _ViewOnlyBar(sync: sync),
      ],
    );
  }
}

/// Before saving a tied match without a super over, checks that is meant.
Future<bool> _confirmTie(BuildContext context, CricketMatch m) async {
  if (!m.canStartSuperOver) return true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Save as a tie?'),
      content: const Text(
        'The match will be saved as tied, without a super over. This cannot be undone.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Save as tie'),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Asks which side bats first; [usual] is marked and listed first.
Future<String?> _pickBattingSide(
  BuildContext context,
  CricketMatch m, {
  required String title,
  String? usual,
}) {
  final ids = [m.teamAId, m.teamBId];
  if (usual == m.teamBId) ids.setAll(0, [m.teamBId, m.teamAId]);
  return showDialog<String>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text(title),
      children: [
        for (final id in ids)
          SimpleDialogOption(
            key: ValueKey('bat-first-$id'),
            onPressed: () => Navigator.pop(ctx, id),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            child: Row(
              children: [
                const Icon(Icons.sports_cricket, size: 20),
                const SizedBox(width: 12),
                Expanded(child: Text(m.teamName(id))),
                if (id == usual)
                  Text(
                    'Usual',
                    style: Theme.of(ctx).textTheme.labelMedium
                        ?.copyWith(color: Theme.of(ctx).colorScheme.primary),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// "Save & play again": saves this match and starts the next one straight
/// away with the same sides and format, the winner batting first (asks
/// when there is no winner).
class _RematchButton extends StatelessWidget {
  final CricketMatch match;
  final ScoreController sync;
  const _RematchButton({required this.match, required this.sync});

  Future<void> _go(BuildContext context) async {
    final m = match;
    if (!await _confirmTie(context, m)) return;
    if (!context.mounted) return;
    final choice = await showRematchSheet(context, m);
    if (choice == null || !context.mounted) return;
    // The match may have changed while the sheet was open.
    if (!identical(context.read<AppState>().currentMatch, m) || !m.isComplete) {
      return;
    }
    // A refusal shows through the screen's error toaster.
    if (sync.dispatch(
      MatchCommand.rematch(
        battingFirstId: choice.battingFirstId,
        overs: choice.overs,
        target: choice.target,
      ),
    )) {
      final bt = choice.battingFirstId;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              'Saved. ${m.teamName(bt)} ${m.type == MatchType.chaseTarget ? 'chase' : 'bat'} first · ${choice.overs} overs',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = match;
    final bt = m.rematchBattingFirstId;
    final verb = m.type == MatchType.chaseTarget ? 'chase' : 'bat first';
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.tonalIcon(
          key: const ValueKey('rematch'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: sync.isScorer ? () => _go(context) : null,
          icon: const Icon(Icons.replay),
          label: const Text('Save & play again'),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Text(
            bt == null
                ? 'Same teams. Choose the overs and who $verb.'
                : 'Same teams. Choose the overs; ${m.teamName(bt)} $verb.',
            textAlign: TextAlign.center,
            style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// Shown for a moment when this phone stops being the scorer: moves on to
/// the live match centre for that match.
class _FollowAfterHandover extends StatefulWidget {
  final CricketMatch match;
  const _FollowAfterHandover({required this.match});

  @override
  State<_FollowAfterHandover> createState() => _FollowAfterHandoverState();
}

class _FollowAfterHandoverState extends State<_FollowAfterHandover> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => ScorecardScreen(match: widget.match, initialTab: 0),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scoring')),
    body: const Center(child: Text('Someone else is scoring now')),
  );
}

/// Turns on scoring mode (over the lock screen, screen kept on) while the
/// scoring screen is open, if Settings allows, and rebuilds when the phone
/// is locked or unlocked.
class _ScoringMode extends StatefulWidget {
  final Widget Function(BuildContext context, bool locked) builder;

  /// Only for the person scoring (a club viewer following along doesn't
  /// need the screen kept on or shown over the lock screen).
  final bool enabled;
  const _ScoringMode({required this.builder, this.enabled = true});

  @override
  State<_ScoringMode> createState() => _ScoringModeState();
}

class _ScoringModeState extends State<_ScoringMode> {
  final _prefs = ScoringPrefs.instance;
  final _screen = ScreenMode.instance;
  bool _claimed = false;

  void _sync() {
    final want = _prefs.scoreOverLock && widget.enabled;
    if (want && !_claimed) {
      _claimed = true;
      _screen.claim();
    } else if (!want && _claimed) {
      _claimed = false;
      _screen.release();
    }
  }

  @override
  void initState() {
    super.initState();
    _prefs.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(_ScoringMode old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled) _sync();
  }

  @override
  void dispose() {
    _prefs.removeListener(_sync);
    if (_claimed) _screen.release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _screen,
    builder: (context, _) => widget.builder(context, _screen.locked),
  );
}

/// The gold ↔ disc on a player chip for someone playing for both sides.
Widget? _bothAvatar(CricketMatch m, String id) =>
    m.isCommon(id) ? const CommonBadge(size: 11, compact: true) : null;
