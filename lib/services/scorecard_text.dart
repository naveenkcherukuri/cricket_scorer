import '../models/match.dart';
import 'awards.dart';
import 'match_stats.dart';

const _months = [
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

/// A plain-text scorecard that reads well in a chat message: result, then
/// each innings with its batting, extras, fall of wickets and bowling.
String scorecardText(CricketMatch m) {
  final d = m.createdAt;
  final out = StringBuffer()
    ..writeln(
      '🏏 ${m.teamName(m.teamAId)} vs ${m.teamName(m.teamBId)} · '
      '${d.day} ${_months[d.month - 1]} ${d.year}',
    )
    ..writeln(liveStatus(m) ?? 'Match not started');
  if (m.isComplete) {
    if (playerOfTheMatch(m) case final p?) {
      out.writeln('⭐ Player of the match: ${p.name} (${p.summary})');
    }
  }
  if (m.tossText != null) out.writeln(m.tossText);
  if (m.commonPlayerText != null) out.writeln(m.commonPlayerText);

  for (final inn in m.innings.where(
    (i) => i.hasStarted || i.balls.isNotEmpty,
  )) {
    out
      ..writeln()
      ..writeln(
        '${inningsTitle(m, inn)}: ${inn.totalRuns}/${inn.wickets} '
        '(${inn.oversText} ov)',
      );
    for (final f in inn.batterFigures.values) {
      final notOut = !f.isOut;
      out.writeln(
        '  ${m.scorecardName(f.playerId)} ${f.runs}${notOut ? '*' : ''} '
        '(${f.balls}) · ${dismissalText(m, f)}',
      );
    }
    out.writeln('  ${inn.extrasText}');
    final fow = InningsStats(m, inn).fallOfWickets;
    if (fow.isNotEmpty) {
      out.writeln(
        '  FoW: ${fow.map((w) => '${w.score}-${w.number} (${m.playerName(w.batterId)}, ${w.overs})').join(', ')}',
      );
    }
    final bowling = inn.bowlerFigures.values.where(
      (f) => f.balls > 0 || f.runs > 0,
    );
    if (bowling.isNotEmpty) {
      out.writeln('  Bowling:');
      for (final f in bowling) {
        out.writeln(
          '  ${m.scorecardName(f.playerId)} ${f.overs}-${f.maidens}-${f.runs}-${f.wickets}',
        );
      }
    }
  }
  return out.toString().trimRight();
}
