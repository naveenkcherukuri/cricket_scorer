import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Scoring mode on the phone (Android): while the scoring screen is open it
/// shows over the lock screen and the screen stays on, like navigation, so
/// the phone can be locked and handed over. [locked] says whether the phone
/// is locked right now (then only scoring is reachable).
class ScreenMode extends ChangeNotifier {
  ScreenMode._() {
    _channel.setMethodCallHandler(_onCall);
  }

  static ScreenMode? _instance;
  static ScreenMode get instance => _instance ??= ScreenMode._();

  static const _channel = MethodChannel('cricscorer/screen');

  /// The phone is locked (and the scorer is showing over the lock screen).
  bool locked = false;

  /// Screens currently asking for scoring mode.
  int _claims = 0;

  /// While locked, asks the phone every couple of seconds whether it was
  /// unlocked (Android doesn't always announce it).
  Timer? _poll;

  /// The last value sent, for tests.
  @visibleForTesting
  bool? lastSent;

  Future<void> claim() => _change(1);
  Future<void> release() => _change(-1);

  Future<void> _change(int by) async {
    final before = _claims > 0;
    _claims = (_claims + by).clamp(0, 1 << 20);
    final on = _claims > 0;
    if (on == before) return;
    if (!on && locked) _setLocked(false);
    lastSent = on;
    try {
      await _channel.invokeMethod<void>('setScoring', {'on': on});
    } on MissingPluginException {
      // Not on Android (or in tests): nothing to do.
    } catch (e) {
      debugPrint('ScreenMode: $e');
    }
  }

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method == 'lockChanged') {
      _setLocked(call.arguments == true && _claims > 0);
    } else if (call.method == 'screenOff') {
      // Locked for sure, and nothing to watch until the screen is back on
      // (then 'lockChanged' arrives and checking resumes).
      _poll?.cancel();
      _poll = null;
      if (_claims > 0 && !locked) {
        locked = true;
        notifyListeners();
      }
    }
  }

  void _setLocked(bool now) {
    if (now) {
      _poll ??= Timer.periodic(const Duration(seconds: 2), (_) => _check());
    } else {
      _poll?.cancel();
      _poll = null;
    }
    if (now == locked) return;
    locked = now;
    notifyListeners();
  }

  Future<void> _check() async {
    try {
      final v = await _channel.invokeMethod<bool>('isLocked');
      _setLocked(v == true && _claims > 0);
    } on MissingPluginException {
      _setLocked(false);
    } catch (_) {}
  }

  /// Pretend the phone was locked or unlocked (tests).
  @visibleForTesting
  void debugSetLocked(bool v) => _onCall(MethodCall('lockChanged', v));
}
