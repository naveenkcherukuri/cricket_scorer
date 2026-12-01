import 'package:flutter/foundation.dart';

import 'app_state.dart';
import 'match_command.dart';

/// Applies scoring actions ([MatchCommand]s) to the current match, and
/// remembers why the last one was refused so the screen can say so.
class ScoreController extends ChangeNotifier {
  ScoreController(this.state);

  final AppState state;

  /// The most recent refusal, e.g. "They bowled the last over".
  String? lastError;

  /// Bumped on every refusal, so the same message twice is still noticed.
  int errorCount = 0;

  /// Something the scorer should know that wasn't an error, e.g. "Joe
  /// stopped bowling to bat"; bumped [noticeCount] each time.
  String? lastNotice;
  int noticeCount = 0;

  /// Club viewers follow matches, unless a match was handed to them.
  bool get isScorer => state.canScoreCurrent;

  /// The match last scored here, so the screen can follow it after
  /// scoring is handed to someone else.
  String? lastMatchId;

  /// Applies [cmd]. Returns false (and sets [lastError]) if it was refused.
  bool dispatch(MatchCommand cmd) {
    if (!state.canScoreCurrent) {
      return _fail(
        'Viewers can\'t score. Ask the club owner to make you a scorer.',
      );
    }
    final blocked = state.scoringBlockedReason;
    if (blocked != null) return _fail(blocked);
    lastMatchId = state.currentMatch?.id ?? lastMatchId;
    final bowlerBefore = state.currentMatch?.currentInnings?.bowlerId;
    final err = cmd.apply(state);
    if (err != null) return _fail(err);
    // A bowler (on both sides) just walked in to bat mid-over.
    final inn = state.currentMatch?.currentInnings;
    if (bowlerBefore != null &&
        inn != null &&
        inn.needsBowlerMidOver &&
        inn.atCrease.contains(bowlerBefore)) {
      notice(
        '${state.currentMatch!.playerName(bowlerBefore)} stopped bowling '
        'to bat. Choose who finishes the over.',
      );
    }
    if (lastError != null) lastError = null;
    // Finishing and rematches save themselves.
    if (cmd.type != CommandType.finish && cmd.type != CommandType.rematch) {
      state.commit();
    }
    return true;
  }

  /// Shows [msg] to the scorer as a notice (not an error).
  void notice(String msg) {
    lastNotice = msg;
    noticeCount++;
    notifyListeners();
  }

  bool _fail(String msg) {
    lastError = msg;
    errorCount++;
    notifyListeners();
    return false;
  }
}
