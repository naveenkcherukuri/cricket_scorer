import '../models/match.dart';
import '../services/app_state.dart';

/// Every mutation the scoring UI can make, as data, applied to the current
/// match by [ScoreController].
enum CommandType {
  startInnings,
  setBowler,
  swapStrike,
  record,
  undo,
  setClosed,
  startNextInnings,
  finish,
  retire,
  startSuperOver,
  cancelSuperOver,
  rematch,
}

class MatchCommand {
  final CommandType type;
  final Map<String, dynamic> args;

  const MatchCommand(this.type, [this.args = const {}]);

  factory MatchCommand.startInnings({
    required String striker,
    required String nonStriker,
    required String bowler,
  }) => MatchCommand(CommandType.startInnings, {
    's': striker,
    'n': nonStriker,
    'b': bowler,
  });

  /// [injured]: the bowler being replaced retired hurt and may not bowl
  /// again this innings.
  factory MatchCommand.setBowler(String id, {bool injured = false}) =>
      MatchCommand(CommandType.setBowler, {'b': id, if (injured) 'inj': true});

  factory MatchCommand.swapStrike() =>
      const MatchCommand(CommandType.swapStrike);

  factory MatchCommand.record({
    int runs = 0,
    ExtraType extra = ExtraType.none,
    bool declared = false,
    WicketType? wicket,
    String? outBatterId,
    String? newBatterId,
    String? fielderId,
  }) => MatchCommand(CommandType.record, {
    'r': runs,
    'e': extra.index,
    'd': declared,
    'w': wicket?.index,
    'o': outBatterId,
    'nb': newBatterId,
    'f': ?fielderId,
  });

  factory MatchCommand.undo() => const MatchCommand(CommandType.undo);

  factory MatchCommand.setClosed(bool closed) =>
      MatchCommand(CommandType.setClosed, {'c': closed});

  factory MatchCommand.startNextInnings() =>
      const MatchCommand(CommandType.startNextInnings);

  factory MatchCommand.finish() => const MatchCommand(CommandType.finish);

  /// [batterId] retires hurt; [newBatterId] (fresh or returning) replaces
  /// them, or null for the partner to bat on alone.
  factory MatchCommand.retire({
    required String batterId,
    String? newBatterId,
  }) => MatchCommand(CommandType.retire, {'o': batterId, 'nb': newBatterId});

  /// [battingFirstId] bats first; null for the usual (ICC) order.
  factory MatchCommand.startSuperOver({String? battingFirstId}) =>
      MatchCommand(CommandType.startSuperOver, {'bt': battingFirstId});

  /// Saves the finished match and starts another between the same sides,
  /// same format, with [battingFirstId] batting first, over [overs] (and
  /// for a chase, [target]); null keeps the last match's.
  factory MatchCommand.rematch({
    required String battingFirstId,
    int? overs,
    int? target,
  }) => MatchCommand(CommandType.rematch, {
    'bt': battingFirstId,
    'ov': overs,
    'tg': target,
  });

  factory MatchCommand.cancelSuperOver() =>
      const MatchCommand(CommandType.cancelSuperOver);

  /// Applies this command to [state]'s current match. Returns null on
  /// success or a human-readable reason it was refused. Does not persist,
  /// except [CommandType.finish] which goes through [AppState.finishMatch].
  String? apply(AppState state) {
    final m = state.currentMatch;
    if (m == null) return 'No match in progress';
    try {
      switch (type) {
        case CommandType.finish:
          if (!m.isComplete) return 'The match is not over yet';
          state.finishMatch();
          return null;
        case CommandType.startNextInnings:
          if (!m.canStartNextInnings) {
            return 'Cannot start the next innings yet';
          }
          m.startNextInnings();
          return null;
        case CommandType.startSuperOver:
          if (!m.canStartSuperOver) return 'There is no tie to break';
          final bt = args['bt'];
          if (bt != null && bt != m.teamAId && bt != m.teamBId) {
            return 'That team is not in this match';
          }
          m.startSuperOver(battingFirstId: bt as String?);
          return null;
        case CommandType.rematch:
          if (!m.isComplete) return 'The match is not over yet';
          final bt = args['bt'];
          if (bt is! String) return 'Choose who bats first';
          return state.startRematch(
            m,
            battingFirstId: bt,
            overs: args['ov'] as int?,
            chaseTarget: args['tg'] as int?,
          );
        case CommandType.cancelSuperOver:
          if (!m.canCancelSuperOver) return 'The super over has started';
          m.cancelSuperOver();
          return null;
        case CommandType.undo:
          return m.undo() ? null : 'Nothing to undo';
        default:
          break;
      }
      final inn = m.currentInnings;
      if (inn == null) return 'No innings in progress';
      switch (type) {
        case CommandType.startInnings:
          // battingOrder, not hasStarted: the crease is also empty after an
          // innings ends with only non-returning retired batters left.
          if (inn.battingOrder.isNotEmpty) {
            return 'The innings has already started';
          }
          final st = args['s'], ns = args['n'], bw = args['b'];
          if (st is! String || ns is! String || bw is! String) {
            return 'Choose the openers and the bowler';
          }
          if (st == ns ||
              !inn.battingPlayerIds.contains(st) ||
              !inn.battingPlayerIds.contains(ns) ||
              !inn.bowlingPlayerIds.contains(bw)) {
            return 'Those players are not in this innings';
          }
          inn.setOpeners(st, ns);
          inn.setBowler(bw);
        case CommandType.setBowler:
          final bw = args['b'];
          if (bw is! String || !inn.bowlingPlayerIds.contains(bw)) {
            return 'That player is not bowling in this innings';
          }
          if (inn.isComplete) return 'The innings is over';
          if (!inn.hasStarted) return 'Choose the openers first';
          if (bw == inn.bowlerId) return null; // no change
          final why = inn.bowlerBarredReason(bw);
          if (why == 'Bowled in the last over') {
            return inn.previousOverBowlerIds.length == 1
                ? 'They bowled the last over'
                : 'They bowled in the last over';
          }
          if (why != null) return why;
          inn.setBowler(bw, barCurrent: args['inj'] == true);
        case CommandType.swapStrike:
          inn.swapStrike();
        case CommandType.record:
          inn.record(
            runs: args['r'] as int? ?? 0,
            extra: ExtraType.values[args['e'] as int? ?? 0],
            declared: args['d'] as bool? ?? false,
            wicket: args['w'] == null
                ? null
                : WicketType.values[args['w'] as int],
            outBatterId: args['o'] as String?,
            newBatterId: args['nb'] as String?,
            fielderId: args['f'] as String?,
          );
        case CommandType.setClosed:
          inn.closed = args['c'] as bool? ?? true;
        case CommandType.retire:
          final out = args['o'];
          if (out is! String) return 'Choose who is retiring';
          inn.retire(batterId: out, newBatterId: args['nb'] as String?);
        case CommandType.startNextInnings:
        case CommandType.startSuperOver:
        case CommandType.cancelSuperOver:
        case CommandType.rematch:
        case CommandType.undo:
        case CommandType.finish:
          break;
      }
      return null;
    } on StateError catch (e) {
      return e.message;
    } on RangeError {
      // An enum index this build does not know.
      return 'Invalid command';
    } on ArgumentError catch (e) {
      return '${e.message}';
    } on TypeError {
      // Malformed arguments (wrong type or missing).
      return 'Invalid command';
    }
  }
}
