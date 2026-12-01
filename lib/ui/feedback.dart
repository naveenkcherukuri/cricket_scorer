import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum FxSound { four, six, wicket }

/// Sound and vibration, each switchable in Settings and remembered.
/// Call the static helpers anywhere; they respect the settings.
class Fx extends ChangeNotifier {
  Fx._();
  static final instance = Fx._();

  static const _kSound = 'fx.sound';
  static const _kHaptics = 'fx.haptics';

  /// Off in widget tests, which have no audio plugin.
  @visibleForTesting
  static bool audioAvailable = true;

  bool sound = true;
  bool haptics = true;
  final _players = <FxSound, AudioPlayer>{};

  Future<void> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      sound = p.getBool(_kSound) ?? true;
      haptics = p.getBool(_kHaptics) ?? true;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setSound(bool on) => _set(_kSound, on, () => sound = on);
  Future<void> setHaptics(bool on) => _set(_kHaptics, on, () => haptics = on);

  Future<void> _set(String key, bool on, VoidCallback apply) async {
    apply();
    notifyListeners();
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(key, on);
    } catch (_) {}
  }

  // ------------------------------------------------------------ haptics

  static void light() {
    if (instance.haptics) HapticFeedback.lightImpact();
  }

  static void medium() {
    if (instance.haptics) HapticFeedback.mediumImpact();
  }

  static void heavy() {
    if (instance.haptics) HapticFeedback.heavyImpact();
  }

  static void select() {
    if (instance.haptics) HapticFeedback.selectionClick();
  }

  // -------------------------------------------------------------- sound

  /// Plays a celebration sound (crowd for a four/six, a stinger for a
  /// wicket). Low-latency mode, so it lands with the tap.
  static Future<void> play(FxSound s) async {
    if (!instance.sound || !audioAvailable) return;
    try {
      final player = instance._players[s] ??= AudioPlayer()
        ..setPlayerMode(PlayerMode.lowLatency)
        ..setReleaseMode(ReleaseMode.stop);
      await player.stop();
      await player.play(AssetSource('sounds/${s.name}.wav'), volume: 0.9);
    } catch (e) {
      debugPrint('Fx: could not play ${s.name}: $e');
    }
  }
}
