import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:share_plus/share_plus.dart';

import '../models/match.dart';
import '../services/match_stats.dart';
import '../services/scorecard_text.dart';
import '../theme.dart';
import '../ui/arena.dart';
import '../ui/kit.dart';

/// Preview of the scorecard image with "Share image" and "Share as text".
Future<void> showShareScorecardSheet(BuildContext context, CricketMatch m) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _ShareSheet(match: m),
    );

/// Captures the [RepaintBoundary] under [key] as a PNG and opens the share
/// sheet with it. Cards are 360 logical pixels wide; × 3 gives a crisp
/// 1080 px image. Failures show a snackbar.
Future<void> shareCardImage(
  BuildContext context,
  GlobalKey key, {
  required String name,
  required String subject,
  required String text,
}) async {
  try {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile.fromData(
            bytes!.buffer.asUint8List(),
            name: name,
            mimeType: 'image/png',
          ),
        ],
        fileNameOverrides: [name],
        subject: subject,
        text: text,
      ),
    );
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not share: $e')));
    }
  }
}

/// The "SCORED WITH CRICKET SCORER" line at the foot of a share card.
class CardFooter extends StatelessWidget {
  const CardFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Colors.white.withValues(alpha: .7);
    return Row(
      children: [
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              children: [
                Text(
                  'SCORED WITH ',
                  style: text.labelMedium?.copyWith(color: muted),
                ),
                Text(
                  'CRICKET SCORER',
                  style: text.titleSmall?.copyWith(
                    fontFamily: kDisplayFont,
                    fontSize: 16,
                    letterSpacing: 1.2,
                    color: Palette.gold,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        const SlashMark(height: 12),
      ],
    );
  }
}

class _ShareSheet extends StatefulWidget {
  final CricketMatch match;
  const _ShareSheet({required this.match});

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  final _card = GlobalKey();
  bool _busy = false;

  String get _subject =>
      '${widget.match.teamName(widget.match.teamAId)} vs ${widget.match.teamName(widget.match.teamBId)}';

  Future<void> _shareImage() async {
    setState(() => _busy = true);
    await shareCardImage(
      context,
      _card,
      name: 'scorecard_${widget.match.id}.png',
      subject: _subject,
      text: liveStatus(widget.match) ?? _subject,
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _shareText() => SharePlus.instance.share(
    ShareParams(text: scorecardText(widget.match), subject: _subject),
  );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.6;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader(
            'Share scorecard',
            padding: EdgeInsets.only(bottom: 12),
          ),
          // The whole card, scaled to fit; captured at full size.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: FittedBox(
              child: RepaintBoundary(
                key: _card,
                child: ScorecardCard(match: widget.match),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
            onPressed: _busy ? null : _shareImage,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.image_outlined),
            label: const Text('Share image'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _shareText,
            icon: const Icon(Icons.notes),
            label: const Text('Share as text'),
          ),
        ],
      ),
    );
  }
}

/// The match as a red/black/gold card, 360 logical pixels wide, always in
/// the dark "floodlit" look whatever the app theme.
class ScorecardCard extends StatelessWidget {
  final CricketMatch match;
  const ScorecardCard({super.key, required this.match});

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  Widget build(BuildContext context) {
    final m = match;
    final d = m.createdAt;
    final status = liveStatus(m);
    return Theme(
      data: buildTheme(Brightness.dark),
      child: Builder(
        builder: (context) {
          final text = Theme.of(context).textTheme;
          const white = Colors.white;
          final muted = Colors.white.withValues(alpha: .7);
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
                          m.isComplete ? 'MATCH RESULT' : 'LIVE SCORE',
                          style: text.labelLarge?.copyWith(
                            color: Palette.gold,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${d.day} ${_months[d.month - 1]} ${d.year}',
                          style: text.labelMedium?.copyWith(color: muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '${m.teamName(m.teamAId)} vs ${m.teamName(m.teamBId)}',
                      style: text.headlineMedium?.copyWith(color: white),
                    ),
                    if (status != null) ...[
                      const SizedBox(height: 6),
                      GoldFoilText(
                        status,
                        shimmer: false,
                        onDark: true,
                        style: text.titleLarge,
                      ),
                    ],
                    const SizedBox(height: 14),
                    for (final inn in m.innings.where(
                      (i) => i.hasStarted || i.balls.isNotEmpty,
                    ))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _InningsBlock(match: m, innings: inn),
                      ),
                    for (final note in [?m.tossText, ?m.commonPlayerText])
                      Text(note, style: text.bodySmall?.copyWith(color: muted)),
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

/// One innings: team and score, then the top batters and bowlers.
class _InningsBlock extends StatelessWidget {
  final CricketMatch match;
  final Innings innings;
  const _InningsBlock({required this.match, required this.innings});

  @override
  Widget build(BuildContext context) {
    final m = match;
    final inn = innings;
    final text = Theme.of(context).textTheme;
    const white = Colors.white;
    final muted = Colors.white.withValues(alpha: .72);
    final bat =
        inn.batterFigures.values
            .where((f) => f.balls > 0 || f.runs > 0)
            .toList()
          ..sort(
            (a, b) => b.runs != a.runs
                ? b.runs.compareTo(a.runs)
                : a.balls.compareTo(b.balls),
          );
    final bowl = inn.bowlerFigures.values.where((f) => f.balls > 0).toList()
      ..sort(
        (a, b) => b.wickets != a.wickets
            ? b.wickets.compareTo(a.wickets)
            : a.runs.compareTo(b.runs),
      );
    final winner = m.winnerTeamId == inn.battingTeamId && !inn.isSuperOver;

    Widget line(String id, String value, {bool gold = false}) => Padding(
      padding: const EdgeInsets.only(top: 3),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Align(
              alignment: Alignment.centerLeft,
              child: PlayerNameText(
                m.playerName(id),
                common: m.isCommon(id),
                badgeSize: 7,
                style: text.bodySmall?.copyWith(color: white),
              ),
            ),
          ),
          // Figures shrink rather than push past the card's edge.
          Flexible(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: text.titleSmall?.copyWith(
                  fontFamily: kDisplayFont,
                  fontSize: 17,
                  letterSpacing: .5,
                  color: gold ? Palette.gold : white,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return HeroPanel(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (winner)
                const Padding(
                  padding: EdgeInsets.only(right: 6, bottom: 4),
                  child: Icon(
                    Icons.emoji_events,
                    color: Palette.gold,
                    size: 18,
                  ),
                ),
              Expanded(
                child: Text(
                  inningsTitle(m, inn),
                  style: text.titleMedium?.copyWith(color: white),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${inn.totalRuns}/${inn.wickets}',
                style: text.headlineMedium?.copyWith(color: white),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 6, bottom: 4),
                child: Text(
                  '(${inn.oversText})',
                  style: text.labelMedium?.copyWith(color: muted),
                ),
              ),
            ],
          ),
          if (bat.isNotEmpty || bowl.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'BATTING',
                        style: text.labelSmall?.copyWith(color: muted),
                      ),
                      for (final f in bat.take(3))
                        line(
                          f.playerId,
                          '${f.runs}${f.isOut ? '' : '*'} (${f.balls})',
                          gold: f.runs >= 50,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'BOWLING',
                        style: text.labelSmall?.copyWith(color: muted),
                      ),
                      for (final f in bowl.take(3))
                        line(
                          f.playerId,
                          '${f.wickets}-${f.runs} (${f.overs})',
                          gold: f.wickets >= 3,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
