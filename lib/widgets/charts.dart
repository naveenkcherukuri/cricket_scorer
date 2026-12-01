import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Categorical series colours: red then gold, the app's palette (distinct
/// in lightness as well as hue, ≥ 3:1 on both surfaces). Assigned in this
/// order, by entity, never by rank.
List<Color> seriesColors(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const [Color(0xFFE8303A), Color(0xFFD4AF37)]
    : const [Color(0xFFC8102E), Color(0xFF8C6D0F)];

class ManhattanOver {
  final int over;
  final int runs;
  final int wickets;
  const ManhattanOver(this.over, this.runs, this.wickets);
}

/// Runs per over as bars, with wickets marked above the bar. Tap a bar to
/// select it; [onSelect] gets the over index (or null).
class ManhattanChart extends StatelessWidget {
  final List<ManhattanOver> overs;
  final int? selected;
  final ValueChanged<int?> onSelect;
  final double height;
  const ManhattanChart({
    super.key,
    required this.overs,
    required this.onSelect,
    this.selected,
    this.height = 160,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = seriesColors(context)[0];
    return LayoutBuilder(
      builder: (context, c) {
        final geo = _BarGeometry(c.maxWidth, height, overs.length);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) {
            final i = geo.indexAt(d.localPosition.dx);
            onSelect(i == selected ? null : i);
          },
          // Bars grow up from the baseline when the chart appears.
          child: TweenAnimationBuilder<double>(
            tween: Tween(
              begin: MediaQuery.maybeDisableAnimationsOf(context) ?? false
                  ? 1
                  : 0,
              end: 1,
            ),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (_, grow, _) => CustomPaint(
              size: Size(c.maxWidth, height),
              painter: _ManhattanPainter(
                overs: overs,
                geo: geo,
                bar: color,
                surface: theme.colorScheme.surface,
                ink: theme.colorScheme.onSurface,
                muted: theme.colorScheme.onSurfaceVariant,
                grid: theme.colorScheme.outlineVariant,
                selected: selected,
                grow: grow,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BarGeometry {
  static const left = 28.0, bottom = 20.0, top = 18.0;
  final double width, height;
  final int count;
  _BarGeometry(this.width, this.height, this.count);

  double get plotW => width - left - 4;
  double get plotH => height - bottom - top;
  double get slot => count == 0 ? plotW : plotW / count;
  double get barW =>
      // 2px gap between bars, never wider than a bar's slot.
      math.max(1, math.min(slot, math.min(28, math.max(4, slot - 2))));

  double centerX(int i) => left + slot * i + slot / 2;

  int? indexAt(double x) {
    if (count == 0 || x < left) return null;
    final i = ((x - left) / slot).floor();
    return i >= 0 && i < count ? i : null;
  }
}

double _niceMax(int v) {
  if (v <= 6) return 6;
  if (v <= 12) return 12;
  if (v <= 18) return 18;
  return (v / 6).ceil() * 6.0;
}

TextPainter _text(String s, Color c, double size, {FontWeight? weight}) =>
    TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: c, fontSize: size, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

class _ManhattanPainter extends CustomPainter {
  final List<ManhattanOver> overs;
  final _BarGeometry geo;
  final Color bar, surface, ink, muted, grid;
  final int? selected;
  final double grow;
  _ManhattanPainter({
    required this.overs,
    required this.geo,
    required this.bar,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.grid,
    required this.selected,
    this.grow = 1,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final maxRuns = _niceMax(overs.fold(0, (m, o) => math.max(m, o.runs)));
    final baseY = _BarGeometry.top + geo.plotH;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    // Recessive grid: three lines with muted labels.
    for (var k = 0; k <= 3; k++) {
      final v = maxRuns * k / 3;
      final y = baseY - geo.plotH * k / 3;
      canvas.drawLine(
        Offset(_BarGeometry.left, y),
        Offset(size.width - 4, y),
        gridPaint,
      );
      final t = _text(v.round().toString(), muted, 10);
      t.paint(
        canvas,
        Offset(_BarGeometry.left - t.width - 6, y - t.height / 2),
      );
    }
    final labelEvery = (overs.length / 10).ceil().clamp(1, 1000);
    for (var i = 0; i < overs.length; i++) {
      final o = overs[i];
      final cx = geo.centerX(i);
      final h = geo.plotH * o.runs / maxRuns * grow;
      final dim = selected != null && selected != i;
      final paint = Paint()..color = dim ? bar.withValues(alpha: 0.35) : bar;
      if (o.runs > 0) {
        // Rounded data-end (4px) anchored square to the baseline.
        final r = RRect.fromRectAndCorners(
          Rect.fromLTWH(cx - geo.barW / 2, baseY - h, geo.barW, h),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        );
        canvas.drawRRect(r, paint);
      }
      if (o.wickets > 0) {
        // Wickets: a ringed marker plus a text label, never colour alone.
        // Clamped so a marker on the tallest bar (and its "2W" label above
        // it) stays inside the canvas instead of overlapping the caption.
        final y = math.max(baseY - h - 8, o.wickets > 1 ? 21.0 : 6.0);
        canvas.drawCircle(Offset(cx, y), 5, Paint()..color = surface);
        canvas.drawCircle(Offset(cx, y), 4, Paint()..color = ink);
        if (o.wickets > 1) {
          final t = _text('${o.wickets}W', ink, 9, weight: FontWeight.w600);
          t.paint(canvas, Offset(cx - t.width / 2, y - 16));
        }
      }
      if ((i + 1) % labelEvery == 0 || i == 0) {
        final t = _text('${o.over}', muted, 10);
        t.paint(canvas, Offset(cx - t.width / 2, baseY + 4));
      }
    }
  }

  @override
  bool shouldRepaint(_ManhattanPainter old) =>
      old.overs != overs ||
      old.selected != selected ||
      old.bar != bar ||
      old.grow != grow;
}

class WormSeries {
  final String label;
  final List<int> cumulative; // score after each over
  const WormSeries(this.label, this.cumulative);
}

/// Cumulative runs by over for up to two innings on one axis. Tap to pin a
/// crosshair at an over; [onSelect] gets the over index (or null).
class WormChart extends StatelessWidget {
  final List<WormSeries> series;
  final int? selected;
  final ValueChanged<int?> onSelect;
  final double height;
  const WormChart({
    super.key,
    required this.series,
    required this.onSelect,
    this.selected,
    this.height = 180,
  });

  int get _overs => series.fold(0, (m, s) => math.max(m, s.cumulative.length));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = seriesColors(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Legend: always present for two series.
        Wrap(
          spacing: 16,
          children: [
            for (var i = 0; i < series.length; i++)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 14,
                    height: 2,
                    color: colors[i % colors.length],
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      series[i].label,
                      style: theme.textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, c) {
            final n = _overs;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) {
                final plotW = c.maxWidth - _BarGeometry.left - 36;
                if (n == 0 || plotW <= 0) return;
                final x = (d.localPosition.dx - _BarGeometry.left) / plotW * n;
                final i = (x.round() - 1).clamp(0, n - 1);
                onSelect(i == selected ? null : i);
              },
              child: CustomPaint(
                size: Size(c.maxWidth, height),
                painter: _WormPainter(
                  series: series,
                  colors: colors,
                  overs: n,
                  surface: theme.colorScheme.surface,
                  ink: theme.colorScheme.onSurface,
                  muted: theme.colorScheme.onSurfaceVariant,
                  grid: theme.colorScheme.outlineVariant,
                  selected: selected,
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _WormPainter extends CustomPainter {
  final List<WormSeries> series;
  final List<Color> colors;
  final int overs;
  final Color surface, ink, muted, grid;
  final int? selected;
  _WormPainter({
    required this.series,
    required this.colors,
    required this.overs,
    required this.surface,
    required this.ink,
    required this.muted,
    required this.grid,
    required this.selected,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (overs == 0) return;
    const left = _BarGeometry.left, top = 8.0, bottom = 20.0, right = 36.0;
    final plotW = size.width - left - right;
    final plotH = size.height - top - bottom;
    if (plotW <= 0 || plotH <= 0) return;
    final maxV = series.fold<int>(
      0,
      (m, s) => math.max(m, s.cumulative.isEmpty ? 0 : s.cumulative.last),
    );
    final yMax = maxV <= 0 ? 10.0 : (maxV / 10).ceil() * 10.0;
    Offset pt(int over, int v) =>
        Offset(left + plotW * over / overs, top + plotH * (1 - v / yMax));

    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var k = 0; k <= 3; k++) {
      final y = top + plotH * (1 - k / 3);
      canvas.drawLine(Offset(left, y), Offset(left + plotW, y), gridPaint);
      final t = _text((yMax * k / 3).round().toString(), muted, 10);
      t.paint(canvas, Offset(left - t.width - 6, y - t.height / 2));
    }
    final every = (overs / 10).ceil().clamp(1, 1000);
    for (var o = every; o <= overs; o += every) {
      final t = _text('$o', muted, 10);
      t.paint(canvas, Offset(pt(o, 0).dx - t.width / 2, top + plotH + 4));
    }

    final ends = <int, Offset>{};
    for (var s = 0; s < series.length; s++) {
      final c = series[s].cumulative;
      if (c.isEmpty) continue;
      final path = Path()..moveTo(pt(0, 0).dx, pt(0, 0).dy);
      for (var i = 0; i < c.length; i++) {
        final p = pt(i + 1, c[i]);
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colors[s % colors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
      ends[s] = pt(c.length, c.last);
    }
    // End markers (2px surface ring so coincident ends stay readable).
    for (final e in ends.entries) {
      canvas.drawCircle(e.value, 5, Paint()..color = surface);
      canvas.drawCircle(
        e.value,
        4,
        Paint()..color = colors[e.key % colors.length],
      );
    }
    // Direct end labels in text ink; nudge apart only if they would collide.
    final labels = {
      for (final e in ends.entries)
        e.key: _text(
          '${series[e.key].cumulative.last}',
          ink,
          10,
          weight: FontWeight.w600,
        ),
    };
    final ys = {for (final e in ends.entries) e.key: e.value.dy};
    if (ys.length == 2) {
      final a = ys.keys.first, b = ys.keys.last;
      final minGap = labels[a]!.height + 2;
      final gap = (ys[a]! - ys[b]!).abs();
      if (gap < minGap) {
        final mid = (ys[a]! + ys[b]!) / 2;
        // Higher score (smaller y) keeps the upper slot; ties: first series up.
        final aUp = ys[a]! < ys[b]! || (ys[a] == ys[b]);
        ys[a] = mid + (aUp ? -minGap / 2 : minGap / 2);
        ys[b] = mid + (aUp ? minGap / 2 : -minGap / 2);
      }
    }
    for (final e in ends.entries) {
      final t = labels[e.key]!;
      t.paint(canvas, Offset(e.value.dx + 8, ys[e.key]! - t.height / 2));
    }

    final sel = selected;
    if (sel != null && sel < overs) {
      final x = pt(sel + 1, 0).dx;
      canvas.drawLine(
        Offset(x, top),
        Offset(x, top + plotH),
        Paint()
          ..color = muted
          ..strokeWidth = 1,
      );
      for (var s = 0; s < series.length; s++) {
        final c = series[s].cumulative;
        if (sel >= c.length) continue;
        final p = pt(sel + 1, c[sel]);
        canvas.drawCircle(p, 5, Paint()..color = surface);
        canvas.drawCircle(p, 4, Paint()..color = colors[s % colors.length]);
      }
    }
  }

  @override
  bool shouldRepaint(_WormPainter old) =>
      old.series != series || old.selected != selected || old.colors != colors;
}
