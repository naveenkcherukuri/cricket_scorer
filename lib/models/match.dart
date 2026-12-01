/// New values must be appended: the index is stored in saved matches.
enum ExtraType { none, wide, noBall, bye, legBye }

extension ExtraTypeX on ExtraType {
  /// Byes and leg byes: a legal ball, runs not off the bat and not against
  /// the bowler.
  bool get isBye => this == ExtraType.bye || this == ExtraType.legBye;
}

enum WicketType { bowled, caught, lbw, stumped, runOut, hitWicket }

enum MatchType { twoInnings, chaseTarget, singleInnings }

extension WicketTypeLabel on WicketType {
  String get label => switch (this) {
    WicketType.bowled => 'Bowled',
    WicketType.caught => 'Caught',
    WicketType.lbw => 'LBW',
    WicketType.stumped => 'Stumped',
    WicketType.runOut => 'Run out',
    WicketType.hitWicket => 'Hit wicket',
  };
}

extension MatchTypeLabel on MatchType {
  String get label => switch (this) {
    MatchType.twoInnings => 'Two innings (both teams bat)',
    MatchType.chaseTarget => 'Chase a set target',
    MatchType.singleInnings => 'Single innings, no target',
  };
}

/// One delivery (or one wicket event) recorded in an innings.
///
/// [strikerId], [nonStrikerId] and [bowlerId] are captured *before* the ball
/// so that undo can restore the crease exactly. [nonStrikerId] is null when
/// the last batter is batting alone.
class Ball {
  final String strikerId;
  final String? nonStrikerId;
  final String bowlerId;

  /// Runs scored apart from the automatic 1-run penalty of a wide / no-ball.
  /// For [ExtraType.none] and [ExtraType.noBall] these are runs off the bat.
  /// For a wide, bye or leg bye they are extras taken by running (or a
  /// boundary).
  final int runs;
  final ExtraType extra;

  /// A "declared" run: credited like a normal run but the batters do not
  /// cross.
  final bool declared;
  final WicketType? wicket;
  final String? outBatterId;

  /// Batter who replaced [outBatterId]; null when no batter was left.
  final String? newBatterId;

  /// Fielder who took the catch, when recorded (optional).
  final String? fielderId;

  /// Not a delivery: [outBatterId] retired hurt (not out) and [newBatterId],
  /// if any, came in at their end. Such an event scores nothing, is no ball
  /// faced or bowled, and only exists so undo, sync and commentary see it in
  /// order with the deliveries. [bowlerId] is empty when it happened between
  /// overs.
  final bool retired;

  /// Wickets where a fielder can be named: caught, run out, stumped.
  static bool takesFielder(WicketType? w) =>
      w == WicketType.caught ||
      w == WicketType.runOut ||
      w == WicketType.stumped;

  const Ball({
    required this.strikerId,
    required this.nonStrikerId,
    required this.bowlerId,
    this.runs = 0,
    this.extra = ExtraType.none,
    this.declared = false,
    this.wicket,
    this.outBatterId,
    this.newBatterId,
    this.fielderId,
    this.retired = false,
  });

  bool get isLegal =>
      !retired && extra != ExtraType.wide && extra != ExtraType.noBall;
  int get penalty =>
      (extra == ExtraType.wide || extra == ExtraType.noBall) ? 1 : 0;
  int get batRuns =>
      (extra == ExtraType.none || extra == ExtraType.noBall) ? runs : 0;
  int get totalRuns => runs + penalty;

  /// Byes and leg byes are not charged to the bowler.
  int get bowlerRuns => extra.isBye ? 0 : totalRuns;
  bool get countsAsBallFaced => !retired && extra != ExtraType.wide;

  /// A wicket or a retirement: either ends the current partnership.
  bool get endsPartnership => wicket != null || retired;

  /// Batters cross on odd completed runs unless the run was declared.
  bool get rotatesStrike => runs.isOdd && !declared;
  bool get isBowlerWicket => wicket != null && wicket != WicketType.runOut;
  bool get isFour => batRuns == 4;
  bool get isSix => batRuns == 6;

  /// Short label for the "this over" strip, e.g. "4", "1D", "Wd", "Nb+2", "W".
  String get label {
    if (retired) return 'RH';
    final w = wicket != null ? 'W' : '';
    final d = declared ? 'D' : '';
    switch (extra) {
      case ExtraType.none:
        return w.isNotEmpty ? (runs > 0 ? '$w+$runs$d' : w) : '$runs$d';
      case ExtraType.wide:
        return 'Wd${runs > 0 ? '+$runs' : ''}$w';
      case ExtraType.noBall:
        return 'Nb${runs > 0 ? '+$runs$d' : ''}$w';
      case ExtraType.bye:
        return '${runs}b$w';
      case ExtraType.legBye:
        return '${runs}lb$w';
    }
  }

  /// [label] in words, for screen readers.
  String get spokenLabel {
    if (retired) return 'retired hurt';
    String runsWord(int r) => '$r run${r == 1 ? '' : 's'}';
    final base = switch (extra) {
      ExtraType.none =>
        isSix
            ? 'six'
            : isFour
            ? 'four'
            : runs == 0
            ? (wicket != null ? '' : 'dot ball')
            : '${runsWord(runs)}${declared ? ' declared' : ''}',
      ExtraType.wide => 'wide${runs > 0 ? ' plus ${runsWord(runs)}' : ''}',
      ExtraType.noBall => 'no ball${runs > 0 ? ' plus ${runsWord(runs)}' : ''}',
      ExtraType.bye => '$runs bye${runs == 1 ? '' : 's'}',
      ExtraType.legBye => '$runs leg bye${runs == 1 ? '' : 's'}',
    };
    if (wicket == null) return base;
    return base.isEmpty ? 'wicket' : '$base, wicket';
  }

