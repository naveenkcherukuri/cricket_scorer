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

/// Everything a player's share card shows, worked out once.
class PlayerProfile {
  final Player player;
  final PlayerStats s;
  final List<String> form;
  final int fifties, hundreds, threeW, fiveW;

  /// Matches they were named player of the match in.
  final Set<String> potmMatchIds;
  int get potm => potmMatchIds.length;

  /// Their part in each match, newest first.
  final List<PlayerMatchLine> lines;

  /// Two-innings results, or null if they have none.
  final PlayerResult? results;

  PlayerProfile._(
    this.player,
    this.form,
    this.fifties,
    this.hundreds,
    this.threeW,
    this.fiveW,
    this.potmMatchIds,
    this.results,
    this.lines,
  ) : s = player.stats;

  factory PlayerProfile.of(Player p, List<CricketMatch> history) {
    final r = Records(history);
    final id = p.id;
    return PlayerProfile._(
      p,
      r.recentScores(id),
      r.fifties(id),
      r.hundreds(id),
      r.threeWickets(id),
      r.fiveWickets(id),
      {
        for (final m in history)
          if (m.isComplete && playerOfTheMatch(m)?.playerId == id) m.id,
      },
      r.playerResults().where((x) => x.playerId == id).firstOrNull,
      r.playerLines(id),
    );
  }

  String get battingAvg => s.battingAverage?.toStringAsFixed(2) ?? '-';
  String get strikeRate => s.balls == 0 ? '-' : s.strikeRate.toStringAsFixed(1);
  String get economy => s.ballsBowled == 0 ? '-' : s.economy.toStringAsFixed(2);
  String get bowlingAvg => s.bowlingAverage?.toStringAsFixed(2) ?? '-';
}

/// Preview of a player's profile image with "Share image" and "Share as
/// PDF" (full career report with charts and match log).
Future<void> showSharePlayerSheet(
  BuildContext context,
  Player player,
  List<CricketMatch> history,
) {
  final p = PlayerProfile.of(player, history);
  final slug = player.name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  return showShareCardSheet(
    context,
    heading: 'Share player',
    card: PlayerCard(profile: p),
    fileName: 'player_${slug.isEmpty ? 'profile' : slug}',
    subject: '${player.name} · career stats',
    pdf: () => playerPdf(p),
  );
}

/// A player's career as a red/black/gold card, 360 logical pixels wide, in
/// the same floodlit look as the scorecard image.
class PlayerCard extends StatelessWidget {
  final PlayerProfile profile;
  const PlayerCard({super.key, required this.profile});

  @override
  Widget build(BuildContext context) {
    final p = profile;
    final s = p.s;
    final r = p.results;
    return Theme(
      data: buildTheme(Brightness.dark),
      child: Builder(
        builder: (context) {
          final text = Theme.of(context).textTheme;
          const white = Colors.white;
          final muted = Colors.white.withValues(alpha: .7);

          Widget big(String label, String value) => Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: text.displaySmall?.copyWith(
                      color: Palette.goldLight,
                    ),
                  ),
                ),
                Text(
                  label,
                  style: text.labelSmall?.copyWith(
                    color: muted,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          );

          // A titled block of label/value pairs, three to a row.
          Widget section(String title, List<(String, String)> items) => Padding(
            padding: const EdgeInsets.only(top: 10),
            child: HeroPanel(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: text.labelSmall?.copyWith(
                      color: Palette.gold,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    runSpacing: 6,
                    children: [
                      for (final (k, v) in items)
                        SizedBox(
                          width: 104,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                v,
                                style: text.titleSmall?.copyWith(
                                  fontFamily: kDisplayFont,
                                  fontSize: 19,
                                  letterSpacing: .5,
                                  color: white,
                                ),
                              ),
                              Text(
                                k,
                                style: text.labelSmall?.copyWith(color: muted),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ],
              ),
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
                          'PLAYER PROFILE',
                          style: text.labelLarge?.copyWith(
                            color: Palette.gold,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        PlayerBadge(p.player.name, size: 56, highlight: true),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.player.name,
                                style: text.headlineMedium?.copyWith(
                                  color: white,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${s.matches} match${s.matches == 1 ? '' : 'es'}'
                                ' · ${s.innings} innings',
                                style: text.bodySmall?.copyWith(color: muted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (p.potm > 0 || r != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          if (p.potm > 0)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.star,
                                  size: 16,
                                  color: Palette.gold,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${p.potm}× player of the match',
                                  style: text.bodySmall?.copyWith(
                                    color: Palette.goldLight,
                                  ),
                                ),
                              ],
                            ),
                          if (r != null)
                            Text(
                              '${r.won}W · ${r.lost}L'
                              '${r.tied > 0 ? ' · ${r.tied}T' : ''}'
                              ' · ${r.winPercent.toStringAsFixed(0)}% won',
                              style: text.bodySmall?.copyWith(color: muted),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        big('RUNS', '${s.runs}'),
                        big('WICKETS', '${s.wickets}'),
                        big('CATCHES', '${s.catches}'),
                      ],
                    ),
                    section('BATTING', [
                      ('Highest', '${s.highest}'),
                      ('Average', p.battingAvg),
                      ('Strike rate', p.strikeRate),
                      ('4s / 6s', '${s.fours} / ${s.sixes}'),
                      ('50s / 100s', '${p.fifties} / ${p.hundreds}'),
                      ('Not outs', '${s.notOuts}'),
                    ]),
                    section('BOWLING', [
                      ('Overs', s.oversBowled),
                      ('Best', s.bestBowling),
                      ('Economy', p.economy),
                      ('Average', p.bowlingAvg),
                      ('3W / 5W', '${p.threeW} / ${p.fiveW}'),
                    ]),
                    section('FIELDING', [
                      ('Catches', '${s.catches}'),
                      ('Run outs', '${s.runOuts}'),
                      ('Stumpings', '${s.stumpings}'),
                    ]),
                    if (p.form.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        'RECENT FORM',
                        style: text.labelSmall?.copyWith(
                          color: muted,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final (i, f) in p.form.indexed)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: ShapeDecoration(
                                shape: chamfer(5),
                                color: i == 0
                                    ? Palette.gold
                                    : Colors.white.withValues(alpha: .12),
                              ),
                              child: Text(
                                f,
                                style: text.labelMedium?.copyWith(
                                  color: i == 0 ? Colors.black : white,
                                ),
                              ),
                            ),
                        ],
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
