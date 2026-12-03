import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/match.dart';
import '../widgets/overall_card.dart' show OverallStats;
import '../widgets/player_card.dart' show PlayerProfile;
import '../widgets/share_list_card.dart' show ShareRow;
import 'awards.dart';
import 'match_stats.dart';
import 'records.dart';

// ------------------------------------------------------------------ style

const _red = PdfColor.fromInt(0xFFC8102E);
const _redDeep = PdfColor.fromInt(0xFF6B0F16);
const _gold = PdfColor.fromInt(0xFFD4AF37);
const _goldDeep = PdfColor.fromInt(0xFFB08D1E);
const _ink = PdfColor.fromInt(0xFF1F1F22);
const _muted = PdfColor.fromInt(0xFF6B6B70);
const _line = PdfColor.fromInt(0xFFE2DED9);
const _paper = PdfColor.fromInt(0xFFF7F4F1);

/// Series colours for charts with several innings.
const _series = [_red, _gold, PdfColor.fromInt(0xFF3A6EA5), _muted];

/// The app's own fonts, loaded once.
class _Fonts {
  final pw.Font regular, medium, bold, display;
  _Fonts(this.regular, this.medium, this.bold, this.display);

  static _Fonts? _cache;
  static Future<_Fonts> load() async {
    if (_cache != null) return _cache!;
    Future<pw.Font> f(String name) async =>
        pw.Font.ttf(await rootBundle.load('assets/fonts/$name.ttf'));
    return _cache = _Fonts(
      await f('Inter-Regular'),
      await f('Inter-Medium'),
      await f('Inter-Bold'),
      await f('BebasNeue-Regular'),
    );
  }
}

/// Builds one branded A4 document: red header band, numbered footer.
class _Doc {
  final _Fonts f;
  _Doc(this.f);

  pw.TextStyle get body => pw.TextStyle(font: f.regular, fontSize: 9.5);
  pw.TextStyle get small =>
      pw.TextStyle(font: f.regular, fontSize: 8, color: _muted);
  pw.TextStyle get strong => pw.TextStyle(font: f.bold, fontSize: 9.5);
  pw.TextStyle display(double size, {PdfColor color = _ink}) => pw.TextStyle(
    font: f.display,
    fontSize: size,
    color: color,
    letterSpacing: .6,
  );