  Map<String, dynamic> toJson() => {
    's': strikerId,
    'n': nonStrikerId,
    'b': bowlerId,
    'r': runs,
    'e': extra.index,
    'd': declared,
    'w': wicket?.index,
    'o': outBatterId,
    'nb': newBatterId,
    'f': ?fielderId,
    if (retired) 'rt': true,
  };

  factory Ball.fromJson(Map<String, dynamic> j) => Ball(
    strikerId: j['s'],
    nonStrikerId: j['n'],
    bowlerId: j['b'],
    runs: j['r'] ?? 0,
    extra: ExtraType.values.elementAtOrNull(j['e'] ?? 0) ?? ExtraType.none,
    declared: j['d'] ?? false,
    wicket: j['w'] == null ? null : WicketType.values[j['w']],
    outBatterId: j['o'],
    newBatterId: j['nb'],
    fielderId: j['f'],
    retired: j['rt'] ?? false,
  );
}

class BatterFigures {
  final String playerId;
  int runs = 0, balls = 0, fours = 0, sixes = 0;
  WicketType? dismissal;
  String? dismissedByBowlerId;

  /// Catcher, when the dismissal was caught and the fielder was recorded.
  /// The fielder named in the dismissal: catcher, run-out fielder or
  /// wicketkeeper (stumping).
  String? caughtById;
  bool atCrease = false;

  /// Retired hurt and not (yet) back at the crease. Counts as not out.
  bool retiredHurt = false;
  BatterFigures(this.playerId);

  bool get isOut => dismissal != null;
  double get strikeRate => balls == 0 ? 0 : runs * 100 / balls;
}

class BowlerFigures {
  final String playerId;
  int balls = 0, runs = 0, wickets = 0, maidens = 0;
  BowlerFigures(this.playerId);

  String get overs => '${balls ~/ 6}.${balls % 6}';
  double get economy => balls == 0 ? 0 : runs * 6 / balls;
}

class Innings {
  final String battingTeamId;
  final String bowlingTeamId;
  final List<String> battingPlayerIds;
  final List<String> bowlingPlayerIds;
  final int maxOvers;

  /// A one-over eliminator after a tied match. Its figures are not part of
  /// career stats.
  final bool isSuperOver;

  /// Wickets that end the innings when lower than the side's size (2 in a
  /// super over). Null means every batter must be out.
  final int? wicketLimit;

  /// Runs needed to win (i.e. innings ends once total >= target). Null when
  /// there is nothing to chase.
  final int? target;

  final List<Ball> balls;

  /// Every batter who has come to the crease, in order.
  final List<String> battingOrder;

  String? strikerId;
  String? nonStrikerId;

  /// Null between overs until the next bowler is chosen.
  String? bowlerId;

  bool closed;

  /// Bowlers retired hurt who may not bowl again this innings.
  final Set<String> barredBowlerIds;

  /// The last bowler change, while it can still be undone on its own (no
  /// ball since): who was replaced, at what ball count, and whether they
  /// were barred by it.
  String? replacedBowlerId;
  int? replacedAt;
  bool replacedBarred;

  Innings({
    required this.battingTeamId,
    required this.bowlingTeamId,
    required this.battingPlayerIds,
    required this.bowlingPlayerIds,
    required this.maxOvers,
    this.target,
    this.isSuperOver = false,
    this.wicketLimit,
    List<Ball>? balls,
    List<String>? battingOrder,
    this.strikerId,
    this.nonStrikerId,
    this.bowlerId,
    this.closed = false,
    Set<String>? barredBowlerIds,
    this.replacedBowlerId,
    this.replacedAt,
    this.replacedBarred = false,
  }) : balls = balls ?? [],
       battingOrder = battingOrder ?? [],
       barredBowlerIds = barredBowlerIds ?? {};

  // ---------------------------------------------------------------- totals

  int get totalRuns => balls.fold(0, (s, b) => s + b.totalRuns);
  int get wickets => balls.where((b) => b.wicket != null).length;
  int get legalBalls => balls.where((b) => b.isLegal).length;

  /// Single batting is allowed: the side is all out only once every batter
  /// has been dismissed.
  int get maxWickets {
    final all = battingPlayerIds.length;
    final limit = wicketLimit;
    return limit != null && limit < all ? limit : all;
  }

  String get oversText => '${legalBalls ~/ 6}.${legalBalls % 6}';
  double get runRate => legalBalls == 0 ? 0 : totalRuns * 6 / legalBalls;
  int get ballsRemaining => maxOvers * 6 - legalBalls;
  int? get runsRequired => target == null ? null : target! - totalRuns;

  int get wides => balls
      .where((b) => b.extra == ExtraType.wide)
      .fold(0, (s, b) => s + b.totalRuns);
  int get noBalls => balls
      .where((b) => b.extra == ExtraType.noBall)
      .fold(0, (s, b) => s + b.penalty);
  int get byes => balls
      .where((b) => b.extra == ExtraType.bye)
      .fold(0, (s, b) => s + b.runs);
  int get legByes => balls
      .where((b) => b.extra == ExtraType.legBye)
      .fold(0, (s, b) => s + b.runs);
  int get extras => wides + noBalls + byes + legByes;

  /// e.g. "Extras 7 (b 2, lb 1, wd 3, nb 1)"; byes only shown when present.
  String get extrasText {
    final parts = [
      if (byes > 0) 'b $byes',
      if (legByes > 0) 'lb $legByes',
      'wd $wides',
      'nb $noBalls',
    ];
    return 'Extras $extras (${parts.join(', ')})';
  }

  /// Runs added since the last wicket (or since the innings began).
  int get partnershipRuns {
    var r = 0;
    for (final b in balls.reversed) {
      if (b.endsPartnership) break;
      r += b.totalRuns;
    }
    return r;
  }

  /// Legal balls since the last wicket (or since the innings began).
  int get partnershipBalls {
    var n = 0;
    for (final b in balls.reversed) {
      if (b.endsPartnership) break;
      if (b.isLegal) n++;
    }
    return n;
  }

