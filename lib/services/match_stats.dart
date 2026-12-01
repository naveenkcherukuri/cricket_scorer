import '../models/match.dart';

/// "3.4" style position of a delivery: the over it falls in and its ball
/// number. Extras share the number of the legal ball that follows them, as
/// scorecards and commentary conventionally show.
String ballPosition(int legalBefore) =>
    '${legalBefore ~/ 6}.${legalBefore % 6 + 1}';

class FallOfWicket {
  final int number;
  final int score;
  final String overs;
  final String batterId;
  const FallOfWicket(this.number, this.score, this.overs, this.batterId);
}

class Partnership {
  final String batterA;
  final String? batterB;
  int runs = 0, balls = 0, runsA = 0, runsB = 0;

  /// Why it ended: 'wicket', 'retired', or null while unbroken.
  String? endedBy;
  Partnership(this.batterA, this.batterB);
}

class OverSummary {
  /// 1-based over number.
  final int number;
  final String bowlerId;
  final List<Ball> balls;
  int runs = 0, wickets = 0;

  /// Innings score and wickets once the over ended (or so far).
  int scoreAfter = 0, wicketsAfter = 0;
  bool complete = false;
  OverSummary(this.number, this.bowlerId, this.balls);

  /// Everyone who bowled in this over, in order (two when one finished
  /// it for another).
  List<String> get bowlerIds => {
    for (final b in balls)
      if (!b.retired && b.bowlerId.isNotEmpty) b.bowlerId,
  }.toList();

  /// "Dev", or "Dev & Eve" for a shared over.
  String bowlersText(CricketMatch m) => bowlerIds.isEmpty
      ? m.playerName(bowlerId)
      : bowlerIds.map(m.playerName).join(' & ');

  /// A shared over is nobody's maiden.
  bool get isMaiden => complete && runs == 0 && bowlerIds.length <= 1;
}

/// One commentary line: a delivery (or retirement), or an over-end summary.
class CommentaryItem {
  final String position;
  final Ball? ball;
  final OverSummary? overEnd;
  final String text;

  /// A line between balls, e.g. a bowler change mid-over.
  final bool note;
  const CommentaryItem({
    required this.position,
    required this.text,
    this.ball,
    this.overEnd,
    this.note = false,
  });
}

/// Derived, display-ready analysis of one innings. Cheap enough to rebuild
/// on every frame of a live match.
class InningsStats {
  final CricketMatch match;
  final Innings innings;
  final List<FallOfWicket> fallOfWickets = [];
  final List<Partnership> partnerships = [];
  final List<OverSummary> overs = [];
  int dots = 0, fours = 0, sixes = 0;

  InningsStats(this.match, this.innings) {
    _build();
  }

  int get boundaryRuns => fours * 4 + sixes * 6;
  int get legalBalls => innings.legalBalls;
  double get dotPercent => legalBalls == 0 ? 0 : dots * 100 / legalBalls;
  double get boundaryPercent =>
      innings.totalRuns == 0 ? 0 : boundaryRuns * 100 / innings.totalRuns;

  /// Cumulative score at the end of each over (index 0 = after over 1).
  List<int> get worm => [for (final o in overs) o.scoreAfter];

  void _build() {
    var legal = 0, score = 0, wkts = 0;
    Partnership? p;
    OverSummary? over;
    for (final b in innings.balls) {
      if (b.retired) {
        // A retirement ends the stand without a wicket.
        if (p != null) partnerships.add(p..endedBy = 'retired');
        p = null;
        continue;
      }
      if (over == null || over.complete) {
        over = OverSummary(legal ~/ 6 + 1, b.bowlerId, []);
        overs.add(over);
      }
      over.balls.add(b);
      p ??= Partnership(b.strikerId, b.nonStrikerId);
      p.runs += b.totalRuns;
      if (b.isLegal) p.balls++;
      if (b.strikerId == p.batterA) {
        p.runsA += b.batRuns;
      } else {
        p.runsB += b.batRuns;
      }
      score += b.totalRuns;
      over.runs += b.totalRuns;
      if (b.isLegal && b.totalRuns == 0) dots++;
      if (b.isFour) fours++;
      if (b.isSix) sixes++;
      if (b.isLegal) legal++;
      if (b.wicket != null) {
        wkts++;
        over.wickets++;
        fallOfWickets.add(
          FallOfWicket(
            wkts,
            score,
            // Same notation as the commentary: the sixth legal ball is
            // "0.6", and a wicket off a wide/no-ball is the ball being bowled.
            ballPosition(b.isLegal ? legal - 1 : legal),
            b.outBatterId!,
          ),
        );
        partnerships.add(p..endedBy = 'wicket');
        p = null;
      }
      over.scoreAfter = score;
      over.wicketsAfter = wkts;
      if (b.isLegal && legal % 6 == 0) over.complete = true;
    }
    if (p != null) partnerships.add(p); // unbroken
  }
}