  Future<Uint8List> build({
    required String kicker,
    required String title,
    String? subtitle,
    required List<pw.Widget> Function() content,
  }) async {
    final doc = pw.Document(
      title: title,
      creator: 'Cricket Scorer',
      theme: pw.ThemeData.withFont(
        base: f.regular,
        bold: f.bold,
      ).copyWith(defaultTextStyle: body),
    );
    final made = DateTime.now();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 28, 32, 24),
        header: (ctx) => ctx.pageNumber == 1
            ? _band(kicker, title, subtitle)
            : pw.Padding(
                padding: const pw.EdgeInsets.only(bottom: 10),
                child: pw.Row(
                  children: [
                    pw.Text(title, style: display(13, color: _red)),
                    pw.Spacer(),
                    pw.Text(kicker, style: small),
                  ],
                ),
              ),
        footer: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(top: 10),
          padding: const pw.EdgeInsets.only(top: 6),
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: _line, width: .8)),
          ),
          child: pw.Row(
            children: [
              pw.Text('CRICKET ', style: display(11)),
              pw.Text('SCORER', style: display(11, color: _goldDeep)),
              pw.SizedBox(width: 8),
              pw.Text('Generated ${_date(made)}', style: small),
              pw.Spacer(),
              pw.Text(
                'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: small,
              ),
            ],
          ),
        ),
        build: (ctx) => content(),
      ),
    );
    return doc.save();
  }

  pw.Widget _band(String kicker, String title, String? subtitle) =>
      pw.Container(
        margin: const pw.EdgeInsets.only(bottom: 14),
        padding: const pw.EdgeInsets.fromLTRB(18, 14, 18, 14),
        decoration: const pw.BoxDecoration(
          gradient: pw.LinearGradient(colors: [_red, _redDeep]),
          borderRadius: pw.BorderRadius.all(pw.Radius.circular(8)),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              children: [
                pw.Container(width: 18, height: 3, color: _gold),
                pw.SizedBox(width: 6),
                pw.Text(
                  kicker.toUpperCase(),
                  style: pw.TextStyle(
                    font: f.bold,
                    fontSize: 8.5,
                    color: _gold,
                    letterSpacing: 1.4,
                  ),
                ),
              ],
            ),
            pw.SizedBox(height: 6),
            pw.Text(title, style: display(28, color: PdfColors.white)),
            if (subtitle != null)
              pw.Text(
                subtitle,
                style: pw.TextStyle(
                  font: f.medium,
                  fontSize: 10,
                  color: const PdfColor.fromInt(0xFFF3D77A),
                ),
              ),
          ],
        ),
      );

  /// A section title: gold slash + display heading.
  pw.Widget section(String title) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
    child: pw.Row(
      children: [
        pw.Transform.rotate(
          angle: -.35,
          child: pw.Container(width: 4, height: 14, color: _red),
        ),
        pw.SizedBox(width: 8),
        pw.Text(title.toUpperCase(), style: display(15)),
      ],
    ),
  );

  /// Big numbers in a row of tiles.
  pw.Widget tiles(List<(String, String)> items) => pw.Row(
    children: [
      for (final (i, (k, v)) in items.indexed) ...[
        if (i > 0) pw.SizedBox(width: 6),
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: const pw.BoxDecoration(
              color: _paper,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(v, style: display(20, color: _red)),
                pw.Text(k.toUpperCase(), style: small),
              ],
            ),
          ),
        ),
      ],
    ],
  );

  /// A gold-edged award box: "PLAYER OF THE MATCH · Ann · 45 (30) · 2/18".
  pw.Widget award(String label, String name, String detail) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 8),
    padding: const pw.EdgeInsets.fromLTRB(12, 8, 12, 8),
    decoration: pw.BoxDecoration(
      color: const PdfColor.fromInt(0xFFFFF8E1),
      border: pw.Border.all(color: _gold, width: 1.2),
      borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
    ),
    child: pw.Row(
      children: [
        _initials(name),
        pw.SizedBox(width: 10),
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                label.toUpperCase(),
                style: pw.TextStyle(
                  font: f.bold,
                  fontSize: 7.5,
                  color: _goldDeep,
                  letterSpacing: 1.2,
                ),
              ),
              pw.Text(name, style: display(16)),
              pw.Text(detail, style: small),
            ],
          ),
        ),
      ],
    ),
  );

  pw.Widget _initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
    final s = parts.isEmpty
        ? '?'
        : (parts.first[0] + (parts.length > 1 ? parts.last[0] : ''))
              .toUpperCase();
    return pw.Container(
      width: 30,
      height: 30,
      alignment: pw.Alignment.center,
      decoration: const pw.BoxDecoration(
        color: _gold,
        borderRadius: pw.BorderRadius.all(pw.Radius.circular(6)),
      ),
      child: pw.Text(s, style: display(14)),
    );
  }

  /// A striped table; [right] columns are right-aligned (numbers).
  pw.Widget table(
    List<String> headers,
    List<List<String>> rows, {
    Set<int> right = const {},
    Map<int, double>? flex,
    int? highlightRow,
  }) {
    final t = _table(
      headers,
      rows,
      right: right,
      flex: flex,
      highlightRow: highlightRow,
    );
    // A short table moves to the next page whole rather than leaving its
    // header stranded at the foot of this one.
    return rows.length <= 20 ? pw.Column(children: [t]) : t;
  }

  pw.Widget _table(
    List<String> headers,
    List<List<String>> rows, {
    Set<int> right = const {},
    Map<int, double>? flex,
    int? highlightRow,
  }) => pw.TableHelper.fromTextArray(
    headers: headers,
    data: rows,
    border: null,
    headerStyle: pw.TextStyle(
      font: f.bold,
      fontSize: 8,
      color: PdfColors.white,
    ),
    headerDecoration: const pw.BoxDecoration(color: _ink),
    cellStyle: body,
    cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
    headerPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
    oddRowDecoration: const pw.BoxDecoration(color: _paper),
    cellAlignments: {for (final i in right) i: pw.Alignment.centerRight},
    headerAlignments: {
      for (var i = 0; i < headers.length; i++)
        i: right.contains(i)
            ? pw.Alignment.centerRight
            : pw.Alignment.centerLeft,
    },
    columnWidths: flex == null
        ? null
        : {for (final e in flex.entries) e.key: pw.FlexColumnWidth(e.value)},
    textStyleBuilder: highlightRow == null
        ? null
        : (col, data, row) =>
              row == highlightRow + 1 ? strong.copyWith(color: _red) : null,
  );

  /// Two-column key/value grid.
  pw.Widget facts(List<(String, String)> items) => pw.Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final (k, v) in items)
        pw.Container(
          width: 126,
          padding: const pw.EdgeInsets.fromLTRB(8, 5, 8, 5),
          decoration: const pw.BoxDecoration(
            color: _paper,
            borderRadius: pw.BorderRadius.all(pw.Radius.circular(4)),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(k, style: small),
              pw.Text(v, style: display(14)),
            ],
          ),
        ),
    ],
  );

  /// Vertical bars with the value on top and a label below each.
  pw.Widget bars(
    List<(String, num)> data, {
    double height = 110,
    bool Function(int i)? gold,
    String? caption,
  }) {
    final max = data.fold<num>(0, (m, e) => math.max(m, e.$2));
    String label(num v) => v % 1 == 0 ? '${v.toInt()}' : v.toStringAsFixed(1);
    // Few bars stay slim rather than filling the page.
    final barWidth = data.length < 12 ? 28.0 : null;
    final chart = pw.Container(
      height: height + 26,
      padding: const pw.EdgeInsets.only(top: 4),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _line)),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          for (final (i, (k, v)) in data.indexed)
            pw.Expanded(
              child: pw.Padding(
                padding: const pw.EdgeInsets.symmetric(horizontal: 1.5),
                child: pw.Column(
                  mainAxisAlignment: pw.MainAxisAlignment.end,
                  children: [
                    pw.Text(label(v), style: small.copyWith(fontSize: 6.5)),
                    if (max > 0 && v > 0)
                      pw.Container(
                        width: barWidth,
                        height: math.max(1, height * v / max),
                        decoration: pw.BoxDecoration(
                          color: (gold?.call(i) ?? false) ? _gold : _red,
                          borderRadius: const pw.BorderRadius.vertical(
                            top: pw.Radius.circular(2),
                          ),
                        ),
                      ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      k,
                      style: small.copyWith(fontSize: 6.5),
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    // One block, so the caption never parts from its chart at a page break.
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        if (caption != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8, bottom: 2),
            child: pw.Text(caption, style: small),
          ),
        chart,
      ],
    );
  }

  /// Horizontal bars, one per row: name, bar, value.
  pw.Widget hbars(List<(String, num, String)> data) {
    final max = data.fold<num>(0, (m, e) => math.max(m, e.$2));
    return pw.Column(
      children: [
        for (final (i, (name, v, shown)) in data.indexed)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(
              children: [
                pw.SizedBox(
                  width: 110,
                  child: pw.Text(name, style: body, maxLines: 1),
                ),
                pw.Expanded(
                  child: pw.Row(
                    children: [
                      if (max > 0 && v > 0)
                        pw.Expanded(
                          flex: math.max(1, (v / max * 1000).round()),
                          child: pw.Container(
                            height: 10,
                            decoration: pw.BoxDecoration(
                              color: i == 0 ? _gold : _red,
                              borderRadius: const pw.BorderRadius.all(
                                pw.Radius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      if (max > 0 && v < max)
                        pw.Expanded(
                          flex: math.max(1, ((1 - v / max) * 1000).round()),
                          child: pw.SizedBox(),
                        ),
                    ],
                  ),
                ),
                pw.SizedBox(
                  width: 44,
                  child: pw.Text(
                    shown,
                    style: strong,
                    textAlign: pw.TextAlign.right,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Cumulative lines (the "worm"), one per series, with a legend.
  pw.Widget worm(List<(String, List<int>)> series, {double height = 140}) {
    final overs = series.fold<int>(0, (m, s) => math.max(m, s.$2.length));
    final top = series.fold<int>(
      0,
      (m, s) => math.max(m, s.$2.isEmpty ? 0 : s.$2.reduce(math.max)),
    );
    final yMax = top <= 0 ? 10 : (top / 10).ceil() * 10;
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(
          children: [
            for (final (i, (name, _)) in series.indexed) ...[
              pw.Container(
                width: 10,
                height: 3,
                color: _series[i % _series.length],
              ),
              pw.SizedBox(width: 4),
              pw.Text(name, style: small),
              pw.SizedBox(width: 12),
            ],
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(
              width: 22,
              height: height,
              child: pw.Column(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text('$yMax', style: small),
                  pw.Text('${yMax ~/ 2}', style: small),
                  pw.Text('0', style: small),
                ],
              ),
            ),
            pw.SizedBox(width: 4),
            pw.Expanded(
              child: pw.SizedBox(
                height: height,
                child: pw.CustomPaint(
                  size: PdfPoint(double.infinity, height),
                  painter: (canvas, size) {
                    // Grid.
                    canvas
                      ..setStrokeColor(_line)
                      ..setLineWidth(.5);
                    for (final f in [0.0, .5, 1.0]) {
                      canvas
                        ..moveTo(0, size.y * f)
                        ..lineTo(size.x, size.y * f)
                        ..strokePath();
                    }
                    if (overs == 0) return;
                    double x(int over) => size.x * over / overs;
                    double y(int runs) => size.y * runs / yMax;
                    for (final (i, (_, pts)) in series.indexed) {
                      if (pts.isEmpty) continue;
                      canvas
                        ..setStrokeColor(_series[i % _series.length])
                        ..setLineWidth(1.8)
                        ..moveTo(0, 0);
                      for (final (o, r) in pts.indexed) {
                        canvas.lineTo(x(o + 1), y(r));
                      }
                      canvas.strokePath();
                    }
                  },
                ),
              ),
            ),
          ],
        ),
        pw.Padding(
          padding: const pw.EdgeInsets.only(left: 26, top: 2),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text('0', style: small),
              pw.Text('Overs', style: small),
              pw.Text('$overs', style: small),
            ],
          ),
        ),
      ],
    );
  }

  pw.Widget note(String s) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 6),
    child: pw.Text(s, style: small),
  );
}

String _date(DateTime d) => fullDate(DateTime(d.year, d.month, d.day));

String _time(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

// -------------------------------------------------------------- scorecard

/// The full scorecard: result, awards, every innings' batting, bowling,
/// fall of wickets and partnerships, plus run-rate and per-over charts.
Future<Uint8List> scorecardPdf(CricketMatch m) async {
  final d = _Doc(await _Fonts.load());
  final potm = m.isComplete ? playerOfTheMatch(m) : null;
  final played = m.innings
      .where((i) => i.hasStarted || i.balls.isNotEmpty)
      .toList();
  return d.build(
    kicker: m.isComplete ? 'Match result' : 'Live scorecard',
    title: '${m.teamName(m.teamAId)} vs ${m.teamName(m.teamBId)}',
    subtitle: liveStatus(m) ?? 'Match not started',
    content: () => [
      d.tiles([
        for (final inn in m.mainInnings.where((i) => i.hasStarted))
          (
            m.teamName(inn.battingTeamId),
            '${inn.totalRuns}/${inn.wickets} (${inn.oversText})',
          ),
      ]),
      if (potm != null) d.award('Player of the match', potm.name, potm.summary),
      d.section('Match info'),
      d.facts([
        ('Date', _date(m.createdAt)),
        ('Start', _time(m.createdAt)),
        ('Format', m.type.label),
        ('Overs', '${m.overs} per side'),
        ('Batted first', m.teamName(m.battingFirstId)),
        if (m.superOverRounds > 0) ('Super overs', '${m.superOverRounds}'),
      ]),
      if (m.tossText != null) d.note(m.tossText!),
      if (m.commonPlayerText != null) d.note(m.commonPlayerText!),
      if (m.mainInnings.any((i) => i.balls.isNotEmpty)) ...[
        d.section('Run progression'),
        d.worm([
          for (final inn in m.mainInnings.where((i) => i.balls.isNotEmpty))
            (m.teamName(inn.battingTeamId), InningsStats(m, inn).worm),
        ]),
      ],
      for (final inn in played) ..._inningsBlock(d, m, inn),
    ],
  );
}

List<pw.Widget> _inningsBlock(_Doc d, CricketMatch m, Innings inn) {
  final st = InningsStats(m, inn);
  final bat = inn.batterFigures.values.toList();
  final bowl = inn.bowlerFigures.values.where((f) => f.balls > 0).toList();
  final batted = bat.map((f) => f.playerId).toSet();
  final dnb = inn.battingPlayerIds.where((id) => !batted.contains(id));
  return [
    d.section(
      '${inningsTitle(m, inn)}  ${inn.totalRuns}/${inn.wickets} (${inn.oversText} ov)',
    ),
    d.table(
      ['Batter', 'Dismissal', 'R', 'B', '4s', '6s', 'SR'],
      [
        for (final f in bat)
          [
            m.scorecardName(f.playerId),
            dismissalText(m, f),
            '${f.runs}',
            '${f.balls}',
            '${f.fours}',
            '${f.sixes}',
            f.balls == 0 ? '-' : f.strikeRate.toStringAsFixed(1),
          ],
      ],
      right: {2, 3, 4, 5, 6},
      flex: {0: 3, 1: 4, 2: 1, 3: 1, 4: 1, 5: 1, 6: 1.3},
    ),
    d.note(
      '${inn.extrasText} · Total ${inn.totalRuns}/${inn.wickets} '
      'in ${inn.oversText} overs · RR ${inn.runRate.toStringAsFixed(2)}'
      '${inn.target != null ? ' · Target ${inn.target}' : ''}',
    ),
    if (dnb.isNotEmpty)
      d.note('Did not bat: ${dnb.map(m.playerName).join(', ')}'),
    if (st.fallOfWickets.isNotEmpty)
      d.note(
        'Fall of wickets: ${st.fallOfWickets.map((w) => '${w.score}-${w.number} (${m.playerName(w.batterId)}, ${w.overs})').join(', ')}',
      ),
    pw.SizedBox(height: 8),
    d.table(
      ['Bowler', 'O', 'M', 'R', 'W', 'Econ'],
      [
        for (final f in bowl)
          [
            m.scorecardName(f.playerId),
            f.overs,
            '${f.maidens}',
            '${f.runs}',
            '${f.wickets}',
            f.economy.toStringAsFixed(2),
          ],
      ],
      right: {1, 2, 3, 4, 5},
      flex: {0: 4, 1: 1, 2: 1, 3: 1, 4: 1, 5: 1.3},
    ),
    if (st.partnerships.isNotEmpty) ...[
      pw.SizedBox(height: 8),
      d.table(
        ['Partnership', 'Runs', 'Balls'],
        [
          for (final p in st.partnerships)
            [
              [
                m.playerName(p.batterA),
                if (p.batterB != null) m.playerName(p.batterB!),
              ].join(' & '),
              '${p.runs}${p.endedBy == null ? '*' : ''}',
              '${p.balls}',
            ],
        ],
        right: {1, 2},
        flex: {0: 6, 1: 1, 2: 1},
      ),
    ],
    if (st.overs.isNotEmpty) ...[
      d.bars(
        [for (final o in st.overs) ('${o.number}', o.runs)],
        height: 70,
        gold: (i) => st.overs[i].wickets > 0,
        caption: 'Runs per over (gold: a wicket fell)',
      ),
    ],
  ];
}

// -------------------------------------------------------------------- day

/// A match day: totals, awards, every result with its player of the match,
/// the full impact ranking, and charts.
Future<Uint8List> dayPdf(DaySummary day) async {
  final d = _Doc(await _Fonts.load());
  final n = day.matches.length;
  final potd = day.playerOfTheDay;
  final bat = day.topScorer, bowl = day.topWicketTaker;
  final results = day.matches.reversed.toList(); // as the day unfolded
  return d.build(
    kicker: 'Match day',
    title: fullDate(day.day),
    subtitle: '$n match${n == 1 ? '' : 'es'}',
    content: () => [
      d.tiles([
        ('Matches', '$n'),
        ('Runs', '${day.runs}'),
        ('Wickets', '${day.wickets}'),
        ('Fours', '${day.fours}'),
        ('Sixes', '${day.sixes}'),
      ]),
      if (potd != null)
        d.award(
          'Player of the day',
          potd.name,
          '${potd.summary} · ${potd.matches} match${potd.matches == 1 ? '' : 'es'} · ${potd.pointsText} pts',
        ),
      if (bat != null || bowl != null)
        pw.Row(
          children: [
            if (bat != null)
              pw.Expanded(
                child: d.award(
                  'Most runs',
                  bat.name,
                  '${bat.runs} (${bat.balls}) · ${bat.fours}x4 ${bat.sixes}x6',
                ),
              ),
            if (bat != null && bowl != null) pw.SizedBox(width: 8),
            if (bowl != null)
              pw.Expanded(
                child: d.award(
                  'Most wickets',
                  bowl.name,
                  '${bowl.wickets}/${bowl.runsConceded} from '
                      '${bowl.ballsBowled ~/ 6}.${bowl.ballsBowled % 6} ov',
                ),
              ),
          ],
        ),
      d.section('Results'),
      d.table(
        ['#', 'Start', 'Match', 'Scores', 'Result', 'Player of the match'],
        [
          for (final (i, m) in results.indexed)
            [
              '${i + 1}',
              _time(m.createdAt),
              '${m.teamName(m.teamAId)} v ${m.teamName(m.teamBId)}',
              [
                for (final inn in m.mainInnings)
                  '${inn.totalRuns}/${inn.wickets}',
              ].join(' · '),
              m.result ?? 'Unfinished',
              (m.isComplete ? playerOfTheMatch(m)?.name : null) ?? '-',
            ],
        ],
        flex: {0: .5, 1: .9, 2: 3, 3: 1.6, 4: 3.4, 5: 2},
      ),
      if (results.length > 1) ...[
        d.section('Runs per match'),
        d.bars([
          for (final (i, m) in results.indexed)
            (
              'M${i + 1}',
              m.mainInnings.fold<int>(0, (s, inn) => s + inn.totalRuns),
            ),
        ], height: 80),
      ],
      if (day.ranking.isNotEmpty) ...[
        d.section('Impact points · top 10'),
        d.hbars([
          for (final p in day.ranking.take(10))
            (p.name, p.points, p.pointsText),
        ]),
        d.section('Everyone'),
        d.table(
          ['#', 'Player', 'M', 'Batting', '4s/6s', 'Bowling', 'Field', 'Pts'],
          [
            for (final (i, p) in day.ranking.indexed)
              [
                '${i + 1}',
                p.name,
                '${p.matches}',
                p.batted ? '${p.runs} (${p.balls})' : '-',
                p.batted ? '${p.fours}/${p.sixes}' : '-',
                p.bowled
                    ? '${p.wickets}/${p.runsConceded} (${p.ballsBowled ~/ 6}.${p.ballsBowled % 6})'
                    : '-',
                p.dismissals > 0 ? '${p.dismissals}' : '-',
                p.pointsText,
              ],
          ],
          right: {2, 7},
          flex: {0: .5, 1: 3, 2: .6, 3: 1.4, 4: 1, 5: 1.8, 6: .8, 7: .9},
          highlightRow: 0,
        ),
        d.note(_pointsNote),
      ],
    ],
  );
}

const _pointsNote =
    'Impact points: 1 per run, +1 per four, +2 per six, +8 for 30 or +16 for '
    '50, ±0.5 per run above or below a run a ball (6+ balls); 20 per wicket, '
    '+8 for three or +16 for five, ±1 per run under or over six an over '
    '(1+ over); 8 per catch or run out, 10 per stumping. Super overs are not '
    'counted.';

// ------------------------------------------------------------------ stats

/// A ranking (leaderboard, record or results): every row, and a chart of
/// the top ten when the values are numbers.
Future<Uint8List> listPdf({
  required String title,
  String? subtitle,
  String? note,
  required List<ShareRow> rows,
}) async {
  final d = _Doc(await _Fonts.load());
  final leading = RegExp(r'^-?\d+(\.\d+)?');
  final chart = <(String, num, String)>[
    for (final r in rows.take(10))
      if (leading.firstMatch(r.value) case final m?)
        (r.name, num.parse(m.group(0)!), r.value),
  ];
  return d.build(
    kicker: 'Stats',
    title: title,
    subtitle:
        subtitle ?? '${rows.length} ${rows.length == 1 ? 'entry' : 'entries'}',
    content: () => [
      if (rows.isNotEmpty)
        d.award(
          'Leader',
          rows.first.name,
          [
            rows.first.value,
            if (rows.first.detail case final x? when x.isNotEmpty) x,
          ].join(' · '),
        ),
      if (chart.length == rows.take(10).length && chart.length > 1) ...[
        d.section('Top ${chart.length}'),
        d.hbars(chart),
      ],
      d.section('Full table'),
      d.table(
        ['#', 'Name', 'Value', 'Details'],
        [
          for (final (i, r) in rows.indexed)
            ['${i + 1}', r.name, r.value, r.detail ?? ''],
        ],
        right: {2},
        flex: {0: .5, 1: 3, 2: 1.4, 3: 5},
        highlightRow: rows.isEmpty ? null : 0,
      ),
      if (note != null) d.note(note),
    ],
  );
}

// ----------------------------------------------------------------- player

/// A player's career: headline numbers, awards and results, batting,
/// bowling and fielding, recent-innings charts and the full match log.
Future<Uint8List> playerPdf(PlayerProfile p) async {
  final d = _Doc(await _Fonts.load());
  final s = p.s;
  final r = p.results;
  // Oldest first for the charts, last 20.
  final recent = p.lines.reversed.toList();
  final batRecent = recent.where((l) => l.batted).toList();
  final bowlRecent = recent.where((l) => l.bowled).toList();
  List<T> last20<T>(List<T> l) => l.length > 20 ? l.sublist(l.length - 20) : l;
  return d.build(
    kicker: 'Player profile',
    title: p.player.name,
    subtitle:
        '${s.matches} match${s.matches == 1 ? '' : 'es'} · ${s.innings} innings'
        '${p.potm > 0 ? ' · ${p.potm}x player of the match' : ''}',
    content: () => [
      d.tiles([
        ('Runs', '${s.runs}'),
        ('Wickets', '${s.wickets}'),
        ('Catches', '${s.catches}'),
        ('POTM', '${p.potm}'),
        if (r != null) ('Won', '${r.winPercent.toStringAsFixed(0)}%'),
      ]),
      if (r != null)
        d.note(
          'Two-innings results: ${r.played} played · ${r.won} won · '
          '${r.lost} lost${r.tied > 0 ? ' · ${r.tied} tied' : ''}',
        ),
      d.section('Batting'),
      d.facts([
        ('Innings', '${s.innings}'),
        ('Runs', '${s.runs}'),
        ('Highest', '${s.highest}'),
        ('Average', p.battingAvg),
        ('Strike rate', p.strikeRate),
        ('Balls faced', '${s.balls}'),
        ('Not outs', '${s.notOuts}'),
        ('4s / 6s', '${s.fours} / ${s.sixes}'),
        ('50s / 100s', '${p.fifties} / ${p.hundreds}'),
      ]),
      if (batRecent.any((l) => l.runs > 0)) ...[
        d.bars(
          caption: 'Runs in recent innings, oldest to latest (gold: 30+)',
          [
            for (final (i, l) in last20(batRecent).indexed)
              ('${i + 1}', l.runs),
          ],
          height: 80,
          gold: (i) => last20(batRecent)[i].runs >= 30,
        ),
      ],
      d.section('Bowling'),
      d.facts([
        ('Wickets', '${s.wickets}'),
        ('Overs', s.oversBowled),
        ('Best', s.bestBowling),
        ('Economy', p.economy),
        ('Average', p.bowlingAvg),
        ('Runs conceded', '${s.runsConceded}'),
        ('3W / 5W', '${p.threeW} / ${p.fiveW}'),
      ]),
      if (bowlRecent.any((l) => l.wickets > 0)) ...[
        d.bars(
          caption: 'Wickets in recent matches, oldest to latest (gold: 3+)',
          [
            for (final (i, l) in last20(bowlRecent).indexed)
              ('${i + 1}', l.wickets),
          ],
          height: 60,
          gold: (i) => last20(bowlRecent)[i].wickets >= 3,
        ),
      ],
      d.section('Fielding'),
      d.facts([
        ('Catches', '${s.catches}'),
        ('Run outs', '${s.runOuts}'),
        ('Stumpings', '${s.stumpings}'),
      ]),
      if (p.lines.isNotEmpty) ...[
        d.section('Match log'),
        d.table(
          ['Date', 'Match', 'Batting', 'Bowling', 'Field', 'Result', ''],
          [
            for (final l in p.lines)
              [
                '${l.match.createdAt.day}/${l.match.createdAt.month}/${l.match.createdAt.year % 100}',
                l.title,
                l.battingText,
                l.bowlingText,
                '${l.catches + l.runOuts + l.stumpings}',
                l.outcome ?? '-',
                p.potmMatchIds.contains(l.match.id) ? 'POTM' : '',
              ],
          ],
          flex: {0: 1.1, 1: 3.2, 2: 1.4, 3: 1.6, 4: .7, 5: .9, 6: .9},
          right: {4},
        ),
      ],
    ],
  );
}

// ---------------------------------------------------------------- overall

/// Everything on the stats screen in one report: totals, batting and
/// bowling leaderboards, records, awards, teams and player results.
Future<Uint8List> overallPdf(OverallStats o) async {
  final d = _Doc(await _Fonts.load());
  List<List<String>> top(List<LeaderEntry> l) => [
    for (final (i, e) in l.indexed)
      ['${i + 1}', o.nameOf(e.playerId), e.value, e.detail ?? ''],
  ];
  pw.Widget board(String title, List<LeaderEntry> l, {String? note}) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          d.section(title),
          if (l.isEmpty)
            pw.Text('No entries yet.', style: d.small)
          else
            d.table(
              ['#', 'Player', 'Value', 'Details'],
              top(l),
              right: {2},
              flex: {0: .5, 1: 3, 2: 1.4, 3: 4},
              highlightRow: 0,
            ),
          if (note != null) d.note(note),
        ],
      );
  final batters = o.batters, bowlers = o.bowlers;
  final qualified = o.results.where((r) => r.played >= 10).toList()
    ..sort((a, b) {
      final c = b.winPercent.compareTo(a.winPercent);
      return c != 0 ? c : b.played.compareTo(a.played);
    });
  return d.build(
    kicker: 'Stats report',
    title: 'Overall stats',
    subtitle: o.subtitle,
    content: () => [
      d.tiles([
        ('Matches', '${o.matches}'),
        ('Runs', '${o.runs}'),
        ('Wickets', '${o.wickets}'),
        ('Fours', '${o.fours}'),
        ('Sixes', '${o.sixes}'),
      ]),
      if (o.potmLeaders.isNotEmpty)
        d.award(
          'Most player of the match awards',
          o.potmLeaders.first.$1,
          '${o.potmLeaders.first.$2} award${o.potmLeaders.first.$2 == 1 ? '' : 's'}',
        ),
      if (o.mostRuns.length > 1) ...[
        d.section('Most runs · top 10'),
        d.hbars([
          for (final e in o.mostRuns.take(10))
            (o.nameOf(e.playerId), num.tryParse(e.value) ?? 0, e.value),
        ]),
      ],
      if (o.mostWickets.length > 1) ...[
        d.section('Most wickets · top 10'),
        d.hbars([
          for (final e in o.mostWickets.take(10))
            (o.nameOf(e.playerId), num.tryParse(e.value) ?? 0, e.value),
        ]),
      ],
      d.section('Batting'),
      if (batters.isEmpty)
        pw.Text('Nobody has batted yet.', style: d.small)
      else
        d.table(
          ['#', 'Player', 'M', 'Inn', 'Runs', 'HS', 'Avg', 'SR', '4s', '6s'],
          [
            for (final (i, p) in batters.indexed)
              [
                '${i + 1}',
                p.name,
                '${p.stats.matches}',
                '${p.stats.innings}',
                '${p.stats.runs}',
                '${p.stats.highest}',
                p.stats.battingAverage?.toStringAsFixed(1) ?? '-',
                p.stats.balls == 0
                    ? '-'
                    : p.stats.strikeRate.toStringAsFixed(0),
                '${p.stats.fours}',
                '${p.stats.sixes}',
              ],
          ],
          right: {2, 3, 4, 5, 6, 7, 8, 9},
          flex: {
            0: .5,
            1: 3,
            2: .7,
            3: .7,
            4: .9,
            5: .8,
            6: .9,
            7: .9,
            8: .7,
            9: .7,
          },
          highlightRow: 0,
        ),
      d.section('Bowling'),
      if (bowlers.isEmpty)
        pw.Text('Nobody has bowled yet.', style: d.small)
      else
        d.table(
          ['#', 'Player', 'Overs', 'Wkts', 'Runs', 'Best', 'Econ', 'Avg'],
          [
            for (final (i, p) in bowlers.indexed)
              [
                '${i + 1}',
                p.name,
                p.stats.oversBowled,
                '${p.stats.wickets}',
                '${p.stats.runsConceded}',
                p.stats.bestBowling,
                p.stats.economy.toStringAsFixed(2),
                p.stats.bowlingAverage?.toStringAsFixed(1) ?? '-',
              ],
          ],
          right: {2, 3, 4, 5, 6, 7},
          flex: {0: .5, 1: 3, 2: .9, 3: .8, 4: .8, 5: .9, 6: .9, 7: .9},
          highlightRow: 0,
        ),
      board('Highest scores', o.highestScores),
      board('Best bowling figures', o.bestBowling),
      board('Most fielding dismissals', o.fielding),
      board('Most sixes', o.mostSixes),
      if (o.potmLeaders.isNotEmpty) ...[
        d.section('Player of the match awards'),
        d.table(
          ['#', 'Player', 'Awards'],
          [
            for (final (i, (n, c)) in o.potmLeaders.indexed)
              ['${i + 1}', n, '$c'],
          ],
          right: {2},
          flex: {0: .5, 1: 6, 2: 1},
          highlightRow: 0,
        ),
      ],
      d.section('Teams'),
      if (o.teams.isEmpty)
        pw.Text('No two-innings matches yet.', style: d.small)
      else
        d.table(
          ['#', 'Team', 'Played', 'Won', 'Lost', 'Tied', 'Win %'],
          [
            for (final (i, t) in o.teams.indexed)
              [
                '${i + 1}',
                t.name,
                '${t.played}',
                '${t.won}',
                '${t.lost}',
                '${t.tied}',
                '${t.winPercent.toStringAsFixed(0)}%',
              ],
          ],
          right: {2, 3, 4, 5, 6},
          flex: {0: .5, 1: 4, 2: 1, 3: 1, 4: 1, 5: 1, 6: 1},
          highlightRow: 0,
        ),
      d.section('Player results · minimum 10 matches'),
      if (qualified.isEmpty)
        pw.Text('Nobody has played 10 two-innings matches yet.', style: d.small)
      else
        d.table(
          ['#', 'Player', 'Played', 'Won', 'Lost', 'Tied', 'Win %'],
          [
            for (final (i, r) in qualified.indexed)
              [
                '${i + 1}',
                r.name,
                '${r.played}',
                '${r.won}',
                '${r.lost}',
                '${r.tied}',
                '${r.winPercent.toStringAsFixed(0)}%',
              ],
          ],
          right: {2, 3, 4, 5, 6},
          flex: {0: .5, 1: 4, 2: 1, 3: 1, 4: 1, 5: 1, 6: 1},
          highlightRow: 0,
        ),
      d.note(
        'Two-innings matches only for team and player results. Super overs '
        'are not included in records. Player of the match uses impact points.',
      ),
    ],
  );
}