  /// Highest scorer so far, or null before anyone has faced a ball.
  BatterFigures? get topScorer {
    final fs = batterFigures.values.where((f) => f.balls > 0).toList()
      ..sort((a, b) => b.runs.compareTo(a.runs));
    return fs.isEmpty ? null : fs.first;
  }

  /// Best bowler so far (most wickets, then fewest runs), or null.
  BowlerFigures? get topBowler {
    final fs = bowlerFigures.values.toList()
      ..sort((a, b) {
        final w = b.wickets.compareTo(a.wickets);
        return w != 0 ? w : a.runs.compareTo(b.runs);
      });
    return fs.isEmpty ? null : fs.first;
  }

  /// All out once every batter is dismissed, or once the last batter at the
  /// crease is out with only retired batters left who do not return.
  bool get isAllOut =>
      wickets >= maxWickets ||
      (battingOrder.isNotEmpty && strikerId == null && nonStrikerId == null);
  bool get oversComplete => legalBalls >= maxOvers * 6;
  bool get targetReached => target != null && totalRuns >= target!;
  bool get isComplete => closed || isAllOut || oversComplete || targetReached;

  /// Openers have been chosen (the non-striker may later be null when the
  /// last batter is batting alone).
  bool get hasStarted => strikerId != null;

  /// The last remaining batter is batting on their own.
  bool get isSoloBatting => strikerId != null && nonStrikerId == null;

  /// Batters currently at the crease (one or two).
  List<String> get atCrease => [?strikerId, ?nonStrikerId];

  /// True right after the sixth legal ball of an over until a bowler is set.
  bool get needsBowler => bowlerId == null && !isComplete;

  /// Waiting for a bowler with balls of the over still to bowl (the bowler
  /// came in to bat, being on both sides).
  bool get needsBowlerMidOver => needsBowler && legalBalls % 6 != 0;

  bool get canScore => !isComplete && hasStarted && bowlerId != null;

  /// Balls of the over currently in progress (or the just-finished over when
  /// waiting on a new bowler, or when the innings ended on an over's last
  /// ball). Empty once the next bowler is set and nothing has been bowled.
  List<Ball> get currentOverBalls {
    var legal = 0;
    var start = 0;
    for (var i = 0; i < balls.length; i++) {
      if (balls[i].isLegal) {
        legal++;
        if (legal % 6 == 0) start = i + 1;
      }
    }
    if (legal > 0 && legal % 6 == 0 && (bowlerId == null || isComplete)) {
      // Show the completed over while waiting for the next bowler.
      var s = balls.length - 1;
      var count = 0;
      while (s >= 0) {
        if (balls[s].isLegal) count++;
        if (count == 6) break;
        s--;
      }
      return balls.sublist(s < 0 ? 0 : s);
    }
    return balls.sublist(start);
  }

  /// Bowler of the most recently completed over; may not bowl the next one.
  String? get previousOverBowlerId {
    if (legalBalls == 0 || legalBalls % 6 != 0) {
      // Mid-over: previous over's bowler is the one before current over.
      var legal = 0;
      String? prev;
      String? current;
      for (final b in balls) {
        if (b.isLegal) {
          legal++;
          if (legal % 6 == 1) {
            prev = current;
            current = b.bowlerId;
          }
        }
      }
      return prev;
    }
    return balls.lastWhere((b) => b.isLegal).bowlerId;
  }

  /// Everyone who bowled any part of the previous over. None of them may
  /// bowl the next one; this includes a bowler who finished someone else's
  /// over (Law 17.8).
  Set<String> get previousOverBowlerIds {
    final prev = legalBalls ~/ 6 - 1;
    if (prev < 0) return const {};
    final out = <String>{};
    var legal = 0;
    for (final b in balls) {
      if (b.retired) continue;
      if (legal ~/ 6 == prev && b.bowlerId.isNotEmpty) out.add(b.bowlerId);
      if (b.isLegal) legal++;
    }
    return out;
  }

  /// Who may bowl now (the next over, or the rest of this one): fielding,
  /// not at the crease, not the current bowler, and not in the previous
  /// over. If those rules leave nobody (a tiny side), anyone who [canBowl]
  /// may, so the game never gets stuck.
  List<String> get eligibleBowlers {
    final prev = previousOverBowlerIds;
    final free = [
      for (final id in bowlingPlayerIds)
        if (canBowl(id) && id != bowlerId) id,
    ];
    final fit = free.where((id) => !barredBowlerIds.contains(id)).toList();
    final strict = fit.where((id) => !prev.contains(id)).toList();
    if (strict.isNotEmpty) return strict;
    // Rules give way, last of all the injury bar, rather than stop the game.
    return fit.isNotEmpty ? fit : free;
  }

  /// Why [id] can't bowl now, or null if they can.
  String? bowlerBarredReason(String id) {
    if (!bowlingPlayerIds.contains(id)) return 'Not on the fielding side';
    if (atCrease.contains(id)) return 'Batting now';
    if (id == bowlerId) return 'Bowling now';
    if (eligibleBowlers.contains(id)) return null;
    if (barredBowlerIds.contains(id)) return 'Retired hurt';
    return 'Bowled in the last over';
  }

  /// The current over has balls bowled (a bowler change now is a mid-over
  /// one: the new bowler finishes it).
  bool get overInProgress =>
      !isComplete &&
      bowlerId != null &&
      currentOverBalls.any((b) => !b.retired);

  List<String> get yetToBat =>
      battingPlayerIds.where((p) => !battingOrder.contains(p)).toList();

  /// Batters who retired hurt and have not come back, in retirement order.
  List<String> get retiredBatters {
    final out = <String>[];
    for (final b in balls) {
      if (b.retired && b.outBatterId != null) out.add(b.outBatterId!);
      if (b.newBatterId != null) out.remove(b.newBatterId);
    }
    return out.where((id) => !atCrease.contains(id)).toList();
  }

