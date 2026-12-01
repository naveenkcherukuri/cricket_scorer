import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How scoring behaves on this phone, chosen in Settings and remembered.
class ScoringPrefs extends ChangeNotifier {
  ScoringPrefs._();
  static final instance = ScoringPrefs._();

  static const _kAskWideRuns = 'scoring.askWideRuns';
  static const _kOverLock = 'scoring.overLock';

  /// Tapping Wide asks how many more runs were taken. Off (the default):
  /// a wide is just its 1 run, as in most gully cricket; long-press Wide
  /// still asks.
  bool askWideRuns = false;

  /// While scoring, the scorer shows over the lock screen and the screen
  /// stays awake, so the phone can be locked and handed over.
  bool scoreOverLock = true;

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      askWideRuns = p.getBool(_kAskWideRuns) ?? false;
      scoreOverLock = p.getBool(_kOverLock) ?? true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setAskWideRuns(bool on) =>
      _set(_kAskWideRuns, on, () => askWideRuns = on);

  Future<void> setScoreOverLock(bool on) =>
      _set(_kOverLock, on, () => scoreOverLock = on);

  Future<void> _set(String key, bool on, VoidCallback apply) async {
    apply();
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(key, on);
    } catch (_) {}
  }

  /// Back to defaults (tests).
  @visibleForTesting
  void reset() {
    askWideRuns = false;
    scoreOverLock = true;
  }
}
