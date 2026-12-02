import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../services/awards.dart';
import '../theme.dart';
import '../ui/arena.dart';
import '../ui/kit.dart';
import 'scorecard_card.dart';

/// Preview of a day's summary image with "Share image" and "Share as text".
Future<void> showShareDaySheet(BuildContext context, DaySummary day) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _ShareDaySheet(day: day),
    );

class _ShareDaySheet extends StatefulWidget {
  final DaySummary day;
  const _ShareDaySheet({required this.day});

  @override
  State<_ShareDaySheet> createState() => _ShareDaySheetState();
}

class _ShareDaySheetState extends State<_ShareDaySheet> {
  final _card = GlobalKey();
  bool _busy = false;

  String get _subject => 'Match day · ${fullDate(widget.day.day)}';

  Future<void> _shareImage() async {
    setState(() => _busy = true);
    final d = widget.day.day;
    await shareCardImage(
      context,
      _card,
      name:
          'matchday_${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}.png',
      subject: _subject,
      text: _subject,
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _shareText() => SharePlus.instance.share(
    ShareParams(text: dayText(widget.day), subject: _subject),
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
            'Share match day',
            padding: EdgeInsets.only(bottom: 12),
          ),
          // The whole card, scaled to fit; captured at full size.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: FittedBox(
              child: RepaintBoundary(
                key: _card,
                child: DayCard(day: widget.day),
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

/// A match day as a red/black/gold card, 360 logical pixels wide, in the
/// same floodlit look as the scorecard image: totals, player of the day,
/// best batting and bowling, results and the top of the impact ranking.
class DayCard extends StatelessWidget {
  final DaySummary day;
  const DayCard({super.key, required this.day});

  /// Results listed on the card; the rest are counted.
  static const maxResults = 6;

  @override
  Widget build(BuildContext context) {
    final d = day;
    final n = d.matches.length;
    final potd = d.playerOfTheDay;
    final bat = d.topScorer, bowl = d.topWicketTaker;
    // Oldest first reads as the day unfolded.
    final results = d.matches.reversed.toList();
    return Theme(
      data: buildTheme(Brightness.dark),
      child: Builder(
        builder: (context) {
          final text = Theme.of(context).textTheme;
          const white = Colors.white;
          final muted = Colors.white.withValues(alpha: .7);
          Widget label(String s) => Text(
            s,
            style: text.labelSmall?.copyWith(color: muted, letterSpacing: 1),
          );
          Widget figure(String s, {bool gold = false}) => Text(
            s,
            style: text.titleSmall?.copyWith(
              fontFamily: kDisplayFont,
              fontSize: 17,
              letterSpacing: .5,
              color: gold ? Palette.gold : white,
            ),
          );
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
                          'MATCH DAY',
                          style: text.labelLarge?.copyWith(
                            color: Palette.gold,
                            letterSpacing: 1.5,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '$n match${n == 1 ? '' : 'es'}',
                          style: text.labelMedium?.copyWith(color: muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      fullDate(d.day),
                      style: text.headlineMedium?.copyWith(color: white),
                    ),
                    const SizedBox(height: 12),
                    HeroPanel(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          for (final (k, v) in [
                            ('RUNS', d.runs),
                            ('WKTS', d.wickets),
                            ('4s', d.fours),
                            ('6s', d.sixes),
                          ])
                            Expanded(
                              child: Column(
                                children: [
                                  Text(
                                    '$v',
                                    style: text.headlineMedium?.copyWith(
                                      color: white,
                                    ),
                                  ),
                                  label(k),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (potd != null) ...[
                      const SizedBox(height: 10),
                      HeroPanel(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        child: Row(
                          children: [
                            PlayerBadge(potd.name, size: 46, highlight: true),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'PLAYER OF THE DAY',
                                    style: text.labelSmall?.copyWith(
                                      color: Palette.gold,
                                      letterSpacing: 1.2,
                                    ),
                                  ),
                                  GoldFoilText(
                                    potd.name,
                                    shimmer: false,
                                    onDark: true,
                                    style: text.titleLarge,
                                  ),
                                  Text(
                                    '${potd.summary} · ${potd.pointsText} pts',
                                    style: text.bodySmall?.copyWith(
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (bat != null || bowl != null) ...[
                      const SizedBox(height: 10),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (bat != null)
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  label('MOST RUNS'),
                                  Text(
                                    bat.name,
                                    style: text.bodyMedium?.copyWith(
                                      color: white,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  figure(
                                    '${bat.runs} (${bat.balls})',
                                    gold: bat.runs >= 50,
                                  ),
                                ],
                              ),
                            ),
                          if (bat != null && bowl != null)
                            const SizedBox(width: 14),
                          if (bowl != null)
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  label('MOST WICKETS'),
                                  Text(
                                    bowl.name,
                                    style: text.bodyMedium?.copyWith(
                                      color: white,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  figure(
                                    '${bowl.wickets}/${bowl.runsConceded}',
                                    gold: bowl.wickets >= 3,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    label('RESULTS'),
                    for (final m in results.take(maxResults))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              [
                                for (final inn in m.mainInnings)
                                  '${m.teamName(inn.battingTeamId)} '
                                      '${inn.totalRuns}/${inn.wickets}',
                              ].join('  ·  '),
                              style: text.bodyMedium?.copyWith(color: white),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              m.result ?? 'Unfinished',
                              style: text.bodySmall?.copyWith(
                                color: Palette.goldLight,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    if (results.length > maxResults)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          '+ ${results.length - maxResults} more',
                          style: text.bodySmall?.copyWith(color: muted),
                        ),
                      ),
                    if (d.ranking.length > 1) ...[
                      const SizedBox(height: 14),
                      label('TOP IMPACT'),
                      for (final (i, p) in d.ranking.take(5).indexed)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 20,
                                child: Text(
                                  '${i + 1}',
                                  style: text.labelMedium?.copyWith(
                                    color: i == 0 ? Palette.gold : muted,
                                  ),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  p.name,
                                  style: text.bodySmall?.copyWith(color: white),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                p.summary,
                                style: text.bodySmall?.copyWith(color: muted),
                              ),
                              SizedBox(
                                width: 52,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: figure(p.pointsText, gold: i == 0),
                                ),
                              ),
                            ],
                          ),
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