  /// Who can walk in next: fresh batters first, then retired ones returning.
  List<String> get availableBatters => [...yetToBat, ...retiredBatters];

  /// Whether [id] may bowl now: on the fielding side and not at the crease
  /// (a player who plays for both sides can't bowl to themselves).
  bool canBowl(String id) =>
      bowlingPlayerIds.contains(id) && !atCrease.contains(id);

  /// Fielders who could take a catch now (same rule as [canBowl]).
  List<String> get fielders => [
    for (final id in bowlingPlayerIds)
      if (!atCrease.contains(id)) id,
  ];

  /// A batter coming in who was bowling this over (a player on both sides)
  /// leaves the over for someone else to finish.
  void _batterLeavesBowling(String newBatterId) {
    if (bowlerId == newBatterId) bowlerId = null;
  }

  // ---------------------------------------------------------------- figures

  Map<String, BatterFigures> get batterFigures {
    final map = <String, BatterFigures>{
      for (final id in battingOrder) id: BatterFigures(id),
    };
    for (final b in balls) {
      if (b.newBatterId != null) {
        // Coming in (or back): no longer retired.
        map
                .putIfAbsent(
                  b.newBatterId!,
                  () => BatterFigures(b.newBatterId!),
                )
                .retiredHurt =
            false;
      }
      if (b.retired) {
        map
                .putIfAbsent(
                  b.outBatterId!,
                  () => BatterFigures(b.outBatterId!),
                )
                .retiredHurt =
            true;
        continue;
      }
      final f = map.putIfAbsent(b.strikerId, () => BatterFigures(b.strikerId));
      f.runs += b.batRuns;
      if (b.countsAsBallFaced) f.balls++;
      if (b.isFour) f.fours++;
      if (b.isSix) f.sixes++;
      if (b.wicket != null && b.outBatterId != null) {
        final out = map.putIfAbsent(
          b.outBatterId!,
          () => BatterFigures(b.outBatterId!),
        );
        out.dismissal = b.wicket;
        out.dismissedByBowlerId = b.isBowlerWicket ? b.bowlerId : null;
        out.caughtById = b.fielderId;
      }
    }
    if (strikerId != null) map[strikerId!]?.atCrease = true;
    if (nonStrikerId != null) map[nonStrikerId!]?.atCrease = true;
    return map;
  }

  Map<String, BowlerFigures> get bowlerFigures =>
      bowlerFiguresUpTo(balls.length);

  /// Bowling figures as they stood after the first [ballCount] deliveries,
  /// e.g. for an end-of-over summary.
  Map<String, BowlerFigures> bowlerFiguresUpTo(int ballCount) {
    final map = <String, BowlerFigures>{};
    var legal = 0;
    var overRuns = 0;
    var overBallsByBowler = <String>{};
    for (final b in balls.take(ballCount)) {
      if (b.retired) continue;
      final f = map.putIfAbsent(b.bowlerId, () => BowlerFigures(b.bowlerId));
      f.runs += b.bowlerRuns;
      if (b.isBowlerWicket) f.wickets++;
      overRuns += b.bowlerRuns;
      overBallsByBowler.add(b.bowlerId);
      if (b.isLegal) {
        f.balls++;
        legal++;
        if (legal % 6 == 0) {
          if (overRuns == 0 && overBallsByBowler.length == 1) f.maidens++;
          overRuns = 0;
          overBallsByBowler = <String>{};
        }
      }
    }
    return map;
  }

  // ---------------------------------------------------------------- actions

  void setOpeners(String striker, String nonStriker) {
    if (striker == nonStriker) {
      throw ArgumentError('Choose two different openers');
    }
    if (bowlerId != null && (bowlerId == striker || bowlerId == nonStriker)) {
      throw ArgumentError('The bowler can\'t also open the batting');
    }
    strikerId = striker;
    nonStrikerId = nonStriker;
    battingOrder
      ..clear()
      ..addAll([striker, nonStriker]);
  }

  /// Sets the bowler. Replacing one already set can be undone on its own
  /// until the next ball; with [barCurrent] the one replaced (retired hurt)
  /// may not bowl again this innings.
  void setBowler(String id, {bool barCurrent = false}) {
    if (atCrease.contains(id)) {
      throw ArgumentError('They are batting, so they can\'t bowl');
    }
    final current = bowlerId;
    if (current != null && current != id) {
      // A second change before any ball still undoes back to the first.
      if (replacedAt != balls.length) {
        replacedBowlerId = current;
        replacedAt = balls.length;
        replacedBarred = false;
      }
      if (barCurrent && barredBowlerIds.add(current)) {
        replacedBarred = true;
      }
    }
    bowlerId = id;
  }

  /// The last thing that happened was a bowler change.
  bool get canUndoBowlerChange =>
      replacedBowlerId != null && replacedAt == balls.length;

  void _forgetBowlerChange() {
    replacedBowlerId = null;
    replacedAt = null;
    replacedBarred = false;
  }

  /// Changes ends. No-op while a single batter is batting alone.
  void swapStrike() {
    if (nonStrikerId == null) return;
    final s = strikerId;
    strikerId = nonStrikerId;
    nonStrikerId = s;
  }

