import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// This phone's own App Check code: made once, kept on the phone, and
/// registered by the app admin in the Firebase console (App Check › Manage
/// debug tokens). Nothing secret ships inside the app itself, so a copy of
/// the APK is no use to anyone else.
class DeviceCode {
  static const _key = 'appcheck.deviceCode';

  /// Loaded by [load]; null before that (or if storage failed).
  static String? value;

  static Future<String> load() async {
    final existing = value;
    if (existing != null) return existing;
    String code;
    try {
      final p = await SharedPreferences.getInstance();
      code = p.getString(_key) ?? _newCode();
      await p.setString(_key, code);
    } catch (_) {
      code = _newCode();
    }
    return value = code;
  }

  /// A random version-4 UUID, the format Firebase expects.
  static String _newCode() {
    final r = Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
            '${h.substring(16, 20)}-${h.substring(20)}'
        .toUpperCase();
  }
}
