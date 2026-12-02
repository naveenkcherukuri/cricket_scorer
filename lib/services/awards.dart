import '../models/match.dart';
import 'records.dart';

/// Impact points for one player's part in one match (main innings only, as
/// in [Records]). A simple, transparent formula so the award can be
/// explained on the field:
///
/// * Batting: 1 per run, +1 per four, +2 per six, +8 for a 30, +16 for a
///   50 (instead of the 30), and from 6 balls faced half a point per run
///   scored above (or below) a run a ball.
/// * Bowling: 20 per wicket, +8 for three wickets, +16 for five (instead of
///   the three), and from one over bowled a point per run conceded below
///   (or above) six an over.
/// * Fielding: 8 per catch or run out, 10 per stumping.
double impactPoints(PlayerMatchLine l) {
  var p = 0.0;
  if (l.batted) {
    p += l.runs + l.fours + l.sixes * 2;
    if (l.runs >= 50) {
      p += 16;
    } else if (l.runs >= 30) {
      p += 8;
    }
    if (l.balls >= 6) p += (l.runs - l.balls) / 2;
  }
  if (l.bowled) {
    p += l.wickets * 20;
    if (l.wickets >= 5) {
      p += 16;
    } else if (l.wickets >= 3) {
      p += 8;
    }
    if (l.ballsBowled >= 6) p += l.ballsBowled - l.runsConceded;
  }
  p += (l.catches + l.runOuts) * 8 + l.stumpings * 10;
  return p;
}

/// One player's combined figures over one or more matches, with their
/// impact points. A player on both sides of a match has their two parts
/// added together.
class Performance {
  final String playerId;
  String name;
  int matches = 0, wins = 0;
  bool batted = false, out = false, bowled = false;
  int runs = 0, balls = 0, fours = 0, sixes = 0;
  int wickets = 0, runsConceded = 0, ballsBowled = 0;
  int catches = 0, runOuts = 0, stumpings = 0;
  double points = 0;

  Performance(this.playerId, this.name);

  int get dismissals => catches + runOuts + stumpings;

  void _add(PlayerMatchLine l) {
    batted |= l.batted;
    out |= l.out;
    bowled |= l.bowled;
    runs += l.runs;
    balls += l.balls;
    fours += l.fours;
    sixes += l.sixes;
    wickets += l.wickets;
    runsConceded += l.runsConceded;
    ballsBowled += l.ballsBowled;
    catches += l.catches;
    runOuts += l.runOuts;
    stumpings += l.stumpings;
    points += impactPoints(l);
  }

  /// "45* (30) · 2/18 · 1 ct": only the parts they played.
  String get summary {
    final parts = <String>[
      if (batted) '$runs${out || matches > 1 ? '' : '*'} ($balls)',
      if (bowled) '$wickets/$runsConceded',
      if (catches > 0) '$catches ct',
      if (runOuts > 0) '$runOuts ro',
      if (stumpings > 0) '$stumpings st',
    ];
    return parts.isEmpty ? '-' : parts.join(' · ');
  }

  String get pointsText => points.toStringAsFixed(points % 1 == 0 ? 0 : 1);
}