  /// Records a delivery. Handles strike rotation, over completion, and
  /// bringing in [newBatterId] at the dismissed batter's end.
  ///
  /// Throws [StateError] if the innings is not ready to receive a ball.
  void record({
    int runs = 0,
    ExtraType extra = ExtraType.none,
    bool declared = false,
    WicketType? wicket,
    String? outBatterId,
    String? newBatterId,
    String? fielderId,
  }) {
    if (!canScore) throw StateError('Innings is not ready for a ball');
    if (fielderId != null && !Ball.takesFielder(wicket)) {
      throw ArgumentError(
        'A fielder is only recorded for a catch, run out or stumping',
      );
    }
    if (fielderId != null && !bowlingPlayerIds.contains(fielderId)) {
      throw ArgumentError('The fielder must be on the fielding side');
    }
    if (fielderId != null && atCrease.contains(fielderId)) {
      throw ArgumentError('A batter at the crease can\'t field');
    }
    if (runs < 0) throw ArgumentError('Runs cannot be negative');
    if (wicket == null && newBatterId != null) {
      throw ArgumentError('A new batter only comes in after a wicket');
    }
    if (wicket != null && outBatterId == null) {
      throw ArgumentError('A wicket needs the dismissed batter');
    }
    if (wicket != null && !atCrease.contains(outBatterId)) {
      throw ArgumentError('Only a batter at the crease can be out');
    }
    if (wicket != null &&
        wicket != WicketType.runOut &&
        outBatterId != strikerId) {
      throw ArgumentError('The non-striker can only be run out');
    }
    if (wicket != null && !wicketAllowedOn(wicket, extra)) {
      throw ArgumentError('${wicket.label} is not possible off that delivery');
    }
    if (wicket != null &&
        newBatterId != null &&
        !availableBatters.contains(newBatterId)) {
      throw ArgumentError('That batter cannot come in');
    }
    _forgetBowlerChange();
    final ball = Ball(
      strikerId: strikerId!,
      nonStrikerId: nonStrikerId,
      bowlerId: bowlerId!,
      runs: runs,
      extra: extra,
      declared: declared,
      wicket: wicket,
      outBatterId: outBatterId,
      newBatterId: newBatterId,
      fielderId: fielderId,
    );
    balls.add(ball);

    if (ball.rotatesStrike) swapStrike();

    if (wicket != null) {
      if (newBatterId != null) {
        if (!battingOrder.contains(newBatterId)) battingOrder.add(newBatterId);
        if (strikerId == outBatterId) {
          strikerId = newBatterId;
        } else {
          nonStrikerId = newBatterId;
        }
        _batterLeavesBowling(newBatterId);
      } else if (!isAllOut) {
        // Nobody left to come in: the remaining batter carries on alone.
        if (strikerId == outBatterId) strikerId = nonStrikerId;
        nonStrikerId = null;
      }
      // All out: leave the crease as-is for the scorecard.
    }

    // End of over: change ends, wait for a new bowler.
    if (ball.isLegal && legalBalls % 6 == 0 && !isComplete) {
      swapStrike();
      bowlerId = null;
    }
  }

  /// Whether [wicket] can fall off a delivery of type [extra]: off a wide
  /// only stumped, hit wicket or run out; off a no-ball, bye or leg bye only
  /// run out (stumped also off a bye).
  static bool wicketAllowedOn(WicketType wicket, ExtraType extra) =>
      switch (extra) {
        ExtraType.none => true,
        ExtraType.wide =>
          wicket == WicketType.stumped ||
              wicket == WicketType.hitWicket ||
              wicket == WicketType.runOut,
        ExtraType.noBall => wicket == WicketType.runOut,
        ExtraType.bye =>
          wicket == WicketType.runOut || wicket == WicketType.stumped,
        ExtraType.legBye => wicket == WicketType.runOut,
      };

  /// [batterId] retires hurt (not out). [newBatterId] — a fresh batter or a
  /// retired one returning — takes their end; with nobody named, the partner
  /// bats on alone. Allowed between deliveries and between overs.
  void retire({required String batterId, String? newBatterId}) {
    if (!hasStarted || isComplete) {
      throw StateError('The innings is not in progress');
    }
    if (!atCrease.contains(batterId)) {
      throw ArgumentError('Only a batter at the crease can retire');
    }
    if (newBatterId == null && nonStrikerId == null) {
      throw ArgumentError(
        'Nobody can take their place — end the innings instead',
      );
    }
    if (newBatterId != null && !availableBatters.contains(newBatterId)) {
      throw ArgumentError('That batter cannot come in');
    }
    _forgetBowlerChange();
    balls.add(
      Ball(
        strikerId: strikerId!,
        nonStrikerId: nonStrikerId,
        bowlerId: bowlerId ?? '',
        retired: true,
        outBatterId: batterId,
        newBatterId: newBatterId,
      ),
    );
    if (newBatterId != null) {
      if (!battingOrder.contains(newBatterId)) battingOrder.add(newBatterId);
      if (strikerId == batterId) {
        strikerId = newBatterId;
      } else {
        nonStrikerId = newBatterId;
      }
      _batterLeavesBowling(newBatterId);
    } else {
      if (strikerId == batterId) strikerId = nonStrikerId;
      nonStrikerId = null;
    }
  }

  /// Removes the last delivery (or retirement) and restores the crease.
  /// Returns false when there is nothing to undo.
  bool undo() {
    if (canUndoBowlerChange) {
      if (replacedBarred) barredBowlerIds.remove(replacedBowlerId);
      bowlerId = replacedBowlerId;
      _forgetBowlerChange();
      return true;
    }
    if (balls.isEmpty) return false;
    _forgetBowlerChange();
    final last = balls.removeLast();
    final nb = last.newBatterId;
    // A retired batter returning kept their original batting-order slot.
    final returning =
        nb != null && balls.any((b) => b.retired && b.outBatterId == nb);
    if (nb != null && !returning) battingOrder.remove(nb);
    strikerId = last.strikerId;
    nonStrikerId = last.nonStrikerId;
    bowlerId = last.bowlerId.isEmpty ? null : last.bowlerId;
    closed = false;
    return true;
  }

