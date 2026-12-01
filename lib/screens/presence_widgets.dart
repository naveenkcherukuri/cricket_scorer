import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../cloud/cloud_service.dart';
import '../cloud/presence.dart';
import '../models/match.dart';
import '../services/app_state.dart';
import '../theme.dart';
import '../ui/kit.dart';

/// Marks [matchId] as open on this phone (scoring or watching) while this
/// widget is on screen, so other members see it. Does nothing outside a
/// club.
class PresenceClaim extends StatefulWidget {
  final String matchId;
  final bool scoring;

  /// Claim only while true (e.g. while the match is live); toggling it
  /// keeps the widget tree, so screens below keep their state.
  final bool active;
  final Widget child;
  const PresenceClaim({
    super.key,
    required this.matchId,
    required this.scoring,
    this.active = true,
    required this.child,
  });

  @override
  State<PresenceClaim> createState() => _PresenceClaimState();
}

class _PresenceClaimState extends State<PresenceClaim> {
  late final CloudService _cloud = context.read<CloudService>();
  Object? _token;

  void _sync() {
    if (widget.active && _token == null) {
      _token = _cloud.claimPresence(widget.matchId, scoring: widget.scoring);
    } else if (widget.active) {
      _cloud.updatePresence(_token!, widget.matchId, scoring: widget.scoring);
    } else if (_token != null) {
      _cloud.releasePresence(_token!);
      _token = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(PresenceClaim old) {
    super.didUpdateWidget(old);
    if (old.matchId != widget.matchId ||
        old.scoring != widget.scoring ||
        old.active != widget.active) {
      _sync();
    }
  }

  @override
  void dispose() {
    if (_token != null) _cloud.releasePresence(_token!);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// "● Naveen scoring · 👁 3 watching" for a club match; tap for names.
/// Hidden outside a club.
class PresenceBadge extends StatelessWidget {
  final String matchId;

  /// Draw for a dark hero background (white text) rather than the page.
  final bool onDark;
  const PresenceBadge({super.key, required this.matchId, this.onDark = false});

  @override
  Widget build(BuildContext context) {
    final cloud = context.watch<CloudService>();
    if (cloud.activeClub == null) return const SizedBox.shrink();
    final p = cloud.presenceFor(matchId);
    final me = cloud.user?.uid;
    final text = Theme.of(context).textTheme;
    final fg = onDark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final muted = onDark
        ? Colors.white70
        : Theme.of(context).colorScheme.onSurfaceVariant;

    // Who is editing: someone scoring right now, else the match's scorer.
    final live = p.scorers.where((e) => e.uid != me).firstOrNull;
    final scoringHere = p.scorers.any((e) => e.uid == me);
    final String who;
    if (scoringHere) {
      who = 'You are scoring';
    } else if (live != null) {
      who = '${live.name} scoring';
    } else {
      final name = cloud.scorerName(matchId);
      who = name == null ? 'Scorer away' : '$name (away)';
    }
    final watching = p.viewers.where((e) => e.uid != me).length;

    return Semantics(
      button: true,
      label: '$who. $watching watching',
      excludeSemantics: true,
      child: Pressable(
        onTap: () => _showWho(context, p, me),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
          decoration: ShapeDecoration(
            shape: chamfer(7),
            color: (onDark ? Colors.white : Palette.gold).withValues(
              alpha: .12,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (scoringHere || live != null)
                const LiveDot(size: 7)
              else
                Icon(Icons.pause_circle_outline, size: 14, color: muted),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  who,
                  style: text.labelMedium?.copyWith(color: fg),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 10),
              Icon(Icons.visibility_outlined, size: 15, color: muted),
              const SizedBox(width: 4),
              // The count ticks over smoothly as people come and go.
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (c, a) =>
                    ScaleTransition(scale: a, child: c),
                child: Text(
                  '$watching',
                  key: ValueKey(watching),
                  style: text.labelMedium?.copyWith(color: fg),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showWho(BuildContext context, MatchPresence p, String? me) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (ctx) {
        final text = Theme.of(ctx).textTheme;
        String name(PresenceEntry e) =>
            e.uid == me ? '${e.name} (you)' : e.name;
        return SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              const SectionHeader(
                'Scoring',
                padding: EdgeInsets.only(bottom: 6),
              ),
              if (p.scorers.isEmpty)
                Text('Nobody is scoring right now', style: text.bodyMedium)
              else
                for (final e in p.scorers)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: PlayerBadge(e.name, size: 36),
                    title: Text(name(e)),
                    trailing: const LiveDot(size: 7),
                  ),
              SectionHeader('Watching (${p.viewers.length})'),
              if (p.viewers.isEmpty)
                Text('Nobody else is watching', style: text.bodyMedium)
              else
                for (final e in p.viewers)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: PlayerBadge(e.name, size: 36),
                    title: Text(name(e)),
                  ),
            ],
          ),
        );
      },
    );
  }
}

/// Who scores a club match, for anyone not scoring it: "Ask to score",
/// then "Waiting… · Cancel", "Take over now" once the scorer has been away a
/// while, or "Take back scoring" for whoever started it and the club owner.
/// [onOpenScoring] is offered once the match is yours.
class ScoringHandoverControls extends StatefulWidget {
  final CricketMatch match;
  final VoidCallback? onOpenScoring;
  const ScoringHandoverControls({
    super.key,
    required this.match,
    this.onOpenScoring,
  });

  @override
  State<ScoringHandoverControls> createState() =>
      _ScoringHandoverControlsState();
}

class _ScoringHandoverControlsState extends State<ScoringHandoverControls> {
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// While waiting, re-check every few seconds (the "take over now" button
  /// depends on time passing and the scorer's presence).
  void _ticking(bool on) {
    if (on && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted) setState(() {});
      });
    } else if (!on && _tick != null) {
      _tick!.cancel();
      _tick = null;
    }
  }

  Future<bool> _confirm(String title, String body, String yes) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ==
      true;

  @override
  Widget build(BuildContext context) {
    final cloud = context.watch<CloudService>();
    final state = context.watch<AppState>();
    final m = widget.match;
    if (cloud.activeClub == null || m.isComplete) {
      _ticking(false);
      return const SizedBox.shrink();
    }
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final scorer = cloud.scorerName(m.id) ?? 'the scorer';
    final busy = cloud.busy;

    if (cloud.isMyMatch(m.id)) {
      _ticking(false);
      if (widget.onOpenScoring == null || state.currentMatch?.id != m.id) {
        return const SizedBox.shrink();
      }
      return FilledButton.icon(
        key: const ValueKey('open-scoring'),
        onPressed: widget.onOpenScoring,
        icon: const Icon(Icons.sports_cricket),
        label: const Text('You\'re scoring · open'),
      );
    }

    final ask = cloud.myAsk(m.id);
    _ticking(ask != null);
    final children = <Widget>[];
    if (cloud.canTakeBack(m)) {
      children.add(
        FilledButton.tonalIcon(
          key: const ValueKey('take-back'),
          onPressed: busy
              ? null
              : () async {
                  if (await _confirm(
                    'Take back scoring?',
                    'You started this match${cloud.isOwner ? ' or own the club' : ''}, '
                        'so you can score it again without asking. $scorer '
                        'will follow as a viewer. Balls on their phone that '
                        'haven\'t synced yet will be lost.',
                    'Take back',
                  )) {
                    await cloud.takeBack(m);
                  }
                },
          icon: const Icon(Icons.replay),
          label: const Text('Take back scoring'),
        ),
      );
    }
    if (ask == null) {
      if (!cloud.canTakeBack(m)) {
        children.add(
          OutlinedButton.icon(
            key: const ValueKey('ask-to-score'),
            onPressed: busy || state.currentMatch != null
                ? null
                : () => cloud.askToScore(m),
            icon: const Icon(Icons.front_hand_outlined),
            label: const Text('Ask to score'),
          ),
        );
      }
    } else if (cloud.canTakeOverNow(m.id)) {
      children.addAll([
        FilledButton.icon(
          key: const ValueKey('take-over-now'),
          onPressed: busy ? null : () => cloud.takeOverAway(m),
          icon: const Icon(Icons.sports_cricket),
          label: const Text('Take over now'),
        ),
        TextButton(
          onPressed: busy ? null : cloud.cancelAsk,
          child: const Text('Cancel'),
        ),
      ]);
    } else {
      children.add(
        TextButton(
          key: const ValueKey('cancel-ask'),
          onPressed: busy ? null : cloud.cancelAsk,
          child: const Text('Cancel request'),
        ),
      );
    }

    String? note;
    if (ask != null && !cloud.canTakeOverNow(m.id)) {
      note = cloud.scorerAway(m.id)
          ? '$scorer seems to be away. If they stay away you can take over '
                'about a minute after asking.'
          : 'Asked $scorer to hand over scoring. Waiting…';
    } else if (ask != null) {
      note = '$scorer has been away for a while. You can take over.';
    } else if (state.currentMatch != null && !cloud.canTakeBack(m)) {
      note = 'You\'re scoring another match.';
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(note, style: text.bodySmall?.copyWith(color: muted)),
          ),
        Wrap(spacing: 8, runSpacing: 4, children: children),
      ],
    );
  }
}