/// Ball-by-ball commentary for an innings, newest first, with an over-end
/// summary after each completed over.
List<CommentaryItem> commentary(CricketMatch m, Innings inn) {
  final stats = InningsStats(m, inn);
  final items = <CommentaryItem>[];
  var legal = 0;
  var overIndex = 0;
  String? overBowler; // who was bowling this over, until a change
  for (final (i, b) in inn.balls.indexed) {
    final pos = ballPosition(legal);
    if (!b.retired && b.bowlerId.isNotEmpty) {
      if (overBowler != null && overBowler != b.bowlerId && legal % 6 != 0) {
        items.add(
          CommentaryItem(
            position: pos,
            note: true,
            text:
                '${m.playerName(b.bowlerId)} comes on to finish the over '
                'for ${m.playerName(overBowler)}',
          ),
        );
      }
      overBowler = b.bowlerId;
    }
    items.add(CommentaryItem(position: pos, ball: b, text: describeBall(b, m)));
    if (b.isLegal) {
      legal++;
      if (legal % 6 == 0) overBowler = null;
      if (legal % 6 == 0 && overIndex < stats.overs.length) {
        final o = stats.overs[overIndex++];
        if (o.complete) {
          // Figures at the end of this over, not the bowler's final ones.
          final figs = inn.bowlerFiguresUpTo(i + 1);
          final bowling = [
            for (final id in o.bowlerIds)
              if (figs[id] case final bf?)
                '${m.playerName(id)} ${bf.overs}-${bf.maidens}-${bf.runs}-${bf.wickets}',
          ].join(', ');
          items.add(
            CommentaryItem(
              position: '${o.number}',
              overEnd: o,
              text:
                  'End of over ${o.number}: ${o.runs} run${o.runs == 1 ? '' : 's'}'
                  '${o.wickets > 0 ? ', ${o.wickets} wkt${o.wickets == 1 ? '' : 's'}' : ''}'
                  ' · ${m.teamName(inn.battingTeamId)} ${o.scoreAfter}/${o.wicketsAfter}'
                  '${bowling.isEmpty ? '' : ' · $bowling'}',
            ),
          );
        }
      }
    }
  }
  return items.reversed.toList();
}

/// Short label for an innings in tabs and headers: "Lions", or
/// "Super Over 1 · Tigers".
/// "c Ann b Dev", "run out", "retired hurt" or "not out".
String dismissalText(CricketMatch m, BatterFigures f) {
  if (f.isOut) {
    return m.howOut(
      f.dismissal!,
      f.dismissedByBowlerId,
      fielderId: f.caughtById,
    );
  }
  if (f.retiredHurt) return 'retired hurt';
  return 'not out';
}

String inningsTitle(CricketMatch m, Innings inn) {
  final round = m.superOverRoundOf(inn);
  final team = m.teamName(inn.battingTeamId);
  return round == null ? team : 'Super Over $round · $team';
}

/// One-line live status: chase equation, innings break or result.
String? liveStatus(CricketMatch m) {
  if (m.result != null) return m.result;
  final inn = m.currentInnings;
  if (inn == null) return null;
  if (inn.isComplete && m.canStartNextInnings) {
    return 'Innings break';
  }
  if (inn.target != null && inn.hasStarted) {
    final need = inn.runsRequired!;
    final balls = inn.ballsRemaining;
    return '${m.teamName(inn.battingTeamId)} need $need run${need == 1 ? '' : 's'}'
        ' from $balls ball${balls == 1 ? '' : 's'}';
  }
  if (!inn.hasStarted) return '${m.teamName(inn.battingTeamId)} to bat';
  return '${m.teamName(inn.battingTeamId)} batting · CRR ${inn.runRate.toStringAsFixed(2)}';
}

/// One-line commentary for a delivery, e.g. "FOUR by Ann".
String describeBall(Ball b, CricketMatch m) {
  if (b.retired) {
    final nb = b.newBatterId;
    return '${m.playerName(b.outBatterId!)} retired hurt'
        '${nb == null ? '' : ', ${m.playerName(nb)} comes in'}';
  }
  final striker = m.playerName(b.strikerId);
  if (b.wicket != null) {
    final out = m.playerName(b.outBatterId!);
    final how = m.howOut(b.wicket!, b.bowlerId, fielderId: b.fielderId);
    return 'WICKET! $out $how';
  }
  switch (b.extra) {
    case ExtraType.wide:
      return 'Wide${b.runs > 0 ? ' + ${b.runs} more' : ''}';
    case ExtraType.noBall:
      return 'No ball${b.runs > 0 ? ', $striker took ${b.runs}' : ''}';
    case ExtraType.bye:
      return b.runs == 4
          ? 'FOUR byes'
          : '${b.runs} bye${b.runs == 1 ? '' : 's'}';
    case ExtraType.legBye:
      return b.runs == 4
          ? 'FOUR leg byes'
          : '${b.runs} leg bye${b.runs == 1 ? '' : 's'}';
    case ExtraType.none:
      if (b.runs == 4) return 'FOUR by $striker';
      if (b.runs == 6) return 'SIX by $striker';
      if (b.runs == 0) return 'Dot ball';
      return '$striker ${b.declared ? 'declared' : 'ran'} ${b.runs}';
  }
}