  Map<String, dynamic> toJson() => {
    'battingTeamId': battingTeamId,
    'bowlingTeamId': bowlingTeamId,
    'battingPlayerIds': battingPlayerIds,
    'bowlingPlayerIds': bowlingPlayerIds,
    'maxOvers': maxOvers,
    'target': target,
    if (isSuperOver) 'superOver': true,
    if (wicketLimit != null) 'wicketLimit': wicketLimit,
    'balls': balls.map((b) => b.toJson()).toList(),
    'battingOrder': battingOrder,
    'strikerId': strikerId,
    'nonStrikerId': nonStrikerId,
    'bowlerId': bowlerId,
    'closed': closed,
    if (barredBowlerIds.isNotEmpty) 'bb': barredBowlerIds.toList(),
    if (replacedBowlerId != null) 'rb': replacedBowlerId,
    if (replacedAt != null) 'rba': replacedAt,
    if (replacedBarred) 'rbb': true,
  };

  factory Innings.fromJson(Map<String, dynamic> j) => Innings(
    battingTeamId: j['battingTeamId'],
    bowlingTeamId: j['bowlingTeamId'],
    battingPlayerIds: List<String>.from(j['battingPlayerIds'] as List),
    bowlingPlayerIds: List<String>.from(j['bowlingPlayerIds'] as List),
    maxOvers: j['maxOvers'],
    target: j['target'],
    isSuperOver: j['superOver'] ?? false,
    wicketLimit: j['wicketLimit'],
    balls: ((j['balls'] as List?) ?? const [])
        .map((b) => Ball.fromJson(b as Map<String, dynamic>))
        .toList(),
    battingOrder: List<String>.from((j['battingOrder'] as List?) ?? const []),
    strikerId: j['strikerId'],
    nonStrikerId: j['nonStrikerId'],
    bowlerId: j['bowlerId'],
    closed: j['closed'] ?? false,
    barredBowlerIds: Set<String>.from((j['bb'] as List?) ?? const []),
    replacedBowlerId: j['rb'] as String?,
    replacedAt: j['rba'] as int?,
    replacedBarred: j['rbb'] as bool? ?? false,
  );
}

class CricketMatch {
  final String id;
  final DateTime createdAt;
  final String teamAId;
  final String teamBId;
  final int overs;
  final MatchType type;

  /// Only for [MatchType.chaseTarget]: runs the batting side must reach.
  final int? chaseTarget;
  final String battingFirstId;
  final List<Innings> innings;

  /// Snapshots so completed matches still display if teams/players change.
  final Map<String, String> teamNames;
  final Map<String, String> playerNames;
  final Map<String, List<String>> teamPlayers;

  bool statsApplied;

  /// Super overs played (or started) after a tie; each adds two innings.
  int superOverRounds;

  /// Toss, when recorded at setup: the winner and whether they chose to bat.
  final String? tossWinnerId;
  final bool? tossChoseBat;

  CricketMatch({
    required this.id,
    required this.createdAt,
    required this.teamAId,
    required this.teamBId,
    required this.overs,
    required this.type,
    required this.battingFirstId,
    required this.teamNames,
    required this.playerNames,
    required this.teamPlayers,
    this.chaseTarget,
    List<Innings>? innings,
    this.statsApplied = false,
    this.superOverRounds = 0,
    this.tossWinnerId,
    this.tossChoseBat,
  }) : innings = innings ?? [];

  /// e.g. "Lions won the toss and chose to bat", or null if not recorded.
  String? get tossText {
    final w = tossWinnerId;
    final bat = tossChoseBat;
    if (w == null || bat == null) return null;
    return '${teamName(w)} won the toss and chose to ${bat ? 'bat' : 'bowl'}';
  }

  /// Super-over innings: one over, two wickets.
  static const superOverWickets = 2;

  /// Scorecard notation: "b Bob", "c Dev b Bob", "c & b Bob", "c b Bob"
  /// (catcher not recorded), "lbw b Bob", "st Kim b Bob", "run out (Eve)".
  String howOut(WicketType w, String? bowlerId, {String? fielderId}) {
    final b = playerName(bowlerId ?? '');
    return switch (w) {
      WicketType.runOut =>
        fielderId == null ? 'run out' : 'run out (${playerName(fielderId)})',
      WicketType.bowled => 'b $b',
      WicketType.caught =>
        fielderId == null
            ? 'c b $b'
            : fielderId == bowlerId
            ? 'c & b $b'
            : 'c ${playerName(fielderId)} b $b',
      WicketType.lbw => 'lbw b $b',
      WicketType.stumped =>
        fielderId == null ? 'st b $b' : 'st ${playerName(fielderId)} b $b',
      WicketType.hitWicket => 'hit wkt b $b',
    };
  }

  String otherTeam(String id) => id == teamAId ? teamBId : teamAId;

  /// Most matches allow one player to play for both sides (e.g. to even up
  /// numbers): they bat and bowl in both innings.
  static const maxCommonPlayers = 1;

  /// The player in both squads, if any.
  String? get commonPlayerId {
    final b = teamPlayers[teamBId] ?? const <String>[];
    for (final id in teamPlayers[teamAId] ?? const <String>[]) {
      if (b.contains(id)) return id;
    }
    return null;
  }

  bool isCommon(String playerId) => playerId == commonPlayerId;

  /// [playerName], marked " ↔" for the player on both sides (scorecards).
  String scorecardName(String id) =>
      isCommon(id) ? '${playerName(id)} ↔' : playerName(id);

  /// e.g. "↔ Ann played for both sides", or null.
  String? get commonPlayerText {
    final c = commonPlayerId;
    return c == null ? null : '↔ ${playerName(c)} played for both sides';
  }

  String teamName(String id) => teamNames[id] ?? '?';
  String playerName(String id) => playerNames[id] ?? '?';

  Innings? get currentInnings => innings.isEmpty ? null : innings.last;

  int get inningsPlanned =>
      (type == MatchType.twoInnings ? 2 : 1) + 2 * superOverRounds;