/// For the scorer: people asking to score this match, with Decline and
/// Hand over.
class HandoverRequestsBanner extends StatelessWidget {
  final String matchId;
  const HandoverRequestsBanner({super.key, required this.matchId});

  @override
  Widget build(BuildContext context) {
    final cloud = context.watch<CloudService>();
    if (cloud.activeClub == null) return const SizedBox.shrink();
    final asks = cloud.requestsFor(matchId);
    if (asks.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (final r in asks)
          Card(
            key: ValueKey('handover-${r.uid}'),
            color: scheme.tertiaryContainer,
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              child: Row(
                children: [
                  const Icon(Icons.front_hand_outlined, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${r.label} wants to score',
                      style: TextStyle(color: scheme.onTertiaryContainer),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: cloud.busy ? null : () => cloud.declineAsk(r),
                    child: const Text('Decline'),
                  ),
                  FilledButton(
                    key: ValueKey('hand-over-${r.uid}'),
                    onPressed: cloud.busy
                        ? null
                        : () async {
                            final ok = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text('Hand scoring to ${r.label}?'),
                                content: const Text(
                                  'They score from now on and you follow as a '
                                  'viewer. Whoever started the match can take '
                                  'it back at any time.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: const Text('Hand over'),
                                  ),
                                ],
                              ),
                            );
                            if (ok == true) await cloud.handOver(r);
                          },
                    child: const Text('Hand over'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
