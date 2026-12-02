import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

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
/// image, with "Share image" and "Share as text".
Future<void> showShareListSheet(
  BuildContext context, {
  required String title,
  String? subtitle,
  String? note,
  required List<ShareRow> rows,
}) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) =>
      _ShareListSheet(title: title, subtitle: subtitle, note: note, rows: rows),
);

/// The ranking as plain text for a chat message.
String shareListText(
  String title,
  List<ShareRow> rows, {
  String? subtitle,
  String? note,
}) {
  final out = StringBuffer()..writeln('🏏 $title');
  if (subtitle != null) out.writeln(subtitle);
  out.writeln();
  for (final (i, r) in rows.take(ShareListCard.maxRows).indexed) {
    out.writeln(
      '${i + 1}. ${r.name} — ${r.value}'
      '${r.detail == null || r.detail!.isEmpty ? '' : ' (${r.detail})'}',
    );
  }
  if (note != null) out.writeln('\n$note');
  return out.toString().trimRight();
}

class _ShareListSheet extends StatefulWidget {
  final String title;
  final String? subtitle, note;
  final List<ShareRow> rows;
  const _ShareListSheet({
    required this.title,
    required this.rows,
    this.subtitle,
    this.note,
  });

  @override
  State<_ShareListSheet> createState() => _ShareListSheetState();
}

class _ShareListSheetState extends State<_ShareListSheet> {
  final _card = GlobalKey();
  bool _busy = false;

  Future<void> _shareImage() async {
    setState(() => _busy = true);
    final slug = widget.title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    await shareCardImage(
      context,
      _card,
      name: 'stats_$slug.png',
      subject: widget.title,
      text: widget.title,
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _shareText() => SharePlus.instance.share(
    ShareParams(
      text: shareListText(
        widget.title,
        widget.rows,
        subtitle: widget.subtitle,
        note: widget.note,
      ),
      subject: widget.title,
    ),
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
            'Share stats',
            padding: EdgeInsets.only(bottom: 12),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: FittedBox(
              child: RepaintBoundary(
                key: _card,
                child: ShareListCard(
                  title: widget.title,
                  subtitle: widget.subtitle,
                  note: widget.note,
                  rows: widget.rows,
                ),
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