  /// The innings of the match proper, without any super overs.
  List<Innings> get mainInnings =>
      innings.where((i) => !i.isSuperOver).toList();

  /// Super-over innings, in pairs (first side, chasing side) per round.
  List<Innings> get superOverInnings =>
      innings.where((i) => i.isSuperOver).toList();

  /// 1-based super-over round of [inn], or null for a main innings.
  int? superOverRoundOf(Innings inn) {
    final i = superOverInnings.indexOf(inn);
    return i < 0 ? null : i ~/ 2 + 1;
  }

  /// Innings of the match proper: 2, or 1 for the single-innings formats.
  int get _mainCount => type == MatchType.twoInnings ? 2 : 1;

  /// A chase that ended one short of the target: the scores are level.
  bool get _chaseLevel {
    if (type != MatchType.chaseTarget || innings.isEmpty) return false;
    final main = innings.first;
    return main.isComplete &&
        main.target != null &&
        main.totalRuns == main.target! - 1;
  }

  /// The match, or the latest super over, ended level.
  bool get _decidingPairTied {
    if (type == MatchType.singleInnings) return false;
    if (superOverRounds == 0) {
      if (type == MatchType.chaseTarget) {
        return innings.length == 1 && _chaseLevel;
      }
      if (innings.length < 2) return false;
    }
    final pair = innings.sublist(innings.length - 2);
    return pair[0].totalRuns == pair[1].totalRuns;
  }

  /// A finished match is level (two innings, or a chase one short of the
  /// target), so a super over can decide it.
  bool get canStartSuperOver => isComplete && _decidingPairTied;

  /// Who bats first in the next super over by default (ICC: the side that
  /// batted second in the tied innings).
  String? get superOverDefaultBattingId =>
      canStartSuperOver ? innings.last.battingTeamId : null;

  /// Adds a super-over round and starts its first innings, with
  /// [battingFirstId] batting (default [superOverDefaultBattingId]).
  Innings startSuperOver({String? battingFirstId}) {
    if (!canStartSuperOver) throw StateError('No tie to break');
    if (battingFirstId != null &&
        battingFirstId != teamAId &&
        battingFirstId != teamBId) {
      throw ArgumentError('That team is not in this match');
    }
    superOverRounds++;
    try {
      return startNextInnings(superOverBattingId: battingFirstId);
    } catch (_) {
      superOverRounds--;
      rethrow;
    }
  }

  /// The side that should bat first in a rematch: the winner (in a chase,
  /// the chasing side if it got there, else the side that set the target).
  /// Null when there is no winner (a tie, or a single-innings match).
  String? get rematchBattingFirstId =>
      type == MatchType.singleInnings ? null : winnerTeamId;

  /// Takes back a super over that was started by mistake, before a ball.
  bool get canCancelSuperOver {
    final last = currentInnings;
    return last != null &&
        last.isSuperOver &&
        last.balls.isEmpty &&
        superOverInnings.length.isOdd;
  }

  void cancelSuperOver() {
    if (!canCancelSuperOver) throw StateError('No super over to cancel');
    innings.removeLast();
    superOverRounds--;
  }

  /// Takes back the last scoring action, stepping back across innings:
  /// the last ball; else the openers (back to choosing them); else the
  /// empty innings itself (back to the innings break). Returns false when
  /// there is nothing to undo.
  bool undo() {
    final inn = currentInnings;
    if (inn == null) return false;
    if (inn.canUndoBowlerChange || inn.balls.isNotEmpty) return inn.undo();
    if (inn.battingOrder.isNotEmpty) {
      inn
        ..strikerId = null
        ..nonStrikerId = null
        ..bowlerId = null
        ..closed = false
        ..battingOrder.clear();
      return true;
    }
    if (innings.length < 2) return false;
    if (canCancelSuperOver) {
      cancelSuperOver();
    } else {
      innings.removeLast();
    }
    return true;
  }

  /// What [undo] would take back, for confirmations and feedback; null when
  /// there is nothing to undo.
  String? get undoDescription {
    final inn = currentInnings;
    if (inn == null) return null;
    if (inn.canUndoBowlerChange) {
      return 'bowler change (back to ${playerName(inn.replacedBowlerId!)})';
    }
    if (inn.balls.isNotEmpty) {
      final b = inn.balls.last;
      if (b.retired) return 'retirement of ${playerName(b.outBatterId ?? '')}';
      if (b.wicket != null) {
        return 'wicket of ${playerName(b.outBatterId ?? '')} '
            '(${b.wicket!.label})';
      }
      return 'last ball (${b.label})';
    }
    if (inn.battingOrder.isNotEmpty) return 'choice of openers';
    if (innings.length < 2) return null;
    return inn.isSuperOver
        ? 'start of the super over'
        : 'start of this innings';
  }

  bool get isComplete {
    if (innings.length < inningsPlanned) return false;
    return innings.last.isComplete;
  }

  /// Whether the next innings can be started.
  bool get canStartNextInnings =>
      innings.length < inningsPlanned &&
      (innings.isEmpty || innings.last.isComplete);

  Innings startNextInnings({String? superOverBattingId}) {
    if (!canStartNextInnings) throw StateError('Cannot start innings');
    final String batting;
    int? target;
    final superOver =
        type != MatchType.singleInnings && innings.length >= _mainCount;
    if (innings.isEmpty) {
      batting = battingFirstId;
      if (type == MatchType.chaseTarget) target = chaseTarget;
    } else if (superOver && (innings.length - _mainCount).isEven) {
      // ICC: the side that batted last bats first in the super over,
      // unless the teams agree otherwise.
      batting = superOverBattingId ?? innings.last.battingTeamId;
    } else {
      batting = otherTeam(innings.last.battingTeamId);
      target = innings.last.totalRuns + 1;
    }
    final bowling = otherTeam(batting);
    final inn = Innings(
      battingTeamId: batting,
      bowlingTeamId: bowling,
      battingPlayerIds: List.of(teamPlayers[batting]!),
      bowlingPlayerIds: List.of(teamPlayers[bowling]!),
      maxOvers: superOver ? 1 : overs,
      target: target,
      isSuperOver: superOver,
      wicketLimit: superOver ? superOverWickets : null,
    );
    innings.add(inn);
    return inn;
  }