/// Best first: most points, then a player on the winning side, then most
/// runs plus wickets, then name (so the result never depends on order).
int _better(Performance a, Performance b) {
  var c = b.points.compareTo(a.points);
  if (c != 0) return c;
  c = b.wins.compareTo(a.wins);
  if (c != 0) return c;
  c = (b.runs + b.wickets * 20).compareTo(a.runs + a.wickets * 20);
  if (c != 0) return c;
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

/// Everyone's combined performance across [matches], best first. Names
/// come from the newest match a player appears in.
List<Performance> rankPerformances(Iterable<CricketMatch> matches) {
  final list = matches.toList();
  final byId = <String, Performance>{};
  // Records walks oldest first, so the last name seen is the newest.
  final seenIn = <String, Set<String>>{};
  for (final l in Records(list).lines) {
    final m = l.match;
    final p = byId.putIfAbsent(
      l.playerId,
      () => Performance(l.playerId, m.playerName(l.playerId)),
    )..name = m.playerName(l.playerId);
    if (seenIn.putIfAbsent(l.playerId, () => {}).add(m.id)) {
      p.matches++;
      final w = m.winnerTeamId;
      if (w != null && w == l.teamId && !m.isCommon(l.playerId)) p.wins++;
    }
    p._add(l);
  }
  // Players who were picked but did nothing aren't contenders.
  return byId.values
      .where((p) => p.batted || p.bowled || p.dismissals > 0)
      .toList()
    ..sort(_better);
}

/// Player of the match: the best impact over the main innings, or null
/// before anyone has batted or bowled. Not cached: a finished live match
/// can still be undone and rescored.
Performance? playerOfTheMatch(CricketMatch m) {
  final ranked = rankPerformances([m]);
  return ranked.isEmpty ? null : ranked.first;
}

/// The calendar day a match was played, in the phone's time zone.
DateTime dayOf(CricketMatch m) {
  final d = m.createdAt.toLocal();
  return DateTime(d.year, d.month, d.day);
}

/// One day of match history with its combined stats.
class DaySummary {
  final DateTime day;

  /// Newest first, as in history.
  final List<CricketMatch> matches;
  DaySummary(this.day, this.matches);

  late final List<Performance> ranking = rankPerformances(matches);

  /// Player of the day: the most impact across the day's matches.
  Performance? get playerOfTheDay => ranking.isEmpty ? null : ranking.first;

  late final int runs = _sum((i) => i.totalRuns);
  late final int wickets = _sum((i) => i.wickets);
  late final int fours = _sum(
    (i) => i.balls.where((b) => !b.retired && b.isFour).length,
  );
  late final int sixes = _sum(
    (i) => i.balls.where((b) => !b.retired && b.isSix).length,
  );

  int _sum(int Function(Innings) f) =>
      matches.fold(0, (s, m) => s + m.mainInnings.fold(0, (t, i) => t + f(i)));

  /// Most runs on the day (ties: fewer balls).
  Performance? get topScorer {
    final l = ranking.where((p) => p.runs > 0).toList()
      ..sort((a, b) {
        final r = b.runs.compareTo(a.runs);
        return r != 0 ? r : a.balls.compareTo(b.balls);
      });
    return l.isEmpty ? null : l.first;
  }

  /// Most wickets on the day (ties: fewer runs conceded).
  Performance? get topWicketTaker {
    final l = ranking.where((p) => p.wickets > 0).toList()
      ..sort((a, b) {
        final w = b.wickets.compareTo(a.wickets);
        return w != 0 ? w : a.runsConceded.compareTo(b.runsConceded);
      });
    return l.isEmpty ? null : l.first;
  }
}

/// [history] (newest first) grouped by calendar day, newest day first.
List<DaySummary> groupByDay(List<CricketMatch> history) {
  final byDay = <DateTime, List<CricketMatch>>{};
  for (final m in history) {
    byDay.putIfAbsent(dayOf(m), () => []).add(m);
  }
  final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  return [for (final d in days) DaySummary(d, byDay[d]!)];
}

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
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

/// "Today", "Yesterday", or "Sat, 28 Nov 2026".
String dayLabel(DateTime day, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  if (day == today) return 'Today';
  if (day == DateTime(n.year, n.month, n.day - 1)) return 'Yesterday';
  return fullDate(day);
}

/// "Sat, 28 Nov 2026".
String fullDate(DateTime day) =>
    '${_weekdays[day.weekday - 1]}, ${day.day} ${_months[day.month - 1]} ${day.year}';

/// A plain-text day summary that reads well in a chat message.
String dayText(DaySummary d) {
  final n = d.matches.length;
  final out = StringBuffer()
    ..writeln('🏏 Match day · ${fullDate(d.day)}')
    ..writeln(
      '$n match${n == 1 ? '' : 'es'} · ${d.runs} runs · ${d.wickets} wkts · '
      '${d.fours} fours · ${d.sixes} sixes',
    );
  if (d.playerOfTheDay case final p?) {
    out.writeln('⭐ Player of the day: ${p.name} (${p.summary})');
  }
  if (d.topScorer case final p?) {
    out.writeln('Most runs: ${p.name} ${p.runs} (${p.balls})');
  }
  if (d.topWicketTaker case final p?) {
    out.writeln('Most wickets: ${p.name} ${p.wickets}/${p.runsConceded}');
  }
  out
    ..writeln()
    ..writeln('Results');
  // Oldest first reads as the day unfolded.
  for (final m in d.matches.reversed) {
    out.writeln(
      '• ${m.teamName(m.teamAId)} vs ${m.teamName(m.teamBId)}: '
      '${m.result ?? 'Unfinished'}',
    );
  }
  return out.toString().trimRight();
}
