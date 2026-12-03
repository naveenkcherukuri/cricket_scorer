import 'package:flutter/material.dart';

import '../services/pdf_export.dart';
import '../theme.dart';
import '../ui/arena.dart';
import '../ui/kit.dart';
import 'scorecard_card.dart';

/// One line of a shared ranking.
class ShareRow {
  final String name;
  final String value;
  final String? detail;
  const ShareRow(this.name, this.value, {this.detail});
}

/// Preview of a ranking (a leaderboard, record or results table) as an
/// image, with "Share image" and "Share as PDF" (every row, with a chart).
Future<void> showShareListSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  String? note,
  required List<ShareRow> rows,
}) {
  final slug = title
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  return showShareCardSheet(
    context,
    heading: 'Share stats',
    card: ShareListCard(
      title: title,
      subtitle: subtitle,
      note: note,
      rows: rows,
    ),
    fileName: 'stats_$slug',
    subject: title,
    pdf: () =>
        listPdf(title: title, subtitle: subtitle, note: note, rows: rows),
  );
}

/// A ranking as a red/black/gold card, 360 logical pixels wide: the leader
/// large, then up to [maxRows] in all.
class ShareListCard extends StatelessWidget {
  final String title;
  final String? subtitle, note;
  final List<ShareRow> rows;
  const ShareListCard({
    super.key,
    required this.title,
    required this.rows,
    this.subtitle,
    this.note,
  });

  static const maxRows = 10;

  @override
  Widget build(BuildContext context) {
    final shown = rows.take(maxRows).toList();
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
                          'STATS',
                          style: text.labelLarge?.copyWith(
                            color: Palette.gold,
                            letterSpacing: 1.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      title,
                      style: text.headlineMedium?.copyWith(color: white),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: text.bodySmall?.copyWith(color: muted),
                      ),
                    const SizedBox(height: 12),
                    if (shown.isEmpty)
                      Text('—', style: text.bodyMedium?.copyWith(color: muted)),
                    if (shown.isNotEmpty)
                      HeroPanel(
                        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                        child: Row(
                          children: [
                            PlayerBadge(
                              shown.first.name,
                              size: 46,
                              highlight: true,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  GoldFoilText(
                                    shown.first.name,
                                    shimmer: false,
                                    onDark: true,
                                    style: text.titleLarge,
                                  ),
                                  if (shown.first.detail case final d?
                                      when d.isNotEmpty)
                                    Text(
                                      d,
                                      style: text.bodySmall?.copyWith(
                                        color: muted,
                                      ),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              shown.first.value,
                              style: text.headlineMedium?.copyWith(
                                color: Palette.gold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    for (final (i, r) in shown.indexed.skip(1))
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 26,
                              child: Text(
                                '${i + 1}',
                                style: text.labelLarge?.copyWith(
                                  color: i < 3 ? Palette.goldLight : muted,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    r.name,
                                    style: text.bodyMedium?.copyWith(
                                      color: white,
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (r.detail case final d? when d.isNotEmpty)
                                    Text(
                                      d,
                                      style: text.bodySmall?.copyWith(
                                        color: muted,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              r.value,
                              style: text.titleSmall?.copyWith(
                                fontFamily: kDisplayFont,
                                fontSize: 18,
                                letterSpacing: .5,
                                color: white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (note != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        note!,
                        style: text.bodySmall?.copyWith(color: muted),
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