  /// Human readable result, or null if the match is not over.
  String? get result {
    if (!isComplete) return null;
    final last = innings.last;
    switch (type) {
      case MatchType.singleInnings:
        return '${teamName(last.battingTeamId)} scored '
            '${last.totalRuns}/${last.wickets} in ${last.oversText} overs';
      case MatchType.chaseTarget:
        final main = innings.first;
        if (main.targetReached) {
          return '${teamName(main.battingTeamId)} reached the target with '
              '${main.ballsRemaining} ball${main.ballsRemaining == 1 ? '' : 's'} to spare';
        }
        if (_chaseLevel) return _tiedResult('Scores level: match tied');
        final short = main.target! - main.totalRuns;
        return '${teamName(main.battingTeamId)} fell short by '
            '$short run${short == 1 ? '' : 's'}';
      case MatchType.twoInnings:
        final first = innings[0];
        final second = innings[1];
        if (second.totalRuns > first.totalRuns) {
          final w = second.maxWickets - second.wickets;
          return '${teamName(second.battingTeamId)} won by $w wicket${w == 1 ? '' : 's'}'
              ' (${second.ballsRemaining} ball${second.ballsRemaining == 1 ? '' : 's'} left)';
        }
        if (second.totalRuns < first.totalRuns) {
          final r = first.totalRuns - second.totalRuns;
          return '${teamName(first.battingTeamId)} won by $r run${r == 1 ? '' : 's'}';
        }
        return _tiedResult('Match tied');
    }
  }

  /// "Match tied", or with super overs "Match tied (Lions won the 2nd Super
  /// Over)" / "Match tied (Super Over tied)".
  String _tiedResult(String plain) {
    if (superOverRounds == 0) return plain;
    final n = superOverRounds;
    final which = n == 1 ? 'Super Over' : '${_ordinal(n)} Super Over';
    final winner = winnerTeamId;
    if (winner == null) return 'Match tied ($which tied)';
    return 'Match tied (${teamName(winner)} won the $which)';
  }

  /// Winning side (super overs included): in a chase, the chasing side if
  /// it got there, else the side that set the target. Null for a tie, an
  /// unfinished match or a single-innings match.
  String? get winnerTeamId {
    if (type == MatchType.singleInnings || !isComplete) return null;
    if (type == MatchType.chaseTarget && superOverRounds == 0) {
      final main = innings.first;
      if (main.targetReached) return main.battingTeamId;
      if (_chaseLevel) return null;
      return otherTeam(main.battingTeamId);
    }
    final pair = innings.sublist(innings.length - 2);
    if (pair[1].totalRuns > pair[0].totalRuns) return pair[1].battingTeamId;
    if (pair[1].totalRuns < pair[0].totalRuns) return pair[0].battingTeamId;
    return null;
  }

  static String _ordinal(int n) {
    final suffix = (n % 100 >= 11 && n % 100 <= 13)
        ? 'th'
        : switch (n % 10) {
            1 => 'st',
            2 => 'nd',
            3 => 'rd',
            _ => 'th',
          };
    return '$n$suffix';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'createdAt': createdAt.toIso8601String(),
    'teamAId': teamAId,
    'teamBId': teamBId,
    'overs': overs,
    'type': type.index,
    'chaseTarget': chaseTarget,
    'battingFirstId': battingFirstId,
    'innings': innings.map((i) => i.toJson()).toList(),
    'teamNames': teamNames,
    'playerNames': playerNames,
    'teamPlayers': teamPlayers,
    'statsApplied': statsApplied,
    if (superOverRounds > 0) 'superOvers': superOverRounds,
    if (tossWinnerId != null) 'tossWinner': tossWinnerId,
    if (tossChoseBat != null) 'tossBat': tossChoseBat,
  };

  /// Reads a saved match. Lists and maps are copied eagerly, so data of the
  /// wrong shape (e.g. from another build, or edited by hand) fails here,
  /// where callers catch it, rather than later in the middle of a screen.
  factory CricketMatch.fromJson(Map<String, dynamic> j) {
    final m = CricketMatch._fromJson(j);
    for (final t in [m.teamAId, m.teamBId]) {
      if (!m.teamPlayers.containsKey(t)) {
        throw FormatException('Match ${m.id} has no squad for team $t');
      }
    }
    if (m.battingFirstId != m.teamAId && m.battingFirstId != m.teamBId) {
      throw FormatException('Match ${m.id}: unknown batting side');
    }
    return m;
  }

  factory CricketMatch._fromJson(Map<String, dynamic> j) => CricketMatch(
    id: j['id'],
    createdAt: DateTime.parse(j['createdAt']),
    teamAId: j['teamAId'],
    teamBId: j['teamBId'],
    overs: j['overs'],
    type: MatchType.values[j['type']],
    chaseTarget: j['chaseTarget'],
    battingFirstId: j['battingFirstId'],
    innings: ((j['innings'] as List?) ?? const [])
        .map((i) => Innings.fromJson(i as Map<String, dynamic>))
        .toList(),
    teamNames: Map<String, String>.from(j['teamNames'] as Map),
    playerNames: Map<String, String>.from(j['playerNames'] as Map),
    teamPlayers: (j['teamPlayers'] as Map).map(
      (k, v) => MapEntry(k as String, List<String>.from(v as List)),
    ),
    statsApplied: j['statsApplied'] ?? false,
    superOverRounds: j['superOvers'] ?? 0,
    tossWinnerId: j['tossWinner'],
    tossChoseBat: j['tossBat'],
  );
}
